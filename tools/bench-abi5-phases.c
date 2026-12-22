/* Linux AMD64. Compile the diagnostic variant separately from timing. */
#define _POSIX_C_SOURCE 200809L
#include "brownie_v5.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

#ifdef NDEBUG
#error The benchmark requires its result checks
#endif

static bc5_api api;
static bc5_analysis_v3 analysis;
static uint8_t bytes[BC5_INPUT_MAX];
static const uint64_t x=41;

#ifdef COUNT_IMPORTS
/* Single-threaded glibc process. Count only calls inside a marked phase.
   Track requested sizes through free, even across phase boundaries. */
extern void *__libc_malloc(size_t);
extern void *__libc_calloc(size_t,size_t);
extern void __libc_free(void *);
static struct { void *ptr; size_t size; } blocks[256];
static size_t live,peak,allocs,copied;
static int active;
static void *track(void *ptr,size_t n){
    if(active && ptr){
        size_t i=0;
        while(i<256 && blocks[i].ptr)i++;
        assert(i<256);
        blocks[i].ptr=ptr;
        blocks[i].size=n;
        allocs++;
        live+=n;
        if(live>peak)peak=live;
    }
    return ptr;
}
void *malloc(size_t n){return track(__libc_malloc(n),n);}
void *calloc(size_t n,size_t m){return track(__libc_calloc(n,m),n*m);}
void free(void *ptr){
    if(ptr)for(size_t i=0;i<256;i++)if(blocks[i].ptr==ptr){
        live-=blocks[i].size;
        blocks[i].ptr=NULL;
        break;
    }
    __libc_free(ptr);
}
void *memcpy(void *dest,const void *src,size_t n){
    if(active)copied+=n;
    return memmove(dest,src,n);
}
void *__memcpy_chk(void *dest,const void *src,size_t n,size_t capacity){
    assert(n<=capacity);
    return memcpy(dest,src,n);
}
#define SAMPLES 1
static void begin(void){
    peak=live;
    allocs=copied=0;
    active=1;
}
static void end(const char *phase,unsigned i){
    active=0;
    printf("%s,%u,%zu,%zu,%zu,%zu\n",phase,i,allocs,peak,live,copied);
}
#else
#define SAMPLES 201
static uint64_t start;
static uint64_t now(void){
    struct timespec t;
    assert(!clock_gettime(CLOCK_MONOTONIC_RAW,&t));
    return t.tv_sec*UINT64_C(1000000000)+t.tv_nsec;
}
static void begin(void){start=now();}
static void end(const char *phase,unsigned i){
    uint64_t ns=now()-start;
    printf("%s,%u,%llu\n",phase,i,(unsigned long long)ns);
}
#endif

static bc5_image *compile(const char *src,bc5_approval *grant,unsigned i,const char *name){
    bc5_image *image;
    bc5_descriptor desc;
    bc5_result error;
    size_t n=strlen(src);
    begin();
    uint32_t status=api.compile((const uint8_t*)src,n,&image,&desc,&error);
    end(name,i);
    assert(!status);
    memcpy(grant->digest,desc.digest,64);
    return image;
}

static void scalar(void){
    const char *src="rule inc(x: i64): i64 { return x + 1 }";
    bc5_approval grant={.generation=1,.limits={1000,5000,8}};
    bc5_range range={0,0,100};
    for(unsigned i=0;i<SAMPLES;i++){
        bc5_image *image=compile(src,&grant,i,"compile");
        bc5_plan *normal,*bounded;
        bc5_result e;
        begin();
        uint32_t status=api.approve(image,&grant,&normal);
        end("approve",i);
        assert(!status);
        for(int j=0;j<2;j++){
            begin();
            status=api.execute(normal,&grant.limits,(const uint8_t*)&x,8,&e);
            end(j?"repeat":"first",i);
            assert(!status && e.outcome==BC5_RETURN && e.value==42 && e.fuel_used==5);
        }
        begin();
        status=analysis.approve_ranges(image,&grant,&range,1,&bounded);
        end("approve_range",i);
        assert(!status);
        const uint64_t outside=101;
        begin();
        status=api.execute(bounded,&grant.limits,(const uint8_t*)&outside,8,&e);
        end("range_denied",i);
        assert(status==BC5_DENIED);
        api.drop_plan(normal);
        api.drop_plan(bounded);
        api.drop_image(image);
    }
}

