#ifndef BC5_CELL_CODEC_H
#define BC5_CELL_CODEC_H

#include <stdint.h>
#include <string.h>

/* Private event cells are two numeric words, low first, independent of
   pointer width. Reinterpret the sign bit without an out-of-range signed cast. */
static inline uint32_t bc5_cell_low(int64_t value) {
    return (uint32_t)((uint64_t)value & UINT32_MAX);
}
static inline uint32_t bc5_cell_high(int64_t value) {
    return (uint32_t)((uint64_t)value >> 32);
}
static inline uint64_t bc5_join_words(uint32_t low, uint32_t high) {
    return ((uint64_t)high << 32) | low;
}
static inline int64_t bc5_cell_from_words(uint32_t low, uint32_t high) {
    uint64_t bits = bc5_join_words(low, high);
    int64_t value;
    memcpy(&value, &bits, sizeof value);
    return value;
}
/* Fairy language 21 has no checked u64 arithmetic. Only these raw bit
   operations use modulo arithmetic. Fairy guards divisors and overflow. */
static inline int64_t bc5_bits(uint64_t bits) {
    return bc5_cell_from_words((uint32_t)bits, (uint32_t)(bits >> 32));
}
static inline int64_t bc5_add(int64_t a, int64_t b) { return bc5_bits((uint64_t)a + (uint64_t)b); }
static inline int64_t bc5_sub(int64_t a, int64_t b) { return bc5_bits((uint64_t)a - (uint64_t)b); }
static inline int64_t bc5_mul(int64_t a, int64_t b) { return bc5_bits((uint64_t)a * (uint64_t)b); }
static inline int64_t bc5_div(int64_t a, int64_t b) { return bc5_bits((uint64_t)a / (uint64_t)b); }
static inline int64_t bc5_rem(int64_t a, int64_t b) { return bc5_bits((uint64_t)a % (uint64_t)b); }
static inline int64_t bc5_extend(int64_t x, uint32_t width, uint32_t sign) {
    const uint64_t mask = UINT64_MAX >> (64 - width);
    const uint64_t raw = (uint64_t)x & mask;
    return bc5_bits(sign && raw > mask / 2 ? raw | ~mask : raw);
}
#endif
