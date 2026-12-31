#!/bin/bash
# Signs an app bundle with a stable identity so macOS keeps its permissions (audio capture,
# Accessibility) across rebuilds. Falls back to ad-hoc signing if the identity isn't in the keychain.
# Usage: scripts/sign.sh <bundle.app>      Identity: $SIGN_IDENTITY (default "Flatroom Dev")
set -euo pipefail

APP="$1"
IDENTITY="${SIGN_IDENTITY:-Flatroom Dev}"
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"

if security find-certificate -c "$IDENTITY" >/dev/null 2>&1; then
    DONE="signed with '$IDENTITY'"
else
    DONE="signed ad-hoc (no '$IDENTITY' certificate: permissions will be asked again after each rebuild)"
    IDENTITY=-
fi
sign() { codesign --force --sign "$IDENTITY" --timestamp=none "$@"; }

# What is inside the bundle has to be signed before it.
if [[ -d "$SPARKLE" ]]; then sign "$SPARKLE/Versions/B/Autoupdate" "$SPARKLE/Versions/B/Updater.app" "$SPARKLE"; fi
sign "$APP"
echo "$DONE"
