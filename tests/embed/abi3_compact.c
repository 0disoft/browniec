#include "brownie_v3.h"
#include "abi3_record_call.h"
#include "abi3_header.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

static bc3_api_118 table;
static bc3_api_144 policies;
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
static bc3_event compare_data(bc3_program p,uint64_t fuel,const uint8_t *data,uint32_t length,int fast){
    bc3_approval a={.generation=1,.fuel_ceiling=BC3_FUEL_MAX,.deadline_ceiling_ms=2000};
    memcpy(a.digest,p.digest,64);
    bc3_handle plan;
    assert(!api->plan(p.id,&a,fuel,2000,&plan));
    bc3_limits limits={.total_fuel=fuel,.deadline_ms=2000,.workspace_bytes=1<<20,
                       .output_bytes=sizeof(bc3_event),.workers=1,.chunk_rows=1};
    bc3_event single,automatic,reference;
    bc3_progress progress;
    uint32_t ends[]={0,length};
    assert(!typed->eval_bytes(ctx,plan,data,length,&single));
    assert(!batch->bulk_bytes(ctx,plan,data,length,ends,1,&limits,&automatic,1,&progress));
    assert(progress.completed==1 && progress.fast==(uint32_t)fast && progress.fuel_used==single.fuel_used);
    if(fast){
        for(unsigned mode=64;mode<=256;mode*=4){
            bc3_event sampled;
            assert(!policies.bulk_bytes_policy(ctx,plan,data,length,ends,1,&limits,mode,&sampled,1,&progress));
            assert(progress.completed==1 && progress.fast && progress.fuel_used==single.fuel_used);
            assert(!memcmp(&sampled,&single,sizeof single));
        }
    }
    limits.flags=BC3_REFERENCE;
    assert(!batch->bulk_bytes(ctx,plan,data,length,ends,1,&limits,&reference,1,&progress));
    assert(!progress.fast && progress.completed==1 && progress.fuel_used==reference.fuel_used);
    assert(!memcmp(&single,&automatic,sizeof single) && !memcmp(&single,&reference,sizeof single));
    assert(!api->release(plan));
    return single;
}

static bc3_event compare(bc3_program p,uint64_t fuel,uint8_t byte,uint32_t length,int fast){
    uint8_t data[8];
    assert(length<=sizeof data);
    memset(data,byte,sizeof data);
    return compare_data(p,fuel,data,length,fast);
}

static void check_byte_sums(void){
    const char *rules[]={
        "module main;pub fn i32 evaluate(ref u8[] x){var i32 s= -17;"
        "for(var usize i=0;i<x.len;i=i+1){s=s+(x[i] as i32);}return s;}",
        "module main;pub fn i32 evaluate(ref u8[] x){let usize end=x.len;var i32 s= -17;"
        "for(var usize i=0;i<end;i=i+1){s=s+(x[i] as i32);}return s;}"
    };
    uint8_t input[262];
    for(unsigned i=0;i<sizeof input;i++)input[i]=(uint8_t)(i*79+1);
    for(unsigned k=0;k<2;k++){
        bc3_program p;
        bc3_event diag;
        assert(!typed->compile_bytes((const uint8_t *)rules[k],strlen(rules[k]),261,&p,&diag));
        int expected=-17;
        for(unsigned n=0;n<=261;n++){
            if(n)expected+=input[n];
            if(n>35 && n<255)continue;
            bc3_event ok=compare_data(p,BC3_FUEL_MAX,input+1,n,1);
            assert(!ok.error && ok.value==expected);
            if(n==261){
                // Move the last funded iteration through both poll phases.
                for(unsigned cut=0;cut<5600;cut+=11){
                    assert(compare_data(p,ok.fuel_used-198786-cut,input+1,n,1).error==8);
                }
            }
        }
        assert(!api->release(p.id));
    }

    // Nonzero start, constant bound and a truncated first or last read.
    bc3_program p=compile("module main;pub fn i32 evaluate(ref u8[] x){var i32 s=7;"
        "for(var usize i=1;i<4;i=i+1){s=s+(x[i] as i32);}return s;}",BC3_BYTE_COMPACT);
    uint8_t row[]={255,2,4,8};
    for(unsigned n=0;n<4;n++)assert(compare_data(p,BC3_FUEL_MAX,row,n,1).error==14);
    bc3_event ok=compare_data(p,BC3_FUEL_MAX,row,4,1);
    assert(!ok.error && ok.value==21);
    for(unsigned cut=1;cut<=640;cut++){
        assert(compare_data(p,ok.fuel_used-198786-cut,row,4,1).error==8);
    }
    assert(!api->release(p.id));

    // The first addition can overflow even when later reads would fail.
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){var i32 s=2147483646;"
        "for(var usize i=1;i<3;i=i+1){s=s+(x[i] as i32);}return s;}",BC3_BYTE_COMPACT);
    assert(compare_data(p,BC3_FUEL_MAX,row,2,1).error==6);
    assert(compare_data(p,BC3_FUEL_MAX,row,3,1).error==6);
    row[1]=1;
    row[2]=0;
    ok=compare_data(p,BC3_FUEL_MAX,row,3,1);
    assert(!ok.error && ok.value==2147483647);
    assert(!api->release(p.id));
}

