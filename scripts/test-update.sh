#!/bin/bash
# Tries an update on this Mac: makes two versions signed with a key thrown away afterwards, serves
# the newer from a local folder, opens the older and waits until it has become the newer.
# Usage: scripts/test-update.sh [quit | quiet | tampered]
#   quit   (default) quits the older once the newer is ready: it has to be installed on quitting
#   quiet  leaves it open: it has to install and reopen by itself after a minute in which nothing
#          plays. While something plays it waits, up to five minutes in all.
#   tampered  changes the newer after signing it: it has to be refused
# The copies are another app to macOS ("Flatroom Update Test"), with their own settings, home folder
# and permissions. macOS may ask to give them Accessibility: say no.
set -euo pipefail
cd "$(dirname "$0")/.."

MODE="${1:-quit}"
[[ "$MODE" =~ ^(quit|quiet|tampered)$ ]] || { echo "usage: scripts/test-update.sh [quit | quiet | tampered]" >&2; exit 1; }
ID=io.github.taguirrer.flatroom.update-test
PORT=8765
WORK="$PWD/build/update-test"
APP="$WORK/installed/Flatroom.app"
LOG="$WORK/home/Library/Logs/Flatroom.log"
SERVER=""

running() { pgrep -f "^$APP/Contents/MacOS/Flatroom" || true; }
installed() { plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist" 2>/dev/null || true; }
is_installed() { [[ "$(installed)" == "$1" ]]; }
clean_up() {
    [[ -z "$SERVER" ]] || kill "$SERVER" 2>/dev/null || true
    local pid; pid="$(running)"
    [[ -z "$pid" ]] || kill $pid 2>/dev/null || true
    defaults delete "$ID" >/dev/null 2>&1 || true
    tccutil reset All "$ID" >/dev/null 2>&1 || true
}
trap clean_up EXIT
fail() { echo "FAILED: $1" >&2; cat "$LOG" "$WORK/server.log" >&2 2>/dev/null || true; exit 1; }
# wait_for <seconds> <what> <command…>
wait_for() {
    local end=$(( SECONDS + $1 )) what="$2"; shift 2
    until "$@"; do (( SECONDS < end )) || fail "no $what"; sleep 1; done
}
logged() { grep -q "$1" "$LOG" 2>/dev/null; }

rm -rf "${WORK:?}"
mkdir -p "$WORK/www" "$WORK/installed" "$WORK/home/Library/Logs" "$WORK/home/Library/Application Support/Flatroom/Filters/none"
echo '{}' > "$WORK/home/Library/Application Support/Flatroom/Filters/none/meta.json"   # without one it opens its window
cat > "$WORK/key.swift" <<'SWIFT'
import CryptoKit
import Foundation
let key = Curve25519.Signing.PrivateKey(), folder = CommandLine.arguments[1]
try key.rawRepresentation.base64EncodedString().write(toFile: folder + "/key", atomically: true, encoding: .utf8)
try key.publicKey.rawRepresentation.base64EncodedString().write(toFile: folder + "/key.pub", atomically: true, encoding: .utf8)
SWIFT
swift "$WORK/key.swift" "$WORK"

UPDATE_KEY_PUB="$WORK/key.pub" scripts/build-app.sh --release | tail -1
# make_version <version> <build> <folder>
make_version() {
    local app="$3/Flatroom.app" plist="$3/Flatroom.app/Contents/Info.plist"
    ditto build/dist/Flatroom.app "$app"
    plutil -replace CFBundleShortVersionString -string "$1" "$plist"
    plutil -replace CFBundleVersion -string "$2" "$plist"
    plutil -replace CFBundleIdentifier -string "$ID" "$plist"
    plutil -replace CFBundleDisplayName -string "Flatroom Update Test" "$plist"
    plutil -replace CFBundleName -string "Flatroom Update Test" "$plist"
    plutil -replace SUFeedURL -string "http://127.0.0.1:$PORT/appcast.xml" "$plist"
    plutil -insert NSAppTransportSecurity -json '{"NSAllowsLocalNetworking": true}' "$plist"
    plutil -insert LSEnvironment -json "{\"CFFIXED_USER_HOME\": \"$WORK/home\"}" "$plist"
    scripts/sign.sh "$app" 2>/dev/null
}
make_version 9.0.0 9000 "$WORK/installed"
mkdir "$WORK/new"
make_version 9.0.1 9001 "$WORK/new"
scripts/make-dmg.sh "$WORK/new/Flatroom.app" "$WORK/www/Flatroom-9.0.1.dmg"
UPDATE_KEY_FILE="$WORK/key" DOWNLOAD_URL="http://127.0.0.1:$PORT" scripts/make-appcast.sh "$WORK/new/Flatroom.app" "$WORK/www/Flatroom-9.0.1.dmg"
[[ "$MODE" != tampered ]] || printf 'x' | dd of="$WORK/www/Flatroom-9.0.1.dmg" bs=1 seek=5000 conv=notrunc 2>/dev/null
python3 -m http.server "$PORT" --bind 127.0.0.1 --directory "$WORK/www" > "$WORK/server.log" 2>&1 &
SERVER=$!
disown   # so that bash doesn't announce its end

open -g "$APP"
if [[ "$MODE" == tampered ]]; then
    wait_for 60 "refusal" logged "update: .*sign"
    cat "$LOG"
    kill "$(running)"
    sleep 5
    is_installed 9.0.0 || fail "refusal: it was installed"
    echo "PASSED: the changed 9.0.1 was refused"
    exit 0
fi
wait_for 60 "update downloaded" logged "9.0.1 is ready"
echo "9.0.1 is downloaded; $(installed) is still the one installed"
if [[ "$MODE" == quit ]]; then
    kill "$(running)"
    wait_for 60 "new version after quitting" is_installed 9.0.1
    open -g "$APP"
fi
wait_for 300 "first run of the new version" logged "now running 9.0.1"
codesign --verify --strict --deep "$APP"
cat "$LOG"
echo "PASSED: 9.0.0 became $(installed)"
