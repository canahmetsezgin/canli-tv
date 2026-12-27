import MediaPlayer
import SwiftUI

struct VideoYuzeyi: UIViewRepresentable {
    let yuzey: UIView
    func makeUIView(context: Context) -> UIView { yuzey }
    func updateUIView(_ uiView: UIView, context: Context) {}
}

/// iPhone'un sistem sesi yalnızca bu görünümün içindeki sürgüyle değiştirilebiliyor.
private struct SistemSesi: UIViewRepresentable {
    static let gorunum = MPVolumeView(frame: CGRect(x: 0, y: 0, width: 80, height: 20))
    func makeUIView(context: Context) -> UIView { Self.gorunum }
    func updateUIView(_ uiView: UIView, context: Context) {}

    static var duzey: Double {
        get { Double(AVAudioSession.sharedInstance().outputVolume) }
        set { gorunum.subviews.compactMap { $0 as? UISlider }.first?.value = Float(newValue) }
    }
}

struct SimgeDugmesi: View {
    let simge: String, etiket: String
    var zeminli = false
    var renk = Renk.yazi
    let islem: () -> Void
    var body: some View {
        Button(action: islem) {
            Image(systemName: simge).font(.system(size: 20, weight: .semibold)).foregroundStyle(renk)
                .frame(width: 46, height: 46)
                .background(zeminli ? Color.black.opacity(0.6) : .clear, in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(etiket)
    }
}

/// Yayın ekranı. Hem listenin üstünde hem de tam ekranda aynı görüntü yüzeyi kullanılır.
struct Sahne: View {
    @EnvironmentObject private var oynatici: Oynatici
    @EnvironmentObject private var depo: Depo
    let tam: Bool
    @State private var kontroller = true
    @State private var hareket: Hareket?
    @State private var gosterge: (simge: String, deger: Double)?

    private enum Hareket { case yatay, ses(Double), parlaklik(Double) }

    var body: some View {
        GeometryReader { g in sahne(g.size) }
    }

    /// Sağ yarıda ses, sol yarıda parlaklık, yana kaydırınca kanal değişir.
    private func surukleme(_ alan: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 24).onChanged { h in
            if hareket == nil {
                if !tam || abs(h.translation.width) > abs(h.translation.height) { hareket = .yatay }
                else if h.startLocation.x > alan.width / 2 { hareket = .ses(SistemSesi.duzey) }
                else { hareket = .parlaklik(Double(UIScreen.main.brightness)) }
            }
            let fark = Double(-h.translation.height / max(alan.height * 0.8, 1))
            switch hareket {
            case .ses(let ilk):
                let d = min(max(ilk + fark, 0), 1)
                SistemSesi.duzey = d
                gosterge = (d == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill", d)
            case .parlaklik(let ilk):
                let d = min(max(ilk + fark, 0), 1)
                UIScreen.main.brightness = CGFloat(d)
                gosterge = ("sun.max.fill", d)
            default: break
            }
        }.onEnded { h in
            if case .yatay = hareket, !oynatici.film, abs(h.translation.width) > 50,
               abs(h.translation.width) > abs(h.translation.height) {
                oynatici.gec(h.translation.width < 0 ? 1 : -1)
                kontroller = true
            }
            hareket = nil
            withAnimation(.easeOut(duration: 0.4)) { gosterge = nil }
        }
    }

    private func sahne(_ alan: CGSize) -> some View {
        ZStack {
            Color.black.ignoresSafeArea(edges: tam ? .all : .top)
            VideoYuzeyi(yuzey: oynatici.yuzey).ignoresSafeArea(edges: tam ? .all : [])
            Color.clear.contentShape(Rectangle())
                .gesture(SpatialTapGesture(count: 2).onEnded { d in
                    // Filmde sağa/sola çift dokunuş 10 saniye atlar, canlı yayında tam ekranı açıp kapatır.
                    if oynatici.film { oynatici.atla(d.location.x > alan.width / 2 ? 10 : -10) }
                    else if tam { oynatici.kucult() } else { oynatici.buyut() }
                }.exclusively(before: TapGesture().onEnded {
                    withAnimation(.easeOut(duration: 0.2)) { kontroller.toggle() }
                }))
                .simultaneousGesture(surukleme(alan))
            SistemSesi().frame(width: 1, height: 1).opacity(0.02).allowsHitTesting(false).accessibilityHidden(true)
            durumGostergesi
            if let t = oynatici.televizyon, oynatici.durum == .oynuyor {
                Label("\(t) ekranında oynuyor", systemImage: "tv").foregroundStyle(Renk.yazi).allowsHitTesting(false)
            }
            if let gosterge {
                HStack(spacing: 12) {
                    Image(systemName: gosterge.simge)
                    IlerlemeCubugu(oran: gosterge.deger, renk: Renk.sari).frame(width: 120)
                }
                .foregroundStyle(Renk.yazi).padding(16)
                .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 8))
                .allowsHitTesting(false)
            }
            if kontroller || oynatici.durum == .hata || oynatici.kayitBasi != nil { ust }
            if kontroller, tam {
                if oynatici.film { FilmKontrolleri(zaman: oynatici.zaman) } else { canliBilgi }
            }
        }
        .onChange(of: alan) { _ in oynatici.boyutUygula() }
        .statusBarHidden(tam)
        .persistentSystemOverlays(tam && !kontroller ? .hidden : .automatic)
        .task(id: "\(kontroller)-\(oynatici.durum)-\(oynatici.simdi?.kanal.id ?? "")") {
            guard kontroller, oynatici.durum == .oynuyor else { return }
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if !Task.isCancelled { withAnimation { kontroller = false } }
        }
    }

