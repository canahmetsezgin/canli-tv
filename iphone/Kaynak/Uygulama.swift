import SwiftUI

/// Uygulamanın üstüne açılan tam ekranlar.
@MainActor
final class Ekranlar: ObservableObject {
    struct Coklu: Identifiable { let id = UUID(); let kanal: Kanal? }
    @Published var coklu: Coklu?
}

@main
struct CanliTVApp: App {
    @UIApplicationDelegateAdaptor(UygulamaTemsilcisi.self) private var temsilci
    @StateObject private var indirici = Indirici()
    @StateObject private var ekranlar = Ekranlar()
    @StateObject private var depo = Depo()
    @StateObject private var oynatici = Oynatici()
    @StateObject private var epg = Epg()
    @StateObject private var hatirlatici = Hatirlatici()

    var body: some Scene {
        WindowGroup {
            AnaEkran()
                .environmentObject(depo)
                .environmentObject(oynatici)
                .environmentObject(epg)
                .environmentObject(indirici)
                .environmentObject(ekranlar)
                .environmentObject(hatirlatici)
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
    @EnvironmentObject private var epg: Epg
    @EnvironmentObject private var indirici: Indirici
    @EnvironmentObject private var ekranlar: Ekranlar
    @EnvironmentObject private var hatirlatici: Hatirlatici
    @Environment(\.scenePhase) private var evre
    @State private var sekme = Sekme.benim
    @State private var acilanlar: Set<Sekme> = [.benim]
    @State private var arkaPlandaydi = false
    #if DEBUG
    @State private var denemeEkrani: AnyView?
    #endif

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
        #if DEBUG
        .sheet(isPresented: Binding(get: { denemeEkrani != nil }, set: { if !$0 { denemeEkrani = nil } })) { denemeEkrani }
        #endif
        .background(Renk.zemin.ignoresSafeArea())
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .onAppear {
            oynatici.ilerlemeKaydet = { [weak depo] i in
                Task { @MainActor in depo?.izlemeKaydet(i) }
            }
            oynatici.kanalAcildi = { [weak depo] k in Task { @MainActor in depo?.kanalIzlendi(k) } }
            oynatici.yerelDosya = { [weak indirici] k in indirici?.yerelDosya(k) }
            oynatici.yedekBul = { [weak depo] k in MainActor.assumeIsolated { depo?.yedekler(k) ?? [] } }
            oynatici.durumBildir = { [weak depo] k, acik in
                Task { @MainActor in
                    depo?.durumKaydet(k, acik: acik)
                    depo?.kapaliKaydet()
                }
            }
            oynatici.boyut = depo.ayar.boyut
            oynatici.boyutDegisti = { [weak depo] b in Task { @MainActor in depo?.ayar.boyut = b } }
            oynatici.arkaPlanSes = depo.ayar.arkaPlanSes
            #if DEBUG
            Deneme.epg = epg
            Deneme.indirici = indirici
            Deneme.ekranlar = ekranlar
            Deneme.ekranAc = { denemeEkrani = $0 }
            Task { await Deneme.calistir(depo, oynatici) { gec($0) } }
            #endif
        }
        .onChange(of: hatirlatici.acilacak) { k in
            guard let k else { return }
            hatirlatici.acilacak = nil
            guard depo.izinli(k) else { return }
            gec(.canli)
            oynatici.canliAc(k, liste: depo.icerik.tumCanli.contains { $0.id == k.id } ? depo.icerik.tumCanli : [k])
        }
        .task(id: "\(depo.hazirlaniyor)|\(depo.kaynaklar.map { $0.id + ($0.epgAdresi ?? "") }.joined())|\(depo.yuklenen ?? "")") {
            guard !depo.hazirlaniyor, depo.yuklenen == nil else { return }
            await hatirlatici.abonelik(depo.kaynaklar)
            for k in depo.kaynaklar { await epg.yukle(k, kanallar: depo.canliKanallar(k.id)) }
        }
        .fullScreenCover(item: $ekranlar.coklu) { c in
            CokluEkran(ilk: c.kanal) { k in
                ekranlar.coklu = nil
                if let k { oynatici.canliAc(k, liste: depo.icerik.tumCanli.contains { $0.id == k.id } ? depo.icerik.tumCanli : [k]) }
            }
        }
        .onChange(of: depo.ayar.arkaPlanSes) { oynatici.arkaPlanSes = $0 }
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
        case .liste: if depo.ayar.cocukAcik { CocukKilidi() } else { ListelerEkrani { gec($0) } }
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
}
