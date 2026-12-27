import Foundation

protocol Aranabilir: Sendable { var aramaAnahtari: String { get } }

struct Kanal: Identifiable, Codable, Hashable, Aranabilir {
    let id: String
    let ad: String
    let grup: String
    let logo: String?
    let adres: String
    var userAgent: String?
    var referer: String?
    let aramaAnahtari: String
    /// Yayın akışındaki kimlik ve sunucunun sakladığı geçmiş gün sayısı.
    var epgID: String?
    var arsivGun: Int?
    var arsivKalip: String?
    /// Yalnızca Benim TV'm'deki kanallarda dolu olur.
    var ozelAd: String?
    var benimGrup: String?

    var gorunenAd: String { ozelAd ?? ad }
    var kaynakKimligi: String { String(id.prefix { $0 != "|" }) }

    init(kaynak: String, ad: String, grup: String, logo: String?, adres: String,
         userAgent: String? = nil, referer: String? = nil,
         epgID: String? = nil, arsivGun: Int? = nil, arsivKalip: String? = nil) {
        self.id = kaynak + "|" + adres
        self.ad = ad
        self.grup = grup
        self.logo = logo
        self.adres = adres
        self.userAgent = userAgent
        self.referer = referer
        self.aramaAnahtari = Metin.sade(ad)
        self.epgID = epgID
        self.arsivGun = arsivGun
        self.arsivKalip = arsivKalip
    }
}

enum KaynakTuru: String, Codable {
    case link, dosya, xtream
}

struct Kaynak: Identifiable, Codable, Hashable {
    var id = UUID().uuidString
    var ad: String
    var tur: KaynakTuru
    var adres = ""
    var kullanici = ""
    var sifre = ""
    /// Eski sürümden kalan listeler bir kez yeniden indirilir.
    var surum: Int?
    var epgAdresi: String?
    var bitis: Date?
    var enFazlaBaglanti: Int?

    static let guncelSurum = 3

    var kalanGun: Int? { bitis.map { Int(floor($0.timeIntervalSinceNow / 86400)) } }
}

enum Boyut: String, Codable, CaseIterable, Identifiable {
    case sigdir = "Sığdır", doldur = "Doldur", genis = "16:9", kare = "4:3"
    var id: String { rawValue }
}

struct Ayarlar: Codable, Equatable {
    /// Son açılan liste. Boşsa ilk liste açılır.
    var acikListe: String?
    var gizli: Set<String> = []
    var favoriler: Set<String> = []
    var boyut = Boyut.sigdir
    var arkaPlanSes = true
    var yedekYayin = true
    var kapaliGizle = false
    var cocukAcik = false
    var cocukPin: String?
    var cocukIzin: Set<String> = []
    var benimGruplar: [String] = []

    static let tumListeler = "tum"

    init() {}

    init(from d: Decoder) throws {
        let k = try d.container(keyedBy: CodingKeys.self)
        func al<T: Decodable>(_ a: CodingKeys, _ yoksa: T) -> T { ((try? k.decodeIfPresent(T.self, forKey: a)) ?? nil) ?? yoksa }
        acikListe = (try? k.decodeIfPresent(String.self, forKey: .acikListe)) ?? nil
        gizli = al(.gizli, [])
        favoriler = al(.favoriler, [])
        boyut = al(.boyut, .sigdir)
        arkaPlanSes = al(.arkaPlanSes, true)
        yedekYayin = al(.yedekYayin, true)
        kapaliGizle = al(.kapaliGizle, false)
        cocukAcik = al(.cocukAcik, false)
        cocukPin = (try? k.decodeIfPresent(String.self, forKey: .cocukPin)) ?? nil
        cocukIzin = al(.cocukIzin, [])
        benimGruplar = al(.benimGruplar, [])
    }
}

