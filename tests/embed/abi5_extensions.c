#include "brownie_v5.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

_Static_assert(sizeof(bc5_api)==64 && sizeof(bc5_descriptor)==684,"ABI 5");
_Static_assert(offsetof(bc5_descriptor,fields)==156,"fields");
_Static_assert(sizeof(bc5_result)==112 && sizeof(bc5_proof)==72,"outcomes");
_Static_assert(sizeof(bc5_named_cell)==80 && offsetof(bc5_named_cell,value)==72,"cells");
_Static_assert(sizeof(bc5_analysis_v1)==24 && offsetof(bc5_analysis_v1,analyze)==16,"analysis");

int main(void){
    bc5_api api;
    bc5_analysis_v1 analysis;
    bc5_execution_v1 execution;
    bc5_input_v1 input={0};
    assert(!bc_get_api_v5(5,sizeof api,&api));
    assert(bc5_query_extension(999,1,sizeof input,&input)==BC5_ARGUMENT);
    assert(bc5_query_extension(BC5_EXT_INPUT,2,sizeof input,&input)==BC5_ARGUMENT);
    assert(bc5_query_extension(BC5_EXT_INPUT,1,sizeof input-1,&input)==BC5_LIMIT);
    assert(!input.header.version && !input.encode);
    assert(!bc5_query_extension(BC5_EXT_INPUT,1,sizeof input,&input));
    assert(!bc5_query_extension(BC5_EXT_EXECUTION,1,sizeof execution,&execution));
    assert(!bc5_query_extension(BC5_EXT_ANALYSIS,1,sizeof analysis,&analysis));
    assert(input.header.size==sizeof input && input.header.version==1);
    assert((analysis.header.features & 7)==7 && execution.header.version==1);
    const char src[]="rule price(a: i8, member: bool, b: u64): i8 { return a }";
    bc5_descriptor d;
    bc5_image *im;
    bc5_result result;
    assert(!api.compile((const uint8_t *)src,strlen(src),&im,&d,&result));
    bc5_named_cell fields[]={{{"b",BC5_U64},UINT64_MAX},
                            {{"member",BC5_BOOL},1},{{"a",BC5_I8},(uint64_t)-128}};
    uint8_t row[24]={0};
    assert(input.encode(im,fields,2,row,sizeof row)==BC5_ARGUMENT);
    assert(input.encode(im,fields,3,row,23)==BC5_LIMIT);
    fields[2].value=128;
    assert(input.encode(im,fields,3,row,sizeof row)==BC5_ARGUMENT);
    fields[2].value=(uint64_t)-128;
    fields[1].value=2;
    assert(input.encode(im,fields,3,row,sizeof row)==BC5_ARGUMENT);
    fields[1]=fields[0];
    assert(input.encode(im,fields,3,row,sizeof row)==BC5_ARGUMENT);
    for(size_t i=0;i<sizeof row;i++)assert(!row[i]);
    fields[1]=(bc5_named_cell){{"member",BC5_BOOL},1};
    assert(!input.encode(im,fields,3,row,sizeof row));
    const uint64_t expected[]={(uint64_t)-128,1,UINT64_MAX};
    assert(!memcmp(row,expected,sizeof row));
    bc5_proof proof;
    assert(!analysis.analyze(im,sizeof row,&proof));
    bc5_approval a={.generation=1,.limits={proof.fuel_upper,1000,sizeof row}};
    memcpy(a.digest,d.digest,64);
    bc5_plan *plan;
    assert(!api.approve(im,&a,&plan));
    assert(!execution.execute_mode(1,plan,&a.limits,row,sizeof row,&result));
    assert(!result.outcome && result.value==(uint64_t)-128);
    api.drop_plan(plan);
    api.drop_image(im);
    puts("PASS ABI 5 extension negotiation, typed cells and analysis");
}
