"""Testler için sahte Xtream sunucusu. İki hesap: bir/bir ve iki/iki."""
import base64, json, os, re, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

KOK = os.path.join(os.path.dirname(os.path.abspath(__file__)), "medya")
ADRES = "http://127.0.0.1:8099"
KANALLAR = {
    "bir": [("Ulusal", ["Örnek 1 HD", "Deniz TV", "Kanal Ege"]), ("Haber", ["Haber Bir", "Gündem 24"]),
            ("Spor", ["Saha TV", "Kapalı TV HD"]), ("Çocuk", ["Minik TV", "Çizgi Kanal"]), ("Yabancı", ["Foreign 1"])],
    "iki": [("Türkiye", ["Yayla TV", "Kapalı TV"]), ("Belgesel", ["Doğa HD", "Gezegen"])],
}
FILMLER = [("Yeni eklenenler", ["Uzun Yaz", "Son Vapur", "Kırmızı Çatı", "Gece Treni"]),
           ("Komedi", ["Şen Komşular", "Ters Köşe", "Bizim Dükkân"]), ("Çocuk filmleri", ["Bulut Avcısı", "Küçük Gemi"])]
DIZILER = [("Yerli diziler", ["Kıyı Kasabası", "Gece Vardiyası", "Uzak Yol"])]
PROGRAMLAR = ["Sabah Kuşağı", "Haberler", "Yemek Zamanı", "Dizi Kuşağı", "Belgesel", "Akşam Sineması"]


def ac(gruplar, taban):
    kat, oge, n = [], [], taban
    for i, (g, adlar) in enumerate(gruplar):
        kat.append({"category_id": str(i + 1), "category_name": g})
        for a in adlar:
            n += 1
            oge.append((n, a, str(i + 1)))
    return kat, oge


