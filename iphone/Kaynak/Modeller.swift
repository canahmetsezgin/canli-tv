import Foundation

struct Kanal: Identifiable, Codable, Hashable {
    let id: String
    let ad: String
    let grup: String
    let logo: String?
    let adres: String
    var userAgent: String?
    var referer: String?
    let aramaAnahtari: String

    var kaynakKimligi: String { String(id.prefix { $0 != "|" }) }

    init(kaynak: String, ad: String, grup: String, logo: String?, adres: String,
         userAgent: String? = nil, referer: String? = nil) {
        self.id = kaynak + "|" + adres
        self.ad = ad
        self.grup = grup
        self.logo = logo
        self.adres = adres
        self.userAgent = userAgent
        self.referer = referer
        self.aramaAnahtari = Metin.sade(ad)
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
}

struct Kategori: Identifiable, Hashable {
    var id: String { ad }
    let ad: String
    let kanallar: [Kanal]
}

struct KategoriYolu: Hashable {
    let kaynak: String?
    let ad: String
}

enum BenimTv {
    /// Liste yenilenince yayın adresleri değişebilir. Adresi kaybolan kanalı aynı adlı yenisiyle değiştirir.
    static func guncelle(_ secili: [Kanal], kaynak: String, yeni: [Kanal]) -> [Kanal] {
        let kimlikler = Dictionary(yeni.map { ($0.id, $0) }, uniquingKeysWith: { ilk, _ in ilk })
        let adlar = Dictionary(yeni.map { ($0.aramaAnahtari, $0) }, uniquingKeysWith: { ilk, _ in ilk })
        var gorulen = Set<String>()
        return secili.compactMap { k in
            let sonuc = k.kaynakKimligi == kaynak ? (kimlikler[k.id] ?? adlar[k.aramaAnahtari] ?? k) : k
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

    /// Eski Türkçe listeler UTF-8 yerine Windows-1254 ile kaydedilmiş olabilir.
    static func coz(_ veri: Data) -> String {
        if let s = String(data: veri, encoding: .utf8) { return s }
        if let s = String(data: veri, encoding: .windowsCP1254) { return s }
        return String(decoding: veri, as: UTF8.self)
    }
}

struct UygulamaHatasi: LocalizedError {
    let mesaj: String
    init(_ mesaj: String) { self.mesaj = mesaj }
    var errorDescription: String? { mesaj }
}
