# Gpg4win (Kleopatra) as the OpenPGP provider

The OpenPGP signature on `i2pd.exe` is made by Gpg4win on Windows. The secret key lives only in Kleopatra's keyring; neither MSYS2 nor WSL ever holds it.

## Where each part runs

| Part | Native route | WSL route | Holds |
|---|---|---|---|
| Build | MSYS2 UCRT64 | WSL Ubuntu (cross compiler) | nothing secret |
| Authenticode signing (osslsigncode) | MSYS2 UCRT64 | WSL Ubuntu | the certificate key, encrypted with its own passphrase: `%USERPROFILE%\codesign` (native) or `~/codesign` (WSL) |
| OpenPGP signing (gpg.exe, Kleopatra) | Windows | Windows | your signing subkey, in `%APPDATA%\gnupg` |
| Verification of downloads and of your signature | MSYS2's gpg | WSL's gpg | public keys only, in throwaway folders |

Gpg4win is a Windows installer (GnuPG, Kleopatra, GpgEX). `scripts/sign-i2pd.sh` calls its `gpg.exe` directly: natively from the MSYS2 terminal, or through WSL interop. Consequences:

- The OpenPGP passphrase is typed into Gpg4win's own window on the Windows desktop, never into a terminal.
- `gpg.exe` needs Windows paths. The script converts them (`cygpath -w` in MSYS2, `wslpath -w` in WSL) and requires the exe to be on a Windows drive. In WSL that means a path such as `/mnt/c/i2pd/i2pd.exe`; paths inside the Linux filesystem would reach `gpg.exe` as `\\wsl.localhost\...` network paths, which this setup does not rely on.
- Gpg4win cannot be installed inside WSL, and MSYS2 has a separate GnuPG of its own (`/usr/bin/gpg`). That one, like WSL's, is only used with public keys: the build scripts check the i2pd and OpenSSL release signatures with it, and the prompts use it for an independent check of your signature. The signing script refuses MSYS2's `gpg.exe` if it is given as `GPG_BIN`.

## Install Gpg4win

In PowerShell:

```powershell
winget install --id GnuPG.Gpg4win --exact --interactive
```

`--interactive` shows the installer's own window, so a question it asks cannot leave it waiting unseen. The native prompt installs it this way.

Or download it from https://gpg4win.org. Default locations of `gpg.exe`:

| Version | Windows path | WSL path |
|---|---|---|
| Gpg4win 5 (64-bit) | `C:\Program Files\GnuPG\bin\gpg.exe` | `/mnt/c/Program Files/GnuPG/bin/gpg.exe` |
| Gpg4win 4 (32-bit) | `C:\Program Files (x86)\GnuPG\bin\gpg.exe` | `/mnt/c/Program Files (x86)/GnuPG/bin/gpg.exe` |

