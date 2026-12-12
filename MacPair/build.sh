#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
# Each architecture uses a separate scratch directory; no dependency manager is required.
for ARCH in arm64 x86_64; do
    swift build --build-system native --triple "$ARCH-apple-macosx14.0" --scratch-path ".build/$ARCH" -c release --jobs "${BUILD_JOBS:-2}"
done
APP="$PWD/dist/MacPair.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
for PRODUCT in MacPair MacPairAgent; do
    ARM=$(swift build --build-system native --triple arm64-apple-macosx14.0 --scratch-path .build/arm64 -c release --show-bin-path)
    INTEL=$(swift build --build-system native --triple x86_64-apple-macosx14.0 --scratch-path .build/x86_64 -c release --show-bin-path)
    TARGET="$APP/Contents/MacOS/$PRODUCT"
    if [ "$PRODUCT" = MacPairAgent ]; then TARGET="$APP/Contents/Resources/$PRODUCT"; fi
    /usr/bin/lipo -create "$ARM/$PRODUCT" "$INTEL/$PRODUCT" -output "$TARGET"
done
ICONSET="$PWD/.build/MacPair.iconset"
mkdir -p "$ICONSET"
for SIZE in 16 32 128 256 512; do
    /usr/bin/sips -z "$SIZE" "$SIZE" Resources/BrandIcon.png --out "$ICONSET/icon_${SIZE}x${SIZE}.png" >/dev/null
    DOUBLE=$((SIZE * 2))
    /usr/bin/sips -z "$DOUBLE" "$DOUBLE" Resources/BrandIcon.png --out "$ICONSET/icon_${SIZE}x${SIZE}@2x.png" >/dev/null
done
/usr/bin/iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
cp Resources/BrandIcon.png "$APP/Contents/Resources/"
cp docs/USER_GUIDE.md "$APP/Contents/Resources/UserGuide.md"
cp Resources/Info.plist "$APP/Contents/Info.plist"
# Use a Developer ID identity for distribution; ad-hoc signature supports local previews only.
IDENTITY="${CODE_SIGN_IDENTITY:--}"
if [ "$IDENTITY" = - ]; then
    /usr/bin/codesign --force --sign - "$APP/Contents/Resources/MacPairAgent"
    /usr/bin/codesign --force --sign - "$APP"
else
    /usr/bin/codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP/Contents/Resources/MacPairAgent"
    /usr/bin/codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
fi
/usr/bin/codesign --verify --deep --strict "$APP"
/usr/bin/lipo "$APP/Contents/MacOS/MacPair" -verify_arch arm64
/usr/bin/lipo "$APP/Contents/MacOS/MacPair" -verify_arch x86_64
/usr/bin/lipo "$APP/Contents/Resources/MacPairAgent" -verify_arch arm64
/usr/bin/lipo "$APP/Contents/Resources/MacPairAgent" -verify_arch x86_64
printf '\nBuilt: %s\n' "$APP"
