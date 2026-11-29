#!/bin/bash
# Copyright (c) 2026 Ignore Solutions
# SPDX-License-Identifier: MIT
#
# midnight-channel.sh: the engine behind Midnight Channel.app. Runs Persona 4 Golden (Steam, Win64) under Wine
# on Apple Silicon. The app calls this script; it also works on its own from a terminal.
#
#   midnight-channel.sh status [--full]       print key=value state (used by the app)
#   midnight-channel.sh setup                 create the Wine prefix and install the Windows Steam client
#   midnight-channel.sh steam [--login]       start Steam (background, or with its window to log in / install P4G)
#   midnight-channel.sh import-game <dir>     APFS-clone an existing P4G install (+ appmanifest) into the prefix
#   midnight-channel.sh run [--accept-new-runtime]
#                                             launch P4G (direct, with SteamAppId), log, collect crash dumps
#   midnight-channel.sh backup-saves          snapshot Steam userdata/*/1113000 and %LOCALAPPDATA%\Sega\P4G
#   midnight-channel.sh kill                  terminate everything in the prefix (wineserver -k)
#   midnight-channel.sh env                   print the environment (eval "$(midnight-channel.sh env)" for manual wine use)
#
# Overridable: MC_HOME, MC_RUNTIME, MC_MAX_FINGERPRINTS, WINEDEBUG
set -euo pipefail

APPID=1113000
HERE=$(cd "$(dirname "$0")" && pwd)
MC_HOME=${MC_HOME:-$HOME/Library/Application Support/Midnight Channel}
MC_RUNTIME=${MC_RUNTIME:-$HERE/wine}                    # inside the app: Contents/Resources/wine
export WINEPREFIX=${WINEPREFIX:-$MC_HOME/prefix}
LOGDIR=$MC_HOME/logs
SAVEDIR=$MC_HOME/save-backups
LOCK=$MC_HOME/runtime.lock                              # hash of the runtime Denuvo last saw
STEAM_DIR="$WINEPREFIX/drive_c/Program Files (x86)/Steam"
GAME_DIR="$STEAM_DIR/steamapps/common/Persona 4 Golden"
MC_DESKTOP=${MC_DESKTOP:-1600x1000}
STEAM_SETUP_URL=https://cdn.cloudflare.steamstatic.com/client/installer/SteamSetup.exe

WINE="$MC_RUNTIME/bin/wine"
WINESERVER="$MC_RUNTIME/bin/wineserver"

# mono/gecko are not needed by Steam or P4G; disabling them avoids install prompts in wineboot.
export WINEDLLOVERRIDES="${WINEDLLOVERRIDES:-winemenubuilder.exe=d;mscoree=;mshtml=}"
# No trace channels by default: P4G prints ~6 debug strings/s, and +seh dumps registers for each one (~23 MB per
# 30 min). warn+seh still logs patch 0001's "emulated cpuid" line and the game's debug strings, one line each.
export WINEDEBUG="${WINEDEBUG:-err+all,warn+seh}"
export WINEESYNC=0 WINEMSYNC=0

log() { printf '[mc] %s\n' "$*" >&2; }
die() { log "$*"; exit 1; }
stamp() { date +%Y%m%d-%H%M%S; }
steam_running() { pgrep -if 'steam\.exe' >/dev/null 2>&1; }
p4g_running() { pgrep -if 'P4G\.exe' >/dev/null 2>&1; }
rosetta_ok() { /usr/bin/arch -x86_64 /usr/bin/true 2>/dev/null; }
need_runtime() {
  [ -x "$WINE" ] || die "no Wine runtime at $MC_RUNTIME (set MC_RUNTIME)"
  rosetta_ok || die "Rosetta 2 is not installed"
  # A downloaded app (first install or update) is quarantined; clear it on the runtime so Gatekeeper doesn't stop
  # each Wine binary. Attributes only: the runtime hash (Denuvo fingerprint) doesn't change.
  if xattr -p com.apple.quarantine "$WINE" >/dev/null 2>&1; then
    xattr -dr com.apple.quarantine "$MC_RUNTIME" 2>/dev/null || true
  fi
}

