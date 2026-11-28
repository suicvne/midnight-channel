#!/bin/bash
# Copyright (c) 2026 Ignore Solutions
# SPDX-License-Identifier: MIT
#
# Regenerates Licenses/: the license texts of everything bundled in Midnight Channel.app, fetched from upstream.
# Licenses/index.tsv drives the About window: name <TAB> license <TAB> files (comma-separated, shown concatenated).
# Run this when the runtime's components change; commit the result.
set -euo pipefail

# Set directory to the repo root:
cd "$(dirname "$0")/.."
OUT=Licenses
WINE_RAW=https://gitlab.winehq.org/wine/wine/-/raw/wine-11.0
rm -rf "$OUT" && mkdir -p "$OUT/texts" "$OUT/components"
INDEX="$OUT/index.tsv"
: >"$INDEX"

get() { # get <url> <out>
  curl -fsSL "$1" -o "$2" || { echo "failed: $1" >&2; exit 1; }
}
entry() { # entry <name> <license> <files...>
  local name=$1 lic=$2; shift 2
  local IFS=,
  printf '%s\t%s\t%s\n' "$name" "$lic" "$*" >>"$INDEX"
}
notice() { # notice <file> <text>: a short header for components whose license is a shared full text
  printf '%s\n\n' "$2" >"$OUT/components/$1"
}

# Shared full texts:
get https://www.gnu.org/licenses/old-licenses/lgpl-2.1.txt "$OUT/texts/LGPL-2.1.txt"
get https://www.gnu.org/licenses/lgpl-3.0.txt "$OUT/texts/LGPL-3.0.txt"
get https://www.gnu.org/licenses/gpl-3.0.txt "$OUT/texts/GPL-3.0.txt"

# Midnight Channel itself (LICENSE is copied in by build.sh):
entry "Midnight Channel" "MIT (Wine patches: LGPL-2.1-or-later)" "LICENSE"

# Wine 11.0 (Gcenx build + our rebuilt ntdll/d3dx11):
get "$WINE_RAW/LICENSE" "$OUT/components/wine-LICENSE.txt"
get "$WINE_RAW/AUTHORS" "$OUT/components/wine-AUTHORS.txt"
entry "Wine 11.0" "LGPL-2.1-or-later" "components/wine-LICENSE.txt" "texts/LGPL-2.1.txt" "components/wine-AUTHORS.txt"

# Third-party code that Wine compiles into its DLLs (wine/libs/*):
f="$OUT/components/wine-bundled-libs.txt"; : >"$f"
for p in capstone/LICENSE_LLVM.TXT compiler-rt/LICENSE.TXT faudio/LICENSE fluidsynth/COPYING.md jpeg/LICENSE jxr/LICENSE \
         lcms2/COPYING ldap/LICENSE mpg123/LICENSE png/LICENSE tomcrypt/LICENSE vkd3d/COPYING xml2/COPYING xslt/COPYING zlib/LICENSE; do
  printf '==== wine/libs/%s ====\n\n' "$p" >>"$f"
  curl -fsSL "$WINE_RAW/libs/$p" >>"$f"
  printf '\n\n' >>"$f"
done
entry "Libraries built into Wine" "various (see text)" "components/wine-bundled-libs.txt"

# Graphics:
get https://raw.githubusercontent.com/Gcenx/DXVK-macOS/master/LICENSE "$OUT/components/dxvk.txt"
entry "DXVK-macOS 1.10.3" "Zlib" "components/dxvk.txt"
get https://raw.githubusercontent.com/KhronosGroup/MoltenVK/main/LICENSE "$OUT/components/moltenvk.txt"
entry "MoltenVK" "Apache-2.0" "components/moltenvk.txt"

