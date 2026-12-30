<p align="left">
  <img src="assets/rill-logo.png" width="72" height="72" alt="Rill logo" />
</p>

# Rill

**Sub-second, 100% local voice-to-cursor dictation for Apple Silicon — powered by MLX (NVIDIA Parakeet + Qwen).**

Hold a key, speak naturally, release — Rill transcribes your speech, removes filler words, fixes grammar and punctuation, formats lists automatically, and pastes directly at your cursor in **~250–350 ms**. Zero subscriptions, zero telemetry, zero cloud APIs.

![Rill Floating Dictation HUD](assets/hud-pill.jpg)

---

## Why Rill?

Most dictation apps either charge $12–$19/mo and send your audio (and screen) to cloud servers, or wrap slow local models without real grammar cleanup. **Rill** runs **NVIDIA Parakeet TDT 0.6B** + **Qwen 2.5 1.5B (4-bit)** natively on Apple Silicon unified memory via [MLX](https://github.com/ml-explore/mlx), paired with a lightweight native macOS SwiftUI app.

| Metric (Apple M5, 16 GB) | Latency |
| :--- | :--- |
| Speech-to-Text (`parakeet-tdt-0.6b-v2`) | **~105 – 175 ms** |
| Grammar, Filler & List Cleanup (`Qwen2.5-1.5B-Instruct-4bit`) | **~120 – 180 ms** |
| **Total end-to-end (release key → pasted at cursor)** | **~230 – 355 ms** |
| Cloud data transmitted | **0 bytes** |

---

## Features

- **Push-to-Talk & Hands-Free Toggle**: Hold **Right Option (`⌥`)** to dictate, or tap **`⌥ + Space`** to start/stop (`Esc` cancels).
- **Direct Paste to Cursor + Clipboard Copy**: Inserts cleaned text straight into whatever app is focused while keeping a copy in your clipboard (toggleable).
- **Frosted-Glass Floating HUD Pill**: Real macOS vibrancy (`NSVisualEffectView`), glowing coral mic orb, 11-bar live equalizer waveform, and a crisp `Pasted · 240ms` confirmation that never steals focus.
- **Smart Auto-Formatting**: Automatically formats enumerated speech (*"three things I need to do..."*, *"first..., second..., third..."*) into clean markdown bullet points while keeping normal sentences as plain text.
- **Automatic App-Aware Tone**: Detects the frontmost app (`NSWorkspace`) and adapts cleanup automatically — casual in **Slack / Messages / Discord**, structured in **Mail / Superhuman**, and symbol/camelCase-preserving in **Cursor / VS Code / Terminal**.
- **Select-Text + Speak-to-Edit**: Highlight any text in any app, hold **Right `⌥`**, and speak an instruction (*"make this shorter"*, *"more polite"*, *"turn into bullets"*) to rewrite it in-place — 100% offline.
- **Custom Vocabulary & Voice Snippets**: Teach Rill names, technical terms (`kubectl`, `mlx-lm`, `Sarvam`), and instant spoken expansions (*"my calendly"* → link, *"pr checklist"* → template).
- **Recent History & Live Speed Stats**: View recent dictations, per-stage latencies, and word counts right from the menu bar popover.

![Rill Menu Bar Popover](assets/menubar-popover.jpg)

---

## Quick Start (macOS 14+ / Apple Silicon)

### Prerequisites
- Apple Silicon Mac (M1 / M2 / M3 / M4 / M5) running macOS 14+
- [`uv`](https://docs.astral.sh/uv/) and `ffmpeg` (`brew install uv ffmpeg`)
- Xcode Command Line Tools (`xcode-select --install`)

### Install & Run

```bash
git clone https://github.com/gojo-limitless/rill.git
cd rill

# 1. Install local MLX backend dependencies
cd backend && uv sync --python 3.11 && cd ..

# 2. Build the native macOS app bundle
./build_app.sh

# 3. Launch Rill
open Rill.app
```

On first launch, Rill downloads `mlx-community/parakeet-tdt-0.6b-v2` and `mlx-community/Qwen2.5-1.5B-Instruct-4bit` into your local Hugging Face cache (`~/.cache/huggingface`). Every launch after that loads in a few seconds and runs completely offline.

### macOS Permissions
Rill needs two macOS permissions:
1. **Microphone** — to capture your voice locally.
2. **Accessibility** — to listen for global hotkeys, detect highlighted text for Speak-to-Edit, and paste (`Cmd+V`) at your cursor.

> **Tip:** If you rebuild `Rill.app` locally and Accessibility appears enabled but won't paste, click **"Reset & Re-request Accessibility"** in Rill's menu bar popover (or run `tccutil reset Accessibility com.local.rill`) and drag `Rill.app` into **System Settings → Privacy & Security → Accessibility**.

---

## Shortcuts

| Shortcut | Action |
| :--- | :--- |
| **Hold Right `⌥`** | Push-to-talk (release to transcribe, clean, and paste) |
| **`⌥ + Space`** | Toggle start / stop recording |
| **`Esc`** | Cancel an active toggle recording |

---

## Architecture

```text
rill/
├── app/                     # Native macOS Swift / SwiftUI menu-bar app
│   ├── Package.swift
│   └── Sources/Rill/
│       ├── RillApp.swift          # App lifecycle, dictation flow & quick actions
│       ├── HotkeyManager.swift    # Global push-to-talk & toggle hotkeys
│       ├── AudioRecorder.swift    # AVAudioEngine 16kHz mono PCM capture + silence guard
│       ├── OverlayPanel.swift     # Non-activating floating HUD pill + action chips
│       ├── PasteManager.swift     # AXSelectedText reader + reliable Cmd+V / Cmd+Z
│       ├── MenuBarPopoverView.swift
│       ├── SnippetsAndVocabView.swift
│       ├── BackendManager.swift   # Local MLX server lifecycle & HTTP client
│       └── AppState.swift
├── backend/                 # Local MLX inference server (127.0.0.1:8765)
│   ├── pyproject.toml
│   └── server.py            # FastAPI + single-thread MLX worker (Parakeet + Qwen)
├── build_app.sh             # Builds & packages Rill.app
└── assets/                  # UI previews
```

### Configuration (Environment Variables)
- `RILL_STT_MODEL` (default: `mlx-community/parakeet-tdt-0.6b-v2`)
- `RILL_LLM_MODEL` (default: `mlx-community/Qwen2.5-1.5B-Instruct-4bit`)
- `RILL_PORT` (default: `8765`)

---

## Roadmap

- [x] Native macOS menu-bar app + floating HUD pill
- [x] Sub-second local MLX Parakeet + Qwen cleanup pipeline
- [x] Smart auto-bullets, App-Aware Tone, Speak-to-Edit, Custom Dictionary & Snippets
- [ ] Multilingual model switcher (Whisper Large v3 Turbo for Indian English / Hinglish / 99+ languages)
- [ ] Homebrew Cask formula (`brew install --cask rill`)
- [ ] Windows & iOS companion clients

---

## License

[MIT](LICENSE)