# Find a helper next to this script (app bundle) or in the repo checkout.
helper() {
  local f
  for f in "$HERE/$1" "$HERE/../tools/$2/$1"; do [ -f "$f" ] && { echo "$f"; return; }; done
  return 1
}

# --- Denuvo guard -------------------------------------------------------------------------------------------
# Denuvo counts an activation for each new environment fingerprint and locks the game for 24 h after too many
# (error 88500006; seen after ~6 runtime swaps in a day). Changing the Wine runtime changes the fingerprint, so
# only launch the runtime Denuvo already saw, and cap how many distinct ones we use per 24 h.
# LC_ALL=C: sort order (and so the hash) must not depend on the locale; apps opened from Finder get none.
runtime_hash() { (export LC_ALL=C; cd "$MC_RUNTIME" && find lib/wine bin -type f -print0 | sort -z | xargs -0 shasum -a 256 | shasum -a 256 | cut -d' ' -f1); }
fingerprints_24h() { # distinct runtime hashes launched in the last 24 h, plus $1 if given
  local since; since=$(date -v-24H '+%F %T')
  { awk -F'\t' -v s="$since" '$1 >= s {print $3}' "$LOGDIR/launches.tsv" 2>/dev/null; [ -n "${1:-}" ] && echo "$1"; } |
    sed '/^$/d' | sort -u | wc -l | tr -d ' '
}
denuvo_guard() { # $1 = --accept-new-runtime to allow a runtime Denuvo hasn't seen yet
  local h n max=${MC_MAX_FINGERPRINTS:-3}
  h=$(runtime_hash)
  if [ -f "$LOCK" ] && [ "$(cat "$LOCK")" != "$h" ]; then
    [ "${1:-}" = --accept-new-runtime ] ||
      { log "NEW_RUNTIME: the Wine runtime changed since the last launch; Denuvo will likely count a new activation"; exit 3; }
  fi
  n=$(fingerprints_24h "$h")
  [ "$n" -le "$max" ] ||
    { log "FINGERPRINT_CAP: this would be runtime #$n in 24 h (cap $max, see $LOGDIR/launches.tsv)"; exit 4; }
  echo "$h" >"$LOCK"
  printf '%s\t%s\t%s\n' "$(date '+%F %T')" "$MC_RUNTIME" "$h" >>"$LOGDIR/launches.tsv"
  log "denuvo: runtime $n/$max in the last 24 h"
}

# --- commands -----------------------------------------------------------------------------------------------
cmd_status() { # --full also hashes the runtime (~2 s) to compare it with the lock
  local lock=unknown
  if [ "${1:-}" = --full ]; then
    lock=none
    [ -f "$LOCK" ] && [ -x "$WINE" ] && { [ "$(cat "$LOCK")" = "$(runtime_hash)" ] && lock=match || lock=changed; }
  fi
  echo "rosetta=$(rosetta_ok && echo yes || echo no)"
  echo "runtime=$([ -x "$WINE" ] && echo yes || echo no)"
  echo "prefix=$([ -f "$WINEPREFIX/system.reg" ] && echo yes || echo no)"
  echo "steam=$([ -f "$STEAM_DIR/steam.exe" ] && echo yes || echo no)"
  echo "steam_login=$(grep -qs '"AccountName"' "$STEAM_DIR/config/loginusers.vdf" && echo yes || echo no)"
  echo "game=$([ -f "$GAME_DIR/P4G.exe" ] && echo yes || echo no)"
  echo "steam_running=$(steam_running && echo yes || echo no)"
  echo "game_running=$(p4g_running && echo yes || echo no)"
  echo "runtime_lock=$lock"
  echo "fingerprints_24h=$(fingerprints_24h)"
  echo "fingerprint_cap=${MC_MAX_FINGERPRINTS:-3}"
  echo "home=$MC_HOME"
}

