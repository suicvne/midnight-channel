# Findings log

Evidence log for running Persona 4 Golden (Steam appid 1113000) under free Wine on Apple Silicon.
Every entry is marked **VERIFIED** (reproduced here, with the artefact named), **REPORTED** (someone
else's claim, with a source) or **HYPOTHESIS**.

Test machine: MacBook Pro M1 Pro, macOS 15.8.1 (24H32), Rosetta 2, Swift 6.1.2 (Command Line Tools only).

## Game binary

- **VERIFIED**: buildid 10836033; `P4G.exe` is PE32+, 436 MB, PE timestamp 1678199691 (2023-03-07).
- **VERIFIED**: it is Denuvo-protected. Sections `.xpdata` and `.arch` (RWX, VA 0x1e500000–0x37834db6, about 400 MB of VM code),
  entry point in the `.text1` stub (0x37839020); strings `DODENUVO`, `denuvo_atd`, `Denuvo Timing`.
  There is no `.bind` section, so no SteamStub.
- **VERIFIED**: imports D3D11 (`D3D11CreateDeviceAndSwapChain`), dinput8, steam_api64.dll; loads d3dx11_43, d3dcompiler_47.

## Original failure (user's Whisky fork, `com.franke.Whisky` 3.7.0)

Runtime "WhiskyWine 3.1.1" = wine-11.0, CrossOver-derived (ntdll.so contains `ROSETTA_X87_PATH` and fakes success when
debug registers are set), DXMT 0.80, Windows Steam in the bottle.

- **VERIFIED** (Crashpad minidump `crashdat/bd/reports/42be3882-….dmp`, triaged with `tools/mdmp_triage.py`):
  - `ACCESS_VIOLATION` write 8 s after process start, at `ucrtbase.dll+0x5f547` (memset; `movups [rax], xmm0`,
    rcx=0x0101…01, r8=0x120), destination `0xed35b078`.
  - The return address at `[rsp]` is `P4G.exe+0x30a2fb07`, which lies inside the Denuvo `.arch` section.
  - D3D11/DXGI/DXMT, `steamclient64.dll` and the overlay were already loaded, so the failure happens after graphics and Steam init.

## Rosetta self-modifying-code bug

`tools/rosetta-smc-repro/smc_cpuid.c` is an x86_64 binary, run directly under Rosetta with no Wine.

- **VERIFIED**: `add dword [rip+0], key` that decrypts the *immediately following* `cpuid` in the same block → Rosetta
  executes the stale (encrypted) bytes. With ciphertext `90 a2 …` the stale path is `nop; mov [moffs64], al`, which
  faults with SIGSEGV, trapno 14 (page fault), err 0x6, RIP at the `a2` byte, `[RIP-1] == 0f` in current memory, and
  `si_addr == imm64`.
- **VERIFIED**: if a `jmp` or a page boundary separates the store from the modified instruction, execution is correct.
- **VERIFIED**: emulating `cpuid` in the SIGSEGV handler (RIP += 1, RAX..RDX from `cpuid(eax, ecx)`) recovers and
  gives the correct result ("Genu").
- **REPORTED**: MacGameFix (github.com/MathiasKowoll/MacGameFix) `0019-ntdll-rosetta-smc-cpuid.patch` uses the same
  technique for P4G; its author reports a fault at `P4G.exe+0x269d745b` (also `.arch`). That crash site differs from the
  one above; whether the memset crash is a downstream effect of the same bug is a **HYPOTHESIS** to be tested.

## Windows Steam under upstream Wine 11.0 (Gcenx wine-stable 11.0_1)

- **VERIFIED**: `SteamSetup.exe /S` installs. The first start crashed once during the bootstrap self-update
  (`Unhandled page fault on read access to 00004ECD at address 7BF21139`, 32-bit main thread). The second start succeeded
  and the crash has not recurred.
- **VERIFIED**: with the GPU process enabled, CEF's ANGLE/D3D11 path on DXMT logs
  `CreateSwapChain: cross-process swapchain not supported yet` / `EGL_BAD_ALLOC`, and the login window stays black.
- **VERIFIED**: `-cef-disable-gpu` alone was not enough (the window was black or not visible). What works: a shim
  `steamwebhelper.exe` (`tools/steamwebhelper-wrapper/`) that adds `--disable-gpu --single-process`, plus Steam
  inside a Wine virtual desktop (`explorer /desktop=P4G,1600x1000`) and `-noverifyfiles` so Steam doesn't restore the
  original helper. The login window then renders (user-confirmed screenshot). Approach credited to
  github.com/notpop/steam-on-m1-wine (MIT).
- Note: `webhelper.txt` logs the login window at `pos: 805240832,805240832` in every configuration, including the
  working one, so that value is not the actual on-screen position.

## Patched runtime (`build/runtimes/patched`)

Gcenx wine-stable 11.0_1 + DXMT v0.80 with `ntdll.so`, `ntdll.dll`, `d3dx11_42.dll` and `d3dx11_43.dll` replaced by builds
of upstream `wine-11.0` (db11d0f) with `runtime/patches/0001` (Rosetta SMC cpuid emulation) and `0002`
(`D3DX11CreateThreadPump` → `E_NOTIMPL`).

- **VERIFIED**: builds as an x86_64 cross build from arm64: native host tools in `build/wine-tools`, host CC
  `/usr/bin/clang -arch x86_64`, PE side with llvm-mingw 20261117, bison 3.8.2. Building under `arch -x86_64` fails because
  of Apple's xcrun shim ("Attachment of code signature supplement failed").

## P4G launch results, 2026-11-27 (Gcenx 11.0_1 base, in-prefix Steam, direct launch with SteamAppId)

| # | Runtime | Graphics | Result (VERIFIED, logs in `build/logs/`) |
|---|---------|----------|------------------------------------------|
| 1 | baseline | DXMT 0.80 | `Failed to create metal view, it seems like your Wine has no exported symbols needed by DXMT` → P4G aborts (0x40000015) at 8 s. Gcenx `winemac.so` exports no macdrv symbols. |
| 2 | base-wined3d | wined3d GL 4.1 | `wined3d_select_feature_level: None of the requested D3D feature levels is supported` → "Could not create a DirectX Device" / below minimum requirements. |
| 3 | base-wined3d | wined3d Vulkan (MoltenVK) | Same: no supported feature level. |
| 4 | base-dxvk | DXVK-macOS 1.10.3 + MoltenVK 1.4.1 | **D3D_FEATURE_LEVEL_11_0 device and 1800x1169 swapchain created**, then `unimplemented function d3dx11_43.dll.D3DX11CreateThreadPump, aborting`, which is the case patch 0002 fixes. |
| 5 | patched-dxvk | DXVK-macOS 1.10.3 | Got past ThreadPump, but Denuvo showed **codefusion error 88500006** (activation limit: "try again after 24 hours") before D3D init. `emulated cpuid` never logged. |

Conclusions:
- **VERIFIED**: on Gcenx's upstream build, DXVK-macOS is the only backend that gives P4G a D3D11 FL 11_0 device as-is. DXMT also needs
  exported `winemac.so` symbols plus the Wine 11 `client_view` / `OnMainThread` fixes (documented by steam-on-m1-wine).
- **VERIFIED**: patch 0002 is required on upstream Wine.
- **HYPOTHESIS**: changing `ntdll.dll`/`ntdll.so` changed Denuvo's environment fingerprint, and the day's many runtime swaps used up the
  activation allowance. Mitigation: freeze one runtime (`patched-dxvk`) for all future launches.
- Still unknown: whether patch 0001 (Rosetta SMC cpuid) is triggered in this configuration. Retry no earlier than
  2026-11-28 09:06 local.

## Launch 2026-11-28 09:56 (patched-dxvk, frozen) and the direct-syscall bug

- **VERIFIED**: Denuvo activation passed (no 88500006). P4G crashed at 8 s with the *same* signature as the original Whisky
  crash: `ucrtbase+0x5f547` memset, return address `P4G.exe+0x30a2fb07` (`.arch`), rcx=0x0101…01, r8=0x120. So the crash
  doesn't depend on DXMT vs DXVK or on CrossOver vs upstream Wine. `emulated cpuid` was logged 0 times, so patch 0001 isn't involved.
- **VERIFIED**: before the crash, Denuvo code in `.arch` issues raw `syscall` with rax=0x36 (NtQuerySystemInformation, same
  number in Wine's table). On macOS they arrive via `sigsys_handler`, and every one returned `c0000005`: the dispatcher faults at
  `ntdll.so+0x30718` (`movq 0x320(%r13),%rdi`) reading address 0x320.
- **VERIFIED** cause: `sigsys_handler` calls `init_handler()` (GSBASE → pthread TEB) but never `leave_handler()`, so the
  dispatcher's `movq %gs:0x30,%r13` (TEB) reads 0. Upstream master (`handle_syscall_opcode`) has the same omission.
- **VERIFIED**: `tools/syscall-repro/direct_syscall.exe` reproduces it with no Denuvo: frozen runtime → `c0000005` FAIL;
  with `runtime/patches/0003` → `STATUS_SUCCESS`, PageSize 4096, 8 CPUs, PASS.
- **HYPOTHESIS**: the failed syscalls leave Denuvo with garbage, which becomes the bad memset destination (it differs per run).
  Test runtime with the fix: `build/runtimes/patched-dxvk-sigsys` (not yet launched with P4G; doing so means a new fingerprint).

## Launch 2026-11-28 10:08 (patched-dxvk-sigsys = Wine 11.0 + patches 0001–0003, DXVK-macOS): P4G RUNS

- **VERIFIED** (user screenshot): the intro movie plays. Log `build/logs/p4g-20261128-100844.log`: 90 direct syscalls via SIGSYS,
  0 `handle_syscall_fault`, no memset crash.
- **VERIFIED**: `emulated cpuid skipped by Rosetta` logged 8 times, so patch 0001 *is* exercised. All three patches are needed.
- Frozen runtime is now `patched-dxvk-sigsys` (`build/runtimes/FROZEN`).

## Controller drops out ~6–10 s in (DualSense over USB, 2026-11-28)

- Symptom: a PS5 controller works for a few seconds after launch, then the game ignores it (lights stay on, Steam still
  sees the PS button). Replugging gives another few seconds.
- **VERIFIED** not the cause: Steam Input (forced off per game: same result), the Steam overlay, window focus, or the
  cable/port. The macOS-kernel USB disconnects seen in the logs were the user replugging.
- **VERIFIED** (`+dinput,+wbemprox` trace): the pad's HID reports keep arriving at 250 Hz with live button data, but P4G
  stops calling `GetDeviceState` on it 3 ms after its sixth once-per-second WMI `Win32_PnPEntity` scan (the usual
  `IsXInputDevice` check reading every `DeviceID`). Keyboard and mouse polling continue. Same after a replug.
- **VERIFIED** cause: winebus prefers raw passthrough ("hidraw"; on macOS via IOHID) for Sony pads, so the game only gets
  a raw DualSense with no `IG_` device. winebus log: `ignoring non-hidraw device 054c:0ce6` (the SDL copy).
- **VERIFIED** fix (user tested): `HKLM\System\CurrentControlSet\Services\winebus` `DisableHidraw`=dword:1. winebus then exposes the
  pad through SDL as an XInput gamepad (`HID\VID_054C&PID_0CE6&IG_00…`) and the controller keeps working. Applied by
  `use_xinput_controllers` in `midnight-channel.sh`; a prefix setting, so the Denuvo fingerprint doesn't change.

## Frame drops to ~30 fps (2026-11-29)

- Symptom: in busier scenes the game falls from 60–120 fps to around 30 fps for long stretches, not just brief stutters.
- **VERIFIED** not the cause: Low Power Mode (off), thermal throttling (none recorded), power source (on AC), display
  refresh (still 1800x1169@120 thanks to `EmulateModeset`).
- **VERIFIED** (`sample` of the live process, game main thread, 1 s windows):

  | main thread    | smooth (14:08) | dropping (14:11) |
  |----------------|----------------|------------------|
  | `NtDelayExecution` (frame-limiter sleep) | 28% | 0% |
  | `NtWaitForSingleObject` (server_select) | 24% | 33–36% |
  | `NtReleaseMutant` (server call) | 14% | 17–18% |
  | game code | ~30% | 46–47% |

  wineserver used 22–40% CPU at the same time.
- **VERIFIED** cause: the runtime (Gcenx wine-stable 11.0) has no esync/msync. `WINEMSYNC`/`WINEESYNC` don't appear in
  its `ntdll.so`, so `WINEESYNC=0 WINEMSYNC=0` in `midnight-channel.sh` has no effect. Each Win32 mutex lock/release
  and each wait is a round trip to wineserver, which is single-threaded, runs under Rosetta, and is shared with Steam.
  P4G takes mutexes thousands of times a second, so in heavy scenes the main thread runs out of frame time, and FIFO
  vsync rounds the missed frames down to the next refresh.
- Smaller contributors, fixed in `midnight-channel.sh` (launch settings, not runtime changes, so the Denuvo fingerprint
  doesn't change):
  - `WINEDEBUG` defaulted to `+seh,+loaddll,+process`. P4G prints ~6 debug strings a second, and `+seh` logs a full
    register dump for each one (23 MB per 30 min). Default is now `err+all,warn+seh`.
  - DXVK-macOS async was available but off, so new pipelines compiled while the frame waited. `DXVK_ASYNC=1` is now set.
- **TODO** real fix: a runtime with msync (Gcenx staging- or CrossOver-based Wine) plus patches 0001–0003. Denuvo will
  see it as a new machine (counts toward the 3-runtimes-per-24-h guard).
