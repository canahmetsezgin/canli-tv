import Foundation
import SwiftUI

/// XMLTV dosyasını okur; yalnızca listedeki kanalların yakın zamanlı programlarını tutar.
final class XmltvOkuyucu: NSObject, XMLParserDelegate {
    struct Tablo: Codable {
        var tarih = Date()
        var programlar: [String: [Program]] = [:]
        /// Kanal adından yayın akışı kimliğine; kimliği olmayan listeler için.
        var adlar: [String: String] = [:]
    }

    private let kimlikler: Set<String>
    private let adlar: Set<String>
    private let bas: Date, son: Date
    private var tablo = Tablo()
    private var ilgili = Set<String>()
    private var kanal: String?
    private var program: (kanal: String, bas: Date, son: Date)?
    private var baslik = "", aciklama = "", metin = ""

    private init(kimlikler: Set<String>, adlar: Set<String>, simdi: Date) {
        self.kimlikler = kimlikler
        self.adlar = adlar
        bas = simdi.addingTimeInterval(-6 * 3600)
        son = simdi.addingTimeInterval(48 * 3600)
        ilgili = kimlikler
    }

    static func oku(_ veri: Data, kanallar: [Kanal], simdi: Date = Date()) -> Tablo {
        let o = XmltvOkuyucu(kimlikler: Set(kanallar.compactMap { $0.epgID?.lowercased() }),
                             adlar: Set(kanallar.map { Metin.kanalAnahtari($0.ad) }), simdi: simdi)
        let p = XMLParser(data: gzipAc(veri))
        p.delegate = o
        p.parse()
        for (k, v) in o.tablo.programlar { o.tablo.programlar[k] = v.sorted { $0.bas < $1.bas } }
        o.tablo.tarih = simdi
        return o.tablo
    }

    /// .gz dosyasının başlığını atlayıp içini açar.
    static func gzipAc(_ v: Data) -> Data {
        let b = [UInt8](v.prefix(1024))
        guard b.count > 18, b[0] == 0x1F, b[1] == 0x8B else { return v }
        var i = 10
        if b[3] & 4 != 0 { i += 2 + Int(b[10]) + Int(b[11]) << 8 }
        for bayrak in [UInt8(8), 16] where b[3] & bayrak != 0 {
            while i < b.count, b[i] != 0 { i += 1 }
            i += 1
        }
        if b[3] & 2 != 0 { i += 2 }
        guard i < v.count - 8 else { return v }
        let govde = v.subdata(in: v.startIndex + i ..< v.endIndex - 8)
        return ((try? (govde as NSData).decompressed(using: .zlib)) as Data?) ?? v
    }

    /// "20261227183000 +0300"
    static func zaman(_ s: String) -> Date? {
        let r = Array(s.utf8)
        guard r.count >= 12 else { return nil }
        func sayi(_ i: Int, _ n: Int) -> Int { r.count >= i + n ? r[i..<i + n].reduce(0) { $0 * 10 + Int($1) - 48 } : 0 }
        var t = tm()
        t.tm_year = Int32(sayi(0, 4) - 1900); t.tm_mon = Int32(sayi(4, 2) - 1); t.tm_mday = Int32(sayi(6, 2))
        t.tm_hour = Int32(sayi(8, 2)); t.tm_min = Int32(sayi(10, 2)); t.tm_sec = r.count >= 14 ? Int32(sayi(12, 2)) : 0
        var sn = timegm(&t)
        if let i = r.lastIndex(where: { $0 == 43 || $0 == 45 }), i >= 12, r.count >= i + 5 {
            let fark = sayi(i + 1, 2) * 3600 + sayi(i + 3, 2) * 60
            sn += r[i] == 43 ? -fark : fark
        }
        return Date(timeIntervalSince1970: TimeInterval(sn))
    }

    func parser(_ parser: XMLParser, didStartElement ad: String, namespaceURI: String?, qualifiedName: String?,
                attributes a: [String: String]) {
        metin = ""
        if ad == "channel" { kanal = a["id"]?.lowercased() }
        if ad == "programme" {
            program = nil; baslik = ""; aciklama = ""
            guard let k = a["channel"]?.lowercased(), ilgili.contains(k),
                  let b = a["start"].flatMap(Self.zaman), let s = a["stop"].flatMap(Self.zaman),
                  s > bas, b < son, s > b else { return }
            program = (k, b, s)
        }
    }

    func parser(_ parser: XMLParser, foundCharacters s: String) { metin += s }

    func parser(_ parser: XMLParser, didEndElement ad: String, namespaceURI: String?, qualifiedName: String?) {
        switch ad {
        case "display-name":
            let a = Metin.kanalAnahtari(metin)
            if let kanal, adlar.contains(a) {
                ilgili.insert(kanal)
                if tablo.adlar[a] == nil { tablo.adlar[a] = kanal }
            }
        case "title": if baslik.isEmpty { baslik = metin.trimmingCharacters(in: .whitespacesAndNewlines) }
        case "desc": if program != nil, aciklama.isEmpty { aciklama = String(metin.trimmingCharacters(in: .whitespacesAndNewlines).prefix(240)) }
        case "programme":
            if let p = program, !baslik.isEmpty {
                tablo.programlar[p.kanal, default: []].append(
                    Program(ad: baslik, bas: p.bas, son: p.son, aciklama: aciklama.isEmpty ? nil : aciklama))
            }
            program = nil
        default: break
        }
    }
}

@MainActor
final class Epg: ObservableObject {
    @Published private(set) var tablolar: [String: XmltvOkuyucu.Tablo] = [:]
    @Published private(set) var yuklenen: String?
    /// Şimdiki programı gösteren satırlar dakikada bir tazelensin diye.
    @Published private(set) var dakika = 0
    private var sayac: Timer?

    init() {
        sayac = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.dakika += 1 }
        }
    }

    func programlar(_ k: Kanal) -> [Program] {
        guard let t = tablolar[k.kaynakKimligi] else { return [] }
        if let id = k.epgID?.lowercased(), let p = t.programlar[id] { return p }
        return t.adlar[Metin.kanalAnahtari(k.ad)].flatMap { t.programlar[$0] } ?? []
    }

    func simdi(_ k: Kanal) -> Program? {
        let an = Date()
        return programlar(k).first { $0.bas <= an && $0.son > an }
    }

    func programSayisi(_ kaynak: String) -> Int { tablolar[kaynak]?.programlar.count ?? 0 }

    /// Akış 8 saatten eskiyse ya da `zorla` verilmişse indirir.
    func yukle(_ k: Kaynak, kanallar: [Kanal], zorla: Bool = false) async {
        if tablolar[k.id] == nil {
            let id = k.id
            if let t: XmltvOkuyucu.Tablo = await Task.detached(operation: { Disk.oku("epg-" + id) }).value { tablolar[id] = t }
        }
        if !zorla, let t = tablolar[k.id], Date().timeIntervalSince(t.tarih) < 8 * 3600 { return }
        guard yuklenen == nil, let adres = Yukleyici.epgAdresi(k), !kanallar.isEmpty else { return }
        yuklenen = k.id
        defer { yuklenen = nil }
        let t = await Task.detached { () -> XmltvOkuyucu.Tablo? in
            guard let v = try? await Yukleyici.indir(adres) else { return nil }
            let t = XmltvOkuyucu.oku(v, kanallar: kanallar)
            guard !t.programlar.isEmpty else { return nil }
            Disk.yaz(t, "epg-" + k.id)
            return t
        }.value
        if let t { tablolar[k.id] = t }
    }
}