cmd_setup() {
  need_runtime
  mkdir -p "$WINEPREFIX" "$LOGDIR"
  if [ ! -f "$WINEPREFIX/system.reg" ]; then
    log "creating Wine prefix (takes a minute)"
    "$WINE" wineboot -u >"$LOGDIR/setup-$(stamp).log" 2>&1
    "$WINE" reg add 'HKCU\Software\Wine' /v Version /t REG_SZ /d win10 /f >/dev/null 2>&1
    "$WINESERVER" -w
  fi
  if [ ! -f "$STEAM_DIR/steam.exe" ]; then
    local setup="$MC_HOME/SteamSetup.exe"
    log "downloading Steam installer from Valve"
    [ -f "$setup" ] || curl -fL --progress-bar -o "$setup" "$STEAM_SETUP_URL"
    "$WINE" "$setup" /S >"$LOGDIR/steam-install-$(stamp).log" 2>&1 || true
    "$WINESERVER" -w
    [ -f "$STEAM_DIR/steam.exe" ] || die "Steam install failed (see $LOGDIR)"
  fi
  log "setup complete"
}

cmd_import_game() {
  local src=${1:?usage: import-game <P4G dir>}
  [ -f "$src/P4G.exe" ] || die "no P4G.exe in $src"
  mkdir -p "$STEAM_DIR/steamapps/common"
  [ -e "$GAME_DIR" ] && die "already present: $GAME_DIR"
  log "cloning (APFS clonefile, falls back to copy) $src -> $GAME_DIR"
  cp -cR "$src" "$GAME_DIR" 2>/dev/null || cp -R "$src" "$GAME_DIR"
  rm -rf "$GAME_DIR/crashdat/bd"   # don't import someone else's crash reports
  local acf="$src/../../appmanifest_$APPID.acf"
  [ -f "$acf" ] && cp "$acf" "$STEAM_DIR/steamapps/" && log "imported appmanifest_$APPID.acf"
  log "import complete"
}

# Replace steamwebhelper.exe with our shim (re-applied after every Steam self-update). Only Steam's own binary
# may be moved to steamwebhelper_real.exe: moving an older shim there makes the shim launch itself forever.
is_shim() { # our shim has a marker; shims built before the marker existed are ~70 KB (Steam's binary is MBs)
  grep -qa MIDNIGHT_CHANNEL_WEBHELPER_SHIM "$1" || [ "$(stat -f %z "$1")" -lt 1000000 ]
}
install_webhelper_shim() {
  local shim d cur real
  shim=$(helper steamwebhelper.exe steamwebhelper-wrapper) || { log "webhelper shim not found"; return 1; }
  for d in "$STEAM_DIR"/bin/cef/cef.win*; do
    cur="$d/steamwebhelper.exe" real="$d/steamwebhelper_real.exe"
    [ -f "$cur" ] || continue
    cmp -s "$shim" "$cur" && continue
    if [ -f "$real" ] && is_shim "$real"; then
      log "$(basename "$d"): steamwebhelper_real.exe is not Steam's binary; leaving it alone (repair Steam's files)"
      continue
    fi
    if is_shim "$cur"; then
      cp "$shim" "$cur"                    # newer shim; Steam's binary is already in steamwebhelper_real.exe
      log "updated webhelper shim in $(basename "$d")"
    else
      mv -f "$cur" "$real"                 # Steam's binary (fresh install, or Steam updated itself)
      cp "$shim" "$cur"
      log "installed webhelper shim in $(basename "$d")"
    fi
  done
}

