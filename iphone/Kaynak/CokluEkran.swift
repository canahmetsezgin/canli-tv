import MobileVLCKit
import SwiftUI

/// Çoklu ekrandaki bir göz.
final class Goz: NSObject, ObservableObject, Identifiable, VLCMediaPlayerDelegate {
    enum Durum { case bos, yukleniyor, oynuyor, hata }
    @Published private(set) var kanal: Kanal?
    @Published private(set) var durum = Durum.bos
    var sesli = false { didSet { vlc.audio?.isMuted = !sesli } }
    let yuzey = UIView()
    private let vlc = VLCMediaPlayer()
    private var sayac: Timer?

    override init() {
        super.init()
        yuzey.backgroundColor = .black
        yuzey.isUserInteractionEnabled = false
        vlc.drawable = yuzey
        vlc.delegate = self
    }

    func ac(_ k: Kanal) {
        kanal = k
        guard let url = URL(string: k.adres) else { durum = .hata; return }
        durum = .yukleniyor
        let m = VLCMedia(url: url)
        m.addOption(":network-caching=1500")
        m.addOption(":http-user-agent=" + (k.userAgent ?? Yukleyici.userAgent))
        if let r = k.referer { m.addOption(":http-referrer=" + r) }
        vlc.media = m
        vlc.play()
        sayac?.invalidate()
        sayac = Timer.scheduledTimer(withTimeInterval: 20, repeats: false) { [weak self] _ in
            guard let self, self.durum == .yukleniyor else { return }
            self.durum = .hata
            self.vlc.stop()
        }
    }

    func kapat() {
        sayac?.invalidate()
        vlc.stop()
        kanal = nil
        durum = .bos
    }

    func mediaPlayerStateChanged(_ aNotification: Notification) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.kanal != nil, self.vlc.state == .error || self.vlc.state == .ended else { return }
            self.durum = .hata
        }
    }

    func mediaPlayerTimeChanged(_ aNotification: Notification) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.durum == .yukleniyor, self.vlc.isPlaying else { return }
            self.sayac?.invalidate()
            self.durum = .oynuyor
            self.vlc.audio?.isMuted = !self.sesli
        }
    }
}

final class CokluModel: ObservableObject {
    let gozler = (0..<4).map { _ in Goz() }
    @Published var sayi = 2 { didSet { for g in gozler[sayi...] { g.kapat() }; if odak >= sayi { odak = 0 } } }
    @Published var odak = 0 { didSet { sesiAyarla() } }

    func ac(_ i: Int, _ k: Kanal) {
        gozler[i].ac(k)
        odak = i
    }

    private func sesiAyarla() { for (i, g) in gozler.enumerated() { g.sesli = i == odak } }
    func kapat() { gozler.forEach { $0.kapat() } }
}

struct CokluEkran: View {
    @EnvironmentObject private var depo: Depo
    @Environment(\.scenePhase) private var evre
    @StateObject private var model = CokluModel()
    let ilk: Kanal?
    /// Seçilen kanalla ana ekrana döner.
    let bitir: (Kanal?) -> Void
    @State private var secilen: Int?
    @State private var kontroller = true

    var body: some View {
        GeometryReader { g in
            let yatay = g.size.width > g.size.height
            let sutun = model.sayi == 4 || yatay ? 2 : 1
            VStack(spacing: 2) {
                ForEach(0..<(model.sayi / sutun), id: \.self) { s in
                    HStack(spacing: 2) {
                        ForEach(0..<sutun, id: \.self) { t in goz(s * sutun + t) }
                    }
                }
            }
        }
        .background(Color.black.ignoresSafeArea())
        .overlay(alignment: .bottom) { if kontroller { cubuk } }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            if let ilk { model.ac(0, ilk) }
        }
        .onDisappear {
            model.kapat()
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onChange(of: evre) { e in
            if e == .background { bitir(nil) }
        }
        .sheet(item: Binding(get: { secilen.map(Secilen.init) }, set: { secilen = $0?.id })) { s in
            VStack(spacing: 0) {
                HStack {
                    Text("\(s.id + 1). ekrana kanal seç").font(.title2.bold()).foregroundStyle(Renk.yazi)
                    Spacer()
                    Button("Vazgeç") { secilen = nil }.buttonStyle(Dugme())
                }
                .padding(.horizontal, 14).padding(.top, 18)
                KanalGezgini { k, _ in
                    secilen = nil
                    model.ac(s.id, k)
                }
            }
            .background(Renk.zemin.ignoresSafeArea())
        }
    }

    private struct Secilen: Identifiable { let id: Int }

    private func goz(_ i: Int) -> some View {
        GozGorunumu(goz: model.gozler[i], secili: model.odak == i) {
            if model.gozler[i].kanal == nil { secilen = i }
            else if model.odak == i { withAnimation { kontroller.toggle() } }
            else { model.odak = i; kontroller = true }
        }
    }

    private var cubuk: some View {
        HStack(spacing: 8) {
            SimgeDugmesi(simge: "xmark", etiket: "Çoklu ekranı kapat", zeminli: true) { bitir(nil) }
            Picker("Ekran sayısı", selection: $model.sayi) {
                Text("2").tag(2)
                Text("4").tag(4)
            }
            .pickerStyle(.segmented).frame(width: 100)
            Spacer()
            if let k = model.gozler[model.odak].kanal {
                SimgeDugmesi(simge: "arrow.triangle.2.circlepath", etiket: "Kanalı değiştir", zeminli: true) { secilen = model.odak }
                SimgeDugmesi(simge: "trash", etiket: "Bu ekranı boşalt", zeminli: true) { model.gozler[model.odak].kapat() }
                SimgeDugmesi(simge: "rectangle.portrait.and.arrow.right", etiket: "Bu kanalı tek ekranda aç", zeminli: true) { bitir(k) }
            }
        }
        .padding(10)
    }
}

private struct GozGorunumu: View {
    @ObservedObject var goz: Goz
    let secili: Bool
    let dokun: () -> Void

    var body: some View {
        ZStack {
            Color(hex: 0x050606)
            VideoYuzeyi(yuzey: goz.yuzey).opacity(goz.kanal == nil ? 0 : 1)
            switch goz.durum {
            case .bos:
                VStack(spacing: 8) {
                    Image(systemName: "plus").font(.title.bold()).foregroundStyle(Renk.sari)
                    Text("Kanal seç").foregroundStyle(Renk.yazi)
                }
            case .yukleniyor: ProgressView().tint(Renk.sari)
            case .hata: Text("Açılmadı").foregroundStyle(Renk.yazi)
            case .oynuyor: EmptyView()
            }
        }
        .overlay(alignment: .topLeading) {
            if let k = goz.kanal {
                HStack(spacing: 6) {
                    if secili { Image(systemName: "speaker.wave.2.fill") }
                    Text(k.gorunenAd).lineLimit(1)
                }
                .font(.footnote.weight(.semibold)).foregroundStyle(Renk.yazi)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 4)).padding(8)
            }
        }
        .overlay { if secili, goz.kanal != nil { Rectangle().strokeBorder(Renk.sari, lineWidth: 3) } }
        .contentShape(Rectangle())
        .onTapGesture(perform: dokun)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}
