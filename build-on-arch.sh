#!/usr/bin/env bash
# Build tek-game-runtime.dll (Windows) on Arch Linux via mingw-w64 cross-compile.
#
# Usage:
#   sudo pacman -S --needed meson ninja git lld mingw-w64-gcc mingw-w64-crt \
#        mingw-w64-headers mingw-w64-binutils mingw-w64-winpthreads rapidjson
#   ./build-on-arch.sh [path-to-source-root]     # dir containing meson.build
#
# Produces: <source>/build/libtek-game-runtime.dll
set -euo pipefail

SRC_DIR="${1:-$PWD}"
PREFIX="$HOME/.tek-mingw"
WORK="$PWD/tek-build-deps"

mkdir -p "$PREFIX/include" "$PREFIX/lib/pkgconfig" "$WORK"

# Sanity checks
for tool in meson ninja pkg-config x86_64-w64-mingw32-g++ x86_64-w64-mingw32-windres ld.lld; do
  command -v "$tool" >/dev/null || { echo "ERROR: '$tool' not found in PATH"; exit 1; }
done

# ---------------------------------------------------------------- RapidJSON --
# Header-only: reuse the native Arch package headers.
if [ -d /usr/include/rapidjson ]; then
  cp -rT /usr/include/rapidjson "$PREFIX/include/rapidjson"
else
  echo "ERROR: pacman -S rapidjson first" >&2; exit 1
fi

# ------------------------------------------------------------------- MinHook --
# No Arch mingw package exists; build a static lib from source.
if [ ! -f "$PREFIX/lib/libminhook.a" ]; then
  [ -d "$WORK/MinHook" ] || git clone --depth 1 https://github.com/TsudaKageyu/MinHook.git "$WORK/MinHook"
  cd "$WORK/MinHook"
  x86_64-w64-mingw32-gcc -O2 -Iinclude -Isrc -Isrc/hde \
    -c src/hook.c src/buffer.c src/trampoline.c src/hde/hde32.c src/hde/hde64.c
  x86_64-w64-mingw32-ar rcs libminhook.a hook.o buffer.o trampoline.o hde32.o hde64.o
  x86_64-w64-mingw32-ranlib libminhook.a
  install -m 644 libminhook.a "$PREFIX/lib/"
  install -m 644 include/MinHook.h "$PREFIX/include/"
fi

# --------------------------------------------------- tek-steamclient headers --
# Only headers are needed at compile time; the DLL is loaded at runtime.
if [ ! -f "$PREFIX/include/tek-steamclient/am.h" ]; then
  [ -d "$WORK/tek-steamclient" ] || git clone --depth 1 https://github.com/teknology-hub/tek-steamclient.git "$WORK/tek-steamclient"
  cp -rT "$WORK/tek-steamclient/include/tek-steamclient" "$PREFIX/include/tek-steamclient"
fi

# --------------------------------------------------- pkg-config descriptions --
cat > "$PREFIX/lib/pkgconfig/minhook.pc" <<EOF
prefix=$PREFIX
Name: minhook
Version: 1.3.4
Cflags: -I\${prefix}/include
Libs: -L\${prefix}/lib -lminhook
EOF

cat > "$PREFIX/lib/pkgconfig/RapidJSON.pc" <<EOF
prefix=$PREFIX
Name: RapidJSON
Version: 1.1.0
Cflags: -I\${prefix}/include
EOF

# ---------------------------------------------------------------- cross file --
CROSS="$WORK/mingw64.cross"
cat > "$CROSS" <<EOF
[binaries]
c = 'x86_64-w64-mingw32-gcc'
cpp = 'x86_64-w64-mingw32-g++'
ar = 'x86_64-w64-mingw32-ar'
strip = 'x86_64-w64-mingw32-strip'
windres = 'x86_64-w64-mingw32-windres'
pkg-config = 'pkg-config'

[properties]
pkg_config_libdir = '$PREFIX/lib/pkgconfig'

[built-in options]
pkg_config_path = '$PREFIX/lib/pkgconfig'
c_args = ['-I$PREFIX/include']
cpp_args = ['-I$PREFIX/include']
c_link_args = ['-fuse-ld=lld', '-L$PREFIX/lib']
cpp_link_args = ['-fuse-ld=lld', '-L$PREFIX/lib']

[host_machine]
system = 'windows'
cpu_family = 'x86_64'
cpu = 'x86_64'
endian = 'little'
EOF

# ------------------------------------------------------------------- compile --
cd "$SRC_DIR"
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"
export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig"
# Wipe any stale build dir from a previous attempt
rm -rf build
CXXFLAGS="-pipe -fomit-frame-pointer" \
meson setup build --cross-file "$CROSS" --buildtype debugoptimized \
  -Db_lto=true -Db_lto_mode=full -Db_ndebug=true

meson compile -C build
x86_64-w64-mingw32-strip --strip-unneeded build/libtek-game-runtime.dll

echo
echo "Done: $SRC_DIR/build/libtek-game-runtime.dll" 
