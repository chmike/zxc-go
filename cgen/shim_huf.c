// Huffman coding of the C reference (zxc v1.1.0): code lengths, their
// nudge and the PivCo section writer, wrapped behind one struct argument
// each so that their machine code can run from Go assembly. The functions
// themselves are those of zxc_huffman.c, unchanged.
#include "zxc_internal.h"
#include "zxc_huffman.c"

// The builders allocate a workspace only when given none, and these calls
// always give one: these stand for the C library, never reached.
void* malloc(size_t n) {
    (void)n;
    return NULL;
}
void free(void* p) { (void)p; }

struct zxcgo_huf {
    const uint32_t* freq;   // 0: 256 counts
    uint8_t* code_len;      // 8: 256 lengths, in or out
    void* scratch;          // 16: ZXC_HUF_NUDGE_SCRATCH_SIZE bytes
    uint64_t scratch_cap;   // 24
    const uint8_t* syms;    // 32: the section's symbols (PivCo)
    uint64_t n_syms;        // 40
    uint8_t* dst;           // 48: where the section goes (PivCo)
    uint64_t dst_cap;       // 56
    int32_t max_len;        // 64: the length cap (lengths, nudge)
    int32_t header;         // 68: 1 to write the 128-byte length table (PivCo)
    int64_t ret;            // 72: out, the C return value
};

__attribute__((flatten)) void zxcgo_huf_build(struct zxcgo_huf* RESTRICT a) {
    a->ret = zxc_huf_build_code_lengths(a->freq, a->code_len, a->scratch, a->max_len);
}

__attribute__((flatten)) void zxcgo_huf_nudge(struct zxcgo_huf* RESTRICT a) {
    a->ret = zxc_huf_nudge_code_lengths(a->freq, a->code_len, a->scratch, a->scratch_cap,
                                        a->max_len);
}

__attribute__((flatten)) void zxcgo_pivco(struct zxcgo_huf* RESTRICT a) {
    zxc_pivco_tree_t t;
    uint32_t codes[ZXC_HUF_NUM_SYMBOLS];
    if (zxc_pivco_tree_build(a->code_len, &t) != 0) {
        a->ret = ZXC_ERROR_CORRUPT_DATA;
        return;
    }
    zxc_pivco_codes(&t, codes);
    a->ret = zxc_pivco_encode_core(a->syms, a->n_syms, a->freq, a->code_len, &t, codes, a->dst,
                                   a->dst_cap, a->header);
}