    @ViewBuilder private var durumGostergesi: some View {
        switch oynatici.durum {
        case .yukleniyor:
            ProgressView().controlSize(.large).tint(Renk.sari).allowsHitTesting(false)
        case .hata:
            VStack(spacing: 8) {
                Text("\(oynatici.simdi?.baslik ?? "Yayın") açılmadı").font(.headline)
                Text("Yayın kapalı olabilir ya da aboneliğin izin vermiyor olabilir.")
                    .font(.subheadline).foregroundStyle(Renk.soluk).multilineTextAlignment(.center)
                Button("Tekrar dene") { oynatici.tekrarDene() }.buttonStyle(Dugme(ana: true))
            }
            .foregroundStyle(Renk.yazi).padding(.horizontal, 60)
        case .oynuyor, .duraklatildi:
            EmptyView()
        }
    }

    private var ust: some View {
        VStack {
            HStack(spacing: 8) {
                SimgeDugmesi(simge: "xmark", etiket: "Kapat", zeminli: true) { oynatici.kapat() }
                if tam {
                    Text(oynatici.simdi?.baslik ?? "").font(.headline).lineLimit(1)
                        .foregroundStyle(Renk.yazi).shadow(radius: 3)
                }
                Spacer()
                if let b = oynatici.kayitBasi {
                    Label { Text(b, style: .timer).monospacedDigit() } icon: { Image(systemName: "record.circle.fill") }
                        .font(.subheadline.bold()).foregroundStyle(Renk.kirmizi)
                        .padding(.horizontal, 10).frame(height: 34)
                        .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 6))
                }
                if tam { OynaticiMenusu(zeminli: true) }
                if !oynatici.film {
                    SimgeDugmesi(simge: tam ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                                 etiket: tam ? "Küçült" : "Tam ekran", zeminli: true) {
                        if tam { oynatici.kucult() } else { oynatici.buyut() }
                    }
                }
            }
            Spacer()
        }
        .padding(8)
    }

    private var canliBilgi: some View {
        VStack {
            Spacer()
            HStack(alignment: .bottom, spacing: 14) {
                if let s = oynatici.sira { Text("\(s + 1)").font(.numara(72)).foregroundStyle(Renk.sari) }
                Text(oynatici.simdi?.baslik ?? "").font(.title2.bold()).foregroundStyle(Renk.yazi)
                    .lineLimit(2).padding(.bottom, 12)
                Spacer()
                SimgeDugmesi(simge: "chevron.up", etiket: "Önceki kanal", zeminli: true) { oynatici.gec(-1) }
                SimgeDugmesi(simge: "chevron.down", etiket: "Sonraki kanal", zeminli: true) { oynatici.gec(1) }
            }
            .padding(.horizontal, 16).padding(.bottom, 8)
            .background(LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea().allowsHitTesting(false))
        }
    }
}

