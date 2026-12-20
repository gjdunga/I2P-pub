# Review: i2pd 3.0.0 source and official Windows installer

Date of review: 2026-12-20. Trigger: Windows Defender reported `Trojan:Win32/Kepavll!rfn` on `setup_i2pd_v3.0.0.exe` from the i2pd 3.0.0 GitHub release.

Verdict: no malicious behavior found in the source, the installer script, or the 64-bit binary inside the installer. The detection is a false positive as far as static analysis can show. The limits of that statement are listed at the end.

The review covers three layers, kept separate below because a clean result in one does not carry over to another:

1. Source: what the code at the signed tag does.
2. Installer: what the official package installs and runs.
3. Binary: whether the shipped exe matches what that source would produce, in behavior.

## 1. Source

Object: tag `3.0.0`, commit `137dde2f433b2142eec7a2307608d7d082be086f`. The tag carries a good signature from `951928BB317024EFD053D73C66F6C87B98EBCFE2` (R4SAS, the i2pd release signer; key fetched from keys.openpgp.org).

Checks and results:

| Check | Result |
|---|---|
| Starting other programs | Only `ShellExecute` in `Win32/Win32App.cpp` (lines 195, 207): opens the web console in the browser and the data folder in Explorer, from the tray menu. The one `system()` call is in `daemon/HaikuDaemon.cpp` (Haiku OS only, see weaknesses). |
| Persistence | None. No registry Run keys, scheduled tasks or service installation; the old `svcctl` option is accepted but marked "Ignored" (`libi2pd/Config.cpp` line 87). |
| Injection, credential access, mining | None found. |
| Network destinations | Only the reseed host list and I2P destinations (`.i2p`). No other hard-coded hosts. |
| Cryptographic constants | Recomputed independently (`tools/verify_consts.py`): the ElGamal prime equals the RFC 3526 2048-bit MODP prime; the Noise protocol name hashes in `Crypto.cpp` match SHA-256 of their protocol names. |
| `contrib/certificates` | Public certificates only (reseed and family signing). No private keys. |
| Build and CI scripts | Downloads are pinned by checksum. The release workflow builds with MSYS2 (GCC 15/16, UCRT runtime) and has no code signing step, so official binaries are unsigned by design. |
| Torrent support | Opt-in, I2P-only, RPC bound to 127.0.0.1 by default. |

Weaknesses found (bugs or hardening gaps, not malice):

- Reseed verification is off in the code default: `reseed.verify` defaults to `false` (`libi2pd/Config.cpp` line 268), and the HTTPS connection to reseed servers uses `verify_none` (`libi2pd/Reseed.cpp` line 630), so TLS gives no server authentication. The shipped `contrib/i2pd.conf` sets `verify = true` under `[reseed]`, which makes i2pd check the SU3 signature of reseed data against `contrib/certificates`. Integrity therefore depends on using that config file together with the certificates folder.
- `libi2pd/util.cpp` line 826: the reserved range `198.18.0.0` to `192.19.255.255` has its end below its start (`198.19.255.255` was meant), so the benchmarking range 198.18.0.0/15 is never treated as reserved.
- `daemon/HaikuDaemon.cpp` line 277 passes a string built from configuration to `system()`. It only exists in the Haiku build.

## 2. Installer

Object: `setup_i2pd_v3.0.0.exe`, 9,689,354 bytes, SHA-256 `0b5414c01be9e037c76589860b79dcd7685b2c72768ae8d7a0515c5e303f20b6`. Inno Setup 6.1.0 (Unicode). Not Authenticode-signed.

| Check | Result |
|---|---|
| Payload | Three builds of `i2pd.exe` (32-bit, 64-bit, Windows XP) and 37 data files. Every data file is identical to the file of the same name in the 3.0.0 source, ignoring line endings. |
| Install actions | No registry writes, no `[Run]` entries, no autostart. Start menu shortcuts `{group}\I2Pd` and Readme. Uninstall deletes `{app}`. |
| Compiled `[Code]` script | Present; it only references `ISWIN64` (to choose the 32-bit or 64-bit exe). Decoded with `tools/inno_header.py`. |
| Provenance details | The installer script used is newer than the one at the tag (it has the torrents line and copyright 2013-2026, as on the `openssl` branch). The XP binary reports the version string `2.61.0-842-gb091ce1d`, a commit that is not in the public history. Neither is malicious, but both mean the package was not produced purely from the tag. |

## 3. Binary (64-bit i2pd.exe from the installer)

Object: the 64-bit `i2pd.exe` extracted from the installer, SHA-256 `6f501e1f4625ad5f3f1075e2fd4f4096aaf664386b04c526cee9b05a7301c2a2`. Of the installer's 37 data files, 36 go to `%APPDATA%\i2pd` and one (`Readme.txt`) next to the exe.

| Check | Result |
|---|---|
| Imports | Ordinary for a MinGW C++ network program. The thread-context and memory APIs that heuristics like to flag (`GetThreadContext`, `SuspendThread`, `VirtualProtect` and similar) come from winpthreads (`thread.o`, `clock.o`, `sched.o`) and the MinGW pseudo-relocation code; confirmed with `nm` against the MinGW runtime libraries. |
| Strings | No dropper, downloader or persistence strings. URLs that are not in the i2pd source belong to linked libraries: miniupnpc SOAP schema URIs, gcc.gnu.org, and github.com/dot-asm (OpenSSL assembly credits). |
| High-entropy data | The large high-entropy block in `.rodata` is OpenSSL's precomputed P-256 table: the generator in Montgomery form sits at `.rodata` offset 20480, and the 151,552-byte table is about 80% of `.rodata` (`tools/rodata_check.py`). Packed or encrypted payloads would look similar to a naive entropy heuristic. |
| Sections and flags | Standard sections, no overlay payload, ASLR, DEP and high-entropy VA enabled (`tools/pe_report.py`). |

