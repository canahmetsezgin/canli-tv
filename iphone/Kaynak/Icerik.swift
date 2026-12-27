import Foundation

struct Bolum: Identifiable, Hashable, Sendable {
    var id: String { kanal.id }
    let kanal: Kanal
    let sezon: Int
    let no: Int
    let baslik: String
}

struct Dizi: Identifiable, Aranabilir {
    let id: String
    let ad: String
    let grup: String
    let logo: String?
    let kaynak: String
    /// Xtream dizilerinde bölümler dizi açılınca sunucudan istenir.
    let xtreamNo: String?
    var bolumler: [Bolum]
    let aramaAnahtari: String
}

struct Grup<Oge: Sendable>: Identifiable, Sendable {
    var id: String { ad }
    let ad: String
    var ogeler: [Oge]
}

struct GrupBilgi: Identifiable, Sendable {
    /// Gizleme ve çocuk modu ayarlarında saklanan kimlik.
    let id: String
    let ad: String
    let tur: Icerikler.Tur
    var sayi: Int
}

/// Tek bir kanal listesini canlı yayın, film ve dizi olarak ayırır.
struct Icerikler: Sendable {
    var canli: [Grup<Kanal>] = []
    var filmler: [Grup<Kanal>] = []
    var diziler: [Grup<Dizi>] = []
    var tumCanli: [Kanal] = []
    var tumFilmler: [Kanal] = []
    var tumDiziler: [Dizi] = []
    /// Gizlenenler dahil bütün kategoriler.
    var gruplar: [GrupBilgi] = []

    static let xtreamDizi = "xtream-dizi://"
    private static let uzantilar: Set<String> = ["mp4", "mkv", "avi", "mov", "m4v", "wmv", "mpg", "mpeg", "flv", "webm"]

    enum Tur: String, CaseIterable, Sendable { case canli = "Canlı TV", film = "Filmler", dizi = "Diziler" }

    static func grupKimligi(_ k: Kanal, _ t: Tur) -> String { k.kaynakKimligi + "|" + t.rawValue + "|" + k.grup }

    static func tur(_ k: Kanal) -> Tur {
        if k.adres.hasPrefix(xtreamDizi) { return .dizi }
        let yol = (k.adres.split(separator: "?", maxSplits: 1).first.map(String.init) ?? k.adres).lowercased()
        if yol.contains("/series/") { return .dizi }
        let uzanti = yol.split(separator: "/").last.flatMap { parca -> String? in
            guard let nokta = parca.lastIndex(of: ".") else { return nil }
            return String(parca[parca.index(after: nokta)...])
        }
        guard yol.contains("/movie/") || uzanti.map(uzantilar.contains) == true else { return .canli }
        return bolumAyir(k.ad) == nil ? .film : .dizi
    }

    private static let kaliplar: [NSRegularExpression] = [
        #"^(.*?)[\s._\-|:(\[]*\bS(\d{1,2})[\s._\-]*E(\d{1,4})"#,
        #"^(.*?)[\s._\-|:(\[]*(\d{1,2})\.?\s*Sezon[\s._\-|:,]*(\d{1,4})\.?\s*B[öo]l[üu]m"#,
        #"^(.*?)[\s._\-|:(\[]*()(\d{1,4})\.?\s*B[öo]l[üu]m"#
    ].map { try! NSRegularExpression(pattern: $0, options: .caseInsensitive) }

    static func bolumAyir(_ ad: String) -> (dizi: String, sezon: Int, no: Int)? {
        let alan = NSRange(ad.startIndex..., in: ad)
        for kalip in kaliplar {
            guard let m = kalip.firstMatch(in: ad, range: alan) else { continue }
            func parca(_ i: Int) -> String { Range(m.range(at: i), in: ad).map { String(ad[$0]) } ?? "" }
            let dizi = parca(1).trimmingCharacters(in: .whitespaces)
            guard !dizi.isEmpty, let no = Int(parca(3)) else { continue }
            return (dizi, Int(parca(2)) ?? 1, no)
        }
        return nil
    }

    /// `izinli` doluysa yalnızca o kategoriler kalır (çocuk modu).
    static func hesapla(_ kanallar: [Kanal], gizli: Set<String> = [], izinli: Set<String>? = nil,
                        kapali: Set<String> = []) -> Icerikler {
        var s = Icerikler()
        var sira: [String: Int] = [:]
        var grupSirasi: [String: Int] = [:]
        for k in kanallar {
            let t = tur(k)
            let g = grupKimligi(k, t)
            if let i = grupSirasi[g] { s.gruplar[i].sayi += 1 } else {
                grupSirasi[g] = s.gruplar.count
                s.gruplar.append(GrupBilgi(id: g, ad: k.grup, tur: t, sayi: 1))
            }
            if gizli.contains(g) || izinli?.contains(g) == false || kapali.contains(k.id) { continue }
            switch t {
            case .canli: s.tumCanli.append(k)
            case .film: s.tumFilmler.append(k)
            case .dizi:
                if k.adres.hasPrefix(xtreamDizi) {
                    s.tumDiziler.append(Dizi(id: k.id, ad: k.ad, grup: k.grup, logo: k.logo, kaynak: k.kaynakKimligi,
                                             xtreamNo: String(k.adres.dropFirst(xtreamDizi.count)),
                                             bolumler: [], aramaAnahtari: k.aramaAnahtari))
                    continue
                }
                let b = bolumAyir(k.ad) ?? (dizi: k.ad, sezon: 1, no: 1)
                let anahtar = k.kaynakKimligi + "|" + Metin.sade(b.dizi)
                let bolum = Bolum(kanal: k, sezon: b.sezon, no: b.no, baslik: "\(b.no). Bölüm")
                if let i = sira[anahtar] {
                    s.tumDiziler[i].bolumler.append(bolum)
                } else {
                    sira[anahtar] = s.tumDiziler.count
                    s.tumDiziler.append(Dizi(id: anahtar, ad: b.dizi, grup: k.grup, logo: k.logo,
                                             kaynak: k.kaynakKimligi, xtreamNo: nil, bolumler: [bolum],
                                             aramaAnahtari: Metin.sade(b.dizi)))
                }
            }
        }
        s.canli = grupla(s.tumCanli) { $0.grup }
        s.filmler = grupla(s.tumFilmler) { $0.grup }
        s.diziler = grupla(s.tumDiziler) { $0.grup }
        return s
    }

    private static func grupla<T: Sendable>(_ liste: [T], _ ad: (T) -> String) -> [Grup<T>] {
        var sira: [String: Int] = [:]
        var sonuc: [Grup<T>] = []
        for o in liste {
            let a = ad(o)
            if let i = sira[a] { sonuc[i].ogeler.append(o) } else {
                sira[a] = sonuc.count
                sonuc.append(Grup(ad: a, ogeler: [o]))
            }
        }
        return sonuc
    }

    /// Aynı adlı canlı kanallar; biri açılmazsa öteki denenir.
    static func yedekler(_ kanallar: [Kanal]) -> [String: [Kanal]] {
        Dictionary(grouping: kanallar.filter { tur($0) == .canli }) { Metin.kanalAnahtari($0.ad) }
            .filter { $0.value.count > 1 }
    }

    static func ara<T: Aranabilir>(_ liste: [T], _ metin: String) async -> [T] {
        let aranan = Metin.sade(metin.trimmingCharacters(in: .whitespaces))
        guard !aranan.isEmpty else { return [] }
        return await Task.detached {
            Array(liste.lazy.filter { $0.aramaAnahtari.contains(aranan) }.prefix(400))
        }.value
    }
}
