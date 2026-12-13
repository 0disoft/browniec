#include "brownie_v3.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

static bc3_api_118 table;
static bc3_api_114 *batch=&table.previous;
static bc3_api_113 *typed=&table.previous.previous;
static bc3_api *api=&table.previous.previous.previous.previous.previous.base;
static bc3_handle ctx;

static bc3_program compile(const char *source,uint32_t expected){
    bc3_program p;
    bc3_event diag={0};
    assert(!typed->compile_bytes((const uint8_t *)source,strlen(source),8,&p,&diag));
    uint32_t path=99;
    assert(!table.byte_path(p.id,&path) && path==expected);
    return p;
}

/* Equal complete events include Fuel committed before a failed operation. */
static bc3_event compare(bc3_program p,uint64_t fuel,uint8_t byte,uint32_t length,int fast){
    bc3_approval a={.generation=1,.fuel_ceiling=BC3_FUEL_MAX,.deadline_ceiling_ms=2000};
    memcpy(a.digest,p.digest,64);
    bc3_handle plan;
    assert(!api->plan(p.id,&a,fuel,2000,&plan));
    bc3_limits limits={.total_fuel=fuel,.deadline_ms=2000,.workspace_bytes=1<<20,
                       .output_bytes=sizeof(bc3_event),.workers=1,.chunk_rows=1};
    bc3_event single,automatic,reference;
    bc3_progress progress;
    uint8_t data[8];
    assert(length<=sizeof data);
    memset(data,byte,sizeof data);
    uint32_t ends[]={0,length};
    assert(!typed->eval_bytes(ctx,plan,data,length,&single));
    assert(!batch->bulk_bytes(ctx,plan,data,length,ends,1,&limits,&automatic,1,&progress));
    assert(progress.completed==1 && progress.fast==(uint32_t)fast && progress.fuel_used==single.fuel_used);
    limits.flags=BC3_REFERENCE;
    assert(!batch->bulk_bytes(ctx,plan,data,length,ends,1,&limits,&reference,1,&progress));
    assert(!progress.fast && progress.completed==1 && progress.fuel_used==reference.fuel_used);
    assert(!memcmp(&single,&automatic,sizeof single) && !memcmp(&single,&reference,sizeof single));
    assert(!api->release(plan));
    return single;
}

