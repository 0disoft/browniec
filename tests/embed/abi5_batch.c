#define _POSIX_C_SOURCE 200809L
#include "brownie_v5.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

static bc5_api api;
static bc5_execution_v2 ext;
static bc5_result results[BC5_BATCH_MAX];
static bc5_row rows[BC5_BATCH_MAX];

static bc5_plan *prepare(const char *src,bc5_image **im,bc5_limits limits){
    bc5_descriptor d;
    bc5_result e;
    assert(!api.compile((const uint8_t *)src,strlen(src),im,&d,&e));
    bc5_approval grant={.generation=7,.limits=limits};
    memcpy(grant.digest,d.digest,64);
    bc5_plan *p;
    assert(!api.approve(*im,&grant,&p));
    return p;
}
static void compare(bc5_plan *p,bc5_limits limits,size_t count){
    size_t done=0;
    assert(!ext.execute_batch(0,p,&limits,rows,count,results,count,&done));
    assert(done==count);
    for(size_t i=0;i<count;i++){
        bc5_result e;
        assert(!api.execute(p,&limits,rows[i].data,rows[i].size,&e));
        const bc5_result *b=results+i;
        assert(e.value==b->value && e.fuel_used==b->fuel_used && e.offset==b->offset);
        assert(e.generation==b->generation && e.outcome==b->outcome && e.error==b->error);
        assert(!strcmp(e.reason,b->reason));
    }
}
static double elapsed(struct timespec start,struct timespec end){
    return ((end.tv_sec-start.tv_sec)*1e9+end.tv_nsec-start.tv_nsec)/BC5_BATCH_MAX;
}
static void bench(bc5_plan *p,bc5_limits limits){
    for(int pair=0;pair<22;pair++){
        double ns[2];
        for(int k=0;k<2;k++){
            int batch=(pair+k)%2;
            struct timespec start,end;
            clock_gettime(CLOCK_MONOTONIC,&start);
            if(batch){
                size_t done;
                assert(!ext.execute_batch(0,p,&limits,rows,BC5_BATCH_MAX,results,BC5_BATCH_MAX,&done));
                assert(done==BC5_BATCH_MAX);
            }else{
                for(size_t i=0;i<BC5_BATCH_MAX;i++)
                    assert(!api.execute(p,&limits,rows[i].data,rows[i].size,results+i));
            }
            clock_gettime(CLOCK_MONOTONIC,&end);
            ns[batch]=elapsed(start,end);
        }
        if(pair>=2)printf("ns/row %.2f %.2f\n",ns[0],ns[1]);
    }
}
static void reuse(void){
    bc5_execution_v4 v4={0};
    assert(bc5_query_extension(BC5_EXT_EXECUTION,4,sizeof v4-1,&v4)==BC5_LIMIT);
    assert(!v4.workspace_size && !v4.execute_into);
    assert(!bc5_query_extension(BC5_EXT_EXECUTION,4,sizeof v4,&v4));
    assert(v4.base.base.header.version==4 && v4.base.base.header.size==sizeof v4);
    bc5_image *im;
    bc5_limits l={10000,5000,8};
    const char *src="rule nested(n: index): index { var total: index = 0\n"
        "for i in 0..n { v := i + n\nfor j in 0..3 { total += v + j } }\nreturn total }";
    bc5_plan *p=prepare(src,&im,l);
    bc5_workspace_size size;
    assert(!v4.workspace_size(p,&size));
    assert(size.words==size.values && size.values<20 && !size.frames && !size.views && !size.flags);
    uint64_t cells[]={5,0,2,1};
    for(size_t i=0;i<4;i++)rows[i]=(bc5_row){(const uint8_t *)&cells[i],8};
    uint64_t storage[128];
    size_t done=99;
    results[0].value=12;
    assert(v4.execute_into(0,p,&l,rows,4,results,4,&done,UINT64_MAX,storage,size.words-1)==BC5_LIMIT);
    assert(!done && results[0].value==12);
    assert(v4.execute_into(0,p,&l,rows,4,results,4,&done,0,storage,size.words)==BC5_DEADLINE);
    assert(!done && results[0].value==12);
    for(size_t pass=0;pass<3;pass++){
        memset(storage,pass?0xff:0x55,sizeof storage);
        const uint64_t canary=storage[size.words];
        assert(!v4.execute_into(0,p,&l,rows,4,results,4,&done,UINT64_MAX,storage,size.words));
        assert(done==4 && storage[size.words]==canary);
        for(size_t i=0;i<4;i++){
            uint64_t n=cells[i];
            assert(!results[i].error && results[i].value==3*n*(3*n+1)/2);
        }
    }
    rows[2].size=7;
    results[2].value=555;
    assert(v4.execute_into(0,p,&l,rows,4,results,4,&done,UINT64_MAX,storage,size.words)==BC5_ARGUMENT);
    assert(done==2 && results[2].value==555);
    api.drop_plan(p);
    api.drop_image(im);
    src="fn change(a: edit[index], x: index): maybe[index] { if x == 0 { return none }\n"
        "a[0] = x + a[1]\nreturn some(a[0]) }\n"
        "rule edit_array(n: index): index { var a: [3]index = [1, 2, 3]\n"
        "match change(edit a[1..3], n) { some(x) { return x + a[1] } none { return a[1] } } }";
    p=prepare(src,&im,l);
    assert(!v4.workspace_size(p,&size));
    assert(size.words<=128 && size.frames==1 && size.views && size.flags);
    rows[2].size=8;
    memset(storage,0xff,sizeof storage);
    assert(!v4.execute_into(0,p,&l,rows,4,results,4,&done,UINT64_MAX,storage,size.words));
    assert(done==4);
    for(size_t i=0;i<4;i++){
        assert(!results[i].error && results[i].value==(cells[i]?2*(cells[i]+3):2));
    }
    api.drop_plan(p);
    api.drop_image(im);
    puts("PASS caller-owned scratch, nested lifetimes, array aliases and wrapper flags");
}

