/* Fixed-width codecs only. The Fairy VM owns bounds, dispatch, tails,
   accumulation, fuel and cancellation. No vector type crosses the ABI. */
#include <immintrin.h>
#include <stdint.h>

uint32_t bc5_width(void) {
    return __builtin_cpu_supports("avx2") ? 32 : 16;
}

#define DEFINE_LANE(N, V, FN, LOAD, SAD, EQ, MASK, SPLAT, WORD, AND, ZERO, SHIFT, OR, RIGHT) \
int64_t FN(const uint8_t *data, uintptr_t pos, uintptr_t mode, uintptr_t arg) { \
    V x = LOAD((const V *)(data + pos)); \
    /* One biased i32le per eight-byte record. Shift within each \
       record so offsets 0..4 never read across a lane boundary. */ \
    if (__builtin_expect(mode == 9, 1)) { \
        V shifted=RIGHT(x,_mm_cvtsi32_si128((int)(8*arg))); \
        uint64_t records[N/8]; \
        memcpy(records,&shifted,N); \
        uint64_t total=0; \
        for (unsigned i=0;i<N/8;i++) total+=((uint32_t)records[i]^0x80000000u); \
        return total; \
    } \
    if (mode == 1 || mode == 2) { \
        uint8_t bytes[N]; \
        memcpy(bytes, &x, N); \
        /* Fold across 128-bit lanes, then horizontally within each lane. */ \
        __m128i a = _mm_loadu_si128((const __m128i *)bytes); \
        if (N == 32) { \
            __m128i b = _mm_loadu_si128((const __m128i *)(bytes+16)); \
            a = mode == 1 ? _mm_min_epu8(a,b) : _mm_max_epu8(a,b); \
        } \
        if (mode == 1) { \
            a = _mm_min_epu8(a,_mm_srli_si128(a,8)); \
            a = _mm_min_epu8(a,_mm_srli_si128(a,4)); \
            a = _mm_min_epu8(a,_mm_srli_si128(a,2)); \
            a = _mm_min_epu8(a,_mm_srli_si128(a,1)); \
        } else { \
            a = _mm_max_epu8(a,_mm_srli_si128(a,8)); \
            a = _mm_max_epu8(a,_mm_srli_si128(a,4)); \
            a = _mm_max_epu8(a,_mm_srli_si128(a,2)); \
            a = _mm_max_epu8(a,_mm_srli_si128(a,1)); \
        } \
        return (uint8_t)_mm_cvtsi128_si32(a); \
    } \
    if (mode == 7) return __builtin_popcount((uint32_t)MASK(EQ(x,SPLAT((char)arg)))); \
    if (mode == 3 || mode == 4) { \
        V y = mode == 3 ? SPLAT((char)arg) : LOAD((const V *)(data+arg)); \
        return (uint32_t)MASK(EQ(x,y)); \
    } \
    /* Dense fields. Flip the sign bit to make the lane unsigned. \
       Fairy subtracts the bias and handles the tail. */ \
    if (mode == 8) { \
        unsigned width=arg&7, big=arg&16; \
        uint32_t mask=width==1?0xffffffffu:width==2?0x00ff00ffu:0xffu; \
        if (arg&8) x ^= WORD((int)((mask & 0x80808080u) << (big?0:8*(width-1)))); \
        uint64_t total=0; \
        for (unsigned j=0;j<width;j++) { \
            V column=SAD(AND(x,WORD((int)(mask<<(8*j)))),ZERO()); \
            uint64_t parts[N/8]; \
            memcpy(parts,&column,N); \
            for (unsigned k=0;k<N/8;k++) total+=parts[k]<<(8*(big?width-1-j:j)); \
        } \
        return total; \
    } \
    V sums; \
    if (mode == 5 || mode == 6) { \
        /* Each byte column totals at most 16 * 255, so the final \
           horizontal add cannot carry between the two 16-bit sums. */ \
        uint32_t mask = (mode == 5 ? 0x00ff00ffu : 0xffu) << (8*arg); \
        V first = SAD(AND(x,WORD((int)mask)),ZERO()); \
        V second = SAD(AND(x,WORD((int)(mask<<8))),ZERO()); \
        sums = OR(first,SHIFT(second,16)); \
    } else { \
        sums = SAD(x,ZERO()); \
    } \
    uint64_t parts[N/8]; \
    memcpy(parts,&sums,N); \
    uint64_t total=0; \
    for (unsigned i=0;i<N/8;i++) total+=parts[i]; \
    return total; \
}
DEFINE_LANE(16,__m128i,bc5_lane16,_mm_loadu_si128,_mm_sad_epu8,
            _mm_cmpeq_epi8,_mm_movemask_epi8,_mm_set1_epi8,
            _mm_set1_epi32,_mm_and_si128,_mm_setzero_si128,
            _mm_slli_epi64,_mm_or_si128,_mm_srl_epi64)
__attribute__((target("avx2")))
DEFINE_LANE(32,__m256i,bc5_lane32,_mm256_loadu_si256,_mm256_sad_epu8,
            _mm256_cmpeq_epi8,_mm256_movemask_epi8,_mm256_set1_epi8,
            _mm256_set1_epi32,_mm256_and_si256,_mm256_setzero_si256,
            _mm256_slli_epi64,_mm256_or_si256,_mm256_srl_epi64)