static void check_checksum_calls(void){
    bc3_program p=compile(BC3_CHECKSUM_HELPERS
        "pub fn i32 evaluate(ref u8[] x){return check(ref x,2)+5;}",BC3_BYTE_COMPACT);
    uint8_t row[]={13,20,6};
    for(unsigned n=0;n<3;n++)assert(compare_data(p,BC3_FUEL_MAX,row,n,1).error==14);
    for(unsigned bad=0;bad<2;bad++){
        row[2]=6+bad;
        bc3_event ok=compare_data(p,BC3_FUEL_MAX,row,3,1);
        assert(!ok.error && ok.value==(bad?-4:11));
        assert(compare_data(p,ok.fuel_used,row,3,1).value==ok.value);
        // Cross each outstanding return, including a partially funded close.
        for(unsigned depth=0;depth<=(bad?2:3);depth++){
            for(unsigned cut=1;cut<=360;cut++){
                assert(compare_data(p,ok.fuel_used-198786*depth-cut,row,3,1).error==8);
            }
        }
    }
    assert(!api->release(p.id));

    const char rule[]=BC3_CHECKSUM_HELPERS
        "pub fn i32 evaluate(ref u8[] x){return check(ref x,x[0] as usize);}";
    bc3_event diag;
    uint8_t bytes[34];
    assert(!typed->compile_bytes((const uint8_t *)rule,strlen(rule),sizeof bytes,&p,&diag));
    for(unsigned n=7;n<sizeof bytes;n++){
        unsigned sum=7;
        for(unsigned i=0;i<n;i++){
            bytes[i]=i?(uint8_t)(i*31):n;
            sum+=bytes[i];
        }
        bytes[n]=sum%17;
        bc3_event ok=compare_data(p,BC3_FUEL_MAX,bytes,n+1,1);
        assert(!ok.error && ok.value==bytes[n]);
        assert(compare_data(p,ok.fuel_used-1,bytes,n+1,1).error==8);
        bytes[n]^=1;
        assert(compare_data(p,BC3_FUEL_MAX,bytes,n+1,1).value==-9);
    }
    assert(!api->release(p.id));
}

static void check_empty_call(void){
    bc3_program p=compile(BC3_RECORD_HELPER
        "pub fn i32 evaluate(ref u8[] x){return accumulate(ref x,x[0] as usize)+3;}",
        BC3_BYTE_COMPACT);
    uint8_t row[]={0,1,3,2,1};
    bc3_event empty=compare_data(p,BC3_FUEL_MAX,row,1,1);
    assert(!empty.error && empty.value==10);
    assert(compare_data(p,empty.fuel_used,row,1,1).value==10);
    // Cover partial setup, header, callee return and caller return.
    for(unsigned cut=1;cut<=900;cut++){
        assert(compare_data(p,empty.fuel_used-cut,row,1,1).error==8);
        assert(compare_data(p,empty.fuel_used-198786-cut,row,1,1).error==8);
        assert(compare_data(p,empty.fuel_used-397572-cut,row,1,1).error==8);
    }
    assert(compare_data(p,BC3_FUEL_MAX,row,0,1).error==14);
    row[0]=1;
    assert(compare_data(p,BC3_FUEL_MAX,row,1,1).error==14);
    bc3_event full=compare_data(p,BC3_FUEL_MAX,row,sizeof row,1);
    assert(!full.error && full.value==784);
    row[0]=0;
    assert(compare_data(p,BC3_FUEL_MAX,row,1,1).value==10);
    assert(!api->release(p.id));

    // Each call must use its own argument slot, even for the same helper.
    p=compile(BC3_RECORD_HELPER
        "pub fn i32 evaluate(ref u8[] x){return accumulate(ref x,x[0] as usize)"
        "+accumulate(ref x,x[1] as usize);}",BC3_BYTE_COMPACT);
    bc3_event mixed=compare_data(p,BC3_FUEL_MAX,row,sizeof row,1);
    assert(!mixed.error && mixed.value==788);
    row[0]=1;
    row[1]=0;
    mixed=compare_data(p,BC3_FUEL_MAX,row,sizeof row,1);
    assert(!mixed.error && mixed.value==3);
    assert(!api->release(p.id));
}

static void check_first_record(void){
    // A fault in setup must not pay for the following loop header.
    const char *src="module main;pub fn i32 evaluate(ref u8[] x){"
        "let usize n=x[0] as usize;var usize pos=1;var u8 prev=0;var i32 s=7;"
        "for(var usize i=0;i<n;i=i+1){let u8 k=x[pos];"
        "if(k<=prev){return s+(prev as i32);}"
        "let i32 q=x[pos+1] as i32;if(q==0){return -5;}"
        "let i32 w=(x[pos+2] as i32)+256*(x[pos+3] as i32);"
        "s=s+q*w;prev=k;pos=pos+4;}return s;}";
    bc3_program p=compile(src,BC3_BYTE_COMPACT);
    uint8_t data[]={0,1,3,2,1};
    assert(compare_data(p,BC3_FUEL_MAX,data,0,1).error==14);
    bc3_event empty=compare_data(p,BC3_FUEL_MAX,data,1,1);
    assert(!empty.error && empty.value==7);
    data[0]=1;
    for(unsigned n=1;n<sizeof data;n++){
        assert(compare_data(p,BC3_FUEL_MAX,data,n,1).error==14);
    }
    bc3_event ok=compare_data(p,BC3_FUEL_MAX,data,sizeof data,1);
    assert(!ok.error && ok.value==781);
    for(unsigned cut=0;cut<900;cut++){
        assert(compare_data(p,ok.fuel_used-198786-cut,data,sizeof data,1).error==8);
    }
    data[1]=0;
    bc3_event bad=compare_data(p,BC3_FUEL_MAX,data,2,1);
    assert(!bad.error && bad.value==7);
    assert(!api->release(p.id));
}

