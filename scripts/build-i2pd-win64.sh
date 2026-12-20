#!/usr/bin/env bash
# Cross-compile i2pd 3.0.0 for 64-bit Windows on Ubuntu (WSL or native).
# Every input is verified: i2pd tag signature, OpenSSL release signature, Boost SHA-256.
# Usage: build-i2pd-win64.sh [build-root]     (default: ~/i2pd-build)
# Needs: git curl gnupg make perl xz-utils file g++-mingw-w64-x86-64-posix
#        gcc-mingw-w64-x86-64-posix binutils-mingw-w64-x86-64 libz-mingw-w64-dev
set -euo pipefail

ROOT="${1:-$HOME/i2pd-build}"
JOBS="$(nproc)"
HOST=x86_64-w64-mingw32
CXX="$HOST-g++-posix"
CC="$HOST-gcc-posix"
PREFIX="$ROOT/prefix"
SRC="$ROOT/src"
DL="$ROOT/downloads"
LOGS="$ROOT/logs"
OUT="$ROOT/out"

I2PD_TAG=3.0.0
I2PD_SIGNER=951928BB317024EFD053D73C66F6C87B98EBCFE2    # R4SAS, i2pd release signer
OPENSSL_VER=3.5.10
OPENSSL_SIGNER=C46ED3F2CBEFDA1FDAADA44264ED7B1DCCE71CB2  # OpenSSL release key
BOOST_VER=1.92.0
BOOST_SHA256=ea7b982002cc9dfbe59b0b217b206f470dc75f3de0bb2973d844118934d82411  # same pin as i2pd's CI
# Where the built OpenSSL looks for openssl.cnf at run time. Left to Configure, it would be a path under this
# build folder, which Windows resolves against the current drive (C:\home\...), a folder any local user can
# create. OpenSSL's own Windows default is only writable by administrators.
OSSL_DIR="C:/Program Files/Common Files/SSL"

for c in git curl gpg make perl xz file "$CXX" "$CC" "$HOST-windres" "$HOST-ar" "$HOST-objdump"; do
	command -v "$c" >/dev/null || { echo "missing: $c"; exit 1; }
done
[ -f "/usr/$HOST/lib/libz.a" ] || { echo "missing: libz-mingw-w64-dev"; exit 1; }
GCC_MAJOR="$("$CXX" -dumpversion | grep -oE '^[0-9]+')"
[ "$GCC_MAJOR" -ge 12 ] || { echo "MinGW GCC $GCC_MAJOR is too old (need 12+, for std::move_only_function)"; exit 1; }
echo "MinGW GCC $GCC_MAJOR ($CXX), $JOBS jobs, build root $ROOT"

mkdir -p "$PREFIX/include" "$PREFIX/lib" "$SRC" "$DL" "$LOGS"
export GNUPGHOME="$ROOT/gnupg"        # throwaway keyring, separate from your own
mkdir -p "$GNUPGHOME"
chmod 700 "$GNUPGHOME"

echo "### i2pd $I2PD_TAG source and tag signature"
[ -d "$SRC/i2pd/.git" ] || git clone -q -c advice.detachedHead=false --depth 1 --branch "$I2PD_TAG" \
	https://github.com/PurpleI2P/i2pd.git "$SRC/i2pd"
curl -fsS "https://keys.openpgp.org/vks/v1/by-fingerprint/$I2PD_SIGNER" | gpg --quiet --import
git -C "$SRC/i2pd" verify-tag --raw "$I2PD_TAG" 2>&1 | grep -q "VALIDSIG.*$I2PD_SIGNER" \
	|| { echo "FAILED: i2pd tag is not signed by $I2PD_SIGNER"; exit 1; }
echo "OK: tag $I2PD_TAG ($(git -C "$SRC/i2pd" rev-parse --short HEAD)) signed by $I2PD_SIGNER"

echo "### OpenSSL $OPENSSL_VER"
O="openssl-$OPENSSL_VER.tar.gz"
B="https://github.com/openssl/openssl/releases/download/openssl-$OPENSSL_VER"
[ -f "$DL/$O" ] || curl -fsSL -o "$DL/$O" "$B/$O"
curl -fsSL -o "$DL/$O.asc" "$B/$O.asc"
curl -fsSL https://openssl-library.org/source/pubkeys.asc | gpg --quiet --import
gpg --status-fd 1 --verify "$DL/$O.asc" "$DL/$O" 2>/dev/null | grep -q "VALIDSIG.*$OPENSSL_SIGNER" \
	|| { echo "FAILED: $O is not signed by $OPENSSL_SIGNER"; exit 1; }
echo "OK: $O signed by $OPENSSL_SIGNER"
if [ ! -f "$PREFIX/lib/libcrypto.a" ]; then
	rm -rf "$SRC/openssl-$OPENSSL_VER"
	tar xzf "$DL/$O" -C "$SRC"
	(
		cd "$SRC/openssl-$OPENSSL_VER"
		./Configure mingw64 CC="$CC" AR="$HOST-ar" RANLIB="$HOST-ranlib" RC="$HOST-windres" \
			--prefix="$PREFIX" --libdir=lib no-shared no-module no-dso no-engine no-tests no-docs
		# Configure cannot take a Windows path here (the Linux perl treats C:/ as relative), so set the
		# run-time directories when compiling. Nothing is loaded from ENGINESDIR or MODULESDIR (no-dso).
		make -j"$JOBS" OPENSSLDIR="$OSSL_DIR" ENGINESDIR="$OSSL_DIR/engines-3" MODULESDIR="$OSSL_DIR/ossl-modules"
		make install_sw
	) > "$LOGS/openssl.log" 2>&1 || { tail -30 "$LOGS/openssl.log"; exit 1; }
