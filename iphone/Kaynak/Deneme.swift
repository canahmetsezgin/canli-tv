#if DEBUG
import SwiftUI

/// GitHub'daki simülatör testleri. Telefona kurulan sürümde bulunmaz.
@MainActor
enum Deneme {
    static var satirlar: [String] = []
    static let dosya = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("deneme.txt")

    static func yaz(_ s: String) {
        satirlar.append(s)
        try? satirlar.joined(separator: "\n").write(to: dosya, atomically: true, encoding: .utf8)
    }

    static func sina(_ ad: String, _ tamam: Bool) { yaz((tamam ? "GECTI " : "KALDI ") + ad) }

    static func bekle(_ saniye: Double = 25, _ kosul: () -> Bool) async -> Bool {
        let son = Date().addingTimeInterval(saniye)
        while Date() < son {
            if kosul() { return true }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        return kosul()
    }

    static func uyu(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }

    static func calistir(_ depo: Depo, _ o: Oynatici, _ gec: @escaping (Sekme) -> Void) async {
        let ortam = ProcessInfo.processInfo.environment
        guard let is_ = ortam["DENEME"] else { return }
        _ = await bekle { !depo.hazirlaniyor }
        if depo.kaynaklar.isEmpty {
            for (h, ad) in [("bir", "Ev listesi"), ("iki", "Yazlık")] {
                let k = Kaynak(ad: ad, tur: .xtream, adres: "127.0.0.1:8099", kullanici: h, sifre: h)
                sina("liste eklendi: \(ad)", await depo.ekle(k))
            }
        }
        guard depo.kaynaklar.count == 2 else { yaz("BITTI"); return }
        if is_ == "test" { await testler(depo, o); yaz("BITTI"); return }
        depo.seciliListe = depo.kaynaklar[0].id
        await ekran(is_, depo, o, gec)
    }

    static func testler(_ depo: Depo, _ o: Oynatici) async {
        let bir = depo.kaynaklar[0].id, iki = depo.kaynaklar[1].id
        // Liste ayırma
        sina("yeni eklenen liste açılır", depo.seciliListe == iki)
        sina("yalnız ikinci liste görünür", depo.icerik.tumCanli.allSatisfy { $0.kaynakKimligi == iki } && depo.icerik.tumCanli.count == 4)
        depo.seciliListe = bir
        sina("yalnız birinci liste görünür", depo.icerik.tumCanli.count == 10 && depo.icerik.tumFilmler.count == 9 && depo.icerik.tumDiziler.count == 3)
        depo.seciliListe = nil
        sina("tüm listeler birlikte", depo.icerik.tumCanli.count == 14)
        depo.seciliListe = bir
        // Kategori gizleme
        let g = depo.icerik.gruplar.first { $0.ad == "Yabancı" }!
        depo.ayar.gizli = [g.id]
        sina("kategori gizlenir", await bekle(5) { depo.icerik.tumCanli.count == 9 } && depo.icerik.gruplar.contains { $0.id == g.id })
        depo.ayar.gizli = []
        sina("kategori geri gelir", await bekle(5) { depo.icerik.tumCanli.count == 10 })
        // Benim TV'm
        for k in depo.icerik.tumCanli.prefix(3) where !depo.benimMi(k) { depo.benimDegistir(k) }
        let ilk = depo.benimKanallar.map(\.id)
        depo.benimTasi(depo.benimKanallar, [0], 3)
        sina("sıralama", depo.benimKanallar.map(\.id) == [ilk[1], ilk[2], ilk[0]])
        // Film favorisi
        let film = depo.icerik.tumFilmler[0]
        depo.favoriDegistir(film)
        sina("film favorisi", depo.favoriFilmler.map(\.id) == [film.id])
        // Canlı yayın
        o.canliAc(depo.icerik.tumCanli[0], liste: depo.icerik.tumCanli)
        sina("canlı yayın oynar", await bekle { o.durum == .oynuyor })
        sina("son izlenenlere girer", await bekle(3) { depo.sonIzlenenler.first?.id == depo.icerik.tumCanli[0].id })
        for b in Boyut.allCases { o.boyut = b; await uyu(0.6) }
        sina("görüntü boyutu hatırlanır", await bekle(3) { depo.ayar.boyut == .kare })
        o.boyut = .sigdir
        o.gec(1)
        sina("sonraki kanal", await bekle { o.durum == .oynuyor && o.simdi?.kanal.id == depo.icerik.tumCanli[1].id })
        o.uykuKur(15); sina("uyku kurulur", o.uyku != nil); o.uykuKur(nil); sina("uyku iptal", o.uyku == nil)
        // Film
        o.filmAc(.init(kanal: film, baslik: film.ad, film: true))
        sina("film oynar", await bekle { o.durum == .oynuyor && o.zaman.toplam > 100 })
        o.git(60); await uyu(3)
        sina("ileri sarar", o.zaman.saniye > 58 && o.zaman.saniye < 75)
        o.duraklatDevam(); await uyu(1); let an = o.zaman.saniye; await uyu(2)
        sina("duraklar", o.durum == .duraklatildi && abs(o.zaman.saniye - an) < 0.6)
        o.duraklatDevam()
        sina("devam eder", await bekle(6) { o.zaman.saniye > an + 1 })
        sina("iki ses, iki altyazı", o.sesIzleri.count == 2 && o.altyazilar.count == 3)
        let ses = o.sesIzleri.last!.id; o.seciliSes = ses
        sina("ses değişir", await bekle(4) { o.seciliSes == ses })
        o.seciliAltyazi = o.altyazilar.last!.id
        sina("altyazı değişir", await bekle(4) { o.seciliAltyazi == o.altyazilar.last!.id })
        o.kapat()
        sina("kaldığı yer saklanır", await bekle(4) { (depo.izleme(film)?.saniye ?? 0) > 55 })
        // Dizi
        let d = try? await Yukleyici.diziDetayi(depo.kaynaklar[0], no: depo.icerik.tumDiziler[0].xtreamNo ?? "")
        sina("dizi bölümleri", d?.bolumler.count == 6)
        // Yedek
        let yedek = depo.yedekVerisi()!
        let once = depo.benimKanallar
        depo.benimSil(once)
        sina("yedekten döner", await depo.yedektenAl(yedek) && depo.benimKanallar.map(\.id) == once.map(\.id))
        sina("bozuk yedek reddedilir", await depo.yedektenAl(Data("x".utf8)) == false)
        depo.hata = nil
        // Arka plan: kabuk betiği başka uygulama açar, sonra geri döner.
        o.filmAc(.init(kanal: film, baslik: film.ad, film: true))
        _ = await bekle { o.durum == .oynuyor && o.zaman.saniye > 1 }
        let oncekiAn = o.zaman.saniye
        yaz("ARKAPLAN")
        var arkada = 0.0
        _ = await bekle(40) {
            if UIApplication.shared.applicationState == .background { arkada = o.zaman.saniye }
            return arkada > 0 && UIApplication.shared.applicationState == .active
        }
        sina("arka planda ses sürer (\(Int(oncekiAn)) → \(Int(arkada)) sn)", arkada > oncekiAn + 5)
        let donus = o.zaman.saniye
        sina("geri dönünce oynar", await bekle(8) { o.zaman.saniye > donus + 1 && o.durum == .oynuyor })
        sina("görüntü geri gelir", await bekle(8) { o.goruntuVar })
        o.kapat()
    }

    static func ekran(_ ad: String, _ depo: Depo, _ o: Oynatici, _ gec: (Sekme) -> Void) async {
        switch ad {
        case "benim": gec(.benim)
        case "canli":
            gec(.canli)
            o.canliAc(depo.icerik.tumCanli[0], liste: depo.icerik.tumCanli)
        case "film": gec(.film)
        case "dizi": gec(.dizi)
        case "liste": gec(.liste)
        case "oynat":
            gec(.film)
            let f = depo.icerik.tumFilmler[1]
            o.filmAc(.init(kanal: f, baslik: f.ad, film: true), baslangic: 20)
        default: break
        }
    }
}
#endif
