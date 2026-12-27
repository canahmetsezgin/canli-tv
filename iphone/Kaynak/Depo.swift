import Foundation

@MainActor
final class Depo: ObservableObject {
    @Published private(set) var kaynaklar: [Kaynak] = []
    @Published private(set) var kategoriler: [Kategori] = []
    @Published private(set) var favoriler: [Kanal] = []
    @Published private(set) var yuklenen: String?
    @Published var hata: String?

    private var kanallar: [String: [Kanal]] = [:]
    private(set) var tumKanallar: [Kanal] = []
    private var favoriKimlikleri = Set<String>()

    init() {
        kaynaklar = Disk.oku("kaynaklar") ?? []
        favoriler = Disk.oku("favoriler") ?? []
        favoriKimlikleri = Set(favoriler.map(\.id))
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
        favoriler.removeAll { $0.id.hasPrefix(k.id + "|") }
        favoriKimlikleri = Set(favoriler.map(\.id))
        Disk.sil("liste-" + k.id)
        Disk.yaz(kaynaklar, "kaynaklar")
        Disk.yaz(favoriler, "favoriler")
        duzenle()
    }

    func favoriMi(_ k: Kanal) -> Bool { favoriKimlikleri.contains(k.id) }

    func favoriDegistir(_ k: Kanal) {
        if favoriKimlikleri.remove(k.id) != nil {
            favoriler.removeAll { $0.id == k.id }
        } else {
            favoriKimlikleri.insert(k.id)
            favoriler.append(k)
        }
        Disk.yaz(favoriler, "favoriler")
    }

    func favoriTasi(_ nereden: IndexSet, _ nereye: Int) {
        favoriler.move(fromOffsets: nereden, toOffset: nereye)
        Disk.yaz(favoriler, "favoriler")
    }

    private func duzenle() {
        tumKanallar = kaynaklar.flatMap { kanallar[$0.id] ?? [] }
        var sira: [String] = []
        var gruplar: [String: [Kanal]] = [:]
        for k in tumKanallar {
            if gruplar[k.grup] == nil { sira.append(k.grup) }
            gruplar[k.grup, default: []].append(k)
        }
        kategoriler = sira.map { Kategori(ad: $0, kanallar: gruplar[$0] ?? []) }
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