fi
echo "OK: OpenSSL built"

echo "### Boost $BOOST_VER"
X="boost-$BOOST_VER-b2-nodocs.tar.xz"
[ -f "$DL/$X" ] || curl -fsSL -o "$DL/$X" "https://github.com/boostorg/boost/releases/download/boost-$BOOST_VER/$X"
(cd "$DL" && echo "$BOOST_SHA256  $X" | sha256sum -c --quiet -) || { echo "FAILED: $X checksum"; exit 1; }
echo "OK: $X checksum"
if [ ! -f "$PREFIX/lib/libboost_url-mt.a" ]; then
	rm -rf "$SRC/boost-$BOOST_VER"
	tar xJf "$DL/$X" -C "$SRC"
	(
		cd "$SRC/boost-$BOOST_VER"
		./bootstrap.sh
		echo "using gcc : mingw : $CXX ;" > user-config.jam
		./b2 -j"$JOBS" --user-config=user-config.jam toolset=gcc-mingw target-os=windows threadapi=win32 \
			address-model=64 architecture=x86 link=static threading=multi variant=release --layout=system \
			--with-filesystem --with-program_options --with-json --with-url --prefix="$PREFIX" install
	) > "$LOGS/boost.log" 2>&1 || { tail -30 "$LOGS/boost.log"; exit 1; }
	# Makefile.mingw links MSYS2-style library names with the -mt suffix
	for l in filesystem program_options json url; do cp "$PREFIX/lib/libboost_$l.a" "$PREFIX/lib/libboost_$l-mt.a"; done
fi
echo "OK: Boost built"

# Makefile.mingw links $(MINGW_PREFIX)/lib/libz.a
cp "/usr/$HOST/lib/libz.a" "$PREFIX/lib/libz.a"

echo "### i2pd"
LINK_CXX="$CXX"
if [ "$GCC_MAJOR" -lt 15 ]; then
	# GCC bug 110572 (fixed in GCC 15): with -std=c++23 and static libstdc++, MinGW links fail with
	# "multiple definition of std::type_info::operator==". Both copies are the same comparison; keep the first.
	LINK_CXX="$CXX -Wl,--allow-multiple-definition"
	echo "applying GCC 110572 link workaround for GCC $GCC_MAJOR"
fi
(
	cd "$SRC/i2pd"
	make clean
	# CPATH adds the prefix headers without replacing Makefile.mingw's own include flags.
	CPATH="$PREFIX/include" make -j"$JOBS" DEBUG=no CXX="$LINK_CXX" CC="$CC" \
		WINDRES="$HOST-windres" MINGW_PREFIX="$PREFIX" i2pd
) > "$LOGS/i2pd.log" 2>&1 || { tail -30 "$LOGS/i2pd.log"; exit 1; }
echo "OK: i2pd built"

echo "### checks"
EXE="$SRC/i2pd/i2pd.exe"
# Static build: only Windows system DLLs (msvcrt.dll included).
DLLS="$("$HOST-objdump" -p "$EXE" | awk '/DLL Name:/ { print $3 }')"
echo "Imports: $(echo "$DLLS" | tr '\n' ' ')"
if echo "$DLLS" | grep -iqE '^(lib|zlib|boost|miniupnpc)'; then echo "FAILED: i2pd.exe depends on non-system DLLs"; exit 1; fi
echo "OK: only Windows system DLLs"
DLLCHAR="$("$HOST-objdump" -p "$EXE" | awk '/^DllCharacteristics/ { print $2 }')"
for bit in 20:high-entropy-VA 40:ASLR 100:DEP; do
	(( 0x$DLLCHAR & 0x${bit%%:*} )) || { echo "FAILED: ${bit#*:} is not enabled (DllCharacteristics $DLLCHAR)"; exit 1; }
done
echo "OK: ASLR, DEP and high-entropy VA enabled"
grep -aq "OPENSSLDIR: \"$OSSL_DIR\"" "$EXE" || { echo "FAILED: i2pd.exe does not use OPENSSLDIR $OSSL_DIR"; exit 1; }
echo "OK: OpenSSL configuration folder is $OSSL_DIR"

echo "### output"
rm -rf "$OUT"
mkdir -p "$OUT/contrib"
cp "$EXE" "$OUT/"
# The same data files the official installer puts in %APPDATA%\i2pd
cp -r "$SRC/i2pd/contrib/"{i2pd.conf,tunnels.conf,subscriptions.txt,certificates,tunnels.d,webconsole,torrents} "$OUT/contrib/"
(cd "$OUT" && sha256sum i2pd.exe > SHA256SUMS)
file "$OUT/i2pd.exe"
cat "$OUT/SHA256SUMS"
echo "Done: $OUT"
