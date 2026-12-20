#!/usr/bin/env bash
# Sign a locally built i2pd.exe from WSL, in this order:
#   1. Authenticode, with a self-signed code signing certificate kept in ~/codesign (osslsigncode).
#   2. A detached OpenPGP signature (i2pd.exe.asc) made by Gpg4win on Windows, with the key in Kleopatra.
# The order matters: Authenticode rewrites the exe, which would break an earlier OpenPGP signature.
#
# Usage: sign-i2pd.sh /mnt/c/i2pd/i2pd.exe
#   Run it yourself in a WSL terminal. The Authenticode passphrase is asked in the terminal; the
#   OpenPGP passphrase is asked by Gpg4win's own window on the Windows desktop.
#   The exe must be on a Windows drive, so gpg.exe gets a plain C:\ path.
#   The first run creates the certificate and asks you to choose its passphrase.
#
# Exit codes: 0 both signatures made and checked
#             1 stopped before the exe was changed
#             2 Authenticode done, OpenPGP step failed (fix it and run again; re-signing is safe)
#
# Settings (environment variables):
#   GPG_SUBKEY     OpenPGP signing subkey, 16 or 40 hex digits (default 649B8D10DC99F436)
#   GPG_BIN        Gpg4win's gpg.exe as a WSL path (default: found automatically)
#   CODESIGN_DIR   folder for the Authenticode key and certificate (default ~/codesign)
#   CODESIGN_NAME  certificate name, used only when it is first created (default "Local i2pd builds")
set -euo pipefail

die() { echo "STOPPED: $*" >&2; exit 1; }

[ $# -eq 1 ] || die "usage: $0 /mnt/c/<folder>/i2pd.exe"
[ -f "$1" ] || die "no such file: $1"
EXE="$(realpath "$1")"
OUTDIR="$(dirname "$EXE")"
DIR="${CODESIGN_DIR:-$HOME/codesign}"
NAME="${CODESIGN_NAME:-Local i2pd builds}"
GPG_SUBKEY="$(printf '%s' "${GPG_SUBKEY:-649B8D10DC99F436}" | tr 'a-f' 'A-F')"
KEY="$DIR/codesign.key"
CRT="$DIR/codesign.crt"
CER="$DIR/codesign.cer"
TSA="http://timestamp.digicert.com"

echo "### Checks (the exe is not touched until all of them pass)"
for c in osslsigncode openssl sha256sum wslpath; do
	command -v "$c" >/dev/null || die "missing: $c"
done
[[ "$GPG_SUBKEY" =~ ^([0-9A-F]{16}|[0-9A-F]{40})$ ]] || die "GPG_SUBKEY must be 16 or 40 hex digits: $GPG_SUBKEY"
KID="${GPG_SUBKEY: -16}"

# Gpg4win 5 installs GnuPG under Program Files, Gpg4win 4 under Program Files (x86).
if [ -z "${GPG_BIN:-}" ]; then
	for c in "/mnt/c/Program Files/GnuPG/bin/gpg.exe" "/mnt/c/Program Files (x86)/GnuPG/bin/gpg.exe" "$(command -v gpg.exe || true)"; do
		if [ -n "$c" ] && [ -f "$c" ]; then GPG_BIN="$c"; break; fi
	done
fi
[ -n "${GPG_BIN:-}" ] || die "Gpg4win's gpg.exe was not found. Install Gpg4win on Windows (it cannot be installed inside WSL), or set GPG_BIN to gpg.exe's /mnt/c/... path."
[ -f "$GPG_BIN" ] || die "GPG_BIN does not exist: $GPG_BIN"
[[ "$GPG_BIN" == *.exe ]] || die "GPG_BIN must be Gpg4win's gpg.exe, not a Linux gpg: $GPG_BIN"

WIN_EXE="$(wslpath -w "$EXE")"
[[ "$WIN_EXE" =~ ^[A-Za-z]:\\ ]] || die "$EXE is not on a Windows drive (Windows sees it as $WIN_EXE). Copy it to a Windows folder such as /mnt/c/i2pd and sign it there."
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

mkdir -p "$DIR"
chmod 700 "$DIR"
if [ ! -f "$KEY" ]; then
	echo "### Creating the Authenticode certificate (first run): choose a passphrase for its key"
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
	openssl req -x509 -newkey rsa:3072 -sha256 -days 1095 -config "$CNF" -keyout "$KEY" -out "$CRT"
	chmod 600 "$KEY"
	openssl x509 -in "$CRT" -outform DER -out "$CER"
	echo "Created $CER (the public certificate; import it into Windows once)."
fi

echo "### 1. Authenticode: enter the certificate key passphrase"
# Write to a temp file so a failure leaves the original intact. An existing signature is replaced.
osslsigncode sign -certs "$CRT" -key "$KEY" -askpass -h sha256 \
	-n "i2pd (local build)" -ts "$TSA" \
	-in "$EXE" -out "$EXE.signed" || { rm -f "$EXE.signed"; die "Authenticode signing failed; $EXE is unchanged."; }
mv -f "$EXE.signed" "$EXE"
VERIFY="$(osslsigncode verify -CAfile "$CRT" -in "$EXE" 2>&1)" || { echo "$VERIFY" >&2; echo "Authenticode verification FAILED" >&2; exit 2; }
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
