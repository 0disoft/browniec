#include "brownie_v6.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static bc6_api api;
static bc6_packet_contract contract={
    .base={.size=sizeof contract,.abi=6,.fuel_version=5,.target=1,
           .features=17,.wire=B6_PACKET,.input_bytes=30},
    .packet={2,3,6,14}
};
static const uint8_t rule[]=
    "rule observe(data: bytes): i32 {\n"
    "if data[1] == 2 { return i32(data[6]) + 256 * i32(data[7]) }\n"
    "if data[3] == 1 { return 100000 + i32(data[4]) + 256 * i32(data[5]) }\n"
    "return 100 * i32(data[8]) + i32(data[9]) }";
static const struct {
    const char *hex;
    unsigned value, error, field, offset;
} cases[]={
    {"0003010100",0,0,0,0},
    {"00050101011100",100,0,0,0},
    {"000b0101011106000102030405",106,0,0,0},
    {"000c010101110700010203040506",0,B6_BAD_LENGTH,8,6},
    {"00",0,B6_TRUNCATED,0,1},
    {"001f",0,B6_ABOVE_MAX,0,0},
    {"0000",0,B6_BELOW_MIN,0,0},
    {"000402010000",0,0,0,0},
    {"0006020101000000",100000,0,0,0},
    {"000602010134",0,B6_TRUNCATED,4,6},
    {"0006020101341200",104660,0,0,0},
    {"000401021234",4660,0,0,0},
    {"0003010300",0,B6_BAD_KIND,2,3},
    {"000402018000",0,B6_BAD_FLAGS,3,4},
    {"0003030100",0,B6_BAD_VERSION,1,2},
    {"0003010104",0,B6_BAD_COUNT,6,4},
    {"001e02010134120311060001020304051206060708090a0b13060c0d0e0f1011",104660,0,0,0},
    {"00060101011102aa0003010100",0,B6_PARENT_END,9,8},
    {"000501021234ff",0,B6_TRAILING,16,6},
    {"000801010211001202aa",0,B6_PARENT_END,12,10},
};
static unsigned compile(bc6_image **image) {
    return api.compile(rule,sizeof rule-1,&contract.base,image);
}
static size_t bytes(size_t i,uint8_t *dst) {
    const char *src=cases[i].hex;
    size_t n=strlen(src)/2;
    for (size_t j=0;j<n;j++) assert(sscanf(src+2*j,"%2hhx",dst+j)==1);
    return n;
}
/* Enumerate each legal packet/1 shape. Vary byte values independently
   from the decoder and compare every split with a one-call execution. */
static void shapes(bc6_plan *plan,void *mem,const bc6_approval *grant) {
    unsigned cases_run=0;
    uint64_t peak=0;
    for (unsigned mode=0;mode<3;mode++) {
        for (unsigned count=0,combinations=1;count<=4;count++,combinations*=7) {
            unsigned status=count==4;
            for (unsigned code=0;code<(status?1:combinations);code++) {
                uint8_t raw[32]={0,0,mode?2:1,status?2:1};
                size_t n=4;
                unsigned expected=0;
                if (mode) raw[n++]=mode-1;
                if (mode==2) {
                    raw[n++]=0x34;
                    raw[n++]=0x12;
                    expected=104660;
                }
                if (status) {
                    raw[n++]=0xab;
                    raw[n++]=0xcd;
                    expected=0xabcd;
                } else {
                    raw[n++]=count;
                    unsigned lengths=code,total=0;
                    for (unsigned i=0;i<count;i++,lengths/=7) {
                        unsigned length=lengths%7;
                        raw[n++]=17+i;
                        raw[n++]=length;
                        for (unsigned j=0;j<length;j++) raw[n++]=total++;
                    }
                    if (mode!=2) expected=100*count+total;
                }
                raw[1]=n-2;
                uint64_t fuel=0;
                for (size_t split=0;split<n;split++) {
                    bc6_session *s;
                    bc6_output out={0};
                    bc6_event e;
                    assert(!api.open(plan,mem,grant->memory,&s));
                    if (split) {
                        assert(!api.step(s,8,raw,split,0,&out,&e));
                        assert(e.progress==B6_NEED_INPUT && !e.produced && e.consumed==split);
                        assert(e.fuel_known && e.fuel_used<=grant->frame_fuel);
                    }
                    assert(!api.step(s,8,raw+split,n-split,1,&out,&e));
                    assert(e.produced==1 && out.tag==B6_VALUE && out.bits==expected && e.consumed==n-split);
                    if (!split) fuel=e.fuel_used;
                    assert(e.fuel_known && fuel==e.fuel_used && fuel<=grant->frame_fuel);
                    if (fuel>peak) peak=fuel;
                    api.close(s);
                }
                cases_run++;
            }
        }
    }
    assert(cases_run==1203);
    printf("PASS %u packet shapes, all splits, peak Fuel %llu of %llu\n",cases_run,
           (unsigned long long)peak,(unsigned long long)grant->frame_fuel);
}

