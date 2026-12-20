# Gpg4win (Kleopatra) as the OpenPGP provider

The OpenPGP signature on `i2pd.exe` is made by Gpg4win on Windows. The secret key lives only in Kleopatra's keyring; WSL never holds it.

## Where each part runs

| Part | Runs in | Holds |
|---|---|---|
| Build (MinGW cross compiler) | WSL Ubuntu | nothing secret |
| Authenticode signing (osslsigncode) | WSL Ubuntu | `~/codesign/codesign.key`, encrypted with its own passphrase |
| OpenPGP signing (gpg.exe, Kleopatra) | Windows | your signing subkey, in `%APPDATA%\gnupg` |
| Verification of downloads and of your signature | WSL Ubuntu (`gnupg` from apt) | public keys only, in throwaway folders |

Gpg4win is a Windows installer (GnuPG, Kleopatra, GpgEX). It cannot be installed inside WSL. WSL can start Windows programs, so `scripts/sign-i2pd.sh` calls Gpg4win's `gpg.exe` directly. That has three consequences:

- The passphrase is typed into Gpg4win's own window on the Windows desktop, never into the WSL terminal.
- `gpg.exe` needs Windows paths. The script converts paths with `wslpath -w` and requires the exe to be on a Windows drive (for example `/mnt/c/i2pd/i2pd.exe`, which Windows sees as `C:\i2pd\i2pd.exe`). Paths inside the Linux filesystem would reach `gpg.exe` as `\\wsl.localhost\...` network paths, which this setup does not rely on.
- The `gnupg` package in WSL is still installed: the build script uses it to check the i2pd and OpenSSL release signatures, and the prompt uses it for an independent check of your own signature. It only ever sees public keys.

## Install Gpg4win

In PowerShell:

```powershell
winget install --id GnuPG.Gpg4win --exact
```

Or download it from https://gpg4win.org. Default locations of `gpg.exe`:

| Version | Windows path | WSL path |
|---|---|---|
| Gpg4win 5 (64-bit) | `C:\Program Files\GnuPG\bin\gpg.exe` | `/mnt/c/Program Files/GnuPG/bin/gpg.exe` |
| Gpg4win 4 (32-bit) | `C:\Program Files (x86)\GnuPG\bin\gpg.exe` | `/mnt/c/Program Files (x86)/GnuPG/bin/gpg.exe` |

The signing script tries both, then `gpg.exe` on the PATH. For a custom install folder, set `GPG_BIN` to its WSL path. Check from WSL:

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
5. Check from WSL that the secret part arrived:

   ```bash
   "/mnt/c/Program Files/GnuPG/bin/gpg.exe" --with-colons --list-secret-keys | tr -d '\r' | grep '^ssb'
   ```

   The line with `649B8D10DC99F436` in field 5 must not have `#` in field 15. `#` means only the public part is present (a stub); the primary key's `sec` line should show `#`, since its secret part stays offline.

Your key has a second signing subkey, `2036D16FD755671B`, with no expiry date. There is no need to import it. The script always asks for `649B8D10DC99F436!` explicitly, so GnuPG cannot silently pick the other one. If you do not use `2036D16FD755671B` anywhere, consider giving it an expiry date or revoking it, so that a signing key without an end date is not lying around.

The subkey `649B8D10DC99F436` expires on 2028-11-27. After that the script stops with "no usable secret key" until you extend it on the machine with the primary key (`gpg --quick-set-expire EAC0A2AE65CC6C9762DD6AF06877843761D5C6E6 2y 892D8AB13ADF68280CDE92B8649B8D10DC99F436`), publish the updated public key, and import it into Kleopatra again.

## What the signing script does with Gpg4win

`scripts/sign-i2pd.sh /mnt/c/i2pd/i2pd.exe`:

1. Checks, before touching the exe: `osslsigncode`, `openssl` and `wslpath` exist; `gpg.exe` is found; the exe is on a Windows drive; Gpg4win holds a usable secret for the signing subkey (not missing, not a stub, not expired or revoked). Any failure stops with exit code 1 and the exe unchanged.
2. Creates the Authenticode certificate on the first run (you choose its passphrase).
3. Authenticode-signs the exe (asks that passphrase in the terminal), verifies it, rewrites `SHA256SUMS`.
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
| `is not on a Windows drive` | Copy the exe to a Windows folder such as `/mnt/c/i2pd` and sign it there. |
| The script sits at the checks with no output | `gpg.exe` may be waiting for its agent. Press Ctrl+C (nothing has changed yet), open Kleopatra once so the agent starts, and run the script again. |
| No passphrase window appears | Look behind other windows and on the taskbar. The window needs the Windows desktop session; it cannot appear over SSH. |
| `OpenPGP signing FAILED` (exit code 2) | Cancelled window, wrong passphrase, or a key problem. Run the script again. |
| gpg.exe prints `WARNING: This key is not certified with a trusted signature` | Kleopatra does not yet treat the key as your own. It does not affect the script's check; marking the key as your own in Kleopatra removes the warning. |

## Why Kleopatra does not do the Authenticode part

Kleopatra also manages X.509 certificates (through gpgsm), but Windows code signing tools need the private key as a file (PEM or PKCS#12), in a Windows certificate store, or on a smart card. Keys held by gpg-agent are none of those, so using them for Authenticode would mean exporting the key to a file anyway. The Authenticode key therefore stays in `~/codesign` in WSL, encrypted with its own passphrase, with permissions limited to your user.
