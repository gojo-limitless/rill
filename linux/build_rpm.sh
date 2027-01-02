#!/usr/bin/env bash
set -euo pipefail

export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${1:-0.9.1}"
RELEASE="${2:-1}"
OUT_DIR="$ROOT_DIR/dist"
TOPDIR="$(mktemp -d "/tmp/rill-rpm.XXXXXX")"
trap 'rm -rf "$TOPDIR"' EXIT

if ! command -v rpmbuild >/dev/null 2>&1; then
    echo "Error: rpmbuild not found. Install 'rpm-build' on Fedora or 'brew install rpm' on macOS." >&2
    exit 1
fi

mkdir -p "$OUT_DIR" "$TOPDIR"/{BUILD,BUILDROOT,RPMS,SOURCES,SPECS,SRPMS}

# Prepare source payload directory
SRC_STAGE="$TOPDIR/SOURCES/rill-${VERSION}"
mkdir -p "$SRC_STAGE/opt/rill/backend" \
         "$SRC_STAGE/opt/rill/linux" \
         "$SRC_STAGE/opt/rill/assets/sounds" \
         "$SRC_STAGE/usr/bin" \
         "$SRC_STAGE/usr/share/applications" \
         "$SRC_STAGE/usr/share/icons/hicolor/256x256/apps"

cp "$ROOT_DIR/backend/server.py" "$SRC_STAGE/opt/rill/backend/"
cp "$ROOT_DIR/backend/pyproject.toml" "$SRC_STAGE/opt/rill/backend/"
cp "$ROOT_DIR/linux/rill_linux.py" "$SRC_STAGE/opt/rill/linux/"
chmod 755 "$SRC_STAGE/opt/rill/linux/rill_linux.py"

if [ -d "$ROOT_DIR/assets/sounds" ]; then
    cp "$ROOT_DIR/assets/sounds/"*.wav "$SRC_STAGE/opt/rill/assets/sounds/" 2>/dev/null || true
fi

cp "$ROOT_DIR/assets/rill-logo.png" "$SRC_STAGE/usr/share/icons/hicolor/256x256/apps/rill.png"

# Zero-CLI launcher script: auto-bootstraps uv + Python 3.12 runtime into ~/.local/share/rill
cat > "$SRC_STAGE/usr/bin/rill" <<'EOF'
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

# Pure-Python hotkey bindings for system python3 (works on Python 3.10–3.15+)
if [ ! -d "$UI_LIBS/pynput" ]; then
    if [ -x "$UV_BIN" ]; then
        echo "[Rill] Installing lightweight hotkey bindings..."
        "$UV_BIN" pip install --no-deps --target "$UI_LIBS" pynput python-xlib six >/dev/null 2>&1 || true
    fi
fi

# Run GTK3 UI with system python3 (guaranteed ABI match with python3-gobject),
# while the AI backend runs inside its isolated Python 3.12 venv.
export RILL_BACKEND_PYTHON="$BACKEND_DIR/.venv/bin/python"
export RILL_BACKEND_DIR="$BACKEND_DIR"
export RILL_LLM_TIER="standard"
export PYTHONPATH="${UI_LIBS}:${PYTHONPATH:-}"

exec /usr/bin/python3 /opt/rill/linux/rill_linux.py "$@"
EOF
python3 -c "p='$SRC_STAGE/usr/bin/rill'; content=open(p).read().replace('__RILL_VERSION__','$VERSION'); open(p,'w').write(content)"
test -s "$SRC_STAGE/usr/bin/rill"
chmod 755 "$SRC_STAGE/usr/bin/rill"

# Desktop entry for Fedora GNOME / KDE App Launcher
cat > "$SRC_STAGE/usr/share/applications/rill.desktop" <<'EOF'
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

# RPM spec file (Fedora 39 / 40 / 41 / 42+ compatible)
cat > "$TOPDIR/SPECS/rill.spec" <<EOF
Name:           rill
Version:        ${VERSION}
Release:        ${RELEASE}
Summary:        Fast, private on-device voice dictation for Linux
License:        MIT
URL:            https://github.com/gojo-limitless/rill
BuildArch:      noarch

Requires:       python3
Requires:       python3-gobject
Requires:       gtk3
Requires:       pipewire-utils
Requires:       wl-clipboard
Requires:       curl
Recommends:     ydotool
Recommends:     wtype
Recommends:     xclip
Recommends:     xdotool
Recommends:     libayatana-appindicator-gtk3

%define _build_id_links none
%define __os_install_post %{nil}

%description
Rill is a 100% on-device voice-to-cursor dictation app powered by Telegram
TinyASR (~30 MB packs, ~60 ms) and local Qwen 2.5 1.5B grammar, filler, and
smart bullet cleanup. Supports English + 13 Indian languages with zero cloud
uploads on Fedora Wayland and X11.

%install
mkdir -p %{buildroot}
cp -a "${SRC_STAGE}/." %{buildroot}/

%files
/usr/bin/rill
/usr/share/applications/rill.desktop
/usr/share/icons/hicolor/256x256/apps/rill.png
/opt/rill/backend/server.py
/opt/rill/backend/pyproject.toml
/opt/rill/linux/rill_linux.py
/opt/rill/assets/sounds/stark_start.wav
/opt/rill/assets/sounds/stark_stop.wav
EOF

rpmbuild \
    --target noarch-redhat-linux \
    --define "_topdir ${TOPDIR}" \
    --define "_tmppath /tmp" \
    --define "_binary_payload w6.gzdio" \
    -bb "$TOPDIR/SPECS/rill.spec"

RPM_FILE="$(find "$TOPDIR/RPMS" -name '*.rpm' | head -n 1)"
RPM_BASENAME="$(basename "$RPM_FILE")"
cp "$RPM_FILE" "$OUT_DIR/$RPM_BASENAME"

if command -v sha256sum >/dev/null 2>&1; then
    (cd "$OUT_DIR" && sha256sum "$RPM_BASENAME" > "SHA256SUMS-fedora.txt")
else
    (cd "$OUT_DIR" && shasum -a 256 "$RPM_BASENAME" > "SHA256SUMS-fedora.txt")
fi

echo "Built: $OUT_DIR/$RPM_BASENAME"
cat "$OUT_DIR/SHA256SUMS-fedora.txt"