private struct FilmKontrolleri: View {
    @EnvironmentObject private var oynatici: Oynatici
    @ObservedObject var zaman: Zaman
    @State private var suruklenen: Double?

    var body: some View {
        VStack {
            Spacer()
            HStack(spacing: 34) {
                SimgeDugmesi(simge: "gobackward.10", etiket: "10 saniye geri", zeminli: true) { oynatici.atla(-10) }
                SimgeDugmesi(simge: oynatici.durum == .duraklatildi ? "play.fill" : "pause.fill",
                             etiket: oynatici.durum == .duraklatildi ? "Oynat" : "Duraklat", zeminli: true) {
                    oynatici.duraklatDevam()
                }
                SimgeDugmesi(simge: "goforward.10", etiket: "10 saniye ileri", zeminli: true) { oynatici.atla(10) }
            }
            .opacity(oynatici.durum == .oynuyor || oynatici.durum == .duraklatildi ? 1 : 0)
            Spacer()
            HStack(spacing: 10) {
                Text(Metin.sure(suruklenen ?? zaman.saniye))
                Slider(value: Binding(get: { suruklenen ?? min(zaman.saniye, max(zaman.toplam, 1)) },
                                      set: { suruklenen = $0 }),
                       in: 0...max(zaman.toplam, 1)) { basladi in
                    if !basladi, let s = suruklenen { oynatici.git(s); suruklenen = nil }
                }
                .tint(Renk.sari).disabled(zaman.toplam <= 0)
                .accessibilityLabel("İlerleme")
                Text(Metin.sure(zaman.toplam))
                izMenusu
                if let s = oynatici.sira, s + 1 < oynatici.liste.count {
                    SimgeDugmesi(simge: "forward.end.fill", etiket: "Sonraki bölüm") { oynatici.gec(1) }
                }
            }
            .font(.subheadline.monospacedDigit()).foregroundStyle(Renk.yazi)
            .padding(.horizontal, 14).padding(.bottom, 6)
            .background(LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea().allowsHitTesting(false))
        }
    }

    @ViewBuilder private var izMenusu: some View {
        let sesler = oynatici.sesIzleri, altyazilar = oynatici.altyazilar
        if sesler.count > 1 || altyazilar.count > 1 {
            Menu {
                if sesler.count > 1 {
                    Picker("Ses", selection: Binding(get: { oynatici.seciliSes }, set: { oynatici.seciliSes = $0 })) {
                        ForEach(sesler) { Text($0.ad).tag($0.id) }
                    }
                    .pickerStyle(.menu)
                }
                if altyazilar.count > 1 {
                    Picker("Altyazı", selection: Binding(get: { oynatici.seciliAltyazi },
                                                         set: { oynatici.seciliAltyazi = $0 })) {
                        ForEach(altyazilar) { Text($0.ad).tag($0.id) }
                    }
                    .pickerStyle(.menu)
                }
            } label: {
                Image(systemName: "captions.bubble").font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Renk.yazi).frame(width: 46, height: 46)
            }
            .accessibilityLabel("Ses ve altyazı")
        }
    }
}

/// Görüntü boyutu, uyku zamanlayıcısı ve öteki seçenekler.
struct OynaticiMenusu: View {
    @EnvironmentObject private var oynatici: Oynatici
    @State private var tvAcik = false
    @EnvironmentObject private var ekranlar: Ekranlar
    var zeminli = false