# LGPL libraries in the Gcenx build (MacPorts):
notice gnutls.txt "GnuTLS 3.8.7 (libgnutls, libgnutlsxx). Copyright the GnuTLS authors. Licensed under the GNU LGPL version 2.1 or later. Source: https://www.gnupg.org/ftp/gcrypt/gnutls/v3.8/gnutls-3.8.7.tar.xz"
entry "GnuTLS 3.8.7" "LGPL-2.1-or-later" "components/gnutls.txt" "texts/LGPL-2.1.txt"
notice libtasn1.txt "libtasn1 4.20.0. Copyright the Free Software Foundation, Inc. Licensed under the GNU LGPL version 2.1 or later. Source: https://ftp.gnu.org/gnu/libtasn1/libtasn1-4.20.0.tar.gz"
entry "libtasn1 4.20.0" "LGPL-2.1-or-later" "components/libtasn1.txt" "texts/LGPL-2.1.txt"
notice libiconv.txt "GNU libiconv 1.17 (libiconv, libcharset). Copyright the Free Software Foundation, Inc. Licensed under the GNU LGPL version 2.1 or later. Source: https://ftp.gnu.org/gnu/libiconv/libiconv-1.17.tar.gz"
entry "GNU libiconv 1.17" "LGPL-2.1-or-later" "components/libiconv.txt" "texts/LGPL-2.1.txt"
notice libintl.txt "GNU gettext 0.22.5 runtime (libintl). Copyright the Free Software Foundation, Inc. Licensed under the GNU LGPL version 2.1 or later. Source: https://ftp.gnu.org/gnu/gettext/gettext-0.22.5.tar.xz"
entry "GNU gettext 0.22.5 (libintl)" "LGPL-2.1-or-later" "components/libintl.txt" "texts/LGPL-2.1.txt"
notice gmp.txt "GNU MP 6.3.0 (libgmp, libgmpxx). Copyright the Free Software Foundation, Inc. Licensed under the GNU LGPL version 3 or later (or GPL version 2 or later); used here under the LGPL v3. Source: https://ftp.gnu.org/gnu/gmp/gmp-6.3.0.tar.xz"
entry "GNU MP 6.3.0" "LGPL-3.0-or-later OR GPL-2.0-or-later" "components/gmp.txt" "texts/LGPL-3.0.txt" "texts/GPL-3.0.txt"
notice nettle.txt "Nettle 3.10 (libnettle, libhogweed). Copyright Niels Möller and contributors. Licensed under the GNU LGPL version 3 or later (or GPL version 2 or later); used here under the LGPL v3. Source: https://ftp.gnu.org/gnu/nettle/"
entry "Nettle 3.10" "LGPL-3.0-or-later OR GPL-2.0-or-later" "components/nettle.txt" "texts/LGPL-3.0.txt" "texts/GPL-3.0.txt"
notice libidn2.txt "GNU libidn2 2.3.7. Copyright the Free Software Foundation, Inc. Licensed under the GNU LGPL version 3 or later (or GPL version 2 or later); used here under the LGPL v3. Source: https://ftp.gnu.org/gnu/libidn/libidn2-2.3.7.tar.gz"
entry "GNU libidn2 2.3.7" "LGPL-3.0-or-later OR GPL-2.0-or-later" "components/libidn2.txt" "texts/LGPL-3.0.txt" "texts/GPL-3.0.txt"
notice libunistring.txt "GNU libunistring 1.3. Copyright the Free Software Foundation, Inc. Licensed under the GNU LGPL version 3 or later (or GPL version 2 or later); used here under the LGPL v3. Source: https://ftp.gnu.org/gnu/libunistring/libunistring-1.3.tar.xz"
entry "GNU libunistring 1.3" "LGPL-3.0-or-later OR GPL-2.0-or-later" "components/libunistring.txt" "texts/LGPL-3.0.txt" "texts/GPL-3.0.txt"

# Other libraries in the Gcenx build:
lib() { # lib <name> <license> <url> <file>
  get "$3" "$OUT/components/$4"
  entry "$1" "$2" "components/$4"
}
lib "p11-kit" "BSD-3-Clause" https://raw.githubusercontent.com/p11-glue/p11-kit/master/COPYING p11-kit.txt
lib "ICU 76.1" "Unicode-3.0" https://raw.githubusercontent.com/unicode-org/icu/release-76-1/LICENSE icu.txt
lib "FreeType" "FTL" https://gitlab.freedesktop.org/freetype/freetype/-/raw/master/docs/FTL.TXT freetype.txt
lib "SDL2" "Zlib" https://raw.githubusercontent.com/libsdl-org/SDL/SDL2/LICENSE.txt sdl2.txt
lib "libxml2" "MIT" https://raw.githubusercontent.com/GNOME/libxml2/master/Copyright libxml2.txt
lib "libxslt, libexslt" "MIT" https://raw.githubusercontent.com/GNOME/libxslt/master/Copyright libxslt.txt
lib "zstd" "BSD-3-Clause" https://raw.githubusercontent.com/facebook/zstd/v1.5.6/LICENSE zstd.txt
lib "LZ4" "BSD-2-Clause" https://raw.githubusercontent.com/lz4/lz4/dev/lib/LICENSE lz4.txt
lib "XZ Utils (liblzma)" "0BSD" https://raw.githubusercontent.com/tukaani-project/xz/master/COPYING.0BSD xz.txt
lib "zlib" "Zlib" https://raw.githubusercontent.com/madler/zlib/develop/LICENSE zlib.txt
lib "libpng" "libpng-2.0" https://raw.githubusercontent.com/pnggroup/libpng/libpng16/LICENSE libpng.txt
lib "libpcap" "BSD-3-Clause" https://raw.githubusercontent.com/the-tcpdump-group/libpcap/master/LICENSE libpcap.txt
lib "Brotli" "MIT" https://raw.githubusercontent.com/google/brotli/master/LICENSE brotli.txt
lib "bzip2" "bzip2-1.0.6" https://gitlab.com/bzip2/bzip2/-/raw/master/COPYING bzip2.txt
lib "libffi" "MIT" https://raw.githubusercontent.com/libffi/libffi/master/LICENSE libffi.txt
lib "libinotify-kqueue" "MIT" https://raw.githubusercontent.com/libinotify-kqueue/libinotify-kqueue/master/LICENSE libinotify.txt
lib "MacPorts legacy-support" "various (see text)" https://raw.githubusercontent.com/macports/macports-legacy-support/master/LICENSE macports-legacy-support.txt

# Full texts, also listed on their own:
entry "GNU LGPL 2.1 (full text)" "LGPL-2.1" "texts/LGPL-2.1.txt"
entry "GNU LGPL 3.0 (full text)" "LGPL-3.0" "texts/LGPL-3.0.txt"
entry "GNU GPL 3.0 (full text)" "GPL-3.0" "texts/GPL-3.0.txt"

echo "Wrote $(wc -l <"$INDEX" | tr -d ' ') entries to $INDEX ($(du -sh "$OUT" | cut -f1))."
