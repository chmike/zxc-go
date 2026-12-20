# zxc-go

A native Go encoder and decoder for the [ZXC](https://libzxc.org/)
compressed format, version 9. No cgo. The reference implementation, in C,
is [hellobertrand/zxc](https://github.com/hellobertrand/zxc).

The encoder writes the very same bytes as the reference library v1.1.0,
at every level and with every option. On amd64 and arm64 the hot loops
are in assembly, those of compression levels 3 to 7 being the machine
code of the reference library itself, compiled and copied into Go
assembly by the generator of [`cgen/`](cgen/gen.sh); single-threaded,
compression runs within about 1 % of the C library at levels 3 to 7 and
within 4 % at levels 1 and 2, and decompression within 4 % on an Apple M2
and as fast or faster on an AMD Zen 5 (see [Throughput](#throughput)).
`-tags purego` builds a version in plain, bounds-checked Go.

## Status

The decoder reads every archive the reference `zxc` 1.1 writes: all
levels (1 to 7), with or without checksums, dictionaries, seek tables and
concatenated frames. It passes the 18 valid and 35 invalid vectors of the
reference conformance suite.

The encoder covers the same features: levels 1 to 7, block sizes from
4 KiB to 2 MiB, checksums, dictionaries and seek tables, with the blocks
of a frame compressed in parallel. Its output is byte for byte that of
the reference library v1.1.0, which the tests check against the `zxc`
CLI of that version.

Checksums are written and verified by default (the `zxc` CLI writes them
by default too); `WithChecksums(false)`, `zxcgo -N` or
`unzxc -skip-checksums` turns them off. Archives written without
checksums are never verified. A seekable read verifies the checksums of
the blocks it decodes, never the archive digest.

## Usage

```sh
go get github.com/chmike/zxc-go
```

```go
import "github.com/chmike/zxc-go" // package zxc

archive, err := zxc.Compress(data)                  // level 3, 512 KiB blocks, checksums
archive, err = zxc.Compress(data, zxc.WithLevel(7)) // densest
out, err := zxc.Decompress(archive)

// Appending to a buffer, e.g. to reuse it from one call to the next.
buf, err = zxc.AppendCompress(buf[:0], data)
buf, err = zxc.AppendDecompress(buf[:0], archive)

// With a dictionary, e.g. one made by zxc; the archive then needs it.
zxd, _ := os.ReadFile("dictionary.zxd")
dict, err := zxc.LoadDictionary(zxd)
archive, err = zxc.Compress(data, zxc.WithDictionary(dict))
out, err = zxc.Decompress(archive, zxc.WithDictionary(dict))

// Random access into an archive with a seek table (zxc -S).
archive, err = zxc.Compress(data, zxc.WithSeekable(true))
s, err := zxc.OpenSeekable(archive) // implements io.ReaderAt
p := make([]byte, 4096)
n, err := s.ReadAt(p, 123456789)
```

Options, all optional; an option a function has no use for is ignored,
and when one is given twice the last one counts:

| Option | Default | Effect |
|---|---|---|
| `WithLevel(n)` | `3` | compression level, 1 (fastest) to 7 (densest); a level above 7 is taken as 7, as the reference library does |
| `WithBlockSize(n)` | 512 KiB | block size of compression, a power of 2 from 4 KiB to 2 MiB; any other size fails with `ErrBadBlockSize` |
| `WithChecksums(bool)` | `true` | write the block checksums and the archive digest; verify them on decompression |
| `WithSeekable(bool)` | `false` | append a seek table, which `OpenSeekable` needs |
| `WithDictionary(*Dictionary)` | none | the dictionary to compress with, or the one the archive was compressed with |
| `WithParallel(n)` | `runtime.GOMAXPROCS(0)` | goroutines compressing or decoding the blocks of a frame; 1 = sequential |

The blocks of a frame are independent, so the output and the errors are
the same whatever the number of goroutines: compression gives the same
archive, and a frame that does not decode cleanly in parallel (an error,
a frame with a dictionary) is decoded again sequentially, which reports
the error. `OpenSeekable` takes the same options; `WithParallel` has no
effect there, each `ReadAt` decoding its own blocks, and a `Seekable` is
safe for concurrent reads.

`zxc.ArchiveDictID` tells which dictionary an archive needs;
`zxc.NewRawDictionary` builds one from raw content, as the reference
library API accepts.

Command-line tools:

```sh
go install github.com/chmike/zxc-go/cmd/zxcgo@latest
zxcgo -5 file                   # compress to file.zxc, level 5; removes file unless -k
zxcgo -d file.zxc               # decompress to file
zxcgo -b 5 -1 file              # in-memory compression and decompression throughput
zxcgo -h                        # the other options, those of the zxc CLI

go install github.com/chmike/zxc-go/cmd/unzxc@latest
unzxc archive.zxc output              # decompress
unzxc -dict d.zxd archive.zxc output  # with a dictionary
unzxc -bench 5s archive.zxc           # in-memory throughput, all CPUs
unzxc -bench 5s -T 1 archive.zxc      # the same, single thread
```

`zxcgo` takes the options of the reference `zxc` CLI (`-1` to `-7`, `-d`,
`-b`, `-B`, `-N`, `-C`, `-S`, `-D`, `-T`, `-k`, `-f`, `-c`, `-o`), and its
`-b` output has the same format as `zxc -b`.

## Two builds

- Default build: the fast paths of the PAK and SPL decoders go through
  `unsafe` pointers, without Go's bounds checks (`fast_unsafe.go`), and on
  amd64 and arm64 the PAK and SPL loops, the Huffman sections and the
  rapidhash loop are in assembly, as are the encoder's PAK parser (levels
  1 and 2, the whole parse of a block, the match finder inline) and its
  RLE literal coder. Each of these tests exactly the bounds of its
  accesses before making them; the comments in `fast_unsafe.go`,
  `pakrun_asm.go`, `huffman_asm.go`, `compress_asm.go` and the assembly
  files give the proofs, and the Go entry points check their invariants.
  On amd64 the decoder's assembly needs SSSE3 (and POPCNT for the Huffman
  sections, BMI2 for rapidhash), detected at run time, with a Go
  fallback; the encoder's needs SSE2 only.
- In the same build, the encoder's parsers of levels 3 to 7, its match
  splitting and its Huffman coding run the code of the reference library
  v1.1.0: clang (and gcc for one function on amd64) compiles its functions
  behind small C shims, and `cgen/` copies the machine code into
  `compress_{dual,lazy,rowc,split,optc,huf}_{amd64,arm64}.s`, word for
  word on arm64 and byte for byte on amd64, only pointing the calls
  between the copied functions and the addresses of their constants at
  the copies. The code reads and writes what the C encoder gives it, and
  `compress_c.go` gives it buffers as large. On arm64 it uses ARMv8.0
  instructions only, which the generator checks, and runs on every CPU; on
  amd64 it needs AVX2, BMI1, BMI2, LZCNT and POPCNT, detected at run time,
  else the hand-written assembly of `compress_hand_amd64.go` runs.
- `-tags purego`: ordinary Go only, every access bounds-checked by Go
  (`fast_safe.go`); slower, for platforms or users that want no `unsafe`
  and no assembly.

Everything else (headers, slow paths, error handling, the encoder's
choices made once per block) is shared and checked in both builds. The
tests compare the fast paths and the assembly with reference decoders and
encoders that use only checked code.

## Throughput

Single thread, MB/s of uncompressed data (10^6 bytes), best of 5 s per
figure, measured with `bench/bench.sh`. Compression is measured with
`zxc -b` and `zxcgo -b`, without checksums (their `-b` default);
decompression with `bench/cbench.c`, a driver of the C buffer API, and
`unzxc`.

Inputs:

- corpus: 100 MiB of a tar of the Go source tree, made by the script;
- silesia: `silesia.tar` of the
  [Silesia corpus](https://sun.aei.polsl.pl/~sdeor/index.php?page=silesia),
  211957760 bytes.

Levels 1-2 use PAK blocks, 3-5 SPL blocks, 6 SPL blocks with
Huffman-coded literals, 7 with Huffman-coded literals and tokens.

### Compression

Apple M2, macOS: C v1.1.0, Apple clang 21.0.0, `-O3 -mcpu=native`; Go
go1.27.4 darwin/arm64.

| Level | corpus C | Go | Go / C | purego / C | silesia C | Go | Go / C | purego / C |
|---|---|---|---|---|---|---|---|---|
| 1 | 797.8 | 809.1 | 101.4 % | 63.3 % | 910.8 | 946.8 | 104.0 % | 64.9 % |
| 2 | 605.8 | 636.3 | 105.0 % | 64.5 % | 602.1 | 637.0 | 105.8 % | 64.6 % |
| 3 | 335.2 | 333.0 | 99.4 % | 70.2 % | 333.9 | 331.7 | 99.3 % | 71.4 % |
| 4 | 290.3 | 288.2 | 99.3 % | 54.7 % | 277.4 | 275.4 | 99.3 % | 51.3 % |
| 5 | 194.2 | 195.1 | 100.5 % | 50.6 % | 173.9 | 174.3 | 100.2 % | 48.6 % |
| 6 | 22.7 | 22.8 | 100.1 % | 64.1 % | 20.1 | 20.2 | 100.5 % | 66.8 % |
| 7 | 18.1 | 18.0 | 99.8 % | 67.2 % | 15.6 | 15.7 | 100.5 % | 68.4 % |

AMD Ryzen AI 9 HX PRO 370, Linux: C v1.1.0, gcc 15.2.0,
`-O3 -march=native`; Go go1.27.3 linux/amd64.

| Level | corpus C | Go | Go / C | purego / C | silesia C | Go | Go / C | purego / C |
|---|---|---|---|---|---|---|---|---|
| 1 | 945.2 | 942.5 | 99.7 % | 61.4 % | 1126.9 | 1095.6 | 97.2 % | 60.3 % |
| 2 | 767.8 | 747.7 | 97.4 % | 58.4 % | 774.3 | 744.1 | 96.1 % | 58.0 % |
| 3 | 407.5 | 402.2 | 98.7 % | 65.8 % | 412.6 | 410.4 | 99.5 % | 67.1 % |
| 4 | 336.1 | 339.7 | 101.1 % | 53.7 % | 323.2 | 328.7 | 101.7 % | 50.6 % |
| 5 | 246.5 | 248.3 | 100.8 % | 47.1 % | 220.9 | 221.2 | 100.1 % | 45.3 % |
| 6 | 25.3 | 25.4 | 100.2 % | 70.2 % | 23.2 | 23.1 | 99.7 % | 72.1 % |
| 7 | 20.5 | 20.6 | 100.4 % | 71.6 % | 18.4 | 18.4 | 100.5 % | 73.7 % |

At levels 3 to 7 both run the same code, that of the C library; levels 1
and 2 run the encoder's own PAK parser.

### Decompression

The same machines and builds; the inputs compressed by the reference
`zxc` CLI with its default options (checksums on).

Apple M2, checksums not verified:

| Level | corpus ratio | C | Go | Go / C | purego / C | silesia ratio | C | Go | Go / C | purego / C |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 1.886 | 11471 | 11150 | 97.2 % | 41.5 % | 1.619 | 13441 | 13089 | 97.4 % | 42.2 % |
| 2 | 2.118 | 10408 | 10148 | 97.5 % | 39.2 % | 1.857 | 11332 | 10981 | 96.9 % | 38.8 % |
| 3 | 2.602 | 8668 | 8557 | 98.7 % | 36.0 % | 2.164 | 9653 | 9532 | 98.7 % | 34.0 % |
| 4 | 2.801 | 8182 | 8120 | 99.2 % | 35.9 % | 2.373 | 8712 | 8662 | 99.4 % | 33.3 % |
| 5 | 2.994 | 7944 | 7890 | 99.3 % | 37.6 % | 2.500 | 8052 | 8032 | 99.7 % | 35.1 % |
| 6 | 3.405 | 6202 | 6009 | 96.9 % | 32.6 % | 2.763 | 6779 | 6670 | 98.4 % | 32.8 % |
| 7 | 3.660 | 5326 | 5122 | 96.2 % | 28.1 % | 3.025 | 5131 | 4960 | 96.7 % | 25.7 % |

Apple M2, checksums verified:

| Level | corpus ratio | C | Go | Go / C | purego / C | silesia ratio | C | Go | Go / C | purego / C |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 1.886 | 9281 | 9056 | 97.6 % | 44.9 % | 1.619 | 10573 | 10342 | 97.8 % | 45.9 % |
| 2 | 2.118 | 8562 | 8387 | 98.0 % | 42.5 % | 1.857 | 9172 | 8972 | 97.8 % | 42.3 % |
| 3 | 2.602 | 7362 | 7277 | 98.8 % | 38.8 % | 2.164 | 8054 | 7975 | 99.0 % | 37.1 % |
| 4 | 2.801 | 7011 | 6959 | 99.3 % | 38.5 % | 2.373 | 7379 | 7350 | 99.6 % | 36.2 % |
| 5 | 2.994 | 6814 | 6770 | 99.4 % | 40.2 % | 2.500 | 6895 | 6890 | 99.9 % | 37.8 % |
| 6 | 3.405 | 5492 | 5354 | 97.5 % | 34.6 % | 2.763 | 5965 | 5879 | 98.6 % | 35.0 % |
| 7 | 3.660 | 4799 | 4629 | 96.4 % | 29.8 % | 3.025 | 4644 | 4496 | 96.8 % | 27.1 % |

AMD Ryzen AI 9 HX PRO 370, checksums not verified:

| Level | corpus ratio | C | Go | Go / C | purego / C | silesia ratio | C | Go | Go / C | purego / C |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 1.886 | 11448 | 11957 | 104.4 % | 44.0 % | 1.619 | 12428 | 12931 | 104.0 % | 46.2 % |
| 2 | 2.118 | 10958 | 11353 | 103.6 % | 40.5 % | 1.857 | 11598 | 12107 | 104.4 % | 40.4 % |
| 3 | 2.602 | 7895 | 8586 | 108.7 % | 44.3 % | 2.164 | 8538 | 9340 | 109.4 % | 42.6 % |
| 4 | 2.801 | 7446 | 8242 | 110.7 % | 44.0 % | 2.373 | 7684 | 8555 | 111.3 % | 42.4 % |
| 5 | 2.994 | 7223 | 7833 | 108.4 % | 45.7 % | 2.500 | 7305 | 7886 | 108.0 % | 43.0 % |
| 6 | 3.405 | 5741 | 5887 | 102.5 % | 38.3 % | 2.763 | 6205 | 6551 | 105.6 % | 39.1 % |
| 7 | 3.660 | 5049 | 5104 | 101.1 % | 31.9 % | 3.025 | 4895 | 4880 | 99.7 % | 28.6 % |

AMD Ryzen AI 9 HX PRO 370, checksums verified:

| Level | corpus ratio | C | Go | Go / C | purego / C | silesia ratio | C | Go | Go / C | purego / C |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 1.886 | 9262 | 9775 | 105.5 % | 48.2 % | 1.619 | 10071 | 10348 | 102.8 % | 50.4 % |
| 2 | 2.118 | 9021 | 9290 | 103.0 % | 43.9 % | 1.857 | 9483 | 9764 | 103.0 % | 44.6 % |
| 3 | 2.602 | 6804 | 7401 | 108.8 % | 47.4 % | 2.164 | 7288 | 7860 | 107.8 % | 45.6 % |
| 4 | 2.801 | 6531 | 7116 | 109.0 % | 46.5 % | 2.373 | 6666 | 7357 | 110.4 % | 45.1 % |
| 5 | 2.994 | 6365 | 6894 | 108.3 % | 48.4 % | 2.500 | 6318 | 6757 | 106.9 % | 46.1 % |
| 6 | 3.405 | 5169 | 5361 | 103.7 % | 40.1 % | 2.763 | 5545 | 5801 | 104.6 % | 41.2 % |
| 7 | 3.660 | 4677 | 4648 | 99.4 % | 32.8 % | 3.025 | 4478 | 4471 | 99.8 % | 30.7 % |

The figures vary by about 1 % from run to run.

### Running the benchmark

`bench/bench.sh` measures the C library, the default Go build and the
`purego` build: decompression with and without checksum verification,
and compression. It needs Go, a C compiler, CMake and the reference
sources:

```sh
git clone https://github.com/hellobertrand/zxc ../zxc
cmake -S ../zxc -B ../zxc/build -DCMAKE_BUILD_TYPE=Release
cmake --build ../zxc/build -j
bench/bench.sh ../zxc                  # or: bench/bench.sh ZXC_DIR ZXC_BUILD_DIR
bench/bench.sh -m c ../zxc             # compression only (-m d: decompression only)
bench/bench.sh -i silesia.tar ../zxc   # another input than the corpus
```

It makes the corpus once (`zxcbench/corpus.bin`, the first 100 MiB of a
tar of the Go source tree of the toolchain in use), compresses it at
every level with the `zxc` CLI of the build directory, builds
`bench/cbench.c`, `unzxc` and `zxcgo`, then prints and saves a Markdown
report. The archives are kept per version of the C library and per input,
so that several versions can be measured on the same input.
`bench/bench.sh -h` lists the options.

## Tests

Copy `tests/conformance/v9` of the reference repository to `testdata/v9`,
or set `ZXC_CONFORMANCE_DIR`. The tests that compare the encoder's output
with the reference library need the `zxc` CLI of v1.1.0: put it at
`zxcbench/bin/zxc-v1.1.0-$GOARCH` (`$GOARCH` being `amd64` or `arm64`),
or set `ZXC_CLI` to it; without it they are skipped. Then:

```sh
go test ./...
go test -tags purego ./...
go test -fuzz FuzzDecompress -fuzztime 60s  # whole archives
go test -fuzz FuzzBlock -fuzztime 60s       # PAK/SPL block decoders
go test -fuzz FuzzPAK -fuzztime 60s         # PAK assembly vs reference
go test -fuzz FuzzSPL -fuzztime 60s         # SPL assembly vs reference
go test -fuzz FuzzHuffman -fuzztime 60s     # PivCo decoder vs reference walk
go test -fuzz FuzzParallel -fuzztime 60s    # parallel vs sequential decode
go test -fuzz FuzzSeekable -fuzztime 60s    # random access
go test -fuzz FuzzRapidLoop -fuzztime 60s   # rapidhash assembly vs Go
go test -fuzz FuzzCompress -fuzztime 60s    # compression round trip
go test -fuzz FuzzEncAsm -fuzztime 60s      # encoder assembly and C code vs Go
ZXC_BENCH_FILE=archive.zxc go test -bench Decompress
```

Besides the conformance vectors, the Huffman tests run on random code
trees through a small PivCo encoder written from the specification, and
the Huffman and encoder assembly also runs against guard pages, which
fault on any read or write past the bounds the proofs allow.

`cgen/gen.sh ZXC_DIR`, run from the root with a checkout of the reference
library at v1.1.0, regenerates the assembly of its code; with the tools
its comment names (clang 18, gcc 13, LLVM 18) it gives the committed
files byte for byte, and with others files that are valid if the tests
pass on both architectures.

## Source layout

| File | Content |
|---|---|
| `format.go` | constants, errors |
| `header.go` | file and block headers, footer, header checksums |
| `options.go` | `Option` and the `With...` functions |
| `decode.go` | `Decompress`, `AppendDecompress`, frame walk, block dispatch |
| `parallel.go` | blocks of a frame decoded by several goroutines |
| `lz.go` | PAK and SPL blocks, RLE literals |
| `fast_unsafe.go`, `fast_safe.go` | fast paths of the PAK/SPL loops: default, `-tags purego` |
| `pakrun_asm.go`, `pak_amd64.s`, `pak_arm64.s` | PAK loop in assembly |
| `spl_amd64.s`, `spl_arm64.s` | SPL loop in assembly |
| `pakrun_amd64.go`, `pakrun_arm64.go`, `pakrun_unsafe.go` | CPU feature tests; Go loop on other platforms |
| `huffman.go` | PivCo-Huffman sections |
| `huffman_asm.go`, `huffman_amd64.s`, `huffman_arm64.s` | Huffman section decoder and kernels in assembly |
| `huffman_dec_amd64.go`, `huffman_dec_arm64.go`, `huffman_noasm.go` | their feature tests and fallbacks |
| `rapidhash.go` | block checksums (rapidhash v3) |
| `rapidhash_amd64.s`, `rapidhash_arm64.s`, `rapidhash_*.go` | rapidhash main loop in assembly, Go fallback |
| `compress.go` | `Compress`, `AppendCompress`, frame, blocks, parallel compression |
| `compress_match.go` | match finder: hash tables, chains, level parameters |
| `compress_pak.go` | PAK blocks (levels 1-2) |
| `compress_spl.go` | SPL blocks (levels 3-7): lazy parser, match splitting, RLE and Huffman choices |
| `compress_opt.go` | optimal parser (levels 6-7) |
| `compress_huf.go` | Huffman code lengths and PivCo tables of the encoder |
| `compress_asm.go`, `compress_amd64.s`, `compress_arm64.s` | encoder PAK parser and RLE coder in assembly |
| `compress_c.go`, `compress_c_amd64.go`, `compress_c_arm64.go` | the code of the reference library: its arguments, buffers and CPU test |
| `compress_{dual,lazy,rowc,split,optc,huf}_*.s` | that code, generated by `cgen/` |
| `compress_hand_amd64.go`, `compress_row_amd64.s`, `compress_opt_amd64.s`, `compress_row_amd64.go`, `compress_opt_amd64.go` | hand-written amd64 parsers, for CPUs without AVX2 |
| `compress_noasm.go`, `compress_*_noasm.go` | the fallbacks: the Go code runs |
| `cgen/` | generator of the assembly of the reference library's code |
| `copy.go`, `varint.go` | helpers |
| `dict.go` | dictionaries |
| `seek.go` | `Seekable`, random access |
| `cmd/zxcgo` | command-line tool: compression, decompression, benchmark |
| `cmd/unzxc` | command-line tool: decompression |
| `bench/` | benchmark script and C driver |

## License

BSD 3-Clause, as the reference library; see [LICENSE](LICENSE). The
generated `compress_{dual,lazy,rowc,split,optc,huf}_*.s` hold machine
code compiled from the reference library (BSD 3-Clause, Copyright (c)
2025 Bertrand Lebonnois and contributors).
`rapidhash.go` and the rapidhash assembly are a port of
[rapidhash](https://github.com/Nicoshev/rapidhash) by Nicolas De Carli
(MIT license). The ZXC format and its reference implementation are by
Bertrand Lebonnois and contributors.
