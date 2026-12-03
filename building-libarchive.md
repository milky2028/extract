## Building libarchive

`./compile` runs `scripts/build-libarchive.sh`, which downloads the pinned libarchive release, checks its SHA-256
and builds it into `.cache/libarchive`. It builds Emscripten's zlib and bzip2 ports into the sysroot **before**
running libarchive's `configure`, then fails if `configure` did not detect them.

To upgrade libarchive, change `LIBARCHIVE_VERSION` and `LIBARCHIVE_SHA256` at the top of the script. The next
`./compile` rebuilds it, as it does after any change to the script.

Versions up to 0.19.3 were built without that step. `configure` silently compiled libarchive without deflate support,
so every deflate-compressed zip entry came back as uninitialized memory. (It was not caused by libarchive versions
newer than 3.7.2.)
