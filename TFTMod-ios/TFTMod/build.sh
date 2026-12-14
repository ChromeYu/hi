#!/usr/bin/env bash
#
# build.sh - biên dịch TFTMod.dylib (chạy trên macOS có Xcode)
#
#   bash build.sh
#
set -euo pipefail
cd "$(dirname "$0")"

if ! command -v xcrun >/dev/null 2>&1; then
  echo "LỖI: không thấy xcrun. Cần macOS + Xcode (bản Command Line Tools là đủ)."
  echo "Nếu bạn không có Mac: dùng GitHub Actions, xem README.md mục 2."
  exit 1
fi

SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
echo "SDK: $SDK"

mkdir -p build
OUT="build/TFTMod.dylib"

xcrun --sdk iphoneos clang \
  -arch arm64 \
  -isysroot "$SDK" \
  -miphoneos-version-min=15.0 \
  -dynamiclib \
  -O2 \
  -fobjc-arc \
  -fvisibility=default \
  -Wall \
  -install_name @executable_path/TFTMod.dylib \
  -framework Foundation \
  -framework UIKit \
  -framework QuartzCore \
  -framework CoreGraphics \
  -o "$OUT" \
  src/TFTMod.m src/Menu.m src/Prefs.m src/fishhook.c

echo "---- kết quả ----"
ls -la "$OUT"
file "$OUT" || true
echo "XONG: $OUT"