int main(void){
    assert(!bc_get_api_v3(3,sizeof table,api) && api->size==sizeof table);
    assert(!api->context(&ctx));
    uint32_t path=77;
    assert(table.byte_path(ctx,&path)==BC3_INVALID && path==77);
    assert(table.byte_path(ctx,NULL)==BC3_ARGUMENT);
    bc3_program p=compile("module main;"
        "fn i32 read(ref u8[] s,i32 k){return k/(s[0] as i32);}"
        "pub fn i32 evaluate(ref u8[] x){return read(ref x,84);}",BC3_BYTE_COMPACT);
    bc3_event ok=compare(p,2000000,2,1,1);
    assert(!ok.error && ok.value==42);
    // A later, unfunded return must not hide an earlier trap. A failed
    // read needs the full read budget but only consumes its metadata.
    bc3_event zero=compare(p,2000000,0,1,1);
    assert(zero.error==7 && compare(p,zero.fuel_used-1,0,1,1).error==8);
    bc3_event exact=compare(p,zero.fuel_used,0,1,1);
    assert(!memcmp(&zero,&exact,sizeof zero));
    bc3_event bounds=compare(p,2000000,0,0,1);
    assert(bounds.error==14 && compare(p,bounds.fuel_used+16,0,0,1).error==8);
    exact=compare(p,bounds.fuel_used+17,0,0,1);
    assert(!memcmp(&bounds,&exact,sizeof bounds));
    // The call requires frame + result entry before charging the frame.
    // The two returns each charge the frame before checking result leave.
    const uint64_t edges[][2]={
        {329876,180373},{329877,182421},
        {332542,330495},{332543,332543},
        {531328,529281},{531329,531329}
    };
    for(size_t i=0;i<sizeof edges/sizeof edges[0];i++){
        bc3_event shortfall=compare(p,edges[i][0],2,1,1);
        assert(shortfall.error==8 && shortfall.fuel_used==edges[i][1]);
    }
    assert(compare(p,ok.fuel_used-1,2,1,1).error==8);
    assert(!compare(p,ok.fuel_used,2,1,1).error);
    const uint64_t budgets[]={1,2,32768,180225,180226,180227,180370,180371,
                              180372,182420,329870,329900,330000,330250,333000,530000};
    for(unsigned i=0;i<sizeof budgets/sizeof budgets[0];i++)
        assert(compare(p,budgets[i],2,1,1).error==8);
    assert(!api->release(p.id));
    assert(table.byte_path(p.id,&path)==BC3_INVALID && path==77);
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){return 2147483647+(x[0] as i32);}",1);
    assert(compare(p,2000000,1,1,1).error==6);
    assert(!api->release(p.id));
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){let u8[2] a=[x[0],3];return a[0] as i32;}",0);
    assert(compare(p,BC3_FUEL_MAX,42,1,0).value==42);
    assert(!api->release(p.id));
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){"
              "let ref u8[] tail=x[1..];return tail[0] as i32;}",BC3_BYTE_GENERAL);
    assert(compare(p,2000000,42,1,0).error==14);
    assert(!api->release(p.id));
    p=compile("module main;fn i32 f(ref u8[] x,i32 k){if(k==0){return 42;}return f(ref x,k-1);}"
              "pub fn i32 evaluate(ref u8[] x){return f(ref x,2);}",BC3_BYTE_GENERAL);
    assert(compare(p,2000000,0,0,0).value==42);
    assert(!api->release(p.id));
    // Operand widths, unary operations and comparisons must survive decoding.
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){"
              "let u8 b=x[0];let i64 n=-(b as i64);let u32 wide=(b as u32)<<24;"
              "if(!(n>=0) && n<0 && n<= -1 && n> -256 && (n>>1)== -11 && "
              "((wide>>24)^1)==20 && (~b|1)==235){return ((b&31)<<1) as i32;}return 0;}",
              BC3_BYTE_COMPACT);
    ok=compare(p,BC3_FUEL_MAX,21,1,1);
    assert(!ok.error && ok.value==42);
    assert(compare(p,ok.fuel_used-1,21,1,1).error==8);
    ok=compare(p,BC3_FUEL_MAX,0,1,1);
    assert(!ok.error && ok.value==0);
    assert(!api->release(p.id));
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){"
              "let u8 b=x[0];let u8 v=b*2;return (v<<1) as i32;}",BC3_BYTE_COMPACT);
    ok=compare(p,BC3_FUEL_MAX,63,1,1);
    assert(!ok.error && ok.value==252);
    bc3_event shift=compare(p,BC3_FUEL_MAX,64,1,1);
    bc3_event multiply=compare(p,BC3_FUEL_MAX,128,1,1);
    assert(shift.error==6 && multiply.error==6 && shift.offset!=multiply.offset);
    assert(!api->release(p.id));
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){"
              "let u32 d=x[0] as u32;let u32 v=4294967295/d;"
              "if(v%2==1 && v!=0){return 42;}return 0;}",BC3_BYTE_COMPACT);
    ok=compare(p,BC3_FUEL_MAX,3,1,1);
    assert(!ok.error && ok.value==42);
    assert(compare(p,BC3_FUEL_MAX,0,1,1).error==7);
    assert(!api->release(p.id));
    // Cross the signed register boundary at runtime and compare as usize.
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){"
              "let usize low=9223372036854775807;let usize high=low+x.len;"
              "if(high>low && low<high && high>=low && low<=high && high-low==1){return 42;}"
              "return 0;}",BC3_BYTE_COMPACT);
    ok=compare(p,BC3_FUEL_MAX,0,1,1);
    assert(!ok.error && ok.value==42);
    ok=compare(p,BC3_FUEL_MAX,0,0,1);
    assert(!ok.error && ok.value==0);
    assert(!api->release(p.id));
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){"
              "let usize top=18446744073709551615;return x[top+x.len] as i32;}",BC3_BYTE_COMPACT);
    bc3_event outside=compare(p,BC3_FUEL_MAX,0,0,1);
    assert(outside.error==14);
    assert(compare(p,outside.fuel_used-1,0,0,1).error==8);
    assert(compare(p,BC3_FUEL_MAX,0,1,1).error==6);
    assert(!api->release(p.id));
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){"
              "let usize base=9223372036854775807;return x[base+x.len] as i32;}",BC3_BYTE_COMPACT);
    assert(compare(p,BC3_FUEL_MAX,42,1,1).error==14);
    assert(!api->release(p.id));
    // Cross polling boundaries with a fault followed by additional work.
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){"
              "let i32 k=x[0] as i32;let i32 y=k+1+2+3+4+5+6+7+8+9;"
              "return y/k+1+2+3+4+5+6+7+8+9;}",BC3_BYTE_COMPACT);
    zero=compare(p,BC3_FUEL_MAX,0,1,1);
    assert(zero.error==7);
    for(uint64_t fuel=zero.fuel_used-20;fuel<=zero.fuel_used+20;fuel++){
        bc3_event e=compare(p,fuel,0,1,1);
        if(fuel<zero.fuel_used)assert(e.error==8);
        else assert(!memcmp(&e,&zero,sizeof zero));
    }
    ok=compare(p,BC3_FUEL_MAX,1,1,1);
    assert(!ok.error && ok.value==91);
    assert(!api->release(p.id));
    // Copies, constant loads, widening, conditional branches and the
    // loop back edge can straddle both a poll and a short Fuel budget.
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){"
              "var i32 sum=0;for(var usize i=0;i<5;i=i+1){"
              "sum=sum+(x[0] as i32);if(sum>100 || sum==42){return sum;}}"
              "return sum;}",BC3_BYTE_COMPACT);
    ok=compare(p,BC3_FUEL_MAX,3,1,1);
    assert(!ok.error && ok.value==15);
    bc3_event early=compare(p,BC3_FUEL_MAX,21,1,1);
    assert(!early.error && early.value==42);
    early=compare(p,BC3_FUEL_MAX,101,1,1);
    assert(!early.error && early.value==101);
    assert(compare(p,BC3_FUEL_MAX,0,0,1).error==14);
    // Exclude the final frame and result-leave charges. Walk backwards
    // through the loop, including budgets ending between paired instructions.
    const uint64_t before_leave=ok.fuel_used-2048-196608;
    for(uint64_t n=1;n<=1024;n++){
        bc3_event e=compare(p,before_leave-n,3,1,1);
        assert(e.error==8);
    }
    assert(!api->release(p.id));
    // The first byte is widened immediately and also passed through the
    // call argument table. The branch result stays live at the join.
    p=compile("module main;fn i32 add(ref u8[] x,u8 b,i32 n){return n+(b as i32);}"
              "pub fn i32 evaluate(ref u8[] x){let u8 b=x[0];let i32 n=b as i32;"
              "let bool small=n<32;var i32 total=0;"
              "if(small){total=add(ref x,b,n);}else{total=n;}"
              "if(small && total>40){return total+1;}return total;}",BC3_BYTE_COMPACT);
    for(unsigned i=0;i<256;i++){
        ok=compare(p,BC3_FUEL_MAX,(uint8_t)i,1,1);
        assert(!ok.error && ok.value==(i<32?2*i+(i>20):i));
    }
    assert(!api->release(p.id));
    // A value defined outside the loop can be consumed on every back edge.
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){"
              "let u8 b=x[0];let i32 step=b as i32;var i32 total=0;"
              "for(var i32 i=0;i<17;i=i+1){total=total+step;}"
              "return total+(b as i32);}",BC3_BYTE_COMPACT);
    ok=compare(p,BC3_FUEL_MAX,3,1,1);
    assert(!ok.error && ok.value==54);
    assert(compare(p,ok.fuel_used-1,3,1,1).error==8);
    assert(!api->release(p.id));
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){"
              "let i32 n=x[0] as i32;var i32 s=0;"
              "for(var i32 i=0;i<n;i=i+1){s=s+i;}return s;}",BC3_BYTE_COMPACT);
    for(unsigned n=0;n<=32;n++){
        ok=compare(p,BC3_FUEL_MAX,(uint8_t)n,1,1);
        assert(!ok.error && ok.value==n*(n-1)/2);
    }
    for(uint64_t n=1;n<=256;n++){
        assert(compare(p,ok.fuel_used-2048-196608-n,32,1,1).error==8);
    }
    assert(!api->release(p.id));
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){var i32 s=2147483645;"
              "for(var i32 i=0;i<4;i=i+1){s=s+i;}return s;}",BC3_BYTE_COMPACT);
    assert(compare(p,BC3_FUEL_MAX,0,0,1).error==6);
    assert(!api->release(p.id));
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){var i32 s=x[0] as i32;"
              "for(var i32 i=0;i<32;i=i+1){s=(s*3+i)%251;}return s;}",BC3_BYTE_COMPACT);
    ok=compare(p,BC3_FUEL_MAX,117,1,1);
    int expected=117;
    for(int i=0;i<32;i++)expected=(expected*3+i)%251;
    assert(!ok.error && ok.value==expected);
    for(uint64_t n=1;n<=512;n++){
        assert(compare(p,ok.fuel_used-2048-196608-n,117,1,1).error==8);
    }
    assert(!api->release(p.id));
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){var i32 s=100000;"
              "for(var i32 i=0;i<4;i=i+1){s=(s*1000+i)%2147483647;}return s;}",BC3_BYTE_COMPACT);
    assert(compare(p,BC3_FUEL_MAX,0,0,1).error==6);
    assert(!api->release(p.id));
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){var i32 s=0;"
              "for(var usize i=0;i<2;i=i+1){s=s+(x[i] as i32);}return s;}",BC3_BYTE_COMPACT);
    assert(compare(p,BC3_FUEL_MAX,7,1,1).error==14);
    assert(!api->release(p.id));
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){var i32 s=0;"
              "for(var usize i=0;i<x.len;i=i+1){s=s+(x[i] as i32);}return s;}",BC3_BYTE_COMPACT);
    ok=compare(p,BC3_FUEL_MAX,255,8,1);
    assert(!ok.error && ok.value==2040);
    for(uint64_t n=1;n<=2048;n++){
        assert(compare(p,ok.fuel_used-2048-196608-n,255,8,1).error==8);
    }
    assert(!api->release(p.id));
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){var i32 s=2147483137;"
              "for(var usize i=0;i<x.len;i=i+1){s=s+(x[i] as i32);}return s;}",BC3_BYTE_COMPACT);
    ok=compare(p,BC3_FUEL_MAX,255,2,1);
    assert(!ok.error && ok.value==2147483647);
    assert(compare(p,BC3_FUEL_MAX,255,3,1).error==6);
    assert(!api->release(p.id));
    const uint8_t scalar[]="module main;fn i32 evaluate(i32 x){return x;}";
    bc3_event diag;
    assert(!api->compile(scalar,sizeof scalar-1,32,&p,&diag));
    assert(table.byte_path(p.id,&path)==BC3_MISMATCH && path==77);
    assert(!api->release(p.id));
    assert(!api->release(ctx));
    puts("PASS compact byte path, reference parity, Fuel boundaries and general fallback");
}
