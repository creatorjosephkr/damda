#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WIMLIB_VERSION="1.14.5"
WIMLIB_SHA256="84221a3abd5b91228f15f8e6065c335a336237b5738197b75bf419eea561a194"
WIMLIB_URL="https://wimlib.net/downloads/wimlib-${WIMLIB_VERSION}.tar.gz"
PREFIX="$ROOT_DIR/.build/wimlib-x86_64"

if [[ -x "$PREFIX/bin/wimlib-imagex" && -f "$PREFIX/lib/libwim.15.dylib" ]]; then
    if [[ "$(lipo -archs "$PREFIX/bin/wimlib-imagex" 2>/dev/null || true)" == "x86_64" ]]; then
        echo "==> Using cached x86_64 wimlib at $PREFIX"
        exit 0
    fi
fi

WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT

TARBALL="$WORK_DIR/wimlib-${WIMLIB_VERSION}.tar.gz"
echo "==> Downloading wimlib ${WIMLIB_VERSION} source..."
curl -fsSL "$WIMLIB_URL" -o "$TARBALL"

ACTUAL_SHA256="$(shasum -a 256 "$TARBALL" | awk '{print $1}')"
if [[ "$ACTUAL_SHA256" != "$WIMLIB_SHA256" ]]; then
    echo "Error: SHA-256 mismatch for $TARBALL (got $ACTUAL_SHA256, expected $WIMLIB_SHA256)" >&2
    exit 1
fi

echo "==> Extracting and cross-compiling wimlib ${WIMLIB_VERSION} for x86_64..."
tar -xzf "$TARBALL" -C "$WORK_DIR"
SRC_DIR="$WORK_DIR/wimlib-${WIMLIB_VERSION}"
SDK_PATH="$(xcrun --show-sdk-path)"

rm -rf "$PREFIX"
mkdir -p "$PREFIX"

cd "$SRC_DIR"
env -u PKG_CONFIG_PATH -u PKG_CONFIG_LIBDIR \
    CC="clang -arch x86_64 -mmacosx-version-min=14.0 -isysroot $SDK_PATH" \
    CXX="clang++ -arch x86_64 -mmacosx-version-min=14.0 -isysroot $SDK_PATH" \
    CFLAGS="-O2 -arch x86_64 -mmacosx-version-min=14.0" \
    LDFLAGS="-arch x86_64 -mmacosx-version-min=14.0" \
    ./configure \
    --host=x86_64-apple-darwin \
    --prefix="$PREFIX" \
    --without-fuse \
    --without-ntfs-3g \
    --without-libcrypto \
    --disable-silent-rules

NCPU="$(sysctl -n hw.ncpu)"
make -j"$NCPU" install

echo "==> Verifying x86_64 wimlib binaries..."
lipo -info "$PREFIX/bin/wimlib-imagex"
lipo -info "$PREFIX/lib/libwim.15.dylib"
"$PREFIX/bin/wimlib-imagex" --version
