# Security Policy

## Reporting a Vulnerability

If you discover a security vulnerability in **Rill**, please **do not** open a public GitHub issue.

Instead, report it privately using **GitHub Private Vulnerability Reporting**:
1. Go to the [Security Advisories](https://github.com/gojo-limitless/rill/security/advisories) tab.
2. Click **"Report a vulnerability"**.
3. Include steps to reproduce, affected version, and potential impact.

We aim to acknowledge reports within **72 hours** and provide a fix or mitigation plan as quickly as possible.

---

## Security & Privacy Architecture

Rill is designed from the ground up to keep your voice and text strictly on your Mac:

- **100% On-Device Inference**: Speech recognition (`Qwen3-ASR 0.6B` / optional `whisper-large-v3-turbo`) and text cleanup (`Qwen 2.5 1.5B`) run locally via Apple Silicon MLX. Zero audio or transcript bytes are sent to external APIs.
- **Authenticated Ephemeral Local API**: The Swift app binds the local engine to `127.0.0.1` on an ephemeral port using a 256-bit per-session random Bearer token (`SecRandomCopyBytes`), validates `Host` headers (DNS rebinding defense), and rejects all requests with an `Origin` header (browser CSRF defense).
- **Strict Input & Resource Limits**: Audio uploads are streamed with a 25 MB cap and verified for `RIFF`/`WAVE` headers; LLM generation is capped and untrusted text is isolated inside XML data tags.
- **Password & Secure Field Protection**: Speak-to-Edit explicitly refuses to read `AXSecureTextField` elements or selections inside password managers (1Password, Bitwarden, Keychain, KeePass, Dashlane, LastPass, Proton Pass).
- **Private Logs & Audio Hygiene**: Engine logs are written to `~/Library/Logs/Rill/backend.log` (`0700` directory, `0600` file, `O_NOFOLLOW`) and never include your dictated text when copied. Temporary `.wav` recordings are deleted immediately after transcription and purged on app launch/exit.

---

## Verifying Releases

Every GitHub Release includes a `SHA256SUMS.txt` file so you can verify your `.dmg` download before installing:

```bash
shasum -a 256 -c SHA256SUMS.txt
```
