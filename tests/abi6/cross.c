#include "brownie_cross_v1.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

int main(void) {
    bx_api api;
    assert(!bc_get_cross_v1(1,sizeof api,&api));
    bx_grant g={.generation=9007199254740993ULL,.deadline_ms=5000};
    assert(api.inspect(2,&g.proof)==B6_UNSUPPORTED);
    assert(!api.inspect(1,&g.proof));
    bx_plan *plan;
    bx_grant bad=g;
    bad.proof.features=2;
    assert(api.approve(&bad,&plan)==B6_UNSUPPORTED);
    bad=g; bad.proof.target=3;
    assert(api.approve(&bad,&plan)==B6_UNSUPPORTED);
    bad=g; bad.proof.memory--;
    assert(api.approve(&bad,&plan)==B6_LIMIT);
    bad=g; bad.proof.digest[0]^=1;
    assert(api.approve(&bad,&plan)==B6_DENIED);
    assert(!api.approve(&g,&plan));
    printf("%.64s %lu %lu %lu\n",g.proof.digest,g.proof.target,g.proof.fuel,g.proof.memory);
    uint64_t gen;
    unsigned suspended,cancel;
    char hex[65];
    while (scanf("%lu %u %u %64s",&gen,&suspended,&cancel,hex)==4) {
        uint8_t input[32];
        size_t n=strlen(hex)/2;
        for (size_t i=0;i<n;i++) assert(sscanf(hex+i*2,"%2hhx",&input[i])==1);
        bx_event e;
        unsigned status=api.run(plan,gen,input,n,suspended,cancel,&e);
        assert(status==e.status && (!status || !e.produced));
        printf("%lu %lu %lu %lu %lu %lu %lu %lu %lu %lu %lu %lu %lu %lu %lu %lu\n",
            e.generation,e.status,e.tag,e.reason,e.winner,e.spent,e.consumed,e.completed,
            e.produced,e.error,e.field,e.offset,e.first_tag,e.first_fuel,e.second_tag,e.second_fuel);
    }
    bx_event e;
    assert(!api.revoke(plan) && api.run(plan,g.generation,NULL,0,0,0,&e)==B6_STALE && !e.produced);
    api.drop(plan);
    g.generation+=2;
    assert(!api.approve(&g,&plan));
    const uint8_t packet[]={0,6,2,1,1,52,18,0};
    assert(!api.run(plan,g.generation,packet,sizeof packet,0,0,&e));
    assert(e.produced && e.tag==B6_ALLOW && e.generation==g.generation);
    printf("%lu %lu %lu %lu %lu %lu %lu %lu %lu %lu %lu %lu %lu %lu %lu %lu\n",
        e.generation,e.status,e.tag,e.reason,e.winner,e.spent,e.consumed,e.completed,
        e.produced,e.error,e.field,e.offset,e.first_tag,e.first_fuel,e.second_tag,e.second_fuel);
    api.drop(plan);
}
