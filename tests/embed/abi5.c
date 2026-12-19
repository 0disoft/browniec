#include "brownie_v5.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

int main(void){
    bc5_api api;
    assert(bc_get_api_v5(4,sizeof api,&api)==BC5_ARGUMENT);
    assert(bc_get_api_v5(5,sizeof api-1,&api)==BC5_ARGUMENT);
    assert(!bc_get_api_v5(5,sizeof api,&api) && api.revision==5 && api.size==sizeof api);
    const uint8_t src[]="rule next(x: u64): u64 { return x + 1 }";
    bc5_image *im;
    bc5_descriptor d;
    bc5_result e;
    const uint8_t invalid[]="// \xc3\xa9\n// \xff";
    const uint8_t truncated[]="// \xe2\x82";
    assert(api.compile(invalid,sizeof invalid-1,&im,&d,&e)==BC5_COMPILE);
    assert(e.error==1 && e.offset==9);
    assert(api.compile(truncated,sizeof truncated-1,&im,&d,&e)==BC5_COMPILE);
    assert(e.error==1 && e.offset==3);
    assert(!api.compile(src,sizeof src-1,&im,&d,&e));
    assert(d.count==1 && d.fields[0].type==BC5_U64 && d.output==BC5_U64);
    assert(!strcmp(d.rule,"next") && d.cost_revision==4);
    bc5_approval a={.generation=1,.limits={1000,5000,8}};
    bc5_plan *p;
    assert(api.approve(im,&a,&p)==BC5_DENIED);
    memcpy(a.digest,d.digest,64);
    assert(!api.approve(im,&a,&p));
    uint64_t bits=UINT64_MAX-1;
    const uint8_t *row=(const uint8_t *)&bits;
    assert(!api.execute(p,&a.limits,row,8,&e) && !e.outcome && e.value==UINT64_MAX);
    bc5_limits l=a.limits;
    l.fuel=e.fuel_used;
    assert(!api.execute(p,&l,row,8,&e) && !e.outcome);
    l.fuel--;
    assert(!api.execute(p,&l,row,8,&e) && e.outcome==BC5_TRAP && e.error==8);
    bits++;
    assert(!api.execute(p,&a.limits,row,8,&e) && e.outcome==BC5_TRAP && e.error==6);
    assert(api.execute(p,&a.limits,row,7,&e)==BC5_ARGUMENT);
    assert(!api.revoke(im,1));
    e.value=55;
    assert(api.execute(p,&a.limits,row,8,&e)==BC5_REVOKED && e.value==55);
    api.drop_plan(p);
    assert(api.approve(im,&a,&p)==BC5_REVOKED);
    a.generation++;
    assert(!api.approve(im,&a,&p));
    api.drop_image(im);
    bits=40;
    assert(!api.execute(p,&a.limits,row,8,&e) && e.value==41 && e.generation==2);
    api.drop_plan(p);
    puts("PASS ABI 5 size negotiation, u64, Fuel 4, approval, revocation, retained image");
}
