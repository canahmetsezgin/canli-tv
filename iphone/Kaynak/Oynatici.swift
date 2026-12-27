import AVFoundation
import MobileVLCKit
import SwiftUI

/// Saniyede birkaç kez değişir; ayrı durur ki listeler boşuna yeniden çizilmesin.
final class Zaman: ObservableObject {
    @Published var saniye = 0.0
    @Published var toplam = 0.0
}

final class Oynatici: NSObject, ObservableObject, VLCMediaPlayerDelegate {
    enum Durum: Equatable { case yukleniyor, oynuyor, duraklatildi, hata }

    struct Is: Equatable {
        let kanal: Kanal
        let baslik: String
        let film: Bool
        var dizi = false
    }

    @Published private(set) var simdi: Is?
    @Published private(set) var liste: [Is] = []
    @Published private(set) var durum: Durum = .yukleniyor
    @Published private(set) var sessiz = false
    @Published var tamEkran = false

    let zaman = Zaman()
    let yuzey = UIView()
    var ilerlemeKaydet: ((Izleme) -> Void)?

    private let vlc = VLCMediaPlayer()
    private var deneme = 0
    private var zamanlayici: Timer?
    private var baslangic = 0.0
    private var sonKayit = 0.0

    override init() {
        super.init()
        yuzey.backgroundColor = .black
        yuzey.isUserInteractionEnabled = false
        vlc.drawable = yuzey
        vlc.delegate = self
    }

    var film: Bool { simdi?.film ?? false }
    var sira: Int? { liste.firstIndex { $0.kanal.id == simdi?.kanal.id } }

    func canliAc(_ k: Kanal, liste: [Kanal]) {
        ac(Is(kanal: k, baslik: k.ad, film: false),
           liste: liste.map { Is(kanal: $0, baslik: $0.ad, film: false) })
    }

    func filmAc(_ i: Is, liste: [Is] = [], baslangic: Double = 0) {
        ac(i, liste: liste.isEmpty ? [i] : liste, baslangic: baslangic)
        dondur(.landscapeRight)
    }

    private func ac(_ i: Is, liste: [Is], baslangic: Double = 0) {
        kaydet()
        self.liste = liste
        simdi = i
        self.baslangic = baslangic
        deneme = 0
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        UIApplication.shared.isIdleTimerDisabled = true
        baglan()
    }

    func kapat() {
        kaydet()
        zamanlayici?.invalidate()
        vlc.stop()
        simdi = nil
        liste = []
        tamEkran = false
        UIApplication.shared.isIdleTimerDisabled = false
        dondur(.portrait)
    }

    func gec(_ adim: Int) {
        guard liste.count > 1, let i = sira else { return }
        if film, !liste.indices.contains(i + adim) { return }
        ac(liste[(i + adim + liste.count) % liste.count], liste: liste)
    }

    func tekrarDene() {
        deneme = 0
        baslangic = zaman.saniye
        baglan()
    }

    func duraklatDevam() {
        if durum == .oynuyor { vlc.pause(); durum = .duraklatildi; kaydet() }
        else if durum == .duraklatildi { vlc.play(); durum = .oynuyor }
    }

    func atla(_ saniye: Double) { git(zaman.saniye + saniye) }

    func git(_ saniye: Double) {
        guard film, zaman.toplam > 0 else { return }
        let hedef = min(max(saniye, 0), zaman.toplam - 1)
        vlc.time = VLCTime(int: Int32(hedef * 1000))
        zaman.saniye = hedef
    }

    func sesDegistir() {
        sessiz.toggle()
        vlc.audio?.isMuted = sessiz
    }

    // MARK: Ses ve altyazı

    struct Iz: Identifiable, Hashable { let id: Int32; let ad: String }

    private func izler(_ adlar: [Any]?, _ nolar: [Any]?) -> [Iz] {
        zip(nolar as? [NSNumber] ?? [], adlar as? [String] ?? []).map { no, ad in
            Iz(id: no.int32Value, ad: no.int32Value == -1 ? "Kapalı" : ad)
        }
    }
    var sesIzleri: [Iz] { izler(vlc.audioTrackNames, vlc.audioTrackIndexes).filter { $0.id != -1 } }
    var altyazilar: [Iz] { izler(vlc.videoSubTitlesNames, vlc.videoSubTitlesIndexes) }
    var seciliSes: Int32 {
        get { vlc.currentAudioTrackIndex }
        set { vlc.currentAudioTrackIndex = newValue; objectWillChange.send() }
    }
    var seciliAltyazi: Int32 {
        get { vlc.currentVideoSubTitleIndex }
        set { vlc.currentVideoSubTitleIndex = newValue; objectWillChange.send() }
    }