# P4G only keeps reading XInput pads: with a raw DualSense/DualShock 4 it stops polling the pad ~6 s in (after six
# WMI Win32_PnPEntity scans for an IG_ device). Wine passes Sony pads through raw ("hidraw") by default; DisableHidraw
# makes winebus expose them through SDL as XInput gamepads instead. winebus reads it when the prefix starts, so restart
# the prefix (Steam isn't running yet) the first time. A prefix setting, so the Denuvo fingerprint is unaffected.
use_xinput_controllers() {
  grep -qs '"DisableHidraw"=dword:00000001' "$WINEPREFIX/system.reg" && return
  "$WINE" reg add 'HKLM\System\CurrentControlSet\Services\winebus' /v DisableHidraw /t REG_DWORD /d 1 /f >/dev/null 2>&1 ||
    { log "controllers: could not set winebus DisableHidraw"; return 0; }
  "$WINESERVER" -k 2>/dev/null || true
  "$WINESERVER" -w
  log "controllers: PlayStation pads are now exposed as XInput gamepads"
}

cmd_steam() {
  need_runtime
  [ -f "$STEAM_DIR/steam.exe" ] || die "Steam is not installed (run setup)"
  mkdir -p "$LOGDIR"
  if steam_running; then
    [ "${1:-}" = --login ] && "$WINE" "$STEAM_DIR/steam.exe" steam://open/main >/dev/null 2>&1
    log "steam already running"; return
  fi
  local silent=-silent; [ "${1:-}" = --login ] && silent=
  local lf="$LOGDIR/steam-$(stamp).log"
  install_webhelper_shim || true
  use_xinput_controllers
  # Steam's CEF under Wine/macOS paints black or off-screen (Wine bug 53802; no cross-process swapchains).
  # Keep CEF on software in a single process, inside a Wine virtual desktop that clamps windows.
  (cd "$STEAM_DIR" && WINEDEBUG=-all nohup "$WINE" explorer "/desktop=MidnightChannel,$MC_DESKTOP" 'C:\Program Files (x86)\Steam\steam.exe' $silent \
      -no-cef-sandbox -cef-disable-gpu -cef-disable-gpu-compositing -cef-single-process -noverifyfiles >"$lf" 2>&1 &)
  log "steam started (log: $lf)"
}

collect_dumps() { # $1 = log basename, $2 = marker file; copies dumps newer than marker + triage
  local out=$1 marker=$2 triage
  triage=$(helper mdmp_triage.py .) || triage=
  find "$GAME_DIR/crashdat" -name '*.dmp' -newer "$marker" 2>/dev/null | while read -r d; do
    cp "$d" "$out.$(basename "$d")"
    log "crash dump: $out.$(basename "$d")"
    # /usr/bin/python3 is only a stub (it prompts to install developer tools) without the Command Line Tools.
    [ -n "$triage" ] && xcode-select -p >/dev/null 2>&1 &&
      { python3 "$triage" "$d" --exe "$GAME_DIR/P4G.exe" | tee "$out.triage.txt" >&2 || true; }
  done
}

