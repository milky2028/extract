### Port of libarchive to wasm
Only zip and rar are supported.

## Building

```sh
source /path/to/emsdk/emsdk_env.sh   # Emscripten 7.0.0
LIBARCHIVE_PREFIX=/path/to/libarchive-dist ./compile
```

`dist/` is not committed. It is built locally and shipped in the npm package.
