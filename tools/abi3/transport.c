#define main bc3_unused_driver
#include "generated.c"
#undef main
#include "bindings.h"
#include "clock.inc"
#include "brownie_v3.h"
typedef __typeof__(V1()) image;
typedef __typeof__(V3((const image *)0,0,0,0)) event;
_Static_assert(sizeof(((image *)0)->f_2)==64,"digest width");
_Static_assert(sizeof(event)==32 && offsetof(event,f_3)==24,"event layout");
static bc3_event convert(event e){
    return (bc3_event){e.f_0,e.f_1,e.f_2,e.f_3,0};
}
size_t bc3_image_size(void){return sizeof(image);}
bc3_event bc3_build(void *storage,const uint8_t *data,size_t n,uint32_t tag,char digest[64]){
    image *p=storage;
    *p=V1();
    event e=V2(p,data,n,tag,bc_runtime_engine_monotonic_ticks()+20000000);
    if(!e.f_3) memcpy(digest,&p->f_2,64);
    return convert(e);
}
bc3_event bc3_execute(const void *p,int64_t value,uint64_t fuel,uint64_t deadline){
    return convert(V3(p,value,fuel,deadline));
}
