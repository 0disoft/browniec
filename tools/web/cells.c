#include "cell_codec.h"
#include <inttypes.h>
#include <stdio.h>

int main(void) {
    const uint64_t inputs[] = {0, 1ULL<<31, 1ULL<<32, (1ULL<<53)+1, INT64_MAX,
                               1ULL<<63, UINT64_C(0x89abcdef01234567), UINT64_MAX};
    for (size_t i=0; i<sizeof inputs/sizeof *inputs; i++) {
        int64_t x = bc5_bits(inputs[i]);
        uint64_t y = bc5_join_words(bc5_cell_low(x), bc5_cell_high(x));
        if (y != inputs[i]) return 1;
        printf("%" PRIu64 "\n", y);
    }
    return 0;
}
