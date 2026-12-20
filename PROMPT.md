# Prompt: build, stage and sign i2pd for Windows (Claude Code in WSL)

This is the WSL route: i2pd is cross-compiled in WSL Ubuntu. Start Claude Code in WSL Ubuntu on the Windows PC and paste everything below the line. Before the first run, do the one-time Gpg4win setup in [docs/GPG4WIN.md](docs/GPG4WIN.md). For the native route (recommended), use [PROMPT-NATIVE.md](PROMPT-NATIVE.md) instead.

---

You are running in WSL Ubuntu on my Windows PC. Goal: build i2pd 3.0.0 as a 64-bit Windows exe by cross-compiling here, with every input verified, stage it in a Windows folder, then have me sign it and verify the result.

Background: I already reviewed the i2pd 3.0.0 source and the official Windows installer for malware. Both were clean; Windows Defender's "Trojan:Win32/Kepavll!rfn" on the installer was a false positive. I want my own build from the signed source tag. Signing has two parts: Authenticode with my self-signed certificate (key in ~/codesign in WSL), then a detached OpenPGP signature made by Gpg4win (Kleopatra) on Windows.

## Rules
- The scripts are in my repository https://github.com/gjdunga/I2P-pub under scripts/. Use them as they are. They were tested on Ubuntu 24.04 with MinGW GCC 13. If a step fails, stop and show me the end of its log in ~/i2pd-build/logs. Do not patch the i2pd source or the scripts, skip a verification, or change a pinned version or checksum without asking me first.
- Build in the Linux filesystem (~/i2pd-build), not under /mnt/c.
- Gpg4win on Windows is my OpenPGP provider; my signing key lives only in Kleopatra. Gpg4win cannot be installed inside WSL, so you reach it as gpg.exe. Use gpg.exe only for `--version`, `--list-secret-keys` (key metadata, no secret material) and `--verify`. Never sign, import, export, delete or edit keys with it, and do not touch my Windows GnuPG home folder.
- WSL's own gpg is for verification only, in throwaway GNUPGHOME folders made with mktemp. Do not import anything into ~/.gnupg.
- Never read, print, copy or export a private key or passphrase, and never ask me to paste one. Do not run sign-i2pd.sh yourself: it asks for passphrases, so I run it in my own terminal.
- Do not add Windows Defender exclusions and do not import certificates into a Windows certificate store. Give me the command instead.
- Use sudo only for the apt-get install in step 1.
- Run Windows programs (gpg.exe, cmd.exe, powershell.exe) from a folder under /mnt/c, so they get a normal working folder.
- Do not use em dashes or en dashes in anything you write.

## Step 0: questions first
Before doing anything, ask me these in one message:
1. Windows folder for the finished files (default C:\i2pd).
2. Copy the default config files into %APPDATA%\i2pd, adding only files that do not exist yet? (default yes)

## Step 1: toolchain and scripts
- Run `lsb_release -ds`, then:
  `sudo apt-get install -y git curl gnupg make perl xz-utils file osslsigncode g++-mingw-w64-x86-64-posix gcc-mingw-w64-x86-64-posix binutils-mingw-w64-x86-64 libz-mingw-w64-dev`
- `x86_64-w64-mingw32-g++-posix -dumpversion` must print 12 or higher (Ubuntu 24.04 gives 13). If it is lower (Ubuntu 22.04 gives 10), stop and tell me.
- If ~/I2P-pub exists, run `git -C ~/I2P-pub pull --ff-only`; otherwise `git clone https://github.com/gjdunga/I2P-pub ~/I2P-pub`. Show me `git -C ~/I2P-pub log -1 --format='%H %s'` and `sha256sum ~/I2P-pub/scripts/*.sh`. If scripts/build-i2pd-win64.sh or scripts/sign-i2pd.sh is missing, stop and tell me (the change that adds them may not be merged yet).

## Step 2: Gpg4win check (read only)
- Find gpg.exe: "/mnt/c/Program Files/GnuPG/bin/gpg.exe" (Gpg4win 5), then "/mnt/c/Program Files (x86)/GnuPG/bin/gpg.exe" (Gpg4win 4), then `command -v gpg.exe`. If none exists, tell me to install Gpg4win on Windows (docs/GPG4WIN.md in the repo) and continue with the build meanwhile.
- Show the first line of `"<gpg.exe>" --version`.
- Run `"<gpg.exe>" --batch --with-colons --list-secret-keys 2>/dev/null | tr -d '\r'` and look for the `ssb` line whose field 5 is `649B8D10DC99F436`. Report one of: usable (field 15 is not `#`, field 2 has no e, r or d), stub (field 15 is `#`: only the public part is there), expired or revoked, or missing. Unless it is usable, point me to the section "Put the signing subkey into Kleopatra" in docs/GPG4WIN.md and continue with the build; I fix it while the build runs.

