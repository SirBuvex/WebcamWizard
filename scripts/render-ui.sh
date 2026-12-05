#!/bin/bash
# Renders the app's UI offscreen into PNGs (no window on screen, no hardware, no real settings).
#
#   scripts/render-ui.sh <output-folder> [filter]
#
# Uses the Debug build of this worktree (build/Build/Products/Debug/WebcamWizard.app). To keep the
# user's settings and gallery untouched, it runs a COPY of the app with its own bundle ID
# (own defaults domain, own Application Support folder) and a throwaway CFFIXED_USER_HOME.
# CFFIXED_USER_HOME alone is not enough: cfprefsd ignores it for UserDefaults.
set -euo pipefail

if [ $# -lt 1 ]; then
    echo "Aufruf: $0 <ausgabeordner> [filter]" >&2
    exit 64
fi
OUT="$1"
FILTER="${2:-}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC_APP="$ROOT/build/Build/Products/Debug/WebcamWizard.app"
RENDER_ID="com.webcamwizard.WebcamWizard.uirender"
TIMEOUT=120

if [ ! -d "$SRC_APP" ]; then
    echo "Kein Debug-Build unter $SRC_APP – zuerst bauen." >&2
    exit 66
fi

mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/webcamwizard-render.XXXXXX")"
cleanup() {
    # Only the throwaway domain of the render copy; never the real app domain (com.webcamwizard.WebcamWizard).
    defaults delete "$RENDER_ID" >/dev/null 2>&1 || true
    rm -f "$HOME/Library/Preferences/$RENDER_ID.plist"
    rm -rf "$WORK"
}
trap cleanup EXIT

export CFFIXED_USER_HOME="$WORK/home"
mkdir -p "$CFFIXED_USER_HOME/Library/Preferences"

APP="$WORK/WebcamWizard.app"
ditto "$SRC_APP" "$APP"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $RENDER_ID" "$APP/Contents/Info.plist"
# Ad-hoc signature for the changed Info.plist (no entitlements, no hardened runtime).
codesign --force --sign - "$APP" >/dev/null 2>&1
# Start from the defaults (a previous run may have been killed before its cleanup).
defaults delete "$RENDER_ID" >/dev/null 2>&1 || true

ARGS=(-renderUI "$OUT")
if [ -n "$FILTER" ]; then ARGS+=(-renderFilter "$FILTER"); fi
ARGS+=(-ApplePersistenceIgnoreState YES -NSQuitAlwaysKeepsWindows NO)

"$APP/Contents/MacOS/WebcamWizard" "${ARGS[@]}" &
PID=$!
STATUS=0
for _ in $(seq 1 $((TIMEOUT * 10))); do
    if ! kill -0 "$PID" 2>/dev/null; then break; fi
    sleep 0.1
done
if kill -0 "$PID" 2>/dev/null; then
    echo "Zeitüberschreitung nach ${TIMEOUT} s – Abbruch." >&2
    kill "$PID" 2>/dev/null || true
    sleep 1
    kill -9 "$PID" 2>/dev/null || true
    STATUS=124
else
    wait "$PID" || STATUS=$?
fi

echo "Erzeugte Dateien:"
ls -1 "$OUT"/*.png 2>/dev/null || echo "(keine)"
exit "$STATUS"
