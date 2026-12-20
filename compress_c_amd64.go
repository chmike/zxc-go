//go:build !purego

package zxc

// haveC reports whether the CPU runs the C code, compiled with the flags of
// the _avx2 variant of the C library: AVX2 (CPUID leaf 7 EBX bit 5) with
// the YMM state enabled by the OS (leaf 1 ECX bits 27 and 28, XCR0 bits 1
// and 2), BMI1 and BMI2 (leaf 7 EBX bits 3 and 8), LZCNT (leaf 0x80000001
// ECX bit 5) and POPCNT (leaf 1 ECX bit 23). Every x86-64 CPU since about
// 2013 (Intel Haswell, AMD Excavator) has them.
var haveC = func() bool {
	if maxLeaf, _, _, _ := cpuid(0, 0); maxLeaf < 7 {
		return false
	}
	_, _, c1, _ := cpuid(1, 0)
	if c1&(1<<23) == 0 || c1&(1<<27) == 0 || c1&(1<<28) == 0 || xgetbv0()&6 != 6 {
		return false
	}
	_, b7, _, _ := cpuid(7, 0)
	if b7&(1<<3) == 0 || b7&(1<<5) == 0 || b7&(1<<8) == 0 {
		return false
	}
	if maxExt, _, _, _ := cpuid(0x80000000, 0); maxExt < 0x80000001 {
		return false
	}
	_, _, ce, _ := cpuid(0x80000001, 0)
	return ce&(1<<5) != 0
}()

// xgetbv0 returns the low half of XCR0, the state components the OS saves.
// It requires CPUID leaf 1 ECX bit 27 (OSXSAVE).
func xgetbv0() uint32