static void paired(void){
    bc5_approval grant={.generation=1,.limits={1000,5000,8}};
    bc5_image *small=compile("rule f(x: i64): i64 { return x + x }",&grant,0,"compile_add");
    bc5_plan *p[3];
    begin();
    assert(!api.approve(small,&grant,p));
    end("approve_add",0);
    bc5_range r={0,0,100};
    begin();
    assert(!analysis.approve_ranges(small,&grant,&r,1,p+1));
    end("approve_add_range",0);
    bc5_image *large=compile("rule f(x: i64): i64 { return x+x+x+x+x+x+x+x+x+x }",&grant,0,"compile_chain");
    begin();
    assert(!api.approve(large,&grant,p+2));
    end("approve_chain",0);
    const char *names[]={"add","range","chain"};
    for(unsigned i=0;i<SAMPLES;i++)for(unsigned j=0;j<3;j++){
        unsigned k=(i+j)%3;
        bc5_result e;
        begin();
        for(unsigned n=0;n<4096;n++){
            assert(!api.execute(p[k],&grant.limits,(const uint8_t*)&x,8,&e));
        }
        end(names[k],i);
        assert(e.outcome==BC5_RETURN && e.value==(k==2?410:82));
    }
    for(int k=0;k<3;k++)api.drop_plan(p[k]);
    api.drop_image(small);
    api.drop_image(large);
}

static void packet(void){
    bc5_approval grant={.generation=1,.limits={BC5_FUEL_MAX,5000,sizeof bytes}};
    bc5_image *image=compile("rule sum_bytes(p: bytes): i64 { return sum(i64,p) }",&grant,0,"compile_sum");
    bc5_plan *plan;
    bc5_proof proof;
    assert(!bc5_analyze(image,sizeof bytes,&proof));
    begin();
    assert(!api.approve(image,&grant,&plan));
    end("approve_sum",0);
    for(size_t i=0;i<sizeof bytes;i++)bytes[i]=(uint8_t)i;
    unsigned modes[]={1,16,32,0};
    const char *names[]={"sum_scalar","sum_16","sum_32","sum_auto"};
    uint64_t fuel=0;
    for(unsigned i=0;i<SAMPLES;i++)for(unsigned j=0;j<4;j++){
        unsigned k=(j+i)%4;
        if(modes[k]>proof.max_lane_bytes && modes[k]>1)continue;
        bc5_result e;
        begin();
        uint32_t status=bc5_execute_mode(modes[k],plan,&grant.limits,bytes,sizeof bytes,&e);
        end(names[k],i);
        assert(!status && e.outcome==BC5_RETURN && e.value==133693440);
        if(!fuel)fuel=e.fuel_used;
        assert(e.fuel_used==fuel);
    }
#ifdef COUNT_IMPORTS
    bc5_stream_v1 stream;
    assert(!bc5_query_extension(BC5_EXT_STREAM,1,sizeof stream,&stream));
    static uint8_t frame[4+sizeof bytes];
    uint32_t size=sizeof bytes;
    memcpy(frame,&size,4);
    memcpy(frame+4,bytes,size);
    for(int split=0;split<2;split++){
        bc5_stream *handle;
        bc5_progress progress;
        bc5_result result;
        size_t cut=split?4+size/2:0;
        begin();
        assert(!stream.open(plan,&grant.limits,&handle));
        end("stream_open",split);
        begin();
        if(cut){
            assert(!stream.feed(handle,frame,cut,0,&result,1,&progress));
            assert(progress.consumed==cut && !progress.produced);
        }
        assert(!stream.feed(handle,frame+cut,sizeof frame-cut,1,&result,1,&progress));
        end(split?"split_body":"whole_body",0);
        assert(progress.produced==1 && progress.state==BC5_COMPLETE);
        assert(result.value==133693440 && result.fuel_used==fuel);
        stream.close(handle);
    }
#endif
    api.drop_plan(plan);
    api.drop_image(image);
}

int main(void){
    assert(!bc_get_api_v5(5,sizeof api,&api));
    assert(!bc5_query_extension(BC5_EXT_ANALYSIS,3,sizeof analysis,&analysis));
#ifdef COUNT_IMPORTS
    puts("phase,sample,allocations,peak_bytes,live_bytes,copy_bytes");
#else
    puts("phase,sample,ns");
    for(unsigned i=0;i<SAMPLES;i++){begin();end("clock",i);}
#endif
    scalar();
    paired();
    packet();
#ifdef COUNT_IMPORTS
    assert(!live);
#endif
}
