// Optimal parser of the C reference (zxc v1.1.0), levels 6 and 7, wrapped
// behind one struct argument so that its machine code can run from Go
// assembly. The parser itself is zxc_lz77_optimal_parse_spl, unchanged,
// without a dictionary snapshot (the Go encoder keeps none): its long
// chains start each block empty but for the dictionary's positions.
#include "zxc_compress.c"
#include "zxc_huffman.c"

// The Huffman builders allocate a workspace only when given no scratch,
// which the parser always gives: these stand for the C library, never
// reached.
void* malloc(size_t n) {
    (void)n;
    return NULL;
}
void free(void* p) { (void)p; }

struct zxcgo_opt {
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
    uint8_t* opt_long;      // 80: ZXC_OPT_LONG_SIZE(offset_bits) bytes
    uint8_t* opt_scratch;   // 88: the DP arrays of a chunk_size block
    uint64_t chunk_size;    // 96
    uint32_t level;         // 104: 6 or 7
    uint32_t epoch_mark;    // 108: the matcher's
    uint32_t offset_mask;   // 112
    uint32_t offset_bits;   // 116
    uint32_t opt_long_epoch;  // 120: in and out
    uint32_t max_epoch;     // 124
    uint32_t seq_c;         // 128: out
    uint32_t _pad;          // 132
    uint64_t lit_c;         // 136: out, the trailing literals included
    uint64_t extras_sz;     // 144: out
    uint16_t max_offset;    // 152: out
    int32_t ret;            // 156: out, ZXC_OK or an error
};

__attribute__((flatten)) void zxcgo_opt(struct zxcgo_opt* RESTRICT a) {
    zxc_cctx_t ctx;
    ctx.compression_level = (int)a->level;
    ctx.encode_speed = 0;
    ctx.offset_mask = a->offset_mask;
    ctx.offset_bits = a->offset_bits;
    ctx.opt_long_bits = ZXC_OPT_LONG_HEAD_BITS(a->offset_bits);
    ctx.hash_table = a->hash_table;
    ctx.hash_tags = a->hash_tags;
    ctx.chain_table = a->chain_table;
    ctx.literals = a->literals;
    ctx.buf_tokens = a->tokens;
    ctx.buf_offsets = a->offsets;
    ctx.buf_extras = a->extras;
    ctx.dict_size = a->dict_sz;
    ctx.dict_snap = NULL;
    ctx.opt_long = a->opt_long;
    ctx.opt_long_epoch = a->opt_long_epoch;
    ctx.max_epoch = a->max_epoch;
    ctx.chunk_size = a->chunk_size;
    ctx.opt_scratch = a->opt_scratch;
    uint32_t seq_c = 0;
    size_t lit_c = 0, extras_sz = 0;
    uint16_t max_offset = 0;
    a->ret = zxc_lz77_optimal_parse_spl(&ctx, a->src, a->src_sz, a->epoch_mark, 1, &seq_c,
                                        &lit_c, &extras_sz, &max_offset);
    a->opt_long_epoch = ctx.opt_long_epoch;
    a->seq_c = seq_c;
    a->lit_c = lit_c;
    a->extras_sz = extras_sz;
    a->max_offset = max_offset;
}
