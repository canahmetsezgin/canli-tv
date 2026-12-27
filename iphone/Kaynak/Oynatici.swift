import AVFoundation
import MobileVLCKit
import SwiftUI

final class OynaticiModeli: NSObject, ObservableObject, VLCMediaPlayerDelegate {
    enum Durum: Equatable { case yukleniyor, oynuyor, hata }

    @Published private(set) var kanal: Kanal
    @Published private(set) var durum: Durum = .yukleniyor

    let yuzey = UIView()
    private let liste: [Kanal]
    private let oynatici = VLCMediaPlayer()
    private var deneme = 0
    private var zamanlayici: Timer?

    init(kanal: Kanal, liste: [Kanal]) {
        self.kanal = kanal
        self.liste = liste
        super.init()
        yuzey.backgroundColor = .black
        yuzey.isUserInteractionEnabled = false
        oynatici.drawable = yuzey
        oynatici.delegate = self
    }

    func basla() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        UIApplication.shared.isIdleTimerDisabled = true
        deneme = 0
        ac()
    }

    func durdur() {
        zamanlayici?.invalidate()
        oynatici.stop()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    func gec(_ adim: Int) {
        guard liste.count > 1, let i = liste.firstIndex(where: { $0.id == kanal.id }) else { return }
        kanal = liste[(i + adim + liste.count) % liste.count]
        deneme = 0
        ac()
    }

    func tekrarDene() {
        deneme = 0
        ac()
    }

    private func ac() {
        durum = .yukleniyor
        zamanlayici?.invalidate()
        guard let url = URL(string: kanal.adres) else { durum = .hata; return }
        let medya = VLCMedia(url: url)
        medya.addOption(":network-caching=1500")
        medya.addOption(":http-reconnect")
        medya.addOption(":http-user-agent=" + (kanal.userAgent ?? Yukleyici.userAgent))
        if let r = kanal.referer { medya.addOption(":http-referrer=" + r) }
        oynatici.media = medya
        oynatici.play()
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
            oynatici.stop()
            return
        }
        deneme += 1
        durum = .yukleniyor
        let beklenen = kanal.id
        zamanlayici = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: false) { [weak self] _ in
            guard let self, self.kanal.id == beklenen else { return }
            self.ac()
        }
    }

    func mediaPlayerStateChanged(_ aNotification: Notification) {
        // VLC bu çağrının içinden durdurulursa kilitlenebilir; bu yüzden ana kuyruğa atılır.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            switch self.oynatici.state {
            case .error, .ended: if self.durum != .hata { self.koptu() }
            default: break
            }
        }
    }

    func mediaPlayerTimeChanged(_ aNotification: Notification) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.oynatici.isPlaying, self.durum == .yukleniyor else { return }
            self.zamanlayici?.invalidate()
            self.deneme = 0
            self.durum = .oynuyor
        }
    }
}

private struct VideoYuzeyi: UIViewRepresentable {
    let yuzey: UIView
    func makeUIView(context: Context) -> UIView { yuzey }
    func updateUIView(_ uiView: UIView, context: Context) {}
}

struct OynaticiEkrani: View {
    @EnvironmentObject private var depo: Depo
    @Environment(\.dismiss) private var kapat
    @Environment(\.scenePhase) private var evre
    @StateObject private var model: OynaticiModeli
    @State private var kontroller = true
    @State private var arkaPlandaydi = false

    init(kanal: Kanal, liste: [Kanal]) {
        _model = StateObject(wrappedValue: OynaticiModeli(kanal: kanal, liste: liste))
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VideoYuzeyi(yuzey: model.yuzey).ignoresSafeArea()
            Color.clear.contentShape(Rectangle())
                .onTapGesture { withAnimation { kontroller.toggle() } }
                .gesture(DragGesture(minimumDistance: 50).onEnded { h in
                    guard abs(h.translation.width) > abs(h.translation.height) else { return }
                    model.gec(h.translation.width < 0 ? 1 : -1)
                    kontroller = true
                })
            ortadaki
            if kontroller || model.durum == .hata { cubuklar }
        }
        .foregroundStyle(.white)
        .statusBarHidden(!kontroller)
        .persistentSystemOverlays(kontroller ? .automatic : .hidden)
        .onAppear { model.basla() }
        .onDisappear {
            model.durdur()
            dondur(.portrait)
        }
        .onChange(of: evre) { yeni in
            if yeni == .background { arkaPlandaydi = true; model.durdur() }
            if yeni == .active, arkaPlandaydi { arkaPlandaydi = false; model.basla() }
        }
        .task(id: gizlemeAnahtari) {
            guard kontroller, model.durum == .oynuyor else { return }
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if !Task.isCancelled { withAnimation { kontroller = false } }
        }
    }

    private var gizlemeAnahtari: String { "\(kontroller)-\(model.durum)-\(model.kanal.id)" }

    @ViewBuilder private var ortadaki: some View {
        switch model.durum {
        case .yukleniyor:
            ProgressView().controlSize(.large).tint(.white)
        case .hata:
            VStack(spacing: 14) {
                Text("Bu kanal açılmadı").font(.headline)
                Text("Yayın kapalı olabilir ya da aboneliğin izin vermiyor olabilir.")
                    .font(.subheadline).multilineTextAlignment(.center).opacity(0.8)
                Button("Tekrar dene") { model.tekrarDene() }.buttonStyle(.borderedProminent)
            }.padding(32)
        case .oynuyor:
            EmptyView()
        }
    }

    private var cubuklar: some View {
        VStack {
            HStack(spacing: 6) {
                dugme("xmark", "Kapat") { kapat() }
                Text(model.kanal.ad).font(.headline).lineLimit(1)
                Spacer()
                dugme(depo.benimMi(model.kanal) ? "checkmark.circle.fill" : "plus.circle",
                      depo.benimMi(model.kanal) ? "Benim TV'mden çıkar" : "Benim TV'me ekle") {
                    depo.benimDegistir(model.kanal)
                }
                dugme("rotate.right", "Ekranı döndür") {
                    dondur(yatayMi ? .portrait : .landscapeRight)
                }
            }
            Spacer()
            HStack {
                dugme("chevron.left", "Önceki kanal") { model.gec(-1) }
                Spacer()
                dugme("chevron.right", "Sonraki kanal") { model.gec(1) }
            }
        }
        .padding(8)
    }

    private func dugme(_ simge: String, _ etiket: String, _ islem: @escaping () -> Void) -> some View {
        Button(action: islem) {
            Image(systemName: simge).font(.title3.weight(.semibold))
                .frame(width: 44, height: 44)
                .background(.black.opacity(0.45), in: Circle())
        }
        .accessibilityLabel(etiket)
    }

    private var sahne: UIWindowScene? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
    }

    private var yatayMi: Bool { sahne?.interfaceOrientation.isLandscape ?? false }

    private func dondur(_ yon: UIInterfaceOrientationMask) {
        sahne?.requestGeometryUpdate(.iOS(interfaceOrientations: yon)) { _ in }
    }
}
