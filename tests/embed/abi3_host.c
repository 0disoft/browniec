#include "brownie_v3.h"
#include <assert.h>
#include <pthread.h>
#include <stdio.h>
#include <string.h>

static bc3_api api;
static bc3_handle main_ctx, shared;
static bc3_program load(const char *source,unsigned bits){
    bc3_program p;
    bc3_event d={0};
    unsigned s=api.compile((const uint8_t *)source,strlen(source),bits,&p,&d);
    if(s)fprintf(stderr,"compile %u error %u at %lu\n",s,d.error,d.offset);
    assert(!s);
    return p;
}
static bc3_approval approve(bc3_program p,uint64_t generation){
    bc3_approval a={.generation=generation,.fuel_ceiling=BC3_FUEL_MAX,.deadline_ceiling_ms=5000};
    memcpy(a.digest,p.digest,64);
    return a;
}
static bc3_handle bind_plan(bc3_program p,unsigned fuel,unsigned generation){
    bc3_handle h;
    bc3_approval a=approve(p,generation);
    assert(!api.plan(p.id,&a,fuel,5000,&h));
    return h;
}
static bc3_event evaluate(bc3_handle ctx,bc3_handle plan,int64_t arg){
    bc3_event e;
    assert(!api.eval(ctx,plan,arg,&e));
    return e;
}
static void *worker(void *unused){
    (void)unused;
    bc3_event out={.value=77};
    assert(api.eval(main_ctx,shared,0,&out)==BC3_WRONG_THREAD && out.value==77);
    bc3_handle ctx;
    assert(!api.context(&ctx));
    for(int i=0;i<1000;i++){
        bc3_event e=evaluate(ctx,shared,30000);
        assert(!e.error && e.value==30000);
    }
    assert(!api.release(ctx));
    return NULL;
}

/* Compare prepared rows against one-block stepping on the same Context.
   Alternate call depth and trap exits to exercise frame reuse. */
static void check_execution_paths(void){
    const char *rules[]={
        "module main;fn i64 evaluate(i64 x){if(x<0){return x-1;}else{return 7/x;}}",
        "module main;fn i32 inc(i32 x){return x+1;}fn i32 twice(i32 x){return inc(inc(x));}"
        "fn i32 evaluate(i32 x){if(x<0){return inc(x);}return twice(x);}",
        "module main;fn i64 evaluate(i64 x){if(x>=2){return x*2;}else{return x+1;}}"
    };
    const int64_t inputs[]={INT64_MAX,0,INT64_MIN,-1,1,2,7,8,0,INT64_MAX-1};
    const int64_t narrow[]={INT32_MAX,0,INT32_MIN,-1,1,2,7,8,0,INT32_MAX-1};
    bc3_handle plans[3];
    for(unsigned i=0;i<3;i++){
        bc3_program p=load(rules[i],i==1?32:64);
        plans[i]=bind_plan(p,256,1);
        assert(!api.release(p.id));
    }
    for(size_t i=0;i<sizeof inputs/sizeof inputs[0];i++){
        for(unsigned j=0;j<3;j++){
            int64_t arg=j==1?narrow[i]:inputs[i];
            bc3_event actual=evaluate(main_ctx,plans[j],arg), reference={0};
            assert(!api.begin(main_ctx,plans[j],arg));
            unsigned status=BC3_YIELD;
            for(unsigned k=0;k<256 && status==BC3_YIELD;k++)
                status=api.step(main_ctx,1,&reference);
            assert(!status && !memcmp(&actual,&reference,sizeof actual));
            if(j==1){
                if(arg>INT32_MAX-2)assert(actual.error==6);
                else assert(!actual.error && actual.value==arg+(arg<0?1:2));
            }
        }
    }
    for(unsigned i=0;i<3;i++)assert(!api.release(plans[i]));

    /* More than 32 registers and a straight-line block split at 16. */
    bc3_program wide=load("module main;fn i32 evaluate(i32 x){return x"
                          "+1+1+1+1+1+1+1+1+1+1+1+1+1+1+1+1+1+1+1+1;}",32);
    bc3_handle plan=bind_plan(wide,256,1);
    for(int i=0;i<2;i++){
        int64_t x=i?INT32_MAX-19:INT32_MAX-20;
        bc3_event actual=evaluate(main_ctx,plan,x), reference={0};
        assert(!api.begin(main_ctx,plan,x));
        assert(!api.step(main_ctx,256,&reference));
        assert(!memcmp(&actual,&reference,sizeof actual));
        if(i)assert(actual.error==6);
        else assert(!actual.error && actual.value==INT32_MAX);
    }
    assert(!api.release(plan) && !api.release(wide.id));
}