/// Bütün kişisel verinin tek dosyadaki kopyası.
struct Yedek: Codable {
    var surum = 1
    var kaynaklar: [Kaynak]
    var benimKanallar: [Kanal]
    var izlenenler: [Izleme]
    var ayarlar: Ayarlar
    /// Dosyadan eklenen listeler yeniden indirilemez; içerikleri yedeğe girer.
    var dosyaListeleri: [String: [Kanal]]
}

struct Program: Hashable, Codable, Sendable {
    let ad: String
    let bas: Date
    let son: Date
    var aciklama: String?
    /// Sunucunun kendi saatiyle başlangıç; geçmiş yayın adresinde kullanılır.
    var hamBas: String?
    var oran: Double { Date().timeIntervalSince(bas) / max(son.timeIntervalSince(bas), 1) }
}

/// Yarım kalan film ya da bölüm.
struct Izleme: Codable, Identifiable {
    var id: String { kanal.id }
    let kanal: Kanal
    let baslik: String
    let dizi: Bool
    var saniye: Double
    var toplam: Double
}

enum BenimTv {
    /// Liste yenilenince yayın adresleri değişebilir. Adresi kaybolan kanalı aynı adlı yenisiyle değiştirir.
    static func guncelle(_ secili: [Kanal], kaynak: String, yeni: [Kanal]) -> [Kanal] {
        let kimlikler = Dictionary(yeni.map { ($0.id, $0) }, uniquingKeysWith: { ilk, _ in ilk })
        let adlar = Dictionary(yeni.map { ($0.aramaAnahtari, $0) }, uniquingKeysWith: { ilk, _ in ilk })
        var gorulen = Set<String>()
        return secili.compactMap { k in
            var sonuc = k.kaynakKimligi == kaynak ? (kimlikler[k.id] ?? adlar[k.aramaAnahtari] ?? k) : k
            sonuc.ozelAd = k.ozelAd
            sonuc.benimGrup = k.benimGrup
            return gorulen.insert(sonuc.id).inserted ? sonuc : nil
        }
    }
}

enum Metin {
    /// "İçerik", "ıçerik" ve "icerik" aynı sonucu verir.
    static func sade(_ s: String) -> String {
        s.replacingOccurrences(of: "İ", with: "i")
            .replacingOccurrences(of: "ı", with: "i")
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US"))
    }

    private static let nitelikler: Set<String> = ["hd", "fhd", "uhd", "4k", "8k", "sd", "hq", "hevc", "h265", "h264", "x265",
                                                  "raw", "1080p", "720p", "tr", "turk", "turkiye", "yedek", "backup", "50fps", "60fps"]

    /// "TR: Kanal D FHD" ile "Kanal D (HD)" aynı kanal sayılır.
    static func kanalAnahtari(_ ad: String) -> String {
        let parcalar = sade(ad).components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        let oz = parcalar.filter { !nitelikler.contains($0) }
        return (oz.isEmpty ? parcalar : oz).joined(separator: " ")
    }

    /// Eski Türkçe listeler UTF-8 yerine Windows-1254 ile kaydedilmiş olabilir.
    static func coz(_ veri: Data) -> String {
        if let s = String(data: veri, encoding: .utf8) { return s }
        if let s = String(data: veri, encoding: .windowsCP1254) { return s }
        return String(decoding: veri, as: UTF8.self)
    }

    private static let saatBicimi: DateFormatter = {
        let b = DateFormatter()
        b.locale = Locale(identifier: "tr_TR")
        b.dateFormat = "HH:mm"
        return b
    }()

    static func saat(_ d: Date) -> String { saatBicimi.string(from: d) }

    static func sure(_ saniye: Double) -> String {
        let s = Int(max(saniye, 0))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
            : String(format: "%d:%02d", s / 60, s % 60)
    }
}

struct UygulamaHatasi: LocalizedError {
    let mesaj: String
    init(_ mesaj: String) { self.mesaj = mesaj }
    var errorDescription: String? { mesaj }
}
