MINGW ?= ../../build/llvm-mingw/bin/x86_64-w64-mingw32-clang

steamwebhelper.exe: wrapper.c
	$(MINGW) -O2 -Wall -municode -mwindows -o $@ $<

clean:
	rm -f steamwebhelper.exe
.PHONY: clean
