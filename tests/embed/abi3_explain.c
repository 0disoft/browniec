#include "brownie_v3.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

int main(void){
    bc3_api_111 details;
    bc3_api *api=&details.previous.previous.base;
    assert(!bc_get_api_v3(3,sizeof details,api) && api->size==sizeof details);
    const char *source="module main;fn i32 bump(i32 x){return x+1;}"
                       "fn i32 evaluate(i32 x){return bump(bump(x));}";
    bc3_program p;
    bc3_event e;
    assert(!api->compile((const uint8_t *)source,strlen(source),32,&p,&e));
    bc3_cost cost;
    assert(!details.previous.previous.analyze(p.id,1,&cost) && cost.status==BC3_EXCEEDS);
    bc3_trace trace;
    assert(details.explain(p.id,NULL)==BC3_ARGUMENT);
    assert(!details.explain(p.id,&trace));
    assert(trace.reason==BC3_FINITE && trace.unresolved==BC3_NO_PC);
    assert(trace.entry<BC3_NO_PC && trace.blocks[trace.entry].visits==1);
    uint64_t total=0,repeated=0;
    for(size_t i=0;i<BC3_NO_PC;i++){
        bc3_block b=trace.blocks[i];
        total+=b.visits*b.cost;
        if(b.visits==2)repeated++;
    }
    assert(repeated && total==cost.maximum_fuel);
    assert(!api->release(p.id));
    assert(details.explain(p.id,&trace)==BC3_INVALID);

    source="module main; fn i32 evaluate(i32 x){while(x>0){}return x;}";
    assert(!api->compile((const uint8_t *)source,strlen(source),32,&p,&e));
    assert(!details.explain(p.id,&trace));
    assert(trace.reason==BC3_CYCLE && trace.unresolved<BC3_NO_PC);
    assert(trace.blocks[trace.unresolved].cost && !trace.blocks[trace.unresolved].visits);
    assert(!api->release(p.id));

    bc3_diagnostic d;
    e=(bc3_event){.error=8,.offset=4};
    assert(!details.describe(BC3_RUNNING,&e,(const uint8_t *)"ab\ncd",5,&d));
    assert(!strcmp(d.name,"fuel") && d.line==2 && d.byte_column==2);
    assert(details.describe(BC3_RUNNING,&e,NULL,1,&d)==BC3_ARGUMENT);
    e.error=30;
    assert(!details.describe(BC3_RUNNING,&e,(const uint8_t *)"ab\ncd",5,&d));
    assert(!d.line && !d.byte_column && !strcmp(d.name,"deadline"));
    puts("PASS ABI 3 proof witness, repeated calls, cycle and diagnostic locations");
}
