#!/bin/bash
# Makes the Flatroom that others download, with the version in Resources/Flatroom-Info.plist: builds
# it, signs it with "Flatroom Dev" and leaves in build/dist the disk image, its SHA-256 and the
# appcast.xml that tells the copies already out there about it. It publishes nothing: see
# docs/releasing.md. There is no Apple Developer ID yet, so it isn't notarized and macOS blocks it
# until it is allowed by hand.
# Usage: scripts/release.sh
set -euo pipefail
cd "$(dirname "$0")/.."

stop() { printf 'release: %s\n' "$1" >&2; exit 1; }
info() { plutil -extract "$1" raw -; }

PLIST=Resources/Flatroom-Info.plist
VERSION="$(info CFBundleShortVersionString < "$PLIST")"
BUILD="$(info CFBundleVersion < "$PLIST")"
DIST=build/dist
APP="$DIST/Flatroom.app"
DMG="$DIST/Flatroom-$VERSION.dmg"

[[ -z "$(git status --porcelain)" ]] || stop "there are uncommitted changes"
[[ -f Resources/update-key.pub ]] || stop "no Resources/update-key.pub: this version could never be updated (see docs/releasing.md)"
security find-certificate -c "Flatroom Dev" >/dev/null 2>&1 || stop "no 'Flatroom Dev' certificate in the keychain: signed with another, macOS would ask for the permissions again"
export SIGN_IDENTITY="Flatroom Dev"
if TAGGED="$(git rev-parse -q --verify "refs/tags/v$VERSION^{commit}")" && [[ "$TAGGED" != "$(git rev-parse HEAD)" ]]; then
    stop "v$VERSION is already another commit: raise the version in $PLIST"
fi
# Updates are told apart by the build number: one that doesn't grow reaches nobody.
LAST="$(git tag --list 'v*' --sort=-version:refname | grep -vx "v$VERSION" | head -1 || true)"
if [[ -n "$LAST" ]]; then
    BEFORE="$(git show "$LAST:$PLIST" | info CFBundleVersion)"
    (( BUILD > BEFORE )) || stop "CFBundleVersion is $BUILD and $LAST had $BEFORE: raise it in $PLIST"
fi

echo "1/3 The app"
rm -rf "${DIST:?}"
mkdir -p "$DIST"
scripts/build-app.sh --release | tail -2
codesign --verify --strict --deep "$APP"
if grep -rqaF --exclude-dir=Frameworks "$HOME" "$APP"; then stop "something in the app names a folder of this Mac"; fi

echo "2/3 The disk image"
scripts/make-dmg.sh "$APP" "$DMG"
hdiutil verify -quiet "$DMG"

echo "3/3 The list of versions"
scripts/make-appcast.sh "$APP" "$DMG"
(cd "$DIST" && shasum -a 256 "$(basename "$DMG")" | tee "$(basename "$DMG").sha256")
echo "made $DMG ($(( $(stat -f %z "$DMG") / 1000000 )) MB). Not published: docs/releasing.md says how."