cmd_run() {
  need_runtime
  [ -f "$GAME_DIR/P4G.exe" ] || die "Persona 4 Golden is not installed (install it from Steam, or import-game)"
  p4g_running && die "Persona 4 Golden is already running"
  mkdir -p "$LOGDIR"
  denuvo_guard "${1:-}"
  local started_steam=0
  if ! steam_running; then
    started_steam=1
    # P4G's SteamAPI_Init fails ("Unable to initialize SteamAPI") unless Steam has finished logging on.
    local cl="$STEAM_DIR/logs/connection_log.txt" n i
    n=$(grep -c 'Logged On' "$cl" 2>/dev/null || true)
    cmd_steam; log "waiting for steam to log on"
    for i in $(seq 90); do [ "$(grep -c 'Logged On' "$cl" 2>/dev/null || true)" -gt "${n:-0}" ] && break; sleep 2; done
    [ "$(grep -c 'Logged On' "$cl" 2>/dev/null || true)" -gt "${n:-0}" ] || die "Steam did not log on within 180 s (open Steam and log in first)"
    sleep 5; log "steam logged on"
  fi
  # P4G recreates its swapchain on scene changes, and DXVK then "restores" Wine's saved display mode even though it
  # never changed it. When that saved mode is a real one (seen: 1800x1169@60), macOS drops from ProMotion 120 Hz to
  # 60 Hz mid-game. Emulated modesetting keeps P4G's mode changes inside Wine; the Mac display is never switched.
  # A prefix setting, not a runtime change, so the Denuvo fingerprint is unaffected.
  grep -qs '"EmulateModeset"="Y"' "$WINEPREFIX/user.reg" ||
    "$WINE" reg add 'HKCU\Software\Wine\AppDefaults\P4G.exe\X11 Driver' /v EmulateModeset /t REG_SZ /d Y /f >/dev/null 2>&1 || true
  local lf="$LOGDIR/p4g-$(stamp)" marker; marker=$(mktemp)
  { log "runtime: $MC_RUNTIME ($("$WINE" --version))"; log "prefix: $WINEPREFIX"; log "WINEDEBUG=$WINEDEBUG"
    echo "uname: $(uname -a)"; sw_vers; sysctl -n machdep.cpu.brand_string; } >"$lf.env" 2>&1
  log "launching Persona 4 Golden"
  # DXVK_ASYNC: compile new pipelines in the background instead of stalling the frame (stutter on new effects).
  # An environment setting, not a runtime change, so the Denuvo fingerprint is unaffected.
  (cd "$GAME_DIR" && SteamAppId=$APPID SteamGameId=$APPID DXVK_ASYNC=${DXVK_ASYNC:-1} "$WINE" P4G.exe >"$lf.log" 2>&1) || true
  while p4g_running; do sleep 2; done
  log "P4G exited; log: $lf.log ($(wc -l <"$lf.log" | tr -d ' ') lines)"
  grep -nE 'Unhandled|page fault' "$lf.log" | tail -5 >&2 || true
  collect_dumps "$lf" "$marker"; rm -f "$marker"
  [ "$started_steam" = 1 ] && stop_steam
  return 0
}

# Quit Steam gracefully (it finishes the Steam Cloud upload of the save on the way out), then stop Wine.
stop_steam() {
  local i
  steam_running || return 0
  log "closing Steam"
  sleep 5   # let Steam notice the game exited and start the cloud sync
  "$WINE" "$STEAM_DIR/steam.exe" -shutdown >/dev/null 2>&1 || true
  for i in $(seq 60); do steam_running || break; sleep 1; done
  "$WINESERVER" -k 2>/dev/null || true
  log "Steam closed"
}

cmd_backup_saves() {
  local dst="$SAVEDIR/$(stamp)" n=0 d
  mkdir -p "$dst"
  for d in "$STEAM_DIR"/userdata/*/$APPID; do [ -d "$d" ] && { mkdir -p "$dst/steam-userdata"; cp -R "$d" "$dst/steam-userdata/$(basename "$(dirname "$d")")"; n=$((n+1)); }; done
  for d in "$WINEPREFIX"/drive_c/users/*/AppData/Local/Sega/P4G; do [ -d "$d" ] && { mkdir -p "$dst/localappdata"; cp -R "$d" "$dst/localappdata/"; n=$((n+1)); }; done
  log "backed up $n location(s) to $dst"
}

cmd_kill() { "$WINESERVER" -k 2>/dev/null || true; log "prefix processes killed"; }
cmd_env() {
  printf 'export WINEPREFIX=%q WINEDLLOVERRIDES=%q WINEDEBUG=%q PATH=%q\n' \
    "$WINEPREFIX" "$WINEDLLOVERRIDES" "$WINEDEBUG" "$MC_RUNTIME/bin:$PATH"
}

c=${1:-}; shift || true
case "$c" in
  status) cmd_status "$@" ;; setup) cmd_setup ;; steam) cmd_steam "$@" ;; import-game) cmd_import_game "$@" ;;
  run) cmd_run "$@" ;; backup-saves) cmd_backup_saves ;; kill) cmd_kill ;; env) cmd_env ;;
  *) sed -n '5,19p' "$0"; exit 1 ;;
esac
