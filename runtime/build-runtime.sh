#!/bin/bash
# Copyright (c) 2026 Ignore Solutions
# SPDX-License-Identifier: MIT
#
# Builds the Wine runtime that Midnight Channel bundles, from source and pinned downloads:
#   Gcenx wine-stable 11.0_1 (base)
#   + ntdll and d3dx11_42/43 rebuilt from upstream wine-11.0 with runtime/patches/*.patch
#   + DXVK-macOS 1.10.3 as the builtin d3d11/dxgi/d3d10core
# Output: build/runtime (override with RUNTIME_OUT). Downloads and build trees are cached in build/.
set -euo pipefail

# Set directory to the repo root:
cd "$(dirname "$0")/.."
ROOT=$PWD
B=${BUILD_DIR:-$ROOT/build}
OUT=${RUNTIME_OUT:-$B/runtime}
JOBS=${JOBS:-$(sysctl -n hw.ncpu)}

# Pinned inputs (url sha256):
WINE_BASE_URL=https://github.com/Gcenx/macOS_Wine_builds/releases/download/11.0_1/wine-stable-11.0_1-osx64.tar.xz
WINE_BASE_SHA=b50dc50ec7f41d58b115a6b685d4d1315ba3c797bd3aa0f49213f2703cb82388
DXVK_URL=https://github.com/Gcenx/DXVK-macOS/releases/download/v1.10.3-20230507-repack/dxvk-macOS-async-v1.10.3-20230507-repack-builtin.tar.gz
DXVK_SHA=810b1e5caf8ce975b784fae866a130ad23fa0ea233b0e5609cbc4a45f3ef6f00
MINGW_URL=https://github.com/mstorsjo/llvm-mingw/releases/download/20261117/llvm-mingw-20261117-ucrt-macos-universal.tar.xz
MINGW_SHA=98d340bbb8d46b09ad6886ffba88bd9d5415e131c316de48e6bd7647377446aa
BISON_URL=https://ftp.gnu.org/gnu/bison/bison-3.8.2.tar.xz
BISON_SHA=9bba0214ccf7f1079c5d59210045227bcf619519840ebfa80cd3849cff5a5bf2
WINE_GIT=https://gitlab.winehq.org/wine/wine.git
WINE_TAG=wine-11.0

log() { printf '[build-runtime] %s\n' "$*" >&2; }

# fetch <url> <sha256> -> prints the cached path
fetch() {
  local f="$B/dl/$(basename "$1")"
  mkdir -p "$B/dl"
  [ -f "$f" ] || { log "downloading $(basename "$1")"; curl -fL --progress-bar -o "$f.part" "$1" && mv "$f.part" "$f"; }
  echo "$2  $f" | shasum -a 256 -c --status || { log "checksum mismatch: $f"; exit 1; }
  echo "$f"
}

# Wine only configures what we need; the rest comes from the Gcenx base.
WINE_CONF=(--disable-tests --without-x --without-freetype --without-gnutls --without-gstreamer --without-ffmpeg
  --without-sdl --without-cups --without-sane --without-usb --without-v4l2 --without-pcap --without-opencl
  --without-inotify --without-vulkan --without-gettext --without-capi --without-krb5 --without-netapi
  --without-pcsclite --without-dbus --without-gphoto --without-gssapi --without-pulse --without-alsa --without-oss
  --without-udev --without-wayland --without-xinerama)

# Toolchain: llvm-mingw for the PE side, bison >= 3 (macOS ships 2.3):
if [ ! -x "$B/llvm-mingw/bin/clang" ]; then
  f=$(fetch "$MINGW_URL" "$MINGW_SHA")
  mkdir -p "$B/llvm-mingw" && tar -xf "$f" -C "$B/llvm-mingw" --strip-components 1
