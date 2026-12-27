import Foundation

enum M3UOkuyucu {
    /// Listenin ilk satırında verilen yayın akışı adresi.
    static func epgAdresi(_ metin: String) -> String? {
        guard let ilk = metin.split(whereSeparator: \.isNewline).first.map(String.init), ilk.contains("#EXTM3U") else { return nil }
        let adres = ozellik("x-tvg-url", ilk) ?? ozellik("url-tvg", ilk)
        return adres?.split(separator: ",").first.map(String.init)
    }

    static func oku(_ metin: String, kaynak: String) -> [Kanal] {
        var sonuc: [Kanal] = []
        var gorulen = Set<String>()
        var ad: String?
        var grup: String?
        var logo: String?
        var ua: String?
        var ref: String?
        var epg: String?
        var gun: Int?
        var kalip: String?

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
                epg = ozellik("tvg-id", bilgi)
                kalip = ozellik("catchup-source", bilgi)
                gun = (ozellik("catchup-days", bilgi) ?? ozellik("timeshift", bilgi)).flatMap { Int($0) }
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
                                      logo: logo, adres: satir, userAgent: ua, referer: ref,
                                      epgID: epg, arsivGun: gun, arsivKalip: kalip)
                    if gorulen.insert(kanal.id).inserted { sonuc.append(kanal) }
                }
                ad = nil; grup = nil; logo = nil; ua = nil; ref = nil; epg = nil; gun = nil; kalip = nil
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
