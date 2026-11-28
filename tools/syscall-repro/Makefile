MINGW ?= ../../build/llvm-mingw/bin/x86_64-w64-mingw32-clang

direct_syscall.exe: direct_syscall.c
	$(MINGW) -O1 -Wall -o $@ $<

clean:
	rm -f direct_syscall.exe
.PHONY: clean
