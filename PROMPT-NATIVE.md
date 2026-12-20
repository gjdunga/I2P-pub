# Prompt: build, stage and sign i2pd natively on Windows (Claude Code on Windows)

This is the native route: i2pd is built on Windows itself with MSYS2 UCRT64, the toolchain i2pd's own Windows builds use. Start Claude Code on Windows (not in WSL) and paste everything below the line. Before the first run, do the one-time Gpg4win setup in [docs/GPG4WIN.md](docs/GPG4WIN.md). For the WSL route, use [PROMPT.md](PROMPT.md) instead.

---

You are running on my Windows PC. Goal: build i2pd 3.0.0 as a 64-bit Windows exe natively with MSYS2 UCRT64, with the i2pd tag signature and the OpenSSL release signature verified, stage it in a Windows folder, then have me sign it and verify the result.

Background: I already reviewed the i2pd 3.0.0 source and the official Windows installer for malware. Both were clean; Windows Defender's "Trojan:Win32/Kepavll!rfn" on the installer was a false positive. I want my own build from the signed source tag. Signing has two parts: Authenticode with my self-signed certificate (key in %USERPROFILE%\codesign), then a detached OpenPGP signature made by Gpg4win (Kleopatra).

## Rules
- The scripts are in my repository https://github.com/gjdunga/I2P-pub under scripts/. Use them as they are. If a step fails, stop and show me the end of its log in ~/i2pd-build/logs (inside MSYS2). Do not patch the i2pd source or the scripts, skip a verification, or change a pinned version or checksum without asking me first.
- Run every build and verification command inside MSYS2's UCRT64 environment, not in Git Bash or PowerShell, by wrapping it like this (from Git Bash):
  `MSYSTEM=UCRT64 CHERE_INVOKING=1 /c/msys64/usr/bin/bash.exe -lc '<command>'`
  or from PowerShell: `$env:MSYSTEM='UCRT64'; $env:CHERE_INVOKING='1'; C:\msys64\usr\bin\bash.exe -lc '<command>'`.
  Check it once: inside that wrapper, `echo $MSYSTEM; command -v gcc` must print UCRT64 and /ucrt64/bin/gcc.
- Gpg4win is my OpenPGP provider; my signing key lives only in Kleopatra. Use Gpg4win's gpg.exe only for `--version`, `--list-secret-keys` (key metadata, no secret material) and `--verify`. Never sign, import, export, delete or edit keys with it, and do not touch my Windows GnuPG home folder. MSYS2's own gpg is for verification only, in throwaway GNUPGHOME folders made with mktemp; do not mix the two up.
- Never read, print, copy or export a private key or passphrase, and never ask me to paste one. Do not run sign-i2pd.sh yourself: it asks for a passphrase, so I run it in my own MSYS2 UCRT64 terminal.
- Do not add Windows Defender exclusions and do not import certificates into a Windows certificate store. Give me the command instead.
- Install only what step 1 lists (MSYS2 itself, if missing, needs my go-ahead first).
- Do not use em dashes or en dashes in anything you write.

## Step 0: questions first
Before doing anything, ask me these in one message:
1. Windows folder for the finished files (default C:\i2pd).
2. Copy the default config files into %APPDATA%\i2pd, adding only files that do not exist yet? (default yes)

## Step 1: MSYS2, packages and scripts
- Check that C:\msys64\usr\bin\bash.exe exists. If not, ask me before installing MSYS2 (`winget install --id MSYS2.MSYS2 -e`, or the installer from msys2.org; it needs 64-bit Windows 10 1809 or newer).
- Update MSYS2: `pacman -Syu --noconfirm`. If it says the core was updated and the shell must restart, run the same command once more.
- Install: `pacman -S --needed --noconfirm base-devel git perl gnupg openssl mingw-w64-ucrt-x86_64-gcc mingw-w64-ucrt-x86_64-boost mingw-w64-ucrt-x86_64-miniupnpc mingw-w64-ucrt-x86_64-zlib mingw-w64-ucrt-x86_64-osslsigncode`
- Inside MSYS2: if ~/I2P-pub exists, run `git -C ~/I2P-pub pull --ff-only`; otherwise `git clone https://github.com/gjdunga/I2P-pub ~/I2P-pub`. Show me `git -C ~/I2P-pub log -1 --format='%H %s'` and `sha256sum ~/I2P-pub/scripts/*.sh`. If scripts/build-i2pd-msys2.sh or scripts/sign-i2pd.sh is missing, stop and tell me.

## Step 2: Gpg4win check (read only)
- Find gpg.exe: "C:\Program Files\GnuPG\bin\gpg.exe" (Gpg4win 5), then "C:\Program Files (x86)\GnuPG\bin\gpg.exe" (Gpg4win 4). If neither exists, tell me to install Gpg4win (docs/GPG4WIN.md in the repo) and continue with the build meanwhile.
- Show the first line of `gpg.exe --version`.
- Run `gpg.exe --batch --with-colons --list-secret-keys` and look for the `ssb` line whose field 5 is `649B8D10DC99F436`. Report one of: usable (field 15 is not `#`, field 2 has no e, r or d), stub (field 15 is `#`: only the public part is there), expired or revoked, or missing. Unless it is usable, point me to the section "Put the signing subkey into Kleopatra" in docs/GPG4WIN.md and continue with the build.

