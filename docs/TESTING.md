# What was tested, and what was not

## build-i2pd-win64.sh (WSL route)

Run from an empty build folder on Ubuntu 24.04 with MinGW-w64 GCC 13.2 (posix threads). All verification steps passed (i2pd tag signature, OpenSSL 3.5.10 release signature, Boost 1.92.0 SHA-256) and the build produced a 64-bit GUI `i2pd.exe` reporting version 3.0.0, with ASLR, DEP and high-entropy VA enabled. The linker reported exactly one duplicate symbol, the one covered by the GCC 110572 workaround.

Rerun after the OpenSSL configuration folder fix (see the trust model in the [README](../README.md)): exit 0, and the exe now embeds `OPENSSLDIR: "C:/Program Files/Common Files/SSL"` instead of a path inside the build folder. The script now checks this itself before writing `SHA256SUMS`, together with the DLL imports (Windows system DLLs only) and the PE flags (ASLR, DEP, high-entropy VA), and stops if any does not hold. Those checks were run against that exe (pass) and against a copy with ASLR and DEP cleared (rejected).

Not tested: Ubuntu releases other than 24.04. Wine on Ubuntu 24.04 crashed on its own startup, so the exe was started on Windows only in CI (below).

## build-i2pd-msys2.sh (native route)

Tested only in CI on a GitHub Windows machine (below), with the MSYS2 packages current on the day of the run (GCC 16.2.0, Boost 1.93.0, miniupnpc 2.3.5, zlib 1.4). It checks its own output: no DLL imports outside Windows system DLLs (static Boost, OpenSSL, zlib and miniupnpc), ASLR, DEP and high-entropy VA set, and the OpenSSL configuration folder as above.

The first CI build failed at the link: MSYS2's static Boost 1.93 Boost.JSON calls into Boost.Charconv, which i2pd 3.0.0's `Makefile.mingw` does not link. The script now passes the makefile's link list on the `make` command line with `libboost_charconv-mt.a`, `-lbcrypt` and `-lquadmath` added, as i2pd's development branch does. A future MSYS2 Boost could need another change of this kind; the build then stops at the link with an error, it does not produce a different exe silently.

## sign-i2pd.sh

Tested on Linux with stand-ins for the Windows pieces it talks to:

