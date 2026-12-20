// Level 3 dual-hash parser of the C reference (zxc v1.1.0), wrapped behind
// one struct argument so that its machine code can run from Go assembly.
// The parser itself is zxc_lz77_dual_parse_spl_impl, unchanged.
#include "zxc_compress.c"

struct zxcgo_dual {
    const uint8_t* src;     // 0
    uint64_t src_sz;        // 8
    uint32_t* short_t;      // 16: matcher.head, 2^15 entries
    uint32_t* long_t;       // 24: matcher.long, 2^14 entries
    uint8_t* literals;      // 32: at least src_sz + 32 bytes
    uint8_t* tokens;        // 40
    uint16_t* offsets;      // 48
    uint8_t* extras;        // 56
    uint32_t epoch_mark;    // 64
    uint32_t min_offset;    // 68
    uint32_t offset_mask;   // 72
    uint32_t seq_c;         // 76: out
    uint64_t lit_c;         // 80: out, the trailing literals included
    uint64_t extras_sz;     // 88: out
    uint16_t max_offset;    // 96: out
    int32_t ret;            // 100: out, ZXC_OK or ZXC_ERROR_OVERFLOW
};

void zxcgo_dual_parse(struct zxcgo_dual* RESTRICT a) {
    zxc_cctx_t ctx;
    ctx.hash_table = a->short_t;
    ctx.chain_table = (uint16_t*)(void*)a->long_t;
    ctx.literals = a->literals;
    ctx.buf_tokens = a->tokens;
    ctx.buf_offsets = a->offsets;
    ctx.buf_extras = a->extras;
    ctx.offset_mask = a->offset_mask;
    uint32_t seq_c;
    size_t lit_c, extras_sz;
    uint16_t max_offset;
    a->ret = zxc_lz77_dual_parse_spl_impl(&ctx, a->src, a->src_sz, a->epoch_mark, a->min_offset,
                                          ZXC_LZ_DUAL_LAZY_LEN, ZXC_LZ_DUAL_END_PROBE_LEN,
                                          &seq_c, &lit_c, &extras_sz, &max_offset);
    a->seq_c = seq_c;
    a->lit_c = lit_c;
    a->extras_sz = extras_sz;
    a->max_offset = max_offset;
}
