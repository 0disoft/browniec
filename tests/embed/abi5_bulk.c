#define _POSIX_C_SOURCE 200809L
#include "brownie_v5.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

static bc5_api api;
static uint8_t data[BC5_INPUT_MAX+1];
static const unsigned modes[]={1,16,32,0};

static void same(bc5_result a,bc5_result b){
    assert(a.value==b.value && a.fuel_used==b.fuel_used && a.offset==b.offset);
    assert(a.generation==b.generation && a.outcome==b.outcome && a.error==b.error);
    assert(!strcmp(a.reason,b.reason));
}

static void check(const char *src,int benchmark){
    bc5_image *im;
    bc5_descriptor d;
    bc5_result e;
    assert(!api.compile((const uint8_t *)src,strlen(src),&im,&d,&e));
    bc5_approval grant={.generation=1,.limits={BC5_FUEL_MAX,5000,BC5_INPUT_MAX}};
    memcpy(grant.digest,d.digest,64);
    bc5_plan *plan;
    assert(!api.approve(im,&grant,&plan));
    bc5_proof proof;
    assert(!bc5_analyze(im,BC5_INPUT_MAX,&proof));
    assert(proof.reductions==1 && proof.fuel_upper<=BC5_FUEL_MAX);
    assert(bc5_execute_mode(8,plan,&grant.limits,data,0,&e)==BC5_ARGUMENT);
    size_t sizes[]={0,1,2,3,4,15,16,17,20,31,32,33,36,63,64,65,255,256,257,4097,BC5_INPUT_MAX};
    for(size_t i=0;i<sizeof sizes/sizeof *sizes;i++){
        size_t n=sizes[i];
        const uint8_t *row=data+1;
        assert(!bc5_analyze(im,n,&proof));
        bc5_result ref;
        assert(!bc5_execute_mode(1,plan,&grant.limits,row,n,&ref));
        assert(ref.fuel_used<=proof.fuel_upper);
        uint64_t budgets[]={1,ref.fuel_used-1,ref.fuel_used,BC5_FUEL_MAX};
        for(unsigned j=0;j<4;j++){
            bc5_limits limit=grant.limits;
            limit.fuel=budgets[j];
            assert(!bc5_execute_mode(1,plan,&limit,row,n,&e));
            if(j==1)assert(e.outcome==BC5_TRAP && e.error==8);
            if(j==2)same(ref,e);
            for(unsigned k=1;k<4;k++){
                if(modes[k]>proof.max_lane_bytes)continue;
                bc5_result got;
                assert(!bc5_execute_mode(modes[k],plan,&limit,row,n,&got));
                same(e,got);
            }
        }
    }
    if(benchmark){
        for(unsigned k=0;k<4;k++){
            if(modes[k]>proof.max_lane_bytes)continue;
            struct timespec start,stop;
            clock_gettime(CLOCK_MONOTONIC,&start);
            for(unsigned i=0;i<100;i++){
                assert(!bc5_execute_mode(modes[k],plan,&grant.limits,data,65536,&e));
                assert(!e.outcome && e.value==8355840);
            }
            clock_gettime(CLOCK_MONOTONIC,&stop);
            double ns=(stop.tv_sec-start.tv_sec)*1e9+stop.tv_nsec-start.tv_nsec;
            printf("64 KiB sum mode %u: %.1f us/call, fuel %llu\n",modes[k],ns/1e5,
                   (unsigned long long)e.fuel_used);
        }
    }
    api.drop_plan(plan);
    api.drop_image(im);
}

/* Independent packed-field oracle, including non-aligned slices, signed
   extrema, dense SIMD lanes, scalar tails and incomplete records. */
