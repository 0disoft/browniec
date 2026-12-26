/* Same bounded packet cursor as the native host. The closed transition
   table is evaluated from the locked Fairy selector during packaging. */
#include "brownie_v6.h"
#include "access_transitions.h"
#define BC5_INPUT_MAX 1048576
#define memcpy __builtin_memcpy
#define memset __builtin_memset
#define memcmp __builtin_memcmp
struct bc6_session {
    uint64_t used,bytes,filled,width;
    const struct { const struct { bc6_frame frame; } *image; } *plan;
};
#include "frame.inc"
#include "packet.inc"

int64_t fairy_bc6_advance(int64_t field,int64_t value,int64_t version,int64_t kind,
                          int64_t more,int64_t items,int64_t limit) {
    if (field==KIND) kind=0; /* value is the kind itself */
    if (field<1 || field>9 || (uint64_t)value>255 || (uint64_t)version>2 ||
        (uint64_t)kind>2 || (uint64_t)more>1 || items!=3 || limit!=6) return 101;
    return transitions[((((field-1)*256+value)*3+version)*3+kind)*2+more];
}
static uint8_t input[32];
static uint64_t event[6];
uint8_t *staging(void) { return input; }
uint64_t *parse(unsigned n) {
    if (n>sizeof input) return NULL;
    bc6_session s={0};
    bc6_event e={.field_index=BC6_UNKNOWN};
    uint8_t buf[PACKET_V42_BYTES]={0};
    const uint8_t *projection=NULL;
    const bc6_packet limits={2,3,6,14};
    event[0]=read_packet(&s,&limits,1,buf,input,n,1,&e,&projection);
    event[1]=e.error;
    event[2]=e.field_index;
    event[3]=e.absolute_offset;
    event[4]=e.consumed;
    event[5]=s.used;
    input[0]=projection?projection[PROJ_HAS_SEQUENCE]:0;
    return event;
}
