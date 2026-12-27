import SwiftUI

struct Afis: View {
    let ad: String
    let resim: String?
    var body: some View {
        Color(hex: 0x3A443F)
            .aspectRatio(2 / 3, contentMode: .fit)
            .overlay {
                AsyncImage(url: resim.flatMap { URL(string: $0) }) { r in
                    r.resizable().scaledToFill()
                } placeholder: {
                    Text(ad).font(.subheadline.weight(.semibold)).foregroundStyle(Renk.yazi)
                        .multilineTextAlignment(.center).lineLimit(5).padding(8)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .accessibilityHidden(true)
    }
}

protocol Afisli: Identifiable, Aranabilir where ID == String {
    var ad: String { get }
    var logo: String? { get }
}
extension Kanal: Afisli {}
extension Dizi: Afisli {}

struct AfisKarti<Oge: Afisli>: View {
    let oge: Oge
    let ac: (Oge) -> Void
    var body: some View {
        Button { ac(oge) } label: {
            VStack(alignment: .leading, spacing: 5) {
                Afis(ad: oge.ad, resim: oge.logo)
                Text(oge.ad).font(.footnote.weight(.medium)).foregroundStyle(Renk.yazi)
                    .lineLimit(2, reservesSpace: true).multilineTextAlignment(.leading)
            }
        }
        .buttonStyle(.plain)
    }
}

/// Filmler ve Diziler aynı düzeni kullanır: raflar, kategori seçilince ızgara, aramada sonuçlar.
struct AfisGezgini<Oge: Afisli>: View {
    @EnvironmentObject private var depo: Depo
    let ipucu: String
    let gruplar: [Grup<Oge>]
    let hepsi: [Oge]
    let favoriler: [Oge]
    let devam: [Izleme]
    let devamEt: (Izleme) -> Void
    let ac: (Oge) -> Void
    @State private var arama = ""
    @State private var bulunan: [Oge] = []
    @State private var kategori: String?

    private let favoriAd = "Favorilerim"
    private let sutunlar = [GridItem(.adaptive(minimum: 104, maximum: 170), spacing: 12, alignment: .top)]

    private var tumGruplar: [Grup<Oge>] {
        (favoriler.isEmpty ? [] : [Grup(ad: favoriAd, ogeler: favoriler)]) + gruplar
    }

    var body: some View {
        VStack(spacing: 10) {
            ListeSecici()
            AramaKutusu(ipucu: ipucu, metin: $arama).padding(.horizontal, 14)
            if arama.isEmpty { Cipler(adlar: tumGruplar.map(\.ad), secili: $kategori) }
            ScrollView {
                if !arama.isEmpty {
                    if bulunan.isEmpty { Bos(baslik: "Sonuç yok", aciklama: "Başka bir ad dene.") } else { izgara(bulunan) }
                } else if let kategori {
                    izgara(tumGruplar.first { $0.ad == kategori }?.ogeler ?? [])
                } else {
                    raflar
                }
            }
            .scrollDismissesKeyboard(.immediately)
            .id((kategori ?? "") + (arama.isEmpty ? "" : "?"))
        }
        .padding(.top, 10)
        .background(Renk.zemin)
        .onChange(of: depo.seciliListe) { _ in kategori = nil }
        .task(id: arama + "|" + (depo.seciliListe ?? "")) {
            try? await Task.sleep(nanoseconds: 200_000_000)
            if Task.isCancelled { return }
            let s = await Icerikler.ara(hepsi, arama)
            if !Task.isCancelled { bulunan = s }
        }
    }

    private func izgara(_ ogeler: [Oge]) -> some View {
        LazyVGrid(columns: sutunlar, spacing: 16) {
            ForEach(ogeler) { AfisKarti(oge: $0, ac: ac) }
        }
        .padding(14)
    }

    private var raflar: some View {
        LazyVStack(alignment: .leading, spacing: 20) {
            if !devam.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("İzlemeye devam et").font(.title3.bold()).foregroundStyle(Renk.yazi).padding(.horizontal, 14)
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 10) {
                            ForEach(devam) { i in devamKarti(i) }
                        }
                        .padding(.horizontal, 14)
                    }
                    .frame(height: 74)
                }
            }
            ForEach(tumGruplar) { g in
                VStack(alignment: .leading, spacing: 8) {
                    Button { kategori = g.ad } label: {
                        HStack {
                            Text(g.ad).font(.title3.bold()).foregroundStyle(Renk.yazi).lineLimit(1)
                            Spacer()
                            Text("Tümü (\(g.ogeler.count))").font(.subheadline.weight(.semibold))
                                .foregroundStyle(Renk.sari)
                        }
                        .frame(minHeight: 32)
                    }
                    .buttonStyle(.plain).padding(.horizontal, 14)
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 10) {
                            ForEach(g.ogeler.prefix(15)) { AfisKarti(oge: $0, ac: ac).frame(width: 112) }
                        }
                        .padding(.horizontal, 14)
                    }
                    .frame(height: 214)
                }
            }
        }
        .padding(.vertical, 6)
    }

    private func devamKarti(_ i: Izleme) -> some View {
        Button { devamEt(i) } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: "play.fill").foregroundStyle(Renk.sari)
                    Text(i.baslik).font(.subheadline.weight(.semibold)).foregroundStyle(Renk.yazi).lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                IlerlemeCubugu(oran: i.saniye / max(i.toplam, 1))
            }
            .padding(10).frame(width: 220, height: 74, alignment: .leading)
            .background(Renk.yuksek, in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
    }
}

