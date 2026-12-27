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
