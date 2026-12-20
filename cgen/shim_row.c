// Row parsers of the C reference (zxc v1.1.0), levels 4 and 5, wrapped
// behind one struct argument so that their machine code can run from Go
// assembly. The parsers themselves are zxc_lz77_row_parse_spl_impl,
// unchanged.
#include "zxc_compress.c"

struct zxcgo_row {
    const uint8_t* src;     // 0: the block
    uint64_t src_sz;        // 8
    uint8_t* tags;          // 16: matcher.rowTags, 2^16 bytes, cleared here
    uint16_t* rows;         // 24: matcher.rows, 2^16 entries
    uint8_t* literals;      // 32: at least src_sz + 32 bytes
    uint8_t* tokens;        // 40
    uint16_t* offsets;      // 48
    uint8_t* extras;        // 56
    uint32_t min_offset;    // 64
    uint32_t seq_c;         // 68: out
    uint64_t lit_c;         // 72: out, the trailing literals included
    uint64_t extras_sz;     // 80: out
    uint16_t max_offset;    // 88: out
    int32_t ret;            // 92: out, ZXC_OK or ZXC_ERROR_OVERFLOW
};

#define ZXCGO_ROW(name, level)                                                                \
    void name(struct zxcgo_row* RESTRICT a) {                                                 \
        zxc_cctx_t ctx;                                                                       \
        ctx.hash_table = (uint32_t*)(void*)a->tags;                                           \
        ctx.chain_table = a->rows;                                                            \
        ctx.literals = a->literals;                                                           \
        ctx.buf_tokens = a->tokens;                                                           \
        ctx.buf_offsets = a->offsets;                                                         \
        ctx.buf_extras = a->extras;                                                           \
        uint32_t seq_c;                                                                       \
        size_t lit_c, extras_sz;                                                              \
        uint16_t max_offset;                                                                  \
        a->ret = zxc_lz77_row_parse_spl_impl(&ctx, a->src, a->src_sz, a->min_offset, &seq_c,  \
                                             &lit_c, &extras_sz, &max_offset, level, 0);      \
        a->seq_c = seq_c;                                                                     \
        a->lit_c = lit_c;                                                                     \
        a->extras_sz = extras_sz;                                                             \
        a->max_offset = max_offset;                                                           \
    }
ZXCGO_ROW(zxcgo_row4, 4)
ZXCGO_ROW(zxcgo_row5, 5)
