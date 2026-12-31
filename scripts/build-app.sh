#!/bin/bash
# Builds the menu bar app. Filters live in ~/Library/Application Support/Flatroom/Filters.
# Usage: scripts/build-app.sh [--install | --release]
#   --install  copy it to ~/Applications and relaunch it
#   --release  build the app others download, into build/dist: scripts/release.sh calls it. It
#              looks for its updates, and nothing in it names this Mac's folders.
# SWIFT_BUILD_FLAGS is passed on to `swift build` (Homebrew needs --disable-sandbox).
set -euo pipefail
cd "$(dirname "$0")/.."

APP=build/Flatroom.app
RELEASE=""
if [[ "${1:-}" == "--release" ]]; then RELEASE=1 APP=build/dist/Flatroom.app; fi

# shellcheck disable=SC2086  # several flags
swift build -c release --product Flatroom ${SWIFT_BUILD_FLAGS:-}
rm -rf "${APP:?}"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp .build/release/Flatroom "$APP/Contents/MacOS/Flatroom"
cp Resources/Flatroom-Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Sparkle updates a downloaded app (see Sources/Flatroom/Updater.swift). Its XPC services are only
# for sandboxed apps.
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
cp -R .build/release/Sparkle.framework "$SPARKLE"
for part in Headers PrivateHeaders Modules XPCServices; do
    rm -rf "${SPARKLE:?}/$part" "${SPARKLE:?}/Versions/B/$part"
done
cp "$(find .build/artifacts -path '*/Sparkle/LICENSE' | head -1)" "$APP/Contents/Resources/Sparkle-LICENSE.txt"

if [[ -n "$RELEASE" ]]; then
    # Where its updates are. They are only taken if signed with the key this is the public half
    # of: docs/releasing.md says how to make it.
    KEY="$(tr -d '[:space:]' < "${UPDATE_KEY_PUB:-Resources/update-key.pub}")"
    set_info() { plutil -insert "$1" "$2" "$3" "$APP/Contents/Info.plist"; }
    set_info SUFeedURL -string "https://github.com/taguirrer/flatroom/releases/latest/download/appcast.xml"
    set_info SUPublicEDKey -string "$KEY"
    set_info SURequireSignedFeed -bool YES
    set_info SUVerifyUpdateBeforeExtraction -bool YES
    set_info SUEnableAutomaticChecks -bool YES   # it isn't asked: Settings has the switch
    set_info SUAutomaticallyUpdate -bool YES
    set_info SUScheduledCheckInterval -integer 86400

    PROGRAM="$APP/Contents/MacOS/Flatroom"
    # The Swift toolchain's folder, and the symbols, which have the path of every source file.
    # Those are kept apart, to read crash reports.
    otool -l "$PROGRAM" | awk '$1 == "path" && $2 ~ /^\// && $2 !~ /^\/usr\/lib/ { print $2 }' | sort -u |
        while read -r path; do install_name_tool -delete_rpath "$path" "$PROGRAM" 2>/dev/null; done
    rm -rf build/dist/Flatroom.dSYM
    dsymutil "$PROGRAM" -o build/dist/Flatroom.dSYM 2>/dev/null
    strip -S -x "$PROGRAM" 2>/dev/null
fi
scripts/sign.sh "$APP"
echo "built $APP"

if [[ "${1:-}" == "--install" ]]; then
    DEST="${HOME:?}/Applications/Flatroom.app"
    pkill -x Flatroom 2>/dev/null && sleep 1 || true
    mkdir -p "$HOME/Applications"
    rm -rf "${DEST:?}"
    cp -R "$APP" "$DEST"
    open "$DEST"
    echo "installed and launched $DEST"
fi
