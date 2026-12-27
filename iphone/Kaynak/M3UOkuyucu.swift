import Foundation

enum M3UOkuyucu {
    static func oku(_ metin: String, kaynak: String) -> [Kanal] {
        var sonuc: [Kanal] = []
        var gorulen = Set<String>()
        var ad: String?
        var grup: String?
        var logo: String?
        var ua: String?
        var ref: String?

        for ham in metin.split(whereSeparator: \.isNewline) {
            let satir = ham.trimmingCharacters(in: CharacterSet(charactersIn: "\u{FEFF}").union(.whitespaces))
            if satir.isEmpty { continue }

            if satir.hasPrefix("#EXTINF") {
                let (bilgi, baslik) = ayir(satir)
                ad = baslik.isEmpty ? ozellik("tvg-name", bilgi) : baslik
                grup = ozellik("group-title", bilgi)
                logo = ozellik("tvg-logo", bilgi)
                ua = ozellik("user-agent", bilgi) ?? ozellik("http-user-agent", bilgi)
                ref = nil
            } else if satir.hasPrefix("#EXTGRP:") {
                if grup == nil { grup = String(satir.dropFirst(8)).trimmingCharacters(in: .whitespaces) }
            } else if satir.hasPrefix("#EXTVLCOPT:") {
                let secenek = String(satir.dropFirst(11))
                if secenek.hasPrefix("http-user-agent=") { ua = String(secenek.dropFirst(16)) }
                if secenek.hasPrefix("http-referrer=") { ref = String(secenek.dropFirst(14)) }
            } else if satir.hasPrefix("#") {
                continue
            } else {
                if satir.contains("://") {
                    // Aynı kategori virgül/noktalı virgülle birden çok yazılmışsa ilkini kullan.
                    let g = (grup ?? "").split(separator: ";").first.map(String.init) ?? ""
                    let kanal = Kanal(kaynak: kaynak, ad: ad ?? satir, grup: g.isEmpty ? "Diğer" : g,
                                      logo: logo, adres: satir, userAgent: ua, referer: ref)
                    if gorulen.insert(kanal.id).inserted { sonuc.append(kanal) }
                }
                ad = nil; grup = nil; logo = nil; ua = nil; ref = nil
            }
        }
        return sonuc
    }

    /// Kanal adı, tırnak dışındaki ilk virgülden sonra başlar.
    private static func ayir(_ satir: String) -> (String, String) {
        var tirnak = false
        for i in satir.indices {
            let c = satir[i]
            if c == "\"" { tirnak.toggle() }
            if c == "," && !tirnak {
                let baslik = satir[satir.index(after: i)...].trimmingCharacters(in: .whitespaces)
                return (String(satir[..<i]), baslik)
            }
        }
        return (satir, "")
    }

    private static func ozellik(_ anahtar: String, _ s: String) -> String? {
        guard let bas = s.range(of: " " + anahtar + "=\"", options: .caseInsensitive),
              let son = s.range(of: "\"", range: bas.upperBound..<s.endIndex) else { return nil }
        let deger = s[bas.upperBound..<son.lowerBound].trimmingCharacters(in: .whitespaces)
        return deger.isEmpty ? nil : deger
    }
}
