/* Run in the SDK root. These local fixtures are trusted by this demo only. */
#include "brownie_v3.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(x) do { if(!(x)){fprintf(stderr,"line %d: %s\n",__LINE__,#x);exit(1);} } while(0)
static bc3_api_113 sdk;
static bc3_api *api=&sdk.previous.previous.previous.base;

static bc3_program load(const char *name,uint32_t limit){
    uint8_t source[BC3_SOURCE_MAX+1];
    FILE *file=fopen(name,"rb");
    CHECK(file);
    size_t n=fread(source,1,sizeof source,file);
    CHECK(!ferror(file) && fclose(file)==0);
    bc3_program program;
    bc3_event diag={0};
    uint32_t status=limit?sdk.compile_bytes(source,n,limit,&program,&diag)
                         :api->compile(source,n,32,&program,&diag);
    if(status)fprintf(stderr,"%s status %u error %u\n",name,status,diag.error);
    CHECK(!status);
    return program;
}

static bc3_handle trusted(bc3_program program,uint64_t fuel){
    bc3_approval approval={.generation=1,.fuel_ceiling=fuel,.deadline_ceiling_ms=2000};
    memcpy(approval.digest,program.digest,64);
    bc3_handle plan;
    CHECK(!api->plan(program.id,&approval,fuel,2000,&plan));
    CHECK(!api->release(program.id));
    return plan;
}

int main(void){
    CHECK(!bc_get_api_v3(3,sizeof sdk,api) && api->size==sizeof sdk);
    bc3_handle ctx;
    CHECK(!api->context(&ctx));
    bc3_handle shipping=trusted(load("examples/shipping-fee.brc",0),10000);
    bc3_handle coupon=trusted(load("examples/coupon-checkout.brc",0),10000);
    bc3_event e={0};
    CHECK(!api->eval(ctx,shipping,29999,&e) && !e.error && e.value==3000);
    CHECK(!api->eval(ctx,shipping,30000,&e) && !e.error && e.value==0);
    CHECK(!api->eval(ctx,coupon,33333,&e) && !e.error && e.value==30000);
    CHECK(!api->eval(ctx,coupon,33332,&e) && !e.error && e.value==32999);
    puts("shipping 29999 -> 3000, 30000 -> 0; coupon 33332 -> 32999, 33333 -> 30000");

    bc3_program p=load("examples/packet-evaluate.brc",261);
    bc3_handle packet=trusted(p,BC3_FUEL_MAX);
    uint8_t frame[]={70,66,1,1,1,2,21,0,162};
    CHECK(!sdk.eval_bytes(ctx,packet,frame,sizeof frame,&e) && !e.error && e.value==42);
    CHECK(!sdk.eval_bytes(ctx,packet,frame,sizeof frame-1,&e) && !e.error && e.value==-2);
    frame[8]++;
    CHECK(!sdk.eval_bytes(ctx,packet,frame,sizeof frame,&e) && !e.error && e.value==-3);
    CHECK(!sdk.eval_bytes(ctx,packet,NULL,0,&e) && !e.error && e.value==-1);
    puts("packet -> 42, truncated -> -2, checksum -> -3, empty -> -1");

    const uint8_t loop[]="module main;pub fn i32 evaluate(ref u8[] x){while(x.len>0){}return 0;}";
    CHECK(!sdk.compile_bytes(loop,sizeof loop-1,9,&p,&e));
    bc3_handle spin=trusted(p,1000000);
    CHECK(!sdk.eval_bytes(ctx,spin,frame,sizeof frame,&e) && e.error==8 && e.fuel_used>9);
    const uint8_t file[]="module main;import host::file as api;pub fn i32 evaluate(ref u8[] x){return api::read(41);}";
    CHECK(sdk.compile_bytes(file,sizeof file-1,9,&p,&e)==BC3_COMPILE && e.error);
    puts("loop -> Fuel exhausted, host::file -> compile rejected");
    CHECK(!api->release(spin) && !api->release(packet));
    CHECK(!api->release(coupon) && !api->release(shipping) && !api->release(ctx));
    return 0;
}
