# What was tested, and what was not

## build-i2pd-win64.sh

Run from an empty build folder on Ubuntu 24.04 with MinGW-w64 GCC 13.2 (posix threads). All verification steps passed (i2pd tag signature, OpenSSL 3.5.10 release signature, Boost 1.92.0 SHA-256) and the build produced a 64-bit GUI `i2pd.exe` reporting version 3.0.0, with ASLR, DEP and high-entropy VA enabled. The linker reported exactly one duplicate symbol, the one covered by the GCC 110572 workaround.

Not tested: Ubuntu releases other than 24.04, and running the built exe on Windows. Wine on Ubuntu 24.04 crashed on its own startup, so no smoke test was possible in the test machine.

## sign-i2pd.sh

Tested on Linux with stand-ins for the two Windows pieces it talks to:

- `wslpath`: converts `/mnt/<drive>/...` to `<DRIVE>:\...` and any other path to `\\wsl.localhost\...`, as WSL does.
- `gpg.exe` at `/mnt/c/Program Files/GnuPG/bin/gpg.exe`: refuses any Linux path argument and any working folder outside `/mnt/<drive>`, converts `C:\` paths back, runs real GnuPG 2.4.4 on a test keyring, and writes CRLF line endings like Windows programs do.

The test key had the same shape as the real one: a certify-only Ed25519 primary key and two Ed25519 signing subkeys. Real `osslsigncode` 2.8 and OpenSSL were used, with real RFC 3161 timestamps from timestamp.digicert.com. Passphrases were typed through a pseudo terminal.

| Case | Expected | Result |
|---|---|---|
| Exe inside the Linux filesystem | exit 1, exe unchanged, no prompt | pass |
| `GPG_BIN` set to a Linux gpg | exit 1, exe unchanged | pass |
| Only the public key in the keyring | exit 1, exe unchanged | pass |
| Signing subkey present only as a stub | exit 1, exe unchanged | pass |
| Signing subkey expired | exit 1, exe unchanged | pass |
| Malformed `GPG_SUBKEY` | exit 1, exe unchanged | pass |
| No `gpg.exe` anywhere | exit 1, exe unchanged, no `~/codesign` created | pass |
| First run, `gpg.exe` found on the PATH (custom install folder) | certificate created (CA:FALSE, code signing EKU, key mode 600, folder mode 700), Authenticode with timestamp, `.asc` made and verified, `SHA256SUMS` updated, `codesign.cer` copied | pass; `gpg.exe` only ever received `C:\` paths, with `C:\i2pd` as its working folder |
| Independent check of that output with Linux gpg and only the public key | `VALIDSIG` by the requested subkey; `sha256sum -c` passes | pass |
| OpenPGP step cancelled on a second run | exit 2, Authenticode valid, no `.asc`, no leftover temp file | pass |
| Rerun after that, subkey given as a lowercase 40-digit fingerprint | exit 0, one Authenticode signature (replaced, not nested), new `.asc` valid | pass |
| Wrong Authenticode passphrase | exit 1, exe unchanged, the previous `.asc` still matches | pass |
| A different signing subkey requested | the signature is made by exactly that subkey | pass |

Prompts seen: on the first run, three in the terminal (choose the certificate passphrase twice, then enter it to sign); on later runs, one. With a wrong passphrase, osslsigncode asks once more through OpenSSL and then stops.

Not tested, because it needs real Windows:

- Gpg4win's `gpg.exe` and its passphrase window started from WSL interop. The script starts the agent with `gpgconf.exe --launch gpg-agent` before any call whose output it captures, to avoid a captured call being the one that spawns the long-running agent.
- Windows Defender reacting to the exe being written in `C:\i2pd` during signing.
- `Get-AuthenticodeSignature` after importing `codesign.cer`.

The prompt's verification step covers these on the real machine: it checks the signatures again from WSL and the hash from PowerShell.
