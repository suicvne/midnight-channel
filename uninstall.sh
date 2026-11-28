#!/bin/bash
# Copyright (c) 2026 Ignore Solutions
# SPDX-License-Identifier: MIT

NAME="Midnight Channel"
APP="/Applications/$NAME.app"
DATA="$HOME/Library/Application Support/$NAME"

# Stop Wine if it's running:
[ -x "$APP/Contents/Resources/midnight-channel.sh" ] && "$APP/Contents/Resources/midnight-channel.sh" kill 2>/dev/null

rm -rf "$APP"

# The data folder holds the Wine prefix, Steam, the game and your local saves; only remove it when asked.
if [ "${1:-}" = --all ]; then
    rm -rf "$DATA"
    echo "Removed $APP and $DATA."
else
    echo "Removed $APP. Your data is still in $DATA (run with --all to delete it, including local saves)."
fi
