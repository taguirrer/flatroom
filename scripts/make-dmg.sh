#!/bin/bash
# Makes the disk image Flatroom is downloaded in: the app and a link to Applications to drag it onto.
# Usage: scripts/make-dmg.sh <Flatroom.app> <out.dmg>
set -euo pipefail

APP="$1" DMG="$2"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK:?}"' EXIT

mkdir "$WORK/Flatroom"
ditto "$APP" "$WORK/Flatroom/Flatroom.app"
ln -s /Applications "$WORK/Flatroom/Applications"
rm -f "$DMG"
hdiutil create -quiet -volname Flatroom -srcfolder "$WORK/Flatroom" -fs HFS+ -format ULMO "$DMG"
