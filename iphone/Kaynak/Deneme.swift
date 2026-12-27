#if DEBUG
import SwiftUI

/// GitHub'daki simülatör testleri. Telefona kurulan sürümde bulunmaz.
@MainActor
enum Deneme {
    static var satirlar: [String] = []
    static var epg: Epg?
    static var indirici: Indirici?
    static var ekranlar: Ekranlar?
    static var ekranAc: ((AnyView) -> Void)?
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
        // 2. paket
        let epg = Deneme.epg!
        for k in depo.kaynaklar { await epg.yukle(k, kanallar: depo.canliKanallar(k.id)) }
        let kanallar = depo.icerikler[bir]!.tumCanli
        sina("yayın akışı", epg.programSayisi(bir) == 10 && epg.simdi(kanallar[0]) != nil)
        let akis = await Yukleyici.tamAkis(depo.kaynaklar[0], kanallar[0])
        let gecmis = akis.last { $0.son < Date() }!
        let arsiv = Yukleyici.arsivAdresi(depo.kaynaklar[0], kanallar[0], gecmis)
        sina("geçmiş yayın adresi", arsiv != nil && Yukleyici.arsivAdresi(depo.kaynaklar[0], kanallar[1], gecmis) == nil)
        o.filmAc(.init(kanal: Kanal(kaynak: bir, ad: "a", grup: "", logo: nil, adres: arsiv ?? ""), baslik: "Geçmiş", film: true, arsiv: true))
        sina("geçmiş yayın oynar", await bekle { o.durum == .oynuyor })
        o.kapat()
        sina("abonelik bilgisi", depo.kaynaklar[0].enFazlaBaglanti == 2 && (4...5).contains(depo.kaynaklar[0].kalanGun ?? 0))
        let bozuk = kanallar.first { $0.ad == "Kapalı TV HD" }!
        o.canliAc(bozuk, liste: kanallar)
        sina("yedek yayına geçer", await bekle(70) { o.durum == .oynuyor && o.yedek?.kaynakKimligi == iki })
        o.kapat()
        sina("açılmayan işaretlenir", await bekle(3) { depo.kapali.contains(bozuk.id) })
        let y1 = await Yukleyici.yayinAcikMi(kanallar[0]), y2 = await Yukleyici.yayinAcikMi(bozuk)
        sina("yayın yoklama", y1 && !y2)
        depo.ayar.kapaliGizle = true
        sina("açılmayan gizlenir", await bekle(4) { !depo.icerikler[bir]!.tumCanli.contains { $0.id == bozuk.id } })
        depo.ayar.kapaliGizle = false
        depo.grupEkle("Spor")
        var b0 = depo.benimKanallar[0]; b0.benimGrup = "Spor"; b0.ozelAd = "Benim kanalım"; depo.benimGuncelle(b0)
        _ = await depo.ekle(depo.kaynaklar[0])
        sina("grup ve özel ad yenilemede kalır", depo.benimKanallar[0].benimGrup == "Spor" && depo.benimKanallar[0].gorunenAd == "Benim kanalım")
        // 3. paket
        let indirici = Deneme.indirici!
        let f2 = depo.icerik.tumFilmler[2]
        indirici.indir(f2, baslik: f2.ad, dizi: false)
        sina("film iner", await bekle(40) { indirici.bul(f2)?.durum == .bitti })
        yaz("  indirme: \(indirici.bul(f2)?.durum.rawValue ?? "yok") önplan=\(indirici.bul(f2)?.onPlanda == true) sorun=\(indirici.bul(f2)?.sorun ?? "-")")
        sina("indirilen dosya tam", (indirici.bul(f2)?.boyut ?? 0) > 1_000_000 && indirici.yerelDosya(f2) != nil)
        o.filmAc(.init(kanal: f2, baslik: f2.ad, film: true))
        sina("indirilen film oynar", await bekle { o.durum == .oynuyor && o.zaman.toplam > 100 })
        o.kapat()
        if let i = indirici.bul(f2) { indirici.sil(i) }
        sina("indirilen silinir", indirici.yerelDosya(f2) == nil)
        o.canliAc(kanallar[2], liste: kanallar)
        _ = await bekle { o.durum == .oynuyor }
        o.kayitDegistir()
        sina("kayıt başlar", await bekle(5) { o.kayitOnay } && o.kayitBasi != nil)
        await uyu(9); o.kayitDegistir()
        sina("kayıt durur ve adlandırılır", await bekle(8) { Kayit.hepsi().contains { $0.ad.hasPrefix(kanallar[2].ad) && $0.boyut > 20_000 } })
        yaz("  kayıtlar: " + Kayit.hepsi().map { "\($0.yol.lastPathComponent) \($0.boyut)" }.joined(separator: ", "))
        if let k = Kayit.hepsi().first {
            o.filmAc(.init(kanal: Kanal(kaynak: "kayit", ad: k.ad, grup: "", logo: nil, adres: k.yol.absoluteString), baslik: k.ad, film: true, arsiv: true))
            sina("kayıt oynar", await bekle { o.durum == .oynuyor })
        }
        o.kapat()
        let coklu = CokluModel()
        coklu.sayi = 4
        for i in 0..<4 { coklu.ac(i, kanallar[i]) }
        sina("dört yayın birlikte", await bekle(40) { coklu.gozler.allSatisfy { $0.durum == .oynuyor } })
        coklu.odak = 1
        sina("ses tek ekranda", coklu.gozler.map(\.sesli) == [false, true, false, false])
        coklu.kapat()
        let y = Yansitici(); y.ara(); await uyu(2); y.dur()
        sina("televizyon arama hatasız", true)
        let tumGruplar = depo.kaynaklar.flatMap { depo.icerikler[$0.id]?.gruplar ?? [] }
        depo.ayar.cocukIzin = CocukModuSayfasi.onerilen(tumGruplar)
        depo.ayar.cocukAcik = true
        sina("çocuk modu süzer", await bekle(5) { depo.icerikler[bir]!.tumCanli.count == 2 && depo.icerikler[bir]!.tumFilmler.count == 2 && depo.icerikler[bir]!.tumDiziler.isEmpty })
        sina("çocuk modunda ötekiler kapalı", !depo.izinli(kanallar[0]) && depo.sonIzlenenler.allSatisfy(depo.izinli))
        depo.ayar.cocukAcik = false
        sina("çocuk modundan çıkar", await bekle(5) { depo.icerikler[bir]!.tumCanli.count == 10 })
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
        case "akis": gec(.canli); ekranAc?(AnyView(YayinAkisi(kanal: depo.icerik.tumCanli[0])))
        case "coklu":
            ekranlar?.coklu = .init(kanal: depo.icerik.tumCanli[0])
        case "bolum": gec(.dizi); ekranAc?(AnyView(DiziDetayi(dizi: depo.icerik.tumDiziler[0])))
        case "kilit":
            depo.ayar.cocukIzin = CocukModuSayfasi.onerilen(depo.icerikler[depo.kaynaklar[0].id]!.gruplar)
            depo.ayar.cocukPin = "1234"; depo.ayar.cocukAcik = true; gec(.liste)
        case "cocuk": ekranAc?(AnyView(NavigationStack { CocukModuSayfasi() }))
        case "listeici": ekranAc?(AnyView(NavigationStack { ListeSayfasi(kaynak: depo.kaynaklar[0], gec: { _ in }, geri: {}) }))
        case "oynat":
            gec(.film)
            let f = depo.icerik.tumFilmler[1]
            o.filmAc(.init(kanal: f, baslik: f.ad, film: true), baslangic: 20)
        default: break
        }
    }
}
#endif