## Step 3: build
Run `~/I2P-pub/scripts/build-i2pd-msys2.sh` inside MSYS2. It builds in ~/i2pd-build (C:\msys64\home\<me>\i2pd-build) and takes about 10 to 30 minutes. Success looks like "OK:" lines for the i2pd tag signature (signer 951928BB317024EFD053D73C66F6C87B98EBCFE2), the OpenSSL signature, each build step, "only Windows system DLLs", "ASLR, DEP and high-entropy VA enabled" and the OpenSSL configuration folder, then the BUILDINFO.txt contents and "Done: <path>". If the build fails because i2pd.exe or an object file is missing or access is denied, Defender has probably quarantined it: tell me and stop; do not work around it.

## Step 4: stage (still unsigned)
- Turn the folder from question 1 into its MSYS2 path with `cygpath -u`, create it, and copy ~/i2pd-build/out/i2pd.exe, SHA256SUMS and BUILDINFO.txt into it. Delete an i2pd.exe.asc already in that folder: it belongs to an older exe.
- Check the copy from PowerShell: `(Get-FileHash '<Windows folder>\i2pd.exe' -Algorithm SHA256).Hash` must match SHA256SUMS (ignoring case). If the copy fails or the file disappears, Defender has probably quarantined it: tell me, and do not work around it.
- If question 2 was yes: inside MSYS2, `A="$(cygpath -u "$APPDATA")/i2pd"`, create it, then `cp -r --update=none ~/i2pd-build/out/contrib/. "$A/"` so existing files are never overwritten. The certificates folder matters: the shipped i2pd.conf sets `verify = true` under [reseed], which checks reseed data against those certificates.

## Step 5: I sign it
Tell me to open the "MSYS2 UCRT64" terminal from the Start menu and run, with the MSYS2 path of the folder from question 1:
`~/I2P-pub/scripts/sign-i2pd.sh /c/i2pd/i2pd.exe`
Tell me what to expect:
- First run only: it asks me twice to choose a passphrase (8 or more characters) for the new Authenticode key, which it keeps in %USERPROFILE%\codesign.
- Later runs: it asks for that passphrase once, with three tries.
- Gpg4win opens its own passphrase window for my OpenPGP key. It can open behind other windows.
- Exit code 0: both signatures made and checked. 1: it stopped before changing the exe and says why. 2: Authenticode is done but the OpenPGP step failed; I fix the cause and run it again.
Then wait until I say I am done.

## Step 6: verify
Inside MSYS2, in the Windows folder (through its /c/... path):
- `osslsigncode verify -CAfile "$(cygpath -u "$USERPROFILE")/codesign/codesign.crt" -TSA-CAfile /ucrt64/etc/ssl/certs/ca-bundle.crt -in i2pd.exe` must show "Signature verification: ok" and "Timestamp Server Signature verification: ok".
- `sha256sum -c SHA256SUMS` must pass.
- Independent OpenPGP check with MSYS2's gpg, not Gpg4win: make a throwaway GNUPGHOME with `mktemp -d`, import my public key from https://keys.openpgp.org/vks/v1/by-fingerprint/EAC0A2AE65CC6C9762DD6AF06877843761D5C6E6 (public key only) and confirm its primary fingerprint is EAC0A2AE65CC6C9762DD6AF06877843761D5C6E6. Then `gpg --status-fd 1 --verify i2pd.exe.asc i2pd.exe` must print a VALIDSIG line whose first fingerprint is 892D8AB13ADF68280CDE92B8649B8D10DC99F436 (the signing subkey) and whose last field is EAC0A2AE65CC6C9762DD6AF06877843761D5C6E6. Delete the throwaway folder afterwards.
- From PowerShell: Get-FileHash of i2pd.exe must match SHA256SUMS, and codesign.cer (the public certificate, copied there by the script) must be in the folder.
- Give me these to run myself in PowerShell (do not run them):
  - one-time trust for my own certificate: `certutil -user -addstore Root "<Windows folder>\codesign.cer"` (Windows asks me to confirm)
  - check: `Get-AuthenticodeSignature "<Windows folder>\i2pd.exe" | Format-List Status, StatusMessage` (should say Valid after the import)
  - undo the trust later if I want: `certutil -user -delstore Root "Local i2pd builds"`
  - optional OpenPGP check in Kleopatra: File, Decrypt/Verify, pick i2pd.exe.asc (i2pd.exe must be in the same folder)

## Step 7: report
Tell me: the MSYS2 package versions from BUILDINFO.txt, the I2P-pub commit and script checksums, the Gpg4win (gpg.exe) version, each verification result, the SHA-256 of the signed exe, which files went where, and anything that did not go as described above.
