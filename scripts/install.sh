#!/bin/bash
#
# Installs the latest MacLabel release on this Mac.
#   curl -fsSL https://raw.githubusercontent.com/arik-web/computer-label/main/scripts/install.sh | bash
# Or, from a checkout after scripts/build-app.sh:  scripts/install.sh --local

set -euo pipefail

REPO="arik-web/computer-label"
APPS="/Applications"
APP="$APPS/MacLabel.app"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

if [[ "${1:-}" == "--local" ]]; then
    ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
    cp "$ROOT/build/MacLabel.zip" "$TMP/MacLabel.zip"
else
    curl -fsSL -o "$TMP/MacLabel.zip" "https://github.com/$REPO/releases/latest/download/MacLabel.zip"
fi

# Unpack and verify before touching the installed app.
ditto -x -k "$TMP/MacLabel.zip" "$TMP/new"
NEW="$TMP/new/MacLabel.app"
codesign --verify --strict "$NEW"
# Ad-hoc signed, not notarized: clear quarantine so Gatekeeper lets it open.
xattr -dr com.apple.quarantine "$NEW" 2>/dev/null || true

# Without admin rights /Applications is read-only, but an app folder this user
# owns can still be updated by replacing what is inside it.
if [[ -w "$APPS" ]]; then
    MODE="replace"
elif [[ -d "$APP" && ! -L "$APP" && -O "$APP" && -w "$APP" ]] \
    && [[ -z "$(find "$APP" -type d ! -perm -u+w -print -o ! -user "$(id -u)" -print)" ]]; then
    MODE="in-place"
else
    echo "Cannot write to $APP. Run this from an administrator account." >&2
    exit 1
fi

pkill -x MacLabel 2>/dev/null || true
# Wait for the old process to exit, or `open` fails with error -600.
for _ in $(seq 50); do pgrep -x MacLabel >/dev/null || break; sleep 0.2; done

if [[ "$MODE" == "replace" ]]; then
    rm -rf "$APP"
else
    find "$APP" -mindepth 1 -delete
fi
ditto "$NEW" "$APP"
open "$APP"
echo "Installed $APP"
