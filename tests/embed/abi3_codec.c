#include "../../tools/abi3/cell_codec.h"
#include <assert.h>
#include <stdio.h>

static void round_trip(uintptr_t bits){
    int64_t cell=bc3_cell_pack(bits);
    int64_t expected=bits<=INT64_MAX?(int64_t)bits:-1-(int64_t)(UINT64_MAX-bits);
    assert(cell==expected);
    assert(bc3_cell_unpack(expected)==bits);
}

int main(void){
    round_trip(0);
    round_trip(UINT64_MAX);
    for(unsigned i=0;i<64;i++){
        uintptr_t bit=UINT64_C(1)<<i;
        round_trip(bit-1);
        round_trip(bit);
        round_trip(bit+1);
        round_trip(~bit);
    }
    puts("PASS unsigned cell representation across all 64 bit boundaries");
}
