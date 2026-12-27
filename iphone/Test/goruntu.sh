#!/bin/bash
# Uygulamayı simülatörde açar, testleri çalıştırır, ekran görüntülerini günlüğe base64 olarak yazar.
set -e
PAKET=com.canahmetsezgin.canlitv
python3 Test/sunucu.py & SUNUCU=$!
trap 'kill $SUNUCU' EXIT
CIHAZ=$(xcrun simctl list devices available | grep -E "iPhone 1[67]( Pro)? \(" | head -1 | grep -oE "[0-9A-F-]{36}")
xcrun simctl bootstatus "$CIHAZ" -b > /dev/null
xcrun simctl install "$CIHAZ" build/Build/Products/Debug-iphonesimulator/CanliTV.app
ac() { SIMCTL_CHILD_DENEME=$1 xcrun simctl launch "$CIHAZ" $PAKET > /dev/null; }
ac test
GUNLUK="$(xcrun simctl get_app_container "$CIHAZ" $PAKET data)/Documents/deneme.txt"
ARKA=0
for i in $(seq 1 420); do
  if [ $ARKA = 0 ] && grep -q ARKAPLAN "$GUNLUK" 2>/dev/null; then
    ARKA=1; xcrun simctl launch "$CIHAZ" com.apple.Preferences > /dev/null; sleep 12
    xcrun simctl launch "$CIHAZ" $PAKET > /dev/null
  fi
  grep -q BITTI "$GUNLUK" 2>/dev/null && break
  sleep 1
done
echo "=== TEST SONUCU"; cat "$GUNLUK"; echo; echo "=== SON"
xcrun simctl spawn "$CIHAZ" launchctl list | grep -c canlitv || echo "UYGULAMA KAPANMIS"
ls -t ~/Library/Logs/DiagnosticReports/CanliTV* 2>/dev/null | head -1 | xargs -I{} head -c 6000 {} || true
for g in $EKRANLAR; do
  xcrun simctl terminate "$CIHAZ" $PAKET 2>/dev/null || true
  ac "$g"; sleep 11
  xcrun simctl io "$CIHAZ" screenshot "/tmp/$g.png" > /dev/null 2>&1
  sips -Z 900 -s format jpeg -s formatOptions 55 "/tmp/$g.png" --out "/tmp/$g.jpg" > /dev/null
  echo "GORUNTU $g BASLA"; base64 -b 200 -i "/tmp/$g.jpg"; echo "GORUNTU $g BITTI"
done
