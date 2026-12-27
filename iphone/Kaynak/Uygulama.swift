import SwiftUI

@main
struct CanliTVApp: App {
    @StateObject private var depo = Depo()

    var body: some Scene {
        WindowGroup {
            AnaEkran()
                .environmentObject(depo)
                .environment(\.locale, Locale(identifier: "tr_TR"))
                .preferredColorScheme(.dark)
                .tint(.orange)
        }
    }
}

struct Secim: Identifiable {
    let kanal: Kanal
    let liste: [Kanal]
    var id: String { kanal.id }
}

struct AnaEkran: View {
    @EnvironmentObject private var depo: Depo
    @State private var secim: Secim?

    var body: some View {
        TabView {
            BenimTvEkrani(secim: $secim).tabItem { Label("Benim TV'm", systemImage: "play.tv") }
            KanallarEkrani(secim: $secim).tabItem { Label("Kanallar", systemImage: "square.grid.2x2") }
            ListelerEkrani().tabItem { Label("Listeler", systemImage: "list.bullet.rectangle") }
        }
        .fullScreenCover(item: $secim) { s in
            OynaticiEkrani(kanal: s.kanal, liste: s.liste).environmentObject(depo)
        }
    }
}

struct Bos: View {
    let simge: String, baslik: String, aciklama: String
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: simge).font(.system(size: 40)).foregroundStyle(.secondary)
            Text(baslik).font(.headline)
            Text(aciklama).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct KanalBilgisi: View {
    @EnvironmentObject private var depo: Depo
    let kanal: Kanal

    var body: some View {
        HStack(spacing: 12) {
            AsyncImage(url: kanal.logo.flatMap { URL(string: $0) }) { resim in
                resim.resizable().scaledToFit()
            } placeholder: {
                Image(systemName: "tv").foregroundStyle(.secondary)
            }
            .frame(width: 48, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(kanal.ad).foregroundStyle(Color.primary).lineLimit(2)
                if let liste = depo.listeAdi(kanal) {
                    Text(liste).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}

struct KanalSatiri: View {
    @EnvironmentObject private var depo: Depo
    let kanal: Kanal
    let ac: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: ac) { KanalBilgisi(kanal: kanal) }
            Button { depo.benimDegistir(kanal) } label: { EkleSimgesi(secili: depo.benimMi(kanal)) }
                .accessibilityLabel(depo.benimMi(kanal) ? "Benim TV'mden çıkar" : "Benim TV'me ekle")
        }
        .buttonStyle(.plain)
    }
}

struct EkleSimgesi: View {
    let secili: Bool
    var body: some View {
        Image(systemName: secili ? "checkmark.circle.fill" : "plus.circle")
            .font(.title3)
            .foregroundStyle(secili ? Color.orange : Color.secondary)
            .frame(width: 44, height: 44)
    }
}

/// Kategoriler, kanallar ve arama. Hem Kanallar sekmesi hem de kanal seçme ekranı bunu kullanır.
struct KanalGezgini<Satir: View>: View {
    @EnvironmentObject private var depo: Depo
    let kaynak: String?
    @ViewBuilder let satir: (Kanal, [Kanal]) -> Satir
    @State private var arama = ""
    @State private var bulunan: [Kanal] = []
    @State private var araniyor = false

    var body: some View {
        Group {
            if arama.isEmpty {
                List(depo.kategoriler(kaynak)) { k in
                    NavigationLink(value: KategoriYolu(kaynak: kaynak, ad: k.ad)) {
                        HStack {
                            Text(k.ad)
                            Spacer()
                            Text("\(k.kanallar.count)").foregroundStyle(.secondary)
                        }
                    }
                }
            } else if !bulunan.isEmpty {
                List(bulunan) { k in satir(k, bulunan) }
            } else if araniyor {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Bos(simge: "magnifyingglass", baslik: "Kanal bulunamadı", aciklama: "Başka bir ad dene.")
            }
        }
        .navigationDestination(for: KategoriYolu.self) { yol in
            let kanallar = depo.kategoriler(yol.kaynak).first { $0.ad == yol.ad }?.kanallar ?? []
            List(kanallar) { k in satir(k, kanallar) }
                .navigationTitle(yol.ad)
                .navigationBarTitleDisplayMode(.inline)
        }
        .searchable(text: $arama, prompt: "Kanal ara")
        .autocorrectionDisabled()
        .task(id: arama + "|" + (kaynak ?? "")) {
            araniyor = true
            try? await Task.sleep(nanoseconds: 200_000_000)
            if Task.isCancelled { return }
            let sonuc = await depo.ara(arama, kaynak: kaynak)
            if Task.isCancelled { return }
            bulunan = sonuc
            araniyor = false
        }
    }
}

/// Birden çok liste varken hangisinin gösterileceğini seçer.
struct ListeSecici: View {
    @EnvironmentObject private var depo: Depo
    @Binding var kaynak: String?

    var body: some View {
        if depo.kaynaklar.count > 1 {
            Menu {
                Picker("Liste", selection: $kaynak) {
                    Text("Tüm listeler").tag(String?.none)
                    ForEach(depo.kaynaklar) { k in Text(k.ad).tag(String?.some(k.id)) }
                }
            } label: {
                Label(depo.kaynaklar.first { $0.id == kaynak }?.ad ?? "Tüm listeler",
                      systemImage: "line.3.horizontal.decrease.circle")
                    .labelStyle(.titleAndIcon).lineLimit(1)
            }
        }
    }
}

struct KanallarEkrani: View {
    @EnvironmentObject private var depo: Depo
    @Binding var secim: Secim?
    @State private var kaynak: String?

    var body: some View {
        NavigationStack {
            Group {
                if depo.kategoriler.isEmpty {
                    Bos(simge: "tv", baslik: "Henüz kanal yok",
                        aciklama: "Listeler sekmesinden M3U linkini, dosyanı ya da Xtream bilgini ekle.")
                } else {
                    KanalGezgini(kaynak: kaynak) { k, liste in
                        KanalSatiri(kanal: k) { secim = Secim(kanal: k, liste: liste) }
                    }
                }
            }
            .navigationTitle("Kanallar")
            .toolbar { ListeSecici(kaynak: $kaynak) }
            .onChange(of: depo.kaynaklar) { yeni in
                if !yeni.contains(where: { $0.id == kaynak }) { kaynak = nil }
            }
        }
    }
}

struct BenimTvEkrani: View {
    @EnvironmentObject private var depo: Depo
    @Binding var secim: Secim?
    @State private var secAcik = false

    var body: some View {
        NavigationStack {
            Group {
                if depo.benimKanallar.isEmpty {
                    VStack(spacing: 0) {
                        Bos(simge: "play.tv", baslik: "Benim TV'm boş",
                            aciklama: depo.kaynaklar.isEmpty
                                ? "Önce Listeler sekmesinden bir liste ekle."
                                : "Listelerinden sevdiğin kanalları seç, hepsi burada toplansın.")
                        if !depo.kaynaklar.isEmpty {
                            Button("Kanal ekle") { secAcik = true }
                                .buttonStyle(.borderedProminent).padding(.bottom, 60)
                        }
                    }
                } else {
                    List {
                        ForEach(Array(depo.benimKanallar.enumerated()), id: \.element.id) { sira, k in
                            Button { secim = Secim(kanal: k, liste: depo.benimKanallar) } label: {
                                HStack(spacing: 10) {
                                    Text("\(sira + 1)").font(.headline.monospacedDigit())
                                        .foregroundStyle(.orange).frame(minWidth: 26)
                                    KanalBilgisi(kanal: k)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                        .onMove { depo.benimTasi($0, $1) }
                        .onDelete { depo.benimSil($0) }
                    }
                }
            }
            .navigationTitle("Benim TV'm")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    if !depo.benimKanallar.isEmpty { EditButton() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { secAcik = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("Kanal ekle")
                        .disabled(depo.kaynaklar.isEmpty)
                }
            }
            .sheet(isPresented: $secAcik) { KanalSec().environmentObject(depo) }
        }
    }
}

/// Dokunulan her kanal Benim TV'm'e eklenir ya da çıkarılır; ekran açık kalır.
struct KanalSec: View {
    @EnvironmentObject private var depo: Depo
    @Environment(\.dismiss) private var kapat
    @State private var kaynak: String?

    var body: some View {
        NavigationStack {
            KanalGezgini(kaynak: kaynak) { k, _ in
                Button { depo.benimDegistir(k) } label: {
                    HStack {
                        KanalBilgisi(kanal: k)
                        EkleSimgesi(secili: depo.benimMi(k))
                    }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(depo.benimMi(k) ? .isSelected : [])
            }
            .navigationTitle("Kanal ekle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { ListeSecici(kaynak: $kaynak) }
                ToolbarItem(placement: .confirmationAction) { Button("Bitti") { kapat() } }
            }
            .safeAreaInset(edge: .bottom) {
                Text("Benim TV'mde \(depo.benimKanallar.count) kanal var")
                    .font(.subheadline).padding(10).frame(maxWidth: .infinity).background(.bar)
            }
        }
    }
}
