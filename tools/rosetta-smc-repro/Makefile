smc_cpuid: smc_cpuid.c
	clang -arch x86_64 -O1 -Wall -o $@ $<

run: smc_cpuid
	./smc_cpuid; ./smc_cpuid --emulate

clean:
	rm -f smc_cpuid
.PHONY: run clean