static void check_priced_records(void){
    // Padded records, displaced fields and a constant count. Each early
    // return reads state that must reflect only the successful prefix.
    const char *src="module main;pub fn i32 evaluate(ref u8[] x){"
        "var usize pos=1;var u8 prev=0;var i32 s=0;"
        "for(var usize i=0;i<4;i=i+1){let u8 k=x[pos];"
        "if(k<=prev){return s+(prev as i32);}"
        "let i32 q=x[pos+2] as i32;if(q==0){return s+(x[pos] as i32);}"
        "let i32 w=(x[pos+3] as i32)+256*(x[pos+4] as i32);"
        "s=s+q*w;prev=k;pos=pos+5;}return s;}";
    bc3_program p;
    bc3_event diag;
    uint8_t data[21]={0};
    assert(!typed->compile_bytes((const uint8_t *)src,strlen(src),sizeof data,&p,&diag));
    for(unsigned i=0;i<4;i++){
        data[1+5*i]=i+1;
        data[3+5*i]=2;
        data[4+5*i]=1;
        data[5+5*i]=1;
    }
    bc3_event ok=compare_data(p,BC3_FUEL_MAX,data,sizeof data,1);
    assert(!ok.error && ok.value==4*514);
    for(unsigned cut=0;cut<2600;cut++){
        assert(compare_data(p,ok.fuel_used-198786-cut,data,sizeof data,1).error==8);
    }
    assert(compare_data(p,BC3_FUEL_MAX,data,sizeof data-1,1).error==14);
    for(int i=0;i<4;i++){
        int pos=1+5*i;
        data[pos]=i;
        data[pos+2]=0;
        bc3_event bad=compare_data(p,BC3_FUEL_MAX,data,sizeof data,1);
        assert(!bad.error && bad.value==i*514+i);
        data[pos]=i+1;
        bad=compare_data(p,BC3_FUEL_MAX,data,sizeof data,1);
        assert(!bad.error && bad.value==i*514+i+1);
        bad=compare_data(p,BC3_FUEL_MAX,data,pos+3,1);
        assert(!bad.error && bad.value==i*514+i+1);
        data[pos+2]=2;
    }
    assert(!api->release(p.id));
}

static void check_guarded_leaves(void){
    const char *rules[]={
        "module main;pub fn i32 evaluate(ref u8[] x){if(x.len<2){return -27;}return 19;}",
        "module main;pub fn i32 evaluate(ref u8[] x){if(x.len==2){return 19;}return -27;}",
        "module main;pub fn i32 evaluate(ref u8[] x){if(x[1]==42){return -27;}return 19;}",
        "module main;pub fn i32 evaluate(ref u8[] x){if(x[1]!=42){return 19;}return -27;}"
    };
    for(unsigned i=0;i<sizeof rules/sizeof rules[0];i++){
        bc3_program p=compile(rules[i],BC3_BYTE_COMPACT);
        if(i>=2)assert(compare(p,BC3_FUEL_MAX,42,1,1).error==14);
        for(unsigned j=0;j<2;j++){
            uint8_t row[]={7,42+j};
            unsigned n=i>=2?2:1+j;
            bc3_event e=compare_data(p,BC3_FUEL_MAX,row,n,1);
            assert(!e.error && e.value==(j?19:-27));
            assert(compare_data(p,e.fuel_used,row,n,1).value==e.value);
            const uint64_t cuts[]={1,196608,196609,198786,198787,198790,198930};
            for(unsigned k=0;k<sizeof cuts/sizeof cuts[0];k++){
                assert(compare_data(p,e.fuel_used-cuts[k],row,n,1).error==8);
            }
        }
        assert(!api->release(p.id));
    }
}

static void check_linked_calls(void){
    const char rule[]=BC3_LINKED_RULE;
    bc3_event diag;
    bc3_program p;
    assert(!typed->compile_bytes((const uint8_t *)rule,strlen(rule),17,&p,&diag));
    uint8_t row[]={17,23,1,0,14,0,0,0,3};
    const uint64_t cuts[]={1,2,3,198785,198786,198787,397572,397573,596358,596359};
    for(unsigned n=5;n<=9;n+=4){
        if(n==9){row[3]=1;row[4]=5;}
        for(unsigned bad=0;bad<2;bad++){
            row[n-1]^=bad;
            bc3_event e=compare_data(p,BC3_FUEL_MAX,row,n,1);
            assert(!e.error && e.value==(bad?-10:n==5?7:1288));
            assert(compare_data(p,e.fuel_used,row,n,1).value==e.value);
            for(unsigned k=0;k<sizeof cuts/sizeof cuts[0];k++){
                assert(compare_data(p,e.fuel_used-cuts[k],row,n,1).error==8);
            }
        }
    }
    assert(!api->release(p.id));
}

static void check_header(void){
    bc3_program p=compile(BC3_HEADER_RULE,BC3_BYTE_COMPACT);
    uint8_t row[]={23,17,1,0,9,0,0,41};
    for(unsigned n=0;n<=8;n++){
        bc3_event e=compare_data(p,BC3_FUEL_MAX,row,n,1);
        assert(!e.error && e.value==(n<5?-7:n<8?-9:58));
        assert(compare_data(p,e.fuel_used,row,n,1).value==e.value);
        if(n==7){
            // Split the guard path and both returns at every nearby debit.
            for(unsigned cut=1;cut<=960;cut++){
                assert(compare_data(p,e.fuel_used-397572-cut,row,n,1).error==8);
            }
        }
    }
    row[2]=0;
    assert(compare_data(p,BC3_FUEL_MAX,row,5,1).value==32);
    row[2]=255;
    assert(compare_data(p,BC3_FUEL_MAX,row,7,1).value==-9);
    const unsigned positions[]={1,0,4};
    for(unsigned i=0;i<3;i++){
        unsigned at=positions[i];
        row[at]^=1;
        assert(compare_data(p,BC3_FUEL_MAX,row,7,1).value==-8);
        row[at]^=1;
    }
    assert(!api->release(p.id));
}

