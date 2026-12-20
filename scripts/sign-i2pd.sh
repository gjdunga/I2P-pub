#!/usr/bin/env bash
# Sign a locally built i2pd.exe, in this order:
#   1. Authenticode, with a self-signed code signing certificate (osslsigncode).
#   2. A detached OpenPGP signature (i2pd.exe.asc) made by Gpg4win on Windows, with the key in Kleopatra.
# The order matters: Authenticode rewrites the exe, which would break an earlier OpenPGP signature.
#
# Runs in WSL Ubuntu or in the MSYS2 UCRT64 terminal:
#   WSL:    sign-i2pd.sh /mnt/c/i2pd/i2pd.exe   (the exe must be on a Windows drive)
#   MSYS2:  sign-i2pd.sh /c/i2pd/i2pd.exe
# Run it yourself in a terminal. It asks for the Authenticode key passphrase without echo (on the first run,
# it creates the certificate and asks you to choose that passphrase, twice). Gpg4win asks for the OpenPGP
# passphrase in its own window. Without a terminal, the passphrase lines are read from standard input.
#
# Exit codes: 0 both signatures made and checked
#             1 stopped before the exe was changed
#             2 Authenticode done, OpenPGP step failed (fix it and run again; re-signing is safe)
#
# Settings (environment variables):
#   GPG_SUBKEY     OpenPGP signing subkey, 16 or 40 hex digits (default 649B8D10DC99F436)
#   GPG_BIN        Gpg4win's gpg.exe (default: found automatically)
#   CODESIGN_DIR   folder for the Authenticode key and certificate
#                  (default: ~/codesign in WSL, %USERPROFILE%\codesign in MSYS2)
#   CODESIGN_NAME  certificate name, used only when it is first created (default "Local i2pd builds")
set -euo pipefail

die() { echo "STOPPED: $*" >&2; exit 1; }