struct FilmlerEkrani: View {
    @EnvironmentObject private var depo: Depo
    @EnvironmentObject private var oynatici: Oynatici
    let listeEkle: () -> Void
    @State private var secilen: Kanal?

    var body: some View {
        if depo.icerik.tumFilmler.isEmpty {
            ListeYok(baslik: "Film yok", listeEkle: listeEkle)
        } else {
            AfisGezgini(ipucu: "Film ara", gruplar: depo.icerik.filmler, hepsi: depo.icerik.tumFilmler,
                        favoriler: depo.favoriFilmler,
                        devam: depo.gorunenIzlenenler.filter { !$0.dizi },
                        devamEt: { i in
                            oynatici.filmAc(.init(kanal: i.kanal, baslik: i.baslik, film: true), baslangic: i.saniye)
                        },
                        ac: { secilen = $0 })
                .sheet(item: $secilen) { FilmDetayi(film: $0) }
        }
    }
}

struct DetayBasligi: View {
    let ad: String, grup: String, resim: String?, ozet: String?
    let favori: Bool
    let favoriDegistir: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                Afis(ad: ad, resim: resim).frame(width: 120)
                VStack(alignment: .leading, spacing: 6) {
                    Text(ad).font(.title2.bold()).foregroundStyle(Renk.yazi)
                    Text(grup).font(.subheadline).foregroundStyle(Renk.soluk)
                    Button(action: favoriDegistir) {
                        Label(favori ? "Favorilerimde" : "Favorilere ekle", systemImage: favori ? "heart.fill" : "heart")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(favori ? Renk.kirmizi : Renk.yazi)
                            .frame(minHeight: 44)
                    }
                }
            }
            if let ozet { Text(ozet).foregroundStyle(Renk.yazi) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct FilmDetayi: View {
    @EnvironmentObject private var depo: Depo
    @EnvironmentObject private var oynatici: Oynatici
    @Environment(\.dismiss) private var kapat
    let film: Kanal
    @State private var ozet: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                DetayBasligi(ad: film.ad, grup: film.grup, resim: film.logo, ozet: ozet,
                             favori: depo.favoriMi(film)) { depo.favoriDegistir(film) }
                HStack {
                    if let i = depo.izleme(film) {
                        Button("Devam et (\(Metin.sure(i.saniye)))") { oynat(i.saniye) }.buttonStyle(Dugme(ana: true))
                        Button("Baştan izle") { oynat(0) }.buttonStyle(Dugme())
                    } else {
                        Button { oynat(0) } label: { Label("Oynat", systemImage: "play.fill") }
                            .buttonStyle(Dugme(ana: true))
                    }
                    if !depo.ayar.cocukAcik { IndirDugmesi(kanal: film, baslik: film.ad, dizi: false) }
                }
            }
            .padding(20)
        }
        .background(Renk.zemin.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .task {
            if let k = depo.kaynak(film.kaynakKimligi) { ozet = await Yukleyici.filmOzeti(k, film) }
        }
    }

    private func oynat(_ saniye: Double) {
        kapat()
        oynatici.filmAc(.init(kanal: film, baslik: film.ad, film: true), baslangic: saniye)
    }
}

struct DizilerEkrani: View {
    @EnvironmentObject private var depo: Depo
    @EnvironmentObject private var oynatici: Oynatici
    let listeEkle: () -> Void
    @State private var secilen: Dizi?

