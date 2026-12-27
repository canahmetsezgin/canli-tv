import SwiftUI

@MainActor
final class Depo: ObservableObject {
    @Published private(set) var kaynaklar: [Kaynak] = []
    @Published private(set) var kategoriler: [Kategori] = []
    @Published private(set) var benimKanallar: [Kanal] = []
    @Published private(set) var yuklenen: String?
    @Published var hata: String?

    private var kanallar: [String: [Kanal]] = [:]
    private var kaynakKategorileri: [String: [Kategori]] = [:]
    private(set) var tumKanallar: [Kanal] = []
    private var seciliKimlikler = Set<String>()

    init() {
        kaynaklar = Disk.oku("kaynaklar") ?? []
        // Dosya adı 1.0 sürümünden kaldı; değişirse eski favoriler kaybolur.
        benimKanallar = Disk.oku("favoriler") ?? []
        seciliKimlikler = Set(benimKanallar.map(\.id))
        for k in kaynaklar { kanallar[k.id] = Disk.oku("liste-" + k.id) ?? [] }
        duzenle()
    }

    func sayi(_ k: Kaynak) -> Int { kanallar[k.id]?.count ?? 0 }

    /// Başarılıysa true döner; hata varsa `hata` alanına yazar.
    func ekle(_ k: Kaynak, dosya: Data? = nil) async -> Bool {
        yuklenen = k.id
        defer { yuklenen = nil }
        do {
            let liste: [Kanal]
            if let dosya {
                let kimlik = k.id
                liste = try await Task.detached {
                    try Yukleyici.dogrula(M3UOkuyucu.oku(Metin.coz(dosya), kaynak: kimlik))
                }.value
            } else {
                liste = try await Task.detached { try await Yukleyici.yukle(k) }.value
            }
            if !kaynaklar.contains(where: { $0.id == k.id }) { kaynaklar.append(k) }
            kanallar[k.id] = liste
            Disk.yaz(kaynaklar, "kaynaklar")
            Disk.yaz(liste, "liste-" + k.id)
            benimKanallar = BenimTv.guncelle(benimKanallar, kaynak: k.id, yeni: liste)
            seciliKimlikler = Set(benimKanallar.map(\.id))
            Disk.yaz(benimKanallar, "favoriler")
            duzenle()
            return true
        } catch {
            hata = error.localizedDescription
            return false
        }
    }

    func sil(_ k: Kaynak) {
        kaynaklar.removeAll { $0.id == k.id }
        kanallar[k.id] = nil
        benimKanallar.removeAll { $0.id.hasPrefix(k.id + "|") }
        seciliKimlikler = Set(benimKanallar.map(\.id))
        Disk.sil("liste-" + k.id)
        Disk.yaz(kaynaklar, "kaynaklar")
        Disk.yaz(benimKanallar, "favoriler")
        duzenle()
    }

    func benimMi(_ k: Kanal) -> Bool { seciliKimlikler.contains(k.id) }

    func benimDegistir(_ k: Kanal) {
        if seciliKimlikler.remove(k.id) != nil {
            benimKanallar.removeAll { $0.id == k.id }
        } else {
            seciliKimlikler.insert(k.id)
            benimKanallar.append(k)
        }
        Disk.yaz(benimKanallar, "favoriler")
    }

    func benimTasi(_ nereden: IndexSet, _ nereye: Int) {
        benimKanallar.move(fromOffsets: nereden, toOffset: nereye)
        Disk.yaz(benimKanallar, "favoriler")
    }

    func benimSil(_ sira: IndexSet) {
        benimKanallar.remove(atOffsets: sira)
        seciliKimlikler = Set(benimKanallar.map(\.id))
        Disk.yaz(benimKanallar, "favoriler")
    }

    /// Birden çok liste varsa kanalın hangi listeden geldiğini verir.
    func listeAdi(_ k: Kanal) -> String? {
        guard kaynaklar.count > 1 else { return nil }
        return kaynaklar.first { $0.id == k.kaynakKimligi }?.ad
    }

    func kategoriler(_ kaynak: String?) -> [Kategori] {
        guard let kaynak else { return kategoriler }
        return kaynakKategorileri[kaynak] ?? []
    }

    func ara(_ metin: String, kaynak: String?) async -> [Kanal] {
        let aranan = Metin.sade(metin.trimmingCharacters(in: .whitespaces))
        guard !aranan.isEmpty else { return [] }
        let hepsi = kaynak.map { kanallar[$0] ?? [] } ?? tumKanallar
        return await Task.detached {
            Array(hepsi.lazy.filter { $0.aramaAnahtari.contains(aranan) }.prefix(300))
        }.value
    }

    private func duzenle() {
        tumKanallar = kaynaklar.flatMap { kanallar[$0.id] ?? [] }
        kategoriler = Self.grupla(tumKanallar)
        kaynakKategorileri = kanallar.mapValues { Self.grupla($0) }
    }

    nonisolated private static func grupla(_ liste: [Kanal]) -> [Kategori] {
        var sira: [String] = []
        var gruplar: [String: [Kanal]] = [:]
        for k in liste {
            if gruplar[k.grup] == nil { sira.append(k.grup) }
            gruplar[k.grup, default: []].append(k)
        }
        return sira.map { Kategori(ad: $0, kanallar: gruplar[$0] ?? []) }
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
