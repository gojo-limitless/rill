#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${1:-0.9.2}"
ARCH="${2:-amd64}"
PKG_NAME="rill_${VERSION}_${ARCH}.deb"
OUT_DIR="$ROOT_DIR/dist"
STAGE="$(mktemp -d "${TMPDIR:-/tmp}/rill-deb.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT

mkdir -p "$OUT_DIR" \
    "$STAGE/DEBIAN" \
    "$STAGE/opt/rill/backend" \
    "$STAGE/opt/rill/linux" \
    "$STAGE/opt/rill/assets/sounds" \
    "$STAGE/usr/bin" \
    "$STAGE/usr/share/applications" \
    "$STAGE/usr/share/icons/hicolor/256x256/apps"

# Copy application sources
cp "$ROOT_DIR/backend/server.py" "$STAGE/opt/rill/backend/"
cp "$ROOT_DIR/backend/pyproject.toml" "$STAGE/opt/rill/backend/"
cp "$ROOT_DIR/linux/rill_linux.py" "$STAGE/opt/rill/linux/"
chmod 755 "$STAGE/opt/rill/linux/rill_linux.py"
if [ -d "$ROOT_DIR/assets/sounds" ]; then
    cp "$ROOT_DIR/assets/sounds/"*.wav "$STAGE/opt/rill/assets/sounds/" 2>/dev/null || true
fi

# Icon
cp "$ROOT_DIR/assets/rill-logo.png" "$STAGE/usr/share/icons/hicolor/256x256/apps/rill.png"

# Zero-CLI launcher script: auto-bootstraps uv + Python 3.12 runtime into ~/.local/share/rill on first launch
cat > "$STAGE/usr/bin/rill" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

# Fast path for Wayland global hotkey bindings & CLI updater
export RILL_APP_VERSION="__RILL_VERSION__"
if [ "${1:-}" = "--toggle" ] || [ "${1:-}" = "--cancel" ] || [ "${1:-}" = "--check-update" ] || [ "${1:-}" = "--update" ] || [ "${1:-}" = "--overlay" ] || [ "${1:-}" = "--sound" ]; then
    exec /usr/bin/python3 /opt/rill/linux/rill_linux.py "$@"
fi

RILL_HOME="${XDG_DATA_HOME:-$HOME/.local/share}/rill"
BACKEND_DIR="$RILL_HOME/backend"
UI_LIBS="$RILL_HOME/ui-libs"
mkdir -p "$BACKEND_DIR" "$UI_LIBS"

cp /opt/rill/backend/server.py "$BACKEND_DIR/server.py"
cp /opt/rill/backend/pyproject.toml "$BACKEND_DIR/pyproject.toml"

EXPECTED_STAMP="$(sha256sum "$BACKEND_DIR/pyproject.toml" | awk '{print $1}')"
CURRENT_STAMP="$(cat "$BACKEND_DIR/.deps_stamp" 2>/dev/null || true)"

UV_BIN="$(command -v uv || echo "$HOME/.local/bin/uv")"
if [ ! -x "$BACKEND_DIR/.venv/bin/python" ] || [ "$CURRENT_STAMP" != "$EXPECTED_STAMP" ]; then
    if [ ! -x "$UV_BIN" ]; then
        echo "[Rill] First-time setup: installing uv runtime..."
        curl -LsSf https://astral.sh/uv/install.sh | sh
        UV_BIN="$HOME/.local/bin/uv"
    fi
    echo "[Rill] Syncing local AI engine packages (Python 3.12)..."
    (cd "$BACKEND_DIR" && "$UV_BIN" sync --python 3.12)
    echo "$EXPECTED_STAMP" > "$BACKEND_DIR/.deps_stamp"
fi

if [ ! -d "$UI_LIBS/pynput" ]; then
    if [ -x "$UV_BIN" ]; then
        echo "[Rill] Installing lightweight hotkey bindings..."
        "$UV_BIN" pip install --no-deps --target "$UI_LIBS" pynput python-xlib six >/dev/null 2>&1 || true
    fi
fi

export RILL_BACKEND_PYTHON="$BACKEND_DIR/.venv/bin/python"
export RILL_BACKEND_DIR="$BACKEND_DIR"
export RILL_LLM_TIER="standard"
export PYTHONPATH="${UI_LIBS}:${PYTHONPATH:-}"

exec /usr/bin/python3 /opt/rill/linux/rill_linux.py "$@"
EOF
python3 -c "p='$STAGE/usr/bin/rill'; content=open(p).read().replace('__RILL_VERSION__','$VERSION'); open(p,'w').write(content)"
test -s "$STAGE/usr/bin/rill"
chmod 755 "$STAGE/usr/bin/rill"

# Desktop entry for Ubuntu App Launcher
cat > "$STAGE/usr/share/applications/rill.desktop" <<'EOF'
[Desktop Entry]
Name=Rill
Comment=Fast, private on-device voice dictation powered by Telegram TinyASR
Exec=/usr/bin/rill
Icon=rill
Terminal=false
Type=Application
Categories=AudioVideo;Utility;Accessibility;
StartupNotify=false
EOF

# Debian control metadata (compatible with Ubuntu 20.04 LTS, 22.04 LTS, 24.04 LTS+)
cat > "$STAGE/DEBIAN/control" <<EOF
Package: rill
Version: ${VERSION}
Section: utils
Priority: optional
Architecture: ${ARCH}
Maintainer: Ankush Das <woq41lwa@duck.com>
Homepage: https://github.com/gojo-limitless/rill
Depends: python3, python3-gi, python3-gi-cairo, gir1.2-gtk-3.0, gir1.2-ayatanaappindicator3-0.1 | gir1.2-appindicator3-0.1, libportaudio2, xclip, xdotool, curl
Recommends: wl-clipboard, wtype
Description: Fast, private on-device voice dictation for Linux
 Rill runs Telegram TinyASR (~30 MB packs, ~60 ms) and local Qwen 2.5
 grammar cleanup completely on-device with zero cloud uploads.
 Supports English + 13 Indian languages on Ubuntu 20.04 LTS and above.
EOF

dpkg-deb --build --root-owner-group "$STAGE" "$OUT_DIR/$PKG_NAME"
(cd "$OUT_DIR" && sha256sum "$PKG_NAME" > "SHA256SUMS-linux.txt")
echo "Built: $OUT_DIR/$PKG_NAME"
cat "$OUT_DIR/SHA256SUMS-linux.txt"
