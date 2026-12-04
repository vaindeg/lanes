#!/bin/bash
# Собирает Lanes без Xcode: build/bin/{sing-box,lanes-helper} и build/Lanes.app
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build/bin
[[ -x Vendor/sing-box ]] || { echo "Нет Vendor/sing-box"; exit 1; }
cp Vendor/sing-box build/bin/sing-box
# Universal (Apple Silicon + Intel), macOS 14+. ARCHS="arm64" ./build.sh builds one slice for speed.
ARCHS="${ARCHS:-arm64 x86_64}"
universal() {  # universal <output> <swiftc args...>
    local out="$1"; shift
    local parts=()
    for a in $ARCHS; do
        swiftc -O -target "$a-apple-macos14.0" "$@" -o "$out.$a"
        parts+=("$out.$a")
    done
    lipo -create "${parts[@]}" -output "$out"
    rm -f "${parts[@]}"
}
universal build/bin/lanes-helper Engine/*.swift Helper/main.swift
echo "helper: ok ($(lipo -archs build/bin/lanes-helper))"

APP=build/Lanes.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/Daemon" "$APP/Contents/Resources/bin" "$APP/Contents/Resources/Fonts"
universal "$APP/Contents/MacOS/Lanes" -parse-as-library Engine/*.swift App/*.swift App/Views/*.swift
cp App/Info.plist "$APP/Contents/Info.plist"
cp App/Resources/Fonts/*.ttf "$APP/Contents/Resources/Fonts/"
cp App/Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# GPL-3.0 for the bundled sing-box (its licence, the Lanes patch and where its source is), OFL for the fonts.
mkdir -p "$APP/Contents/Resources/Licenses"
cp Licenses/*.txt Vendor/sing-box-lanes.patch Vendor/README-sing-box.md "$APP/Contents/Resources/Licenses/"
cp Daemon/*.sh Daemon/*.plist "$APP/Contents/Resources/Daemon/"
cp build/bin/sing-box build/bin/lanes-helper "$APP/Contents/Resources/bin/"
codesign --force --deep --sign - "$APP" 2>/dev/null
echo "app: ok ($APP)"

# Keep the copy in Applications current once it is installed there.
if [ -z "${LANES_NO_INSTALL:-}" ] && [ -d /Applications/Lanes.app ]; then
  rm -rf /Applications/Lanes.app && ditto "$APP" /Applications/Lanes.app
  # A fresh date and a re-registration, so Finder and the Dock pick up a changed icon instead of their cached one.
  touch /Applications/Lanes.app
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f /Applications/Lanes.app 2>/dev/null || true
  echo "app: updated /Applications/Lanes.app"
fi
