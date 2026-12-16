#!/bin/zsh
# Builds a drag-to-Applications installer DMG with dmgbuild.
# dmgbuild writes the Finder window layout directly, so it doesn't rely on
# scripting Finder (which doesn't apply the layout on recent macOS).
#
# Usage: scripts/make-dmg.sh "<path to .app>" "<output .dmg>"
# Needs: python3 (dmgbuild is installed into .venv on first run)
set -e
APP="$1"
OUT="$2"
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(dirname "$HERE")"
VENV="$ROOT/.venv"

if [[ ! -x "$VENV/bin/dmgbuild" ]]; then
  python3 -m venv "$VENV"
  "$VENV/bin/pip" install -q dmgbuild
fi

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# Background image (1x + 2x for Retina, combined into one TIFF).
swift "$HERE/dmg-background.swift" "$WORK/bg.png" 1
swift "$HERE/dmg-background.swift" "$WORK/bg@2x.png" 2
tiffutil -cathidpicheck "$WORK/bg.png" "$WORK/bg@2x.png" -out "$WORK/background.tiff" >/dev/null

rm -f "$OUT"
"$VENV/bin/dmgbuild" -s "$HERE/dmg-settings.py" \
  -D app="$APP" -D background="$WORK/background.tiff" \
  "Lid on Charger" "$OUT" >/dev/null
echo "DMG: $OUT"
