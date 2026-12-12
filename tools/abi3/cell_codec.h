#ifndef BC3_CELL_CODEC_H
#define BC3_CELL_CODEC_H

#include <stdint.h>
#include <string.h>

/* ABI 3 Linux AMD64. Preserve the upper half of the unsigned range
   without an implementation-defined conversion to signed int64_t. */
_Static_assert(UINTPTR_MAX == UINT64_MAX && sizeof(uintptr_t) == sizeof(int64_t),
               "ABI 3 requires 64-bit cells and usize");

static inline int64_t bc3_cell_pack(uintptr_t bits){
    int64_t cell;
    memcpy(&cell,&bits,sizeof cell);
    return cell;
}

static inline uintptr_t bc3_cell_unpack(int64_t cell){
    return (uintptr_t)cell;
}

#endif
