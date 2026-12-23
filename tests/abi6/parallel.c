/* Compare two callers without importing either generation's approval. */
#include "brownie_v5.h"
#include "brownie_v6.h"
#include <assert.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
int main(void) {
    const uint8_t source[]="rule shipping(total: i32): i32 { if total < 30000 { return 3000 }\nreturn 0 }";
    bc5_api old;
    bc5_analysis_v2 strict;
    bc5_image *image;
    bc5_descriptor d;
    bc5_result result;
    assert(!bc_get_api_v5(5,sizeof old,&old));
    assert(!bc5_query_extension(BC5_EXT_ANALYSIS,2,sizeof strict,&strict));
    assert(!old.compile(source,sizeof source-1,&image,&d,&result));
    bc5_approval previous={.generation=7,.limits={BC5_FUEL_MAX,5000,8}};
    memcpy(previous.digest,d.digest,64);
    bc5_plan *before;
    assert(!strict.approve_proven(image,&previous,&before));
    bc6_api api;
    bc6_contract c={.size=sizeof c,.abi=6,.target=1,.fuel_version=5,
        .features=1,.wire=B6_CELLS,.input_bytes=8};
    bc6_image *next;
    bc6_plan *plan;
    bc6_proof proof;
    assert(!bc_get_api_v6(6,sizeof api,&api));
    assert(!api.compile(source,sizeof source-1,&c,&next));
    assert(!api.inspect(next,&proof));
    bc6_approval g={.size=sizeof g,.abi=6,.generation=8,.frame_fuel=proof.frame_fuel,
        .memory=proof.session_bytes,.total_fuel=proof.frame_fuel,.frames=1,.feeds=2,.deadline_ms=5000};
    memcpy(g.digest,d.digest,64);
    assert(api.approve(next,&g,&plan)==B6_DENIED);
    memcpy(g.digest,proof.digest,64);
    assert(!api.approve(next,&g,&plan));
    void *buf=malloc(g.memory);
    for (uint64_t i=29900;i<=30100;i++) {
        bc6_output out;
        bc6_event e;
        bc6_session *s;
        assert(!old.execute(before,&previous.limits,(void *)&i,8,&result));
        assert(!api.open(plan,buf,g.memory,&s));
        assert(!api.step(s,8,(void *)&i,8,1,&out,&e));
        assert(e.produced==1 && out.tag==B6_VALUE && !result.error);
        assert(out.bits==result.value && out.bits==(i<30000?3000:0));
        assert(e.fuel_used<=proof.frame_fuel && e.fuel_used==result.fuel_used+2);
        api.close(s);
    }
    free(buf);
    api.drop_plan(plan);
    api.drop_image(next);
    old.drop_plan(before);
    assert(!old.revoke(image,7));
    previous.generation=9;
    assert(!strict.approve_proven(image,&previous,&before));
    uint64_t one=1;
    assert(!old.execute(before,&previous.limits,(void *)&one,8,&result) && result.value==3000);
    old.drop_plan(before);
    old.drop_image(image);
    puts("PASS 201 shipping cases, separate approvals, v3 reapproval");
}
