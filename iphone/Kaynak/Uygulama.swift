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
            KanallarEkrani(secim: $secim).tabItem { Label("Kanallar", systemImage: "tv") }
            FavorilerEkrani(secim: $secim).tabItem { Label("Favoriler", systemImage: "star") }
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

struct KanalSatiri: View {
    @EnvironmentObject private var depo: Depo
    let kanal: Kanal
    let ac: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: ac) {
                HStack(spacing: 12) {
                    AsyncImage(url: kanal.logo.flatMap { URL(string: $0) }) { resim in
                        resim.resizable().scaledToFit()
                    } placeholder: {
                        Image(systemName: "tv").foregroundStyle(.secondary)
                    }
                    .frame(width: 48, height: 34)
                    Text(kanal.ad).foregroundStyle(Color.primary).lineLimit(2)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            Button { depo.favoriDegistir(kanal) } label: {
                Image(systemName: depo.favoriMi(kanal) ? "star.fill" : "star").frame(width: 44, height: 44)
            }
            .accessibilityLabel(depo.favoriMi(kanal) ? "Favorilerden çıkar" : "Favorilere ekle")
        }
        .buttonStyle(.plain)
    }
}

struct KanallarEkrani: View {
    @EnvironmentObject private var depo: Depo
    @Binding var secim: Secim?
    @State private var arama = ""
    @State private var bulunan: [Kanal] = []

    var body: some View {
        NavigationStack {
            Group {
                if depo.kategoriler.isEmpty {
                    Bos(simge: "tv", baslik: "Henüz kanal yok",
                        aciklama: "Listeler sekmesinden M3U linkini, dosyanı ya da Xtream bilgini ekle.")
                } else if arama.isEmpty {
                    List(depo.kategoriler) { k in
                        NavigationLink(value: k.ad) {
                            HStack {
                                Text(k.ad)
                                Spacer()
                                Text("\(k.kanallar.count)").foregroundStyle(.secondary)
                            }
                        }
                    }
                } else if bulunan.isEmpty {
                    Bos(simge: "magnifyingglass", baslik: "Kanal bulunamadı", aciklama: "Başka bir ad dene.")
                } else {
                    List(bulunan) { k in
                        KanalSatiri(kanal: k) { secim = Secim(kanal: k, liste: bulunan) }
                    }
                }
            }
            .navigationTitle("Kanallar")
            .navigationDestination(for: String.self) { ad in
                let kanallar = depo.kategoriler.first { $0.ad == ad }?.kanallar ?? []
                List(kanallar) { k in
                    KanalSatiri(kanal: k) { secim = Secim(kanal: k, liste: kanallar) }
                }
                .navigationTitle(ad)
                .navigationBarTitleDisplayMode(.inline)
            }
            .searchable(text: $arama, prompt: "Kanal ara")
            .autocorrectionDisabled()
            .task(id: arama) { await ara() }
        }
    }

    private func ara() async {
        let aranan = Metin.sade(arama.trimmingCharacters(in: .whitespaces))
        guard !aranan.isEmpty else { bulunan = []; return }
        try? await Task.sleep(nanoseconds: 200_000_000)
        if Task.isCancelled { return }
        let hepsi = depo.tumKanallar
        let sonuc = await Task.detached {
            Array(hepsi.lazy.filter { $0.aramaAnahtari.contains(aranan) }.prefix(300))
        }.value
        if !Task.isCancelled { bulunan = sonuc }
    }
}

struct FavorilerEkrani: View {
    @EnvironmentObject private var depo: Depo
    @Binding var secim: Secim?

    var body: some View {
        NavigationStack {
            Group {
                if depo.favoriler.isEmpty {
                    Bos(simge: "star", baslik: "Favorin yok",
                        aciklama: "Bir kanalın yanındaki yıldıza dokun, burada görünsün.")
                } else {
                    List {
                        ForEach(depo.favoriler) { k in
                            KanalSatiri(kanal: k) { secim = Secim(kanal: k, liste: depo.favoriler) }
                        }
                        .onMove { depo.favoriTasi($0, $1) }
                    }
                    .toolbar { EditButton() }
                }
            }
            .navigationTitle("Favoriler")
        }
    }
}