[ $# -eq 1 ] || die "usage: $0 <Windows drive path>/i2pd.exe"
[ -f "$1" ] || die "no such file: $1"

# MSYS2 and WSL each have their own path converter and their own way to feed osslsigncode a passphrase.
if [ -n "${MSYSTEM:-}" ] && command -v cygpath >/dev/null; then
	PLATFORM="MSYS2 $MSYSTEM"
	to_win() { cygpath -w "$1"; }
	to_unix() { cygpath -u "$1"; }
	READPASS="-"                        # osslsigncode for Windows reads the passphrase from stdin with "-"
	DEFAULT_DIR="$(cygpath -u "$USERPROFILE")/codesign"   # MSYS2's chmod does not restrict NTFS access
	TSA_CA="${MINGW_PREFIX:-/ucrt64}/etc/ssl/certs/ca-bundle.crt"   # from MSYS2's ca-certificates package
elif command -v wslpath >/dev/null; then
	PLATFORM="WSL"
	to_win() { wslpath -w "$1"; }
	to_unix() { wslpath -u "$1"; }
	READPASS="/dev/stdin"               # Ubuntu's osslsigncode 2.8 does not know "-"
	DEFAULT_DIR="$HOME/codesign"
	TSA_CA="/etc/ssl/certs/ca-certificates.crt"                     # from Ubuntu's ca-certificates package
else
	die "run this in WSL or in the MSYS2 UCRT64 terminal"
fi

EXE="$(realpath "$1")"
OUTDIR="$(dirname "$EXE")"
DIR="${CODESIGN_DIR:-$DEFAULT_DIR}"
NAME="${CODESIGN_NAME:-Local i2pd builds}"
GPG_SUBKEY="$(printf '%s' "${GPG_SUBKEY:-649B8D10DC99F436}" | tr 'a-f' 'A-F')"
KEY="$DIR/codesign.key"
CRT="$DIR/codesign.crt"
CER="$DIR/codesign.cer"
TSA="http://timestamp.digicert.com"

echo "### Checks on $PLATFORM (the exe is not touched until all of them pass)"
for c in osslsigncode openssl sha256sum; do
	command -v "$c" >/dev/null || die "missing: $c"
done
# Public CA certificates, to check the timestamp authority's signature (osslsigncode for Windows has no default).
[ -f "$TSA_CA" ] || die "missing $TSA_CA (install the ca-certificates package)"
[[ "$GPG_SUBKEY" =~ ^([0-9A-F]{16}|[0-9A-F]{40})$ ]] || die "GPG_SUBKEY must be 16 or 40 hex digits: $GPG_SUBKEY"
KID="${GPG_SUBKEY: -16}"

# Gpg4win 5 installs GnuPG under Program Files, Gpg4win 4 under Program Files (x86). MSYS2 has a gpg.exe of
# its own, so the PATH is only searched in WSL.
if [ -z "${GPG_BIN:-}" ]; then
	CANDIDATES=("$(to_unix 'C:\Program Files\GnuPG\bin\gpg.exe')" "$(to_unix 'C:\Program Files (x86)\GnuPG\bin\gpg.exe')")
	if [ "$PLATFORM" = WSL ]; then CANDIDATES+=("$(command -v gpg.exe || true)"); fi
	for c in "${CANDIDATES[@]}"; do
		if [ -n "$c" ] && [ -f "$c" ]; then GPG_BIN="$c"; break; fi
	done
fi
[ -n "${GPG_BIN:-}" ] || die "Gpg4win's gpg.exe was not found. Install Gpg4win on Windows, or set GPG_BIN to the path of its gpg.exe."
[ -f "$GPG_BIN" ] || die "GPG_BIN does not exist: $GPG_BIN"
[[ "$GPG_BIN" == *.exe ]] || die "GPG_BIN must be Gpg4win's gpg.exe, not a Linux gpg: $GPG_BIN"
if [ "$PLATFORM" != WSL ]; then
	MSYS_ROOT="$(cygpath -m /)"
	[[ "$(cygpath -m "$GPG_BIN")" != "$MSYS_ROOT"/* ]] || die "GPG_BIN is MSYS2's own gpg ($GPG_BIN), not Gpg4win's"
fi

WIN_EXE="$(to_win "$EXE")"
[[ "$WIN_EXE" =~ ^[A-Za-z]:\\ ]] || die "$EXE is not on a Windows drive (Windows sees it as $WIN_EXE). Copy it to a Windows folder such as C:\\i2pd and sign it there."
echo "OK: $EXE is $WIN_EXE on Windows"

# Give gpg.exe a drive letter working folder instead of a \\wsl.localhost one.
cd "$OUTDIR"
# Start the agent first, so no later captured call is the one that spawns it.
GPGCONF="$(dirname "$GPG_BIN")/gpgconf.exe"
if [ -f "$GPGCONF" ]; then "$GPGCONF" --launch gpg-agent >/dev/null 2>&1 || true; fi
echo "OK: $("$GPG_BIN" --version | tr -d '\r' | sed -n 1p) at $GPG_BIN"

# Colon listing: field 2 validity (e expired, r revoked, d disabled), 5 key ID, 12 capabilities,
# 15 '#' when only a stub is present (the secret part is not on this machine).
LISTING="$("$GPG_BIN" --batch --with-colons --list-secret-keys 2>/dev/null | tr -d '\r')" || LISTING=""
awk -F: -v k="$KID" '($1 == "sec" || $1 == "ssb") && $5 == k && $2 !~ /[erd]/ && $12 ~ /s/ && $15 != "#" { f = 1 } END { exit !f }' <<<"$LISTING" \
	|| die "Gpg4win has no usable secret key for signing subkey $KID (not imported, only a stub, expired, or revoked). Import it in Kleopatra (File, Import), check it under the key's details, then run this again. Nothing was signed."
echo "OK: Gpg4win holds the secret part of signing subkey $KID"

# Passphrases are read here, kept in a shell variable, and handed over through pipes: never on a command
# line (visible to other processes) and never in a file.
ask() {
	local p=""
	if [ -t 0 ]; then
		IFS= read -rs -p "$1" p || true
		echo >&2
	else
		IFS= read -r p || true
	fi
	printf '%s' "$p"
}
key_opens() { printf '%s\n' "$1" | openssl pkey -in "$KEY" -passin stdin -noout >/dev/null 2>&1; }
trap 'PASS=""' EXIT

mkdir -p "$DIR"
chmod 700 "$DIR"
if [ ! -f "$KEY" ]; then
	echo "### Creating the Authenticode certificate (first run) in $DIR"
	PASS="$(ask "Choose a passphrase for the new certificate key (8 or more characters): ")"
	[ "${#PASS}" -ge 8 ] || die "passphrase too short; nothing was created"
	[ "$(ask "Repeat it: ")" = "$PASS" ] || die "the passphrases differ; nothing was created"
	CNF="$DIR/codesign.cnf"
	# Leaf certificate only: not a CA, usable for code signing and nothing else.
	printf '%s\n' \
		'[req]' \
		'prompt = no' \
		'distinguished_name = dn' \
		'x509_extensions = ext' \
		'[dn]' \
		"CN = $NAME" \
		'[ext]' \
		'basicConstraints = critical, CA:FALSE' \
		'keyUsage = critical, digitalSignature' \
		'extendedKeyUsage = critical, codeSigning' \
		'subjectKeyIdentifier = hash' > "$CNF"
	printf '%s\n' "$PASS" | openssl req -x509 -newkey rsa:3072 -sha256 -days 1095 -config "$CNF" \
		-keyout "$KEY" -out "$CRT" -passout stdin 2>/dev/null || { rm -f "$KEY" "$CRT"; die "certificate creation failed"; }
	chmod 600 "$KEY"
	openssl x509 -in "$CRT" -outform DER -out "$CER"
	echo "Created $CER (the public certificate; import it into Windows once)."
else
	[ -f "$CRT" ] || die "$KEY exists but $CRT is missing"
	tries=3
	[ -t 0 ] || tries=1
	PASS=""
	while [ "$tries" -gt 0 ]; do
		PASS="$(ask "Passphrase for the Authenticode key: ")"
		if key_opens "$PASS"; then break; fi
		PASS=""
		tries=$((tries - 1))
		echo "Wrong passphrase." >&2
	done
	[ -n "$PASS" ] || die "the Authenticode key did not open; $EXE is unchanged."
fi

echo "### 1. Authenticode"
# Write to a temp file so a failure leaves the original intact. An existing signature is replaced.
printf '%s\n' "$PASS" | osslsigncode sign -certs "$CRT" -key "$KEY" -readpass "$READPASS" -h sha256 \
	-n "i2pd (local build)" -ts "$TSA" \
	-in "$EXE" -out "$EXE.signed" || { rm -f "$EXE.signed"; die "Authenticode signing failed; $EXE is unchanged."; }
PASS=""
mv -f "$EXE.signed" "$EXE"
VERIFY="$(osslsigncode verify -CAfile "$CRT" -TSA-CAfile "$TSA_CA" -in "$EXE" 2>&1)" || { echo "$VERIFY" >&2; echo "Authenticode verification FAILED" >&2; exit 2; }
grep -E '^Signature verification: |^Timestamp Server Signature verification: |^Number of verified signatures: ' <<<"$VERIFY"
echo "OK: Authenticode-signed $EXE"

# Signing changed the file, so refresh its checksum.
sha256sum "$(basename "$EXE")" > SHA256SUMS
cat SHA256SUMS

echo "### 2. OpenPGP signature with Gpg4win"
echo "Enter your OpenPGP passphrase in the Gpg4win window on the Windows desktop (it can open behind other windows)."
rm -f "$EXE.asc"   # any older .asc no longer matches the file
if ! "$GPG_BIN" --armor --detach-sign --local-user "$KID!" --output "$WIN_EXE.asc" "$WIN_EXE"; then
	rm -f "$EXE.asc"
	echo "OpenPGP signing FAILED (cancelled, wrong passphrase, or a key problem). The Authenticode signature is in place." >&2
	echo "Fix it and run this script again: it re-signs Authenticode, then makes the .asc." >&2
	exit 2
fi
STATUS="$("$GPG_BIN" --status-fd 1 --verify "$WIN_EXE.asc" "$WIN_EXE" | tr -d '\r')" || STATUS=""
grep -qE "^\[GNUPG:\] VALIDSIG [0-9A-F]*$KID " <<<"$STATUS" \
	|| { echo "gpg.exe could not verify $EXE.asc as a signature by subkey $KID" >&2; exit 2; }
echo "OK: $EXE.asc is a good signature by subkey $KID"

cp -f "$CER" "$OUTDIR/codesign.cer"
echo "### Done"
ls -l "$EXE" "$EXE.asc" "$OUTDIR/SHA256SUMS" "$OUTDIR/codesign.cer"