static void scalar_entry(void){
    const char *src="fn pick(x: u64): u64 { return x }\n"
        "rule cells(a: i8,b: i16,c: i32,d: i64,e: u8,f: u16,g: bool,h: u64): u64 { "
        "if g { return pick(h) }\nreturn 0 }";
    bc5_image *im;
    bc5_limits l={100,5000,64};
    bc5_plan *p=prepare(src,&im,l);
    uint64_t values[8]={UINT64_MAX,UINT64_MAX,UINT64_MAX,INT64_MIN,255,65535,1,UINT64_MAX};
    _Alignas(8) uint8_t raw[65];
    memcpy(raw+1,values,64);
    bc5_result event;
    assert(!api.execute(p,&l,raw+1,64,&event));
    assert(event.outcome==BC5_RETURN && event.value==UINT64_MAX);
    raw[1+6*8]=2;
    assert(api.execute(p,&l,raw+1,64,&event)==BC5_ARGUMENT);
    l.fuel=8;
    assert(!api.execute(p,&l,raw+1,64,&event));
    assert(event.outcome==BC5_TRAP && event.error==8 && !event.fuel_used);
    assert(api.execute(p,&l,raw+1,63,&event)==BC5_ARGUMENT);
    api.drop_plan(p);
    api.drop_image(im);

    // A malformed unconstrained field cannot hide a later range rejection.
    const char *pair="rule pair(a: bool,b: i32): i32 { return b }";
    bc5_descriptor desc;
    assert(!api.compile((const uint8_t *)pair,strlen(pair),&im,&desc,&event));
    bc5_analysis_v3 analysis;
    assert(!bc5_query_extension(BC5_EXT_ANALYSIS,3,sizeof analysis,&analysis));
    bc5_approval grant={.generation=1,.limits={100,5000,16}};
    memcpy(grant.digest,desc.digest,64);
    bc5_range range={1,1,10};
    assert(!analysis.approve_ranges(im,&grant,&range,1,&p));
    uint64_t args[]={2,11};
    memcpy(raw+1,args,sizeof args);
    assert(api.execute(p,&grant.limits,raw+1,16,&event)==BC5_DENIED);
    raw[9]=10;
    assert(api.execute(p,&grant.limits,raw+1,16,&event)==BC5_ARGUMENT);
    raw[1]=1;
    assert(!api.execute(p,&grant.limits,raw+1,16,&event) && event.value==10);
    api.drop_plan(p);
    api.drop_image(im);
}