- `wslpath` (WSL mode): converts `/mnt/<drive>/...` to `<DRIVE>:\...` and any other path to `\\wsl.localhost\...`, as WSL does.
- `cygpath` (MSYS2 mode): converts `/<drive>/...` to `<DRIVE>:\...` or `<DRIVE>:/...`, and maps `/` to an MSYS2 install folder, as MSYS2 does.
- `gpg.exe` at the Gpg4win 5 and Gpg4win 4 install paths: refuses any Unix path argument and any working folder that is not on a Windows drive, converts `C:\` paths back, runs real GnuPG 2.4.4 on a test keyring, and writes CRLF line endings like Windows programs do.

The test key had the same shape as the real one: a certify-only Ed25519 primary key and two Ed25519 signing subkeys. Real `osslsigncode` 2.8 and OpenSSL were used, with real RFC 3161 timestamps from timestamp.digicert.com. Passphrases were typed through a pseudo terminal.

### WSL mode

| Case | Expected | Result |
|---|---|---|
| Exe inside the Linux filesystem | exit 1, exe unchanged, no prompt | pass |
| `GPG_BIN` set to a Linux gpg | exit 1, exe unchanged, no prompt | pass |
| Malformed `GPG_SUBKEY` | exit 1, exe unchanged, no prompt | pass |
| Only the public key in the keyring | exit 1, exe unchanged, no prompt | pass |
| Signing subkey present only as a stub | exit 1, exe unchanged, no prompt | pass |
| Signing subkey expired | exit 1, exe unchanged, no prompt | pass |
| First run, the two passphrases differ | stops, nothing created in the codesign folder | pass |
| First run, passphrase shorter than 8 characters | stops, nothing created in the codesign folder | pass |
| First run | two prompts (choose, repeat); certificate created (CA:FALSE, code signing EKU, key mode 600, folder mode 700); Authenticode with timestamp; `.asc` made and verified; `SHA256SUMS` updated; `codesign.cer` copied | pass; `gpg.exe` only ever received `C:\` paths, with the exe's Windows folder as its working folder |
| Independent check of that output with Linux gpg and only the public key | `VALIDSIG` by the requested subkey; `sha256sum -c` passes | pass |
| First run with the subkey given as a lowercase 40-digit fingerprint | signature made by exactly that subkey | pass |
| Later run, wrong passphrase twice, then right | exit 0 | pass |
| Later run, wrong passphrase three times | exit 1, exe unchanged, the previous `.asc` still matches | pass |
| Later run with the other signing subkey | one Authenticode signature (replaced, not nested); `.asc` by exactly that subkey | pass |
| OpenPGP step cancelled | exit 2, Authenticode valid, no `.asc`, no leftover temp file; a rerun then exits 0 | pass |
| No terminal, passphrase piped in | read from standard input, exit 0 | pass |

### MSYS2 mode

| Case | Expected | Result |
|---|---|---|
| `GPG_BIN` set to MSYS2's own `gpg.exe` | exit 1, exe unchanged | pass |
| No Gpg4win installed, a `gpg.exe` on the PATH | not used; exit 1 with "not found" | pass |
| First run with Gpg4win 4's install path | exit 0; codesign files in `%USERPROFILE%\codesign` | pass |
| Second run with Gpg4win 5's install path | exit 0; independent check passes | pass |

## CI on GitHub Windows machines

[`.github/workflows/windows-test.yml`](../.github/workflows/windows-test.yml) runs on every push that changes the scripts:

- **cross**: `build-i2pd-win64.sh` on Ubuntu 24.04, as in WSL.
- **native**: `build-i2pd-msys2.sh` in MSYS2 UCRT64 on Windows Server, then `sign-i2pd.sh` with GnuPG for Windows, the GnuPG part of Gpg4win 5 (the same `gpg.exe` in the same folder, the only part the script uses), and a throwaway OpenPGP key made for the run: first run, second run, and a wrong passphrase that must leave the exe unchanged. Then an independent check with MSYS2's gpg and only the public key, `sha256sum -c`, and on the Windows side `Get-AuthenticodeSignature` (after trusting the throwaway certificate on that machine) and gpg.exe's `--verify`.
- **smoke**: starts both exes on Windows with a fresh data folder and waits for the web console on 127.0.0.1 to answer.

Result of [run 50596173731](https://github.com/gjdunga/I2P-pub/actions/runs/50596173731) (Windows Server 2025, 2026-12-20), all three jobs passed:

| Check | Result |
|---|---|
| Cross build: tag and OpenSSL signatures, Boost checksum, static, hardened, OpenSSL folder | pass |
| Native build: tag and OpenSSL signatures, static (imports only Windows system DLLs and the UCRT `api-ms-win-crt-*` set), hardened, OpenSSL folder | pass |
| Signing, first run: certificate created in `%USERPROFILE%\codesign`, Authenticode with DigiCert timestamp verified, `.asc` verified by gpg.exe 2.5.21 | pass |
| Signing, second run | pass; one Authenticode signature (replaced, not nested) |
| Wrong passphrase | exit 1, "Wrong passphrase.", exe unchanged |
| MSYS2's gpg with only the public key: `VALIDSIG` by the test subkey; `sha256sum -c` | pass |
| `Get-AuthenticodeSignature` after trusting the test certificate | Valid, timestamped by DigiCert |
| gpg.exe `--verify` from PowerShell | Good signature |
| Smoke test: each exe started with a fresh data folder | both answered on their web console port and logged `i2pd v3.0.0 (0.9.71) starting` |

Two problems found on the way, both fixed: the link error above, and the timestamp check. osslsigncode for Windows has no default CA bundle, so it could not verify DigiCert's timestamp signature, though the Authenticode signature itself was fine. The signing script now passes the public CA bundle (`-TSA-CAfile`) on both platforms and checks that the file exists before it touches the exe.

The full Gpg4win 5.1.2 installer hung in silent mode on the CI machine (cancelled after 17 minutes). The cause, read from the stuck window: its bundled GnuPG installer stops on a dialog "PATH env variable too big", because GitHub's machines have a very long PATH. Silent mode cannot dismiss that dialog. CI therefore installs GnuPG for Windows on its own and, when the same dialog appears, unpacks the installer instead, after checking its Authenticode signature (g10 Code GmbH). On a PC with a normal PATH the interactive installer is not affected; [docs/GPG4WIN.md](GPG4WIN.md) has the fix if it is.

What CI cannot show: Kleopatra, Windows Defender's reaction on your PC, Gpg4win's passphrase window (CI uses a key without a passphrase), and your real key as it is set up in Kleopatra. The prompts' verification steps cover those on the real machine.
