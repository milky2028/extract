#!/usr/bin/env bash
# Runs the test suite against an AddressSanitizer build (out-of-bounds reads/writes,
# use-after-free, stack overflow). Slow, so it is separate from `npm test`.
#
# extract.cpp and libarchive are instrumented (libarchive's ASan build lives in
# .cache/libarchive-asan). Emscripten's zlib and bzip2 ports have no ASan builds: inside them
# only bad frees are caught, not bad reads and writes.
#
#   npm run test:asan
#
# Also honours EXTRACT_SAMPLES (see test/extract.test.mjs). Needs Emscripten 7.0.0 on PATH.
set -euo pipefail
cd "$(dirname "$0")/.."

libarchive="$(scripts/build-libarchive.sh asan)"

out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT

em++ src/extract.cpp \
  -std=c++20 \
  -I"$libarchive/include" \
  -L"$libarchive/lib" \
  -larchive \
  -sUSE_ZLIB=1 \
  -sUSE_BZIP2=1 \
  -lembind \
  -sEXPORT_ES6 \
  -sALLOW_MEMORY_GROWTH \
  -sSTACK_SIZE=1MB \
  -sFILESYSTEM=0 \
  -fno-exceptions \
  --pre-js src/locateFile.js \
  -sENVIRONMENT=node \
  -O0 -g -fsanitize=address -sASSERTIONS=2 \
  -o "$out/extract.node.js"

EXTRACT_MODULE="$out/extract.node.js" node --test test/
