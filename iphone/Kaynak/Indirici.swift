import SwiftUI

struct Indirme: Codable, Identifiable {
    enum Durum: String, Codable { case bekliyor, iniyor, bitti, hata }
    var id: String { kanal.id }
    let kanal: Kanal
    let baslik: String
    let dizi: Bool
    let dosya: String
    var durum = Durum.bekliyor
    var oran = 0.0
    var boyut: Int64 = 0
    /// Arka plan servisi çalışmazsa yalnızca uygulama açıkken indirilir.
    var onPlanda: Bool?
    var sorun: String?
}

/// Filmleri sırayla indirir; uygulama arka plandayken de sürer. Bütün çağrılar ana kuyrukta gelir.
final class Indirici: NSObject, ObservableObject, URLSessionDownloadDelegate {
    @Published private(set) var liste: [Indirme] = []
    static var arkaPlanBitti: (() -> Void)?
    private lazy var oturum: URLSession = {
        let a = URLSessionConfiguration.background(withIdentifier: "com.canahmetsezgin.canlitv.indirme")
        a.httpAdditionalHeaders = ["User-Agent": Yukleyici.userAgent]
        a.sessionSendsLaunchEvents = true
        return URLSession(configuration: a, delegate: self, delegateQueue: .main)
    }()

    private lazy var onOturum: URLSession = {
        let a = URLSessionConfiguration.default
        a.httpAdditionalHeaders = ["User-Agent": Yukleyici.userAgent]
        a.timeoutIntervalForResource = 6 * 3600
        return URLSession(configuration: a, delegate: self, delegateQueue: .main)
    }()

    override init() {
        super.init()
        liste = Disk.oku("indirilenler") ?? []
        oturum.getAllTasks { [weak self] isler in
            DispatchQueue.main.async {
                guard let self else { return }
                let suren = Set(isler.compactMap(\.taskDescription))
                for i in self.liste.indices where self.liste[i].durum == .iniyor && !suren.contains(self.liste[i].id) {
                    self.liste[i].durum = .bekliyor
                }
                self.siradaki()
            }
        }
    }

    /// Tek dosya halinde inmeyen yayınlar (m3u8) indirilemez.
    static func inebilir(_ k: Kanal) -> Bool {
        k.adres.hasPrefix("http") && !k.adres.lowercased().contains(".m3u8")
    }

    func bul(_ k: Kanal) -> Indirme? { liste.first { $0.id == k.id } }

    func yerelDosya(_ k: Kanal) -> URL? {
        guard let i = bul(k), i.durum == .bitti else { return nil }
        let u = Disk.indirmeler.appendingPathComponent(i.dosya)
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }

    func indir(_ k: Kanal, baslik: String, dizi: Bool) {
        if let i = liste.firstIndex(where: { $0.id == k.id }) {
            guard liste[i].durum == .hata else { return }
            liste[i].durum = .bekliyor
            liste[i].onPlanda = nil
        } else {
            let uzanti = URL(string: k.adres)?.pathExtension ?? ""
            liste.append(Indirme(kanal: k, baslik: baslik, dizi: dizi,
                                 dosya: UUID().uuidString + "." + (uzanti.isEmpty ? "mp4" : uzanti)))
        }
        kaydet()
        siradaki()
    }

    func sil(_ i: Indirme) {
        for o in [oturum, onOturum] { o.getAllTasks { isler in isler.first { $0.taskDescription == i.id }?.cancel() } }
        try? FileManager.default.removeItem(at: Disk.indirmeler.appendingPathComponent(i.dosya))
        liste.removeAll { $0.id == i.id }
        kaydet()
        siradaki()
    }

    private func siradaki() {
        guard !liste.contains(where: { $0.durum == .iniyor }),
              let i = liste.firstIndex(where: { $0.durum == .bekliyor }) else { return }
        guard let u = URL(string: liste[i].kanal.adres) else { liste[i].durum = .hata; kaydet(); siradaki(); return }
        liste[i].durum = .iniyor
        liste[i].oran = 0
        liste[i].sorun = nil
        let g = (liste[i].onPlanda == true ? onOturum : oturum).downloadTask(with: u)
        g.taskDescription = liste[i].id
        g.resume()
        kaydet()
    }

    private func kaydet() { Disk.yaz(liste, "indirilenler") }

    private func sira(_ g: URLSessionTask) -> Int? { liste.firstIndex { $0.id == g.taskDescription } }

    func urlSession(_ s: URLSession, downloadTask g: URLSessionDownloadTask, didWriteData: Int64,
                    totalBytesWritten yazilan: Int64, totalBytesExpectedToWrite toplam: Int64) {
        guard let i = sira(g) else { return }
        let oran = toplam > 0 ? Double(yazilan) / Double(toplam) : 0
        if oran - liste[i].oran > 0.01 || yazilan - liste[i].boyut > 5_000_000 {
            liste[i].oran = oran
            liste[i].boyut = yazilan
        }
    }

