#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
APP=dist/MacPair.app
test -x "$APP/Contents/MacOS/MacPair"
/usr/bin/codesign --verify --deep --strict "$APP"
/usr/bin/lipo "$APP/Contents/MacOS/MacPair" -verify_arch arm64
/usr/bin/lipo "$APP/Contents/MacOS/MacPair" -verify_arch x86_64
/usr/bin/lipo "$APP/Contents/Resources/MacPairAgent" -verify_arch arm64
/usr/bin/lipo "$APP/Contents/Resources/MacPairAgent" -verify_arch x86_64
VERSION=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$APP" "dist/MacPair-$VERSION-preview.1-universal.zip"
(cd dist && /usr/bin/shasum -a 256 "MacPair-$VERSION-preview.1-universal.zip" > SHA256SUMS)
printf 'Created dist/MacPair-%s-preview.1-universal.zip\n' "$VERSION"
