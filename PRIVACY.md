# Privacy Policy & Self-Verification Guide

**Short version:** Rill processes your voice and text **100% on your device**. Zero audio, zero transcripts, zero analytics, and zero crash reports ever leave your computer.

---

## 1. What Never Leaves Your Device

- **Voice recordings**: Captured locally in temporary WAV files and deleted immediately after transcription (and purged on app launch/exit).
- **Dictated text & history**: Stored only in your local user preferences / state directory and never transmitted over the network.
- **Custom Dictionary & Snippets**: Stored strictly locally on your machine.
- **Usage telemetry / analytics / accounts**: None. Rill has no login, no account system, no Sentry/Mixpanel/Google Analytics, and no background phone-home telemetry.

---

## 2. The Only Network Connections Rill Ever Makes

When you are dictating, Rill makes **zero** external network requests. You can turn Wi-Fi completely off and dictate offline indefinitely.

The only times Rill touches the network are explicit, user-triggered actions:

1. **First-Time or On-Demand Model Downloads**:
   - **Telegram TinyASR** language packs (~30–37 MB, SHA-256 verified)
   - **Qwen 2.5 1.5B** (Standard cleanup) or optional **Gemma 4 E2B** (Enhanced add-on) from Hugging Face Hub (`huggingface.co`)
   - Once downloaded, models are cached locally and never re-fetched unless you explicitly click **Re-download** in Settings.
2. **Optional Update Checks (Settings → Updates / `rill --check-update`)**:
   - Queries the public GitHub Releases API (`https://api.github.com/repos/gojo-limitless/rill/releases/latest`) to compare version numbers.
   - If you click **Download & Install**, Rill downloads the release package and verifies its **SHA-256 checksum** against `SHA256SUMS` before installing.

---

## 3. Permission Audit Map (Exact Source Files)

Because a dictation app needs Microphone and Keyboard/Accessibility permissions, every line of code that touches sensitive OS APIs is small, isolated, and open for inspection:

| Permission / Capability | Why Rill Needs It | Exact File(s) to Audit |
| :--- | :--- | :--- |
| **Microphone** | Records audio **only** while you hold Push-to-Talk or while Toggle mode is active. | macOS: [`app/Sources/Rill/AudioRecorder.swift`](app/Sources/Rill/AudioRecorder.swift)<br>Linux: [`linux/rill_linux.py`](linux/rill_linux.py) (`pw-record` / `arecord`) |
| **Global Hotkeys** | Listens for your push-to-talk / toggle key (`Right ⌥`, `⌥+Space`, `Esc` on macOS; `Ctrl+Alt+Space` via GNOME/X11 on Linux). Does **not** log or store keystrokes. | macOS: [`app/Sources/Rill/HotkeyManager.swift`](app/Sources/Rill/HotkeyManager.swift)<br>Linux: [`linux/rill_linux.py`](linux/rill_linux.py) |
| **Accessibility / Auto-Paste** | Pastes cleaned text at your cursor (`⌘V` / `Ctrl+V`) and reads highlighted text *only* for Speak-to-Edit. Explicitly skips password fields (`AXSecureTextField`) and password managers (1Password, Bitwarden, Keychain, KeePass, Dashlane, LastPass, Proton Pass). | macOS: [`app/Sources/Rill/PasteManager.swift`](app/Sources/Rill/PasteManager.swift)<br>Linux: [`linux/rill_linux.py`](linux/rill_linux.py) |
| **Local AI Engine** | Runs FastAPI on `127.0.0.1` (loopback only) with a per-session 256-bit Bearer token. | [`backend/server.py`](backend/server.py)<br>[`app/Sources/Rill/BackendManager.swift`](app/Sources/Rill/BackendManager.swift) |
| **One-Click Updater** | Checks GitHub Releases and verifies SHA-256 before swapping binaries. | macOS: [`app/Sources/Rill/UpdateChecker.swift`](app/Sources/Rill/UpdateChecker.swift)<br>Linux: [`linux/rill_linux.py`](linux/rill_linux.py) |

---

## 4. Verify Zero Network Yourself

Don't take our word for it — verify Rill's network and build integrity directly on your machine:

### Check live sockets while dictating (macOS)

```bash
lsof -i -P -n | grep -E "Rill|server\.py"
```

Expected result: **only** a local loopback socket on `127.0.0.1:<ephemeral-port>` — zero external IPs.

### Check live sockets while dictating (Linux)

```bash
ss -tunap | grep -E "rill|server\.py"
```

Expected result: **only** `127.0.0.1:<ephemeral-port>`.

### Verify Release Checksums & Cryptographic Build Provenance

Every release includes `SHA256SUMS` files, a **CycloneDX 1.5 SBOM** (`rill-sbom.cdx.json`), and **Sigstore build provenance attestations** for CI-built Linux packages:

```bash
# Verify SHA-256 checksum (macOS / Linux)
shasum -a 256 -c SHA256SUMS.txt

# Verify GitHub Sigstore build provenance (Ubuntu .deb / Fedora .rpm / SBOM)
gh attestation verify rill_0.9.0_amd64.deb --repo gojo-limitless/rill
gh attestation verify rill-0.9.0-1.noarch.rpm --repo gojo-limitless/rill
```

---

## 5. Questions or Security Reports

See [SECURITY.md](SECURITY.md) for our threat model, automated security checks, and private vulnerability reporting instructions.