fi
if [ ! -x "$B/tools/bin/bison" ]; then
  f=$(fetch "$BISON_URL" "$BISON_SHA")
  mkdir -p "$B/src" && tar -xf "$f" -C "$B/src"
  (cd "$B/src/bison-3.8.2" && ./configure -q --prefix="$B/tools" && make -s -j"$JOBS" && make -s install) >/dev/null
fi
export SDKROOT=$(xcrun --show-sdk-path)
export PATH="$B/tools/bin:$B/llvm-mingw/bin:/usr/bin:/bin:/usr/sbin:/sbin"
export MACOSX_DEPLOYMENT_TARGET=10.15

# Wine source + our patches:
if [ ! -d "$B/wine-src/.git" ]; then
  log "cloning $WINE_TAG"
  git clone -q --depth 1 --branch "$WINE_TAG" "$WINE_GIT" "$B/wine-src"
fi
(
  cd "$B/wine-src"
  git -c advice.detachedHead=false checkout -q "$WINE_TAG"
  git reset -q --hard "$WINE_TAG"
  git -c user.name=build -c user.email=build@localhost am -q "$ROOT"/runtime/patches/*.patch
  log "wine source: $(git log --oneline "$WINE_TAG"..HEAD | wc -l | tr -d ' ') patches on $WINE_TAG"
)

# Native build tools (winebuild, widl, wrc), then the x86_64 cross build (building under `arch -x86_64` fails):
if [ ! -x "$B/wine-tools/tools/winebuild/winebuild" ]; then
  log "building wine tools"
  mkdir -p "$B/wine-tools"
  (cd "$B/wine-tools" && ../wine-src/configure -q --with-mingw="$B/llvm-mingw/bin/clang" "${WINE_CONF[@]}" && make -s -j"$JOBS" __tooldeps__) >/dev/null
fi
if [ ! -f "$B/wine-x86_64/Makefile" ]; then
  mkdir -p "$B/wine-x86_64"
  (cd "$B/wine-x86_64" && ../wine-src/configure -q --build=aarch64-apple-darwin --host=x86_64-apple-darwin \
      CC="/usr/bin/clang -arch x86_64" CXX="/usr/bin/clang++ -arch x86_64" --with-wine-tools="$B/wine-tools" \
      --enable-archs=i386,x86_64 --with-mingw="$B/llvm-mingw/bin/clang" "${WINE_CONF[@]}") 2>&1 | grep -v 'cross tools' >&2 || true
fi
log "building ntdll, d3dx11_42, d3dx11_43"
(cd "$B/wine-x86_64" && make -s -j"$JOBS" dlls/ntdll/all dlls/d3dx11_43/all dlls/d3dx11_42/all)

# Assemble: Gcenx base, our DLLs, DXVK:
log "assembling $OUT"
base=$(fetch "$WINE_BASE_URL" "$WINE_BASE_SHA")
dxvk=$(fetch "$DXVK_URL" "$DXVK_SHA")
tmp=$(mktemp -d "$B/.runtime.XXXXXX")
tar -xf "$base" -C "$tmp"
tar -xf "$dxvk" -C "$tmp"
rt="$tmp/Wine Stable.app/Contents/Resources/wine"
w="$B/wine-x86_64/dlls"
cp "$w/ntdll/ntdll.so" "$rt/lib/wine/x86_64-unix/"
for a in x86_64-windows i386-windows; do
  cp "$w/ntdll/$a/ntdll.dll" "$w/d3dx11_43/$a/d3dx11_43.dll" "$w/d3dx11_42/$a/d3dx11_42.dll" "$rt/lib/wine/$a/"
  cp "$tmp"/dxvk-macOS-*/"$a"/*.dll "$rt/lib/wine/$a/"
done
codesign -s - -f "$rt/lib/wine/x86_64-unix/ntdll.so" 2>/dev/null
rm -rf "$OUT"
mv "$rt" "$OUT"
rm -rf "$tmp"
log "done: $OUT ($(du -sh "$OUT" | cut -f1))"
