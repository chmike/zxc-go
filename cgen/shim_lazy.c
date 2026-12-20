// Lazy chain parsers of the C reference (zxc v1.1.0), wrapped behind one
// struct argument so that their machine code can run from Go assembly.
// The parsers themselves are zxc_lz77_lazy_parse_spl_impl, unchanged.
#include "zxc_compress.c"

struct zxcgo_lazy {
    const uint8_t* src;     // 0: the dictionary content, then the block
    uint64_t src_sz;        // 8
    uint64_t dict_sz;       // 16: the block starts there
    uint32_t* hash_table;   // 24: matcher.head, 2^15 entries
    uint8_t* hash_tags;     // 32: matcher.tags, 2^15 entries
    uint16_t* chain_table;  // 40: matcher.chain, 2^16 entries
    uint8_t* literals;      // 48: at least src_sz - dict_sz + 32 bytes
    uint8_t* tokens;        // 56
    uint16_t* offsets;      // 64
    uint8_t* extras;        // 72
    uint32_t epoch_mark;    // 80
    uint32_t min_offset;    // 84
    uint32_t offset_mask;   // 88
    uint32_t seq_c;         // 92: out
    uint64_t lit_c;         // 96: out, the trailing literals included
    uint64_t extras_sz;     // 104: out
    uint16_t max_offset;    // 112: out
    int32_t ret;            // 116: out, ZXC_OK or ZXC_ERROR_OVERFLOW
};

#define ZXCGO_LAZY(name, level)                                                               \
    void name(struct zxcgo_lazy* RESTRICT a) {                                                \
        zxc_cctx_t ctx;                                                                       \
        ctx.dict_size = a->dict_sz;                                                           \
        ctx.hash_table = a->hash_table;                                                       \
        ctx.hash_tags = a->hash_tags;                                                         \
        ctx.chain_table = a->chain_table;                                                     \
        ctx.literals = a->literals;                                                           \
        ctx.buf_tokens = a->tokens;                                                           \
        ctx.buf_offsets = a->offsets;                                                         \
        ctx.buf_extras = a->extras;                                                           \
        ctx.offset_mask = a->offset_mask;                                                     \
        uint32_t seq_c;                                                                       \
        size_t lit_c, extras_sz;                                                              \
        uint16_t max_offset;                                                                  \
        a->ret = zxc_lz77_lazy_parse_spl_impl(&ctx, a->src, a->src_sz, a->epoch_mark,         \
                                              a->min_offset, &seq_c, &lit_c, &extras_sz,      \
                                              &max_offset, level);                            \
        a->seq_c = seq_c;                                                                     \
        a->lit_c = lit_c;                                                                     \
        a->extras_sz = extras_sz;                                                             \
        a->max_offset = max_offset;                                                           \
    }
ZXCGO_LAZY(zxcgo_lazy3, 3)
ZXCGO_LAZY(zxcgo_lazy4, 4)
ZXCGO_LAZY(zxcgo_lazy5, 5)