    // MARK: Ekran

    func buyut() { tamEkran = true; dondur(.landscapeRight) }

    func kucult() {
        if film { kapat(); return }
        tamEkran = false
        dondur(.portrait)
    }

    private func dondur(_ yon: UIInterfaceOrientationMask) {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first?
            .requestGeometryUpdate(.iOS(interfaceOrientations: yon)) { _ in }
    }

    func arkaPlan() {
        guard simdi != nil else { return }
        if film { if durum == .oynuyor { duraklatDevam() } } else {
            zamanlayici?.invalidate()
            vlc.stop()
        }
    }

    func onPlan() {
        guard simdi != nil, !film else { return }
        deneme = 0
        baglan()
    }

    // MARK: Bağlantı

    private func baglan() {
        guard let simdi else { return }
        durum = .yukleniyor
        zaman.saniye = baslangic
        zaman.toplam = 0
        sonKayit = baslangic
        zamanlayici?.invalidate()
        guard let url = URL(string: simdi.kanal.adres) else { durum = .hata; return }
        let medya = VLCMedia(url: url)
        medya.addOption(":network-caching=1500")
        medya.addOption(":http-reconnect")
        medya.addOption(":http-user-agent=" + (simdi.kanal.userAgent ?? Yukleyici.userAgent))
        if let r = simdi.kanal.referer { medya.addOption(":http-referrer=" + r) }
        if baslangic > 0 { medya.addOption(":start-time=\(Int(baslangic))") }
        vlc.media = medya
        vlc.play()
        zamanlayici = Timer.scheduledTimer(withTimeInterval: 20, repeats: false) { [weak self] _ in
            guard let self, self.durum == .yukleniyor else { return }
            self.koptu()
        }
    }

    /// Yayın koparsa iki kez kendisi yeniden bağlanır, sonra hata gösterir.
    private func koptu() {
        zamanlayici?.invalidate()
        guard deneme < 2 else {
            durum = .hata
            vlc.stop()
            return
        }
        deneme += 1
        durum = .yukleniyor
        baslangic = film ? zaman.saniye : 0
        let beklenen = simdi?.kanal.id
        zamanlayici = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: false) { [weak self] _ in
            guard let self, self.simdi != nil, self.simdi?.kanal.id == beklenen else { return }
            self.baglan()
        }
    }

    private func kaydet() {
        guard let simdi, simdi.film, zaman.toplam > 0 else { return }
        sonKayit = zaman.saniye
        ilerlemeKaydet?(Izleme(kanal: simdi.kanal, baslik: simdi.baslik, dizi: simdi.dizi,
                               saniye: zaman.saniye, toplam: zaman.toplam))
    }

    private func bitti() {
        guard film, zaman.toplam > 0, zaman.saniye / zaman.toplam > 0.9 else { koptu(); return }
        zaman.saniye = zaman.toplam
        if let i = sira, liste.indices.contains(i + 1) { gec(1) } else { kapat() }
    }

    func mediaPlayerStateChanged(_ aNotification: Notification) {
        // VLC bu çağrının içinden durdurulursa kilitlenebilir; bu yüzden ana kuyruğa atılır.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.simdi != nil, self.durum != .hata else { return }
            switch self.vlc.state {
            case .error: self.koptu()
            case .ended: self.bitti()
            default: break
            }
        }
    }

    func mediaPlayerTimeChanged(_ aNotification: Notification) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.simdi != nil, self.vlc.isPlaying else { return }
            if self.durum == .yukleniyor {
                self.zamanlayici?.invalidate()
                self.deneme = 0
                self.durum = .oynuyor
                self.vlc.audio?.isMuted = self.sessiz
            }
            guard self.film else { return }
            self.zaman.saniye = Double(self.vlc.time.intValue) / 1000
            self.zaman.toplam = Double(self.vlc.media?.length.intValue ?? 0) / 1000
            if abs(self.zaman.saniye - self.sonKayit) > 20 { self.kaydet() }
        }
    }
}
