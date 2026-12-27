import SwiftUI

@MainActor
final class Depo: ObservableObject {
    @Published private(set) var kaynaklar: [Kaynak] = []
    @Published private(set) var benimKanallar: [Kanal] = []
    @Published private(set) var izlenenler: [Izleme] = []
    @Published private(set) var sonKanallar: [Kanal] = []
    @Published private(set) var icerikler: [String: Icerikler] = [:]
    @Published private(set) var favoriFilmler: [Kanal] = []
    @Published private(set) var favoriDiziler: [Dizi] = []
    @Published private(set) var hazirlaniyor = true
    @Published private(set) var yuklenen: String?
    @Published var hata: String?
    @Published var ayar = Ayarlar() {
        didSet {
            guard ayar != oldValue else { return }
            Disk.yaz(ayar, "ayarlar")
            if ayar.gizli != oldValue.gizli || ayar.cocukAcik != oldValue.cocukAcik || ayar.cocukIzin != oldValue.cocukIzin
                || ayar.kapaliGizle != oldValue.kapaliGizle {
                Task { await duzenle() }
            } else if ayar.favoriler != oldValue.favoriler || ayar.acikListe != oldValue.acikListe {
                favorileriBul()
            }
        }
    }

    /// Taramada ya da izlerken açılmadığı görülen kanallar.
    @Published private(set) var kapali = Set<String>()

    private(set) var kanallar: [String: [Kanal]] = [:]
    private var kapaliDegisti = false
    private var yedekDizini: [String: [Kanal]] = [:]
    private var seciliKimlikler = Set<String>()
    private var duzenlemeNo = 0

