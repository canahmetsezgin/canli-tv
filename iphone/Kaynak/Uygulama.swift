import SwiftUI

@main
struct CanliTVApp: App {
    @StateObject private var depo = Depo()
    @StateObject private var oynatici = Oynatici()

    var body: some Scene {
        WindowGroup {
            AnaEkran()
                .environmentObject(depo)
                .environmentObject(oynatici)
                .environment(\.locale, Locale(identifier: "tr_TR"))
                .preferredColorScheme(.dark)
                .tint(Renk.sari)
        }
    }
}

enum Sekme: String, CaseIterable {
    case benim = "Benim TV'm", canli = "Canlı TV", film = "Filmler", dizi = "Diziler", liste = "Listelerim"

    var renk: Color {
        switch self {
        case .benim: return Renk.yazi
        case .canli: return Renk.kirmizi
        case .film: return Renk.yesil
        case .dizi: return Renk.sari
        case .liste: return Renk.mavi
        }
    }
}

struct AnaEkran: View {
    @EnvironmentObject private var depo: Depo
    @EnvironmentObject private var oynatici: Oynatici
    @Environment(\.scenePhase) private var evre
    @State private var sekme = Sekme.benim
    @State private var acilanlar: Set<Sekme> = [.benim]
    @State private var arkaPlandaydi = false

    var body: some View {
        GeometryReader { g in
            let yatay = g.size.width > g.size.height
            let telefon = UIDevice.current.userInterfaceIdiom == .phone
            let tam = oynatici.simdi != nil && (oynatici.film || oynatici.tamEkran || (yatay && telefon))
            VStack(spacing: 0) {
                if oynatici.simdi != nil {
                    Sahne(tam: tam)
                        .frame(maxHeight: tam ? .infinity : min(g.size.width * 9 / 16, g.size.height * 0.42))
                    if !tam { BilgiCubugu() }
                }
                ZStack {
                    // Bir kez açılan sekme açık kalır; arama ve kaydırma yeri kaybolmaz.
                    ForEach(Sekme.allCases, id: \.self) { s in
                        if acilanlar.contains(s) {
                            icerik(s).opacity(s == sekme ? 1 : 0).allowsHitTesting(s == sekme)
                                .accessibilityHidden(s != sekme)
                        }
                    }
                }
                .frame(maxHeight: tam ? 0 : .infinity)
                .opacity(tam ? 0 : 1)
                .clipped()
                if !tam { tuslar }
            }
            .onChange(of: yatay) { yeni in
                if !yeni, oynatici.tamEkran { oynatici.tamEkran = false }
            }
        }
        .background(Renk.zemin.ignoresSafeArea())
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .onAppear {
            oynatici.ilerlemeKaydet = { [weak depo] i in
                Task { @MainActor in depo?.izlemeKaydet(i) }
            }
            #if DEBUG
            Task { await gosterim() }
            #endif
        }
        .onChange(of: evre) { yeni in
            if yeni == .background { arkaPlandaydi = true; oynatici.arkaPlan() }
            if yeni == .active, arkaPlandaydi { arkaPlandaydi = false; oynatici.onPlan() }
        }
    }

    @ViewBuilder private func icerik(_ s: Sekme) -> some View {
        switch s {
        case .benim: BenimTvEkrani { gec(.liste) }
        case .canli: CanliEkrani { gec(.liste) }
        case .film: FilmlerEkrani { gec(.liste) }
        case .dizi: DizilerEkrani { gec(.liste) }
        case .liste: ListelerEkrani()
        }
    }

    private func gec(_ s: Sekme) {
        acilanlar.insert(s)
        sekme = s
    }

    /// Kumandadaki renkli tuşlar.
    private var tuslar: some View {
        HStack(spacing: 0) {
            ForEach(Sekme.allCases, id: \.self) { s in
                Button { gec(s) } label: {
                    VStack(spacing: 7) {
                        Capsule().fill(s.renk.opacity(s == sekme ? 1 : 0.55)).frame(width: 44, height: 12)
                        Text(s.rawValue).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                            .foregroundStyle(s == sekme ? Renk.yazi : Renk.soluk)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                    .background(s == sekme ? Renk.yuksek : .clear)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(s == sekme ? .isSelected : [])
            }
        }
        .background(Renk.panel.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Renk.cizgi.frame(height: 1) }
    }

    #if DEBUG
    /// Yalnızca GitHub'daki ekran görüntüsü testi için; telefona kurulan sürümde yoktur.
    private func gosterim() async {
        let ortam = ProcessInfo.processInfo.environment
        guard let metin = ortam["DENEME_LISTE"] else { return }
        if depo.kaynaklar.isEmpty {
            for ad in ["Birinci liste", "İkinci liste"] {
                _ = await depo.ekle(Kaynak(ad: ad, tur: .dosya), dosya: Data(metin.utf8))
            }
            let k = depo.icerik.tumCanli
            for i in [0, 3, 8, 5] where i < k.count { depo.benimDegistir(k[i]) }
        }
        if let s = ortam["DENEME_SEKME"].flatMap({ Int($0) }) { gec(Sekme.allCases[s]) }
        if ortam["DENEME_CAL"] == "canli", let k = depo.benimKanallar.first {
            oynatici.canliAc(k, liste: depo.benimKanallar)
        }
        if ortam["DENEME_CAL"] == "film", let k = depo.icerik.tumFilmler.first {
            oynatici.filmAc(.init(kanal: k, baslik: k.ad, film: true))
        }
    }
    #endif
}
