/*
 * steamwebhelper.exe shim for running the Windows Steam client under Wine on macOS.
 *
 * Steam's CEF (Chromium 126) paints its windows black under Wine/macOS when the GPU
 * process and the out-of-process renderer are used (cross-process D3D11 swapchains are
 * not supported; see DXMT issue #141 and Wine bug 53802). Steam does not forward extra
 * Chromium switches, so this shim is installed in place of steamwebhelper.exe and
 * re-executes the real binary (renamed steamwebhelper_real.exe) with
 * "--disable-gpu --single-process" prepended. Approach credited to
 * github.com/notpop/steam-on-m1-wine (MIT); this is an independent implementation.
 *
 * Build: x86_64-w64-mingw32-clang -O2 -municode -mwindows -o steamwebhelper.exe wrapper.c
 *
 * SPDX-License-Identifier: MIT
 */
#ifndef UNICODE
#define UNICODE
#endif
#ifndef _UNICODE
#define _UNICODE
#endif
#include <windows.h>
#include <wchar.h>

#define EXTRA_FLAGS L" --disable-gpu --single-process"

/* Lets midnight-channel.sh tell this shim apart from Steam's real steamwebhelper.exe. */
__attribute__((used)) static const char shim_marker[] = "MIDNIGHT_CHANNEL_WEBHELPER_SHIM";

/* Skip argv[0] in a raw command line, honouring quotes like CommandLineToArgvW. */
static const WCHAR *skip_argv0(const WCHAR *cmd)
{
    BOOL quoted = FALSE;
    for (; *cmd; cmd++)
    {
        if (*cmd == L'"') quoted = !quoted;
        else if (!quoted && (*cmd == L' ' || *cmd == L'\t')) break;
    }
    return cmd;  /* points at the separator (or terminator) before argv[1] */
}

int WINAPI wWinMain(HINSTANCE inst, HINSTANCE prev, LPWSTR unused, int show)
{
    WCHAR real[MAX_PATH], *slash, *cmd;
    STARTUPINFOW si = { sizeof(si) };
    PROCESS_INFORMATION pi;
    DWORD code = 1;
    size_t len;

    if (!GetModuleFileNameW(NULL, real, MAX_PATH)) return 1;
    if (!(slash = wcsrchr(real, L'\\'))) return 1;
    /* If we were installed as steamwebhelper_real.exe ourselves, launching it would recurse forever. */
    if (!_wcsicmp(slash + 1, L"steamwebhelper_real.exe")) return 1;
    wcscpy(slash + 1, L"steamwebhelper_real.exe");

    const WCHAR *args = skip_argv0(GetCommandLineW());
    len = wcslen(real) + wcslen(EXTRA_FLAGS) + wcslen(args) + 3;
    if (!(cmd = HeapAlloc(GetProcessHeap(), 0, len * sizeof(WCHAR)))) return 1;
    swprintf(cmd, len, L"\"%ls\"%ls%ls", real, EXTRA_FLAGS, args);

    GetStartupInfoW(&si);
    if (!CreateProcessW(real, cmd, NULL, NULL, TRUE, 0, NULL, NULL, &si, &pi)) return 1;
    WaitForSingleObject(pi.hProcess, INFINITE);
    GetExitCodeProcess(pi.hProcess, &code);
    CloseHandle(pi.hThread);
    CloseHandle(pi.hProcess);
    return (int)code;
}