    var body: some View {
        Menu {
            if !oynatici.film {
                Button { oynatici.kayitDegistir() } label: {
                    Label(oynatici.kayitBasi == nil ? "Kaydı başlat" : "Kaydı durdur", systemImage: oynatici.kayitBasi == nil ? "record.circle" : "stop.circle")
                }
                Button {
                    let k = oynatici.simdi?.kanal
                    oynatici.kapat()
                    ekranlar.coklu = .init(kanal: k)
                } label: { Label("Çoklu ekran", systemImage: "rectangle.split.2x2") }
            }
            Button { tvAcik = true } label: { Label("Televizyona gönder", systemImage: "tv.badge.wifi") }
            Picker(selection: $oynatici.boyut) {
                ForEach(Boyut.allCases) { Text($0.rawValue).tag($0) }
            } label: { Label("Görüntü boyutu", systemImage: "aspectratio") }
            .pickerStyle(.menu)
            Menu {
                if let u = oynatici.uyku {
                    Button("Kapat (\(u.formatted(date: .omitted, time: .shortened)))", role: .destructive) { oynatici.uykuKur(nil) }
                }
                ForEach([15, 30, 45, 60, 90, 120], id: \.self) { d in Button("\(d) dakika") { oynatici.uykuKur(d) } }
            } label: { Label("Uyku zamanlayıcısı", systemImage: "moon.zzz") }
        } label: {
            Image(systemName: oynatici.uyku == nil ? "ellipsis.circle" : "moon.zzz.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(oynatici.uyku == nil ? Renk.yazi : Renk.sari)
                .frame(width: 46, height: 46)
                .background(zeminli ? Color.black.opacity(0.6) : .clear, in: RoundedRectangle(cornerRadius: 6))
        }
        .accessibilityLabel("Diğer seçenekler")
        .sheet(isPresented: $tvAcik) { TelevizyonaGonder() }
    }
}

/// Ekranın altındaki numara, logo, program ve düğmeler.
struct BilgiCubugu: View {
    @EnvironmentObject private var oynatici: Oynatici
    @EnvironmentObject private var depo: Depo
    @EnvironmentObject private var epg: Epg
    @State private var kisaAkis: [Program] = []
    @State private var akisAcik = false

    var body: some View {
        if let simdi = oynatici.simdi {
            VStack(spacing: 6) {
                HStack(spacing: 12) {
                    if let s = oynatici.sira {
                        Text("\(s + 1)").font(.numara(44)).foregroundStyle(Renk.sari).lineLimit(1)
                    }
                    Logo(kanal: simdi.kanal, genislik: 58, yukseklik: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(simdi.baslik).font(.title3.bold()).foregroundStyle(Renk.yazi).lineLimit(1)
                        Text(aciklama(simdi.kanal)).font(.subheadline).foregroundStyle(Renk.soluk).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                if let p = programlar(simdi.kanal).first, p.bas <= Date() { IlerlemeCubugu(oran: p.oran) }
                HStack {
                    SimgeDugmesi(simge: "chevron.up", etiket: "Önceki kanal") { oynatici.gec(-1) }
                    Spacer()
                    SimgeDugmesi(simge: "chevron.down", etiket: "Sonraki kanal") { oynatici.gec(1) }
                    Spacer()
                    SimgeDugmesi(simge: "calendar", etiket: "Yayın akışı") { akisAcik = true }
                    Spacer()
                    EkleDugmesi(kanal: simdi.kanal)
                    Spacer()
                    SimgeDugmesi(simge: oynatici.sessiz ? "speaker.slash.fill" : "speaker.wave.2.fill",
                                 etiket: oynatici.sessiz ? "Sesi aç" : "Sesi kapat") { oynatici.sesDegistir() }
                    Spacer()
                    SimgeDugmesi(simge: "arrow.up.left.and.arrow.down.right", etiket: "Tam ekran") { oynatici.buyut() }
                    Spacer()
                    OynaticiMenusu()
                }
            }
            .padding(.horizontal, 14).padding(.top, 10)
            .background(Renk.panel)
            .overlay(alignment: .bottom) { Renk.cizgi.frame(height: 1) }
            .task(id: simdi.kanal.id) {
                kisaAkis = []
                guard epg.programlar(simdi.kanal).isEmpty, let k = depo.kaynak(simdi.kanal.kaynakKimligi) else { return }
                let p = await Yukleyici.programlar(k, simdi.kanal)
                if !Task.isCancelled { kisaAkis = p }
            }
            .sheet(isPresented: $akisAcik) { YayinAkisi(kanal: simdi.kanal) }
        }
    }

    private func programlar(_ k: Kanal) -> [Program] {
        let p = epg.programlar(k)
        return (p.isEmpty ? kisaAkis : p).filter { $0.son > Date() }
    }

    private func aciklama(_ k: Kanal) -> String {
        if let y = oynatici.yedek { return "Yedek yayın: " + (depo.kaynak(y.kaynakKimligi)?.ad ?? y.ad) }
        let programlar = programlar(k)
        guard !programlar.isEmpty else { return k.grup }
        return programlar.prefix(2).map { $0.bas.formatted(date: .omitted, time: .shortened) + " " + $0.ad }
            .joined(separator: " · ")
    }
}
