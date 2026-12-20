# Prompt: install everything, build, sign and verify i2pd on Windows x64 (Claude Code on Windows)

This is the native route, starting from a clean Windows x64 PC. Claude Code installs the build tools and repositories, builds i2pd 3.0.0 with MSYS2 UCRT64 (the toolchain i2pd's own Windows builds use) and stages the exe. You sign it, and Claude Code verifies the result. For the WSL route, use [PROMPT.md](PROMPT.md) instead.

## What gets installed, and by whom

| What | Why | Installed by |
|---|---|---|
| Claude Code for Windows | runs the prompt | you, below |
| Git for Windows (optional) | gives Claude Code a Bash shell; without it Claude Code uses PowerShell, which also works | you, below, if you want it |
| MSYS2, in `C:\msys64` | the build environment | the prompt, with winget |
| MSYS2 packages: GCC, Boost, miniupnpc, zlib, OpenSSL tools, osslsigncode, CA certificates, git, perl, gnupg, make | compiler, libraries, signing and checking tools | the prompt, with pacman |
| Gpg4win (GnuPG and Kleopatra) | your OpenPGP signature | the prompt, with winget (its installer window opens for you) |
| Repository [gjdunga/I2P-pub](https://github.com/gjdunga/I2P-pub) | the build and signing scripts | the prompt, git clone inside MSYS2 |
| i2pd source, tag 3.0.0, and OpenSSL 3.5.10 | what gets built | the build script downloads both and checks their release signatures |
| Your OpenPGP signing subkey in Kleopatra | the OpenPGP signature | you, following [docs/GPG4WIN.md](docs/GPG4WIN.md) (Claude Code never handles secret keys) |

Space and time: about 15 GB free on drive C, and roughly an hour in total, most of it downloads and the build. Network: github.com, the MSYS2 package mirrors, the winget sources, keys.openpgp.org, openssl-library.org, and timestamp.digicert.com when you sign.

## Before you paste the prompt

1. Check that this is 64-bit Windows 10 (1809 or newer) or Windows 11 on an x64 processor: Settings, System, About must say "64-bit operating system, x64-based processor".
2. In PowerShell, `winget --version` must print a version. If it does not, install "App Installer" from the Microsoft Store.
3. Install Claude Code (PowerShell, no administrator rights needed):

   ```powershell
   irm https://claude.ai/install.ps1 | iex
   ```

4. Optional, for a Bash shell in Claude Code:

   ```powershell
   winget install --id Git.Git -e --source winget
   ```

5. Open a new PowerShell window, then start Claude Code in a working folder:

   ```powershell
   mkdir C:\i2pd-work
   ```

   ```powershell
   cd C:\i2pd-work
   ```

   ```powershell
   claude
   ```

6. Paste everything below the line.

Expect Claude Code to ask before it runs commands, and Windows to ask you (User Account Control) to approve the MSYS2 and Gpg4win installers.

To remove the tools later: `winget uninstall --id MSYS2.MSYS2 -e` and `winget uninstall --id GnuPG.Gpg4win -e` (this keeps your keys in `%APPDATA%\gnupg`).

---

You are running in Claude Code on my Windows x64 PC; your shell is PowerShell or Git Bash. Goal: install what this build needs, build i2pd 3.0.0 as a 64-bit Windows exe natively with MSYS2 UCRT64, with the i2pd tag signature and the OpenSSL release signature verified, stage it in a Windows folder, then have me sign it and verify the result.

Background: I already reviewed the i2pd 3.0.0 source and the official Windows installer for malware. Both were clean; Windows Defender's "Trojan:Win32/Kepavll!rfn" on the installer was a false positive. I want my own build from the signed source tag. Signing has two parts: Authenticode with my self-signed certificate (key in %USERPROFILE%\codesign), then a detached OpenPGP signature made by Gpg4win (Kleopatra).

## Rules
- Install only what steps 2 and 3 list, only with winget (its default `winget` source) and MSYS2's pacman. No other installers, no install scripts from the web, no Chocolatey. Do not open an elevated shell yourself; when an installer needs administrator rights, Windows asks me.
- Do not change system settings (PATH, execution policy, Defender, firewall, certificate stores) beyond what the installers do themselves. If something needs such a change, tell me what and why, and let me do it.
- The scripts are in my repository https://github.com/gjdunga/I2P-pub under scripts/. Use them as they are. If a step fails, stop and show me the end of its log in ~/i2pd-build/logs (inside MSYS2). Do not patch the i2pd source or the scripts, skip a verification, or change a pinned version or checksum without asking me first.
- Run every MSYS2 command inside MSYS2's UCRT64 environment by wrapping it. From PowerShell:
  `$env:MSYSTEM='UCRT64'; $env:CHERE_INVOKING='1'; C:\msys64\usr\bin\bash.exe -lc '<command>'`
  From Git Bash:
  `MSYSTEM=UCRT64 CHERE_INVOKING=1 /c/msys64/usr/bin/bash.exe -lc '<command>'`
  Inside the wrapper, `echo $MSYSTEM; command -v gcc` must print UCRT64 and /ucrt64/bin/gcc once the packages are installed. Do not run build commands in Git Bash or PowerShell directly.
- Gpg4win is my OpenPGP provider; my signing key lives only in Kleopatra. Use Gpg4win's gpg.exe only for `--version`, `--list-secret-keys` (key metadata, no secret material) and `--verify`. Never sign, import, export, delete or edit keys with it, and do not touch my Windows GnuPG home folder. MSYS2's own gpg (/usr/bin/gpg) is for verification only, in throwaway GNUPGHOME folders made with mktemp; do not mix the two up.
- Never read, print, copy or export a private key or passphrase, and never ask me to paste one. Do not run sign-i2pd.sh yourself: it asks for a passphrase, so I run it in my own MSYS2 UCRT64 terminal.
- Do not add Windows Defender exclusions and do not import certificates into a Windows certificate store. Give me the command instead.
- Do not use em dashes or en dashes in anything you write.

## Step 0: questions first
Before doing anything, ask me these in one message:
1. Windows folder for the finished files (default C:\i2pd).
2. Copy the default config files into %APPDATA%\i2pd, adding only files that do not exist yet? (default yes)

## Step 1: check the PC (read only)
Run these from PowerShell (in Git Bash, through `powershell.exe -NoProfile -Command`) and show me the results as one table:
- `[Environment]::Is64BitOperatingSystem` must be True and `$env:PROCESSOR_ARCHITECTURE` must be AMD64. If not, stop: this prompt is for x64 PCs.
- `[Environment]::OSVersion.Version` build 17763 or higher (Windows 10 1809).
- Free space on C: `[math]::Round((Get-PSDrive C).Free / 1GB, 1)` GB; warn me below 15.
- `winget --version`. If winget is missing, stop and tell me to install App Installer from the Microsoft Store.
- Already installed or not: `C:\msys64\usr\bin\bash.exe`; Gpg4win's `C:\Program Files\GnuPG\bin\gpg.exe` (Gpg4win 5) or `C:\Program Files (x86)\GnuPG\bin\gpg.exe` (Gpg4win 4); `git --version` (Git for Windows, optional).
- The length of the machine and user PATH: `[Environment]::GetEnvironmentVariable('Path','Machine').Length` and the same with 'User'. Only report them; a very long PATH can make the GnuPG part of the Gpg4win installer stop with "PATH env variable too big".

## Step 2: programs, with winget
Do this only for what step 1 found missing. For each, first run `winget show --id <id> -e --source winget` and show me its Version and Publisher lines. If the id is not found, or the publisher is not the one named here, stop and ask me.
- MSYS2: id `MSYS2.MSYS2`, publisher "The MSYS2 Developers". Install with `winget install --id MSYS2.MSYS2 -e --source winget --accept-package-agreements --accept-source-agreements`. Afterwards `C:\msys64\usr\bin\bash.exe` must exist; if MSYS2 went to another folder, stop and tell me.
- Gpg4win: id `GnuPG.Gpg4win`, publisher "The Gpg4win Project". Tell me first that its installer window will open and that I keep the default components (GnuPG and Kleopatra are the ones that matter). Then `winget install --id GnuPG.Gpg4win -e --source winget --interactive --accept-package-agreements --accept-source-agreements`. Afterwards one of the two gpg.exe paths from step 1 must exist; show the first line of its `--version`. If the installer stops with "PATH env variable too big", tell me: the fix is that I shorten my PATH and run the installer again, not that you change PATH.
- The first run of a fresh MSYS2 sets up its home folder and package keys: run `echo $MSYSTEM; uname -a` through the wrapper once and show the output.

## Step 3: MSYS2 update and packages
Through the wrapper:
- `pacman -Syu --noconfirm`. If it says core packages were updated and MSYS2 must restart, run the same command again until it reports nothing to do.
- `pacman -S --needed --noconfirm base-devel git perl gnupg openssl mingw-w64-ucrt-x86_64-gcc mingw-w64-ucrt-x86_64-boost mingw-w64-ucrt-x86_64-miniupnpc mingw-w64-ucrt-x86_64-zlib mingw-w64-ucrt-x86_64-osslsigncode mingw-w64-ucrt-x86_64-ca-certificates`
- Check: `echo $MSYSTEM; command -v gcc osslsigncode openssl gpg git make perl; ls /ucrt64/etc/ssl/certs/ca-bundle.crt` must show UCRT64, gcc and osslsigncode under /ucrt64/bin, gpg as /usr/bin/gpg, and the CA bundle. Show `pacman -Q mingw-w64-ucrt-x86_64-gcc mingw-w64-ucrt-x86_64-boost mingw-w64-ucrt-x86_64-osslsigncode`.

## Step 4: the repository
Inside MSYS2: if ~/I2P-pub exists, run `git -C ~/I2P-pub pull --ff-only`; otherwise `git clone https://github.com/gjdunga/I2P-pub ~/I2P-pub`. Show me `git -C ~/I2P-pub log -1 --format='%H %s'` and `sha256sum ~/I2P-pub/scripts/*.sh`. If scripts/build-i2pd-msys2.sh or scripts/sign-i2pd.sh is missing, stop and tell me. Nothing else needs cloning by hand: the build script fetches the i2pd source (https://github.com/PurpleI2P/i2pd, tag 3.0.0) and the OpenSSL 3.5.10 release itself, and checks both signatures.

## Step 5: my signing key in Gpg4win (read only)
- Run Gpg4win's `gpg.exe --batch --with-colons --list-secret-keys` and look for the `ssb` line whose field 5 is `649B8D10DC99F436`. Report one of: usable (field 15 is not `#`, field 2 has no e, r or d), stub (field 15 is `#`: only the public part is there), expired or revoked, or missing.
- Unless it is usable, tell me to follow the section "Put the signing subkey into Kleopatra" in ~/I2P-pub/docs/GPG4WIN.md (on Windows: C:\msys64\home\<my user name>\I2P-pub\docs\GPG4WIN.md, or https://github.com/gjdunga/I2P-pub/blob/main/docs/GPG4WIN.md). I do that myself, on my own; you do not touch keys. Continue with the build meanwhile.

## Step 6: build
Run `~/I2P-pub/scripts/build-i2pd-msys2.sh` inside MSYS2. It builds in ~/i2pd-build (C:\msys64\home\<me>\i2pd-build) and takes about 10 to 30 minutes. Success looks like "OK:" lines for the i2pd tag signature (signer 951928BB317024EFD053D73C66F6C87B98EBCFE2), the OpenSSL signature, each build step, "only Windows system DLLs", "ASLR, DEP and high-entropy VA enabled" and the OpenSSL configuration folder, then the BUILDINFO.txt contents and "Done: <path>". If the build fails because i2pd.exe or an object file is missing or access is denied, Defender has probably quarantined it: tell me and stop; do not work around it.

## Step 7: stage (still unsigned)
- Turn the folder from question 1 into its MSYS2 path with `cygpath -u`, create it, and copy ~/i2pd-build/out/i2pd.exe, SHA256SUMS and BUILDINFO.txt into it. Delete an i2pd.exe.asc already in that folder: it belongs to an older exe.
- Check the copy from PowerShell: `(Get-FileHash '<Windows folder>\i2pd.exe' -Algorithm SHA256).Hash` must match SHA256SUMS (ignoring case). If the copy fails or the file disappears, Defender has probably quarantined it: tell me, and do not work around it.
- If question 2 was yes: inside MSYS2, `A="$(cygpath -u "$APPDATA")/i2pd"`, create it, then `cp -r --update=none ~/i2pd-build/out/contrib/. "$A/"` so existing files are never overwritten. The certificates folder matters: the shipped i2pd.conf sets `verify = true` under [reseed], which checks reseed data against those certificates.

## Step 8: I sign it
- First repeat the key check from step 5. If the subkey is not usable yet, remind me of the GPG4WIN.md section and wait until I say it is imported, then check again.
- Tell me to open "MSYS2 UCRT64" from the Start menu and run, with the MSYS2 path of the folder from question 1:
  `~/I2P-pub/scripts/sign-i2pd.sh /c/i2pd/i2pd.exe`
- Tell me what to expect:
  - First run only: it asks me twice to choose a passphrase (8 or more characters) for the new Authenticode key, which it keeps in %USERPROFILE%\codesign.
  - Later runs: it asks for that passphrase once, with three tries.
  - Gpg4win opens its own passphrase window for my OpenPGP key. It can open behind other windows.
  - Exit code 0: both signatures made and checked. 1: it stopped before changing the exe and says why. 2: Authenticode is done but the OpenPGP step failed; I fix the cause and run it again.
- Then wait until I say I am done.

## Step 9: verify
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

## Step 10: report
Tell me:
- what you installed in steps 2 and 3, with versions (`winget list --id MSYS2.MSYS2 -e`, `winget list --id GnuPG.Gpg4win -e`, and the pacman versions), and what was already there;
- the I2P-pub commit and script checksums;
- the MSYS2 package versions from BUILDINFO.txt and the Gpg4win (gpg.exe) version;
- each verification result and the SHA-256 of the signed exe;
- which files went where;
- anything that did not go as described above.