def program(no, geri=0, ileri=12):
    saat = int(time.time()) // 3600 * 3600
    for i in range(-geri, ileri):
        b = saat + i * 3600
        yield PROGRAMLAR[(b // 3600 + no) % 6], b, b + 3600


class Istek(BaseHTTPRequestHandler):
    def log_message(self, *a): pass

    def yolla(self, govde, tur="application/json"):
        if not isinstance(govde, bytes): govde = json.dumps(govde).encode()
        self.send_response(200); self.send_header("Content-Type", tur)
        self.send_header("Content-Length", str(len(govde))); self.end_headers(); self.wfile.write(govde)

    def dosya(self, ad, tur):
        yol = os.path.join(KOK, ad); boy = os.path.getsize(yol)
        m = re.match(r"bytes=(\d+)-(\d*)", self.headers.get("Range", ""))
        bas = int(m[1]) if m else 0; son = int(m[2]) if m and m[2] else boy - 1
        self.send_response(206 if m else 200); self.send_header("Content-Type", tur)
        self.send_header("Accept-Ranges", "bytes"); self.send_header("Content-Length", str(son - bas + 1))
        if m: self.send_header("Content-Range", f"bytes {bas}-{son}/{boy}")
        self.end_headers()
        with open(yol, "rb") as f:
            f.seek(bas); self.wfile.write(f.read(son - bas + 1))

    def canli(self):
        self.send_response(200); self.send_header("Content-Type", "video/mp2t"); self.end_headers()
        veri = open(os.path.join(KOK, "canli.ts"), "rb").read()
        hiz = len(veri) / 150 / 5; parca = int(hiz * 1.1) // 188 * 188 + 188
        self.wfile.write(veri[:parca * 25]); i = parca * 25
        while i < len(veri):
            self.wfile.write(veri[i:i + parca]); self.wfile.flush(); i += parca; time.sleep(0.2)

    def do_GET(self):
        try: self.yanit()
        except (BrokenPipeError, ConnectionResetError): pass

    def yanit(self):
        u = urlparse(self.path); q = {k: v[0] for k, v in parse_qs(u.query).items()}
        p = u.path.strip("/").split("/")
        if p[0] == "resim": return self.dosya(p[1], "image/jpeg")
        kul = q.get("username") or (p[1] if len(p) > 2 else "")
        if kul not in KANALLAR: return self.yolla({"user_info": {"auth": 0}})
        kat, kanal = ac(KANALLAR[kul], 100 if kul == "bir" else 500)
        if p[0] == "live":
            ad = next((a for n, a, _ in kanal if p[-1].startswith(str(n))), "")
            if ad == "Kapalı TV HD": return self.send_error(404)
            return self.canli()
        if p[0] == "timeshift":
            assert re.match(r"^\d+$", p[3]) and re.match(r"^\d{4}-\d\d-\d\d:\d\d-\d\d$", p[4]), p
            return self.dosya("canli.ts", "video/mp2t")
        if p[0] in ("movie", "series"): return self.dosya("film.mkv", "video/x-matroska")
        if p[0] == "xmltv.php":
            z = lambda t: time.strftime("%Y%m%d%H%M%S +0000", time.gmtime(t))
            x = ['<?xml version="1.0" encoding="UTF-8"?><tv>']
            x += [f'<channel id="k{n}"><display-name>{a}</display-name></channel>' for n, a, _ in kanal]
            x += [f'<programme start="{z(b)}" stop="{z(s)}" channel="k{n}"><title>{ad}</title><desc>{ad} programı</desc></programme>'
                  for n, _, _ in kanal for ad, b, s in program(n)]
            return self.yolla(("".join(x) + "</tv>").encode(), "application/xml")
        e = q.get("action")
        if not e:
            return self.yolla({"user_info": {"auth": 1, "status": "Active", "exp_date": str(int(time.time()) + 5 * 86400),
                                             "max_connections": "2", "active_cons": "0"}, "server_info": {"timezone": "UTC"}})
        fkat, film = ac(FILMLER, 1000); dkat, dizi = ac(DIZILER, 2000)
        if e == "get_live_categories": return self.yolla(kat)
        if e == "get_live_streams":
            return self.yolla([{"stream_id": n, "name": a, "category_id": c, "stream_icon": "", "epg_channel_id": f"k{n}",
                                "tv_archive": int(n % 2), "tv_archive_duration": "3"} for n, a, c in kanal])
        if e == "get_vod_categories": return self.yolla(fkat if kul == "bir" else [])
        if e == "get_vod_streams":
            return self.yolla([{"stream_id": n, "name": a, "category_id": c, "stream_icon": f"{ADRES}/resim/{n % 8}.jpg",
                                "container_extension": "mkv"} for n, a, c in film] if kul == "bir" else [])
        if e == "get_vod_info": return self.yolla({"info": {"plot": "Bir sahil kasabasında geçen sıcak bir hikâye."}})
        if e == "get_series_categories": return self.yolla(dkat if kul == "bir" else [])
        if e == "get_series":
            return self.yolla([{"series_id": n, "name": a, "category_id": c, "cover": f"{ADRES}/resim/{n % 8}.jpg"}
                               for n, a, c in dizi] if kul == "bir" else [])
        if e == "get_series_info":
            return self.yolla({"info": {"plot": "Üç kuşağın aynı sokakta kesişen yolları."}, "episodes": {
                str(s): [{"id": str(9000 + s * 10 + b), "episode_num": b, "title": f"{b}. Bölüm", "season": s,
                          "container_extension": "mkv"} for b in (1, 2, 3)] for s in (1, 2)}})
        if e in ("get_simple_data_table", "get_short_epg"):
            no = int(q["stream_id"])
            return self.yolla({"epg_listings": [
                {"title": base64.b64encode(a.encode()).decode(), "description": "", "start_timestamp": str(b),
                 "stop_timestamp": str(s), "start": time.strftime("%Y-%m-%d %H:%M:%S", time.gmtime(b)),
                 "has_archive": int(s < time.time() and no % 2 == 1)} for a, b, s in program(no, 24 if "simple" in e else 0)]})
        self.send_error(404)


if __name__ == "__main__":
    ThreadingHTTPServer(("127.0.0.1", 8099), Istek).serve_forever()
