#!/usr/bin/env bash
# Build i2pd 3.0.0 for 64-bit Windows natively, in the MSYS2 UCRT64 shell.
# This is the toolchain i2pd's own Windows CI uses (MSYS2 GCC, UCRT runtime, Boost, miniupnpc), with UPnP.
# OpenSSL is the exception: MSYS2 has moved to OpenSSL 4, so this script builds the 3.5 LTS series from its
# signed release instead. The i2pd tag signature and the OpenSSL release signature are checked.
#
# Usage, in the MSYS2 UCRT64 terminal: build-i2pd-msys2.sh [build-root]   (default: ~/i2pd-build)
# Needs: pacman -S --needed base-devel git perl gnupg mingw-w64-ucrt-x86_64-gcc mingw-w64-ucrt-x86_64-boost \
#        mingw-w64-ucrt-x86_64-miniupnpc mingw-w64-ucrt-x86_64-zlib
# (sign-i2pd.sh also needs openssl, mingw-w64-ucrt-x86_64-osslsigncode and mingw-w64-ucrt-x86_64-ca-certificates)
set -euo pipefail

die() { echo "FAILED: $*" >&2; exit 1; }

[ "${MSYSTEM:-}" = UCRT64 ] || die "run this in the MSYS2 UCRT64 terminal (MSYSTEM is '${MSYSTEM:-unset}')"
MP="${MINGW_PREFIX:-/ucrt64}"
ROOT="${1:-$HOME/i2pd-build}"
JOBS="$(nproc)"
PREFIX="$ROOT/prefix"
SRC="$ROOT/src"
DL="$ROOT/downloads"
LOGS="$ROOT/logs"
OUT="$ROOT/out"

I2PD_TAG=3.0.0
I2PD_SIGNER=951928BB317024EFD053D73C66F6C87B98EBCFE2    # R4SAS, i2pd release signer
OPENSSL_VER=3.5.10
OPENSSL_SIGNER=C46ED3F2CBEFDA1FDAADA44264ED7B1DCCE71CB2  # OpenSSL release key
# Where the built OpenSSL looks for openssl.cnf at run time: OpenSSL's own Windows default, writable only by
# administrators. Left to Configure, it would be a path under this build folder.
OSSL_DIR="C:/Program Files/Common Files/SSL"

for c in git curl gpg make perl gcc g++ windres objdump cygpath sha256sum; do
	command -v "$c" >/dev/null || die "missing: $c"
done
# Another compiler on the PATH (Strawberry Perl, an older MinGW) would build against the wrong runtime.
[ "$(command -v gcc)" = "$MP/bin/gcc" ] || die "gcc is $(command -v gcc), not MSYS2's $MP/bin/gcc"
for l in libboost_filesystem-mt.a libboost_program_options-mt.a libboost_json-mt.a libboost_url-mt.a libboost_charconv-mt.a libz.a libminiupnpc.a; do
	[ -f "$MP/lib/$l" ] || die "missing $MP/lib/$l (install the packages listed at the top of this script)"
done
GCC_MAJOR="$(gcc -dumpversion | grep -oE '^[0-9]+')"
[ "$GCC_MAJOR" -ge 12 ] || die "GCC $GCC_MAJOR is too old (need 12+)"
echo "MSYS2 UCRT64, GCC $(gcc -dumpversion), $JOBS jobs, build root $ROOT"

mkdir -p "$PREFIX/include" "$PREFIX/lib" "$SRC" "$DL" "$LOGS"
export GNUPGHOME="$ROOT/gnupg"        # throwaway keyring for MSYS2's gpg; Gpg4win is not involved here
mkdir -p "$GNUPGHOME"
chmod 700 "$GNUPGHOME"

echo "### i2pd $I2PD_TAG source and tag signature"
[ -d "$SRC/i2pd/.git" ] || git clone -q -c advice.detachedHead=false -c core.autocrlf=false --depth 1 --branch "$I2PD_TAG" \
	https://github.com/PurpleI2P/i2pd.git "$SRC/i2pd"
curl -fsS "https://keys.openpgp.org/vks/v1/by-fingerprint/$I2PD_SIGNER" | gpg --quiet --import
git -C "$SRC/i2pd" verify-tag --raw "$I2PD_TAG" 2>&1 | grep -q "VALIDSIG.*$I2PD_SIGNER" \
	|| die "i2pd tag is not signed by $I2PD_SIGNER"
echo "OK: tag $I2PD_TAG ($(git -C "$SRC/i2pd" rev-parse --short HEAD)) signed by $I2PD_SIGNER"

echo "### OpenSSL $OPENSSL_VER"
O="openssl-$OPENSSL_VER.tar.gz"
B="https://github.com/openssl/openssl/releases/download/openssl-$OPENSSL_VER"
[ -f "$DL/$O" ] || curl -fsSL -o "$DL/$O" "$B/$O"
curl -fsSL -o "$DL/$O.asc" "$B/$O.asc"
curl -fsSL https://openssl-library.org/source/pubkeys.asc | gpg --quiet --import
gpg --status-fd 1 --verify "$DL/$O.asc" "$DL/$O" 2>/dev/null | grep -q "VALIDSIG.*$OPENSSL_SIGNER" \
	|| die "$O is not signed by $OPENSSL_SIGNER"