static void stream_cases(void) {
    const uint8_t sum[]="rule total(data: bytes): i32 { return sum(i32, data) }";
    bc6_packet_contract raw=contract;
    raw.base.wire=B6_STREAM;
    raw.base.features|=BC6_STREAM_FEATURE;
    bc6_image *im;
    bc6_proof proof;
    assert(!api.compile(sum,sizeof sum-1,&raw.base,&im));
    assert(!api.inspect(im,&proof));
    bc6_approval grant={.size=sizeof grant,.abi=6,.generation=1,.frames=1,.feeds=40,
        .deadline_ms=3000,.frame_fuel=proof.frame_fuel,.total_fuel=proof.frame_fuel,
        .memory=proof.session_bytes};
    memcpy(grant.digest,proof.digest,64);
    bc6_plan *plan;
    assert(!api.approve(im,&grant,&plan));
    void *mem=malloc(grant.memory);
    for (size_t i=0;i<sizeof cases/sizeof *cases;i++) {
        uint8_t buf[64];
        size_t n=bytes(i,buf);
        unsigned expected=0;
        for (size_t j=2;j<n;j++) expected+=buf[j];
        uint64_t fuel=0;
        for (unsigned fragmented=0;fragmented<2;fragmented++) {
            bc6_session *session;
            assert(!api.open(plan,mem,grant.memory,&session));
            bc6_event e;
            bc6_output out={0};
            unsigned rc=0;
            for (size_t j=0;j<n && !rc && !out.tag;) {
                size_t count=fragmented?1:n;
                rc=api.step(session,1,buf+j,count,j+count==n,&out,&e);
                assert(e.consumed<=count && (rc || e.consumed));
                j+=e.consumed;
            }
            if (cases[i].error) {
                assert(rc==B6_INPUT && e.error==cases[i].error && !e.produced);
                assert(e.relative_offset==cases[i].offset && e.field_index==cases[i].field);
            } else assert(!rc && e.produced && out.bits==expected);
            assert(e.fuel_known && e.fuel_used<=grant.frame_fuel);
            if (fragmented) assert(fuel==e.fuel_used);
            fuel=e.fuel_used;
            api.close(session);
        }
    }
    free(mem);
    api.drop_plan(plan);
    api.drop_image(im);
}

