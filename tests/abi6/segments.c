#define _GNU_SOURCE
#include <dlfcn.h>
#include "brownie_v6.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

static bc6_api api,legacy;
static bc6_segment_api seg;
static bc6_image *image;
static bc6_plan *plan;
static bc6_proof proof;
static unsigned char source[1024],data[1048576+32];
static size_t bytes;
static void *memory;
static bc6_session *s;
static bc6_output out;
static bc6_event e;
static bc6_segment_stats stats;
static void prepare(unsigned n) {
    bc6_contract c={.size=sizeof c,.abi=6,.target=1,.fuel_version=5,
        .features=1,.wire=B6_FIXED,.input_bytes=n};
    assert(!api.compile(source,bytes,&c,&image));
    assert(!api.inspect(image,&proof));
    bc6_approval a={.size=sizeof a,.abi=6,.generation=9,.frame_fuel=proof.frame_fuel,
        .total_fuel=proof.frame_fuel,.memory=proof.session_bytes,.frames=1,
        .feeds=1024,.deadline_ms=5000};
    memcpy(a.digest,proof.digest,64);
    a.frame_fuel--;
    assert(api.approve(image,&a,&plan)==B6_LIMIT);
    a.frame_fuel++;
    assert(!api.approve(image,&a,&plan));
    memory=malloc(proof.session_bytes);
    assert(memory);
}
static void start(void) {
    assert(!api.open(plan,memory,proof.session_bytes,&s));
    out=(bc6_output){.tag=99};
}
static void finish(void) {
    free(memory);
    api.drop_plan(plan);
    api.drop_image(image);
}
static unsigned feed(const uint8_t *p,size_t n,int final,int mode,int publish) {
    if (mode<0) return api.step(s,9,p,n,final,publish?&out:NULL,&e);
    return seg.step(s,9,p,n,final,publish?&out:NULL,&e,mode,&stats);
}
static void compare(uint8_t *p,unsigned n,unsigned split,int mode,int second) {
    start();
    assert(!feed(p,split,0,-1,1));
    bc6_event first=e;
    unsigned rc=feed(p+split,n-split,1,-1,1);
    bc6_event last=e;
    bc6_output expected=out;
    api.close(s);
    start();
    assert(!feed(p,split,0,mode,1) && !memcmp(&first,&e,sizeof e));
    if (split) p[split-1]^=255; /* The first borrow is dead. */
    unsigned actual=feed(p+split,n-split,1,second,1);
    if (split) p[split-1]^=255;
    if (actual!=rc || memcmp(&e,&last,sizeof e) || memcmp(&out,&expected,sizeof out)) {
        fprintf(stderr,"tag=%u n=%u split=%u mode=%d,%d status=%u/%u fuel=%lu/%lu value=%lu/%lu\n",
            p[0],n,split,mode,second,actual,rc,e.fuel_used,last.fuel_used,out.bits,expected.bits);
        abort();
    }
    api.close(s);
}
static void boundary(void) {
    prepare(257);
    data[0]=2;
    start();
    assert(!feed(data,257,1,-1,1));
    uint64_t expected=out.bits,cost=e.fuel_used;
    api.close(s);
    start();
    for (unsigned i=0;i<257;i++) {
        uint8_t byte=data[i];
        assert(!feed(&byte,1,i==256,3,0));
        assert(!e.produced && !stats.vector_bytes);
    }
    assert(e.progress==B6_NEED_OUTPUT && out.tag==99);
    assert(!feed(NULL,0,1,3,1) && e.produced && out.bits==expected && e.fuel_used==cost);
    assert(feed(NULL,0,1,3,1)==B6_STOPPED && !e.produced);
    api.close(s);
    for (unsigned mode=0;mode<6;mode++) {
        start();
        assert(!feed(data,257,1,mode,1) && out.bits==expected && e.fuel_used==cost);
        assert(stats.vector_bytes+stats.scalar_bytes==256);
        assert(stats.vector_bytes==((mode&1)?256:0));
        assert(stats.copied==((mode&2)?1:257));
        assert(stats.copied+stats.borrowed==257);
        api.close(s);
        start();
        assert(!feed(data,256,0,mode,1) && !api.cancel(s));
        assert(feed(data+256,1,1,mode,1)==B6_CANCELLED && !e.produced && out.tag==99 && !e.fuel_used);
        api.close(s);
        start();
        assert(!feed(data,257,1,mode,0) && !api.cancel(s));
        assert(feed(NULL,0,1,mode,1)==B6_CANCELLED && !e.produced && out.tag==99 && e.fuel_used==cost-1);
        api.close(s);
        start();
        assert(!feed(data,128,0,mode,1));
        assert(feed(data+128,128,1,mode,1)==B6_INPUT && !e.produced && e.available==256);
        api.close(s);
    }
    start();
    assert(!feed(data,256,0,3,1));
    assert(seg.step(s,8,data+256,1,1,&out,&e,3,&stats)==B6_STALE && !e.produced);
    api.close(s);
    start();
    assert(!feed(data,256,0,3,1));
    assert(!api.revoke(image,9));
    assert(feed(data+256,1,1,3,1)==B6_STALE && !e.produced);
    api.close(s);
    finish();
    source[bytes++]=' ';
    prepare(257);
    start();
    assert(feed(data,257,1,3,1)==B6_UNSUPPORTED);
    assert(!feed(data,257,1,-1,1) && out.bits==expected);
    api.close(s);
    finish();
    bytes--;
}
static void matrix(void) {
    for (unsigned n=257;n<=288;n++) {
        prepare(n);
        for (unsigned align=0;align<32;align++) {
            uint8_t *p=data+align;
            for (unsigned tag=1;tag<=2;tag++) {
                p[0]=tag;
                for (unsigned split=0;split<n;split++) compare(p,n,split,3,3);
                for (int mode=-1;mode<=5;mode++) compare(p,n,n/2,3,mode);
                compare(p,n,align+1,5,3);
            }
            p[0]=3;
            compare(p,n,align,3,3);
        }
        finish();
    }
    for (unsigned n=1;n<=128;n++) {
        prepare(n);
        data[0]=1;
        compare(data,n,n/2,3,3);
        assert(!stats.vector_bytes && !stats.borrowed);
        finish();
    }
}
static uint64_t now(void) {
    struct timespec ts;
    assert(!clock_gettime(CLOCK_MONOTONIC,&ts));
    return ts.tv_sec*UINT64_C(1000000000)+ts.tv_nsec;
}
static void bench(unsigned n,unsigned count) {
    prepare(n);
    data[0]=2;
    start();
    assert(!feed(data,n,1,-1,1));
    uint64_t total=out.bits,cost=e.fuel_used;
    api.close(s);
    bc6_api current=api;
    bc6_image *current_image=image,*old_image=NULL;
    bc6_plan *current_plan=plan,*old_plan=NULL;
    void *current_memory=memory,*old_memory=NULL;
    bc6_proof current_proof=proof;
    if (legacy.compile) {
        api=legacy;
        prepare(n);
        old_image=image;
        old_plan=plan;
        old_memory=memory;
        assert(!memcmp(proof.digest,current_proof.digest,64) &&
               proof.session_bytes==current_proof.session_bytes && proof.frame_fuel==current_proof.frame_fuel);
    }
    int modes=legacy.compile?7:6;
    for (unsigned pair=0;pair<=40;pair++) for (int i=0;i<modes;i++) {
        int mode=(pair%2?i:modes-1-i);
        api=mode==6?legacy:current;
        plan=mode==6?old_plan:current_plan;
        memory=mode==6?old_memory:current_memory;
        unsigned copied=0,vector=0;
        uint64_t start_ns=now();
        start();
        unsigned pos=0;
        for (unsigned j=1;j<=count;j++) {
            unsigned end=(uint64_t)n*j/count;
            assert(!feed(data+pos,end-pos,j==count,mode==6?-1:mode==4?0:mode,1));
            copied+=mode==6?end-pos:stats.copied;
            if (mode!=6) vector+=stats.vector_bytes;
            pos=end;
        }
        uint64_t elapsed=now()-start_ns;
        assert(e.produced && out.bits==total && e.fuel_used==cost);
        api.close(s);
        if (pair) printf("%u,%u,%u,%d,%lu,%u,%u\n",n,count,pair,mode,elapsed,copied,vector);
    }
    if (old_plan) {
        legacy.drop_plan(old_plan);
        legacy.drop_image(old_image);
        free(old_memory);
    }
    api=current;
    plan=current_plan;
    image=current_image;
    memory=current_memory;
    finish();
}
int main(int argc,char **argv) {
    assert(argc>=2 && argc<=4);
    FILE *f=fopen(argv[1],"rb");
    assert(f);
    bytes=fread(source,1,sizeof source,f);
    assert(bytes && bytes<sizeof source && !fclose(f));
    assert(!bc_get_api_v6(6,sizeof api,&api));
    assert(!bc_get_segments_v1(1,sizeof seg,&seg));
    for (size_t i=0;i<sizeof data;i++) data[i]=(i*17+i/19)&255;
    if (argc==4) {
        void *handle=dlmopen(LM_ID_NEWLM,argv[3],RTLD_NOW|RTLD_LOCAL);
        assert(handle);
        uint32_t (*get)(uint32_t,size_t,bc6_api *)=dlsym(handle,"bc_get_api_v6");
        assert(get && !get(6,sizeof legacy,&legacy));
    }
    if (argc>=3) {
        assert(!strcmp(argv[2],"--bench"));
        puts("bytes,parts,pair,mode,ns,copied,vector");
        for (unsigned n=65537;n<=524289;n=2*n-1) {
            bench(n,1);
            bench(n,17);
        }
        bench(1048575,17);
        return 0;
    }
    boundary();
    matrix();
    puts("PASS tagged record segments, all alignments, tails, splits, errors and cancellation");
}
