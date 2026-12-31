#!/usr/bin/env python3
"""
Rill — Native Linux (Ubuntu 20.04 LTS+) System Tray & Obsidian HUD Client.
Uses Telegram TinyASR + Qwen 2.5 1.5B GGUF via the shared local FastAPI engine.
Supports both X11 (xclip + xdotool) and Wayland (wl-copy + wtype/ydotool).
"""

from __future__ import annotations

import array
import json
import math
import os
import secrets
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request
import wave
from pathlib import Path
from typing import Optional

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, GLib, Gtk  # noqa: E402

try:
    gi.require_version("AyatanaAppIndicator3", "0.1")
    from gi.repository import AyatanaAppIndicator3 as AppIndicator  # noqa: E402
except (ValueError, ImportError):
    try:
        gi.require_version("AppIndicator3", "0.1")
        from gi.repository import AppIndicator3 as AppIndicator  # noqa: E402
    except (ValueError, ImportError):
        AppIndicator = None

try:
    from pynput import keyboard  # noqa: E402
except Exception:
    keyboard = None

LANGUAGE_OPTIONS = [
    ("English", "en-es-it-pt", "auto"),
    ("Hindi / Marathi / Urdu", "hi-mr-ur", "auto"),
    ("Hindi → English", "hi-mr-ur", "hinglish_to_english"),
    ("Hinglish (Roman)", "hi-mr-ur", "hinglish_roman"),
    ("Tamil / Telugu / Kannada / Malayalam", "ta-te-kn-ml", "auto"),
    ("Gujarati / Bengali / Punjabi / Odia", "gu-bn-pa-si-or-as", "auto"),
]

STATE_DIR = Path.home() / ".local" / "state" / "rill"
CONFIG_FILE = STATE_DIR / "config.json"
LOG_FILE = STATE_DIR / "backend.log"
CONTROL_SOCK = STATE_DIR / "control.sock"
SOUNDS_DIR = Path("/opt/rill/assets/sounds")


def _send_control_command(cmd: str) -> bool:
    """Send a command (e.g. 'toggle') to a running Rill instance via private Unix socket."""
    if not CONTROL_SOCK.exists():
        return False
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
            s.settimeout(1.5)
            s.connect(str(CONTROL_SOCK))
            s.sendall(cmd.encode("utf-8"))
            return True
    except OSError:
        return False


def _play_cue(filename: str) -> None:
    """Play a short futuristic WAV cue asynchronously on PipeWire/PulseAudio/ALSA."""
    candidates = [
        SOUNDS_DIR / filename,
        Path(__file__).resolve().parent.parent / "assets" / "sounds" / filename,
    ]
    wav = next((p for p in candidates if p.is_file()), None)
    if wav is None:
        return
    for player in ("pw-play", "paplay", "aplay"):
        exe = shutil.which(player)
        if exe:
            try:
                subprocess.Popen(
                    [exe, str(wav)],
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                )
            except OSError:
                pass
            return


def _milestone_badge(words: int) -> str:
    tiers = [
        (100_000, "100K Master"),
        (50_000, "50K Legend"),
        (25_000, "25K Novelist"),
        (10_000, "10K Author"),
        (5_000, "5K Writer"),
        (1_000, "1K Club"),
        (500, "Smooth Talker"),
        (100, "In the Flow"),
        (0, "First Spark"),
    ]
    for threshold, label in tiers:
        if words >= threshold:
            return label
    return "First Spark"


def _pick_ephemeral_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return int(s.getsockname()[1])


def _is_wayland() -> bool:
    return bool(os.environ.get("WAYLAND_DISPLAY")) or os.environ.get("XDG_SESSION_TYPE") == "wayland"


