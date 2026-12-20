// Match splitting of the C reference (zxc v1.1.0), wrapped behind one
// struct argument so that its machine code can run from Go assembly. The
// function itself is zxc_spl_match_split_block, unchanged, without the
// size budget (split_budget_pct 0, the default).
#include "zxc_compress.c"

struct zxcgo_split {
    uint8_t* tokens;        // 0: n_seq tokens, room for 2 n_seq
    uint16_t* offsets;      // 8: n_seq offsets, room for 2 n_seq
    uint8_t* extras;        // 16
    uint8_t* side;          // 24: n_seq bytes of scratch
    zxc_spl_match_split_hist_t* hist;  // 32: scratch
    uint64_t extras_sz;     // 40: in and out
    uint32_t n_seq;         // 48: in; out, after the split
    uint32_t gate_max;      // 52: zxc_lz77_params_t::split_max
};

__attribute__((flatten)) void zxcgo_split(struct zxcgo_split* RESTRICT a) {
    size_t extras_sz = a->extras_sz;
    a->n_seq = zxc_spl_match_split_block(a->tokens, a->offsets, a->extras, &extras_sz, a->side,
                                         a->hist, a->n_seq, 0, 1, (uint8_t)a->gate_max, 0);
    a->extras_sz = extras_sz;
}
