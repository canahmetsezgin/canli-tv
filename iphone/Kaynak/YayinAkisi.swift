import SwiftUI

/// Tek kanalın günlük akışı: geçmişten izleme, şimdiki program, gelecek için hatırlatma.
struct YayinAkisi: View {
    @EnvironmentObject private var depo: Depo
    @EnvironmentObject private var epg: Epg
    @EnvironmentObject private var oynatici: Oynatici
    @EnvironmentObject private var hatirlatici: Hatirlatici
    @Environment(\.dismiss) private var kapat
    let kanal: Kanal
    @State private var programlar: [Program] = []
    @State private var yukleniyor = true

    private var gunler: [(gun: Date, programlar: [Program])] {
        Dictionary(grouping: programlar) { Calendar.current.startOfDay(for: $0.bas) }
            .sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if yukleniyor {
                    ProgressView().tint(Renk.sari).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if programlar.isEmpty {
                    Bos(baslik: "Yayın akışı yok",
                        aciklama: "Bu kanal için akış bilgisi gelmiyor. Sağlayıcın ayrı bir XMLTV adresi verdiyse listenin sayfasından ekleyebilirsin.")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollViewReader { kaydir in
                        List {
                            ForEach(gunler, id: \.gun) { g in
                                Section {
                                    ForEach(g.programlar, id: \.bas) { p in satir(p).id(p.bas) }
                                } header: {
                                    Text(g.gun.formatted(.dateTime.weekday(.wide).day().month(.wide)
                                        .locale(Locale(identifier: "tr_TR")))).foregroundStyle(Renk.soluk)
                                }
                                .textCase(nil)
                            }
                        }
                        .listStyle(.plain).scrollContentBackground(.hidden)
                        .onAppear {
                            if let s = programlar.first(where: { $0.son > Date() }) { kaydir.scrollTo(s.bas, anchor: .top) }
                        }
                    }
                }
            }
            .background(Renk.zemin.ignoresSafeArea())
            .navigationTitle(kanal.gorunenAd)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Bitti") { kapat() } }
            .alert("Bildirimlere izin verilmedi", isPresented: $hatirlatici.izinYok) {
                Button("Ayarları aç") {
                    if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
                }
                Button("Vazgeç", role: .cancel) {}
            } message: { Text("Hatırlatma için Ayarlar'dan Canlı TV bildirimlerini aç.") }
        }
        .task {
            let yerel = epg.programlar(kanal)
            if let k = depo.kaynak(kanal.kaynakKimligi), k.tur == .xtream, kanal.arsivGun != nil || yerel.isEmpty {
                programlar = await Yukleyici.tamAkis(k, kanal)
            }
            if programlar.isEmpty { programlar = yerel }
            yukleniyor = false
        }
    }

    private func arsiv(_ p: Program) -> String? {
        guard p.son < Date(), let k = depo.kaynak(kanal.kaynakKimligi) else { return nil }
        return Yukleyici.arsivAdresi(k, kanal, p)
    }

    private func satir(_ p: Program) -> some View {
        let an = Date()
        let suan = p.bas <= an && p.son > an
        let adres = arsiv(p)
        return HStack(spacing: 12) {
            Text(p.bas.formatted(date: .omitted, time: .shortened)).font(.numara(20))
                .foregroundStyle(suan ? Renk.sari : Renk.soluk).frame(width: 54, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                Text(p.ad).fontWeight(.semibold).foregroundStyle(p.son < an && adres == nil ? Renk.soluk : Renk.yazi)
                if suan { IlerlemeCubugu(oran: p.oran) }
                if let a = p.aciklama { Text(a).font(.subheadline).foregroundStyle(Renk.soluk).lineLimit(2) }
            }
            Spacer(minLength: 0)
            if let adres {
                SimgeDugmesi(simge: "play.circle", etiket: "\(p.ad), baştan izle", renk: Renk.sari) {
                    kapat()
                    let k = Kanal(kaynak: kanal.kaynakKimligi, ad: p.ad, grup: "", logo: nil, adres: adres,
                                  userAgent: kanal.userAgent, referer: kanal.referer)
                    oynatici.filmAc(.init(kanal: k, baslik: "\(kanal.gorunenAd) · \(p.ad)", film: true, arsiv: true))
                }
            } else if p.bas > an {
                let kurulu = hatirlatici.kurulu.contains(Hatirlatici.kimlik(kanal, p))
                SimgeDugmesi(simge: kurulu ? "bell.fill" : "bell", etiket: kurulu ? "Hatırlatmayı kaldır" : "Hatırlat",
                             renk: kurulu ? Renk.sari : Renk.soluk) {
                    Task { await hatirlatici.degistir(kanal, p) }
                }
            }
        }
        .frame(minHeight: 52)
        .listRowBackground(suan ? Renk.seciliSatir : Renk.zemin)
        .listRowSeparatorTint(Renk.cizgi)
    }
}