int main(int argc,char **argv){
    assert(!bc_get_api_v5(5,sizeof api,&api));
    scalar_entry();
    reuse();
    assert(bc5_query_extension(BC5_EXT_EXECUTION,2,sizeof ext-1,&ext)==BC5_LIMIT);
    assert(!ext.header.version);
    assert(!bc5_query_extension(BC5_EXT_EXECUTION,2,sizeof ext,&ext));
    assert(ext.header.version==2 && ext.header.size==sizeof ext && ext.execute_mode);
    bc5_image *im;
    bc5_limits l={100,5000,8};
    bc5_plan *p=prepare("rule accept(x: i64): i64 { if x < 0 { fail Negative }\nreturn x + 1 }",&im,l);
    int64_t values[]={41,-1,INT64_MAX,0};
    for(size_t i=0;i<BC5_BATCH_MAX;i++)rows[i]=(bc5_row){(uint8_t *)&values[i%4],8};
    size_t done=99;
    assert(!ext.execute_batch(0,p,&l,NULL,0,NULL,0,&done) && !done);
    assert(ext.execute_batch(8,p,&l,rows,1,results,1,&done)==BC5_ARGUMENT && !done);
    assert(ext.execute_batch(0,p,&l,rows,2,results,1,&done)==BC5_LIMIT && !done);
    assert(ext.execute_batch(0,p,&l,rows,4097,results,4097,&done)==BC5_LIMIT && !done);
    bc5_execution_v3 timed={0};
    assert(bc5_query_extension(BC5_EXT_EXECUTION,3,sizeof timed-1,&timed)==BC5_LIMIT);
    assert(!timed.base.header.version);
    assert(!bc5_query_extension(BC5_EXT_EXECUTION,3,sizeof timed,&timed));
    assert(timed.base.header.version==3 && timed.base.header.size==sizeof timed);
    assert(timed.base.execute_batch==ext.execute_batch);
    assert(!timed.deadline_after(UINT64_MAX));
    results[0].value=99;
    assert(timed.execute_until(0,p,&l,rows,4,results,4,&done,timed.deadline_after(0))==BC5_DEADLINE);
    assert(!done && results[0].value==99);
    uint64_t until=timed.deadline_after(5000);
    for(size_t i=0;i<2;i++){
        assert(!timed.execute_until(0,p,&l,rows,4,results,4,&done,until));
        assert(done==4 && results[0].value==42 && results[3].value==1);
    }
    compare(p,l,BC5_BATCH_MAX);
    assert(results[0].value==42 && results[1].outcome==BC5_FAIL && results[2].outcome==BC5_TRAP);
    compare(p,(bc5_limits){1,5000,8},4);
    assert(results[3].error==8);
    if(argc==2 && !strcmp(argv[1],"--bench"))bench(p,l);
    rows[2].size=7;
    memset(results,0xa5,4*sizeof *results);
    bc5_result untouched[2];
    memcpy(untouched,results+2,sizeof untouched);
    assert(ext.execute_batch(0,p,&l,rows,4,results,4,&done)==BC5_ARGUMENT && done==2);
    assert(results[0].value==42 && results[1].outcome==BC5_FAIL);
    assert(!memcmp(untouched,results+2,sizeof untouched));
    rows[2].size=9;
    assert(ext.execute_batch(0,p,&l,rows,4,results,4,&done)==BC5_DENIED && done==2);
    assert(!api.revoke(im,7));
    assert(ext.execute_batch(0,p,&l,rows,1,results,1,&done)==BC5_REVOKED && !done);
    api.drop_plan(p);
    api.drop_image(im);

    uint8_t data[257]={3,4,5};
    l=(bc5_limits){10000,5000,sizeof data};
    p=prepare("rule s(x: bytes): i64 { return sum(i64,x[1..x.len]) }",&im,l);
    api.drop_image(im);
    for(size_t i=0;i<258;i++)rows[i]=(bc5_row){i?data:NULL,i};
    compare(p,l,258);
    assert(results[0].outcome==BC5_TRAP && results[257].value==9);
    api.drop_plan(p);
    puts("PASS ordered batches, quota, partial publication, revocation and byte slices");
    return 0;
}
