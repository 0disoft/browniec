#include <stdint.h>
int64_t bc6_read_length(int64_t bits, int64_t width, int64_t order, int64_t unit, int64_t included) {
    uint64_t cell=(uint64_t)bits, n=0;
    if(width<1 || width>8) return -1;
    for(int64_t i=0;i<width;i++) {
        uint64_t at=order==1 ? width-1-i : i;
        n=(n<<8)|((cell>>(8*at))&255);
    }
    // A valid body is at most 1 MiB plus an optional eight-byte header.
    // Restrict before multiplication so even UINT64_MAX cannot wrap.
    if(unit<1 || unit>1048576 || n>1048584 || included<0 || included>8) return -1;
    return (int64_t)n*unit-included;
}
