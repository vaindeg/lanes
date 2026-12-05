#!/bin/bash
# Publishes a Lanes update on GitHub Releases. Everyone's Lanes finds it within a few hours and offers «Обновить».
#   Tools/release.sh <version> [notes.md]
# The notes may hold [ru], [en] and [zh] sections; Lanes shows the one for its interface language.
# A line «[critical]» marks a must-have update: Lanes shows it in warning colours and «Later» does not hide it.
# Needs: a clean git tree, the signing key in this Mac's keychain (Tools/release-key.swift keygen), gh logged in.
set -euo pipefail
cd "$(dirname "$0")/.."
VER="${1:-}"; NOTES="${2:-}"
[[ "$VER" =~ ^[0-9]+(\.[0-9]+)*$ ]] || { echo "usage: Tools/release.sh <version> [notes.md]"; exit 1; }
[[ -z "$(git status --porcelain)" ]] || { echo "Сначала закоммитьте изменения"; exit 1; }
[[ -z "$NOTES" || -f "$NOTES" ]] || { echo "Нет файла $NOTES"; exit 1; }
git rev-parse "v$VER" >/dev/null 2>&1 && { echo "Тег v$VER уже есть"; exit 1; }

PB=/usr/libexec/PlistBuddy
$PB -c "Set :CFBundleShortVersionString $VER" App/Info.plist
BUILD=$(( $($PB -c "Print :CFBundleVersion" App/Info.plist) + 1 ))
$PB -c "Set :CFBundleVersion $BUILD" App/Info.plist

LANES_NO_INSTALL=1 ./build.sh
# The notes travel inside the app too: after any update, the new Lanes shows «what's new» from them, offline.
if [[ -n "$NOTES" ]]; then
  cp "$NOTES" build/Lanes.app/Contents/Resources/WhatsNew.txt
  codesign --force --deep --sign - build/Lanes.app 2>/dev/null
fi
swiftc -O Tools/release-key.swift -o build/release-key 2>/dev/null

OUT=build/release; STAGE="$OUT/Lanes $VER"
rm -rf "$OUT"; mkdir -p "$STAGE"
ditto build/Lanes.app "$STAGE/Lanes.app"
sed "s/{VERSION}/$VER/" Tools/install-instructions.txt > "$STAGE/Как установить.txt"
ZIP="$OUT/Lanes-$VER.zip"
# No resource forks, extended attributes or ACLs: the archive holds only Lanes.app and the instructions,
# nothing about the Mac it was built on.
(cd "$OUT" && ditto -c -k --norsrc --noextattr --noacl --keepParent "Lanes $VER" "Lanes-$VER.zip")
build/release-key sign "$ZIP" > "$ZIP.sig"
echo "zip: $(du -h "$ZIP" | cut -f1), signed"
# Same Lanes.app as a dmg with a fixed name: the README's «Download» button points at
# releases/latest/download/Lanes.dmg, so it always gives the newest version.
DMG="$OUT/Lanes.dmg"
Tools/make-dmg.sh "$STAGE/Lanes.app" "$DMG"

git commit -qam "Lanes $VER${RELEASE_TRAILER:+

$RELEASE_TRAILER}"
git tag "v$VER"
git push -q origin main "v$VER"
if [[ -n "$NOTES" ]]; then
  gh release create "v$VER" "$ZIP" "$ZIP.sig" "$DMG" --title "Lanes $VER" --notes-file "$NOTES"
else
  gh release create "v$VER" "$ZIP" "$ZIP.sig" "$DMG" --title "Lanes $VER" --notes ""
fi
echo "Готово: Lanes $VER опубликована."