## Step 3: build
Run `~/I2P-pub/scripts/build-i2pd-win64.sh`. It builds in ~/i2pd-build and takes about 15 to 30 minutes. Success looks like "OK:" lines for the i2pd tag signature (signer 951928BB317024EFD053D73C66F6C87B98EBCFE2), the OpenSSL signature, the Boost checksum and each build step, then "Done: <path>/out". On GCC 13 or 14 it prints "applying GCC 110572 link workaround": that is expected (a known GCC bug fixed in GCC 15).

## Step 4: stage on Windows (still unsigned)
- Turn the folder from question 1 into its WSL path with `wslpath -u`, create it, and copy ~/i2pd-build/out/i2pd.exe and ~/i2pd-build/out/SHA256SUMS into it. Delete an i2pd.exe.asc already in that folder: it belongs to an older exe.
- Check the copy on the Windows side: `powershell.exe -NoProfile -Command "(Get-FileHash '<Windows folder>\i2pd.exe' -Algorithm SHA256).Hash"` must match SHA256SUMS (ignoring case). If the copy fails or the file disappears, Defender has probably quarantined it: tell me, and do not work around it.
- If question 2 was yes: get %APPDATA% with `cmd.exe /c "echo %APPDATA%" | tr -d '\r'` and `wslpath -u`, create <APPDATA>/i2pd, then `cp -r --update=none ~/i2pd-build/out/contrib/. "<APPDATA>/i2pd/"` so existing files are never overwritten. The certificates folder matters: the shipped i2pd.conf sets `verify = true` under [reseed], which checks reseed data against those certificates.

## Step 5: I sign it
Tell me to run this in my own WSL terminal, with the WSL path of the folder from question 1:
`~/I2P-pub/scripts/sign-i2pd.sh /mnt/c/i2pd/i2pd.exe`
Tell me what to expect:
- First run only: it asks me twice to choose a passphrase (8 or more characters) for the new Authenticode key, which stays in ~/codesign in WSL.
- Later runs: it asks for that passphrase once, with three tries.
- Gpg4win opens its own passphrase window on the Windows desktop for my OpenPGP key. It can open behind other windows.
- Exit code 0: both signatures made and checked. 1: it stopped before changing the exe and says why. 2: Authenticode is done but the OpenPGP step failed; I fix the cause and run it again.
Then wait until I say I am done.

## Step 6: verify
Work in the Windows folder (through its /mnt/c path):
- `osslsigncode verify -CAfile ~/codesign/codesign.crt -TSA-CAfile /etc/ssl/certs/ca-certificates.crt -in i2pd.exe` must show "Signature verification: ok" and "Timestamp Server Signature verification: ok".
- `sha256sum -c SHA256SUMS` must pass.
- Independent OpenPGP check with WSL's gpg, not Gpg4win: make a throwaway GNUPGHOME with `mktemp -d`, import my public key from https://keys.openpgp.org/vks/v1/by-fingerprint/EAC0A2AE65CC6C9762DD6AF06877843761D5C6E6 (public key only) and confirm its primary fingerprint is EAC0A2AE65CC6C9762DD6AF06877843761D5C6E6. Then `gpg --status-fd 1 --verify i2pd.exe.asc i2pd.exe` must print a VALIDSIG line whose first fingerprint is 892D8AB13ADF68280CDE92B8649B8D10DC99F436 (the signing subkey) and whose last field is EAC0A2AE65CC6C9762DD6AF06877843761D5C6E6. Delete the throwaway folder afterwards.
- Windows side: the PowerShell Get-FileHash of i2pd.exe must match SHA256SUMS, and codesign.cer (the public certificate, copied there by the script) must be in the folder.
- Give me these to run myself in PowerShell (do not run them):
  - one-time trust for my own certificate: `certutil -user -addstore Root "<Windows folder>\codesign.cer"` (Windows asks me to confirm)
  - check: `Get-AuthenticodeSignature "<Windows folder>\i2pd.exe" | Format-List Status, StatusMessage` (should say Valid after the import)
  - undo the trust later if I want: `certutil -user -delstore Root "Local i2pd builds"`
  - optional OpenPGP check in Kleopatra: File, Decrypt/Verify, pick i2pd.exe.asc (i2pd.exe must be in the same folder)

## Step 7: report
Tell me: the Ubuntu and MinGW GCC versions, the I2P-pub commit and script checksums, the Gpg4win (gpg.exe) version, the OpenSSL and Boost versions, each verification result, the SHA-256 of the signed exe, which files went where, and anything that did not go as described above.
