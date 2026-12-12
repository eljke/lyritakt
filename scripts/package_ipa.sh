#!/usr/bin/env bash
set -euo pipefail

app=build/DerivedData/Build/Products/Release-iphoneos/YandexLyrics.app
mkdir -p build/package/Payload dist
ditto "$app" build/package/Payload/YandexLyrics.app
rm -f dist/YandexLyrics-unsigned.ipa
(cd build/package && zip -qry ../../dist/YandexLyrics-unsigned.ipa Payload)
python3 scripts/verify_ipa.py dist/YandexLyrics-unsigned.ipa | tee build/logs/ipa.txt
(cd dist && shasum -a 256 YandexLyrics-unsigned.ipa | tee SHA256SUMS.txt)
