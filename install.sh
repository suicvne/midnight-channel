#!/bin/bash
# Copyright (c) 2026 Ignore Solutions
# SPDX-License-Identifier: MIT
set -e

# Set directory to install dir specified from install script
cd "$(dirname "$0")"

# Setup vars for the install script
NAME="Midnight Channel"
DEST="/Applications/$NAME.app"

# Build:
./build.sh

# Replace any existing copy (your Wine prefix, game and saves live in ~/Library/Application Support/$NAME):
rm -rf "$DEST"
ditto "build/$NAME.app" "$DEST"
echo "$NAME installed to $DEST."
