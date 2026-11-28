/*
 * Standalone reproducer for the Rosetta 2 self-modifying-code bug that breaks
 * Denuvo in Persona 4 Golden. No Wine involved.
 *
 * Denuvo decrypts an instruction in place with `add dword [rip+0], key` and
 * executes it immediately. If Rosetta translated the enclosing block before the
 * store, it may keep executing the stale (encrypted) bytes.
 *
 * Build (x86_64, runs under Rosetta):
 *   clang -arch x86_64 -O1 -o smc_cpuid smc_cpuid.c
 *
 * SPDX-License-Identifier: LGPL-2.1-or-later
 */
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/sysctl.h>
#include <sys/wait.h>
#include <unistd.h>
#include <cpuid.h>

typedef uint32_t (*stub_fn)(void);

static uint8_t *alloc_rwx(size_t size)
{
    void *p = mmap(NULL, size, PROT_READ | PROT_WRITE | PROT_EXEC, MAP_PRIVATE | MAP_ANON, -1, 0);
    if (p == MAP_FAILED) { perror("mmap"); exit(1); }
    memset(p, 0xcc, size);
    return p;
}

static void put32(uint8_t *p, uint32_t v) { memcpy(p, &v, 4); }

/* Emits the common prologue; returns pointer past it.
 *   push rbx; mov ebx, 0xdeadbeef; xor eax, eax; xor ecx, ecx */
static uint8_t *prologue(uint8_t *p)
{
    static const uint8_t code[] = { 0x53, 0xbb, 0xef, 0xbe, 0xad, 0xde, 0x31, 0xc0, 0x31, 0xc9 };
    memcpy(p, code, sizeof(code));
    return p + sizeof(code);
}

/* add dword [rip+disp], key */
static uint8_t *emit_add_rip(uint8_t *p, int32_t disp, uint32_t key)
{
    p[0] = 0x81; p[1] = 0x05; put32(p + 2, (uint32_t)disp); put32(p + 6, key);
    return p + 10;
}

/* Tail executed after the (decrypted) cpuid: mov eax, ebx; pop rbx; ret,
 * padded with 0xff so that, read as an imm64, it is the canonical address
 * 0xffffffffc35bd889 (mirrors the high fault addresses seen in P4G). */
static const uint8_t tail[] = { 0x89, 0xd8, 0x5b, 0xc3, 0xff, 0xff, 0xff, 0xff };

/*
 * Plaintext at the patch site is `0f a2 89 d8` (cpuid + start of tail).
 * Ciphertext replaces only the first byte with 0x90 (nop):
 *   stale execution = nop; mov [0xffffffffc35bd889], al   -> SIGSEGV
 *   fresh execution = cpuid; mov eax, ebx; pop rbx; ret     -> returns "Genu"
 */
#define PLAIN  0xd889a20fu
#define CIPHER 0xd889a290u
#define KEY    (PLAIN - CIPHER)

enum variant { V_SAME_BLOCK, V_JMP_BETWEEN, V_OTHER_PAGE, V_COUNT };
static const char *variant_name[] = {
    "same-block   (add [rip+0]; <cipher>)        -- Denuvo pattern",
    "jmp-between  (add [rip+2]; jmp +0; <cipher>)",
    "other-page   (add [rip+X]; jmp far; <cipher>)",
};

static stub_fn build(enum variant v)
{
    uint8_t *page = alloc_rwx(0x2000), *p = prologue(page), *site;
    switch (v)
    {
    case V_SAME_BLOCK:
        p = emit_add_rip(p, 0, KEY);
        site = p;
        break;
    case V_JMP_BETWEEN:
        p = emit_add_rip(p, 2, KEY);
        p[0] = 0xeb; p[1] = 0x00; p += 2;   /* jmp +0 */
        site = p;
        break;
    case V_OTHER_PAGE:
        site = page + 0x1000;
        p = emit_add_rip(p, (int32_t)(site - (p + 10)), KEY);
        p[0] = 0xe9; put32(p + 1, (uint32_t)(site - (p + 5))); /* jmp rel32 */
        break;
    default:
        abort();
    }
    put32(site, CIPHER);
    memcpy(site + 2, tail, sizeof(tail));  /* bytes 2..3 overlap tail[0..1] already in CIPHER */
    return (stub_fn)page;
}

/* --- SIGSEGV handler: optionally emulates the skipped cpuid (the Wine fix) --- */
static int emulate;
static volatile int faults, emulated;

static void segv(int sig, siginfo_t *si, void *ucv)
{
    ucontext_t *uc = ucv;
    _STRUCT_X86_THREAD_STATE64 *ss = &uc->uc_mcontext->__ss;
    const uint8_t *rip = (const uint8_t *)ss->__rip;
    uint64_t imm;

    faults++;
    memcpy(&imm, rip + 1, 8);
    fprintf(stderr, "    sig=%d trapno=%u err=%#x rip=%p bytes[-1..1]=%02x %02x %02x si_addr=%p imm64=%#llx\n", sig,
            uc->uc_mcontext->__es.__trapno, uc->uc_mcontext->__es.__err,
            (void *)rip, rip[-1], rip[0], rip[1], si->si_addr, (unsigned long long)imm);

    if (emulate && rip[-1] == 0x0f && rip[0] == 0xa2 && (uint64_t)si->si_addr == imm)
    {
        unsigned a, b, c, d;
        __cpuid_count((unsigned)ss->__rax, (unsigned)ss->__rcx, a, b, c, d);
        ss->__rax = a; ss->__rbx = b; ss->__rcx = c; ss->__rdx = d;
        ss->__rip += 1;
        emulated++;
        return;
    }
    fprintf(stderr, "    not emulated -> exiting variant\n");
    _exit(2);
}

static int translated(void)
{
    int v = 0; size_t sz = sizeof(v);
    if (sysctlbyname("sysctl.proc_translated", &v, &sz, NULL, 0) < 0) return 0;
    return v;
}

int main(int argc, char **argv)
{
    struct sigaction sa = { 0 };
    sa.sa_sigaction = segv;
    sa.sa_flags = SA_SIGINFO;
    sigaction(SIGSEGV, &sa, NULL);
    sigaction(SIGBUS, &sa, NULL);

    emulate = argc > 1 && !strcmp(argv[1], "--emulate");
    printf("proc_translated=%d emulate=%d key=%#x\n", translated(), emulate, KEY);
    fflush(stdout);

    for (int v = 0; v < V_COUNT; v++)
    {
        pid_t pid = fork();
        if (pid == 0)
        {
            uint32_t r = build(v)();
            char s[5] = { 0 }; memcpy(s, &r, 4);
            printf("%-52s -> ebx=%#010x (%s) faults=%d emulated=%d : %s\n", variant_name[v], r,
                   r == 0xdeadbeef ? "cpuid NOT executed" : s, faults, emulated,
                   faults ? "STALE TRANSLATION" : "ok");
            fflush(stdout);
            _exit(0);
        }
        int st; waitpid(pid, &st, 0);
        if (!WIFEXITED(st) || WEXITSTATUS(st))
            printf("%-52s -> child died (status %#x) : STALE TRANSLATION, unrecovered\n", variant_name[v], st);
        fflush(stdout);
    }
    return 0;
}