The signing script tries both; in WSL it then also tries `gpg.exe` on the PATH (not in MSYS2, where that would find MSYS2's own gpg). For a custom install folder, set `GPG_BIN` to its path as the shell sees it (`/c/...` in MSYS2, `/mnt/c/...` in WSL). Check from WSL:

```bash
"/mnt/c/Program Files/GnuPG/bin/gpg.exe" --version
```

## Put the signing subkey into Kleopatra

Import only the signing subkey `649B8D10DC99F436`, not the primary key. The primary key (certify only) stays where it is now. If the Windows PC is ever compromised, you revoke that one subkey with the primary key and make a new one; your identity and fingerprint `EAC0A2AE65CC6C9762DD6AF06877843761D5C6E6` stay the same.

You do these steps yourself; Claude Code never handles secret keys.

1. On the machine that holds your full key, export the subkey. The trailing `!` limits the export to exactly that subkey; GnuPG asks for your passphrase, and the exported file stays protected by it.

   ```bash
   gpg --armor --export-secret-subkeys '649B8D10DC99F436!' > signing-subkey.asc
   ```

2. Move `signing-subkey.asc` to the Windows PC by a local route (USB stick, not email or cloud storage).
3. In Kleopatra: File, Import, pick the file. If Kleopatra offers to mark the key as your own, accept; that only affects how Kleopatra displays trust, not what the script checks.
4. Delete `signing-subkey.asc` on both machines and on the USB stick.
5. Check that the secret part arrived (from the MSYS2 terminal; in WSL, write `/mnt/c/` for `/c/`):

   ```bash
   "/c/Program Files/GnuPG/bin/gpg.exe" --with-colons --list-secret-keys | tr -d '\r' | grep '^ssb'
   ```

   The line with `649B8D10DC99F436` in field 5 must not have `#` in field 15. `#` means only the public part is present (a stub); the primary key's `sec` line should show `#`, since its secret part stays offline.

Your key has a second signing subkey, `2036D16FD755671B`, with no expiry date. There is no need to import it. The script always asks for `649B8D10DC99F436!` explicitly, so GnuPG cannot silently pick the other one. If you do not use `2036D16FD755671B` anywhere, consider giving it an expiry date or revoking it, so that a signing key without an end date is not lying around.

The subkey `649B8D10DC99F436` expires on 2028-11-27. After that the script stops with "no usable secret key" until you extend it on the machine with the primary key (`gpg --quick-set-expire EAC0A2AE65CC6C9762DD6AF06877843761D5C6E6 2y 892D8AB13ADF68280CDE92B8649B8D10DC99F436`), publish the updated public key, and import it into Kleopatra again.

## What the signing script does with Gpg4win

`scripts/sign-i2pd.sh /c/i2pd/i2pd.exe` (MSYS2) or `scripts/sign-i2pd.sh /mnt/c/i2pd/i2pd.exe` (WSL):

1. Checks, before touching the exe: it runs in MSYS2 or WSL; `osslsigncode` and `openssl` exist; Gpg4win's `gpg.exe` is found; the exe is on a Windows drive; Gpg4win holds a usable secret for the signing subkey (not missing, not a stub, not expired or revoked). Any failure stops with exit code 1 and the exe unchanged.
2. On the first run, asks you to choose the Authenticode key passphrase (twice, 8 or more characters) and creates the certificate. On later runs, asks for that passphrase (no echo, three tries) and checks it against the key before going on.
3. Authenticode-signs the exe, handing the passphrase to osslsigncode through a pipe (osslsigncode for Windows has no prompt of its own), verifies it, rewrites `SHA256SUMS`.
4. Asks `gpg.exe` for a detached signature with `--local-user 649B8D10DC99F436!`. Gpg4win opens its passphrase window. The agent then caches the passphrase for a while (GnuPG's default is 10 minutes).
5. Checks the new `i2pd.exe.asc` with `gpg.exe --verify` and requires a `VALIDSIG` status line for the subkey; the trust level is not part of the check.
6. Copies `codesign.cer` (the public certificate) next to the exe.

If step 4 or 5 fails, the script exits with code 2: the Authenticode signature is in place and there is no `.asc`. Fix the cause and run it again; re-signing replaces the Authenticode signature instead of adding a second one.

## Verify a signature

- In Kleopatra: File, Decrypt/Verify, pick `i2pd.exe.asc` (with `i2pd.exe` in the same folder).
- In PowerShell: `& "C:\Program Files\GnuPG\bin\gpg.exe" --verify C:\i2pd\i2pd.exe.asc C:\i2pd\i2pd.exe`
- Anyone else: fetch your public key from https://keys.openpgp.org/vks/v1/by-fingerprint/EAC0A2AE65CC6C9762DD6AF06877843761D5C6E6, check its fingerprint, then `gpg --verify i2pd.exe.asc i2pd.exe`.

## Troubleshooting

| Message or symptom | Cause and fix |
|---|---|
| `Gpg4win's gpg.exe was not found` | Install Gpg4win, or set `GPG_BIN` to the WSL path of `gpg.exe`. |
| `no usable secret key for signing subkey` | Import the subkey (above). If you already did, the listing shows why: `#` means only the public part arrived; `e` in field 2 means expired. |
| The Gpg4win or GnuPG installer stops with "PATH env variable too big" | The installer cannot add its folder to a very long PATH (seen on GitHub's Windows machines, rare on a PC). Shorten PATH under System Properties, Environment Variables, then run the installer again. |
| `is not on a Windows drive` | WSL only: copy the exe to a Windows folder such as `/mnt/c/i2pd` and sign it there. |
| `GPG_BIN is MSYS2's own gpg` | Point `GPG_BIN` at Gpg4win's `gpg.exe` (under `/c/Program Files...`), or leave it unset. |
| `Wrong passphrase` three times | The Authenticode key passphrase, not the OpenPGP one. Nothing was changed. |
| The script sits at the checks with no output | `gpg.exe` may be waiting for its agent. Press Ctrl+C (nothing has changed yet), open Kleopatra once so the agent starts, and run the script again. |
| No passphrase window appears | Look behind other windows and on the taskbar. The window needs the Windows desktop session; it cannot appear over SSH. |
| `OpenPGP signing FAILED` (exit code 2) | Cancelled window, wrong passphrase, or a key problem. Run the script again. |
| gpg.exe prints `WARNING: This key is not certified with a trusted signature` | Kleopatra does not yet treat the key as your own. It does not affect the script's check; marking the key as your own in Kleopatra removes the warning. |

## Why Kleopatra does not do the Authenticode part

Kleopatra also manages X.509 certificates (through gpgsm), but Windows code signing tools need the private key as a file (PEM or PKCS#12), in a Windows certificate store, or on a smart card. Keys held by gpg-agent are none of those, so using them for Authenticode would mean exporting the key to a file anyway. The Authenticode key therefore stays in its own file, encrypted with its own passphrase: in `%USERPROFILE%\codesign` on the native route (your profile folder is readable only by you and administrators; MSYS2's `chmod` does not change Windows permissions, so the MSYS2 home folder would not do), or in `~/codesign` in WSL (mode 600).
