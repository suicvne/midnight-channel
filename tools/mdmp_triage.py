#!/usr/bin/env python3
"""Minimal Windows minidump triage (no dependencies).

Prints the exception record, register context, a heuristic stack scan with
module+offset (and PE section for the game executable), and instruction
bytes around the faulting RIP when present in the dump.

usage: mdmp_triage.py <file.dmp> [--exe P4G.exe] [--scan 0x2000]
"""
import argparse
import struct
import sys

EXC = {0xC0000005: "ACCESS_VIOLATION", 0xC000001D: "ILLEGAL_INSTRUCTION", 0x80000003: "BREAKPOINT",
       0xC0000096: "PRIV_INSTRUCTION", 0x80000100: "WINE_STUB", 0xC0000409: "STACK_BUFFER_OVERRUN",
       0xE06D7363: "C++ EXCEPTION", 0x80000004: "SINGLE_STEP"}
REGS = ["rax", "rcx", "rdx", "rbx", "rsp", "rbp", "rsi", "rdi",
        "r8", "r9", "r10", "r11", "r12", "r13", "r14", "r15", "rip"]


def pe_sections(path):
    with open(path, "rb") as fh:
        b = fh.read(0x2000)
    pe = struct.unpack_from("<I", b, 0x3C)[0]
    ns, = struct.unpack_from("<H", b, pe + 6)
    oh, = struct.unpack_from("<H", b, pe + 20)
    out = []
    for i in range(ns):
        o = pe + 24 + oh + 40 * i
        name = b[o:o + 8].rstrip(b"\0").decode(errors="replace")
        vs, va = struct.unpack_from("<II", b, o + 8)
        out.append((va, va + vs, name))
    return out


class Dump:
    def __init__(self, path):
        self.f = open(path, "rb").read()
        sig, _, n, rva = struct.unpack_from("<IIII", self.f, 0)
        if sig != 0x504D444D:
            sys.exit("not a minidump")
        self.ts, = struct.unpack_from("<I", self.f, 20)
        self.streams = {}
        for i in range(n):
            t, sz, r = struct.unpack_from("<III", self.f, rva + 12 * i)
            self.streams[t] = (sz, r)
        self.modules = self._modules()
        self.mem = self._memlist()

    def _str(self, r):
        n, = struct.unpack_from("<I", self.f, r)
        return self.f[r + 4:r + 4 + n].decode("utf-16le")

    def _modules(self):
        if 4 not in self.streams:
            return []
        _, r = self.streams[4]
        cnt, = struct.unpack_from("<I", self.f, r)
        mods = []
        for i in range(cnt):
            o = r + 4 + i * 108
            base, size = struct.unpack_from("<QI", self.f, o)
            name = self._str(struct.unpack_from("<I", self.f, o + 20)[0])
            mods.append((base, size, name))
        return mods

    def _memlist(self):
        mem = []
        if 5 in self.streams:
            _, r = self.streams[5]
            cnt, = struct.unpack_from("<I", self.f, r)
            for i in range(cnt):
                st, dsz, drva = struct.unpack_from("<QII", self.f, r + 4 + 16 * i)
                mem.append((st, dsz, drva))
        return mem

    def read(self, addr, n):
        for st, dsz, drva in self.mem:
            if st <= addr and addr + n <= st + dsz:
                return self.f[drva + addr - st:drva + addr - st + n]
        return None

    def module_of(self, addr):
        for base, size, name in self.modules:
            if base <= addr < base + size:
                return base, name
        return None, None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("dump")
    ap.add_argument("--exe", help="path to the game exe for PE section attribution")
    ap.add_argument("--scan", type=lambda s: int(s, 0), default=0x2000)
    a = ap.parse_args()

    d = Dump(a.dump)
    secs = pe_sections(a.exe) if a.exe else []
    exe_name = a.exe.replace("\\", "/").rsplit("/", 1)[-1].lower() if a.exe else None

    def sym(addr):
        base, name = d.module_of(addr)
        if base is None:
            return "?"
        short = name.split("\\")[-1]
        s = f"{short}+{addr - base:#x}"
        if exe_name and short.lower() == exe_name:
            rva = addr - base
            for lo, hi, sn in secs:
                if lo <= rva < hi:
                    s += f" [{sn}]"
        return s

    if 15 in d.streams:
        _, r = d.streams[15]
        flags, pid, ctime = struct.unpack_from("<III", d.f, r + 4)
        print(f"pid {pid}, uptime at dump {d.ts - ctime}s")
    if 6 not in d.streams:
        print("no exception stream")
        return
    _, r = d.streams[6]
    tid, = struct.unpack_from("<I", d.f, r)
    code, flags, _, addr, np_ = struct.unpack_from("<IIQQI", d.f, r + 8)
    params = struct.unpack_from("<15Q", d.f, r + 40)[:np_]
    print(f"thread {tid}: {code:#010x} {EXC.get(code, '')} at {addr:#x} ({sym(addr)})")
    if code == 0xC0000005 and len(params) >= 2:
        kind = {0: "read", 1: "write", 8: "execute"}.get(params[0], params[0])
        print(f"  {kind} of {params[1]:#x}")
    csz, crva = struct.unpack_from("<II", d.f, r + 8 + 152)
    regs = struct.unpack_from("<17Q", d.f, crva + 0x78)
    for i in range(0, 17, 4):
        print("  " + "  ".join(f"{n}={v:#018x}" for n, v in zip(REGS[i:i + 4], regs[i:i + 4])))
    rip, rsp = regs[16], regs[4]
    code_bytes = d.read(rip - 16, 32)
    if code_bytes:
        print(f"  bytes @rip-16: {code_bytes[:16].hex(' ')} | {code_bytes[16:].hex(' ')}")

    print("stack scan (candidate return addresses):")
    for off in range(0, a.scan, 8):
        b = d.read(rsp + off, 8)
        if not b:
            break
        v, = struct.unpack("<Q", b)
        if d.module_of(v)[0] is not None:
            print(f"  [rsp+{off:#06x}] {v:#x} {sym(v)}")

    print("modules:")
    for base, size, name in d.modules:
        print(f"  {base:#014x} {size:#10x} {name}")


if __name__ == "__main__":
    main()
