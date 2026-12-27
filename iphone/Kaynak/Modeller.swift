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
    /// 1.0 sürümünde yoktu; boşsa liste film ve dizilerle birlikte bir kez yeniden indirilir.
    var surum: Int?

    static let guncelSurum = 2
}

struct Program: Hashable {
    let ad: String
    let bas: Date
    let son: Date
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
