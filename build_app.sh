#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_SRC="$ROOT_DIR/app"
APP_BUNDLE="$ROOT_DIR/Rill.app"
LOGO_PNG="$ROOT_DIR/assets/rill-logo.png"
MENUBAR_PNG="$ROOT_DIR/assets/MenuBarIcon@2x.png"

TMP_WORK="$(mktemp -d "${TMPDIR:-/tmp}/rill-build.XXXXXX")"
trap 'rm -rf "$TMP_WORK"' EXIT

echo "Building Rill (release)..."
cd "$APP_SRC"
swift build -c release --disable-sandbox

BIN_PATH="$APP_SRC/.build/release/Rill"

echo "Packaging Rill.app..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"
cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/Rill"

# Bundle logo resources & generate AppIcon.icns
if [ -f "$LOGO_PNG" ]; then
    cp "$LOGO_PNG" "$APP_BUNDLE/Contents/Resources/rill-logo.png"
    ICONSET_DIR="$TMP_WORK/AppIcon.iconset"
    mkdir -p "$ICONSET_DIR"
    sips -s format png -z 16 16     "$LOGO_PNG" --out "$ICONSET_DIR/icon_16x16.png"      >/dev/null
    sips -s format png -z 32 32     "$LOGO_PNG" --out "$ICONSET_DIR/icon_16x16@2x.png"   >/dev/null
    sips -s format png -z 32 32     "$LOGO_PNG" --out "$ICONSET_DIR/icon_32x32.png"      >/dev/null
    sips -s format png -z 64 64     "$LOGO_PNG" --out "$ICONSET_DIR/icon_32x32@2x.png"   >/dev/null
    sips -s format png -z 128 128   "$LOGO_PNG" --out "$ICONSET_DIR/icon_128x128.png"    >/dev/null
    sips -s format png -z 256 256   "$LOGO_PNG" --out "$ICONSET_DIR/icon_128x128@2x.png" >/dev/null
    sips -s format png -z 256 256   "$LOGO_PNG" --out "$ICONSET_DIR/icon_256x256.png"    >/dev/null
    sips -s format png -z 512 512   "$LOGO_PNG" --out "$ICONSET_DIR/icon_256x256@2x.png" >/dev/null
    sips -s format png -z 512 512   "$LOGO_PNG" --out "$ICONSET_DIR/icon_512x512.png"    >/dev/null
    sips -s format png -z 1024 1024 "$LOGO_PNG" --out "$ICONSET_DIR/icon_512x512@2x.png" >/dev/null
    # Pack valid macOS AppIcon.icns directly from the resized PNGs
    /usr/bin/python3 - "$ICONSET_DIR" "$APP_BUNDLE/Contents/Resources/AppIcon.icns" <<'PYEOF'
import os, struct, sys
iconset, out_path = sys.argv[1], sys.argv[2]
chunks = [
    (b"icp4", "icon_16x16.png"),
    (b"icp5", "icon_32x32.png"),
    (b"icp6", "icon_32x32@2x.png"),
    (b"ic07", "icon_128x128.png"),
    (b"ic08", "icon_256x256.png"),
    (b"ic09", "icon_512x512.png"),
    (b"ic10", "icon_512x512@2x.png"),
]
body = bytearray()
for ostype, fname in chunks:
    with open(os.path.join(iconset, fname), "rb") as f:
        data = f.read()
    body += ostype + struct.pack(">I", len(data) + 8) + data
with open(out_path, "wb") as f:
    f.write(b"icns" + struct.pack(">I", len(body) + 8) + body)
PYEOF
fi

if [ -f "$MENUBAR_PNG" ]; then
    cp "$MENUBAR_PNG" "$APP_BUNDLE/Contents/Resources/MenuBarIcon@2x.png"
fi

# Bundle futuristic HUD activation sounds
if [ -d "$ROOT_DIR/assets/sounds" ]; then
    cp "$ROOT_DIR/assets/sounds/"*.wav "$APP_BUNDLE/Contents/Resources/" 2>/dev/null || true
fi

# Bundle backend files so Rill.app works standalone when installed from .dmg
mkdir -p "$APP_BUNDLE/Contents/Resources/backend"
cp "$ROOT_DIR/backend/server.py" "$APP_BUNDLE/Contents/Resources/backend/"
cp "$ROOT_DIR/backend/pyproject.toml" "$APP_BUNDLE/Contents/Resources/backend/"
if [ -f "$ROOT_DIR/backend/uv.lock" ]; then
    cp "$ROOT_DIR/backend/uv.lock" "$APP_BUNDLE/Contents/Resources/backend/"
fi

cat > "$APP_BUNDLE/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>Rill</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.local.rill</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Rill</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.8.2</string>
    <key>CFBundleVersion</key>
    <string>20</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSMicrophoneUsageDescription</key>
    <string>Rill needs microphone access to transcribe your speech locally on Apple Silicon.</string>
</dict>
</plist>
EOF

codesign --force --deep --sign - "$APP_BUNDLE"

echo "Done! Launch with: open \"$APP_BUNDLE\""
