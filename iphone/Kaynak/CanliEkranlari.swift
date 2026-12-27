import SwiftUI

struct Logo: View {
    let kanal: Kanal
    var genislik: CGFloat = 50
    var yukseklik: CGFloat = 34
    var body: some View {
        AsyncImage(url: kanal.logo.flatMap { URL(string: $0) }) { resim in
            resim.resizable().scaledToFit()
        } placeholder: {
            Text(kanal.gorunenAd.prefix(1).uppercased(with: Locale(identifier: "tr_TR")))
                .font(.subheadline.bold()).foregroundStyle(Renk.yazi)
        }
        .padding(4)
        .frame(width: genislik, height: yukseklik)
        .background(Color(hex: 0x3A443F), in: RoundedRectangle(cornerRadius: 5))
        .accessibilityHidden(true)
    }
}

struct EkleDugmesi: View {
    @EnvironmentObject private var depo: Depo
    let kanal: Kanal
    var body: some View {
        let secili = depo.benimMi(kanal)
        SimgeDugmesi(simge: secili ? "checkmark.circle.fill" : "plus.circle",
                     etiket: secili ? "Benim TV'mden çıkar" : "Benim TV'me ekle",
                     renk: secili ? Renk.sari : Renk.soluk) { depo.benimDegistir(kanal) }
    }
}

struct KanalSatiri: View {
    @EnvironmentObject private var depo: Depo
    let no: Int
    let kanal: Kanal
    var secili = false
    var ekle = true
    let ac: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: ac) {
                HStack(spacing: 10) {
                    Text("\(no)").font(.numara(26)).foregroundStyle(Renk.sari)
                        .lineLimit(1).minimumScaleFactor(0.5).frame(width: 38, alignment: .leading)
                    Logo(kanal: kanal)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(kanal.gorunenAd).font(.body.weight(.semibold)).foregroundStyle(Renk.yazi).lineLimit(1)
                        Text([kanal.grup, depo.listeAdi(kanal)].compactMap { $0 }.joined(separator: " · "))
                            .font(.subheadline).foregroundStyle(Renk.soluk).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 62)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if ekle { EkleDugmesi(kanal: kanal) }
        }
        .padding(.leading, 14).padding(.trailing, 6)
        .listRowInsets(EdgeInsets())
        .listRowBackground(secili ? Renk.seciliSatir : Renk.zemin)
        .listRowSeparatorTint(Renk.cizgi)
        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
    }
}

/// Arama, kategoriler ve kanal listesi. Canlı TV sekmesi ve kanal ekleme ekranı bunu kullanır.
struct KanalGezgini: View {
    @EnvironmentObject private var depo: Depo
    var seciliKanal: String?
    let sec: (Kanal, [Kanal]) -> Void
    @State private var arama = ""
    @State private var bulunan: [Kanal] = []
    @State private var kategori: String?
    private static let sonAd = "Son izlenenler"

    private var kategoriler: [String] {
        (depo.sonIzlenenler.isEmpty ? [] : [Self.sonAd]) + depo.icerik.canli.map(\.ad)
    }

    private var gosterilen: [Kanal] {
        if !arama.isEmpty { return bulunan }
        guard let kategori else { return depo.icerik.tumCanli }
        if kategori == Self.sonAd { return depo.sonIzlenenler }
        return depo.icerik.canli.first { $0.ad == kategori }?.ogeler ?? []
    }

    var body: some View {
        let kanallar = gosterilen
        VStack(spacing: 10) {
            ListeSecici()
            AramaKutusu(ipucu: "Kanal ara", metin: $arama).padding(.horizontal, 14)
            if arama.isEmpty { Cipler(adlar: kategoriler, secili: $kategori) }
            if kanallar.isEmpty {
                Bos(baslik: "Kanal bulunamadı", aciklama: "Başka bir ad ya da kategori dene.")
                Spacer()
            } else {
                List {
                    ForEach(Array(kanallar.enumerated()), id: \.element.id) { i, k in
                        KanalSatiri(no: i + 1, kanal: k, secili: k.id == seciliKanal) { sec(k, kanallar) }
                    }
                }
                .listStyle(.plain).scrollContentBackground(.hidden)
                .scrollDismissesKeyboard(.immediately)
            }
        }
        .padding(.top, 10)
        .background(Renk.zemin)
        .onChange(of: depo.seciliListe) { _ in kategori = nil }
        .task(id: arama + "|" + (depo.seciliListe ?? "")) {
            try? await Task.sleep(nanoseconds: 200_000_000)
            if Task.isCancelled { return }
            let s = await Icerikler.ara(depo.icerik.tumCanli, arama)
            if !Task.isCancelled { bulunan = s }
        }
    }
}

