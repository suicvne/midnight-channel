# Midnight Channel

Run the Steam version of **Persona 4 Golden** on Apple Silicon Macs.

Midnight Channel is a small launcher app around a patched Wine runtime. It sets up Wine and the Windows Steam
client, then starts the game. You need to own P4G on Steam. No game files are included or modified, and
Denuvo isn't bypassed: the game activates through your own Steam account, as on Windows.

## Screenshots
<table>
  <tr>
    <td><img src="docs/screenshots/app-first-run.png" alt="Midnight Channel on first run: setup checklist"></td>
    <td><img src="docs/screenshots/app-ready.png" alt="Midnight Channel ready to play"></td>
  </tr>
  <tr>
    <td align="center">First run: the setup checklist</td>
    <td align="center">Ready to play</td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/game-town.jpg" alt="Shopping District, South, running at about 118 fps"></td>
    <td><img src="docs/screenshots/game-persona.jpg" alt="Persona status screen"></td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/game-yukiko.jpg" alt="Dialogue with Yukiko on the riverbank"></td>
    <td><img src="docs/screenshots/game-yukiko-gift.jpg" alt="Yukiko's Valentine's Day event"></td>
  </tr>
  <tr>
    <td colspan="2"><img src="docs/screenshots/game-kotatsu.jpg" alt="Evening at the Dojima house"></td>
  </tr>
</table>

## Requirements
* Apple Silicon Mac (tested on macOS 15)
* Rosetta 2 (the app offers to install it)
* Steam account that owns Persona 4 Golden
* About 15 GB of free disk space

## Install
1. Download `MidnightChannel-<version>.zip` from [Releases](../../releases) and move the app to `/Applications`.
2. The app is ad-hoc signed, so macOS blocks it the first time. Open it, then click **Open Anyway** in
   **System Settings → Privacy & Security**, or run:
   ```
   xattr -dr com.apple.quarantine "/Applications/Midnight Channel.app"
   ```
3. Work through the checklist: Rosetta, Wine and Steam, Steam login, then install the game in Steam (or **Import…**
   an existing copy). Press **Play**.

Your data (Wine prefix, Steam, game, logs, save backups) lives in `~/Library/Application Support/Midnight Channel`.

## What had to be fixed
In every Mac Wine setup tried, P4G crashed about 8 seconds after launch. The cause was Denuvo hitting two bugs below the game:

1. **Rosetta 2 runs stale code.** Denuvo decrypts a `cpuid` instruction in place, using the instruction directly
   before it. Rosetta misses the change and runs the old bytes. Patch `0001` catches the resulting fault and runs
   the `cpuid` Denuvo intended. (`tools/rosetta-smc-repro` reproduces this without Wine.)
2. **Wine's direct syscalls fail on macOS.** Denuvo makes raw `syscall`s. Wine's macOS SIGSYS handler returned
   with the GS register still pointing at the wrong thread data, so every one failed with an access violation,
   and Denuvo crashed on the garbage it got back. Patch `0003` restores the register before returning.
   (`tools/syscall-repro` reproduces this without the game.)

Smaller fixes:
* Patch `0002`: `D3DX11CreateThreadPump` returns an error instead of aborting the game.
* A `steamwebhelper.exe` shim keeps Steam's Chromium UI on software rendering, so its windows aren't black.
* The launcher waits until Steam has logged in before starting the game. Otherwise you get "Unable to initialize SteamAPI".
* PlayStation controllers reach the game as XInput (Xbox-style) pads. Wine passes them through raw by default, and P4G
  stops reading a raw DualSense a few seconds in.

The full investigation is in [docs/FINDINGS.md](docs/FINDINGS.md).

## How it works
* **Runtime:** Gcenx's wine-stable 11.0_1, with `ntdll` and `d3dx11` rebuilt from Wine 11.0 plus the patches in
  `runtime/patches/`, and DXVK-macOS (via MoltenVK) for Direct3D 11.
* **Engine:** `Resources/midnight-channel.sh` does the work: setup, Steam, launch, logs, save backups. The SwiftUI app calls it,
  and you can also run it from a terminal.
* **Denuvo guard:** Denuvo appears to treat a changed Wine runtime as a new machine, and too many in a day locks the
  game for 24 hours (error `88500006`). The app remembers which runtime Denuvo last saw, asks before launching a
  different one, and allows at most 3 different runtimes per 24 hours.

## Build from source
Requires the Xcode Command Line Tools.
```
./build.sh          # builds build/Midnight Channel.app (add --zip for a release zip)
./install.sh        # builds, then copies the app to /Applications
./uninstall.sh      # removes the app; --all also deletes your data folder
```
The first build runs `runtime/build-runtime.sh`, which downloads pinned, checksummed inputs and compiles the
patched Wine files. It's slow the first time and cached afterwards.

## Troubleshooting
Logs and crash dumps are in `~/Library/Application Support/Midnight Channel/logs`.
* **Error 88500006:** Denuvo's daily limit. Wait 24 hours and don't switch app versions in the meantime.
* **"Unable to initialize SteamAPI":** open Steam, wait for it to log in, then press Play.

## License
MIT, except the Wine patches in `runtime/patches/` and `runtime/gcenx-patches/`, which are LGPL-2.1-or-later like Wine.
The patches were written with an AI assistant.

Release builds bundle Wine and other open-source libraries, each under its own license (several are LGPL). Their
license texts are in [Licenses/](Licenses/) and in the app's **About** window. Each release's source snapshot
(the repo at that tag) contains every patch and the scripts that rebuild the runtime from pinned upstream sources;
see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
Persona 4 Golden is a trademark of Atlus/Sega. This project isn't affiliated with them.
