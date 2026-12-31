#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
VERSION="${1:-0.8.3}"
DMG_NAME="Rill-${VERSION}-AppleSilicon.dmg"
DMG_OUT="$ROOT_DIR/dist/$DMG_NAME"
CHECKSUM_OUT="$ROOT_DIR/dist/SHA256SUMS.txt"

STAGE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/rill-dmg.XXXXXX")"
trap 'rm -rf "$STAGE_DIR"' EXIT

"$ROOT_DIR/build_app.sh"

echo "Creating $DMG_NAME..."
mkdir -p "$ROOT_DIR/dist"
rm -f "$DMG_OUT"

cp -R "$ROOT_DIR/Rill.app" "$STAGE_DIR/"
ln -s /Applications "$STAGE_DIR/Applications"

hdiutil create \
    -volname "Rill" \
    -srcfolder "$STAGE_DIR" \
    -ov \
    -format UDZO \
    "$DMG_OUT" >/dev/null

(cd "$ROOT_DIR/dist" && shasum -a 256 "$DMG_NAME" > "$CHECKSUM_OUT")
echo "Created: $DMG_OUT"
cat "$CHECKSUM_OUT"
