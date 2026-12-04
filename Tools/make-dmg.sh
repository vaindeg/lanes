#!/bin/bash
# Lanes.dmg for people who download by hand: Lanes.app next to a link to Applications, drag and done.
# The updater keeps using Lanes-<version>.zip and its signature; the dmg has a fixed name so
# https://github.com/<repo>/releases/latest/download/Lanes.dmg always gives the newest version.
# Usage: Tools/make-dmg.sh <path to Lanes.app> <output .dmg>
set -euo pipefail
APP="$1"; OUT="$2"
STAGE="$(mktemp -d)/Lanes"
mkdir -p "$STAGE"
# No resource forks, extended attributes or ACLs: nothing about the Mac it was built on.
ditto --norsrc --noextattr --noacl "$APP" "$STAGE/Lanes.app"
ln -s /Applications "$STAGE/Applications"
rm -f "$OUT"
hdiutil create -quiet -volname "Lanes" -srcfolder "$STAGE" -fs HFS+ -format UDZO -imagekey zlib-level=9 "$OUT"
rm -rf "$(dirname "$STAGE")"
echo "dmg: $(du -h "$OUT" | cut -f1)"