## About the detection name

`Kepavll` is not a well documented malware family, and public explanations of the `!rfn` suffix are informal. Read it as a heuristic or reputation verdict, not as identification of known malware. The likely triggers are the properties shown above: an unsigned installer with low download reputation, a large static binary with high-entropy tables, and thread and memory APIs pulled in by the runtime.

## Limits

- Static analysis only. A dynamic run under Wine was attempted and was inconclusive: that Wine build crashed on its own startup (`wineboot`), before reaching i2pd.
- The x64 binary was examined; the 32-bit and XP builds were only compared at the file level.
- Byte-for-byte reproduction of the official binary was not attempted; it needs the same MSYS2 toolchain and library versions. Building your own from the signed tag (`scripts/build-i2pd-msys2.sh` or `scripts/build-i2pd-win64.sh`) sidesteps the question.

## How a local build differs from the official one

| Aspect | Official 3.0.0 | `build-i2pd-msys2.sh` (native) | `build-i2pd-win64.sh` (WSL, Ubuntu 24.04) |
|---|---|---|---|
| Toolchain | MSYS2 UCRT64, GCC 15/16 | MSYS2 UCRT64, GCC as shipped by MSYS2 on the day (recorded in `BUILDINFO.txt`) | Ubuntu MinGW-w64, GCC 13 (posix threads) |
| C runtime | UCRT | UCRT | msvcrt.dll |
| UPnP | Built in (miniupnpc) | Built in (miniupnpc, static) | Not built |
| Link | Plain | i2pd's link list plus Boost.Charconv, `-lbcrypt` and `-lquadmath`, which current MSYS2 Boost needs (as on i2pd's development branch); the GCC 110572 workaround only if GCC is older than 15 | `--allow-multiple-definition` on GCC 13/14, a workaround for GCC bug 110572 (duplicate `std::type_info::operator==` with C++23 and static libstdc++), fixed in GCC 15 |
| OpenSSL | as shipped by MSYS2 | 3.5.10 LTS, built from source, release signature checked against `C46ED3F2CBEFDA1FDAADA44264ED7B1DCCE71CB2` | the same as native |
| OpenSSL configuration folder | `/ucrt64/etc/ssl` (see below) | `C:/Program Files/Common Files/SSL`, checked by the script | the same as native |
| Boost | as shipped by MSYS2 | as shipped by MSYS2 (version recorded in `BUILDINFO.txt`) | 1.92.0, SHA-256 pinned (same pin as i2pd's CI) |
| PE flags | ASLR, DEP, high-entropy VA, GUI | the same, checked by the script | the same, checked by the script |
| Signature | none | Authenticode (self-signed) plus OpenPGP, see `scripts/sign-i2pd.sh` | the same |

The WSL build imports `IsDebuggerPresent`, which also comes from winpthreads (`thread.o`), not from i2pd.

MSYS2 now ships OpenSSL 4, so the native script builds OpenSSL itself rather than use MSYS2's: that keeps both routes on the same signed 3.5 LTS release, and lets it set the configuration folder.

## OpenSSL configuration folder

OpenSSL compiles in a folder where it looks for `openssl.cnf` (`OPENSSLDIR`), plus folders for engines and provider modules. libssl loads that configuration file at startup unless the program opts out, and i2pd does not opt out (there is no `OPENSSL_INIT_NO_LOAD_CONFIG` in its source). Upstream OpenSSL uses the compiled-in path as it is. On Windows a path without a drive letter is resolved on the drive of the current folder, and by default any signed-in user can create a new folder in the root of drive C.

This is the class of problem behind CVE-2019-1552, after which OpenSSL's own MinGW default became `C:/Program Files/Common Files/SSL`, a folder only administrators can write to. The builds here use upstream OpenSSL with that folder, and check it in the finished exe.

MSYS2 patches its OpenSSL (`002-relocation.patch` in MINGW-packages) so that the folder is found relative to the running program instead: `/ucrt64/etc/ssl` relative to `/ucrt64/bin`, that is `..\etc\ssl` next to the program's own folder.

| Build | Embedded folders | Assessment |
|---|---|---|
| Official 3.0.0 (x64) | OpenSSL 3.6.5 from MSYS2: `OPENSSLDIR "/ucrt64/etc/ssl"`, `MODULESDIR "/ucrt64/lib/ossl-modules"`, compiled with `-DOPENSSLBIN="/ucrt64/bin"`, the switch for MSYS2's relocation code | Most likely looks in `..\etc\ssl` relative to i2pd.exe's folder: `C:\Program Files\etc\ssl` for the default install, which only administrators can write to. Static evidence only, not observed at run time (falsifier: Process Monitor showing i2pd.exe opening an `openssl.cnf` anywhere else). Residual case: an i2pd.exe placed directly under a drive root folder, such as `C:\i2pd\i2pd.exe`, would look in `C:\etc\ssl`, which any local user can create. |
| Earlier revision of `build-i2pd-win64.sh` | upstream OpenSSL, a folder inside the Linux build tree, without a drive letter | Resolved on the current drive, for example `C:\home\...`, which any local user can create. OpenSSL was built with `no-dso`, `no-module` and `no-engine`, so a planted file could change settings but not load code. Fixed. |
| Current scripts | upstream OpenSSL, `C:/Program Files/Common Files/SSL` | Writable only by administrators, wherever the exe is placed; no DLL loading either way. |
