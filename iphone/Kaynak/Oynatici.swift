import AVFoundation
import MediaPlayer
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
        /// Geçmiş yayın; kaldığı yer saklanmaz.
        var arsiv = false
    }

    @Published private(set) var simdi: Is?
    @Published private(set) var liste: [Is] = []
    @Published private(set) var durum: Durum = .yukleniyor
    @Published private(set) var sessiz = false
    /// Asıl yayın açılmadığında oynayan aynı adlı kanal.
    @Published private(set) var yedek: Kanal?
    @Published var tamEkran = false
    @Published private(set) var televizyon: String?
    @Published private(set) var kayitBasi: Date?
    @Published private(set) var uyku: Date?
    @Published var boyut = Boyut.sigdir { didSet { boyutUygula(); boyutDegisti?(boyut) } }

    let zaman = Zaman()
    let yuzey = UIView()
    var ilerlemeKaydet: ((Izleme) -> Void)?
    var kanalAcildi: ((Kanal) -> Void)?
    var boyutDegisti: ((Boyut) -> Void)?
    var arkaPlanSes = true
    var yerelDosya: ((Kanal) -> URL?)?
    var yedekBul: ((Kanal) -> [Kanal])?
    var durumBildir: ((Kanal, Bool) -> Void)?

    private let vlc = VLCMediaPlayer()
    private var deneme = 0
    private var zamanlayici: Timer?
    private var baslangic = 0.0
    private var sonKayit = 0.0
    private var uykuSayaci: Timer?
    private var denenenler = Set<String>()
    private var kayitAdi = ""
    private(set) var kayitOnay = false
    private var arkaPlanda = false
    private var goruntuIzi: Int32 = -1

    override init() {
        super.init()
        yuzey.backgroundColor = .black
        yuzey.isUserInteractionEnabled = false
        vlc.drawable = yuzey
        vlc.delegate = self
        kumandaKur()
    }

    // MARK: Kilit ekranı ve kulaklık

    private func kumandaKur() {
        let m = MPRemoteCommandCenter.shared()
        func bagla(_ k: MPRemoteCommand, _ is_: @escaping (Oynatici) -> Void) {
            k.addTarget { [weak self] _ in
                guard let self, self.simdi != nil else { return .noActionableNowPlayingItem }
                is_(self)
                return .success
            }
        }
        bagla(m.playCommand) { if $0.durum == .duraklatildi { $0.duraklatDevam() } }
        bagla(m.pauseCommand) { if $0.durum == .oynuyor { $0.duraklatDevam() } }
        bagla(m.togglePlayPauseCommand) { $0.duraklatDevam() }
        bagla(m.nextTrackCommand) { $0.gec(1) }
        bagla(m.previousTrackCommand) { $0.gec(-1) }
        m.changePlaybackPositionCommand.addTarget { [weak self] olay in
            guard let self, self.film, let o = olay as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            self.git(o.positionTime)
            return .success
        }
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil,
                                               queue: .main) { [weak self] n in
            // Telefon görüşmesi bitince yayına geri dön.
            guard let self, self.simdi != nil, self.durum != .duraklatildi,
                  (n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.ended.rawValue
            else { return }
            try? AVAudioSession.sharedInstance().setActive(true)
            self.baslangic = self.film ? self.zaman.saniye : 0
            self.baglan()
        }
    }

    private func kumandaBilgisi() {
        guard let simdi else { MPNowPlayingInfoCenter.default().nowPlayingInfo = nil; return }
        var b: [String: Any] = [MPMediaItemPropertyTitle: simdi.baslik,
                                MPMediaItemPropertyArtist: simdi.film ? "Canlı TV" : simdi.kanal.grup,
                                MPNowPlayingInfoPropertyIsLiveStream: !simdi.film,
                                MPNowPlayingInfoPropertyPlaybackRate: durum == .oynuyor ? 1.0 : 0.0]
        if simdi.film, zaman.toplam > 0 {
            b[MPMediaItemPropertyPlaybackDuration] = zaman.toplam
            b[MPNowPlayingInfoPropertyElapsedPlaybackTime] = zaman.saniye
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = b
    }

    // MARK: Televizyon ve kayıt

    func gonder(_ cihaz: VLCRendererItem?) {
        kayitDurdur()
        let an = film ? zaman.saniye : 0
        vlc.stop()
        _ = vlc.setRendererItem(cihaz)
        televizyon = cihaz?.name
        guard simdi != nil else { return }
        deneme = 0
        baslangic = an
        baglan()
    }

    func kayitDegistir() {
        if kayitBasi != nil { kayitDurdur(); return }
        guard let simdi, !film, durum == .oynuyor else { return }
        kayitAdi = simdi.baslik
        // VLC'nin dönüş değeri başarıyı göstermiyor; başladığını temsilci çağrısı bildirir.
        _ = vlc.startRecording(atPath: Disk.kayitlar.path)
        kayitBasi = Date()
        kayitOnay = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            guard let self, self.kayitBasi != nil, !self.kayitOnay else { return }
            self.kayitDurdur()
        }
    }

    private func kayitDurdur() {
        guard kayitBasi != nil else { return }
        _ = vlc.stopRecording()
        kayitBasi = nil
    }

    func mediaPlayerStartedRecording(_ player: VLCMediaPlayer) {
        DispatchQueue.main.async { self.kayitOnay = true }
    }

    func mediaPlayer(_ player: VLCMediaPlayer, recordingStoppedAtPath path: String) {
        let ad = kayitAdi
        DispatchQueue.main.async { Kayit.adlandir(path, kanal: ad, tarih: Date()) }
    }

    // MARK: Uyku zamanlayıcısı

    func uykuKur(_ dakika: Int?) {
        uykuSayaci?.invalidate()
        uyku = dakika.map { Date().addingTimeInterval(Double($0) * 60) }
        guard let uyku else { return }
        uykuSayaci = Timer.scheduledTimer(withTimeInterval: uyku.timeIntervalSinceNow, repeats: false) { [weak self] _ in
            self?.uyku = nil
            self?.kapat()
        }
    }

    // MARK: Görüntü boyutu

    func boyutUygula() {
        func yaz(_ s: String?) -> UnsafeMutablePointer<CChar>? {
            s.flatMap { UnsafeMutablePointer(mutating: ($0 as NSString).utf8String) }
        }
        let alan = yuzey.bounds.size
        switch boyut {
        case .sigdir: vlc.videoAspectRatio = nil; vlc.videoCropGeometry = nil
        case .genis: vlc.videoCropGeometry = nil; vlc.videoAspectRatio = yaz("16:9")
        case .kare: vlc.videoCropGeometry = nil; vlc.videoAspectRatio = yaz("4:3")
        case .doldur:
            vlc.videoAspectRatio = nil
            if alan.width > 0, alan.height > 0 { vlc.videoCropGeometry = yaz("\(Int(alan.width)):\(Int(alan.height))") }
        }
    }

    var film: Bool { simdi?.film ?? false }
    var goruntuVar: Bool { vlc.hasVideoOut }
    var sira: Int? { liste.firstIndex { $0.kanal.id == simdi?.kanal.id } }

    func canliAc(_ k: Kanal, liste: [Kanal]) {
        ac(Is(kanal: k, baslik: k.gorunenAd, film: false),
           liste: liste.map { Is(kanal: $0, baslik: $0.gorunenAd, film: false) })
    }

    func filmAc(_ i: Is, liste: [Is] = [], baslangic: Double = 0) {
        ac(i, liste: liste.isEmpty ? [i] : liste, baslangic: baslangic)
        Self.dondur(.landscapeRight)
    }

    private func ac(_ i: Is, liste: [Is], baslangic: Double = 0) {
        kaydet()
        kayitDurdur()
        self.liste = liste
        simdi = i
        self.baslangic = baslangic
        deneme = 0
        yedek = nil
        denenenler = []
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        UIApplication.shared.isIdleTimerDisabled = true
        if !i.film { kanalAcildi?(i.kanal) }
        baglan()
    }

    func kapat() {
        guard simdi != nil else { return }
        kaydet()
        kayitDurdur()
        zamanlayici?.invalidate()
        vlc.stop()
        if televizyon != nil { _ = vlc.setRendererItem(nil); televizyon = nil }
        simdi = nil
        liste = []
        tamEkran = false
        UIApplication.shared.isIdleTimerDisabled = false
        kumandaBilgisi()
        uykuKur(nil)
        Self.dondur(.portrait)
    }

    func gec(_ adim: Int) {
        guard liste.count > 1, let i = sira else { return }
        if film, !liste.indices.contains(i + adim) { return }
        ac(liste[(i + adim + liste.count) % liste.count], liste: liste)
    }

    func tekrarDene() {
        deneme = 0
        yedek = nil
        denenenler = []
        baslangic = zaman.saniye
        baglan()
    }

    func duraklatDevam() {
        if durum == .oynuyor {
            vlc.pause()
            durum = .duraklatildi
            kaydet()
        } else if durum == .duraklatildi {
            // Canlı yayında duraklatılan yer eskir; güncel yayına yeniden bağlanılır.
            if film { vlc.play(); durum = .oynuyor } else { baglan() }
        }
        kumandaBilgisi()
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

    func buyut() { tamEkran = true; Self.dondur(.landscapeRight) }

    func kucult() {
        if film { kapat(); return }
        tamEkran = false
        Self.dondur(.portrait)
    }

    static func dondur(_ yon: UIInterfaceOrientationMask) {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return }
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first?
            .requestGeometryUpdate(.iOS(interfaceOrientations: yon)) { _ in }
    }

    func arkaPlan() {
        guard simdi != nil else { return }
        if televizyon != nil { return }
        if arkaPlanSes, durum == .oynuyor {
            // Ekran görünmezken görüntü çözülemez; yalnızca ses sürer.
            goruntuIzi = vlc.currentVideoTrackIndex
            vlc.currentVideoTrackIndex = -1
            arkaPlanda = true
            kaydet()
        } else if film {
            if durum == .oynuyor { duraklatDevam() }
        } else {
            kayitDurdur()
            zamanlayici?.invalidate()
            vlc.stop()
        }
    }

    func onPlan() {
        guard simdi != nil, televizyon == nil else { return }
        if arkaPlanda {
            arkaPlanda = false
            if durum == .oynuyor || durum == .duraklatildi, goruntuIzi != -1 {
                vlc.currentVideoTrackIndex = goruntuIzi
                return
            }
        }
        guard !film else { return }
        deneme = 0
        baglan()
    }

    // MARK: Bağlantı

    private func baglan() {
        guard let simdi else { return }
        let kanal = yedek ?? simdi.kanal
        durum = .yukleniyor
        zaman.saniye = baslangic
        zaman.toplam = 0
        sonKayit = baslangic
        zamanlayici?.invalidate()
        guard let url = yerelDosya?(kanal) ?? URL(string: kanal.adres) else { durum = .hata; return }
        let medya = VLCMedia(url: url)
        medya.addOption(":network-caching=1500")
        medya.addOption(":http-reconnect")
        medya.addOption(":http-user-agent=" + (kanal.userAgent ?? Yukleyici.userAgent))
        if let r = kanal.referer { medya.addOption(":http-referrer=" + r) }
        if baslangic > 0 { medya.addOption(":start-time=\(Int(baslangic))") }
        vlc.media = medya
        vlc.play()
        zamanlayici = Timer.scheduledTimer(withTimeInterval: film ? 25 : 15, repeats: false) { [weak self] _ in
            guard let self, self.durum == .yukleniyor else { return }
            self.koptu()
        }
    }

    /// Yayın koparsa iki kez kendisi yeniden bağlanır, sonra hata gösterir.
    private func koptu() {
        kayitDurdur()
        zamanlayici?.invalidate()
        guard deneme < 2 else {
            if !film, let asil = simdi?.kanal {
                denenenler.insert((yedek ?? asil).id)
                durumBildir?(yedek ?? asil, false)
                if let y = yedekBul?(asil).first(where: { !denenenler.contains($0.id) }) {
                    yedek = y
                    deneme = 1
                    durum = .yukleniyor
                    vlc.stop()
                    baglan()
                    return
                }
            }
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
        guard let simdi, simdi.film, !simdi.arsiv, zaman.toplam > 0 else { return }
        sonKayit = zaman.saniye
        ilerlemeKaydet?(Izleme(kanal: simdi.kanal, baslik: simdi.baslik, dizi: simdi.dizi,
                               saniye: zaman.saniye, toplam: zaman.toplam))
    }

    private func bitti() {
        if simdi?.arsiv == true, zaman.saniye > 5 { kapat(); return }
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
                self.boyutUygula()
                self.kumandaBilgisi()
                if !self.film, let k = self.yedek ?? self.simdi?.kanal { self.durumBildir?(k, true) }
                if self.arkaPlanda { self.vlc.currentVideoTrackIndex = -1 }
            }
            guard self.film else { return }
            self.zaman.saniye = Double(self.vlc.time.intValue) / 1000
            let toplam = Double(self.vlc.media?.length.intValue ?? 0) / 1000
            if toplam != self.zaman.toplam {
                self.zaman.toplam = toplam
                self.kumandaBilgisi()
            }
            if abs(self.zaman.saniye - self.sonKayit) > 20 { self.kaydet() }
        }
    }
}
