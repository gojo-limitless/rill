<p align="left">
  <img src="assets/rill-logo.png" width="72" height="72" alt="Rill logo" />
</p>

# Rill

[![Tests & Security CI](https://github.com/gojo-limitless/rill/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/gojo-limitless/rill/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-4CEB8F.svg)](LICENSE)

**Fast, private voice dictation for macOS & Linux (Ubuntu & Fedora) — powered by Telegram TinyASR (~30 MB, ~60 ms) + lightweight Qwen 2.5 cleanup (with optional Gemma 4 E2B add-on on macOS). English + 13 Indian languages, 100% on-device.**

Hold a key, speak naturally, release — Rill transcribes your speech in **~60 ms**, strips filler words, fixes punctuation and grammar, formats spoken lists into clean bullets, and pastes straight at your cursor. Zero subscriptions, zero cloud uploads, zero Terminal setup.

![Rill 5-Second Demo](assets/rill-demo.gif)

---

## Why Use Rill?

Most voice dictation apps either charge **$12–$19/month** and upload your voice (and even screen screenshots) to cloud servers, or download bulky 1.5–3 GB local models that slow down your Mac.

**Rill** pairs **Telegram's TinyASR** (INT4 Zipformer in Rust with ARM NEON SIMD, Apache 2.0) with **Qwen 2.5 1.5B (4-bit)** as the lightweight default — plus an **optional on-demand Gemma 4 E2B add-on** (Apache 2.0) when you want even sharper filler removal and self-correction:

- **30× Smaller Voice Models**: Each TinyASR language pack is only **~30–37 MB** (SHA-256 verified) instead of 1–3 GB.
- **Instant ~60 ms Voice Recognition**: Transcribes on CPU in ~60 ms, leaving your GPU completely free for writing cleanup and your other apps.
- **Optional Gemma 4 E2B Add-On (Enable, Disable, or Delete Anytime)**: Stick with lightweight **Standard (Qwen 2.5)** for low RAM (~1.45 GB), or toggle on **Enhanced (Gemma 4 E2B)** right from the menu bar for top-tier filler cleanup, mid-sentence self-corrections, and smart lists — and click the trash icon anytime to delete it from disk and reclaim ~3 GB.
- **English + 13 Indian Languages**: Switch in one click between **English**, **Hindi / Marathi / Urdu**, **Hindi → English**, **Hinglish (Roman)**, **Tamil / Telugu / Kannada / Malayalam**, and **Gujarati / Bengali / Punjabi / Odia / Assamese** — each pack downloads on-demand in ~2 seconds.
- **100% On-Device & Free Forever**: Works on a plane with Wi-Fi off. Zero telemetry, zero accounts, zero subscriptions.

---

## How Rill Compares

| Feature | **Rill** | **Sarvam Kivi Desktop** | **Granola** | **Wispr Flow / Superwhisper** | **Open-Source Whisper Wrappers** |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **100% On-Device & Offline** | ✅ Yes (0 bytes sent) | ❌ Cloud API (Saaras) | ❌ Cloud transcription & AI | ⚠️ Cloud (Wispr) / Partial (SW) | ✅ Yes |
| **Price & License** | ✅ **Free · MIT / Apache 2.0** | ⚠️ Proprietary / Free tier | ❌ Subscription (\$18+/mo) | ❌ \$10–\$15/mo subscription | ✅ Free / Open-source |
| **Voice Model Size & Speed** | ✅ **~30 MB · ~60 ms** (TinyASR) | ☁️ Network-bound | ☁️ Network-bound (meetings) | ⚠️ Cloud or 1–3 GB local | ❌ 1–3 GB Whisper weights |
| **Direct Cursor Dictation** | ✅ Any app + clipboard copy | ✅ Yes | ❌ Meeting notes only | ✅ Yes | ⚠️ Often clipboard-only |
| **Smart Cleanup & Self-Correction** | ✅ Qwen 2.5 + **Optional Gemma 4** | ✅ Cloud cleanup | ✅ Meeting summaries | ✅ Cloud / Paid tier | ❌ Usually raw transcript |
| **Indian Languages + Hinglish** | ✅ **13 Indian langs** (~30 MB packs) | ✅ Strong (cloud) | ❌ English-focused | ⚠️ Limited | ⚠️ Large multilingual models |
| **macOS + Linux (Ubuntu `.deb` & Fedora `.rpm`)** | ✅ **All three (`.dmg`, `.deb`, `.rpm`)** | ⚠️ macOS / Windows | ❌ macOS / iOS only | ❌ macOS / Windows / iOS | ⚠️ Mostly CLI or single-OS |
| **Security & Transparency** | ✅ Open source, `SECURITY.md`, `PRIVACY.md`, CodeQL, `pip-audit`, 77 security tests, Sigstore provenance, CycloneDX SBOM, SHA-256 releases | ❌ Closed source | ❌ Closed source | ❌ Closed source | ⚠️ Rarely security-hardened |

---

## Benchmarks (Apple M5, 16 GB)

### 1. Voice Engine: Telegram TinyASR vs. Qwen3-ASR

| Metric (5 real-world clips, Apple M5) | Telegram TinyASR (`en-es-it-pt`) | Qwen3-ASR (`0.6B-8bit`) |
| :--- | ---: | ---: |
| **Voice Model Download Size** | **30.7 MB** | 1,010 MB |
| **Model Load Time** | **0.185 s** | 1.447 s |
| **Average Warm STT Latency** | **60.0 ms** | 235.3 ms |
| **End-to-End (STT + Qwen 2.5 Cleanup)** | **374.5 ms** | 540.9 ms |
| **Voice Engine Memory (RSS)** | **179 MB** | 437 MB |
| **Cloud Data Sent** | **0 bytes** | 0 bytes |

### 2. Writing Cleanup Engine: TinyASR-Only vs. Standard (Qwen 2.5) vs. Optional Gemma 4 E2B

Evaluated across a 12-case dictation benchmark (heavy fillers, mid-sentence self-corrections, smart bullet lists, negative list checks, dictated questions that must never be answered, run-on grammar, CLI dictation, and Indian English/Hinglish):

| Engine Tier | License | Fillers & Self-Correction | Smart Lists & Formatting | Anti-Chatbot Faithfulness | **Overall Score** | Avg Latency | Peak RAM |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| **TinyASR Only** *(No LLM)* | Apache 2.0 | 1.75 / 10 | 2.67 / 10 | 8.50 / 10 | 3.33 / 10 | **72 ms*** | **0.23 GB*** |
| **Standard: Qwen 2.5 1.5B** *(Default)* | Apache 2.0 | 5.25 / 10 | 8.00 / 10 | **10.00 / 10** | 7.33 / 10 | **436 ms** | **1.45 GB** |
| **Enhanced: Gemma 4 E2B** *(Optional Add-On)* | Apache 2.0 | **7.50 / 10** | **8.83 / 10** | 9.50 / 10 | **8.50 / 10** | 503 ms | 3.09 GB |

*\*TinyASR-Only measures raw CPU audio-to-text with 0 ms LLM overhead and 0 MB GPU memory. Standard & Enhanced measure the on-device MLX 4-bit cleanup stage added on top of TinyASR.*

![Rill Obsidian Dynamic Island HUD](assets/hud-pill.jpg)

---

## Install

### macOS (14+ · Apple Silicon)

1. Download **`Rill-0.9.0-AppleSilicon.dmg`** (and optional `SHA256SUMS.txt`) from the **[Latest Release](https://github.com/gojo-limitless/rill/releases/latest)**.
2. Open the `.dmg` and drag **Rill** into **Applications** *(to upgrade, replace the existing app — Rill automatically syncs updated AI packages on launch)*.
3. Open **Rill** from Applications.
   > **macOS "Cannot Verify" Warning (Normal for Unsigned Open-Source Apps):**
   > Because Rill is free and open-source (without a paid $99/yr Apple Developer ID yet), macOS Gatekeeper may warn on first launch. To open it once:
   > - **No Terminal:** Click **Done** on the popup → open **System Settings → Privacy & Security** → scroll to the bottom → click **"Open Anyway"** next to *"Rill was blocked"*.
   > - **Or 1-line Terminal fix:** `xattr -cr /Applications/Rill.app`
4. Follow the built-in **4-step Setup Walkthrough**:
   - **Automatic Local AI Setup** — Rill automatically sets up its local runtime and downloads the lightweight voice & writing models (no Terminal or Homebrew required).
   - **One-Click Permissions** — Grant Microphone & Accessibility right from the walkthrough.
   - **Interactive Try-It Box** — Test your first dictation on the spot and you're ready!

*(You can reopen the walkthrough anytime via the **`?`** icon in Rill's menu bar popover.)*

### Linux — Ubuntu (20.04 LTS / 22.04 LTS / 24.04 LTS+)

1. Download **`rill_0.9.0_amd64.deb`** from the **[Latest Release](https://github.com/gojo-limitless/rill/releases/latest)**.
2. **Install or Upgrade** with one command (automatically pulls GTK3, PipeWire/PulseAudio, `xclip`, and `xdotool`):
   ```bash
   sudo apt install ./rill_0.9.0_amd64.deb
   ```
   *(On Wayland, also install `sudo apt install wl-clipboard wtype` or `ydotool` for Wayland pasting.)*
3. Launch **Rill** from your Ubuntu App Launcher (or run `rill`). On first run (or after an upgrade), Rill automatically syncs its isolated Python 3.12 runtime and downloads Telegram TinyASR (~30 MB) + Qwen 2.5 1.5B GGUF (~1 GB).
4. Dictate anywhere using **Hold Right `Alt`** (X11), **`Alt + Space`** (X11), or **`Ctrl + Alt + Space`** (GNOME Wayland — auto-registered!).

### Linux — Fedora (39 / 40 / 41 / 42 / 45+ · GNOME Wayland & X11)

1. Download **`rill-0.9.0-1.noarch.rpm`** from the **[Latest Release](https://github.com/gojo-limitless/rill/releases/latest)**.
2. **First-time Install**:
   ```bash
   sudo dnf install ./rill-0.9.0-1.noarch.rpm
   ```
3. **Upgrade** from an earlier RPM:
   ```bash
   pkill -f rill_linux.py || true
   sudo dnf upgrade ./rill-0.9.0-1.noarch.rpm
   ```
4. Launch **Rill** from your Fedora App Launcher (or run `nohup rill >/tmp/rill-ui.log 2>&1 &`).
   - On GNOME Wayland, Rill automatically registers **`Ctrl + Alt + Space`** → `/usr/bin/rill --toggle` so dictation works across every Wayland app.
   - *(Optional)* For hands-free auto-paste on GNOME Mutter Wayland (instead of pressing `Ctrl+V` after copy), enable `ydotool`:
     ```bash
     sudo dnf install ydotool && sudo systemctl enable --now ydotool
     ```
5. **Uninstall (Fedora)**:
   ```bash
   sudo dnf remove rill
   rm -rf ~/.local/share/rill ~/.local/state/rill
   ```

### Build from Source (macOS / Linux Developers)

```bash
git clone https://github.com/gojo-limitless/rill.git
cd rill

# 1. Install local engine dependencies
cd backend && uv sync --python 3.12 && cd ..

# 2. Build Rill.app (or ./build_dmg.sh to package a .dmg)
./build_app.sh

# 3. Launch
open Rill.app
```

---

## Features

- **Push-to-Talk & Hands-Free Toggle**: Hold **Right Option (`⌥`)** to dictate, or tap **`⌥ + Space`** to start/stop (`Esc` cancels).
- **Direct Paste to Cursor + Clipboard Copy**: Inserts polished text straight where your cursor is while keeping a copy in your clipboard (toggleable).
- **Obsidian Dynamic Island HUD**: Sleek matte-black floating capsule with diffused emerald/violet ambient under-glow, live 11-bar equalizer, and zero focus stealing.
- **English + 13 Indian Languages (~30 MB Packs)**: Powered 100% by **Telegram TinyASR** — switch seamlessly from the menu bar between:
  - **English** (`en-es-it-pt`, 30.7 MB)
  - **Hindi / Marathi / Urdu** (`hi-mr-ur`, 30.4 MB — auto-detects within pack)
  - **Hindi → English** & **Hinglish (Roman)**
  - **Tamil / Telugu / Kannada / Malayalam** (`ta-te-kn-ml`, 37.0 MB — auto-detects within pack)
  - **Gujarati / Bengali / Punjabi / Odia / Assamese** (`gu-bn-pa-si-or-as`, 36.5 MB — auto-detects within pack)
- **Smart Auto-Formatting + Optional Gemma 4 Add-On**: Uses lightweight **Qwen 2.5 1.5B** by default to clean grammar and format enumerated speech (*"three points..."*, *"first..., second..., third..."*) into clean bullets without answering dictated questions — plus an optional **Enhanced (Gemma 4 E2B)** toggle in the menu bar that you can download, disable, or delete from disk anytime.
- **Smart Tone (App-Aware)**: Silently adapts punctuation and tone to the app you're typing in — casual in **Slack / Messages / WhatsApp**, structured in **Mail**, and symbol-preserving in **Cursor / VS Code / Terminal**.
- **Select-Text + Speak-to-Edit**: Highlight any text in any app, hold **Right `⌥`**, and speak an edit instruction (*"make this shorter"*, *"more polite"*, *"turn into bullets"*) to rewrite it in-place on-device.
- **Dictionary & Voice Snippets**: Teach Rill names, brands, or technical terms, and set up instant spoken shortcuts (*"my calendly"* → link, *"pr checklist"* → template).
- **Scrollable History + Zero-CLI Controls**: Scroll through your last 25 dictations, copy or clear in one click, reset Accessibility without Terminal (`↺`), reopen the Setup Guide (`?`), or inspect technical logs (`▤`).

![Rill Menu Bar Popover](assets/menubar-popover.jpg)

---

## Shortcuts

| Shortcut | Action |
| :--- | :--- |
| **Hold Right `⌥`** | Push-to-talk (release to transcribe, clean, and paste) |
| **`⌥ + Space`** | Toggle start / stop recording |
| **`Esc`** | Cancel an active toggle recording |

---

## Under the Hood

- **Voice Recognition**: **Telegram TinyASR** (Apache 2.0, ~30–37 MB SHA-256-verified packs, ~100 MB RAM, ~60 ms on Apple Silicon)
- **Grammar, Filler & List Cleanup**:
  - **Standard (Default)**: `Qwen 2.5 1.5B` (Apache 2.0) — via [MLX](https://github.com/ml-explore/mlx) (4-bit) on Apple Silicon macOS and `llama.cpp` (GGUF Q4_K_M) on Linux (~1.45 GB RAM)
  - **Enhanced (Optional Add-On)**: `Google Gemma 4 E2B` (Apache 2.0) — on-demand download from the menu bar, toggleable back to Standard or deletable from disk in one click (~3.1 GB RAM)
  - Both run with a deterministic lexical fidelity guard so dictated questions are never answered.
- **Privacy**: 100% on-device — 0 bytes sent to external servers.

```text
rill/
├── app/                 # Native macOS Swift / SwiftUI menu-bar app
├── linux/               # Native Ubuntu GTK3 tray client + .deb packager
├── backend/             # Shared FastAPI engine (TinyASR + MLX / llama.cpp Qwen 2.5)
├── build_app.sh         # Builds & packages Rill.app (with AppIcon.icns)
├── build_dmg.sh         # Packages Rill-<version>-AppleSilicon.dmg + SHA256SUMS.txt
└── assets/              # App logo, demo video & UI previews
```

---

## Security & Privacy

- **100% On-Device**: Zero audio or text is ever sent to cloud APIs. See [PRIVACY.md](PRIVACY.md) for our permission audit map and 1-line `lsof` / `ss` commands to verify zero external network activity yourself.
- **Hardened Local Engine**: Ephemeral localhost port, per-session 256-bit Bearer token, DNS-rebinding & CSRF protection, parent-PID watchdog, password-field exclusion, and private `0600` logs.
- **Continuous Audits**: Automated **CodeQL**, **Ruff security linting**, **Dependabot**, **`pip-audit` CVE scanning** against `backend/uv.lock`, and **77 unit & security regression tests** run in GitHub Actions on every push.
- **Verifiable Releases & Supply Chain**: Every release ships with **SHA-256 checksums** (`SHA256SUMS*.txt`), a **CycloneDX 1.5 SBOM** (`rill-sbom.cdx.json`), and **Sigstore build provenance** (`gh attestation verify`). See [SECURITY.md](SECURITY.md) for our threat model and responsible disclosure policy.
- **Open & Transparent Development**: Built with AI-assisted engineering (Gemini Neon / Carbon) and verified by deterministic, publicly auditable CI checks (77 automated tests, CodeQL, Ruff, `pip-audit`, and Sigstore provenance) on every commit.

---

## License

[MIT](LICENSE)
