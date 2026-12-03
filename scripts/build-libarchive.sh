#!/usr/bin/env bash
# Downloads, verifies and builds a static libarchive for Emscripten, with zlib and bzip2.
#
#   scripts/build-libarchive.sh        # prints the install prefix, .cache/libarchive
#   scripts/build-libarchive.sh asan   # AddressSanitizer build, .cache/libarchive-asan
#
# ./compile runs the first, scripts/test-asan.sh the second. Each builds once and again only
# when this script changes (version, checksum or configure flags). Needs Emscripten 7.0.0 on
# PATH, curl and make. The release tarball ships a generated configure, so no autotools.
set -euo pipefail

EMSCRIPTEN_VERSION=7.0.0
LIBARCHIVE_VERSION=3.8.11
# libarchive-3.8.11.tar.xz from the GitHub release. Its signature checks out against
# Martin Matuska's key (659C84C0E23EA1FA97E0B58CC040B508D63D2B36), and libarchive.org
# serves the same file. To upgrade, change the version and this checksum.
LIBARCHIVE_SHA256=a3dc0872b1b39da34dc18ef1b944f0f11ffd37425d70ae04be679279f1cf43d2

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cache="$root/.cache"
variant="${1:-release}"
case "$variant" in
  # Optimized for size. Measured no slower than the default -O2 extracting zip and RAR.
  release) prefix="$cache/libarchive" cflags="-Oz" ;;
  # Instrumented, so the ASan test run also checks libarchive's own reads and writes.
  asan) prefix="$cache/libarchive-asan" cflags="-O1 -g -fsanitize=address" ;;
  *) echo "usage: $0 [asan]" >&2; exit 2 ;;
esac

sha256() {
  if command -v sha256sum >/dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1
}

emcc_version="$(emcc --version 2>/dev/null | head -1 | grep -oE ' [0-9]+\.[0-9]+\.[0-9]+' | tr -d ' ')" || true
if [[ "$emcc_version" != "$EMSCRIPTEN_VERSION" ]]; then
  cat >&2 <<EOF
error: needs Emscripten $EMSCRIPTEN_VERSION, found ${emcc_version:-no emcc on PATH}. In your emsdk checkout:
  ./emsdk install $EMSCRIPTEN_VERSION && ./emsdk activate $EMSCRIPTEN_VERSION && source ./emsdk_env.sh
EOF
  exit 1
fi

key="$(sha256 "${BASH_SOURCE[0]}") $variant"
if [[ "$(cat "$prefix/.build-key" 2>/dev/null)" == "$key" ]]; then
  echo "$prefix"
  exit 0
fi

tarball="$cache/libarchive-$LIBARCHIVE_VERSION.tar.xz"
if [[ ! -f "$tarball" || "$(sha256 "$tarball")" != "$LIBARCHIVE_SHA256" ]]; then
  mkdir -p "$cache"
  echo "Downloading libarchive $LIBARCHIVE_VERSION..." >&2
  curl -fsSL --retry 3 -o "$tarball.part" \
    "https://github.com/libarchive/libarchive/releases/download/v$LIBARCHIVE_VERSION/libarchive-$LIBARCHIVE_VERSION.tar.xz"
  actual="$(sha256 "$tarball.part")"
  if [[ "$actual" != "$LIBARCHIVE_SHA256" ]]; then
    rm -f "$tarball.part"
    echo "error: downloaded libarchive-$LIBARCHIVE_VERSION.tar.xz has sha256 $actual, expected $LIBARCHIVE_SHA256" >&2
    exit 1
  fi
  mv "$tarball.part" "$tarball"
fi

build="$cache/libarchive-build-$variant"
rm -rf "$build" "$prefix"
mkdir -p "$build"
tar -xf "$tarball" -C "$build" --strip-components=1
# configure runs its test programs with Node. Without this they would inherit this repo's
# "type": "module", fail to load, and configure would give up.
echo '{ "type": "commonjs" }' >"$build/package.json"
log="$build/build.log"
echo "Building libarchive $LIBARCHIVE_VERSION into .cache/libarchive (log: $log)..." >&2

# Not inside `if` or `||`: bash ignores set -e there, so a failed step wouldn't stop the build.
set +e
(
  set -e
  cd "$build"

  # The Emscripten zlib/bzip2 ports must be in the sysroot *before* configure runs,
  # otherwise configure silently disables deflate (this is what broke 0.19.x).
  embuilder build zlib bzip2

  emconfigure ./configure \
    CFLAGS="$cflags" \
    --prefix="$prefix" \
    --enable-static --disable-shared \
    --disable-bsdtar --disable-bsdcpio --disable-bsdcat --disable-bsdunzip \
    --disable-acl --disable-xattr \
    --with-zlib --with-bz2lib \
    --without-xml2 --without-expat --without-openssl --without-lz4 --without-zstd \
    --without-lzma --without-libb2 --without-cng --without-mbedtls --without-nettle

  for feature in HAVE_ZLIB_H HAVE_BZLIB_H; do
    grep -q "#define $feature 1" config.h || { echo "error: $feature not detected by configure" >&2; exit 1; }
  done

  emmake make -j"$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 4)" libarchive.la
  emmake make install-libLTLIBRARIES install-includeHEADERS
) >"$log" 2>&1
status=$?
set -e
if ((status != 0)); then
  tail -20 "$log" >&2
  echo "error: building libarchive failed; full log: $log" >&2
  exit 1
fi

echo "$key" >"$prefix/.build-key"
rm -rf "$build"
echo "$prefix"
