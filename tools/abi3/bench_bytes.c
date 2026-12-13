/* Linux AMD64 benchmark driver. Only two pinned rule digests are approved.
   The optional linker probes run separately from shared-library timings. */
#define _POSIX_C_SOURCE 200809L
#include "brownie_v3.h"
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#define CHECK(x) do { if(!(x)){fprintf(stderr,"benchmark line %d: %s\n",__LINE__,#x);exit(1);} } while(0)
enum { MAX_ROWS=10000, FUEL=2000000 };
static bc3_api_114 sdk;
static bc3_api_113 *typed=&sdk.previous;
static bc3_api *api=&sdk.previous.previous.previous.previous.base;
static bc3_handle ctx,plan;
static uint8_t payload[9*MAX_ROWS];
static uint32_t offsets[MAX_ROWS+1];
static bc3_event single[MAX_ROWS],batch[MAX_ROWS];

static uint64_t now(void){
    struct timespec t;
    CHECK(!clock_gettime(CLOCK_MONOTONIC,&t));
    return (uint64_t)t.tv_sec*1000000000+t.tv_nsec;
}

#ifdef BENCH_PROBE
#include <malloc.h>
static uint64_t allocated,live,peak,vm_ns;
void *__real_malloc(size_t);
void *__real_calloc(size_t,size_t);
void __real_free(void *);
static void *track(void *p){
    if(p){
        ++allocated;
        live+=malloc_usable_size(p);
        if(live>peak)peak=live;
    }
    return p;
}
void *__wrap_malloc(size_t n){return track(__real_malloc(n));}
void *__wrap_calloc(size_t n,size_t size){return track(__real_calloc(n,size));}
void __wrap_free(void *p){
    if(p)live-=malloc_usable_size(p);
    __real_free(p);
}
struct bc3_serial;
bc3_event __real_bc3_eval_serial(const struct bc3_serial *,const uint8_t *,size_t,uint64_t);
bc3_event __wrap_bc3_eval_serial(const struct bc3_serial *row,const uint8_t *data,size_t n,uint64_t until){
    uint64_t start=now();
    bc3_event e=__real_bc3_eval_serial(row,data,n,until);
    vm_ns+=now()-start;
    return e;
}
bc3_event __real_bc3_eval_bytes(const void *,const uint8_t *,size_t,uint64_t,uint64_t);
bc3_event __wrap_bc3_eval_bytes(const void *p,const uint8_t *data,size_t n,uint64_t fuel,uint64_t until){
    uint64_t start=now();
    bc3_event e=__real_bc3_eval_bytes(p,data,n,fuel,until);
    vm_ns+=now()-start;
    return e;
}
#endif

static void prepare(size_t count,int scenario){
    for(size_t i=0;i<count;i++){
        unsigned price=i%80+1;
        uint8_t row[]={70,66,1,1,1,2,price,0,141+price};
        if(scenario==2)row[8]^=1;
        size_t n=scenario==4?0:scenario==1?8:9;
        memcpy(payload+offsets[i],row,n);
        offsets[i+1]=offsets[i]+n;
    }
    uint8_t source[BC3_SOURCE_MAX+1];
    const char *digest="c1fba8185d5d7df092d98899e7c5843d250aa7498b646b9790203b9facd492e2";
    size_t n;
    if(scenario==5){
        static const char constant[]="module main;pub fn i32 evaluate(ref u8[] x){return 42;}";
        n=sizeof constant-1;
        memcpy(source,constant,n);
        digest="21535c432438d204350d17f4526dadd7f69f12f6679e4a30421519c4dd067551";
    }else{
        FILE *file=fopen("examples/packet-evaluate.brc","rb");
        CHECK(file);
        n=fread(source,1,sizeof source,file);
        CHECK(!ferror(file) && !fclose(file));
    }
    bc3_program p;
    bc3_event diag={0};
    uint64_t start=now();
    CHECK(!typed->compile_bytes(source,n,261,&p,&diag));
    /* Refuse to auto-approve changes to either the fixture or its profile. */
    CHECK(!memcmp(p.digest,digest,64));
    bc3_approval a={.generation=1,.fuel_ceiling=FUEL,.deadline_ceiling_ms=2000};
    memcpy(a.digest,p.digest,64);
    CHECK(!api->context(&ctx));
    CHECK(!api->plan(p.id,&a,scenario==3?1000000:FUEL,2000,&plan));
    CHECK(!api->release(p.id));
    printf("prepare %" PRIu64 " %.64s\n",now()-start,p.digest);
#ifdef BENCH_PROBE
    printf("heap %" PRIu64 " %" PRIu64 "\n",live,peak);
#endif
}

static void run(size_t count,int scenario,int bulk,unsigned chunk){
    bc3_limits limits={.total_fuel=count*(uint64_t)FUEL,.deadline_ms=60000,
        .workspace_bytes=64<<20,.output_bytes=count*sizeof(*batch),.workers=1,.chunk_rows=chunk};
    bc3_progress r={0};
#ifdef BENCH_PROBE
    allocated=vm_ns=0;
    peak=live;
    uint64_t retained=live;
#endif
    uint64_t start=now();
    if(bulk){
        CHECK(!sdk.bulk_bytes(ctx,plan,payload,offsets[count],offsets,count,&limits,batch,count,&r));
    }else{
        for(size_t i=0;i<count;i++){
            CHECK(!typed->eval_bytes(ctx,plan,payload+offsets[i],offsets[i+1]-offsets[i],single+i));
        }
    }
    uint64_t elapsed=now()-start;
    const bc3_event *events=bulk?batch:single;
    uint64_t fuel=0;
    for(size_t i=0;i<count;i++){
        int64_t expected=scenario==1?-2:scenario==2?-3:2*(int64_t)(i%80+1);
        if(scenario==4)expected=-1;
        if(scenario==5)expected=42;
        if(scenario==3)CHECK(events[i].error==8 && events[i].fuel_used<=1000000);
        else CHECK(!events[i].error && events[i].value==expected);
        fuel+=events[i].fuel_used;
    }
    if(bulk)CHECK(r.completed==count && r.workers==1 && r.fuel_used==fuel);
    printf("%s %" PRIu64 " %" PRIu64,bulk?"bulk":"single",elapsed,fuel);
#ifdef BENCH_PROBE
    CHECK(live==retained);
    printf(" %" PRIu64 " %" PRIu64 " %" PRIu64,vm_ns,allocated,peak-retained);
#endif
    puts("");
}

int main(int argc,char **argv){
    CHECK(argc==5);
    unsigned count=atoi(argv[1]), pairs=atoi(argv[2]), chunk=atoi(argv[3]), scenario=atoi(argv[4]);
    CHECK(count && count<=MAX_ROWS && pairs && pairs<=30 && chunk && chunk<=BC3_CHUNK_MAX && scenario<=5);
    CHECK(!bc_get_api_v3(3,sizeof sdk,api) && api->size==sizeof sdk);
    prepare(count,scenario);
    for(unsigned i=0;i<=pairs;i++){
        int first=i && !(i%2);
        run(count,scenario,first,chunk);
        run(count,scenario,!first,chunk);
        CHECK(!memcmp(single,batch,count*sizeof(*single)));
    }
    CHECK(!api->release(plan) && !api->release(ctx));
#ifdef BENCH_PROBE
    CHECK(!live);
#endif
    return 0;
}