    var body: some View {
        if depo.icerik.tumDiziler.isEmpty {
            ListeYok(baslik: "Dizi yok", listeEkle: listeEkle)
        } else {
            AfisGezgini(ipucu: "Dizi ara", gruplar: depo.icerik.diziler, hepsi: depo.icerik.tumDiziler,
                        favoriler: depo.favoriDiziler,
                        devam: depo.gorunenIzlenenler.filter(\.dizi),
                        devamEt: { i in
                            oynatici.filmAc(.init(kanal: i.kanal, baslik: i.baslik, film: true, dizi: true),
                                            baslangic: i.saniye)
                        },
                        ac: { secilen = $0 })
                .sheet(item: $secilen) { DiziDetayi(dizi: $0) }
        }
    }
}

struct DiziDetayi: View {
    @EnvironmentObject private var depo: Depo
    @EnvironmentObject private var oynatici: Oynatici
    @Environment(\.dismiss) private var kapat
    let dizi: Dizi
    @State private var bolumler: [Bolum] = []
    @State private var ozet: String?
    @State private var sezon = 1
    @State private var yukleniyor = true
    @State private var hata: String?

    private var sezonlar: [Int] { Array(Set(bolumler.map(\.sezon))).sorted() }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                DetayBasligi(ad: dizi.ad, grup: dizi.grup, resim: dizi.logo, ozet: ozet,
                             favori: depo.favoriMi(dizi)) { depo.favoriDegistir(dizi) }
                if yukleniyor {
                    ProgressView().tint(Renk.sari).frame(maxWidth: .infinity).padding(30)
                } else if let hata {
                    Bos(baslik: "Bölümler alınamadı", aciklama: hata)
                    Button("Tekrar dene") { Task { await yukle() } }.buttonStyle(Dugme(ana: true))
                        .frame(maxWidth: .infinity)
                } else {
                    if sezonlar.count > 1 {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(sezonlar, id: \.self) { s in
                                    Button("\(s). Sezon") { sezon = s }.buttonStyle(Dugme(ana: s == sezon))
                                }
                            }
                        }
                    }
                    LazyVStack(spacing: 0) {
                        ForEach(bolumler.filter { $0.sezon == sezon }) { satir($0) }
                    }
                }
            }
            .padding(20)
        }
        .background(Renk.zemin.ignoresSafeArea())
        .presentationDragIndicator(.visible)
        .task { await yukle() }
    }

    private func satir(_ b: Bolum) -> some View {
        let i = depo.izleme(b.kanal)
        return HStack(spacing: 0) {
            Button { oynat(b, i?.saniye ?? 0) } label: {
                VStack(spacing: 8) {
                    HStack(spacing: 12) {
                        Text("\(b.no)").font(.numara(26)).foregroundStyle(Renk.sari).frame(minWidth: 34, alignment: .leading)
                        Text(b.baslik).foregroundStyle(Renk.yazi).lineLimit(2).multilineTextAlignment(.leading)
                        Spacer()
                        Image(systemName: "play.fill").foregroundStyle(Renk.soluk)
                    }
                    if let i { IlerlemeCubugu(oran: i.saniye / max(i.toplam, 1)) }
                }
                .frame(minHeight: 56).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if !depo.ayar.cocukAcik { IndirDugmesi(kanal: b.kanal, baslik: isYap(b).baslik, dizi: true) }
        }
        .overlay(alignment: .bottom) { Renk.cizgi.frame(height: 1) }
    }

    private func isYap(_ b: Bolum) -> Oynatici.Is {
        .init(kanal: b.kanal, baslik: "\(dizi.ad) S\(b.sezon) B\(b.no)", film: true, dizi: true)
    }

    private func oynat(_ b: Bolum, _ saniye: Double) {
        kapat()
        oynatici.filmAc(isYap(b), liste: bolumler.map(isYap), baslangic: saniye)
    }

    private func yukle() async {
        yukleniyor = true
        hata = nil
        var gelen = dizi.bolumler
        if let no = dizi.xtreamNo {
            do {
                guard let k = depo.kaynak(dizi.kaynak) else { throw UygulamaHatasi("Bu dizinin listesi silinmiş.") }
                let d = try await Yukleyici.diziDetayi(k, no: no)
                ozet = d.ozet
                gelen = d.bolumler
                if gelen.isEmpty { throw UygulamaHatasi("Bu dizide bölüm yok.") }
            } catch {
                hata = error.localizedDescription
            }
        }
        bolumler = gelen.sorted { ($0.sezon, $0.no) < ($1.sezon, $1.no) }
        // Yarım kalan bölümün sezonuyla aç.
        let yarim = depo.izlenenler.lazy.compactMap { i in gelen.first { $0.id == i.id } }.first
        sezon = yarim?.sezon ?? sezonlar.first ?? 1
        yukleniyor = false
    }
}
