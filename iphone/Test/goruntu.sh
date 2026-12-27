#!/bin/bash
# Uygulamayı simülatörde açar ve ekran görüntülerini günlüğe base64 olarak yazar.
set -e
xcodebuild -workspace CanliTV.xcworkspace -scheme CanliTV -configuration Debug -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath build ARCHS=$(uname -m) CODE_SIGNING_ALLOWED=NO build \
  | grep -E "error|BUILD" | sort -u
CIHAZ=$(xcrun simctl list devices available | grep -E "iPhone 1[67]( Pro)? \(" | head -1 | grep -oE "[0-9A-F-]{36}")
xcrun simctl boot "$CIHAZ"
xcrun simctl bootstatus "$CIHAZ" -b > /dev/null
xcrun simctl install "$CIHAZ" build/Build/Products/Debug-iphonesimulator/CanliTV.app
export SIMCTL_CHILD_DENEME_LISTE="$(cat Test/ornek.m3u)"
cek() {
  xcrun simctl terminate "$CIHAZ" com.canahmetsezgin.canlitv 2>/dev/null || true
  SIMCTL_CHILD_DENEME_SEKME=$2 SIMCTL_CHILD_DENEME_CAL=$3 xcrun simctl launch "$CIHAZ" com.canahmetsezgin.canlitv
  sleep "$4"
  xcrun simctl io "$CIHAZ" screenshot "/tmp/$1.png" > /dev/null 2>&1
  sips -Z 900 -s format jpeg -s formatOptions 55 "/tmp/$1.png" --out "/tmp/$1.jpg" > /dev/null
  echo "GORUNTU $1 BASLA"; base64 -b 200 -i "/tmp/$1.jpg"; echo "GORUNTU $1 BITTI"
}
cek ilk 0 yok 20
cek canli 1 canli 20
cek film 2 yok 8
cek dizi 3 yok 8
cek liste 4 yok 8
cek oynat 2 film 14
