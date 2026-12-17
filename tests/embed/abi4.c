#include "brownie_v4.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <pthread.h>
#include <time.h>
#ifndef BC4_BENCH_CLOCK
#define BC4_BENCH_CLOCK CLOCK_MONOTONIC
#endif

static bc4_api api;
static bc4_handle d;
static bc4_handle compile(const char *source,bc4_signature sig,bc4_descriptor *desc){
    bc4_handle h=NULL;
    bc4_result e={0};
    unsigned status=api.compile(&sig,(const uint8_t*)source,strlen(source),&h,&e);
    if(status)fprintf(stderr,"compile %u error %u at %lu\n",status,e.error,e.offset);
    assert(!status && !api.describe(h,desc) && desc->cost_revision==3);
    return h;
}
static bc4_approval grant(bc4_descriptor info){
    bc4_approval a={.generation=1,.fuel=BC4_FUEL_MAX,.deadline_ms=5000,
                    .workspace_bytes=info.workspace_bytes,.input_bytes=info.signature.max_bytes};
    memcpy(a.digest,info.digest,64);
    return a;
}
static bc4_limits limits={BC4_FUEL_MAX,5000,4,0};
static void *cancel_other(void *h){
    assert(!api.cancel(h));
    return NULL;
}
static void scalar(void){
    const char *s="module main;fn i32 evaluate(i32 x){if(x<3){return 7;}return x+5;}";
    bc4_descriptor desc,second;
    bc4_signature sig={BC4_I32,BC4_I32,4,BC4_SOURCE};
    bc4_handle h=compile(s,sig,&desc), h2=compile(s,sig,&second),p,r,c,q,other;
    assert(!memcmp(desc.digest,second.digest,64));
    bc4_approval a=grant(desc);
    bc4_proof_info proof;
    assert(!api.analyze(h,100,&proof,NULL,0) && proof.status==BC4_PROVEN && proof.count>1);
    bc4_node nodes[proof.count];
    assert(api.analyze(h,1,&proof,nodes,1)==BC4_LIMIT && proof.status==BC4_EXCEEDS);
    assert(!api.analyze(h,100,&proof,nodes,proof.count));
    uint64_t sum=0;
    for(size_t i=0;i<proof.count;i++)sum+=nodes[i].cost*nodes[i].visits;
    assert(sum==proof.fuel);
    a.workspace_bytes--;
    assert(api.approve(d,h,&a,&p)==BC4_DENIED);
    a.workspace_bytes++;
    a.flags=BC4_REQUIRE_PROOF;
    assert(!api.approve(d,h,&a,&p) && !api.route(p,&r));
    int32_t arg=10,out=-5;
    bc4_value value={BC4_I32,0,&arg,4};
    bc4_buffer buffer={&out,4};
    bc4_result e;
    assert(!api.submit(r,&limits,value,&c));
    arg=1;
    assert(api.resume(c,1,(bc4_buffer){NULL,0},&e)==BC4_NEED_OUTPUT);
    assert(!e.fuel_used && e.output_bytes==4 && e.state==BC4_WAIT_OUTPUT);
    assert(api.resume(c,1,buffer,&e)==BC4_YIELD && out==-5);
    a.generation=2;
    assert(!api.approve(d,h2,&a,&q));
    uint64_t epoch=0;
    assert(api.replace(r,3,q,BC4_DRAIN,&epoch)==BC4_STALE);
    assert(!api.replace(r,1,q,BC4_DRAIN,&epoch) && epoch==2);
    assert(!api.resume(c,4096,buffer,&e) && out==15 && e.generation==1 && e.fuel_used<=sum);
    assert(api.resume(c,1,buffer,&e)==BC4_STALE);
    api.release(c);
    assert(!api.execute(r,&limits,value,buffer,&e) && out==7 && e.generation==2);
    assert(!api.submit(p,&limits,value,&c));
    assert(!api.revoke(d,desc.digest,1));
    assert(api.resume(c,1,buffer,&e)==BC4_REVOKED && out==7);
    api.release(c);
    a.generation=1;
    assert(api.approve(d,h2,&a,&c)==BC4_REVOKED);
    assert(!api.domain(&other) && !api.approve(other,h2,&a,&c));
    assert(api.replace(r,2,c,BC4_DRAIN,&epoch)==BC4_DENIED);
    api.release(c);api.release(other);
    assert(!api.submit(q,&limits,value,&c));
    pthread_t t;
    assert(!pthread_create(&t,NULL,cancel_other,c) && !pthread_join(t,NULL));
    assert(api.resume(c,1,buffer,&e)==BC4_CANCELLED && out==7);
    api.release(c);
    bc4_limits short_time=limits;
    short_time.deadline_ms=1;
    assert(!api.submit(q,&short_time,value,&c));
    usleep(10000);
    assert(api.resume(c,1,buffer,&e)==BC4_DEADLINE && out==7);
    api.release(c);
    int32_t high=INT32_MAX,other_out=99;
    bc4_value inputs[]={value,{BC4_I32,0,&high,4}};
    bc4_buffer outputs[]={buffer,{&other_out,3}};
    bc4_result events[2]={{.state=77},{.state=88}};
    out=111;
    assert(api.batch(r,&limits,inputs,outputs,2,events)==BC4_NEED_OUTPUT);
    assert(out==111 && other_out==99 && events[0].state==77 && events[1].state==88);
    outputs[1].capacity=4;
    assert(!api.batch(r,&limits,inputs,outputs,2,events));
    assert(out==7 && other_out==99 && !events[0].error && events[1].error==6);
    arg=INT32_MAX;
    assert(!api.execute(r,&limits,value,buffer,&e) && e.error==6 && !e.output_bytes && out==7);
    api.release(q);api.release(p);api.release(r);api.release(h2);api.release(h);
    h=compile(s,sig,&desc);
    assert(api.approve(d,h,&a,&p)==BC4_REVOKED);
    api.release(h);
}
static void scalar_fuel(void){
    bc4_descriptor desc;
    bc4_handle h=compile("module main;fn i32 evaluate(i32 x){return x/2;}",
                         (bc4_signature){BC4_I32,BC4_I32,4,BC4_SOURCE},&desc),p;
    bc4_proof_info proof;
    assert(!api.analyze(h,100,&proof,NULL,0) && proof.status==BC4_PROVEN && proof.fuel>4);
    bc4_approval a=grant(desc);
    int32_t arg=-11;
    for(unsigned i=0;i<2;i++){
        a.flags=i?BC4_REFERENCE:0;
        assert(!api.approve(d,h,&a,&p));
        bc4_limits l=limits;
        l.fuel=proof.fuel;
        int32_t out=100;
        bc4_result e;
        bc4_value v={BC4_I32,0,&arg,4};
        bc4_buffer b={&out,4};
        assert(!api.execute(p,&l,v,b,&e) && !e.error && e.fuel_used==proof.fuel && out==-5);
        l.fuel--;
        assert(!api.execute(p,&l,v,b,&e) && e.error==8 && !e.output_bytes && out==-5);
        api.release(p);
    }
    api.release(h);
}
static bc4_proof_info witness(bc4_handle h){
    bc4_proof_info proof;
    assert(!api.analyze(h,BC4_FUEL_MAX,&proof,NULL,0));
    if(proof.count){
        bc4_node nodes[proof.count];
        assert(!api.analyze(h,BC4_FUEL_MAX,&proof,nodes,proof.count));
        uint64_t cost=0;
        for(size_t i=0;i<proof.count;i++)cost+=nodes[i].cost*nodes[i].visits;
        assert(cost==proof.fuel);
    }
    return proof;
}
static void byte_bounds(void){
    const char *rules[]={
        "module main;pub fn i32 evaluate(ref u8[] x){if(x.len<2){return -1;}return x[1] as i32;}",
        "module main;fn i32 read(ref u8[] x,usize i){return x[i] as i32;}"
        "pub fn i32 evaluate(ref u8[] x){return read(ref x,0)+read(ref x,1);}",
        "module main;pub fn i32 evaluate(ref u8[] x){var i32 sum=0;"
        "for(var usize i=0;i<x.len;i=i+1){sum=sum+(x[i] as i32);}return sum;}",
        "module main;pub fn i32 evaluate(ref u8[] x){while(x.len>0){}return 0;}",
        "module main;pub fn i32 evaluate(ref u8[] x){let u8[2] a=[x[0],3];return a[0] as i32;}"
    };
    for(unsigned k=0;k<sizeof rules/sizeof *rules;k++){
        bc4_descriptor info;
        bc4_signature sig={BC4_BYTES,BC4_I32,65,BC4_SOURCE};
        bc4_handle h=compile(rules[k],sig,&info),p;
        bc4_proof_info proof=witness(h);
        bc4_approval a=grant(info);
        a.flags=BC4_REQUIRE_PROOF;
        if(k>=3){
            assert(proof.status==BC4_UNKNOWN && !proof.fuel);
            if(k==3)assert(proof.reason==BC4_CYCLE && proof.unresolved!=BC4_NO_NODE);
            else assert(proof.reason==BC4_UNSUPPORTED && !proof.count && proof.entry==BC4_NO_NODE);
            assert(api.approve(d,h,&a,&p)==BC4_DENIED);
            api.release(h);
            continue;
        }
        assert(proof.status==BC4_PROVEN && proof.frames==(k==1?2:1) && proof.fuel);
        bc4_proof_info shortfall;
        a.fuel=proof.fuel-1;
        assert(!api.analyze(h,a.fuel,&shortfall,NULL,0) && shortfall.status==BC4_EXCEEDS);
        assert(api.approve(d,h,&a,&p)==BC4_DENIED);
        a.fuel++;
        uint64_t costs[66]={0};
        for(unsigned ref=0;ref<2;ref++){
            if(ref)a.flags|=BC4_REFERENCE;
            assert(!api.approve(d,h,&a,&p));
            uint8_t input[65];
            memset(input,255,sizeof input);
            bc4_limits l={a.fuel,1000,65,0};
            int32_t out=0;
            bc4_buffer b={&out,4};
            bc4_result e;
            for(size_t n=0;n<=65;n++){
                bc4_value v={BC4_BYTES,0,input,n};
                assert(!api.execute(p,&l,v,b,&e) && e.fuel_used<=a.fuel);
                if(k==1 && n<2)assert(e.error==14 && !e.output_bytes);
                else assert(!e.error && out==(k==2?(int)n*255:k==1?510:n<2?-1:255));
                if(ref)assert(costs[n]==e.fuel_used);
                costs[n]=e.fuel_used;
                if(n==65){
                    assert(e.fuel_used==a.fuel);
                    l.fuel--;
                    assert(api.execute(p,&l,v,b,&e)==BC4_DENIED);
                }
            }
            api.release(p);
        }
        api.release(h);
    }
}
static void bytes(void){
    const char *s="module main;pub fn i32 evaluate(ref u8[] x){return x[0] as i32;}";
    bc4_descriptor info;
    bc4_handle h=compile(s,(bc4_signature){BC4_BYTES,BC4_I32,64,BC4_SOURCE},&info),p,c;
    bc4_approval a=grant(info);
    assert(api.features&BC4_BYTE_PROOF);
    bc4_proof_info proof=witness(h);
    assert(proof.status==BC4_PROVEN);
    a.flags=BC4_REQUIRE_PROOF;
    a.fuel=proof.fuel-1;
    assert(api.approve(d,h,&a,&p)==BC4_DENIED);
    a.fuel=BC4_FUEL_MAX;
    uint64_t used=0;
    for(unsigned i=0;i<2;i++){
        a.flags=i?BC4_REFERENCE:0;
        assert(!api.approve(d,h,&a,&p));
        uint8_t bytes[33]={255};
        bc4_limits l={BC4_FUEL_MAX,1000,33,0};
        bc4_value value={BC4_BYTES,0,bytes,33};
        bc4_result e;
        int32_t out=42;
        bc4_buffer b={&out,4};
        assert(!api.submit(p,&l,value,&c));
        bytes[0]=1;
        assert(!api.resume(c,1,b,&e) && !e.error && out==255);
        if(i)assert(e.fuel_used==used);
        used=e.fuel_used;
        api.release(c);
        l.fuel=used-1;
        assert(!api.execute(p,&l,value,b,&e) && e.error==8 && out==255);
        l.fuel=used;
        assert(!api.execute(p,&l,value,b,&e) && !e.error && out==1);
        value.size=32;
        assert(!api.execute(p,&l,value,b,&e) && e.fuel_used==used-1);
        value.size=0;
        assert(!api.execute(p,&l,value,b,&e) && e.error==14);
        api.release(p);
    }
    api.release(h);
}
#ifdef COMPARE_ABI3
#include "brownie_v3.h"
static void compare_packets(void){
    bc3_api_113 table;
    bc3_api *old=&table.previous.previous.previous.base;
    assert(!bc_get_api_v3(3,sizeof table,old) && old->size>=sizeof table);
    char source[4097]={0};
    FILE *file=fopen("examples/packet-ledger.brc","rb");
    assert(file);
    size_t n=fread(source,1,sizeof source,file);
    assert(n && n<sizeof source && !ferror(file));
    fclose(file);
    bc3_program program;
    bc3_event prev;
    assert(!table.compile_bytes((uint8_t*)source,n,261,&program,&prev));
    bc3_approval a={.generation=1,.fuel_ceiling=BC3_FUEL_MAX,.deadline_ceiling_ms=5000};
    memcpy(a.digest,program.digest,64);
    bc3_handle context,plan;
    assert(!old->context(&context) && !old->plan(program.id,&a,BC3_FUEL_MAX,5000,&plan));
    bc4_descriptor info;
    bc4_handle h=compile(source,(bc4_signature){BC4_BYTES,BC4_I32,261,BC4_SOURCE},&info),p;
    bc4_approval b=grant(info);
    assert(memcmp(a.digest,b.digest,64) && !api.approve(d,h,&b,&p));
    bc4_limits l={BC4_FUEL_MAX,5000,261,0};
    for(unsigned count=0;count<=64;count++){
        uint8_t row[261]={'F','B',1,count};
        for(unsigned i=0;i<count;i++){
            row[4+i*4]=i+1;
            row[5+i*4]=2;
            row[6+i*4]=21;
        }
        size_t last=4+4*count;
        unsigned sum=0;
        for(size_t i=0;i<last;i++)sum+=row[i];
        row[last]=sum%251;
        for(int trial=0;trial<3;trial++){
            if(trial==1)row[last]^=1;
            size_t size=last+(trial!=2);
            assert(!table.eval_bytes(context,plan,row,size,&prev));
            bc4_result e;
            int32_t value;
            assert(!api.execute(p,&l,(bc4_value){BC4_BYTES,0,row,size},(bc4_buffer){&value,4},&e));
            assert(!e.error && !prev.error && e.offset==prev.offset && value==prev.value);
            assert(value==(trial==0?(int)count*42:trial==1?-3:count?-2:-1));
        }
    }
    api.release(p);api.release(h);
    old->release(context);old->release(plan);old->release(program.id);
    puts("PASS ABI 3 + 4 same process, 195 packet comparisons");
}
#endif
static void records(void){
    bc4_api_21 ext;
    assert(!bc_get_api_v4(4,sizeof ext,&ext.base));
    assert(ext.base.size==sizeof ext && (ext.base.features&BC4_RECORD_INPUT));
    assert(!(api.features&BC4_RECORD_INPUT));
    const char *source="module main;fn i32 double_it(i32 x){return x+x;}"
        "fn i32 evaluate(i32 fee,i64 total){if(total<0){return fee;}return double_it(fee);}";
    bc4_signature sig={BC4_RECORD,BC4_I32,12,BC4_SOURCE};
    bc4_descriptor info;
    bc4_handle h=compile(source,sig,&info),p,r,q,call;
    bc4_field fields[8];
    assert(!ext.layout(h,fields));
    assert(fields[0].type==BC4_I32 && fields[0].length==3 && !memcmp(fields[0].name,"fee",3));
    assert(fields[1].type==BC4_I64 && fields[1].length==5 && !memcmp(fields[1].name,"total",5));
    assert(!fields[2].type);
    bc4_approval a=grant(info);
    a.flags=BC4_REQUIRE_PROOF;
    assert(!api.approve(d,h,&a,&p) && !api.route(p,&r));
    bc4_limits l={BC4_FUEL_MAX,5000,12,0};
    uint8_t row[12]={0};
    int32_t fee=-31, out=222;
    memcpy(row,&fee,4);
    bc4_value v={BC4_RECORD,0,row,12};
    bc4_buffer b={&out,4};
    bc4_result e;
    assert(!api.submit(r,&l,v,&call));
    memset(row+4,255,8);
    assert(api.resume(call,1,b,&e)==BC4_YIELD && out==222);
    assert(!api.resume(call,32,b,&e) && !e.error && out==-62);
    api.release(call);
    assert(!api.execute(p,&l,v,b,&e) && !e.error && out==-31);
    v.size=11;
    assert(api.execute(p,&l,v,b,&e)==BC4_ARGUMENT && out==-31);
    bc4_handle second=compile("module main;fn i32 evaluate(i64 total,i32 fee){return fee;}",sig,&info);
    bc4_approval other=grant(info);
    other.flags=a.flags;
    assert(api.approve(d,second,&a,&q)==BC4_DENIED);
    assert(!api.approve(d,second,&other,&q));
    uint64_t epoch=0;
    assert(api.replace(r,1,q,BC4_DRAIN,&epoch)==BC4_DENIED && !epoch);
    api.release(q);api.release(second);api.release(p);api.release(r);api.release(h);
    sig.max_bytes=8;
    assert(api.compile(&sig,(const uint8_t *)source,strlen(source),&h,&e)==BC4_ARGUMENT);
    const char *bad="module main;fn i32 evaluate(bool x,i32 fee){return fee;}";
    assert(api.compile(&sig,(const uint8_t *)bad,strlen(bad),&h,&e)==BC4_COMPILE);
    sig.max_bytes=32;
    h=compile("module main;fn i32 evaluate(i32 a,i32 b,i32 c,i32 d,i32 e,i32 f,i32 g,i32 h){return h;}",sig,&info);
    assert(!ext.layout(h,fields) && fields[7].name[0]=='h');
    api.release(h);
    puts("PASS mixed record layout, suspend, signed values, width and route guards");
}
// Check each published byte and event against independent reference calls.
// Interleave errors, empty inputs and successful rows in a full window.
static void window(const char *label,const char *source,bc4_signature sig){
    bc4_descriptor info;
    bc4_handle h=compile(source,sig,&info),p,reference;
    bc4_approval a=grant(info);
    assert(!api.approve(d,h,&a,&p));
    a.flags=BC4_REFERENCE;
    assert(!api.approve(d,h,&a,&reference));
    bc4_proof_info proof=witness(h);
    bc4_limits l={proof.fuel?proof.fuel:BC4_FUEL_MAX,5000,sig.max_bytes,0};
    bc4_value inputs[64];
    bc4_buffer outputs[64];
    bc4_result events[64],expected[64];
    uint8_t rows[64][65],dst[64][8],want[64][8];
    for(int i=0;i<64;i++){
        size_t n=sig.max_bytes;
        if(sig.input==BC4_BYTES){
            n=i%8==0?0:i%8==1?1:i%8==2?32:i%8==3?33:65;
            for(size_t j=0;j<n;j++)rows[i][j]=(uint8_t)(i+j);
        }else if(sig.input==BC4_RECORD){
            int64_t subtotal=i==0?INT64_MIN:i==1?INT64_MAX:29970+i;
            int32_t member=i%3;
            int64_t coupon=i==1?-1:i*10;
            memcpy(rows[i],&subtotal,8);
            memcpy(rows[i]+8,&member,4);
            memcpy(rows[i]+12,&coupon,8);
        }else{
            int32_t x=i==0?INT32_MAX:i-32;
            memcpy(rows[i],&x,4);
        }
        inputs[i]=(bc4_value){sig.input,0,n?rows[i]:NULL,n};
        outputs[i]=(bc4_buffer){dst[i],8};
    }
    for(int trial=0;trial<2;trial++){
        if(trial)l.fuel=proof.fuel?proof.fuel-1:1;
        memset(want,0x55,sizeof want);
        for(int i=0;i<64;i++){
            bc4_buffer b={want[i],8};
            assert(!api.execute(reference,&l,inputs[i],b,&expected[i]));
        }
        if(sig.input==BC4_RECORD){
            memset(dst,0x55,sizeof dst);
            for(int i=0;i<64;i++){
                assert(!api.execute(p,&l,inputs[i],outputs[i],&events[i]));
            }
            assert(!memcmp(events,expected,sizeof events) && !memcmp(dst,want,sizeof dst));
        }
        for(int ref=0;ref<2;ref++){
            memset(dst,0x55,sizeof dst);
            assert(!api.batch(ref?reference:p,&l,inputs,outputs,64,events));
            assert(!memcmp(events,expected,sizeof events) && !memcmp(dst,want,sizeof dst));
        }
        if(!trial){
            outputs[63].capacity=0;
            memset(dst,0x55,sizeof dst);
            memset(events,0,sizeof events);
            assert(api.batch(p,&l,inputs,outputs,64,events)==BC4_NEED_OUTPUT);
            for(int i=0;i<64;i++)assert(dst[i][0]==0x55 && !events[i].generation);
            outputs[63].capacity=8;
#ifdef BC4_BENCH
            struct timespec first,last;
            int rounds=proof.fuel?2000:64;
            for(int i=0;i<rounds/20;i++)assert(!api.batch(p,&l,inputs,outputs,64,events));
            assert(!clock_gettime(BC4_BENCH_CLOCK,&first));
            for(int i=0;i<rounds;i++)assert(!api.batch(p,&l,inputs,outputs,64,events));
            assert(!clock_gettime(BC4_BENCH_CLOCK,&last));
            printf("BENCH %s %.2f\n",label,
                   ((last.tv_sec-first.tv_sec)*1e9+last.tv_nsec-first.tv_nsec)/(64.0*rounds));
#else
            (void)label;
#endif
        }
    }
    api.release(reference);api.release(p);api.release(h);
}
static void yielded_window(void){
    bc4_descriptor info;
    bc4_handle h=compile("module main;fn i32 evaluate(i32 x){while(x>0){}return x;}",
                         (bc4_signature){BC4_I32,BC4_I32,4,BC4_SOURCE},&info),p;
    bc4_approval a=grant(info);
    assert(!api.approve(d,h,&a,&p));
    bc4_limits l={100000,5000,4,0};
    int32_t args[]={1,-7},out[]={42,42};
    bc4_value rows[]={{BC4_I32,0,args,4},{BC4_I32,0,args+1,4}};
    bc4_buffer buffers[]={{out,4},{out+1,4}};
    bc4_result events[2];
    assert(!api.batch(p,&l,rows,buffers,2,events));
    assert(events[0].error==8 && events[0].fuel_used>99000 && out[0]==42);
    assert(!events[1].error && events[1].fuel_used<100 && out[1]==-7);
    api.release(p);
    api.release(h);
}
static void windows(void){
    yielded_window();
    window("scalar","module main;fn i32 evaluate(i32 x){if(x<0){return 0;}return x+3;}",
           (bc4_signature){BC4_I32,BC4_I32,4,BC4_SOURCE});
    window("record","module main;fn i64 evaluate(i64 subtotal,i32 member,i64 coupon){"
           "if(member==0 || subtotal<30000){return subtotal;}return subtotal-coupon;}",
           (bc4_signature){BC4_RECORD,BC4_I64,20,BC4_SOURCE});
    bc4_signature bytes={BC4_BYTES,BC4_I32,65,BC4_SOURCE};
    window("index","module main;pub fn i32 evaluate(ref u8[] x){return x[1] as i32;}",bytes);
    window("sum","module main;pub fn i32 evaluate(ref u8[] x){var i32 sum=0;"
           "for(var usize i=0;i<x.len;i=i+1){sum=sum+(x[i] as i32);}return sum;}",bytes);
    window("general","module main;pub fn i32 evaluate(ref u8[] x){"
           "let u8[2] a=[x[0],3];return a[0] as i32;}",bytes);
    puts("PASS 64-row reference parity, traps, Fuel boundaries and staged publication");
}
static void streams(void){
    bc4_api_24 x;
    assert(!bc_get_api_v4(4,sizeof x,&x.previous.base));
    assert(x.previous.base.size==sizeof x && (x.previous.base.features&BC4_STREAM));
    assert(!(api.features&BC4_STREAM));
    bc4_descriptor desc;
    bc4_handle h=compile("module main;pub fn i32 evaluate(ref u8[] x){return x[0] as i32;}",
                         (bc4_signature){BC4_BYTES,BC4_I32,65,BC4_SOURCE},&desc);
    bc4_handle domain,p,q,r,s;
    assert(!api.domain(&domain));
    bc4_approval a=grant(desc);
    a.flags=BC4_REQUIRE_PROOF;
    a.fuel=witness(h).fuel;
    bc4_limits l={a.fuel,5000,65,0};
    assert(!api.approve(domain,h,&a,&p) && !api.route(p,&r));
    uint8_t frame[]={3,0,0,0,42,10,20,0,0,0,0,1,0,0,0,99};
    int32_t out=0;
    bc4_buffer b={&out,4};
    bc4_result e;
    size_t n;
    for(size_t split=0;split<7;split++){
        assert(!x.stream_open(r,&l,&s));
        assert(x.stream_feed(s,frame,split,&n,b,&e)==BC4_NEED_INPUT && n==split);
        assert(x.stream_feed(s,frame+split,sizeof frame-split,&n,(bc4_buffer){0},&e)==BC4_NEED_OUTPUT);
        assert(n==7-split && !e.fuel_used && e.output_bytes==4 && e.state==BC4_WAIT_OUTPUT);
        frame[4]=0;
        assert(x.stream_finish(s)==BC4_NEED_OUTPUT);
        assert(!x.stream_feed(s,frame+7,9,&n,b,&e) && !n && out==42 && e.generation==1);
        frame[4]=42;
        assert(!x.stream_feed(s,frame+7,9,&n,b,&e) && n==4 && e.error==14 && out==42);
        assert(!x.stream_feed(s,frame+11,5,&n,b,&e) && n==5 && !e.error && out==99);
        assert(!x.stream_finish(s) && x.stream_finish(s)==BC4_STALE);
        api.release(s);
    }
    for(size_t i=1;i<7;i++){
        assert(!x.stream_open(r,&l,&s));
        assert(x.stream_feed(s,frame,i,&n,b,&e)==BC4_NEED_INPUT);
        assert(x.stream_finish(s)==BC4_TRUNCATED && api.cancel(s)==BC4_STALE);
        api.release(s);
    }
    assert(!x.stream_open(r,&l,&s));
    assert(x.stream_feed(s,(uint8_t[]){66,0,0,0},4,&n,b,&e)==BC4_DENIED && n==4);
    assert(x.stream_finish(s)==BC4_STALE);
    api.release(s);
    assert(!x.stream_open(r,&l,&s));
    assert(!api.cancel(s) && x.stream_feed(s,frame,7,&n,b,&e)==BC4_CANCELLED && !n);
    api.release(s);
    assert(!x.stream_open(r,&l,&s));
    assert(x.stream_feed(s,frame,4,&n,b,&e)==BC4_NEED_INPUT);
    uint64_t epoch;
    a.generation=2;
    assert(!api.approve(domain,h,&a,&q) && !api.replace(r,1,q,BC4_DRAIN,&epoch));
    assert(!x.stream_feed(s,frame+4,3,&n,b,&e) && out==42 && e.generation==1);
    assert(!api.revoke(domain,desc.digest,1));
    assert(x.stream_feed(s,frame,7,&n,b,&e)==BC4_REVOKED && !n);
    api.release(s);
    l.deadline_ms=1;
    assert(!x.stream_open(r,&l,&s));
    usleep(10000);
    assert(x.stream_feed(s,frame,7,&n,b,&e)==BC4_DEADLINE && !n);
    api.release(s);
    api.release(q);api.release(p);api.release(r);api.release(h);api.release(domain);

    h=compile("module main;fn i64 evaluate(i32 flag,i64 price){if(flag<0){return price;}return 0;}",
              (bc4_signature){BC4_RECORD,BC4_I64,12,BC4_SOURCE},&desc);
    a=grant(desc);
    l=(bc4_limits){a.fuel,5000,12,0};
    assert(!api.approve(d,h,&a,&p));
    assert(!x.stream_open(p,&l,&s));
    assert(x.stream_feed(s,frame,7,&n,b,&e)==BC4_BAD_FRAME && n==4);
    api.release(s);
    assert(!x.stream_open(p,&l,&s));
    api.release(p);api.release(h);
    uint8_t row[16]={12,0,0,0,255,255,255,255};
    row[15]=128;
    int64_t wide=0;
    for(size_t i=0;i<16;i++){
        uint32_t rc=x.stream_feed(s,row+i,1,&n,(bc4_buffer){&wide,8},&e);
        assert(rc==(i==15?BC4_OK:BC4_NEED_INPUT) && n==1);
    }
    assert(wide==INT64_MIN && !x.stream_finish(s));
    api.release(s);
    h=compile("module main;fn i32 evaluate(i32 x){while(x>0){}return x;}",
              (bc4_signature){BC4_I32,BC4_I32,4,BC4_SOURCE},&desc);
    a=grant(desc);
    l=(bc4_limits){100000,5000,4,0};
    assert(!api.approve(d,h,&a,&p) && !x.stream_open(p,&l,&s));
    uint8_t ints[]={4,0,0,0,1,0,0,0,4,0,0,0,249,255,255,255};
    out=42;
    assert(!x.stream_feed(s,ints,16,&n,b,&e) && n==8 && e.error==8 && out==42);
    assert(!x.stream_feed(s,ints+8,8,&n,b,&e) && n==8 && !e.error && out==-7);
    assert(!x.stream_finish(s));
    api.release(s);api.release(p);api.release(h);
    puts("PASS stream fragmentation, backpressure, frame errors, pinned lifetime, stops and records");
}
static void pipelines(void){
    bc4_api_25 ext;
    assert(!bc_get_api_v4(4,sizeof ext,&ext.previous.previous.base));
    assert(ext.previous.previous.base.size==sizeof ext);
    assert(ext.previous.previous.base.features&BC4_PIPELINE);
    bc4_api_24 old;
    assert(!bc_get_api_v4(4,sizeof old,&old.previous.base));
    assert(old.previous.base.size==sizeof old && !(old.previous.base.features&BC4_PIPELINE));
    bc4_handle domain,other,p,q,wrong,r,chain;
    assert(!api.domain(&domain) && !api.domain(&other));
    bc4_descriptor info;
    bc4_handle h=compile("module main;pub fn i32 evaluate(ref u8[] x){return x[0] as i32;}",
                         (bc4_signature){BC4_BYTES,BC4_I32,32,BC4_SOURCE},&info);
    bc4_approval a=grant(info);
    a.flags=BC4_REQUIRE_PROOF;
    assert(!api.approve(domain,h,&a,&p));
    bc4_limits l[]={{witness(h).fuel,5000,32,0},{100,5000,4,0},{100,5000,4,0}};
    api.release(h);
    h=compile("module main;fn i32 evaluate(i32 x){return 100/x;}",
              (bc4_signature){BC4_I32,BC4_I32,4,BC4_SOURCE},&info);
    a=grant(info);
    a.generation=3;
    assert(!api.approve(domain,h,&a,&q) && !api.route(q,&r));
    assert(!api.approve(other,h,&a,&wrong));
    bc4_handle plans[]={p,r,q};
    assert(ext.pipeline_open(plans,l,1,&chain)==BC4_ARGUMENT);
    assert(ext.pipeline_open(plans,l,9,&chain)==BC4_ARGUMENT);
    assert(ext.pipeline_open((bc4_handle[]){p,wrong},l,2,&chain)==BC4_DENIED);
    assert(ext.pipeline_open((bc4_handle[]){p,p},l,2,&chain)==BC4_ARGUMENT);
    l[2].fuel=BC4_FUEL_MAX;
    assert(ext.pipeline_open(plans,l,3,&chain)==BC4_LIMIT);
    l[2].fuel=100;
    assert(!ext.pipeline_open(plans,l,3,&chain));
    uint64_t epoch;
    bc4_handle newer;
    a.generation++;
    assert(!api.approve(domain,h,&a,&newer));
    assert(!api.replace(r,1,newer,BC4_DRAIN,&epoch));
    int32_t value=-1;
    uint8_t frame[]={1,0,0,0,4};
    bc4_value input={BC4_BYTES,0,frame+4,1};
    bc4_buffer output={&value,4};
    bc4_report report={.count=99};
    assert(ext.pipeline_execute(chain,input,(bc4_buffer){0},&report)==BC4_NEED_OUTPUT);
    assert(report.count==99 && !ext.pipeline_execute(chain,input,output,&report));
    assert(value==4 && report.count==3 && report.events[1].generation==3);
    assert(report.fuel_used==report.events[0].fuel_used+report.events[1].fuel_used+report.events[2].fuel_used);
    value=-1;
    frame[4]=0;
    assert(!ext.pipeline_execute(chain,input,output,&report));
    assert(report.count==2 && report.events[1].error && value==-1);
    input.size=0;
    assert(!ext.pipeline_execute(chain,input,output,&report));
    assert(report.count==1 && report.events[0].error==14 && value==-1);
    frame[4]=4;
    size_t n;
    assert(ext.pipeline_feed(chain,frame,2,&n,output,&report)==BC4_NEED_INPUT && n==2);
    assert(ext.pipeline_execute(chain,input,output,&report)==BC4_BUSY);
    assert(ext.pipeline_feed(chain,frame+2,3,&n,(bc4_buffer){0},&report)==BC4_NEED_OUTPUT && n==3);
    assert(ext.previous.stream_finish(chain)==BC4_NEED_OUTPUT);
    assert(!ext.pipeline_feed(chain,NULL,0,&n,output,&report) && !n && value==4);
    assert(!api.cancel(chain));
    assert(ext.pipeline_execute(chain,input,output,&report)==BC4_CANCELLED);
    api.release(chain);
    l[2].deadline_ms=1;
    assert(!ext.pipeline_open(plans,l,3,&chain));
    usleep(10000);
    assert(ext.previous.stream_finish(chain)==BC4_DEADLINE);
    api.release(chain);
    l[2].deadline_ms=5000;
    assert(!ext.pipeline_open(plans,l,3,&chain));
    assert(!ext.pipeline_feed(chain,frame,5,&n,output,&report) && report.events[1].generation==4);
    assert(!api.revoke(domain,info.digest,3));
    value=-1;
    assert(ext.pipeline_feed(chain,frame,5,&n,output,&report)==BC4_REVOKED && !n && value==-1);
    api.release(chain);
    api.release(newer);api.release(r);api.release(wrong);api.release(q);api.release(p);
    api.release(h);api.release(other);api.release(domain);
    puts("PASS pipeline type, domain, Fuel, route pinning, first failure, output, stops and framing");
}
int main(void){
    assert(bc_get_api_v4(3,sizeof api,&api)==BC4_ARGUMENT);
    assert(bc_get_api_v4(4,sizeof api-1,&api)==BC4_ARGUMENT);
    assert(!bc_get_api_v4(4,sizeof api,&api) && api.revision==4 && api.size==sizeof api);
    assert(!api.domain(&d));
#ifdef COMPARE_ABI3
    compare_packets();
#endif
    pipelines();
    streams();
    windows();
    records();
    scalar();
    scalar_fuel();
    bytes();
    byte_bounds();
    puts("PASS byte proof boundaries, repeated calls, sum, cycle and unsupported fallback");
    api.release(d);
    puts("PASS ABI 4 proof, domain, pinning, cancellation, publication, traps and Fuel 3");
}