    func urlSession(_ s: URLSession, downloadTask g: URLSessionDownloadTask, didFinishDownloadingTo gecici: URL) {
        guard let i = sira(g) else { return }
        let hedef = Disk.indirmeler.appendingPathComponent(liste[i].dosya)
        let kod = (g.response as? HTTPURLResponse)?.statusCode ?? 200
        try? FileManager.default.removeItem(at: hedef)
        if (200..<300).contains(kod), g.response?.mimeType?.hasPrefix("text/") != true,
           (try? FileManager.default.moveItem(at: gecici, to: hedef)) != nil {
            liste[i].durum = .bitti
            liste[i].oran = 1
            liste[i].boyut = ((try? hedef.resourceValues(forKeys: [.fileSizeKey]))?.fileSize).map(Int64.init) ?? 0
        } else {
            liste[i].durum = .hata
            liste[i].sorun = "yanıt \(kod)"
        }
    }

    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError hata: Error?) {
        if let i = sira(task), liste[i].durum == .iniyor {
            let kod = (hata as NSError?)?.code
            liste[i].sorun = (hata as NSError?).map { "\($0.domain) \($0.code)" }
            // Sunucuya hiç ulaşmadan düşen arka plan işi, uygulama açıkken yeniden denenir.
            if liste[i].onPlanda != true, liste[i].oran == 0, kod != NSURLErrorCancelled {
                liste[i].onPlanda = true
                liste[i].durum = .bekliyor
            } else {
                liste[i].durum = .hata
            }
        }
        kaydet()
        siradaki()
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        Self.arkaPlanBitti?()
        Self.arkaPlanBitti = nil
    }
}

final class UygulamaTemsilcisi: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        Indirici.arkaPlanBitti = completionHandler
    }
}

struct IndirDugmesi: View {
    @EnvironmentObject private var indirici: Indirici
    let kanal: Kanal
    let baslik: String
    let dizi: Bool

    var body: some View {
        if Indirici.inebilir(kanal) {
            switch indirici.bul(kanal)?.durum {
            case nil, .hata:
                SimgeDugmesi(simge: "arrow.down.circle", etiket: "\(baslik), indir", renk: Renk.soluk) {
                    indirici.indir(kanal, baslik: baslik, dizi: dizi)
                }
            case .bekliyor, .iniyor:
                ZStack {
                    Circle().stroke(Renk.cizgi, lineWidth: 3)
                    Circle().trim(from: 0, to: max(indirici.bul(kanal)?.oran ?? 0, 0.03))
                        .stroke(Renk.sari, style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
                }
                .frame(width: 22, height: 22).frame(width: 46, height: 46)
                .accessibilityLabel("İndiriliyor")
            case .bitti:
                Image(systemName: "checkmark.circle.fill").font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Renk.yesil).frame(width: 46, height: 46).accessibilityLabel("İndirildi")
            }
        }
    }
}

struct IndirilenlerEkrani: View {
    @EnvironmentObject private var indirici: Indirici
    @EnvironmentObject private var oynatici: Oynatici
    @EnvironmentObject private var depo: Depo

    var body: some View {
        List {
            if indirici.liste.isEmpty {
                Bos(baslik: "İndirilen yok", aciklama: "Bir filmin ya da bölümün yanındaki ok düğmesine dokun, internetsiz izle.")
                    .frame(maxWidth: .infinity).listRowBackground(Renk.zemin)
            }
            ForEach(indirici.liste) { i in
                Button {
                    oynatici.filmAc(.init(kanal: i.kanal, baslik: i.baslik, film: true, dizi: i.dizi),
                                    baslangic: depo.izleme(i.kanal)?.saniye ?? 0)
                } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(i.baslik).fontWeight(.semibold).foregroundStyle(Renk.yazi)
                        Text(aciklama(i)).font(.subheadline).foregroundStyle(i.durum == .hata ? Renk.kirmizi : Renk.soluk)
                        if i.durum == .iniyor { IlerlemeCubugu(oran: i.oran, renk: Renk.sari) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading).contentShape(Rectangle())
                }
                .disabled(i.durum != .bitti)
                .swipeActions {
                    Button("Sil", role: .destructive) { indirici.sil(i) }
                    if i.durum == .hata { Button("Tekrar dene") { indirici.indir(i.kanal, baslik: i.baslik, dizi: i.dizi) } }
                }
                .listRowBackground(Renk.panel)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Renk.zemin)
        .navigationTitle("İndirilenler")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func aciklama(_ i: Indirme) -> String {
        let boy = ByteCountFormatter.string(fromByteCount: i.boyut, countStyle: .file)
        switch i.durum {
        case .bekliyor: return "Sırada"
        case .iniyor: return i.oran > 0 ? "İniyor, %\(Int(i.oran * 100))" : "İniyor, \(boy)"
        case .bitti: return boy
        case .hata: return "İndirilemedi. Yana kaydırıp tekrar dene."
        }
    }
}
