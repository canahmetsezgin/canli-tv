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
        m = re.search(r'<link rel="canonical" href="https://www\.youtube\.com/watch\?v=([\w-]{11})"', t)
        if m:
            u = re.search(r'"availableCountries":\[([^\]]*)\]', t)
            yeni[k] = {'id': m[1]}
            if u:
                yeni[k]['tr'] = '"TR"' in u[1]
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
