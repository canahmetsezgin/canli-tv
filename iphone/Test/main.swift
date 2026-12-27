import Foundation

func bekle(_ kosul: Bool, _ ad: String) {
    if !kosul { print("HATA: \(ad)"); exit(1) }
    print("tamam: \(ad)")
}

let ornek = "\u{FEFF}#EXTM3U\r\n#EXTINF:-1 tvg-logo=\"http://a/l.png\" group-title=\"Haber, Güncel\",Örnek Bir, HD\r\n#EXTVLCOPT:http-user-agent=Deneme\r\nhttp://a/1.ts\r\n#EXTINF:-1,İkinci\r\nhttps://a/2.m3u8\r\n#EXTINF:-1,Tekrar\r\nhttps://a/2.m3u8\r\n"
let k = M3UOkuyucu.oku(ornek, kaynak: "x")
bekle(k.count == 2, "kanal sayısı ve tekrar ayıklama")
bekle(k[0].ad == "Örnek Bir, HD", "virgüllü kanal adı")
bekle(k[0].grup == "Haber, Güncel", "virgüllü kategori")
bekle(k[0].logo == "http://a/l.png" && k[0].userAgent == "Deneme", "logo ve user-agent")
bekle(k[1].grup == "Diğer" && k[1].userAgent == nil, "bilgisi olmayan kanal")
bekle(Metin.sade("IŞIK İzle") == Metin.sade("ışık izle"), "Türkçe arama")
bekle(Metin.coz(Data([0xDE, 0xFD])) == "Şı", "Windows-1254 listesi")
bekle(Yukleyici.sunucu(" ornek.com:8080/ ") == "http://ornek.com:8080", "sunucu adresi")

let eski = [Kanal(kaynak: "x", ad: "Haber TV", grup: "a", logo: nil, adres: "http://a/eski"),
            Kanal(kaynak: "y", ad: "Haber TV", grup: "a", logo: nil, adres: "http://b/1"),
            Kanal(kaynak: "x", ad: "Kapanan", grup: "a", logo: nil, adres: "http://a/9")]
let yeniListe = [Kanal(kaynak: "x", ad: "HABER TV", grup: "a", logo: nil, adres: "http://a/yeni")]
let g = BenimTv.guncelle(eski, kaynak: "x", yeni: yeniListe)
bekle(g.map(\.adres) == ["http://a/yeni", "http://b/1", "http://a/9"], "Benim TV'm yenilenen adresler ve sıra")
bekle(eski[0].kaynakKimligi == "x", "kanalın geldiği liste")

func deneme(_ ad: String, _ adres: String) -> Kanal { Kanal(kaynak: "x", ad: ad, grup: "g", logo: nil, adres: adres) }
let i = Icerikler.hesapla([
    deneme("Kanal", "http://a:80/u/p/12"), deneme("Kanal 2", "http://a/live/u/p/13.ts"),
    deneme("Bir Film (2024)", "http://a/movie/u/p/5.mkv"), deneme("Eski Film", "http://a/x.mp4?t=1"),
    deneme("Örnek Dizi S01 E02", "http://a/series/u/p/7.mkv"), deneme("Örnek Dizi S01E01", "http://a/series/u/p/6.mkv"),
    deneme("Başka Dizi 2. Sezon 14. Bölüm", "http://a/movie/u/p/8.mp4"), deneme("Sunucu Dizisi", "xtream-dizi://44")
])
bekle(i.tumCanli.count == 2 && i.tumFilmler.count == 2, "canlı ve film ayrımı")
bekle(i.tumDiziler.map(\.ad) == ["Örnek Dizi", "Başka Dizi", "Sunucu Dizisi"], "dizi adları")
bekle(i.tumDiziler[0].bolumler.count == 2 && i.tumDiziler[0].bolumler[0].no == 2, "bölümleri birleştirme")
bekle(i.tumDiziler[1].bolumler[0].sezon == 2 && i.tumDiziler[1].bolumler[0].no == 14, "Türkçe sezon ve bölüm")
bekle(i.tumDiziler[2].xtreamNo == "44", "sunucudan gelen dizi")
bekle(Metin.sure(3725) == "1:02:05" && Metin.sure(65) == "1:05", "süre yazımı")
