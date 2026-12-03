# extract-zip-rar

libarchive compiled to WebAssembly for reading `.zip`/`.cbz` (stored, deflate, bzip2) and `.rar`/`.cbr` (RAR 4 and 5) archives.

## Building

```sh
source /path/to/emsdk/emsdk_env.sh   # Emscripten 7.0.0
pnpm install
./compile
node --test test/
```

The first `./compile` downloads libarchive 3.8.11, checks it against the SHA-256 pinned in
`scripts/build-libarchive.sh`, and builds it with zlib and bzip2 into `.cache/` (git-ignored). Later runs
reuse that build. Besides emsdk it needs only `curl` and `make`, and it stops if `emcc` isn't 7.0.0.

`dist/` is not committed. It is built locally and shipped in the npm package.