struct CanliEkrani: View {
    @EnvironmentObject private var depo: Depo
    @EnvironmentObject private var oynatici: Oynatici
    let listeEkle: () -> Void

    var body: some View {
        if depo.icerik.tumCanli.isEmpty {
            ListeYok(baslik: "Kanal yok", listeEkle: listeEkle)
        } else {
            KanalGezgini(seciliKanal: oynatici.simdi?.kanal.id) { oynatici.canliAc($0, liste: $1) }
        }
    }
}

struct ListeYok: View {
    @EnvironmentObject private var depo: Depo
    let baslik: String
    let listeEkle: () -> Void
    var body: some View {
        VStack(spacing: 0) {
            if depo.hazirlaniyor || (depo.yuklenen != nil && !depo.kaynaklar.isEmpty) {
                ProgressView().tint(Renk.sari)
                Text("Listen hazırlanıyor").foregroundStyle(Renk.soluk).padding(.top, 12)
            } else if depo.kaynaklar.isEmpty {
                Bos(baslik: "Önce listeni ekle", aciklama: "M3U linki, dosya ya da Xtream bilgisiyle başlayabilirsin.")
                Button("Liste ekle", action: listeEkle).buttonStyle(Dugme(ana: true))
            } else {
                Bos(baslik: baslik, aciklama: "Eklediğin listelerde bu bölüme ait bir şey bulunamadı.")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Renk.zemin)
    }
}

struct BenimTvEkrani: View {
    @EnvironmentObject private var depo: Depo
    @EnvironmentObject private var oynatici: Oynatici
    let listeEkle: () -> Void
    @State private var secAcik = false
    @State private var duzen: EditMode = .inactive

    var body: some View {
        Group {
            if depo.kaynaklar.isEmpty {
                ListeYok(baslik: "", listeEkle: listeEkle)
            } else {
                VStack(spacing: 10) {
                    HStack(spacing: 8) {
                        Text("Benim TV'm").font(.title2.bold()).foregroundStyle(Renk.yazi)
                        Spacer()
                        if !depo.benimKanallar.isEmpty {
                            Button(duzen == .active ? "Bitti" : "Düzenle") {
                                withAnimation { duzen = duzen == .active ? .inactive : .active }
                            }
                            .buttonStyle(Dugme())
                        }
                        Button("+ Ekle") { secAcik = true }.buttonStyle(Dugme(ana: true))
                    }
                    .padding(.horizontal, 14)
                    if depo.benimKanallar.isEmpty {
                        Spacer()
                        Bos(baslik: "Kendi kanal listeni kur",
                            aciklama: "Ekle'ye dokun, bütün listelerinden istediğin kanalları seç. Hepsi burada, istediğin sırayla durur.")
                        Spacer()
                    } else {
                        List {
                            ForEach(Array(depo.benimKanallar.enumerated()), id: \.element.id) { i, k in
                                KanalSatiri(no: i + 1, kanal: k, secili: k.id == oynatici.simdi?.kanal.id, ekle: false) {
                                    oynatici.canliAc(k, liste: depo.benimKanallar)
                                }
                            }
                            .onMove { depo.benimTasi(depo.benimKanallar, $0, $1) }
                            .onDelete { s in depo.benimSil(s.map { depo.benimKanallar[$0] }) }
                        }
                        .listStyle(.plain).scrollContentBackground(.hidden)
                        .environment(\.editMode, $duzen)
                    }
                }
                .padding(.top, 10)
            }
        }
        .background(Renk.zemin)
        .onChange(of: depo.benimKanallar.isEmpty) { bos in if bos { duzen = .inactive } }
        .sheet(isPresented: $secAcik) { KanalSec() }
    }
}

/// Dokunulan her kanal Benim TV'm'e eklenir ya da çıkarılır; ekran açık kalır.
struct KanalSec: View {
    @EnvironmentObject private var depo: Depo
    @Environment(\.dismiss) private var kapat

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading) {
                    Text("Kanal ekle").font(.title2.bold()).foregroundStyle(Renk.yazi)
                    Text("Benim TV'mde \(depo.benimKanallar.count) kanal var")
                        .font(.subheadline).foregroundStyle(Renk.soluk)
                }
                Spacer()
                Button("Bitti") { kapat() }.buttonStyle(Dugme(ana: true))
            }
            .padding(.horizontal, 14).padding(.top, 18)
            KanalGezgini { k, _ in depo.benimDegistir(k) }
        }
        .background(Renk.zemin.ignoresSafeArea())
    }
}
