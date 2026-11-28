#!/bin/bash
# Copyright (c) 2026 Ignore Solutions
# SPDX-License-Identifier: MIT
#
# Builds build/Midnight Channel.app. Pass --zip to also make a release zip.
set -euo pipefail

# Set directory to the repo root:
cd "$(dirname "$0")"

# Setup vars for the build:
NAME="Midnight Channel"
EXE="MidnightChannel"
BUNDLE_ID="xyz.ignoresolutions.midnightchannel"
VERSION="1.0.0"
RUNTIME=${RUNTIME:-build/runtime}
APP="build/$NAME.app"

# Wine runtime (slow the first time; cached afterwards):
if [ ! -x "$RUNTIME/bin/wine" ]; then
    runtime/build-runtime.sh
fi

# Compile the launcher and the Steam webhelper shim:
swift build -c release
make -s -C tools/steamwebhelper-wrapper MINGW="$PWD/build/llvm-mingw/bin/x86_64-w64-mingw32-clang"

# Icon:
ICONSET="build/AppIcon.iconset"
rm -rf "$ICONSET" && mkdir -p "$ICONSET"
swift tools/make-icon.swift "$ICONSET/icon_512x512@2x.png"
for s in 16 32 128 256 512; do
    sips -z $s $s "$ICONSET/icon_512x512@2x.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
    sips -z $((s * 2)) $((s * 2)) "$ICONSET/icon_512x512@2x.png" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o build/AppIcon.icns

# Assemble the bundle:
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
install -m 755 "$(swift build -c release --show-bin-path)/$EXE" "$APP/Contents/MacOS/$EXE"
install -m 755 Resources/midnight-channel.sh "$APP/Contents/Resources/"
install -m 644 tools/steamwebhelper-wrapper/steamwebhelper.exe tools/mdmp_triage.py build/AppIcon.icns "$APP/Contents/Resources/"
cp -R Licenses "$APP/Contents/Resources/Licenses"   # shown in the About window
cp LICENSE "$APP/Contents/Resources/Licenses/LICENSE"
cp -cR "$RUNTIME" "$APP/Contents/Resources/wine"   # APFS clone: instant, byte-identical
# wine-gecko (IE engine) and wine-mono (.NET) are unused: mshtml and mscoree are disabled, and Steam uses its own
# Chromium. They're in share/, outside lib/wine and bin, so removing them doesn't change the runtime fingerprint.
rm -rf "$APP/Contents/Resources/wine/share/wine/gecko" "$APP/Contents/Resources/wine/share/wine/mono"

# Generate Info.plist:
cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN"
"http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>$NAME</string>
    <key>CFBundleDisplayName</key>
    <string>$NAME</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleExecutable</key>
    <string>$EXE</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundleVersion</key>
    <string>$VERSION</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSArchitecturePriority</key>
    <array>
        <string>arm64</string>
    </array>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

# Ad-hoc sign the launcher and seal the bundle. Not --deep: the Wine runtime must stay byte-identical,
# because Denuvo treats a changed runtime as a new machine.
codesign --force --sign - "$APP"
echo "Built $APP ($(du -sh "$APP" | cut -f1))."

# Release zip:
if [ "${1:-}" = --zip ]; then
    ZIP="build/MidnightChannel-$VERSION.zip"
    rm -f "$ZIP"
    ditto -c -k --keepParent "$APP" "$ZIP"
    echo "Built $ZIP ($(du -sh "$ZIP" | cut -f1))."
fi