static void check_returns(void){
    bc3_program p=compile("module main;pub fn i32 evaluate(ref u8[] x){return -27;}",BC3_BYTE_COMPACT);
    bc3_event e=compare(p,BC3_FUEL_MAX,0,0,1);
    assert(!e.error && e.value==-27);
    assert(compare(p,e.fuel_used-1,0,0,1).error==8);
    assert(compare(p,e.fuel_used,0,0,1).value==-27);
    assert(!api->release(p.id));

    /* Split the literal and its negation across the 16-PC poll. */
    p=compile("module main;fn i32 decide(ref u8[] x){let i32 y=-1+1+1+1+1+1;return -27;}"
              "pub fn i32 evaluate(ref u8[] x){return decide(ref x);}",BC3_BYTE_COMPACT);
    e=compare(p,BC3_FUEL_MAX,0,0,1);
    assert(!e.error && e.value==-27);
    assert(!api->release(p.id));

    p=compile("module main;fn i32 decide(ref u8[] x){if(x.len<2){return -27;}return 19;}"
              "pub fn i32 evaluate(ref u8[] x){return decide(ref x);}",BC3_BYTE_COMPACT);
    for(uint32_t n=1;n<=2;n++){
        e=compare(p,BC3_FUEL_MAX,0,n,1);
        assert(!e.error && e.value==(n==1?-27:19));
        const uint64_t cuts[]={1,196608,196609,198656,198657,198658,198786,198787};
        for(size_t j=0;j<sizeof cuts/sizeof cuts[0];j++){
            assert(compare(p,e.fuel_used-cuts[j],0,n,1).error==8);
        }
        assert(compare(p,e.fuel_used,0,n,1).value==e.value);
    }
    assert(!api->release(p.id));

    // The low-bound exit, including the forwarding caller, uses
    // exactly 16 PCs. A longer row must still reach the ordinary VM.
    p=compile("module main;fn i32 decide(ref u8[] x){let usize n=x.len;"
              "if(n>7){return -13;}if(n<3){return -9;}return x[2] as i32;}"
              "pub fn i32 evaluate(ref u8[] x){return decide(ref x);}",BC3_BYTE_COMPACT);
    for(unsigned n=0;n<=8;n++){
        e=compare(p,BC3_FUEL_MAX,42,n,1);
        assert(!e.error && e.value==(n<3?-9:n>7?-13:42));
        assert(compare(p,e.fuel_used,42,n,1).value==e.value);
        const uint64_t cuts[]={1,198786,198787,397572,397573,397574,397717};
        for(unsigned k=0;k<sizeof cuts/sizeof cuts[0];k++){
            assert(compare(p,e.fuel_used-cuts[k],42,n,1).error==8);
        }
    }
    assert(!api->release(p.id));

    // A caller with work after the call must receive the guarded
    // result in its own register before continuing.
    p=compile("module main;fn i32 decide(ref u8[] x){let usize n=x.len;"
              "if(n<1){return -27;}if(x[0]==7){return 19;}return 3;}"
              "pub fn i32 evaluate(ref u8[] x){return decide(ref x)+4;}",BC3_BYTE_COMPACT);
    for(unsigned i=0;i<3;i++){
        e=compare(p,BC3_FUEL_MAX,i==1?7:0,i,1);
        assert(!e.error && e.value==(i==0?-23:i==1?23:7));
        assert(compare(p,e.fuel_used-1,i==1?7:0,i,1).error==8);
    }
    assert(!api->release(p.id));
}

