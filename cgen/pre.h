// Included before the C sources: a memcpy and a memset that never call out,
// so that the functions compile to leaves. Sizes known at compile time, up
// to 256 bytes, keep the builtins, inlined; other sizes go 16 bytes, then 1,
// at a time.
#include <stddef.h>
#include <stdint.h>
static inline __attribute__((always_inline)) void* zxcgo_copy(void* d, const void* s, size_t n) {
    if (__builtin_constant_p(n) && n <= 256) return __builtin_memcpy(d, s, n);
    uint8_t* o = (uint8_t*)d;
    const uint8_t* i = (const uint8_t*)s;
    for (; n >= 16; n -= 16, o += 16, i += 16) __builtin_memcpy(o, i, 16);
    for (; n > 0; n--) *o++ = *i++;
    return d;
}
static inline __attribute__((always_inline)) void* zxcgo_set(void* d, int c, size_t n) {
    if (__builtin_constant_p(n) && n <= 256) return __builtin_memset(d, c, n);
    uint8_t* o = (uint8_t*)d;
    for (; n >= 16; n -= 16, o += 16) __builtin_memset(o, c, 16);
    for (; n > 0; n--) *o++ = (uint8_t)c;
    return d;
}
#define __builtin_memcpy zxcgo_copy
#define __builtin_memset zxcgo_set

// The calls that clang makes on its own, for large zeroed arrays and copies
// of structures, go to these, which the generator copies with the code.
void* memset(void* d, int c, size_t n) { return zxcgo_set(d, c, n); }
void* memcpy(void* restrict d, const void* restrict s, size_t n) { return zxcgo_copy(d, s, n); }
void* memmove(void* d, const void* s, size_t n) {
    uint8_t* o = (uint8_t*)d;
    const uint8_t* i = (const uint8_t*)s;
    if (o <= i || o >= i + n) return zxcgo_copy(d, s, n);
    while (n > 0) {
        n--;
        o[n] = i[n];
    }
    return d;
}
