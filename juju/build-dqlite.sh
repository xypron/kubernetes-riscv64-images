#!/bin/bash
# Build the static dqlite libraries for riscv64 without sudo.
# Based on scripts/dqlite/scripts/dqlite/dqlite-build.sh of juju, which
# installs musl into /usr/local and uses apt. Here the Ubuntu package
# musl-tools (/usr/bin/musl-gcc) is used and everything stays in $W.
# The result is _deps/dqlite-deps-4.0-riscv64, as dqlite-install.sh
# would extract it.
# Work around the rseq kernel bug (LP: #2191597): no rseq in glibc.
export GLIBC_TUNABLES=glibc.pthread.rseq=0
set -ex
J=${J:-$HOME/juju/juju}
. "$J/scripts/dqlite/scripts/env.sh"
W=${W:-$HOME/juju/dqlite-build}
OUT=$J/_deps/dqlite-deps-${PROJECT_BRANCH}-${BUILD_ARCH}
export CC=musl-gcc
export PATH=/usr/bin:$PATH
mkdir -p "$W" && cd "$W"
clone() { [ -d "$2" ] || git clone --depth 1 --branch "$3" "$1" "$2"; }

# Headers that musl does not ship. The Juju script installs them into
# /usr/local/musl/include. Collect them in a local directory.
INC=$W/include
mkdir -p "$INC/sys"
ln -sfn /usr/include/riscv64-linux-gnu/asm "$INC/asm"
ln -sfn /usr/include/asm-generic "$INC/asm-generic"
# linux/limits.h redefines NGROUPS_MAX of musl; dqlite builds with -Werror.
# Link the Linux headers one by one and guard the define in limits.h.
rm -rf "$INC/linux"
mkdir "$INC/linux"
for f in /usr/include/linux/*; do ln -s "$f" "$INC/linux/"; done
rm "$INC/linux/limits.h"
sed "s/^#define NGROUPS_MAX.*/#ifndef NGROUPS_MAX\n&\n#endif/" \
  /usr/include/linux/limits.h > "$INC/linux/limits.h"
[ -f "$INC/sys/queue.h" ] || wget -q \
  https://raw.githubusercontent.com/juju/musl-compat/main/include/sys/queue.h \
  -O "$INC/sys/queue.h"
export CFLAGS="-I$INC -std=gnu17"

clone https://salsa.debian.org/debian/libtirpc.git libtirpc "$TAG_LIBTIRPC"
(cd libtirpc && chmod +x autogen.sh && ./autogen.sh &&
  ./configure --disable-shared --disable-gssapi && make)

clone https://github.com/thkukuk/libnsl libnsl "$TAG_LIBNSL"
(cd libnsl && ./autogen.sh && autoreconf -i && autoconf &&
  CFLAGS="-I$W/libtirpc/tirpc -I$INC -std=gnu17" LDFLAGS="-L$W/libtirpc/src" \
  TIRPC_CFLAGS="-I$W/libtirpc/tirpc" TIRPC_LIBS="-L$W/libtirpc/src" \
  ./configure --disable-shared && make)

clone https://github.com/libuv/libuv.git libuv "$TAG_LIBUV"
(cd libuv && ./autogen.sh && ./configure CFLAGS="$CFLAGS" && make)

clone https://github.com/lz4/lz4.git lz4 "$TAG_LIBLZ4"
(cd lz4 && make lib)

clone https://github.com/sqlite/sqlite.git sqlite "$TAG_SQLITE"
(cd sqlite && ./configure --disable-shared CFLAGS="$CFLAGS" &&
  make CFLAGS="$CFLAGS")

clone https://github.com/canonical/dqlite.git dqlite "$TAG_DQLITE"
(cd dqlite && autoreconf -i &&
  CFLAGS="-I$W/sqlite -I$W/libuv/include -I$W/lz4/lib -I$INC -std=gnu17 -Werror=implicit-function-declaration" \
  LDFLAGS="-L$W/libuv/.libs -L$W/lz4/lib -L$W/libnsl/src" \
  UV_CFLAGS="-I$W/libuv/include" UV_LIBS="-L$W/libuv/.libs" \
  LZ4_CFLAGS="-I$W/lz4/lib" LZ4_LIBS="-L$W/lz4/lib" \
  SQLITE_CFLAGS="-I$W/sqlite" SQLITE_LIBS="-L$W/sqlite/.libs -lsqlite3" \
  ./configure --disable-shared --enable-build-raft && make)

mkdir -p "$(dirname "$OUT")"
rm -rf "$OUT.tmp" && mkdir "$OUT.tmp"
cp libuv/.libs/* "$OUT.tmp/"
cp lz4/lib/*.a lz4/lib/*.so* "$OUT.tmp/"
cp sqlite/.libs/*.a "$OUT.tmp/"
cp dqlite/.libs/*.a "$OUT.tmp/"
mkdir "$OUT.tmp/include"
cp -r sqlite/*.h "$OUT.tmp/include"
cp -r dqlite/include/* "$OUT.tmp/include"
{
  echo "libtirpc $TAG_LIBTIRPC"; echo "libnsl $TAG_LIBNSL"
  echo "libuv $TAG_LIBUV"; echo "liblz4 $TAG_LIBLZ4"
  echo "sqlite $TAG_SQLITE"; echo "dqlite $TAG_DQLITE"
} > "$OUT.tmp/BOM"
rm -rf "$OUT" && mv "$OUT.tmp" "$OUT"
echo "built $OUT"
