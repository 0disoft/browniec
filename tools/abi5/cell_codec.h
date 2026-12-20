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
#endif
