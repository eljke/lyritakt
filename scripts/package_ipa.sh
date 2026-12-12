#!/usr/bin/env bash
set -euo pipefail

app=build/DerivedData/Build/Products/Release-iphoneos/YandexLyrics.app
mkdir -p build/package/Payload dist
ditto "$app" build/package/Payload/YandexLyrics.app
rm -f dist/LyriTakt-unsigned.ipa
(cd build/package && zip -qry ../../dist/LyriTakt-unsigned.ipa Payload)
python3 scripts/verify_ipa.py dist/LyriTakt-unsigned.ipa | tee build/logs/ipa.txt
(cd dist && shasum -a 256 LyriTakt-unsigned.ipa | tee SHA256SUMS.txt)
