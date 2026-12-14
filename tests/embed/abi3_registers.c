/* Link alongside abi3_compact.c. Feed different old register contents
   to every single, bulk and reference call in the same fixture suite. */
#include "transport.h"
#include "plan_poll.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

static unsigned compact, serial, general, reference;
static size_t cleared;
static void *bank;

void *__real_memset(void *,int,size_t);
void *__wrap_memset(void *dst,int value,size_t size){
    if(bank && dst==bank && !value)cleared+=size;
    return __real_memset(dst,value,size);
}

bc3_event __real_bc3_eval_bytes(const void *,const uint8_t *,size_t,uint64_t,uint64_t);
bc3_event __wrap_bc3_eval_bytes(const void *image,const uint8_t *data,size_t size,
                                uint64_t fuel,uint64_t deadline){
    bc3_workspace *w=bc3_current_workspace;
    const size_t bytes=4096*sizeof(int64_t);
    const unsigned char pattern=(compact+serial+general+reference)%2?0x55:0xaa;
    __real_memset(w->bank,pattern,bytes);
    bank=w->bank;
    cleared=0;
    bc3_event event=__real_bc3_eval_bytes(image,data,size,fuel,deadline);
    bank=NULL;
    if(w->reference){
        ++reference;
        assert(cleared==bytes);
    }else if(bc3_byte_fast(image)){
        ++compact;
        assert(!cleared);
        /* Reserved frame zero must be untouched, even on a trap. */
        for(size_t i=0;i<128*sizeof(int64_t);i++)
            assert(((unsigned char *)w->bank)[i]==pattern);
    }else{
        ++general;
        assert(cleared>0 && cleared<=bytes);
    }
    return event;
}

bc3_event __real_bc3_eval_serial(const bc3_serial *,const uint8_t *,size_t,uint64_t);
bc3_event __wrap_bc3_eval_serial(const bc3_serial *row,const uint8_t *data,size_t size,uint64_t deadline){
    assert(row->bank==bc3_current_workspace->bank && row->body && row->plan);
    assert(bc3_active && row->program==bc3_active->p);
    assert(row->generation==bc3_active->terms.generation);
    const unsigned char pattern=(compact+serial+general+reference)%2?0x55:0xaa;
    __real_memset(row->bank,pattern,4096*sizeof(int64_t));
    bank=row->bank;
    cleared=0;
    bc3_event event=__real_bc3_eval_serial(row,data,size,deadline);
    bank=NULL;
    ++serial;
    assert(!cleared);
    for(size_t i=0;i<128*sizeof(int64_t);i++)
        assert(((unsigned char *)row->bank)[i]==pattern);
    return event;
}

int __real_main(void);
int __wrap_main(void){
    int status=__real_main();
    assert(compact && serial && general && reference);
    puts("PASS dirty register banks, compact reset elision and saved VM resets");
    return status;
}