def _paste_at_cursor(text: str) -> bool:
    """Copy text to clipboard and attempt Ctrl+V on X11 or Wayland (including GNOME Mutter).
    Returns True if auto-paste succeeded, False if copied to clipboard for manual Ctrl+V.
    """
    if _is_wayland() and shutil.which("wl-copy"):
        subprocess.run(["wl-copy"], input=text.encode("utf-8"), check=False)
        time.sleep(0.06)
        # Note: GNOME Mutter does not support virtual-keyboard (wtype), so check returncode
        # and try ydotool (uinput) before falling back to clipboard-only.
        if shutil.which("ydotool"):
            res = subprocess.run(["ydotool", "key", "29:1", "47:1", "47:0", "29:0"], check=False, stderr=subprocess.DEVNULL)
            if res.returncode == 0:
                return True
        if shutil.which("wtype"):
            res = subprocess.run(["wtype", "-M", "ctrl", "v", "-m", "ctrl"], check=False, stderr=subprocess.DEVNULL)
            if res.returncode == 0:
                return True
        return False
    elif shutil.which("xclip"):
        proc = subprocess.Popen(
            ["xclip", "-selection", "clipboard"],
            stdin=subprocess.PIPE,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        proc.communicate(input=text.encode("utf-8"))
        time.sleep(0.06)
        if shutil.which("xdotool"):
            res = subprocess.run(["xdotool", "key", "--clearmodifiers", "ctrl+v"], check=False)
            return res.returncode == 0
    return False


def _ensure_gnome_shortcut() -> None:
    """Auto-bind Ctrl+Alt+Space -> `/usr/bin/rill --toggle` on GNOME Wayland (idempotent)."""
    if not shutil.which("gsettings"):
        return
    desktop = os.environ.get("XDG_CURRENT_DESKTOP", "").lower()
    if "gnome" not in desktop:
        return
    schema = "org.gnome.settings-daemon.plugins.media-keys"
    base = "/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/rill-toggle/"
    try:
        out = subprocess.check_output(
            ["gsettings", "get", schema, "custom-keybindings"],
            text=True,
            stderr=subprocess.DEVNULL,
        ).strip()
        if base not in out:
            existing = [] if out in ("@as []", "[]") else [
                p.strip().strip("'\"") for p in out.strip("[]").split(",") if p.strip()
            ]
            existing.append(base)
            arr = "[" + ", ".join(f"'{p}'" for p in existing) + "]"
            subprocess.run(["gsettings", "set", schema, "custom-keybindings", arr], check=False)
            k_schema = f"{schema}.custom-keybinding:{base}"
            subprocess.run(["gsettings", "set", k_schema, "name", "Rill Dictate"], check=False)
            subprocess.run(["gsettings", "set", k_schema, "command", "/usr/bin/rill --toggle"], check=False)
            subprocess.run(["gsettings", "set", k_schema, "binding", "<Control><Alt>space"], check=False)
            print("[Rill] Registered GNOME shortcut: Ctrl+Alt+Space -> /usr/bin/rill --toggle", flush=True)
    except Exception:
        pass


class AudioCapture:
    """Records 16kHz mono 16-bit PCM audio via PipeWire (pw-record), PulseAudio (parec), or ALSA (arecord).
    Uses only Python stdlib so it works on any system Python version (3.10–3.15+).
    """

    def __init__(self, on_level) -> None:
        self._on_level = on_level
        self._chunks: list[bytes] = []
        self._proc: Optional[subprocess.Popen] = None
        self._reader_thread: Optional[threading.Thread] = None
        self._started_at: float = 0.0
        self._peak: float = 0.0
        self._lock = threading.Lock()

    def _build_record_cmd(self) -> list[str]:
        if shutil.which("pw-record"):
            return ["pw-record", "--rate=16000", "--channels=1", "--format=s16", "--raw", "-"]
        if shutil.which("parec"):
            return ["parec", "--rate=16000", "--channels=1", "--format=s16le", "--raw"]
        if shutil.which("arecord"):
            return ["arecord", "-q", "-t", "raw", "-f", "S16_LE", "-r", "16000", "-c", "1"]
        raise RuntimeError("No audio recorder found (install pipewire-utils, pulseaudio-utils, or alsa-utils)")

    def start(self) -> None:
        with self._lock:
            if self._proc is not None:
                return
            self._chunks = []
            self._peak = 0.0
            self._started_at = time.monotonic()
            cmd = self._build_record_cmd()
            proc = subprocess.Popen(
                cmd,
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
            )
            self._proc = proc

            def _reader():
                stdout = proc.stdout
                if stdout is None:
                    return
                while True:
                    data = stdout.read(2048)
                    if not data:
                        break
                    # Keep 16-bit sample alignment
                    if len(data) % 2 == 1:
                        data = data[:-1]
                    if not data:
                        continue
                    self._chunks.append(data)
                    samples = array.array("h")
                    samples.frombytes(data)
                    if samples:
                        sq = sum(s * s for s in samples)
                        rms = math.sqrt(sq / len(samples)) / 32768.0
                        norm = min(max(rms * 6.5, 0.0), 1.0)
                        if norm > self._peak:
                            self._peak = norm
                        GLib.idle_add(self._on_level, norm)

            t = threading.Thread(target=_reader, daemon=True)
            t.start()
            self._reader_thread = t

    def stop(self) -> tuple[Optional[str], float, float]:
        with self._lock:
            proc = self._proc
            if proc is None:
                return None, 0.0, 0.0
            self._proc = None
            thread = self._reader_thread
            self._reader_thread = None

        try:
            proc.terminate()
            proc.wait(timeout=1.5)
        except Exception:
            try:
                proc.kill()
            except Exception:
                pass
        if thread is not None:
            thread.join(timeout=1.0)

        duration = time.monotonic() - self._started_at
        peak = self._peak
        raw_pcm = b"".join(self._chunks)
        self._chunks = []
        GLib.idle_add(self._on_level, 0.0)

        if not raw_pcm:
            return None, duration, peak

        fd, path = tempfile.mkstemp(prefix="rill_", suffix=".wav")
        os.close(fd)
        with wave.open(path, "wb") as wf:
            wf.setnchannels(1)
            wf.setsampwidth(2)
            wf.setframerate(16000)
            wf.writeframes(raw_pcm)
        return path, duration, peak


class ObsidianHUD(Gtk.Window):
    """Frameless, non-focus-stealing Obsidian Dynamic Island pill for Linux (X11 & GNOME Wayland)."""

    def __init__(self) -> None:
        # Use TOPLEVEL on Wayland (Mutter ignores unparented POPUP windows)
        win_type = Gtk.WindowType.TOPLEVEL if _is_wayland() else Gtk.WindowType.POPUP
        super().__init__(type=win_type)
        self.set_decorated(False)
        self.set_app_paintable(True)
        self.set_keep_above(True)
        self.set_accept_focus(False)
        self.set_focus_on_map(False)
        self.set_skip_taskbar_hint(True)
        self.set_skip_pager_hint(True)
        self.set_title("Rill HUD")

        screen = self.get_screen()
        visual = screen.get_rgba_visual()
        if visual is not None:
            self.set_visual(visual)

        self._phase = "idle"
        self._label = ""
        self._level = 0.0
        self._hide_timer_id: Optional[int] = None

        self.resize(300, 76)
        self.connect("draw", self._on_draw)

    def set_level(self, level: float) -> None:
        self._level = level
        if self._phase == "recording":
            self.queue_draw()

    def show_phase(self, phase: str, label: str = "", auto_hide_ms: int = 0) -> None:
        if self._hide_timer_id is not None:
            GLib.source_remove(self._hide_timer_id)
            self._hide_timer_id = None

        self._phase = phase
        self._label = label

        if phase == "idle":
            self.hide()
            return

        w = 276 if phase == "recording" else (188 if phase == "processing" else (154 if phase == "pasted" else 280))
        h = 72
        self.resize(w, h)
        self._reposition(w, h)
        self.show_all()
        self.queue_draw()

        if auto_hide_ms > 0:
            self._hide_timer_id = GLib.timeout_add(auto_hide_ms, self._auto_hide)

    def _auto_hide(self) -> bool:
        self._hide_timer_id = None
        self._phase = "idle"
        self.hide()
        return False

    def _reposition(self, w: int, h: int) -> None:
        display = Gdk.Display.get_default()
        monitor = display.get_primary_monitor() or display.get_monitor(0)
        geom = monitor.get_geometry()
        x = geom.x + (geom.width - w) // 2
        y = geom.y + geom.height - h - 42
        self.move(x, y)

    def _on_draw(self, _widget, cr) -> bool:
        alloc = self.get_allocation()
        w, h = alloc.width, alloc.height
        cr.set_source_rgba(0, 0, 0, 0)
        cr.set_operator(1)  # CAIRO_OPERATOR_SOURCE
        cr.paint()
        cr.set_operator(2)  # CAIRO_OPERATOR_OVER

        pad = 12
        pw, ph = w - pad * 2, h - pad * 2
        r = ph / 2.0

        def pill_path(x, y, rw, rh, rad):
            cr.new_sub_path()
            cr.arc(x + rw - rad, y + rad, rad, -math.pi / 2, 0)
            cr.arc(x + rw - rad, y + rh - rad, rad, 0, math.pi / 2)
            cr.arc(x + rad, y + rh - rad, rad, math.pi / 2, math.pi)
            cr.arc(x + rad, y + rad, rad, math.pi, 3 * math.pi / 2)
            cr.close_path()

        # Obsidian body
        pill_path(pad, pad, pw, ph, r)
        cr.set_source_rgba(0.03, 0.035, 0.045, 0.96)
        cr.fill_preserve()

        # Emerald / amber border
        if self._phase == "error":
            cr.set_source_rgba(1.0, 0.78, 0.25, 0.45)
        else:
            cr.set_source_rgba(0.30, 0.92, 0.56, 0.38)
        cr.set_line_width(1.2)
        cr.stroke()

        cy = pad + ph / 2.0

        if self._phase == "recording":
            env = [0.28, 0.50, 0.76, 0.92, 1.0, 0.88, 1.0, 0.90, 0.74, 0.48, 0.28]
            cr.set_source_rgba(0.30, 0.92, 0.56, 1.0)
            for i, e in enumerate(env):
                bh = max(4.5, min(22.0, 4.5 + e * 2.5 + self._level * 19.0 * e))
                bx = pad + 24 + i * 7.8
                cr.rectangle(bx, cy - bh / 2.0, 3.2, bh)
                cr.fill()
            cr.set_source_rgba(1, 1, 1, 0.96)
            cr.select_font_face("Sans", 0, 1)
            cr.set_font_size(14)
            cr.move_to(pad + 124, cy + 5)
            cr.show_text("Listening")
        else:
            cr.set_source_rgba(0.30, 0.92, 0.56, 1.0) if self._phase != "error" else cr.set_source_rgba(1.0, 0.78, 0.25, 1.0)
            cr.arc(pad + 26, cy, 5.5, 0, 2 * math.pi)
            cr.fill()
            cr.set_source_rgba(1, 1, 1, 0.95)
            cr.select_font_face("Sans", 0, 1)
            cr.set_font_size(13.5)
            cr.move_to(pad + 44, cy + 5)
            cr.show_text(self._label or self._phase.title())

        return False


class RillLinuxApp:
    def __init__(self) -> None:
        STATE_DIR.mkdir(parents=True, exist_ok=True)
        os.chmod(STATE_DIR, 0o700)

        self.port = _pick_ephemeral_port()
        self.token = secrets.token_hex(32)
        self.base_url = f"http://127.0.0.1:{self.port}"
        self.backend_proc: Optional[subprocess.Popen] = None

        self.ready = False
        self.recording = False
        self.holding_right_alt = False
        self.toggle_active = False
        self.alt_down = False
        self.history: list[str] = []
        self.lifetime_words: int = 0

        self.selected_lang_idx = 0
        self._load_config()

        self.hud = ObsidianHUD()
        self.recorder = AudioCapture(on_level=self.hud.set_level)
        self.indicator = None
        self.status_item: Optional[Gtk.MenuItem] = None
        self.dictate_item: Optional[Gtk.MenuItem] = None
        self.milestone_item: Optional[Gtk.MenuItem] = None
        self.history_menu: Optional[Gtk.Menu] = None

        self._setup_tray()
        self._launch_backend()
        self._start_control_server()
        _ensure_gnome_shortcut()
        self._start_hotkeys()
        signal.signal(signal.SIGUSR1, lambda _s, _f: GLib.idle_add(self._toggle_dictation))
        GLib.timeout_add(1000, self._poll_health)

    def _load_config(self) -> None:
        try:
            cfg = json.loads(CONFIG_FILE.read_text(encoding="utf-8"))
            idx = int(cfg.get("lang_idx", 0))
            if 0 <= idx < len(LANGUAGE_OPTIONS):
                self.selected_lang_idx = idx
            self.history = list(cfg.get("history", []))[:25]
            saved_words = int(cfg.get("lifetime_words", 0))
            hist_words = sum(len(t.split()) for t in self.history)
            self.lifetime_words = max(saved_words, hist_words)
        except Exception:
            pass

    def _save_config(self) -> None:
        try:
            CONFIG_FILE.write_text(
                json.dumps(
                    {
                        "lang_idx": self.selected_lang_idx,
                        "history": self.history[:25],
                        "lifetime_words": self.lifetime_words,
                    }
                ),
                encoding="utf-8",
            )
            os.chmod(CONFIG_FILE, 0o600)
        except OSError:
            pass

    def _setup_tray(self) -> None:
        if AppIndicator is None:
            print("[Rill] AppIndicator3 not available; running headless with HUD.", flush=True)
            return

        icon_name = "rill" if Path("/usr/share/icons/hicolor/256x256/apps/rill.png").exists() else "audio-input-microphone"
        self.indicator = AppIndicator.Indicator.new(
            "rill-dictation",
            icon_name,
            AppIndicator.IndicatorCategory.APPLICATION_STATUS,
        )
        self.indicator.set_status(AppIndicator.IndicatorStatus.ACTIVE)

        menu = Gtk.Menu()
        self.status_item = Gtk.MenuItem(label="Rill · Starting Local AI...")
        self.status_item.set_sensitive(False)
        menu.append(self.status_item)

        self.milestone_item = Gtk.MenuItem(label=self._milestone_label())
        self.milestone_item.set_sensitive(False)
        menu.append(self.milestone_item)

        self.dictate_item = Gtk.MenuItem(label="Start Dictation")
        self.dictate_item.connect("activate", lambda _w: self._toggle_dictation())
        menu.append(self.dictate_item)
        menu.append(Gtk.SeparatorMenuItem())

        # Language submenu
        lang_root = Gtk.MenuItem(label="Language")
        lang_sub = Gtk.Menu()
        group = None
        for idx, (title, _pack, _style) in enumerate(LANGUAGE_OPTIONS):
            item = Gtk.RadioMenuItem(label=title, group=group)
            if group is None:
                group = item
            if idx == self.selected_lang_idx:
                item.set_active(True)
            item.connect("toggled", self._on_lang_toggled, idx)
            lang_sub.append(item)
        lang_root.set_submenu(lang_sub)
        menu.append(lang_root)

        # Recent Dictations submenu
        hist_root = Gtk.MenuItem(label="Recent Dictations")
        self.history_menu = Gtk.Menu()
        self._rebuild_history_menu()
        hist_root.set_submenu(self.history_menu)
        menu.append(hist_root)

        menu.append(Gtk.SeparatorMenuItem())
        hint = Gtk.MenuItem(label="Shortcuts: Hold Right Alt · Alt+Space")
        hint.set_sensitive(False)
        menu.append(hint)

        quit_item = Gtk.MenuItem(label="Quit Rill")
        quit_item.connect("activate", self._on_quit)
        menu.append(quit_item)

        menu.show_all()
        self.indicator.set_menu(menu)

    def _milestone_label(self) -> str:
        return f"All-Time: {self.lifetime_words:,} words · {_milestone_badge(self.lifetime_words)}"

    def _clear_history(self, _item) -> None:
        self.history = []
        self._save_config()
        self._rebuild_history_menu()

    def _rebuild_history_menu(self) -> None:
        if self.milestone_item is not None:
            self.milestone_item.set_label(self._milestone_label())
        if self.history_menu is None:
            return
        for child in self.history_menu.get_children():
            self.history_menu.remove(child)
        if not self.history:
            empty = Gtk.MenuItem(label="No dictations yet")
            empty.set_sensitive(False)
            self.history_menu.append(empty)
        else:
            for text in self.history[:15]:
                preview = (text[:55] + "…") if len(text) > 55 else text
                mi = Gtk.MenuItem(label=preview.replace("\n", " "))
                mi.connect("activate", lambda _w, t=text: _paste_at_cursor(t))
                self.history_menu.append(mi)
            self.history_menu.append(Gtk.SeparatorMenuItem())
            clear_item = Gtk.MenuItem(label="Clear Recent Dictations")
            clear_item.connect("activate", self._clear_history)
            self.history_menu.append(clear_item)
        self.history_menu.show_all()

    def _launch_backend(self) -> None:
        backend_python = os.environ.get("RILL_BACKEND_PYTHON") or sys.executable
        backend_dir = Path(os.environ.get("RILL_BACKEND_DIR") or (Path(__file__).resolve().parent.parent / "backend"))
        server_py = backend_dir / "server.py"
        env = os.environ.copy()
        env.pop("PYTHONPATH", None)
        env["RILL_HOST"] = "127.0.0.1"
        env["RILL_PORT"] = str(self.port)
        env["RILL_AUTH_TOKEN"] = self.token
        env["RILL_TINYASR_PACK"] = LANGUAGE_OPTIONS[self.selected_lang_idx][1]
        env["RILL_LLM_TIER"] = "standard"
        env["PYTHONUNBUFFERED"] = "1"

        fd = os.open(str(LOG_FILE), os.O_WRONLY | os.O_CREAT | os.O_APPEND | os.O_NOFOLLOW, 0o600)
        log_fh = os.fdopen(fd, "ab")
        self.backend_proc = subprocess.Popen(
            [backend_python, str(server_py)],
            cwd=str(backend_dir),
            env=env,
            stdout=log_fh,
            stderr=log_fh,
        )

    def _api_request(self, path: str, method: str = "GET", body: Optional[bytes] = None, content_type: Optional[str] = None) -> dict:
        headers = {"Authorization": f"Bearer {self.token}"}
        if content_type:
            headers["Content-Type"] = content_type
        req = urllib.request.Request(f"{self.base_url}{path}", data=body, headers=headers, method=method)
        with urllib.request.urlopen(req, timeout=60) as resp:
            return json.loads(resp.read().decode("utf-8"))

    def _poll_health(self) -> bool:
        try:
            health = self._api_request("/health")
            status = health.get("status")
            stage = health.get("stage", "")
            if status == "ready":
                self.ready = True
                if self.status_item:
                    self.status_item.set_label("Rill · Local AI Ready (On-Device)")
                return False
            if self.status_item:
                self.status_item.set_label(f"Rill · {stage}")
        except Exception:
            pass
        return True

    def _on_lang_toggled(self, item: Gtk.RadioMenuItem, idx: int) -> None:
        if not item.get_active() or idx == self.selected_lang_idx:
            return
        self.selected_lang_idx = idx
        self._save_config()
        pack = LANGUAGE_OPTIONS[idx][1]
        self.ready = False
        if self.status_item:
            self.status_item.set_label(f"Rill · Loading voice pack ({pack})...")

        def _switch():
            try:
                payload = json.dumps({"pack": pack}).encode("utf-8")
                self._api_request("/switch_stt", method="POST", body=payload, content_type="application/json")
            except Exception:
                pass
            GLib.timeout_add(1000, self._poll_health)

        threading.Thread(target=_switch, daemon=True).start()

    def _start_control_server(self) -> None:
        """Listen on a private 0600 Unix socket so `rill --toggle` works natively on Wayland."""
        try:
            if CONTROL_SOCK.exists():
                CONTROL_SOCK.unlink()
        except OSError:
            pass

        def _serve():
            try:
                srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
                srv.bind(str(CONTROL_SOCK))
                os.chmod(CONTROL_SOCK, 0o600)
                srv.listen(4)
                while True:
                    conn, _ = srv.accept()
                    with conn:
                        data = conn.recv(64).decode("utf-8", errors="ignore").strip()
                        if data == "toggle":
                            GLib.idle_add(self._toggle_dictation)
                        elif data == "cancel":
                            GLib.idle_add(self._cancel_dictation)
            except OSError:
                pass

        threading.Thread(target=_serve, daemon=True).start()

    def _toggle_dictation(self) -> None:
        if self.recording:
            self.toggle_active = False
            self.holding_right_alt = False
            self._finish_dictation()
        else:
            self.toggle_active = True
            self._begin_dictation()

    def _start_hotkeys(self) -> None:
        if keyboard is None:
            print("[Rill] Global hotkey listener unavailable (pynput not loaded).", flush=True)
            return

        def on_press(key):
            if key == keyboard.Key.alt_r and not self.holding_right_alt and not self.toggle_active:
                self.holding_right_alt = True
                GLib.idle_add(self._begin_dictation)
            elif key in (keyboard.Key.alt_l, keyboard.Key.alt_r):
                self.alt_down = True
            elif key == keyboard.Key.space and self.alt_down:
                self.toggle_active = not self.toggle_active
                GLib.idle_add(self._begin_dictation if self.toggle_active else self._finish_dictation)
            elif key == keyboard.Key.esc and self.recording:
                self.toggle_active = False
                self.holding_right_alt = False
                GLib.idle_add(self._cancel_dictation)

        def on_release(key):
            if key == keyboard.Key.alt_r and self.holding_right_alt:
                self.holding_right_alt = False
                GLib.idle_add(self._finish_dictation)
            if key in (keyboard.Key.alt_l, keyboard.Key.alt_r):
                self.alt_down = False

        listener = keyboard.Listener(on_press=on_press, on_release=on_release)
        listener.daemon = True
        listener.start()

    def _begin_dictation(self) -> None:
        if self.recording:
            return
        if not self.ready:
            self.hud.show_phase("error", "Local AI is still loading...", auto_hide_ms=2000)
            return
        self.recording = True
        if self.dictate_item:
            self.dictate_item.set_label("Stop Dictation")
        self.recorder.start()
        _play_cue("stark_start.wav")
        self.hud.show_phase("recording", "Listening")

    def _cancel_dictation(self) -> None:
        if not self.recording:
            return
        self.recording = False
        if self.dictate_item:
            self.dictate_item.set_label("Start Dictation")
        wav_path, _, _ = self.recorder.stop()
        if wav_path and os.path.exists(wav_path):
            os.unlink(wav_path)
        self.hud.show_phase("idle")

    def _finish_dictation(self) -> None:
        if not self.recording:
            return
        self.recording = False
        if self.dictate_item:
            self.dictate_item.set_label("Start Dictation")
        wav_path, duration, peak = self.recorder.stop()
        if not wav_path or duration < 0.35 or peak < 0.015:
            if wav_path and os.path.exists(wav_path):
                os.unlink(wav_path)
            self.hud.show_phase("error", "Not enough voice input", auto_hide_ms=1800)
            return

        _play_cue("stark_stop.wav")
        self.hud.show_phase("processing", "Cleaning...")
        style = LANGUAGE_OPTIONS[self.selected_lang_idx][2]
        threading.Thread(target=self._transcribe_worker, args=(wav_path, style), daemon=True).start()

    def _transcribe_worker(self, wav_path: str, language_style: str) -> None:
        try:
            boundary = f"RillLinux-{secrets.token_hex(8)}"
            wav_bytes = Path(wav_path).read_bytes()
            parts = []
            for k, v in [("mode", "auto"), ("app_context", "general"), ("language_style", language_style)]:
                parts.append(f"--{boundary}\r\nContent-Disposition: form-data; name=\"{k}\"\r\n\r\n{v}\r\n".encode())
            parts.append(
                f"--{boundary}\r\nContent-Disposition: form-data; name=\"audio\"; filename=\"rec.wav\"\r\n"
                f"Content-Type: audio/wav\r\n\r\n".encode()
                + wav_bytes
                + f"\r\n--{boundary}--\r\n".encode()
            )
            body = b"".join(parts)
            res = self._api_request(
                "/transcribe",
                method="POST",
                body=body,
                content_type=f"multipart/form-data; boundary={boundary}",
            )
            text = (res.get("text") or "").strip()
            if res.get("too_short") or not text:
                GLib.idle_add(self.hud.show_phase, "error", "Not enough voice input", 1800)
                return

            self.lifetime_words += len(text.split())
            self.history.insert(0, text)
            self.history = self.history[:25]
            self._save_config()
            GLib.idle_add(self._rebuild_history_menu)
            pasted = _paste_at_cursor(text)
            if pasted:
                GLib.idle_add(self.hud.show_phase, "pasted", "Pasted", 1200)
            else:
                GLib.idle_add(self.hud.show_phase, "pasted", "Copied · Ctrl+V", 1800)
        except Exception:
            GLib.idle_add(self.hud.show_phase, "error", "Could not transcribe — try again", 2000)
        finally:
            if os.path.exists(wav_path):
                try:
                    os.unlink(wav_path)
                except OSError:
                    pass

    def _on_quit(self, _item) -> None:
        if self.backend_proc and self.backend_proc.poll() is None:
            self.backend_proc.terminate()
        try:
            if CONTROL_SOCK.exists():
                CONTROL_SOCK.unlink()
        except OSError:
            pass
        Gtk.main_quit()

    def run(self) -> None:
        Gtk.main()


if __name__ == "__main__":
    if "--toggle" in sys.argv:
        if _send_control_command("toggle"):
            sys.exit(0)
        print("[Rill] Rill is not running yet. Launch `rill` first.", file=sys.stderr)
        sys.exit(1)
    if "--cancel" in sys.argv:
        _send_control_command("cancel")
        sys.exit(0)
    RillLinuxApp().run()
