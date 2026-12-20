# I2P-pub

Build [i2pd](https://github.com/PurpleI2P/i2pd) (the C++ I2P router) for 64-bit Windows from its signed source tag, sign the result yourself, and verify it. The build runs in WSL Ubuntu; the OpenPGP signature is made with Gpg4win (Kleopatra) on Windows.

Why: Windows Defender flags the official i2pd 3.0.0 installer as `Trojan:Win32/Kepavll!rfn`. The review in [docs/REVIEW.md](docs/REVIEW.md) found the source, the installer and its binary clean, so the detection is a false positive. A build from the signed tag, with every input verified, removes the need to trust the official binary at all.

## Contents

| Path | What it is |
|---|---|
| [PROMPT.md](PROMPT.md) | Prompt for Claude Code in WSL: builds, stages in a Windows folder, has you sign, verifies, reports. |
| [scripts/build-i2pd-win64.sh](scripts/build-i2pd-win64.sh) | Cross-compiles i2pd 3.0.0 with MinGW-w64. Checks the i2pd tag signature, the OpenSSL release signature and the Boost checksum against pinned values. |
| [scripts/sign-i2pd.sh](scripts/sign-i2pd.sh) | Authenticode (self-signed certificate, osslsigncode) then a detached OpenPGP signature through Gpg4win's `gpg.exe`. Checks everything before it touches the exe. |
| [docs/GPG4WIN.md](docs/GPG4WIN.md) | Gpg4win setup: install, put only the signing subkey into Kleopatra, verify, troubleshoot. |
| [docs/REVIEW.md](docs/REVIEW.md) | Review of the i2pd 3.0.0 source, the official installer and its 64-bit binary. |
| [docs/TESTING.md](docs/TESTING.md) | What was tested, how, and what still needs a real Windows machine. |
| [tools/](tools/) | Read-only analysis scripts behind the review. |

## How the pieces fit

1. Build in WSL (`~/i2pd-build`, Linux filesystem).
2. Copy `i2pd.exe` and `SHA256SUMS` to a Windows folder, for example `C:\i2pd`.
3. Sign there from WSL: Authenticode first, OpenPGP second. Authenticode rewrites the file, so the reverse order would invalidate the OpenPGP signature.
4. Verify from WSL (independently of Gpg4win, with your public key only) and from PowerShell.

Secrets stay in two places: the Authenticode key in `~/codesign` in WSL (encrypted, mode 600), and the OpenPGP signing subkey in Kleopatra on Windows. Gpg4win cannot be installed inside WSL; the script calls its `gpg.exe` through WSL interop, and Gpg4win asks for the passphrase in its own window.

## Quick start

One-time, on Windows: install Gpg4win and import the signing subkey into Kleopatra, as described in [docs/GPG4WIN.md](docs/GPG4WIN.md).

With Claude Code: start it in WSL Ubuntu and paste the part of [PROMPT.md](PROMPT.md) below its line.

By hand, in WSL Ubuntu 24.04:

```bash
sudo apt-get install -y git curl gnupg make perl xz-utils file osslsigncode g++-mingw-w64-x86-64-posix gcc-mingw-w64-x86-64-posix binutils-mingw-w64-x86-64 libz-mingw-w64-dev
```

```bash
git clone https://github.com/gjdunga/I2P-pub ~/I2P-pub
```

```bash
~/I2P-pub/scripts/build-i2pd-win64.sh
```

```bash
mkdir -p /mnt/c/i2pd && cp ~/i2pd-build/out/i2pd.exe ~/i2pd-build/out/SHA256SUMS /mnt/c/i2pd/
```

```bash
~/I2P-pub/scripts/sign-i2pd.sh /mnt/c/i2pd/i2pd.exe
```

Then, once, in PowerShell, trust your own certificate for your user account only (Windows asks you to confirm):

```powershell
certutil -user -addstore Root "C:\i2pd\codesign.cer"
```

## Trust model and limits

- The self-signed Authenticode certificate is trusted only on machines where you import `codesign.cer`. It does not give SmartScreen reputation, and Defender's machine learning can still flag the file.
- The certificate is a leaf (CA:FALSE, code signing only), so importing it into Root does not let it vouch for other certificates. Anyone holding `~/codesign/codesign.key` and its passphrase could still sign code your machine trusts, so protect both, and remove the trust with `certutil -user -delstore Root "Local i2pd builds"` if the key is ever exposed.
- The OpenPGP signature proves the file came from your key. Others check it with your public key, fingerprint `EAC0A2AE65CC6C9762DD6AF06877843761D5C6E6`, published on keys.openpgp.org.
- The build trusts: the i2pd release key (fingerprint pinned in the script, key fetched from keys.openpgp.org), the OpenSSL release key (fingerprint pinned), the Boost archive checksum (pinned), and Ubuntu's MinGW-w64 packages.

This repository is public. Never commit anything from `~/codesign` except `codesign.cer`, any exported key, or a passphrase. `.gitignore` blocks the usual key file names as a safety net.
