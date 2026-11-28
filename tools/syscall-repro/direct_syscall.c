/* direct_syscall.c: mimic Denuvo's direct syscalls in P4G.exe without Denuvo.
 *
 * From build/logs/p4g-20261128-095653.log, all of P4G's direct syscalls were
 *   syscall 0x36 = NtQuerySystemInformation(SystemBasicInformation, <stack buf>, 0x40, NULL)
 * from 10 call sites on the main thread and a worker thread. On macOS, Wine routes a raw `syscall`
 * from PE code through sigsys_handler. This test issues exactly that call and checks that
 *   - it returns STATUS_SUCCESS,
 *   - the result is byte-identical to the regular ntdll export (anti-tamper code compares the two),
 *   - per-thread state (TEB: last error, TLS, thread id) is intact afterwards,
 * on the main thread and a second thread, 10000 times each. Exit code 0 = PASS. */
#include <windows.h>
#include <stdio.h>
#include <string.h>

#define CALLS 10000

typedef LONG (WINAPI *pNtQSI)(ULONG, void *, ULONG, ULONG *);
static pNtQSI api_NtQuerySystemInformation;
static DWORD tls;

/* Same shape as a Windows ntdll stub: mov r10,rcx; mov eax,N; syscall; ret */
__attribute__((naked)) static LONG raw_NtQuerySystemInformation(ULONG cls, void *buf, ULONG len, ULONG *ret)
{
    __asm__( "movq %rcx,%r10\n\t"
             "movl $0x36,%eax\n\t"
             "syscall\n\t"
             "ret" );
}

static DWORD WINAPI worker(void *name)
{
    BYTE ref[0x40], buf[0x40];
    LONG st;
    int i, fails = 0;
    DWORD tid = GetCurrentThreadId();

    memset(ref, 0xcc, sizeof(ref));
    st = api_NtQuerySystemInformation(0, ref, 0x40, NULL);
    if (st) { printf("%s: ntdll export failed %08lx\n", (char *)name, (unsigned long)st); return 1; }
    TlsSetValue(tls, (void *)(ULONG_PTR)tid);

    for (i = 0; i < CALLS; i++)
    {
        memset(buf, 0xcc, sizeof(buf));
        SetLastError(0x1234 + i);
        st = raw_NtQuerySystemInformation(0 /* SystemBasicInformation */, buf, 0x40, NULL);
        if (st || memcmp(buf, ref, sizeof(buf)) || GetLastError() != 0x1234 + (DWORD)i ||
            TlsGetValue(tls) != (void *)(ULONG_PTR)tid || GetCurrentThreadId() != tid)
        {
            if (fails++ < 3)
                printf("%s: call %d: status=%08lx match=%d lasterr=%lx tls_ok=%d\n", (char *)name, i,
                       (unsigned long)st, !memcmp(buf, ref, sizeof(buf)), GetLastError(),
                       TlsGetValue(tls) == (void *)(ULONG_PTR)tid);
        }
    }
    printf("%s: %d/%d direct syscalls correct (PageSize=%lu, CPUs=%d)\n", (char *)name, CALLS - fails, CALLS,
           *(ULONG *)(ref + 8), ref[0x38]);
    return fails != 0;
}

int main(void)
{
    HANDLE t;
    DWORD r1, r2 = 1;

    api_NtQuerySystemInformation = (pNtQSI)GetProcAddress(GetModuleHandleA("ntdll.dll"), "NtQuerySystemInformation");
    tls = TlsAlloc();
    r1 = worker("main thread");
    t = CreateThread(NULL, 0, worker, "worker thread", 0, NULL);
    WaitForSingleObject(t, INFINITE);
    GetExitCodeThread(t, &r2);
    printf("%s\n", r1 || r2 ? "FAIL" : "PASS");
    return r1 || r2;
}
