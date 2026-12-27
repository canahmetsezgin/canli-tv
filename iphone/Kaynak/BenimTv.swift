import SwiftUI

struct BenimTvEkrani: View {
    @EnvironmentObject private var depo: Depo
    @EnvironmentObject private var oynatici: Oynatici
    let listeEkle: () -> Void
    @State private var secAcik = false
    @State private var duzen: EditMode = .inactive
    @State private var grup: String?
    @State private var yazilan = ""
    @State private var sorulan: Soru?

    private enum Soru: Equatable { case yeniGrup(Kanal?), grupAdi(String), kanalAdi(Kanal) }

    private var gorunen: [Kanal] {
        grup == nil ? depo.gorunenBenim : depo.gorunenBenim.filter { $0.benimGrup == grup }
    }

    var body: some View {
        Group {
            if depo.kaynaklar.isEmpty { ListeYok(baslik: "", listeEkle: listeEkle) } else { govde }
        }
        .background(Renk.zemin)
        .onChange(of: depo.benimKanallar.isEmpty) { bos in if bos { duzen = .inactive } }
        .onChange(of: depo.ayar.benimGruplar) { g in if let grup, !g.contains(grup) { self.grup = nil } }
        .sheet(isPresented: $secAcik) { KanalSec(grup: grup) }
        .alert(soruBasligi, isPresented: Binding(get: { sorulan != nil }, set: { if !$0 { sorulan = nil } })) {
            TextField("Ad", text: $yazilan)
            Button("Kaydet", action: kaydet)
            Button("Vazgeç", role: .cancel) {}
        }
    }

    private var govde: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Text("Benim TV'm").font(.title2.bold()).foregroundStyle(Renk.yazi)
                Spacer()
                if duzen == .active {
                    Button("Bitti") { withAnimation { duzen = .inactive } }.buttonStyle(Dugme())
                } else if !depo.ayar.cocukAcik {
                    secenekler
                    Button("+ Ekle") { secAcik = true }.buttonStyle(Dugme(ana: true))
                }
            }
            .padding(.horizontal, 14)
            if !depo.ayar.benimGruplar.isEmpty { Cipler(adlar: depo.ayar.benimGruplar, secili: $grup) }
            let kanallar = gorunen
            if kanallar.isEmpty {
                Spacer()
                Bos(baslik: grup.map { "\($0) grubu boş" } ?? "Kendi kanal listeni kur",
                    aciklama: grup == nil
                        ? "Ekle'ye dokun, bütün listelerinden istediğin kanalları seç. Hepsi burada, istediğin sırayla durur."
                        : "Ekle'ye dokun, seçtiğin kanallar bu gruba girer.")
                Spacer()
            } else {
                List {
                    ForEach(Array(kanallar.enumerated()), id: \.element.id) { i, k in
                        KanalSatiri(no: i + 1, kanal: k, secili: k.id == oynatici.simdi?.kanal.id,
                                    son: depo.ayar.cocukAcik ? AnyView(EmptyView()) : AnyView(kanalMenusu(k))) {
                            oynatici.canliAc(k, liste: kanallar)
                        }
                    }
                    .onMove { depo.benimTasi(kanallar, $0, $1) }
                    .onDelete(perform: depo.ayar.cocukAcik ? nil : { s in depo.benimSil(s.map { kanallar[$0] }) })
                }
                .listStyle(.plain).scrollContentBackground(.hidden)
                .environment(\.editMode, $duzen)
            }
        }
        .padding(.top, 10)
    }

    private var secenekler: some View {
        Menu {
            if !depo.benimKanallar.isEmpty {
                Button { withAnimation { duzen = .active } } label: { Label("Sırala ve çıkar", systemImage: "arrow.up.arrow.down") }
            }
            Button { sor(.yeniGrup(nil), "") } label: { Label("Yeni grup", systemImage: "folder.badge.plus") }
            if let grup {
                Button { sor(.grupAdi(grup), grup) } label: { Label("\(grup) adını değiştir", systemImage: "pencil") }
                Button(role: .destructive) { depo.grupDegistir(grup, nil) } label: {
                    Label("\(grup) grubunu sil", systemImage: "trash")
                }
            }
        } label: {
            Text("Düzenle").font(.body.weight(.semibold)).foregroundStyle(Renk.yazi)
                .padding(.horizontal, 16).frame(minHeight: 46)
                .background(Renk.yuksek, in: RoundedRectangle(cornerRadius: 6))
        }
    }

    private func kanalMenusu(_ k: Kanal) -> some View {
        Menu {
            Menu("Gruba koy") {
                ForEach(depo.ayar.benimGruplar, id: \.self) { g in
                    Button { gruba(k, g) } label: {
                        if k.benimGrup == g { Label(g, systemImage: "checkmark") } else { Text(g) }
                    }
                }
                Button("Yeni grup…") { sor(.yeniGrup(k), "") }
                if k.benimGrup != nil { Button("Gruptan çıkar") { gruba(k, nil) } }
            }
            Button("Adını değiştir") { sor(.kanalAdi(k), k.gorunenAd) }
            Button("Benim TV'mden çıkar", role: .destructive) { depo.benimSil([k]) }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 18, weight: .semibold)).foregroundStyle(Renk.soluk)
                .frame(width: 46, height: 46).contentShape(Rectangle())
        }
        .accessibilityLabel("\(k.gorunenAd) seçenekleri")
    }

    private func gruba(_ k: Kanal, _ g: String?) {
        var d = k
        d.benimGrup = g
        depo.benimGuncelle(d)
    }

    private func sor(_ s: Soru, _ ilk: String) { yazilan = ilk; sorulan = s }

    private var soruBasligi: String {
        switch sorulan {
        case .yeniGrup: return "Yeni grup"
        case .grupAdi: return "Grubun adı"
        default: return "Kanalın adı"
        }
    }

    private func kaydet() {
        let ad = yazilan.trimmingCharacters(in: .whitespaces)
        switch sorulan {
        case .yeniGrup(let k):
            guard !ad.isEmpty else { return }
            depo.grupEkle(ad)
            if let k { gruba(k, ad) } else { grup = ad }
        case .grupAdi(let eski):
            depo.grupDegistir(eski, ad)
            if !ad.isEmpty { grup = ad }
        case .kanalAdi(var k):
            k.ozelAd = ad.isEmpty || ad == k.ad ? nil : ad
            depo.benimGuncelle(k)
        case nil: break
        }
    }
}

/// Dokunulan her kanal Benim TV'm'e eklenir ya da çıkarılır; ekran açık kalır.
struct KanalSec: View {
    @EnvironmentObject private var depo: Depo
    @Environment(\.dismiss) private var kapat
    let grup: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading) {
                    Text(grup.map { "\($0) grubuna ekle" } ?? "Kanal ekle").font(.title2.bold()).foregroundStyle(Renk.yazi)
                    Text("Benim TV'mde \(depo.benimKanallar.count) kanal var")
                        .font(.subheadline).foregroundStyle(Renk.soluk)
                }
                Spacer()
                Button("Bitti") { kapat() }.buttonStyle(Dugme(ana: true))
            }
            .padding(.horizontal, 14).padding(.top, 18)
            KanalGezgini { k, _ in depo.benimDegistir(k, grup: grup) }
        }
        .background(Renk.zemin.ignoresSafeArea())
    }
}
