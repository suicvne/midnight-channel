# Third-party notices

Midnight Channel's own code (the launcher, scripts and tools) is MIT licensed; see [LICENSE](LICENSE).
Release builds bundle the Wine runtime below. Each component keeps its own license; the full texts are in
[Licenses/](Licenses/) and in the app under **Midnight Channel → About Midnight Channel**.

Nothing from Steam, Persona 4 Golden, Atlus or Sega is included: the Windows Steam client is downloaded from
Valve during setup, and the game is installed through your own Steam account.

## Components

| Component | Version | License |
|-----------|---------|---------|
| Wine | 11.0 + `runtime/gcenx-patches/` + `runtime/patches/` | LGPL-2.1-or-later |
| DXVK-macOS | 1.10.3-20230507-repack | Zlib |
| MoltenVK | as shipped in Gcenx wine-stable 11.0_1 | Apache-2.0 |
| GnuTLS | 3.8.7 | LGPL-2.1-or-later |
| libtasn1 | 4.20.0 | LGPL-2.1-or-later |
| GNU libiconv | 1.17 | LGPL-2.1-or-later |
| GNU gettext (libintl) | 0.22.5 | LGPL-2.1-or-later |
| GNU MP | 6.3.0 | LGPL-3.0-or-later or GPL-2.0-or-later |
| Nettle | 3.10 | LGPL-3.0-or-later or GPL-2.0-or-later |
| GNU libidn2 | 2.3.7 | LGPL-3.0-or-later or GPL-2.0-or-later |
| GNU libunistring | 1.3 | LGPL-3.0-or-later or GPL-2.0-or-later |
| ICU | 76.1 | Unicode-3.0 |
| p11-kit, zstd, LZ4, libpcap | | BSD |
| libxml2, libxslt, Brotli, libffi, libinotify-kqueue | | MIT |
| SDL2, zlib | | Zlib |
| FreeType | | FTL |
| libpng, bzip2, XZ Utils (liblzma), MacPorts legacy-support | | their own permissive licenses |

The base runtime is Gcenx's wine-stable 11.0_1 (https://github.com/Gcenx/macOS_Wine_builds), which bundles the
libraries above (built with MacPorts). Its wine-gecko and wine-mono add-ons are removed from the app.

## Source code

Each GitHub release includes a source snapshot of this repository at the release tag. Together with the
upstream sources it points to, that snapshot is the source for everything in the app:

- **Wine:** upstream `wine-11.0` (https://gitlab.winehq.org/wine/wine), plus Gcenx's two patches
  (`runtime/gcenx-patches/`) and Midnight Channel's three patches (`runtime/patches/`).
  `runtime/build-runtime.sh` downloads the pinned, checksummed inputs and rebuilds the runtime.
- **DXVK-macOS:** https://github.com/Gcenx/DXVK-macOS (release `v1.10.3-20230507-repack`).
- **LGPL libraries:** the upstream releases listed above, from https://ftp.gnu.org/gnu/ and
  https://www.gnupg.org/ftp/gcrypt/gnutls/.
- **Other libraries:** their upstream projects, as built by MacPorts (https://github.com/macports/macports-ports).

## Credits

- The Steam webhelper workaround (`tools/steamwebhelper-wrapper/`) follows the approach in
  [notpop/steam-on-m1-wine](https://github.com/notpop/steam-on-m1-wine) (MIT). This repo's version is a separate implementation.
- Wine builds for macOS by [Gcenx](https://github.com/Gcenx).
