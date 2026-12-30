<p align="left">
  <img src="assets/rill-logo.png" width="72" height="72" alt="Rill logo" />
</p>

# Rill

[![Tests & Security CI](https://github.com/gojo-limitless/rill/actions/workflows/ci.yml/badge.svg)](https://github.com/gojo-limitless/rill/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-4CEB8F.svg)](LICENSE)

**Fast, private voice dictation for Mac — speak naturally, clean up automatically, and paste anywhere on-device.**

Hold a key, speak naturally, release — Rill transcribes your voice, removes filler words, fixes punctuation and grammar, formats lists automatically, and pastes straight into your active app in a fraction of a second. 100% on-device with zero subscriptions and zero cloud uploads.

![Rill 5-Second Demo](assets/rill-demo.gif)

![Rill Floating Dictation HUD](assets/hud-pill.jpg)

---

## Install (macOS 14+ · Apple Silicon)

### Option 1: Download DMG (Recommended — Zero CLI)

1. Download **`Rill-0.5.1-AppleSilicon.dmg`** (and optional `SHA256SUMS.txt`) from the **[Latest Release](https://github.com/gojo-limitless/rill/releases/latest)**.
2. Open the `.dmg` and drag **Rill** into **Applications**.
3. Open **Rill** from Applications.
   > **macOS "Cannot Verify" Warning (Normal for Unsigned Open-Source Apps):**
   > Because Rill is free and open-source (without a paid $99/yr Apple Developer ID yet), macOS Gatekeeper may warn on first launch. To open it once:
   > - **No Terminal:** Click **Done** on the popup → open **System Settings → Privacy & Security** → scroll to the bottom → click **"Open Anyway"** next to *"Rill was blocked"*.
   > - **Or 1-line Terminal fix:** `xattr -cr /Applications/Rill.app`
4. Follow the built-in **4-step Setup Walkthrough**:
   - **Automatic Local AI Setup** — Rill automatically sets up its local runtime and downloads the voice & writing models (~910 MB once, no Terminal or Homebrew required).
   - **One-Click Permissions** — Grant Microphone & Accessibility right from the walkthrough.
   - **Interactive Try-It Box** — Test your first dictation on the spot and you're ready!

*(You can reopen the walkthrough anytime via the **`?`** icon in Rill's menu bar popover.)*

### Option 2: Build from Source (CLI / Developers)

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
- **Frosted-Glass Floating HUD**: Native macOS vibrancy pill with a live voice equalizer, purple **Edit Selection** state, and a clean **Pasted** confirmation that never steals focus.
- **Zero-Footprint English, Hindi & Hinglish + Optional Multi-Indic Toggle**: Speak in English, Hindi, or mixed Hinglish right out of the box — plus toggle **"All Indian languages (Tamil, Telugu, Bengali…)"** in the menu bar to download `whisper-large-v3-turbo` on-demand for 10+ regional Indian languages.
- **Smart Auto-Formatting**: Automatically formats enumerated speech (*"three things I need to do..."*, *"first..., second..., third..."*) into clean bullet points while keeping everyday sentences as plain text.
- **Smart Tone (App-Aware)**: Silently adapts punctuation and tone to the app you're typing in — casual in **Slack / Messages / WhatsApp**, structured in **Mail**, and symbol-preserving in **Cursor / VS Code / Terminal**.
- **Select-Text + Speak-to-Edit**: Highlight any text in any app, hold **Right `⌥`**, and speak an edit instruction (*"make this shorter"*, *"more polite"*, *"turn into bullets"*) to rewrite it in-place on-device.
- **Dictionary & Voice Snippets**: Teach Rill names, brands, or technical terms, and set up instant spoken shortcuts (*"my calendly"* → link, *"pr checklist"* → template).
- **Clean Menu Bar UI + On-Demand Logs**: Non-technical popover with recent dictations and a tiny logs icon tucked into the footer.

![Rill Menu Bar Popover](assets/menubar-popover.jpg)

---

## Shortcuts

| Shortcut | Action |
| :--- | :--- |
| **Hold Right `⌥`** | Push-to-talk (release to transcribe, clean, and paste) |
| **`⌥ + Space`** | Toggle start / stop recording |
| **`Esc`** | Cancel an active toggle recording |

### macOS Permissions
Rill requests two macOS permissions:
1. **Microphone** — to listen to your voice locally.
2. **Accessibility** — to detect global shortcuts, read highlighted text for Speak-to-Edit, and paste (`Cmd+V`) at your cursor.

---

## Under the Hood

Rill runs two open-source models natively on Apple Silicon unified memory via [MLX](https://github.com/ml-explore/mlx), paired with a lightweight native Swift / SwiftUI macOS app:
- **Voice Recognition (Default)**: **Telegram TinyASR** (`en-es-it-pt`, ~32 MB download, ~100 MB RAM, ~60 ms on Apple Silicon — Apache 2.0)
- **Optional Multi-Indic Engine**: `mlx-community/whisper-large-v3-turbo` via `mlx-audio` (on-demand toggle for Hindi, Tamil, Telugu, Bengali, Marathi, Gujarati, Kannada, Malayalam, Punjabi, Urdu + English)
- **Grammar, Filler & List Cleanup**: `mlx-community/Qwen2.5-1.5B-Instruct-4bit` via MLX
- **Privacy**: 100% on-device — 0 bytes sent to external servers.

```text
rill/
├── app/                 # Native macOS Swift / SwiftUI menu-bar app
├── backend/             # Local FastAPI engine (Telegram TinyASR + MLX Qwen 2.5)
├── build_app.sh         # Builds & packages Rill.app (with AppIcon.icns)
├── build_dmg.sh         # Packages Rill-<version>-AppleSilicon.dmg
└── assets/              # App logo & UI previews
```

---

## Roadmap

- [x] Native macOS menu-bar app + frosted-glass floating HUD
- [x] One-click `.dmg` installer package
- [x] Smart auto-bullets, Smart Tone, Speak-to-Edit, Dictionary & Voice Snippets
- [x] Multilingual voice recognition (Qwen3-ASR 0.6B — 30+ languages)
- [ ] Homebrew Cask formula (`brew install --cask rill`)
- [ ] Windows & iOS companion clients

---

## Security & Privacy

- **100% On-Device**: Zero audio or text is ever sent to cloud APIs.
- **Hardened Local Engine**: Ephemeral localhost port, per-session 256-bit Bearer token, DNS-rebinding & CSRF protection, password-field exclusion, and private `0600` logs (`~/Library/Logs/Rill/backend.log`).
- **Continuous Audits**: Automated **CodeQL (Python & Swift)**, **Ruff security linting**, **Dependabot**, and **58 unit/security regression tests** run in GitHub Actions.
- **Verifiable Releases**: Every `.dmg` ships with `SHA256SUMS.txt` (`shasum -a 256 -c SHA256SUMS.txt`). See [SECURITY.md](SECURITY.md) for responsible disclosure.

---

## License

[MIT](LICENSE)
