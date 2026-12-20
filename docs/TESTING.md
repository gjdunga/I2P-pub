# What was tested, and what was not

## build-i2pd-win64.sh (WSL route)

Run from an empty build folder on Ubuntu 24.04 with MinGW-w64 GCC 13.2 (posix threads). All verification steps passed (i2pd tag signature, OpenSSL 3.5.10 release signature, Boost 1.92.0 SHA-256) and the build produced a 64-bit GUI `i2pd.exe` reporting version 3.0.0, with ASLR, DEP and high-entropy VA enabled. The linker reported exactly one duplicate symbol, the one covered by the GCC 110572 workaround.

Rerun after the OpenSSL configuration folder fix (see the trust model in the [README](../README.md)): exit 0, and the exe now embeds `OPENSSLDIR: "C:/Program Files/Common Files/SSL"` instead of a path inside the build folder. The script now checks this itself before writing `SHA256SUMS`, together with the DLL imports (Windows system DLLs only) and the PE flags (ASLR, DEP, high-entropy VA), and stops if any does not hold. Those checks were run against that exe (pass) and against a copy with ASLR and DEP cleared (rejected).

Not tested: Ubuntu releases other than 24.04. Wine on Ubuntu 24.04 crashed on its own startup, so the exe was started on Windows only in CI (below).

## build-i2pd-msys2.sh (native route)

Tested only in CI on a GitHub Windows machine (below), with the MSYS2 packages current on the day of the run. It checks its own output: no DLL imports outside Windows system DLLs (static Boost, OpenSSL, zlib and miniupnpc), ASLR, DEP and high-entropy VA set, and the OpenSSL configuration folder as above.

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
- **native**: `build-i2pd-msys2.sh` in MSYS2 UCRT64 on Windows Server, then `sign-i2pd.sh` with GnuPG for Windows, the GnuPG part of Gpg4win 5 (the same `gpg.exe` in the same folder, the only part the script uses), and a throwaway OpenPGP key made for the run: first run, second run, and a wrong passphrase that must leave the exe unchanged. Then an independent check with MSYS2's gpg and only the public key, `sha256sum -c`, and on the Windows side `Get-AuthenticodeSignature` (after trusting the throwaway certificate on that machine) and Gpg4win's `--verify`.
- **smoke**: starts both exes on Windows with a fresh data folder and waits for the web console on 127.0.0.1 to answer.

CI_RESULTS_PLACEHOLDER

The full Gpg4win 5.1.2 installer hung in silent mode on the CI machine, inside the GnuPG installer it bundles (cancelled after 17 minutes), which is why CI installs GnuPG for Windows on its own.

What CI cannot show: Kleopatra, Windows Defender's reaction on your PC, Gpg4win's passphrase window (CI uses a key without a passphrase), and your real key as it is set up in Kleopatra. The prompts' verification steps cover those on the real machine.
