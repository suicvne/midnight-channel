# Gcenx Wine patches

The base runtime is Gcenx's wine-stable 11.0_1 (https://github.com/Gcenx/macOS_Wine_builds), built from the
MacPorts port `emulators/wine-stable` in https://github.com/Gcenx/macports-wine. That port builds upstream
Wine 11.0 with these two patches, copied here from macports-wine commit
`e7dc06979bf216987f9e6e990fc3b21ee2f69db9` (`emulators/wine-stable/files/`):

- `llvm-mingw_fixes.patch`
- `0001-win32u-Enable-host-Vulkan-portability-enumeration.diff`

They modify Wine and are licensed under LGPL-2.1-or-later, like Wine. They're included so a release's source
snapshot covers every change to the Wine code it ships.
