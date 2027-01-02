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

Rill is designed from the ground up to keep your voice and text strictly on your device across **macOS (Apple Silicon)**, **Ubuntu**, and **Fedora**:

- **100% On-Device Inference**: Speech recognition (**Telegram TinyASR**, ~30–37 MB SHA-256-verified packs) and text cleanup (**Qwen 2.5 1.5B**, optional **Gemma 4 E2B** add-on, or zero-LLM **Ultra-Light** mode) run locally via Apple Silicon MLX or `llama.cpp`. Zero audio or transcript bytes are sent to external APIs. See [PRIVACY.md](PRIVACY.md) for our permission audit map and 1-line network verification commands.
- **Authenticated Ephemeral Local API**: The native app binds `backend/server.py` to `127.0.0.1` on an ephemeral port using a 256-bit per-session random Bearer token (`SecRandomCopyBytes` / `secrets.token_urlsafe`), validates `Host` headers (DNS rebinding defense), rejects all requests with an `Origin` header (browser CSRF defense), and runs a parent-PID watchdog so the engine exits cleanly if the UI terminates.
- **Strict Input & Resource Limits**: Audio uploads are streamed with a 25 MB cap and verified for `RIFF`/`WAVE` headers; LLM generation is capped; untrusted dictation text is isolated inside XML data tags; and a deterministic lexical fidelity guard prevents prompt-injection or chatbot-style answers.
- **Password & Secure Field Protection**: Speak-to-Edit explicitly refuses to read `AXSecureTextField` elements or selections inside password managers (1Password, Bitwarden, Keychain, KeePass, Dashlane, LastPass, Proton Pass).
- **Private Logs & Audio Hygiene**: Engine logs are written to `~/Library/Logs/Rill/backend.log` on macOS and `~/.local/state/rill/backend.log` on Linux (`0700` directory, `0600` file, `O_NOFOLLOW`) and never include your dictated text. Temporary `.wav` recordings are deleted immediately after transcription and purged on app launch/exit.
- **SHA-256 Verified Auto-Updates**: Built-in one-click updates on macOS, Ubuntu, and Fedora download `SHA256SUMS` from GitHub Releases and verify the installer hash cryptographically before mounting or installing.

---

## Supply Chain, Build Provenance & Development Transparency

Rill is developed with **human-led architecture and AI-assisted implementation (Gemini Neon / Carbon)**, gated by deterministic, publicly auditable verification on every commit and release:

- **77 Automated Unit & Security Regression Tests**: Run in GitHub Actions on every push and pull request (`backend/tests/`), covering auth tokens, DNS rebinding, CSRF rejection, WAV size/header validation, prompt-injection isolation, and cleanup faithfulness.
- **Static & Dependency Analysis**: Automated **GitHub CodeQL**, **Ruff security linting (`S` rules)**, **Dependabot** alerts/PRs, and **`pip-audit` CVE scanning** against the full locked dependency set in `backend/uv.lock`.
- **CycloneDX 1.5 SBOM**: Every release ships with `rill-sbom.cdx.json` listing every pinned Python dependency and its SHA-256 hash.
- **Cryptographic Build Provenance (Sigstore)**: CI-built Linux packages (`.deb`, `.rpm`) and the release SBOM are signed via `actions/attest-build-provenance` so anyone can verify they were built directly from this repository's source commit.

---

## Verifying Releases

Every GitHub Release includes SHA-256 checksums (`SHA256SUMS.txt`, `SHA256SUMS-linux.txt`, `SHA256SUMS-fedora.txt`), a CycloneDX SBOM (`rill-sbom.cdx.json`), and Sigstore provenance attestations:

```bash
# Verify SHA-256 checksums
shasum -a 256 -c SHA256SUMS.txt
sha256sum -c SHA256SUMS-linux.txt
sha256sum -c SHA256SUMS-fedora.txt

# Verify Sigstore build provenance (requires GitHub CLI)
gh attestation verify rill_0.9.2_amd64.deb --repo gojo-limitless/rill
gh attestation verify rill-0.9.2-1.noarch.rpm --repo gojo-limitless/rill
```