static void projection(const char *wire,const char *kind,unsigned width,int big,int sign,unsigned pad,unsigned tail){
    const char *ops[]={"sum","min","max","count","find"};
    const int64_t high=(INT64_C(1)<<(8*width-sign))-1;
    const int64_t low=sign?-high-1:0;
    const int64_t needle=sign?-1:7;
    const int64_t samples[]={high,low,needle,needle,0,1};
    const unsigned stride=width+pad+tail;
    uint8_t packet[1+65*64]={0};
    memset(packet,0xa5,sizeof packet);
    for(unsigned j=0;j<65;j++){
        uint64_t value=(uint64_t)samples[j%6];
        for(unsigned k=0;k<width;k++)
            packet[1+j*stride+pad+k]=(uint8_t)(value>>(8*(big?width-1-k:k)));
    }
    char prefix[1024]="layout P {\n";
    for(unsigned j=0;j<pad;j++)sprintf(prefix+strlen(prefix),"a%u: u8\n",j);
    char suffix[128]="";
    for(unsigned j=0;j<tail;j++)sprintf(suffix+strlen(suffix),"\nb%u: u8",j);
    for(unsigned op=0;op<5;op++){
        char src[1400];
        snprintf(src,sizeof src,"%sv: %s%s }\nrule agg(x: bytes): %s { return %s(%srecords[P](x[1..x.len]).v%s) }",
            prefix,wire,suffix,op==0?"i64":op<3?kind:"index",ops[op],op==0?"i64, ":"",
            op<3?"":sign?", -1":", 7");
        bc5_descriptor d;
        bc5_image *im;
        bc5_result e;
        uint32_t status=api.compile((const uint8_t *)src,strlen(src),&im,&d,&e);
        if(status)fprintf(stderr,"error %u at %lu in %s\n",e.error,e.offset,src);
        assert(!status);
        bc5_approval grant={.generation=1,.limits={BC5_FUEL_MAX,5000,sizeof packet}};
        memcpy(grant.digest,d.digest,64);
        bc5_plan *plan;
        assert(!api.approve(im,&grant,&plan));
        for(unsigned n=0;n<=65;n++){
            size_t length=1+n*stride;
            int64_t expected=op==1?high:op==2?low:op==4?n:0;
            for(unsigned j=0;j<n;j++){
                int64_t x=samples[j%6];
                if(op==0)expected+=x;
                if(op==1 && x<expected)expected=x;
                if(op==2 && x>expected)expected=x;
                if(op==3 && x==needle)expected++;
                if(op==4 && x==needle){expected=j;break;}
            }
            bc5_proof proof;
            assert(!bc5_analyze(im,length,&proof));
            assert(proof.reductions==1 && proof.field_sums==(op==0) && proof.compare_masks==(op>=3));
            assert(!bc5_execute_mode(1,plan,&grant.limits,packet,length,&e));
            if(!n && (op==1 || op==2))assert(e.error==14);
            else assert(!e.outcome && e.value==(uint64_t)expected);
            assert(e.fuel_used<=proof.fuel_upper);
            for(unsigned k=1;k<4;k++){
                if(modes[k]>proof.max_lane_bytes)continue;
                bc5_result got;
                assert(!bc5_execute_mode(modes[k],plan,&grant.limits,packet,length,&got));
                same(e,got);
            }
            if(stride>1 && n){
                assert(!api.execute(plan,&grant.limits,packet,length-1,&e));
                assert(e.error==14);
            }
        }
        api.drop_plan(plan);
        api.drop_image(im);
    }
}

int main(int argc,char **argv){
    assert(!bc_get_api_v5(5,sizeof api,&api));
    for(unsigned w=1;w<=4;w*=2){
        for(int sign=0;sign<=1;sign++){
            for(int big=0;big<=(w>1);big++){
                char kind[8],wire[16];
                snprintf(kind,sizeof kind,"%c%u",sign?'i':'u',8*w);
                snprintf(wire,sizeof wire,"%s%s",kind,w==1?"":big?"be":"le");
                projection(wire,kind,w,big,sign,0,0);
                projection(wire,kind,w,big,sign,1,0);
                projection(wire,kind,w,big,sign,64-w,0);
            }
        }
    }
    for(unsigned offset=0;offset<=4;offset++)
        projection("i32le","i32",4,0,1,offset,4-offset);
    puts("PASS projected field oracle across 11550 type, stride, operation and length cases");
    check("layout P { v: i16be } rule s(x: bytes): index { return find(records[P](x).v, -1) }",0);
    check("layout P { v: i32le } rule s(x: bytes): i64 { return sum(i64, records[P](x).v) }",0);
    for(size_t i=0;i<sizeof data;i++)data[i]=(uint8_t)(i*73);
    check("layout P { id: u16le\nv: i32le\nflags: u16be } rule s(x: bytes): i64 { return sum(i64, records[P](x).v) }",0);
    check("rule s(x: bytes): i32 { return sum(i32,x) }",argc==2 && !strcmp(argv[1],"--bench"));
    check("rule s(x: bytes): i64 { return sum(i64,x[1..x.len]) }",0);
    check("rule s(x: bytes): u8 { return min(x) }",0);
    check("rule s(x: bytes): u8 { return max(x) }",0);
    check("rule s(x: bytes): index { return count(x, 0) }",0);
    check("rule s(x: bytes): index { return find(x, 0) }",0);
    check("rule s(x: bytes): bool { return all_equal(x, 73) }",0);
    check("rule s(x: bytes): bool { return equal(x[0..x.len], x) }",0);
    check("rule s(x: bytes): bool { return equal(x[0..32],x[1..33]) }",0);
    check("layout P { v: u16le } rule s(x: bytes): i64 { return sum(i64, records[P](x).v) }",0);
    check("layout P { a: u8\nv: u16be\nb: u8 } rule s(x: bytes): i64 { return sum(i64, records[P](x).v) }",0);
    check("layout P { a: u16be\nv: u16le } rule s(x: bytes): i64 { return sum(i64, records[P](x).v) }",0);
    check("layout P { v: u16be\nb: u16le } rule s(x: bytes): i64 { return sum(i64, records[P](x).v) }",0);
    memset(data,255,sizeof data);
    check("layout P { v: u16be } rule s(x: bytes): i64 { return sum(i64, records[P](x).v) }",0);
    memset(data,73,sizeof data);
    check("rule s(x: bytes): bool { return all_equal(x,73) }",0);
    check("rule s(x: bytes): index { return count(x,73) }",0);
    puts("PASS scalar, supported vector widths and auto, tails, fuel and offsets");
}
