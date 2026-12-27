import Foundation

enum Yukleyici {
    static let userAgent = "VLC/3.0.20 LibVLC/3.0.20"

    static func yukle(_ k: Kaynak) async throws -> [Kanal] {
        switch k.tur {
        case .link:
            guard let url = URL(string: k.adres) else { throw UygulamaHatasi("Liste linki geçersiz.") }
            let metin = Metin.coz(try await indir(url))
            return try dogrula(M3UOkuyucu.oku(metin, kaynak: k.id))
        case .dosya:
            throw UygulamaHatasi("Dosyadan eklenen liste yenilenemez. Yeni dosyayı tekrar ekle.")
        case .xtream:
            return try dogrula(try await xtream(k))
        }
    }

    static func dogrula(_ kanallar: [Kanal]) throws -> [Kanal] {
        if kanallar.isEmpty { throw UygulamaHatasi("Bu listede kanal bulunamadı.") }
        return kanallar
    }

    private static func indir(_ url: URL) async throws -> Data {
        var istek = URLRequest(url: url, timeoutInterval: 60)
        istek.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        istek.cachePolicy = .reloadIgnoringLocalCacheData
        let veri: Data
        let yanit: URLResponse
        do {
            (veri, yanit) = try await URLSession.shared.data(for: istek)
        } catch let hata as URLError {
            switch hata.code {
            case .notConnectedToInternet: throw UygulamaHatasi("İnternet bağlantısı yok.")
            case .timedOut: throw UygulamaHatasi("Sunucu yanıt vermedi.")
            default: throw UygulamaHatasi("Sunucuya ulaşılamadı. Adresi kontrol et.")
            }
        }
        if let http = yanit as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            if [401, 403].contains(http.statusCode) {
                throw UygulamaHatasi("Sunucu girişi reddetti. Bilgileri veya aboneliği kontrol et.")
            }
            throw UygulamaHatasi("Sunucu hata verdi (\(http.statusCode)).")
        }
        return veri
    }

    // MARK: Xtream

    static func sunucu(_ ham: String) -> String {
        var s = ham.trimmingCharacters(in: .whitespacesAndNewlines)
        if !s.contains("://") { s = "http://" + s }
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }

    private static func kodla(_ s: String) -> String {
        var izinli = CharacterSet.alphanumerics
        izinli.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: izinli) ?? s
    }

    private static func xtream(_ k: Kaynak) async throws -> [Kanal] {
        let kok = sunucu(k.adres)
        let kul = kodla(k.kullanici), sif = kodla(k.sifre)

        func iste(_ islem: String?) async throws -> Any {
            let ek = islem.map { "&action=" + $0 } ?? ""
            guard let url = URL(string: "\(kok)/player_api.php?username=\(kul)&password=\(sif)\(ek)") else {
                throw UygulamaHatasi("Sunucu adresi geçersiz.")
            }
            guard let json = try? JSONSerialization.jsonObject(with: try await indir(url)) else {
                throw UygulamaHatasi("Sunucu beklenen yanıtı vermedi. Adres ve port doğru mu?")
            }
            return json
        }

        let giris = try await iste(nil) as? [String: Any]
        guard let bilgi = giris?["user_info"] as? [String: Any], yazi(bilgi["auth"]) != "0" else {
            throw UygulamaHatasi("Kullanıcı adı veya şifre hatalı.")
        }

        var adlar: [String: String] = [:]
        for c in try await iste("get_live_categories") as? [[String: Any]] ?? [] {
            if let id = yazi(c["category_id"]) { adlar[id] = yazi(c["category_name"]) }
        }
        var gorulen = Set<String>()
        return (try await iste("get_live_streams") as? [[String: Any]] ?? []).compactMap { y in
            guard let id = yazi(y["stream_id"]), gorulen.insert(id).inserted else { return nil }
            return Kanal(kaynak: k.id, ad: yazi(y["name"]) ?? "Kanal \(id)",
                         grup: yazi(y["category_id"]).flatMap { adlar[$0] } ?? "Diğer",
                         logo: yazi(y["stream_icon"]),
                         adres: "\(kok)/live/\(kul)/\(sif)/\(id).ts")
        }
    }

    /// Sunucular aynı alanı kimi zaman sayı, kimi zaman yazı olarak gönderir.
    private static func yazi(_ d: Any?) -> String? {
        if let s = d as? String { return s.isEmpty ? nil : s }
        if let n = d as? NSNumber { return n.stringValue }
        return nil
    }
}
