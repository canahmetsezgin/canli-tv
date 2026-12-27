import Foundation

enum Yukleyici {
    static let userAgent = "VLC/3.0.20 LibVLC/3.0.20"

    static func yukle(_ k: Kaynak) async throws -> (kaynak: Kaynak, kanallar: [Kanal]) {
        switch k.tur {
        case .link:
            guard let url = URL(string: k.adres) else { throw UygulamaHatasi("Liste linki geçersiz.") }
            let metin = Metin.coz(try await indir(url))
            var yeni = k
            if yeni.epgAdresi == nil { yeni.epgAdresi = M3UOkuyucu.epgAdresi(metin) }
            return (yeni, try dogrula(M3UOkuyucu.oku(metin, kaynak: k.id)))
        case .dosya:
            throw UygulamaHatasi("Dosyadan eklenen liste yenilenemez. Yeni dosyayı tekrar ekle.")
        case .xtream:
            let s = try await xtream(k)
            return (s.kaynak, try dogrula(s.kanallar))
        }
    }

    static func dogrula(_ kanallar: [Kanal]) throws -> [Kanal] {
        if kanallar.isEmpty { throw UygulamaHatasi("Bu listede kanal bulunamadı.") }
        return kanallar
    }

    static func indir(_ url: URL) async throws -> Data {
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

    private static func iste(_ k: Kaynak, _ islem: String?) async throws -> Any {
        let ek = islem.map { "&action=" + $0 } ?? ""
        let adres = "\(sunucu(k.adres))/player_api.php?username=\(kodla(k.kullanici))&password=\(kodla(k.sifre))\(ek)"
        guard let url = URL(string: adres) else { throw UygulamaHatasi("Sunucu adresi geçersiz.") }
        guard let json = try? JSONSerialization.jsonObject(with: try await indir(url)) else {
            throw UygulamaHatasi("Sunucu beklenen yanıtı vermedi. Adres ve port doğru mu?")
        }
        return json
    }

    private static func xtream(_ k: Kaynak) async throws -> (kaynak: Kaynak, kanallar: [Kanal]) {
        let kok = sunucu(k.adres), kimlik = "\(kodla(k.kullanici))/\(kodla(k.sifre))"
        let giris = try await iste(k, nil) as? [String: Any]
        guard let bilgi = giris?["user_info"] as? [String: Any], yazi(bilgi["auth"]) != "0" else {
            throw UygulamaHatasi("Kullanıcı adı veya şifre hatalı.")
        }
        var yeni = k
        yeni.bitis = yazi(bilgi["exp_date"]).flatMap { Double($0) }.map { Date(timeIntervalSince1970: $0) }
        yeni.enFazlaBaglanti = yazi(bilgi["max_connections"]).flatMap { Int($0) }

        func bolum(_ kategori: String, _ liste: String, _ no: String, _ resim: String,
                   _ adres: ([String: Any], String) -> String) async throws -> [Kanal] {
            var adlar: [String: String] = [:]
            for c in try await iste(k, kategori) as? [[String: Any]] ?? [] {
                if let id = yazi(c["category_id"]) { adlar[id] = yazi(c["category_name"]) }
            }
            var gorulen = Set<String>()
            return (try await iste(k, liste) as? [[String: Any]] ?? []).compactMap { y in
                guard let id = yazi(y[no]), gorulen.insert(id).inserted else { return nil }
                return Kanal(kaynak: k.id, ad: yazi(y["name"]) ?? id,
                             grup: yazi(y["category_id"]).flatMap { adlar[$0] } ?? "Diğer",
                             logo: yazi(y[resim]), adres: adres(y, id), epgID: yazi(y["epg_channel_id"]),
                             arsivGun: yazi(y["tv_archive"]) == "1"
                                ? yazi(y["tv_archive_duration"]).flatMap { Int($0) } ?? 1 : nil)
            }
        }

        let canli = try await bolum("get_live_categories", "get_live_streams", "stream_id", "stream_icon") { _, id in
            "\(kok)/live/\(kimlik)/\(id).ts"
        }
        // Film ya da dizi vermeyen sunucularda canlı kanallar yine yüklenir.
        let filmler = (try? await bolum("get_vod_categories", "get_vod_streams", "stream_id", "stream_icon") { y, id in
            "\(kok)/movie/\(kimlik)/\(id).\(yazi(y["container_extension"]) ?? "mp4")"
        }) ?? []
        let diziler = (try? await bolum("get_series_categories", "get_series", "series_id", "cover") { _, id in
            Icerikler.xtreamDizi + id
        }) ?? []
        return (yeni, canli + filmler + diziler)
    }

    static func diziDetayi(_ k: Kaynak, no: String) async throws -> (ozet: String?, bolumler: [Bolum]) {
        let json = try await iste(k, "get_series_info&series_id=" + no) as? [String: Any]
        let ozet = yazi((json?["info"] as? [String: Any])?["plot"])
        var ham: [(String?, [[String: Any]])] = []
        if let d = json?["episodes"] as? [String: Any] {
            ham = d.map { ($0.key, $0.value as? [[String: Any]] ?? []) }
        } else if let d = json?["episodes"] as? [[[String: Any]]] {
            ham = d.map { (nil, $0) }
        }
        let kok = "\(sunucu(k.adres))/series/\(kodla(k.kullanici))/\(kodla(k.sifre))/"
        var bolumler: [Bolum] = []
        for (anahtar, liste) in ham {
            for (i, b) in liste.enumerated() {
                guard let id = yazi(b["id"]) else { continue }
                let sezon = (yazi(b["season"]) ?? anahtar).flatMap { Int($0) } ?? 1
                let sira = yazi(b["episode_num"]).flatMap { Int($0) } ?? i + 1
                let ad = yazi(b["title"]) ?? "\(sira). Bölüm"
                let kanal = Kanal(kaynak: k.id, ad: ad, grup: "", logo: nil,
                                  adres: kok + id + "." + (yazi(b["container_extension"]) ?? "mp4"))
                bolumler.append(Bolum(kanal: kanal, sezon: sezon, no: sira, baslik: ad))
            }
        }
        return (ozet, bolumler)
    }

    private static func yayinNo(_ kanal: Kanal) -> String? {
        kanal.adres.split(separator: "/").last?.split(separator: ".").first.map(String.init)
    }

    static func filmOzeti(_ k: Kaynak, _ film: Kanal) async -> String? {
        guard k.tur == .xtream, let no = yayinNo(film) else { return nil }
        let json = try? await iste(k, "get_vod_info&vod_id=" + no) as? [String: Any]
        let bilgi = json?["info"] as? [String: Any]
        return yazi(bilgi?["plot"]) ?? yazi(bilgi?["description"])
    }

    static func programlar(_ k: Kaynak, _ kanal: Kanal) async -> [Program] {
        guard k.tur == .xtream, let no = yayinNo(kanal) else { return [] }
        let json = try? await iste(k, "get_short_epg&limit=4&stream_id=" + no) as? [String: Any]
        return programlariOku(json).filter { $0.son > Date() }
    }

    static func epgAdresi(_ k: Kaynak) -> URL? {
        if let a = k.epgAdresi, !a.isEmpty { return URL(string: a) }
        guard k.tur == .xtream else { return nil }
        return URL(string: "\(sunucu(k.adres))/xmltv.php?username=\(kodla(k.kullanici))&password=\(kodla(k.sifre))")
    }

    /// Geçmiş günler dahil bütün akış.
    static func tamAkis(_ k: Kaynak, _ kanal: Kanal) async -> [Program] {
        guard k.tur == .xtream, let no = yayinNo(kanal) else { return [] }
        let json = try? await iste(k, "get_simple_data_table&stream_id=" + no) as? [String: Any]
        return programlariOku(json)
    }

    private static func programlariOku(_ json: [String: Any]?) -> [Program] {
        (json?["epg_listings"] as? [[String: Any]] ?? []).compactMap { p in
            func cozulmus(_ a: String) -> String? {
                yazi(p[a]).map { h in Data(base64Encoded: h).flatMap { String(data: $0, encoding: .utf8) } ?? h }
            }
            guard let ad = cozulmus("title"),
                  let bas = yazi(p["start_timestamp"]).flatMap({ Double($0) }),
                  let son = yazi(p["stop_timestamp"]).flatMap({ Double($0) }), son > bas else { return nil }
            let a = cozulmus("description")
            return Program(ad: ad, bas: Date(timeIntervalSince1970: bas), son: Date(timeIntervalSince1970: son),
                           aciklama: a?.isEmpty == false ? a : nil, hamBas: yazi(p["start"]))
        }.sorted { $0.bas < $1.bas }
    }

    /// Biten programın sunucudaki kaydı; sunucu saklamıyorsa nil.
    static func arsivAdresi(_ k: Kaynak, _ kanal: Kanal, _ p: Program) -> String? {
        guard let gun = kanal.arsivGun, gun > 0, p.bas > Date().addingTimeInterval(-Double(gun) * 86400) else { return nil }
        let sure = Int(p.son.timeIntervalSince(p.bas))
        if k.tur == .xtream {
            guard let no = yayinNo(kanal), let ham = p.hamBas, ham.count >= 16 else { return nil }
            let gunu = ham.prefix(10), saat = ham.dropFirst(11).prefix(5).replacingOccurrences(of: ":", with: "-")
            return "\(sunucu(k.adres))/timeshift/\(kodla(k.kullanici))/\(kodla(k.sifre))/\(sure / 60)/\(gunu):\(saat)/\(no).ts"
        }
        guard var a = kanal.arsivKalip else { return nil }
        let bas = String(Int(p.bas.timeIntervalSince1970)), son = String(Int(p.son.timeIntervalSince1970))
        for (yer, deger) in [("${start}", bas), ("{start}", bas), ("{utc}", bas), ("${end}", son), ("{end}", son), ("{utcend}", son),
                             ("${timestamp}", String(Int(Date().timeIntervalSince1970))),
                             ("{lutc}", String(Int(Date().timeIntervalSince1970))),
                             ("${duration}", String(sure)), ("{duration}", String(sure))] {
            a = a.replacingOccurrences(of: yer, with: deger)
        }
        return a.contains("://") ? a : kanal.adres + a
    }

    /// Yayının ilk baytlarını ister; görüntü yerine hata ya da web sayfası gelirse kapalı sayar.
    static func yayinAcikMi(_ k: Kanal) async -> Bool {
        guard let url = URL(string: k.adres), let s = url.scheme, s.hasPrefix("http") else { return true }
        var istek = URLRequest(url: url, timeoutInterval: 10)
        istek.setValue(k.userAgent ?? userAgent, forHTTPHeaderField: "User-Agent")
        if let r = k.referer { istek.setValue(r, forHTTPHeaderField: "Referer") }
        do {
            let (akis, yanit) = try await URLSession.shared.bytes(for: istek)
            defer { akis.task.cancel() }
            guard let h = yanit as? HTTPURLResponse, (200..<300).contains(h.statusCode),
                  h.mimeType?.hasPrefix("text/html") != true else { return false }
            for try await _ in akis { return true }
            return false
        } catch { return false }
    }

    /// Sunucular aynı alanı kimi zaman sayı, kimi zaman yazı olarak gönderir.
    private static func yazi(_ d: Any?) -> String? {
        if let s = d as? String { return s.isEmpty ? nil : s }
        if let n = d as? NSNumber { return n.stringValue }
        return nil
    }
}
