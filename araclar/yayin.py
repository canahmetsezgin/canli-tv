"""Kanalların resmî YouTube hesaplarındaki şu anki canlı yayının kimliğini bulur, yayin.json dosyasına yazar."""
import json, re, time, urllib.request

html = open('index.html', encoding='utf-8').read()
hazir = html[html.index('const HAZIR=['):html.index('].map(([k,ad')]
kanallar = sorted(set(re.findall(r"'(UC[\w-]{22})'", hazir)))
try:
    eski = json.load(open('yayin.json', encoding='utf-8'))
except Exception:
    eski = {}

yeni = {}
for k in kanallar:
    try:
        istek = urllib.request.Request(f'https://www.youtube.com/channel/{k}/live', headers={'Accept-Language': 'tr'})
        t = urllib.request.urlopen(istek, timeout=30).read().decode('utf-8', 'replace')
        # Yayın varsa sayfa doğrudan o videoya gider; video kimliği birkaç yerden aranır
        m = None
        for kalip in (r'"videoDetails":\{"videoId":"([\w-]{11})"',
                      r'"currentVideoEndpoint":\{.{0,400}?"watchEndpoint":\{"videoId":"([\w-]{11})"',
                      r'<link[^>]*rel="canonical"[^>]*watch\?v=([\w-]{11})',
                      r'<meta property="og:url" content="https://www\.youtube\.com/watch\?v=([\w-]{11})"'):
            m = re.search(kalip, t, re.S)
            if m:
                break
        if m and k in t:
            u = re.search(r'"availableCountries":\[([^\]]*)\]', t)
            yeni[k] = {'id': m[1]}
            if u:
                yeni[k]['tr'] = '"TR"' in u[1]
            canli = '"isLive":true' in t or '"isLiveNow":true' in t
            print('  bulundu', kalip[:24], 'canlı' if canli else 'canlı işareti yok', 'gömme:', re.findall(r'"playableInEmbed":(\w+)', t)[:1], re.findall(r'"playabilityStatus":\{"status":"(\w+)"', t)[:1])
        elif k in eski:
            yeni[k] = eski[k]
        print(k, yeni.get(k), len(t))
    except Exception as e:
        print(k, 'hata:', e)
        if k in eski:
            yeni[k] = eski[k]
    time.sleep(2)

if yeni:
    with open('yayin.json', 'w', encoding='utf-8') as f:
        json.dump(yeni, f, indent=1, sort_keys=True)