echo "OK: $O signed by $OPENSSL_SIGNER"
if [ ! -f "$PREFIX/lib/libcrypto.a" ]; then
	rm -rf "$SRC/openssl-$OPENSSL_VER"
	tar xzf "$DL/$O" -C "$SRC"
	(
		cd "$SRC/openssl-$OPENSSL_VER"
		./Configure mingw64 --prefix="$PREFIX" --libdir=lib no-shared no-module no-dso no-engine no-tests no-docs
		# Set the run-time directories when compiling; nothing is loaded from ENGINESDIR or MODULESDIR (no-dso).
		make -j"$JOBS" OPENSSLDIR="$OSSL_DIR" ENGINESDIR="$OSSL_DIR/engines-3" MODULESDIR="$OSSL_DIR/ossl-modules"
		make install_sw
	) > "$LOGS/openssl.log" 2>&1 || { tail -30 "$LOGS/openssl.log"; die "OpenSSL build, see $LOGS/openssl.log"; }
fi
echo "OK: OpenSSL built"

# Makefile.mingw links $(MINGW_PREFIX)/lib/{libboost_*-mt.a,libssl.a,libcrypto.a,libz.a}: give it one folder
# holding the pinned OpenSSL next to MSYS2's Boost and zlib.
for l in libboost_filesystem-mt.a libboost_program_options-mt.a libboost_json-mt.a libboost_url-mt.a libboost_charconv-mt.a libz.a; do
	cp "$MP/lib/$l" "$PREFIX/lib/"
done

echo "### i2pd"
LINK_CXX="g++"
if [ "$GCC_MAJOR" -lt 15 ]; then
	# GCC bug 110572 (fixed in GCC 15), see build-i2pd-win64.sh.
	LINK_CXX="g++ -Wl,--allow-multiple-definition"
	echo "applying GCC 110572 link workaround for GCC $GCC_MAJOR"
fi
# GCC is a native Windows program: hand it Windows paths. CPATH puts the pinned OpenSSL headers ahead of any
# OpenSSL headers MSYS2 may have installed.
WPREFIX="$(cygpath -m "$PREFIX")"
# i2pd 3.0.0's Makefile.mingw link list, plus what current MSYS2 Boost needs: its static Boost.JSON calls into
# Boost.Charconv, which uses GCC's quadmath. i2pd's development branch adds the same three (charconv after json
# and url, then -lbcrypt and -lquadmath). Passing LDLIBS here changes only the link list, not the i2pd source.
L="$WPREFIX/lib"
I2PD_LDLIBS="-lminiupnpc $L/libboost_filesystem-mt.a $L/libboost_program_options-mt.a $L/libboost_json-mt.a"
I2PD_LDLIBS+=" $L/libboost_url-mt.a $L/libboost_charconv-mt.a $L/libssl.a $L/libcrypto.a $L/libz.a"
I2PD_LDLIBS+=" -lwsock32 -lws2_32 -liphlpapi -lcrypt32 -lgdi32 -lole32 -luuid -lpthread -lbcrypt -lquadmath"
(
	cd "$SRC/i2pd"
	make clean
	CPATH="$WPREFIX/include" make -j"$JOBS" DEBUG=no USE_UPNP=yes CXX="$LINK_CXX" MINGW_PREFIX="$WPREFIX" \
		LDLIBS="$I2PD_LDLIBS" i2pd
) > "$LOGS/i2pd.log" 2>&1 || { tail -30 "$LOGS/i2pd.log"; die "i2pd build, see $LOGS/i2pd.log"; }
echo "OK: i2pd built"

echo "### checks"
EXE="$SRC/i2pd/i2pd.exe"
# Static build: only Windows system DLLs. An MSYS2 DLL here would make the exe depend on this MSYS2 install.
DLLS="$(objdump -p "$EXE" | awk '/DLL Name:/ { print $3 }')"
echo "Imports: $(echo "$DLLS" | tr '\n' ' ')"
if echo "$DLLS" | grep -iqE '^(lib|zlib|boost|miniupnpc)'; then die "i2pd.exe depends on non-system DLLs"; fi
echo "OK: only Windows system DLLs"
DLLCHAR="$(objdump -p "$EXE" | awk '/^DllCharacteristics/ { print $2 }')"
for bit in 20:high-entropy-VA 40:ASLR 100:DEP; do
	(( 0x$DLLCHAR & 0x${bit%%:*} )) || die "${bit#*:} is not enabled (DllCharacteristics $DLLCHAR)"
done
echo "OK: ASLR, DEP and high-entropy VA enabled"
grep -aq "OPENSSLDIR: \"$OSSL_DIR\"" "$EXE" || die "i2pd.exe does not use OPENSSLDIR $OSSL_DIR"
echo "OK: OpenSSL configuration folder is $OSSL_DIR"

echo "### output"
rm -rf "$OUT"
mkdir -p "$OUT/contrib"
cp "$EXE" "$OUT/"
# The same data files the official installer puts in %APPDATA%\i2pd
cp -r "$SRC/i2pd/contrib/"{i2pd.conf,tunnels.conf,subscriptions.txt,certificates,tunnels.d,webconsole,torrents} "$OUT/contrib/"
{
	echo "i2pd $I2PD_TAG $(git -C "$SRC/i2pd" rev-parse HEAD), tag signed by $I2PD_SIGNER"
	echo "OpenSSL $OPENSSL_VER from the signed release, OPENSSLDIR $OSSL_DIR"
	echo "Built $(date -u '+%Y-%m-%d %H:%M UTC') with MSYS2 UCRT64 packages:"
	pacman -Q mingw-w64-ucrt-x86_64-gcc mingw-w64-ucrt-x86_64-binutils mingw-w64-ucrt-x86_64-crt-git \
		mingw-w64-ucrt-x86_64-boost mingw-w64-ucrt-x86_64-miniupnpc mingw-w64-ucrt-x86_64-zlib 2>/dev/null | sed 's/^/  /'
} > "$OUT/BUILDINFO.txt"
cat "$OUT/BUILDINFO.txt"
(cd "$OUT" && sha256sum i2pd.exe > SHA256SUMS && cat SHA256SUMS)
echo "Done: $OUT ($(cygpath -w "$OUT"))"
