#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
VERSION="${1:-0.2.0}"
DMG_NAME="Rill-${VERSION}-AppleSilicon.dmg"
DMG_OUT="$ROOT_DIR/dist/$DMG_NAME"
STAGE_DIR="/tmp/rill_dmg_stage"

"$ROOT_DIR/build_app.sh"

echo "Creating $DMG_NAME..."
mkdir -p "$ROOT_DIR/dist"
rm -rf "$STAGE_DIR" "$DMG_OUT"
mkdir -p "$STAGE_DIR"

cp -R "$ROOT_DIR/Rill.app" "$STAGE_DIR/"
ln -s /Applications "$STAGE_DIR/Applications"

hdiutil create \
    -volname "Rill" \
    -srcfolder "$STAGE_DIR" \
    -ov \
    -format UDZO \
    "$DMG_OUT" >/dev/null

rm -rf "$STAGE_DIR"
echo "Created: $DMG_OUT"