int main(void) {
    assert(!bc_get_api_v6(6,sizeof api,&api) && (api.features&BC6_PACKET_FEATURE));
    bc6_image *im;
    stream_cases();
    bc6_packet saved=contract.packet;
    const bc6_packet invalid[]={{2,UINT32_MAX,6,14},{3,3,6,14},
        {2,3,UINT32_MAX,14},{2,3,6,13},{2,0,6,5}};
    for (size_t i=0;i<sizeof invalid/sizeof *invalid;i++) {
        contract.packet=invalid[i];
        assert(compile(&im)==B6_ARGUMENT && !im);
    }
    contract.packet=saved;
    assert(!compile(&im));
    bc6_proof proof;
    assert(!api.inspect(im,&proof));
    bc6_approval a={.size=sizeof a,.abi=6,.generation=8,.frames=2,.feeds=40,
        .deadline_ms=3000,.frame_fuel=proof.frame_fuel,.total_fuel=2*proof.frame_fuel,
        .memory=proof.session_bytes};
    memcpy(a.digest,proof.digest,64);
    bc6_plan *p;
    a.frame_fuel--; assert(api.approve(im,&a,&p)==B6_LIMIT); a.frame_fuel++;
    a.total_fuel--; assert(api.approve(im,&a,&p)==B6_LIMIT); a.total_fuel++;
    a.memory--; assert(api.approve(im,&a,&p)==B6_LIMIT); a.memory++;
    assert(!api.approve(im,&a,&p));
    bc6_image *other;
    contract.packet=(bc6_packet){2,1,6,8};
    assert(!compile(&other));
    bc6_plan *wrong;
    assert(api.approve(other,&a,&wrong)==B6_DENIED);
    api.drop_image(other);
    void *mem=malloc(a.memory);
    bc6_session *s;
    uint8_t buf[64];
    bc6_event e;
    bc6_output out;
    for (size_t i=0;i<20;i++) {
        size_t n=bytes(i,buf);
        assert(!api.open(p,mem,a.memory,&s));
        out=(bc6_output){99,0,0};
        if (i==4) {
            assert(!api.step(s,8,buf,n,0,&out,&e) && e.progress==B6_NEED_INPUT);
            n=0;
        }
        unsigned rc=api.step(s,8,buf,n,1,&out,&e);
        assert(e.fuel_known && e.fuel_used<=a.frame_fuel);
        if (cases[i].error) {
            assert(rc==B6_INPUT && e.guest==B6_INVALID && !e.produced && out.tag==99);
            assert(e.error==cases[i].error && e.field_index==cases[i].field);
            assert(e.relative_offset==cases[i].offset && e.absolute_offset==cases[i].offset);
            if (i==9 || i==17 || i==19) assert(e.required==2 && e.available==1);
            if (i==17) assert(e.consumed==7 && !memcmp(buf+8,"\0\3\1\1\0",5));
        } else {
            assert(!rc && e.produced && e.consumed==n && out.bits==cases[i].value);
        }
        api.close(s);
    }
    shapes(p,mem,&a);
    size_t n=bytes(16,buf);
    uint64_t fuel=0;
    for (size_t split=0;split<n;split++) {
        assert(!api.open(p,mem,a.memory,&s));
        assert(!api.step(s,8,buf,split,0,NULL,&e) && e.progress==B6_NEED_INPUT);
        assert(!api.step(s,8,buf+split,n-split,1,NULL,&e) && e.progress==B6_NEED_OUTPUT);
        assert(!api.step(s,8,NULL,0,0,&out,&e) && e.produced && out.bits==104660);
        if (!split) fuel=e.fuel_used;
        assert(e.fuel_used==fuel && fuel<=proof.frame_fuel);
        api.close(s);
    }
    size_t first=bytes(11,buf);
    n=first+bytes(9,buf+first);
    assert(!api.open(p,mem,a.memory,&s));
    assert(!api.step(s,8,buf,n,1,&out,&e) && e.consumed==first && out.bits==4660);
    assert(api.step(s,8,buf+first,n-first,1,&out,&e)==B6_INPUT);
    assert(!e.produced && out.bits==4660 && e.frame_index==1 && e.absolute_offset==12);
    api.close(s);
    free(mem); api.drop_plan(p); api.drop_image(im);
    /* Verify the complete projection, including a zero byte and a zero-length item. */
    const uint8_t projection[]="rule projection(data: bytes): i32 { return i32(data[8]) * 100000 + i32(data[9]) * 1000 + i32(data[12]) * 100 + i32(data[17]) }";
    contract.packet=saved;
    assert(!api.compile(projection,sizeof projection-1,&contract.base,&im));
    assert(!api.inspect(im,&proof));
    memcpy(a.digest,proof.digest,64);
    a.frame_fuel=proof.frame_fuel; a.total_fuel=2*a.frame_fuel; a.memory=proof.session_bytes;
    assert(!api.approve(im,&a,&p));
    mem=malloc(a.memory);
    const size_t fixtures[]={1,2,16};
    const uint64_t values[]={100000,106005,318005};
    for (size_t j=0;j<3;j++) {
        n=bytes(fixtures[j],buf);
        assert(!api.open(p,mem,a.memory,&s));
        assert(!api.step(s,8,buf,n,1,&out,&e) && out.bits==values[j]);
        api.close(s);
    }
    free(mem); api.drop_plan(p); api.drop_image(im);
    puts("PASS packet T01-T20, T25-T26, T17 splits and frame-relative errors");
}