int main(void){
    bc3_api *base=&policies.previous.previous.previous.previous.previous.previous.previous.base;
    assert(!bc_get_api_v3(3,sizeof policies,base) && base->size==sizeof policies);
    assert(!bc_get_api_v3(3,sizeof table,api) && api->size==sizeof table);
    assert(!api->context(&ctx));
    check_guarded_leaves();
    check_linked_calls();
    check_header();
    check_returns();
    check_checksum_calls();
    check_empty_call();
    check_first_record();
    check_priced_records();
    check_byte_sums();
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
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){"
              "let usize high=9223372036854775807+x.len;let usize top=18446744073709551615;"
              "if(high<top && high>=x.len && top>high && x.len<=high){return 42;}"
              "return 0;}",BC3_BYTE_COMPACT);
    ok=compare(p,BC3_FUEL_MAX,42,1,1);
    assert(!ok.error && ok.value==42);
    assert(!api->release(p.id));
    // A short run may fund several reads and still fall short of the
    // return. An earlier failed read takes precedence over that shortfall.
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){"
              "return (x[0] as i32)+(x[1] as i32)+(x[2] as i32)+(x[3] as i32);}",
              BC3_BYTE_COMPACT);
    for(uint32_t n=0;n<4;n++){
        bc3_event fault=compare(p,BC3_FUEL_MAX,7,n,1);
        assert(fault.error==14);
        for(uint64_t budget=fault.fuel_used-4;budget<=fault.fuel_used+320;budget++){
            bc3_event row=compare(p,budget,7,n,1);
            // The read needs 17 more Fuel for admission than a bounds fault consumes.
            if(budget<fault.fuel_used+17)assert(row.error==8);
            else assert(!memcmp(&fault,&row,sizeof row));
        }
    }
    ok=compare(p,BC3_FUEL_MAX,7,4,1);
    assert(!ok.error && ok.value==28);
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
    // The funded prefix starts after the first iteration. Exercise odd
    // and even prefix lengths with a negative initial accumulator.
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){var i32 s= -123;"
              "let i32 n=x[0] as i32;"
              "for(var i32 i=7;i<n;i=i+1){s=s+i;}return s;}",BC3_BYTE_COMPACT);
    int total=-123;
    for(int end=7;end<=67;end++){
        ok=compare(p,BC3_FUEL_MAX,(uint8_t)end,1,1);
        assert(!ok.error && ok.value==total);
        total+=end;
    }
    for(uint64_t n=1;n<=780;n++)
        assert(compare(p,ok.fuel_used-2048-196608-n,67,1,1).error==8);
    assert(!api->release(p.id));
    // Exact i32 endpoint, then a trap in the following iteration.
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){var i32 s=2147483632;"
              "let i32 n=x[0] as i32;"
              "for(var i32 i=0;i<n;i=i+1){s=s+i;}return s;}",BC3_BYTE_COMPACT);
    ok=compare(p,BC3_FUEL_MAX,6,1,1);
    assert(!ok.error && ok.value==2147483647);
    assert(compare(p,BC3_FUEL_MAX,7,1,1).error==6);
    assert(!api->release(p.id));
    // Conservative byte bound fails, but the actual bytes still fit.
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){var i32 s=2147483641;"
              "for(var usize i=2;i<x.len;i=i+1){s=s+(x[i] as i32);}return s;}",BC3_BYTE_COMPACT);
    ok=compare(p,BC3_FUEL_MAX,1,8,1);
    assert(!ok.error && ok.value==2147483647);
    assert(compare(p,BC3_FUEL_MAX,2,8,1).error==6);
    assert(!api->release(p.id));
    // Offset, read and widening straddle different poll and debit boundaries.
    const uint8_t row[]={99,3,88,5,77,7,66,11};
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){var i32 s=0;"
              "for(var usize i=0;i<8;i=i+2){s=s+(x[i+1] as i32);}return s;}",BC3_BYTE_COMPACT);
    ok=compare_data(p,BC3_FUEL_MAX,row,sizeof row,1);
    assert(!ok.error && ok.value==26);
    for(uint64_t n=1;n<=640;n++)
        assert(compare_data(p,ok.fuel_used-2048-196608-n,row,sizeof row,1).error==8);
    assert(compare_data(p,BC3_FUEL_MAX,row,sizeof row-1,1).error==14);
    assert(!api->release(p.id));
    // A second reader must see the computed offset even after the load.
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){let usize j=(x[1] as usize)+2;"
              "let u8 b=x[j];if(j==5){return b as i32;}return 0;}",BC3_BYTE_COMPACT);
    ok=compare_data(p,BC3_FUEL_MAX,row,sizeof row,1);
    assert(!ok.error && ok.value==7);
    assert(!api->release(p.id));
    // Consecutive length guards retain the length for a later affine
    // test. Short-circuit on each key before reading a missing byte.
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){let usize len=x.len;"
              "if(len>7){return -7;}if(len<2){return -2;}"
              "if(x[1]!=91 || x[2]!=33 || x[3]!=254){return -3;}"
              "let usize n=x[0] as usize;if(n>1 || len!=4+3*n){return -4;}"
              "if(n==0){return 17;}return 18;}",BC3_BYTE_COMPACT);
    uint8_t frame_data[]={1,91,33,254,0,0,0,0};
    const int expected_lengths[]={-2,-2,0,0,-4,-4,-4,18,-7};
    for(unsigned n=0;n<=8;n++){
        ok=compare_data(p,BC3_FUEL_MAX,frame_data,n,1);
        if(n==2 || n==3)assert(ok.error==14);
        else assert(!ok.error && ok.value==expected_lengths[n]);
    }
    for(unsigned i=1;i<=3;i++){
        frame_data[i]^=1;
        ok=compare_data(p,BC3_FUEL_MAX,frame_data,i+1,1);
        assert(!ok.error && ok.value==-3);
        for(uint64_t n=1;n<=480;n++)
            assert(compare_data(p,ok.fuel_used-2048-196608-n,frame_data,i+1,1).error==8);
        frame_data[i]^=1;
    }
    frame_data[0]=0;
    ok=compare_data(p,BC3_FUEL_MAX,frame_data,4,1);
    assert(!ok.error && ok.value==17);
    frame_data[0]=255;
    ok=compare_data(p,BC3_FUEL_MAX,frame_data,7,1);
    assert(!ok.error && ok.value==-4);
    assert(!api->release(p.id));
    // Validate the join slots for both short-circuit directions. A skipped
    // read must never trap, while the same read on a taken path must trap.
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){"
              "if(x[0]!=70 || x[1]!=66 || x[2]!=1){return 1;}"
              "let usize count=x[3] as usize;"
              "if(count>2 || x.len!=4+2*count){return 2;}"
              "if(x[4]==5 && x[5]==8){return 42;}return 3;}",BC3_BYTE_COMPACT);
    uint8_t packet[]={70,66,1,1,5,8,0,0};
    for(unsigned i=0;i<3;i++){
        packet[i]^=1;
        ok=compare_data(p,BC3_FUEL_MAX,packet,i+1,1);
        assert(!ok.error && ok.value==1);
        packet[i]^=1;
        assert(compare_data(p,BC3_FUEL_MAX,packet,i+1,1).error==14);
    }
    ok=compare_data(p,BC3_FUEL_MAX,packet,6,1);
    assert(!ok.error && ok.value==42);
    for(uint64_t n=1;n<=1152;n++)
        assert(compare_data(p,ok.fuel_used-2048-196608-n,packet,6,1).error==8);
    assert(compare_data(p,BC3_FUEL_MAX,packet,5,1).value==2);
    packet[3]=3;
    assert(compare_data(p,BC3_FUEL_MAX,packet,4,1).value==2);
    packet[3]=2;
    assert(compare_data(p,BC3_FUEL_MAX,packet,8,1).value==42);
    packet[4]=4;
    assert(compare_data(p,BC3_FUEL_MAX,packet,8,1).value==3);
    assert(!api->release(p.id));
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){"
              "if(x[0]==5 && x[1]==8){return 42;}return 3;}",BC3_BYTE_COMPACT);
    assert(compare(p,BC3_FUEL_MAX,4,1,1).value==3);
    assert(compare(p,BC3_FUEL_MAX,5,1,1).error==14);
    assert(!api->release(p.id));
    // A shared byte and a shared comparison remain live after the branch.
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){"
              "let u8 b=x[0];let bool hit=b==7;"
              "if(hit && x[1]==8){return 42;}if(hit){return b as i32;}return 0;}",BC3_BYTE_COMPACT);
    assert(compare(p,BC3_FUEL_MAX,7,2,1).value==7);
    assert(compare(p,BC3_FUEL_MAX,6,1,1).value==0);
    assert(!api->release(p.id));
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){"
              "let usize n=9223372036854775807+x.len;"
              "if(x.len==5+2*n){return 1;}return 0;}",BC3_BYTE_COMPACT);
    assert(compare(p,BC3_FUEL_MAX,0,1,1).error==6);
    assert(!api->release(p.id));
    // The prepared offset blocks may end before a byte read, its widening,
    // or a slot store. Check every debit around those splits and the return.
    const uint8_t record[]={0,3,7,5,11,9,13,17};
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){"
              "var usize pos=x[0] as usize;var i32 sum=0;"
              "for(var usize i=0;i<3;i=i+1){"
              "let u8 key=x[pos+1];if(key==0 || key>20){return -1;}"
              "sum=sum+(x[pos+2] as i32);pos=pos+2;}return sum;}",BC3_BYTE_COMPACT);
    ok=compare_data(p,BC3_FUEL_MAX,record,sizeof record,1);
    assert(!ok.error && ok.value==31);
    for(uint64_t n=1;n<=1300;n++)
        assert(compare_data(p,ok.fuel_used-2048-196608-n,record,sizeof record,1).error==8);
    for(uint32_t n=1;n<7;n++){
        bc3_event fault=compare_data(p,BC3_FUEL_MAX,record,n,1);
        assert(fault.error==14);
        assert(compare_data(p,fault.fuel_used+16,record,n,1).error==8);
        bc3_event admitted=compare_data(p,fault.fuel_used+17,record,n,1);
        assert(!memcmp(&admitted,&fault,sizeof fault));
    }
    assert(!api->release(p.id));
    // Large counters must fall back to full-width checked arithmetic.
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){"
              "var usize i=18446744073709551614;i=i+1;return x[i+1] as i32;}",BC3_BYTE_COMPACT);
    assert(compare(p,BC3_FUEL_MAX,0,1,1).error==6);
    assert(!api->release(p.id));
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){"
              "var usize i=2147483648;i=i+1;return x[i+1] as i32;}",BC3_BYTE_COMPACT);
    assert(compare(p,BC3_FUEL_MAX,0,1,1).error==14);
    assert(!api->release(p.id));
    // Signed i32 operations use a wider cell, but must trap at each
    // original instruction, even when a later operation would cancel it.
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){"
              "let i32 k=x[0] as i32;return ( -1073741824*k)-1+1;}",BC3_BYTE_COMPACT);
    ok=compare(p,BC3_FUEL_MAX,1,1,1);
    assert(!ok.error && ok.value== -1073741824);
    bc3_event sub_fault=compare(p,BC3_FUEL_MAX,2,1,1);
    bc3_event mul_fault=compare(p,BC3_FUEL_MAX,3,1,1);
    assert(sub_fault.error==6 && mul_fault.error==6 && sub_fault.offset!=mul_fault.offset);
    assert(compare(p,sub_fault.fuel_used-1,2,1,1).error==8);
    assert(compare(p,mul_fault.fuel_used-1,3,1,1).error==8);
    assert(!api->release(p.id));
    // Adjacent little-endian fields at zero and nonzero displacements.
    const uint8_t words[]={255,255,0,128,7,0,1,2};
    const unsigned steps[]={2,4,8};
    for(unsigned j=0;j<3;j++){
        char source[512];
        const unsigned step=steps[j];
        const char *lo=j?"pos+2":"pos";
        const char *hi=j?"pos+3":"pos+1";
        int size=snprintf(source,sizeof source,
            "module main;pub fn i32 evaluate(ref u8[] x){var usize pos=0;var i32 s=0;"
            "for(var usize i=0;i<%u;i=i+1){"
            "let i32 word=(x[%s] as i32)+256*(x[%s] as i32);"
            "s=s+word;pos=pos+%u;}return s;}",8/step,lo,hi,step);
        assert(size>0 && (size_t)size<sizeof source);
        p=compile(source,BC3_BYTE_COMPACT);
        ok=compare_data(p,BC3_FUEL_MAX,words,sizeof words,1);
        assert(!ok.error && ok.value==(j==0?98823:j==1?33281:32768));
        for(uint64_t n=1;n<=320*(8/step);n++)
            assert(compare_data(p,ok.fuel_used-2048-196608-n,words,sizeof words,1).error==8);
        unsigned end=8-step+(j?4:2);
        bc3_event low=compare_data(p,BC3_FUEL_MAX,words,end-2,1);
        bc3_event high=compare_data(p,BC3_FUEL_MAX,words,end-1,1);
        assert(low.error==14 && high.error==14 && low.offset!=high.offset);
        assert(compare_data(p,high.fuel_used+16,words,end-1,1).error==8);
        bc3_event admitted=compare_data(p,high.fuel_used+17,words,end-1,1);
        assert(!memcmp(&high,&admitted,sizeof high));
        assert(!api->release(p.id));
    }
    // An early return precedes a missing field. The high byte may also
    // have other readers, in which case it must stay materialized.
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){var usize pos=0;"
              "if(x[pos]==0){return 42;}let i32 hi=x[pos+1] as i32;"
              "return (x[pos] as i32)+256*hi+hi;}",BC3_BYTE_COMPACT);
    assert(compare(p,BC3_FUEL_MAX,0,1,1).value==42);
    assert(compare(p,BC3_FUEL_MAX,1,1,1).error==14);
    assert(compare(p,BC3_FUEL_MAX,1,2,1).value==258);
    assert(!api->release(p.id));
    // The compared byte remains available after the branch. A guard
    // failure must return before reading the following truncated record.
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){var usize pos=0;var i32 s=0;"
              "while(pos<x.len){let u8 k=x[pos+1];if(k>200){return s;}"
              "s=s+(k as i32);pos=pos+2;}return s;}",BC3_BYTE_COMPACT);
    uint8_t keys[]={0,1,0,2,0,3,0,4};
    ok=compare_data(p,BC3_FUEL_MAX,keys,8,1);
    assert(!ok.error && ok.value==10);
    for(uint64_t n=1;n<=1280;n++)
        assert(compare_data(p,ok.fuel_used-2048-196608-n,keys,8,1).error==8);
    assert(compare_data(p,BC3_FUEL_MAX,keys,7,1).error==14);
    keys[5]=201;
    ok=compare_data(p,BC3_FUEL_MAX,keys,7,1);
    assert(!ok.error && ok.value==3);
    assert(!api->release(p.id));
    // The previous key must be reloaded on each iteration. Reject equal
    // or decreasing keys before attempting to read a truncated value.
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){var usize pos=0;var u8 prev=0;"
              "var i32 s=0;let usize n=x.len;while(pos<n){let u8 k=x[pos];"
              "if(k<=prev){return -1;}prev=k;s=s+(x[pos+1] as i32);pos=pos+2;}return s;}",
              BC3_BYTE_COMPACT);
    uint8_t ordered[]={1,7,128,9,255,11};
    ok=compare_data(p,BC3_FUEL_MAX,ordered,6,1);
    assert(!ok.error && ok.value==27);
    for(uint64_t n=1;n<=1024;n++)
        assert(compare_data(p,ok.fuel_used-2048-196608-n,ordered,6,1).error==8);
    assert(compare_data(p,BC3_FUEL_MAX,ordered,5,1).error==14);
    for(unsigned k=127;k<=128;k++){
        ordered[4]=(uint8_t)k;
        ok=compare_data(p,BC3_FUEL_MAX,ordered,5,1);
        assert(!ok.error && ok.value==-1);
    }
    assert(!api->release(p.id));
    // The displaced header must exit exactly at the input length.
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){var usize pos=0;var i32 s=0;"
              "while(pos+2<x.len){s=s+(x[pos+2] as i32);pos=pos+2;}return s;}",BC3_BYTE_COMPACT);
    for(unsigned n=0;n<=6;n++){
        ok=compare_data(p,BC3_FUEL_MAX,ordered,n,1);
        assert(!ok.error && ok.value==(n<3?0:n<5?128:256));
    }
    assert(!api->release(p.id));
    // A guard may return before a missing value. Otherwise the first
    // missing byte and every partial debit must match the reference VM.
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){var usize pos=0;var i32 s=0;"
              "while(pos+1<x.len){if(x[pos+1]>250){return s;}"
              "s=s+(x[pos+2] as i32);pos=pos+2;}return s;}",BC3_BYTE_COMPACT);
    uint8_t rows[]={0,1,10,2,20,3,30,4};
    ok=compare_data(p,BC3_FUEL_MAX,rows,7,1);
    assert(!ok.error && ok.value==60);
    for(uint64_t n=1;n<=1280;n++)
        assert(compare_data(p,ok.fuel_used-2048-196608-n,rows,7,1).error==8);
    assert(compare_data(p,BC3_FUEL_MAX,rows,8,1).error==14);
    rows[7]=251;
    ok=compare_data(p,BC3_FUEL_MAX,rows,8,1);
    assert(!ok.error && ok.value==60);
    assert(!api->release(p.id));
    // Direct indexing with a different step, crossing the i32 limit
    // only on the last iteration.
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){var usize pos=0;var i32 s=2147483392;"
              "while(pos<x.len){s=s+(x[pos] as i32);pos=pos+3;}return s;}",BC3_BYTE_COMPACT);
    ok=compare_data(p,BC3_FUEL_MAX,words,3,1);
    assert(!ok.error && ok.value==2147483647);
    assert(compare_data(p,BC3_FUEL_MAX,words,4,1).error==6);
    assert(!api->release(p.id));
    // Upper and lower i32 boundaries with independent cursor and counter.
    // Check a partial final iteration and the exact faulting addition.
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){var usize pos=1;var i32 s=2147483640;"
              "for(var usize i=0;i<4;i=i+2){let i32 value=x[pos] as i32;"
              "s=s+value;pos=pos+3;}return s;}",BC3_BYTE_COMPACT);
    uint8_t counts[]={0,4,0,0,3};
    ok=compare_data(p,BC3_FUEL_MAX,counts,5,1);
    assert(!ok.error && ok.value==2147483647);
    counts[4]=4;
    bc3_event over=compare_data(p,BC3_FUEL_MAX,counts,5,1);
    assert(over.error==6);
    assert(compare_data(p,over.fuel_used-1,counts,5,1).error==8);
    assert(compare_data(p,BC3_FUEL_MAX,counts,4,1).error==14);
    assert(!api->release(p.id));
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){var usize pos=1;var i32 s=-2147483640;"
              "for(var usize i=0;i<4;i=i+2){let i32 value=0-(x[pos] as i32);"
              "s=s+value;pos=pos+3;}return s;}",BC3_BYTE_COMPACT);
    ok=compare_data(p,BC3_FUEL_MAX,counts,5,1);
    assert(!ok.error && ok.value==INT32_MIN);
    counts[4]=5;
    assert(compare_data(p,BC3_FUEL_MAX,counts,5,1).error==6);
    assert(!api->release(p.id));
    // Put a real call above PC 127. Each increment emits a load,
    // literal, addition and store. Check arithmetic after returning.
    char late_call[1024]="module main;fn i32 field(ref u8[] x){return x[0] as i32;}"
                         "pub fn i32 evaluate(ref u8[] x){var i32 n=0;";
    for(unsigned i=0;i<32;i++)strcat(late_call,"n=n+1;");
    strcat(late_call,"return n+field(ref x)-3;}");
    p=compile(late_call,BC3_BYTE_COMPACT);
    ok=compare(p,BC3_FUEL_MAX,13,1,1);
    assert(!ok.error && ok.value==42);
    assert(compare(p,ok.fuel_used-1,13,1,1).error==8);
    assert(compare(p,BC3_FUEL_MAX,13,0,1).error==14);
    assert(!api->release(p.id));
    // Consecutive record spans inside a callee must resume the caller
    // at the correct PC, including a guard exit and a final read fault.
    p=compile("module main;fn i32 subtotal(ref u8[] x){var usize pos=0;var i32 s=0;"
              "while(pos<x.len){if(x[pos]>200){return s;}"
              "s=s+(x[pos+1] as i32);pos=pos+2;}return s;}"
              "pub fn i32 evaluate(ref u8[] x){return 7+subtotal(ref x);}",BC3_BYTE_COMPACT);
    uint8_t chained[]={1,10,2,20,3,30,4,40};
    ok=compare_data(p,BC3_FUEL_MAX,chained,8,1);
    assert(!ok.error && ok.value==107);
    bc3_event missing=compare_data(p,BC3_FUEL_MAX,chained,7,1);
    assert(missing.error==14);
    for(uint64_t fuel=missing.fuel_used-320;fuel<=missing.fuel_used+17;fuel++){
        bc3_event row=compare_data(p,fuel,chained,7,1);
        if(fuel<missing.fuel_used+17)assert(row.error==8);
        else assert(!memcmp(&row,&missing,sizeof row));
    }
    chained[6]=201;
    ok=compare_data(p,BC3_FUEL_MAX,chained,7,1);
    assert(!ok.error && ok.value==67);
    assert(!api->release(p.id));
    // The second loop must decode its own stride and field offset
    // even when the first loop already occupies the prepared slot.
    p=compile("module main;fn i32 pairs(ref u8[] x){var usize pos=0;var u8 prev=0;"
              "var i32 s=0;let usize n=x.len;while(pos<n){let u8 k=x[pos];"
              "if(k<=prev){return -1;}prev=k;s=s+(x[pos+1] as i32);pos=pos+2;}return s;}"
              "fn i32 triples(ref u8[] x){var usize pos=0;var u8 prev=0;"
              "var i32 s=0;let usize n=x.len;while(pos<n){let u8 k=x[pos];"
              "if(k<=prev){return -2;}prev=k;s=s+(x[pos+2] as i32);pos=pos+3;}return s;}"
              "pub fn i32 evaluate(ref u8[] x){return pairs(ref x)+triples(ref x);}",BC3_BYTE_COMPACT);
    uint8_t two_loops[]={1,7,2,9,3,11};
    ok=compare_data(p,BC3_FUEL_MAX,two_loops,6,1);
    assert(!ok.error && ok.value==40);
    assert(compare_data(p,ok.fuel_used-1,two_loops,6,1).error==8);
    assert(compare_data(p,BC3_FUEL_MAX,two_loops,4,1).error==14);
    two_loops[3]=1;
    ok=compare_data(p,BC3_FUEL_MAX,two_loops,6,1);
    assert(!ok.error && ok.value==17);
    assert(!api->release(p.id));
    // The weighted tail must commit the saved key and both increments.
    // The product and running sum have separate i32 fault locations.
    const char *weighted=
        "module main;pub fn i32 evaluate(ref u8[] x){var usize pos=0;var u8 prev=0;"
        "var i32 s=0;let i32 factor=10000000;"
        "for(var usize i=0;i<3;i=i+1){let u8 k=x[pos];if(k<=prev){return -1;}"
        "let i32 q=x[pos+1] as i32;s=s+q*factor;prev=k;pos=pos+2;}return s;}";
    p=compile(weighted,BC3_BYTE_COMPACT);
    uint8_t items[]={1,100,2,110,3,4};
    ok=compare_data(p,BC3_FUEL_MAX,items,6,1);
    assert(!ok.error && ok.value==2140000000);
    for(uint64_t n=1;n<=1280;n++)
        assert(compare_data(p,ok.fuel_used-2048-196608-n,items,6,1).error==8);
    items[4]=2;
    ok=compare_data(p,BC3_FUEL_MAX,items,5,1);
    assert(!ok.error && ok.value==-1);
    items[4]=3;
    assert(compare_data(p,BC3_FUEL_MAX,items,5,1).error==14);
    items[5]=5;
    bc3_event sum_fault=compare_data(p,BC3_FUEL_MAX,items,6,1);
    items[5]=215;
    bc3_event product_fault=compare_data(p,BC3_FUEL_MAX,items,6,1);
    assert(sum_fault.error==6 && product_fault.error==6 && sum_fault.offset!=product_fault.offset);
    assert(!api->release(p.id));
    // Similar expressions with a different multiplier or nonadjacent
    // fields must keep their exact original operands.
    p=compile("module main;pub fn i32 evaluate(ref u8[] x){var usize pos=0;"
              "let i32 a=(x[pos] as i32)+255*(x[pos+1] as i32);"
              "let i32 b=(x[pos] as i32)+256*(x[pos+2] as i32);return a+b;}",BC3_BYTE_COMPACT);
    ok=compare_data(p,BC3_FUEL_MAX,words,3,1);
    assert(!ok.error && ok.value==65535);
    assert(!api->release(p.id));
    const uint8_t scalar[]="module main;fn i32 evaluate(i32 x){return x;}";
    bc3_event diag;
    assert(!api->compile(scalar,sizeof scalar-1,32,&p,&diag));
    assert(table.byte_path(p.id,&path)==BC3_MISMATCH && path==77);
    assert(!api->release(p.id));
    assert(!api->release(ctx));
    puts("PASS compact byte path, reference parity, Fuel boundaries and general fallback");
}
