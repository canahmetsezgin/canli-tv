import SwiftUI

@MainActor
final class Depo: ObservableObject {
    @Published private(set) var kaynaklar: [Kaynak] = []
    @Published private(set) var benimKanallar: [Kanal] = []
    @Published private(set) var izlenenler: [Izleme] = []
    @Published private(set) var icerikler: [String: Icerikler] = [:]
    @Published private(set) var hazirlaniyor = true
    @Published private(set) var yuklenen: String?
    @Published var seciliListe: String?
    @Published var hata: String?

    private var kanallar: [String: [Kanal]] = [:]
    private var seciliKimlikler = Set<String>()
    private var duzenlemeNo = 0

    var icerik: Icerikler { icerikler[seciliListe ?? ""] ?? Icerikler() }

    init() {
        kaynaklar = Disk.oku("kaynaklar") ?? []
        // Dosya adı 1.0 sürümünden kaldı; değişirse eski favoriler kaybolur.
        benimKanallar = Disk.oku("favoriler") ?? []
        izlenenler = Disk.oku("izlenenler") ?? []
        seciliKimlikler = Set(benimKanallar.map(\.id))
        Task { await ac() }
    }

    private func ac() async {
        let kimlikler = kaynaklar.map(\.id)
        kanallar = await Task.detached {
            Dictionary(uniqueKeysWithValues: kimlikler.map { ($0, Disk.oku("liste-" + $0) ?? [Kanal]()) })
        }.value
        await duzenle()
        hazirlaniyor = false
        for k in kaynaklar where k.tur != .dosya && k.surum != Kaynak.guncelSurum {
            _ = await ekle(k, sessiz: true)
        }
    }

    func sayilar(_ k: Kaynak) -> String {
        guard let i = icerikler[k.id] else { return "\(kanallar[k.id]?.count ?? 0) kayıt" }
        var p = ["\(i.tumCanli.count) kanal"]
        if !i.tumFilmler.isEmpty { p.append("\(i.tumFilmler.count) film") }
        if !i.tumDiziler.isEmpty { p.append("\(i.tumDiziler.count) dizi") }
        return p.joined(separator: ", ")
    }

    func kaynak(_ id: String) -> Kaynak? { kaynaklar.first { $0.id == id } }

    /// Başarılıysa true döner; hata varsa `hata` alanına yazar.
    func ekle(_ yeni: Kaynak, dosya: Data? = nil, sessiz: Bool = false) async -> Bool {
        var k = yeni
        yuklenen = k.id
        defer { yuklenen = nil }
        do {
            let istenen = k
            let liste: [Kanal]
            if let dosya {
                liste = try await Task.detached {
                    try Yukleyici.dogrula(M3UOkuyucu.oku(Metin.coz(dosya), kaynak: istenen.id))
                }.value
            } else {
                liste = try await Task.detached { try await Yukleyici.yukle(istenen) }.value
            }
            k.surum = Kaynak.guncelSurum
            if let i = kaynaklar.firstIndex(where: { $0.id == k.id }) { kaynaklar[i] = k } else { kaynaklar.append(k) }
            kanallar[k.id] = liste
            Disk.yaz(kaynaklar, "kaynaklar")
            Disk.yaz(liste, "liste-" + k.id)
            benimKaydet(BenimTv.guncelle(benimKanallar, kaynak: k.id, yeni: liste))
            await duzenle()
            return true
        } catch {
            if !sessiz { hata = error.localizedDescription }
            return false
        }
    }

    func sil(_ k: Kaynak) {
        kaynaklar.removeAll { $0.id == k.id }
        kanallar[k.id] = nil
        if seciliListe == k.id { seciliListe = nil }
        benimKaydet(benimKanallar.filter { $0.kaynakKimligi != k.id })
        izlenenler.removeAll { $0.kanal.kaynakKimligi == k.id }
        Disk.yaz(izlenenler, "izlenenler")
        Disk.sil("liste-" + k.id)
        Disk.yaz(kaynaklar, "kaynaklar")
        Task { await duzenle() }
    }

    // MARK: Benim TV'm

    func benimMi(_ k: Kanal) -> Bool { seciliKimlikler.contains(k.id) }

    func benimDegistir(_ k: Kanal) {
        benimKaydet(benimMi(k) ? benimKanallar.filter { $0.id != k.id } : benimKanallar + [k])
    }

    func benimTasi(_ nereden: IndexSet, _ nereye: Int) {
        var l = benimKanallar
        l.move(fromOffsets: nereden, toOffset: nereye)
        benimKaydet(l)
    }

    func benimSil(_ sira: IndexSet) {
        var l = benimKanallar
        l.remove(atOffsets: sira)
        benimKaydet(l)
    }

    private func benimKaydet(_ l: [Kanal]) {
        benimKanallar = l
        seciliKimlikler = Set(l.map(\.id))
        Disk.yaz(l, "favoriler")
    }

    /// Birden çok liste varsa kanalın hangi listeden geldiğini verir.
    func listeAdi(_ k: Kanal) -> String? {
        kaynaklar.count > 1 ? kaynak(k.kaynakKimligi)?.ad : nil
    }

    // MARK: İzlemeye devam et

    func izleme(_ k: Kanal) -> Izleme? { izlenenler.first { $0.id == k.id } }

    func izlemeKaydet(_ i: Izleme) {
        izlenenler.removeAll { $0.id == i.id }
        if i.saniye > 30, i.toplam > 0, i.saniye / i.toplam < 0.95 { izlenenler.insert(i, at: 0) }
        izlenenler = Array(izlenenler.prefix(30))
        Disk.yaz(izlenenler, "izlenenler")
    }

    private func duzenle() async {
        duzenlemeNo += 1
        let no = duzenlemeNo
        let hepsi = kaynaklar.map { ($0.id, kanallar[$0.id] ?? []) }
        let sonuc = await Task.detached {
            var s = ["": Icerikler.hesapla(hepsi.flatMap { $0.1 })]
            for (id, liste) in hepsi { s[id] = hepsi.count == 1 ? s[""] : Icerikler.hesapla(liste) }
            return s
        }.value
        if no == duzenlemeNo { icerikler = sonuc }
    }
}

/// Listeler ve giriş bilgileri yalnızca telefonda, uygulamanın kendi alanında durur.
private enum Disk {
    static let klasor: URL = {
        var u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("CanliTV", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        var ayar = URLResourceValues()
        ayar.isExcludedFromBackup = true
        try? u.setResourceValues(ayar)
        return u
    }()

    static func yol(_ ad: String) -> URL { klasor.appendingPathComponent(ad + ".json") }

    static func oku<T: Decodable>(_ ad: String) -> T? {
        guard let v = try? Data(contentsOf: yol(ad)) else { return nil }
        return try? JSONDecoder().decode(T.self, from: v)
    }

    static func yaz<T: Encodable>(_ d: T, _ ad: String) {
        guard let v = try? JSONEncoder().encode(d) else { return }
        try? v.write(to: yol(ad), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func sil(_ ad: String) { try? FileManager.default.removeItem(at: yol(ad)) }
}
