#!/bin/sh
# gen.sh: regenerates the assembly files that hold the code of the C
# reference (compress_{dual,lazy,rowc,split,optc,huf}_{arm64,amd64}.s).
#
#   cgen/gen.sh ZXC_DIR
#
# ZXC_DIR is a checkout of github.com/hellobertrand/zxc at the version the
# encoder follows (v1.1.0). Run from the root of zxc-go; the files are
# written there. The shims (shim_*.c) wrap the C functions behind one
# struct argument each; pre.h gives them a memcpy, memset and memmove that
# never call out. gen_c_arm64.py and gen_c_amd64.py copy the compiled code
# into Go assembly; their headers say how.
#
# Tools: clang 18 (both targets), gcc 13 (the amd64 dual-hash parser, which
# it compiles into fewer instructions than clang), llvm-objdump-18,
# llvm-mc-18, readelf, python3, and the arm64 C headers of Debian/Ubuntu
# (libc6-dev-arm64-cross, in /usr/aarch64-linux-gnu). Other versions give
# other bytes, valid if the tests pass, but not these files: TestCompress-
# MatchesC and the others must pass, on both architectures, after any
# regeneration. CLANG, GCC, LLVM_OBJDUMP, LLVM_MC and READELF override the
# tool names, ARM64_SYSROOT the sysroot.
set -e

[ $# -eq 1 ] || { echo "usage: cgen/gen.sh ZXC_DIR" >&2; exit 2; }
zxc=$(cd "$1" && pwd)
cgen=$(cd "$(dirname "$0")" && pwd)
out=$(pwd)
CLANG=${CLANG:-clang}
GCC=${GCC:-gcc}
ARM64_SYSROOT=${ARM64_SYSROOT:-/usr/aarch64-linux-gnu}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

common="-O3 -DNDEBUG -std=c17 -DZXC_STATIC_DEFINE -D_FILE_OFFSET_BITS=64
	-D_POSIX_C_SOURCE=200809L -D_XOPEN_SOURCE=700
	-I$zxc/include -I$zxc/src/lib -I$zxc/src/lib/vendors
	-fomit-frame-pointer -fno-builtin-memcpy -fno-builtin-memmove -fno-builtin-memset
	-ffunction-sections -fno-asynchronous-unwind-tables -include $cgen/pre.h"
# arm64: tuned for the Apple M2, ARMv8.0 instructions only (checked); x18
# (the platform register) and x28 (Go's g) left alone.
arm64="--target=aarch64-linux-gnu --sysroot=$ARM64_SYSROOT -mcpu=apple-m2
	-ffixed-x18 -ffixed-x28"
# amd64: the flags of the _avx2 variant of the C library, position
# independent, no red zone (Go's stack below SP is not ours) and no jump
# tables (absolute addresses).
amd64="-mavx2 -mbmi -mbmi2 -mlzcnt -mno-red-zone -fPIC -fvisibility=hidden
	-fno-jump-tables -fcf-protection=none"
amd64_clang="--target=x86_64-linux-gnu $amd64"
amd64_gcc="$amd64 -U_FORTIFY_SOURCE -D_FORTIFY_SOURCE=0 -fno-stack-protector
	-fno-tree-loop-distribute-patterns"

for s in dual lazy row split opt huf; do
	$CLANG $common $arm64 -c "$cgen/shim_$s.c" -o "$tmp/${s}_arm64.o"
	$CLANG $common $amd64_clang -c "$cgen/shim_$s.c" -o "$tmp/${s}_amd64.o"
done
$GCC $common $amd64_gcc -c "$cgen/shim_dual.c" -o "$tmp/dual_amd64.o"

# gen OUT NAME ARCH TYPE SYMBOL:GONAME...: one file of one or more functions.
gen() {
	file=$1 name=$2 arch=$3 typ=$4
	shift 4
	first=1
	for sg in "$@"; do
		if [ $first = 1 ]; then
			python3 "$cgen/gen_c_$arch.py" "$tmp/${name}_$arch.o" "${sg%%:*}" "${sg##*:}" a "$typ" \
				"$(cat "$cgen/hdr/${name}_$arch.txt")"
			first=0
		else
			echo
			python3 "$cgen/gen_c_$arch.py" "$tmp/${name}_$arch.o" "${sg%%:*}" "${sg##*:}" a "$typ" "" |
				sed '1,2d'
		fi
	done >"$tmp/out.s"
	mv "$tmp/out.s" "$out/$file"
	echo "wrote $file"
}

for arch in arm64 amd64; do
	gen compress_dual_$arch.s dual $arch dualC zxcgo_dual_parse:dualParseC
	gen compress_lazy_$arch.s lazy $arch lazyC zxcgo_lazy3:lazyParse3C zxcgo_lazy4:lazyParse4C zxcgo_lazy5:lazyParse5C
	gen compress_rowc_$arch.s row $arch rowC zxcgo_row4:rowParse4C zxcgo_row5:rowParse5C
	gen compress_split_$arch.s split $arch splitC zxcgo_split:splitCode
	gen compress_optc_$arch.s opt $arch optC zxcgo_opt:optParseC
	gen compress_huf_$arch.s huf $arch hufC zxcgo_huf_build:hufBuildC zxcgo_huf_nudge:hufNudgeC zxcgo_pivco:pivcoC
done