int main(void){
    assert(bc_get_api_v3(2,sizeof api,&api)==BC3_MISMATCH);
    assert(bc_get_api_v3(3,sizeof api-1,&api)==BC3_MISMATCH);
    assert(!bc_get_api_v3(3,sizeof api,&api) && api.revision==3 && api.size==sizeof api);
    assert(!api.context(&main_ctx));
    check_execution_paths();
    bc3_program untouched={.id=99};
    bc3_event diagnostic={0};
    const uint8_t truncated[]={1,1,'m','f',1,2,0,'m','x'};
    assert(api.compile_project(truncated,sizeof truncated,32,&untouched,&diagnostic)==BC3_COMPILE);
    assert(untouched.id==99 && diagnostic.error);

    char text[4097]={0};
    FILE *f=fopen("examples/coupon-checkout.brc","rb");
    assert(f && fread(text,1,sizeof text,f)<4097);
    fclose(f);
    bc3_program p=load(text,32);
    memset(text,0,sizeof text);
    shared=bind_plan(p,256,2);
    bc3_event guard={.value=77};
    assert(api.eval(main_ctx,shared,INT64_MAX,&guard)==BC3_ARGUMENT && guard.value==77);
    bc3_handle old=bind_plan(p,256,1), other=bind_plan(p,256,1), bad=42;
    bc3_approval a=approve(p,1);
    a.digest[0]^=1;
    assert(api.plan(p.id,&a,100,100,&bad)==BC3_DENIED && bad==42);
    a=approve(p,1);
    a.fuel_ceiling=50;
    assert(api.plan(p.id,&a,51,100,&bad)==BC3_DENIED && bad==42);
    assert(!api.begin(main_ctx,old,30000));
    assert(api.step(main_ctx,0,&guard)==BC3_ARGUMENT);
    assert(api.step(main_ctx,1,&guard)==BC3_YIELD && guard.value==77);
    assert(api.release(old)==BC3_BUSY && api.release(main_ctx)==BC3_BUSY);
    assert(!api.revoke(old));
    assert(api.step(main_ctx,1,&guard)==BC3_REVOKED && guard.value==77);
    assert(!api.begin(main_ctx,shared,30000));
    assert(!api.cancel(main_ctx) && api.cancel(main_ctx)==BC3_INVALID);
    int64_t inputs[64]={0};
    bc3_event batch[64]={{.value=77}};
    assert(api.batch(main_ctx,shared,inputs,64,batch,63)==BC3_ARGUMENT && batch[0].value==77);
    inputs[63]=INT64_MAX;
    assert(api.batch(main_ctx,shared,inputs,64,batch,64)==BC3_ARGUMENT && batch[0].value==77);
    inputs[63]=30000;
    assert(!api.batch(main_ctx,shared,inputs,64,batch,64));
    assert(batch[0].value==3000 && batch[63].value==30000);

    assert(api.plan(p.id,&a,50,100,&bad)==BC3_REVOKED);
    bc3_event e={.value=77};
    assert(api.eval(main_ctx,other,0,&e)==BC3_REVOKED && e.value==77);
    assert(!api.release(old) && !api.release(other));
    assert(!api.release(p.id) && api.release(p.id)==BC3_INVALID);
    pthread_t threads[3];
    for(int i=0;i<3;i++)assert(!pthread_create(&threads[i],NULL,worker,NULL));
    f=fopen("examples/coupon-checkout.csv","r");
    assert(f);
    int x,y,rows=0;
    while(fscanf(f,"%d,%d",&x,&y)==2){
        e=evaluate(main_ctx,shared,x);
        assert(!e.error && e.value==y);
        ++rows;
    }
    assert(feof(f) && rows>=14);
    fclose(f);
    for(int i=0;i<3;i++)assert(!pthread_join(threads[i],NULL));
    assert(!api.release(shared));
    assert(api.eval(main_ctx,shared,0,&e)==BC3_INVALID);
    p=load("module main; fn i32 evaluate(i32 x){return 7/x;}",32);
    old=bind_plan(p,1,1);
    e=evaluate(main_ctx,old,0);
    assert(e.error==8 && !e.fuel_used);
    shared=bind_plan(p,256,1);
    e=evaluate(main_ctx,shared,0);
    assert(e.error && e.error!=8 && e.fuel_used>1);
    bc3_handle exact=bind_plan(p,e.fuel_used,1);
    assert(evaluate(main_ctx,exact,1).value==7);
    assert(!api.release(exact));
    assert(!api.release(old) && !api.release(shared) && !api.release(p.id));
    p=load("module main; fn i32 evaluate(i32 x){while(x>0){}return x;}",32);
    old=bind_plan(p,128,1);
    assert(evaluate(main_ctx,old,1).error==8);
    assert(evaluate(main_ctx,old,0).value==0);
    assert(!api.release(old) && !api.release(p.id));
    p=load("module main; fn i32 inc(i32 x){return x+1;} fn i32 evaluate(i32 x){return inc(x);}",32);
    old=bind_plan(p,256,1);
    assert(evaluate(main_ctx,old,76).value==77);
    assert(!api.release(old) && !api.release(p.id));
    p=load("module main; fn i64 evaluate(i64 x){return x;}",64);
    old=bind_plan(p,256,1);
    assert(evaluate(main_ctx,old,INT64_MIN).value==INT64_MIN);
    assert(!api.release(old) && !api.release(p.id) && !api.release(main_ctx));
    printf("PASS ABI 3, %d coupon rows, shared plans, revocation, calls, loops, i64 and Fuel 2\n",rows);
}