    init() {
        ayar = Disk.oku("ayarlar") ?? Ayarlar()
        kaynaklar = Disk.oku("kaynaklar") ?? []
        // Dosya adı 1.0 sürümünden kaldı; değişirse eski favoriler kaybolur.
        benimKanallar = Disk.oku("favoriler") ?? []
        izlenenler = Disk.oku("izlenenler") ?? []
        sonKanallar = Disk.oku("sonkanallar") ?? []
        kapali = Disk.oku("kapali") ?? []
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

    // MARK: Açık liste

    /// nil ise bütün listeler birlikte gösterilir.
    var seciliListe: String? {
        get {
            if kaynaklar.count < 2 || ayar.acikListe == Ayarlar.tumListeler { return nil }
            return kaynaklar.first { $0.id == ayar.acikListe }?.id ?? kaynaklar.first?.id
        }
        set { ayar.acikListe = newValue ?? Ayarlar.tumListeler }
    }

    var icerik: Icerikler { icerikler[seciliListe ?? ""] ?? Icerikler() }

    func sayilar(_ k: Kaynak) -> String {
        guard let i = icerikler[k.id] else { return "\(kanallar[k.id]?.count ?? 0) kayıt" }
        var p = ["\(i.tumCanli.count) kanal"]
        if !i.tumFilmler.isEmpty { p.append("\(i.tumFilmler.count) film") }
        if !i.tumDiziler.isEmpty { p.append("\(i.tumDiziler.count) dizi") }
        return p.joined(separator: ", ")
    }

    /// Gizlenenler dahil bütün canlı kanallar.
    func canliKanallar(_ id: String) -> [Kanal] { (kanallar[id] ?? []).filter { Icerikler.tur($0) == .canli } }

    func kaynak(_ id: String) -> Kaynak? { kaynaklar.first { $0.id == id } }

    /// Birden çok liste varsa kanalın hangi listeden geldiğini verir.
    func listeAdi(_ k: Kanal) -> String? {
        kaynaklar.count > 1 ? kaynak(k.kaynakKimligi)?.ad : nil
    }

    /// Başarılıysa true döner; hata varsa `hata` alanına yazar.
    func ekle(_ yeni: Kaynak, dosya: Data? = nil, sessiz: Bool = false) async -> Bool {
        yuklenen = yeni.id
        defer { yuklenen = nil }
        do {
            let gelen: (kaynak: Kaynak, kanallar: [Kanal])
            if let dosya {
                gelen = try await Task.detached {
                    (yeni, try Yukleyici.dogrula(M3UOkuyucu.oku(Metin.coz(dosya), kaynak: yeni.id)))
                }.value
            } else {
                gelen = try await Task.detached { try await Yukleyici.yukle(yeni) }.value
            }
            var k = gelen.kaynak
            k.surum = Kaynak.guncelSurum
            if let i = kaynaklar.firstIndex(where: { $0.id == k.id }) {
                k.ad = kaynaklar[i].ad
                kaynaklar[i] = k
            } else {
                kaynaklar.append(k)
                ayar.acikListe = k.id
            }
            kanallar[k.id] = gelen.kanallar
            Disk.yaz(kaynaklar, "kaynaklar")
            Disk.yaz(gelen.kanallar, "liste-" + k.id)
            benimKaydet(BenimTv.guncelle(benimKanallar, kaynak: k.id, yeni: gelen.kanallar))
            await duzenle()
            return true
        } catch {
            if !sessiz { hata = error.localizedDescription }
            return false
        }
    }

    func degistir(_ k: Kaynak) {
        guard let i = kaynaklar.firstIndex(where: { $0.id == k.id }) else { return }
        kaynaklar[i] = k
        Disk.yaz(kaynaklar, "kaynaklar")
    }

    func sil(_ k: Kaynak) {
        kaynaklar.removeAll { $0.id == k.id }
        kanallar[k.id] = nil
        benimKaydet(benimKanallar.filter { $0.kaynakKimligi != k.id })
        izlenenler.removeAll { $0.kanal.kaynakKimligi == k.id }
        sonKanallar.removeAll { $0.kaynakKimligi == k.id }
        Disk.yaz(izlenenler, "izlenenler")
        Disk.yaz(sonKanallar, "sonkanallar")
        Disk.sil("liste-" + k.id)
        Disk.yaz(kaynaklar, "kaynaklar")
        ayar.gizli = ayar.gizli.filter { !$0.hasPrefix(k.id + "|") }
        Task { await duzenle() }
    }

    // MARK: Benim TV'm

    func benimMi(_ k: Kanal) -> Bool { seciliKimlikler.contains(k.id) }

    func benimDegistir(_ k: Kanal, grup: String? = nil) {
        if benimMi(k) { benimKaydet(benimKanallar.filter { $0.id != k.id }); return }
        var yeni = k
        yeni.benimGrup = grup
        benimKaydet(benimKanallar + [yeni])
    }

    func benimGuncelle(_ k: Kanal) { benimKaydet(benimKanallar.map { $0.id == k.id ? k : $0 }) }

    /// Yalnızca `gorunen` kanallar taşınır; öteki gruptakiler yerinde kalır.
    func benimTasi(_ gorunen: [Kanal], _ nereden: IndexSet, _ nereye: Int) {
        var l = gorunen
        l.move(fromOffsets: nereden, toOffset: nereye)
        let kimlikler = Set(gorunen.map(\.id))
        var sira = l.makeIterator()
        benimKaydet(benimKanallar.map { kimlikler.contains($0.id) ? (sira.next() ?? $0) : $0 })
    }

    func benimSil(_ silinen: [Kanal]) {
        let kimlikler = Set(silinen.map(\.id))
        benimKaydet(benimKanallar.filter { !kimlikler.contains($0.id) })
    }

    private func benimKaydet(_ l: [Kanal]) {
        benimKanallar = l
        seciliKimlikler = Set(l.map(\.id))
        Disk.yaz(l, "favoriler")
    }

    // MARK: İzleme geçmişi

    func izleme(_ k: Kanal) -> Izleme? { izlenenler.first { $0.id == k.id } }

    func izlemeKaydet(_ i: Izleme) {
        izlenenler.removeAll { $0.id == i.id }
        if i.saniye > 30, i.toplam > 0, i.saniye / i.toplam < 0.95 { izlenenler.insert(i, at: 0) }
        izlenenler = Array(izlenenler.prefix(40))
        Disk.yaz(izlenenler, "izlenenler")
    }

    func kanalIzlendi(_ k: Kanal) {
        sonKanallar = Array(([k] + sonKanallar.filter { $0.id != k.id }).prefix(30))
        Disk.yaz(sonKanallar, "sonkanallar")
    }

    var sonIzlenenler: [Kanal] {
        let s = seciliListe
        return sonKanallar.filter { (s == nil || $0.kaynakKimligi == s) && izinli($0) }
    }

    // MARK: Çocuk modu

    /// Çocuk modunda yalnızca izin verilen kategorilerdeki kanallar açılabilir.
    func izinli(_ k: Kanal) -> Bool {
        !ayar.cocukAcik || ayar.cocukIzin.contains(Icerikler.grupKimligi(k, Icerikler.tur(k)))
    }
    var gorunenBenim: [Kanal] { ayar.cocukAcik ? benimKanallar.filter(izinli) : benimKanallar }
    var gorunenIzlenenler: [Izleme] { ayar.cocukAcik ? izlenenler.filter { izinli($0.kanal) } : izlenenler }

    // MARK: Açılmayan kanallar ve yedek yayın

    func durumKaydet(_ k: Kanal, acik: Bool) {
        guard acik == kapali.contains(k.id) else { return }
        if acik { kapali.remove(k.id) } else { kapali.insert(k.id) }
        kapaliDegisti = true
    }

    func kapaliKaydet() {
        guard kapaliDegisti else { return }
        kapaliDegisti = false
        Disk.yaz(kapali, "kapali")
        if ayar.kapaliGizle { Task { await duzenle() } }
    }

    func yedekler(_ k: Kanal) -> [Kanal] {
        guard ayar.yedekYayin else { return [] }
        return (yedekDizini[Metin.kanalAnahtari(k.ad)] ?? []).filter { $0.id != k.id }
            .sorted { !kapali.contains($0.id) && kapali.contains($1.id) }
    }

    // MARK: Benim TV'm grupları

    func grupEkle(_ ad: String) {
        let a = ad.trimmingCharacters(in: .whitespaces)
        if !a.isEmpty, !ayar.benimGruplar.contains(a) { ayar.benimGruplar.append(a) }
    }

    func grupDegistir(_ eski: String, _ yeni: String?) {
        let y = yeni?.trimmingCharacters(in: .whitespaces)
        if y?.isEmpty == true || y == eski { return }
        if let y, !ayar.benimGruplar.contains(y) { ayar.benimGruplar = ayar.benimGruplar.map { $0 == eski ? y : $0 } }
        else { ayar.benimGruplar.removeAll { $0 == eski } }
        benimKaydet(benimKanallar.map { k in
            guard k.benimGrup == eski else { return k }
            var d = k
            d.benimGrup = y
            return d
        })
    }

    // MARK: Film ve dizi favorileri

    /// Ad üzerinden saklanır; liste yenilenip adres değişince favori kaybolmaz.
    private func favoriKimligi(_ kaynak: String, _ ad: String) -> String { kaynak + "|" + ad }

    func favoriMi(_ k: Kanal) -> Bool { ayar.favoriler.contains(favoriKimligi(k.kaynakKimligi, k.aramaAnahtari)) }
    func favoriMi(_ d: Dizi) -> Bool { ayar.favoriler.contains(favoriKimligi(d.kaynak, d.aramaAnahtari)) }
    func favoriDegistir(_ k: Kanal) { favoriDegistir(favoriKimligi(k.kaynakKimligi, k.aramaAnahtari)) }
    func favoriDegistir(_ d: Dizi) { favoriDegistir(favoriKimligi(d.kaynak, d.aramaAnahtari)) }

    private func favoriDegistir(_ id: String) {
        if ayar.favoriler.remove(id) == nil { ayar.favoriler.insert(id) }
    }

    private func favorileriBul() {
        let i = icerik
        favoriFilmler = ayar.favoriler.isEmpty ? [] : i.tumFilmler.filter(favoriMi)
        favoriDiziler = ayar.favoriler.isEmpty ? [] : i.tumDiziler.filter(favoriMi)
    }

    // MARK: Yedek

    func yedekVerisi() -> Data? {
        let dosyalar = kaynaklar.filter { $0.tur == .dosya }.map(\.id)
        return try? JSONEncoder().encode(Yedek(
            kaynaklar: kaynaklar, benimKanallar: benimKanallar, izlenenler: izlenenler, ayarlar: ayar,
            dosyaListeleri: kanallar.filter { dosyalar.contains($0.key) }))
    }

    /// Telefondaki her şeyi yedektekiyle değiştirir, sonra listeleri indirir.
    func yedektenAl(_ veri: Data) async -> Bool {
        guard let y = try? JSONDecoder().decode(Yedek.self, from: veri) else {
            hata = "Bu dosya bir Canlı TV yedeği değil."
            return false
        }
        for k in kaynaklar { Disk.sil("liste-" + k.id) }
        kaynaklar = y.kaynaklar
        kanallar = y.dosyaListeleri
        for (id, l) in kanallar { Disk.yaz(l, "liste-" + id) }
        izlenenler = y.izlenenler
        benimKaydet(y.benimKanallar)
        ayar = y.ayarlar
        Disk.yaz(kaynaklar, "kaynaklar")
        Disk.yaz(izlenenler, "izlenenler")
        await duzenle()
        var tamam = true
        for k in kaynaklar where k.tur != .dosya { tamam = await ekle(k) && tamam }
        return tamam
    }

    private func duzenle() async {
        duzenlemeNo += 1
        let no = duzenlemeNo
        let hepsi = kaynaklar.map { ($0.id, kanallar[$0.id] ?? []) }
        let gizli = ayar.gizli
        let izinli = ayar.cocukAcik ? ayar.cocukIzin : nil
        let kapaliOlan = ayar.kapaliGizle ? kapali : []
        let sonuc = await Task.detached {
            let yedek = Icerikler.yedekler(hepsi.flatMap { $0.1 })
            var s = ["": Icerikler.hesapla(hepsi.flatMap { $0.1 }, gizli: gizli, izinli: izinli, kapali: kapaliOlan)]
            for (id, liste) in hepsi {
                s[id] = hepsi.count == 1 ? s[""] : Icerikler.hesapla(liste, gizli: gizli, izinli: izinli, kapali: kapaliOlan)
            }
            return (s, yedek)
        }.value
        guard no == duzenlemeNo else { return }
        icerikler = sonuc.0
        yedekDizini = sonuc.1
        favorileriBul()
    }
}
