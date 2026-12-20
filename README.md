# I2P-pub

Build [i2pd](https://github.com/PurpleI2P/i2pd) (the C++ I2P router) for 64-bit Windows from its signed source tag, sign the result yourself, and verify it. The OpenPGP signature is made with Gpg4win (Kleopatra) on Windows.

Why: Windows Defender flags the official i2pd 3.0.0 installer as `Trojan:Win32/Kepavll!rfn`. The review in [docs/REVIEW.md](docs/REVIEW.md) found the source, the installer and its binary clean, so the detection is a false positive. A build from the signed tag, with its inputs verified, removes the need to trust the official binary at all.

## Two routes

| | Native (recommended) | WSL |
|---|---|---|
| Builds on | Windows, in the MSYS2 UCRT64 shell | WSL Ubuntu, cross-compiling |
| Toolchain | MSYS2 GCC and UCRT runtime, the same as i2pd's official Windows builds | Ubuntu's MinGW-w64 GCC 13 and the older msvcrt runtime, with a linker workaround for a GCC 13 bug |
| UPnP | yes | no |
| OpenSSL | 3.5.10 LTS, built from its signed release | the same |
| Boost, zlib, miniupnpc | MSYS2 packages (signed by MSYS2, versions move with MSYS2) | Boost 1.92.0 from source with a pinned checksum; Ubuntu's zlib |
| Signing | `sign-i2pd.sh` in the MSYS2 terminal, Gpg4win called directly | `sign-i2pd.sh` in WSL, Gpg4win called through WSL interop |
| Defender | sees the exe as soon as it is linked; it may quarantine it during the build | does not scan the WSL filesystem; it first sees the exe when it is staged |
| Prompt | [PROMPT-NATIVE.md](PROMPT-NATIVE.md) (Claude Code on Windows) | [PROMPT.md](PROMPT.md) (Claude Code in WSL) |

Both produce a 64-bit (x86-64) Windows exe, statically linked, with ASLR, DEP and high-entropy VA.

## Contents

| Path | What it is |
|---|---|
| [scripts/build-i2pd-msys2.sh](scripts/build-i2pd-msys2.sh) | Native build in MSYS2 UCRT64. Checks the i2pd tag signature and the OpenSSL release signature; checks the exe is static and hardened; writes `BUILDINFO.txt` with the MSYS2 package versions. |
| [scripts/build-i2pd-win64.sh](scripts/build-i2pd-win64.sh) | Cross build in WSL Ubuntu. Checks the i2pd tag signature, the OpenSSL release signature and the Boost checksum against pinned values; checks the exe is static and hardened. |
| [scripts/sign-i2pd.sh](scripts/sign-i2pd.sh) | Runs in either environment: Authenticode (self-signed certificate, osslsigncode), then a detached OpenPGP signature through Gpg4win's `gpg.exe`. Checks everything before it touches the exe. |
| [PROMPT-NATIVE.md](PROMPT-NATIVE.md), [PROMPT.md](PROMPT.md) | Prompts for Claude Code: build, stage in a Windows folder, have you sign, verify, report. The native one starts from a clean PC and installs MSYS2, Gpg4win and all packages. |
| [docs/GPG4WIN.md](docs/GPG4WIN.md) | Gpg4win setup: install, put only the signing subkey into Kleopatra, verify, troubleshoot. |
| [docs/REVIEW.md](docs/REVIEW.md) | Review of the i2pd 3.0.0 source, the official installer and its 64-bit binary. |
| [docs/TESTING.md](docs/TESTING.md) | What was tested, how, and what still needs your machine. |
| [.github/workflows/windows-test.yml](.github/workflows/windows-test.yml) | CI: builds both ways, signs on a Windows runner with Gpg4win's GnuPG and a throwaway key, checks the signatures, starts both exes. |
| [tools/](tools/) | Read-only analysis scripts behind the review. |

## How the pieces fit

1. Build (natively in MSYS2, or in WSL).
2. Copy `i2pd.exe` and `SHA256SUMS` to a Windows folder, for example `C:\i2pd`.
3. Sign there: Authenticode first, OpenPGP second. Authenticode rewrites the file, so the reverse order would invalidate the OpenPGP signature.
4. Verify independently of Gpg4win (MSYS2's or WSL's gpg with your public key only) and with PowerShell.

Secrets stay in two places: the Authenticode key (encrypted; `%USERPROFILE%\codesign` on the native route, `~/codesign` in WSL) and the OpenPGP signing subkey in Kleopatra. The signing script asks for the Authenticode passphrase itself and hands it to osslsigncode through a pipe, never on a command line or in a file; Gpg4win asks for the OpenPGP passphrase in its own window.

## Quick start, native route

With Claude Code on Windows, from a clean PC: follow [PROMPT-NATIVE.md](PROMPT-NATIVE.md). You install Claude Code; the prompt installs MSYS2, Gpg4win and the MSYS2 packages with winget and pacman, clones this repository, builds, and verifies after you sign. Importing the signing subkey into Kleopatra stays your step ([docs/GPG4WIN.md](docs/GPG4WIN.md)).

By hand: install Gpg4win and import the signing subkey into Kleopatra ([docs/GPG4WIN.md](docs/GPG4WIN.md)), install MSYS2 (`winget install --id MSYS2.MSYS2 -e`, or from msys2.org), then in the "MSYS2 UCRT64" terminal:

```bash
pacman -Syu
```

```bash
pacman -S --needed base-devel git perl gnupg openssl mingw-w64-ucrt-x86_64-gcc mingw-w64-ucrt-x86_64-boost mingw-w64-ucrt-x86_64-miniupnpc mingw-w64-ucrt-x86_64-zlib mingw-w64-ucrt-x86_64-osslsigncode mingw-w64-ucrt-x86_64-ca-certificates
```

```bash
git clone https://github.com/gjdunga/I2P-pub ~/I2P-pub
```

```bash
~/I2P-pub/scripts/build-i2pd-msys2.sh
```

```bash
mkdir -p /c/i2pd && cp ~/i2pd-build/out/{i2pd.exe,SHA256SUMS,BUILDINFO.txt} /c/i2pd/
```

```bash
~/I2P-pub/scripts/sign-i2pd.sh /c/i2pd/i2pd.exe
```

## Quick start, WSL route

One-time: Gpg4win and the signing subkey as above.

With Claude Code in WSL Ubuntu: paste the part of [PROMPT.md](PROMPT.md) below its line.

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

## After signing, either route

Once, in PowerShell, trust your own certificate for your user account only (Windows asks you to confirm):

```powershell
certutil -user -addstore Root "C:\i2pd\codesign.cer"
```

## Trust model and limits

- The self-signed Authenticode certificate is trusted only on machines where you import `codesign.cer`. It does not give SmartScreen reputation, and Defender's machine learning can still flag the file.
- The certificate is a leaf (CA:FALSE, code signing only), so importing it into Root does not let it vouch for other certificates. Anyone holding the certificate key and its passphrase could still sign code your machine trusts, so protect both, and remove the trust with `certutil -user -delstore Root "Local i2pd builds"` if the key is ever exposed.
- The OpenPGP signature proves the file came from your key. Others check it with your public key, fingerprint `EAC0A2AE65CC6C9762DD6AF06877843761D5C6E6`, published on keys.openpgp.org.
- Both builds compile OpenSSL with its configuration folder set to `C:\Program Files\Common Files\SSL`, which only administrators can write. Left at its default, the folder would point into the build tree, which Windows resolves to a path any local user can create. The official exe uses MSYS2's OpenSSL, which most likely looks next to its own install folder instead; details in [docs/REVIEW.md](docs/REVIEW.md#openssl-configuration-folder).
- The native build trusts MSYS2's package signatures for GCC, Boost, zlib and miniupnpc, as i2pd's official builds do. The WSL build trusts Ubuntu's MinGW-w64 packages. Both trust the pinned i2pd and OpenSSL release keys.

This repository is public. Never commit a certificate key, an exported OpenPGP key or a passphrase. `.gitignore` blocks the usual key file names as a safety net.
