/* Supply the same deterministic BOOTTIME to the registry and the Fairy VM.
   The fixture links the real SDK objects, including the production clock codec. */
#define _GNU_SOURCE
#include "transport.h"
#include "abi3_record_call.h"
#include "abi3_header.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

static uint64_t ticks;
static unsigned reads,expire_at,fail_at;
static int one_ns_early;
static bc3_api *revoke_api;
static bc3_handle revoke_plan;
static uintptr_t registry_sp,vm_sp;
int __real_clock_gettime(clockid_t, struct timespec *);
int __wrap_clock_gettime(clockid_t clock, struct timespec *out){
    if(clock!=CLOCK_BOOTTIME || !ticks)return __real_clock_gettime(clock,out);
    if(expire_at || fail_at || revoke_plan){
        ++reads;
        if(reads==1)registry_sp=(uintptr_t)&clock;
        if(reads==2)vm_sp=(uintptr_t)&clock;
        if(reads==4 && revoke_plan){
            assert(!revoke_api->revoke(revoke_plan));
            revoke_plan=0;
        }
        if(reads==fail_at)return -1;
        if(reads==expire_at)ticks+=100000; /* 10 ms */
    }
    out->tv_sec=(time_t)(ticks/10000000);
    out->tv_nsec=(long)(ticks%10000000)*100;
    if(one_ns_early && reads==expire_at){
        if(!out->tv_nsec){out->tv_sec--;out->tv_nsec=1000000000;}
        out->tv_nsec--;
    }
    return 0;
}

static unsigned bindings;
bc3_serial __real_bc3_bind_serial(const void *,void *,uint64_t);
bc3_serial __wrap_bc3_bind_serial(const void *image,void *bank,uint64_t fuel){
    ++bindings;
    return __real_bc3_bind_serial(image,bank,fuel);
}

static void byte_poll_interval(void){
    bc3_api_118 table;
    bc3_api *api=&table.previous.previous.previous.previous.previous.base;
    bc3_api_113 *typed=&table.previous.previous;
    assert(!bc_get_api_v3(3,sizeof table,api) && api->size==sizeof table);
    const char source[]="module main;pub fn i32 evaluate(ref u8[] x){"
                        "let usize n=x.len;while(n>0){}return 42;}";
    bc3_program p;
    bc3_event e;
    assert(!typed->compile_bytes((const uint8_t *)source,strlen(source),1,&p,&e));
    uint32_t path;
    assert(!table.byte_path(p.id,&path) && path==BC3_BYTE_COMPACT);
    bc3_approval a={.generation=1,.fuel_ceiling=BC3_FUEL_MAX,.deadline_ceiling_ms=10};
    memcpy(a.digest,p.digest,64);
    bc3_handle ctx,plan;
    assert(!api->context(&ctx) && !api->plan(p.id,&a,BC3_FUEL_MAX,10,&plan));
    assert(!api->release(p.id));

    // Read 1 sets the deadline, read 2 checks entry. After the one-time
    // input metadata, every instruction in the branch loop costs one Fuel.
    uint64_t last=0;
    const uint8_t byte=1;
    for(unsigned stop=2;stop<=10;stop++){
        reads=0;
        expire_at=stop;
        assert(!typed->eval_bytes(ctx,plan,&byte,1,&e));
        assert(e.error==30 && !e.value && reads==stop);
        if(stop==2){
            // Same clock wrapper at registry entry and the first compact
            // poll. Detect a saved-VM frame leaking into optimized dispatch.
            assert(registry_sp && vm_sp && registry_sp>vm_sp);
            printf("compact entry stack delta %zu bytes\n",(size_t)(registry_sp-vm_sp));
#ifdef BC3_OPTIMIZED_BUILD
            assert(registry_sp-vm_sp<16384);
#endif
        }
        if(stop>=4)assert(e.fuel_used==last+16);
        last=e.fuel_used;
    }
    // Single-row strict reads 3, 6 and 18 are the same original
    // boundaries as the second VM clock in the three bulk policies.
    bc3_api_144 policies;
    bc3_api *base=&policies.previous.previous.previous.previous.previous.previous.previous.base;
    assert(!bc_get_api_v3(3,sizeof policies,base) && base->size==sizeof policies);
    const uint32_t offsets[]={0,1};
    bc3_limits budget={.total_fuel=BC3_FUEL_MAX,.deadline_ms=1000,.workspace_bytes=1<<20,
                       .output_bytes=sizeof e,.workers=1,.chunk_rows=1};
    for(unsigned mode=16;mode<=256;mode*=4){
        bc3_event expected,actual;
        bc3_progress report;
        reads=0;
        expire_at=2+mode/16;
        assert(!typed->eval_bytes(ctx,plan,&byte,1,&expected) && expected.error==30);
        reads=0;
        expire_at=5;
        assert(!policies.bulk_bytes_policy(ctx,plan,&byte,1,offsets,1,&budget,mode,&actual,1,&report));
        assert(report.completed==1 && report.fuel_used==expected.fuel_used);
        assert(!memcmp(&actual,&expected,sizeof actual));
        // A failed sampled read must stop at that same 16/64/256-PC
        // boundary, including when intermediate polls skipped the clock.
        reads=0;
        expire_at=0;
        fail_at=5;
        memset(&actual,0,sizeof actual);
        assert(!policies.bulk_bytes_policy(ctx,plan,&byte,1,offsets,1,&budget,mode,&actual,1,&report));
        assert(report.completed==1 && report.fuel_used==expected.fuel_used);
        assert(!memcmp(&actual,&expected,sizeof actual));
        fail_at=0;
    }
    // Failure to read BOOTTIME at an interior poll must stop at the
    // same instruction and charge the same Fuel as an expired deadline.
    bc3_event expired=e;
    reads=0;
    expire_at=0;
    fail_at=10;
    assert(!typed->eval_bytes(ctx,plan,&byte,1,&e) && reads==10);
    assert(!memcmp(&e,&expired,sizeof e));
    fail_at=0;
    // The finite row must still be checked on exit, after its final poll.
    reads=0;
    expire_at=3;
    assert(!typed->eval_bytes(ctx,plan,NULL,0,&e) && e.error==30 && reads==3);
    expire_at=0;
    assert(!typed->eval_bytes(ctx,plan,NULL,0,&e) && !e.error && e.value==42);
    // A poll one nanosecond early must reach the exit check. Exercise
    // both ordinary uptime and a deadline too large to scale to ns.
    const uint64_t starts[]={9999999,UINT64_MAX/100+1};
    const uint64_t saved=ticks;
    bc3_event boundary_event;
    for(unsigned i=0;i<2;i++){
        for(int early=0;early<=1;early++){
            ticks=starts[i];
            reads=0;
            expire_at=2;
            one_ns_early=early;
            assert(!typed->eval_bytes(ctx,plan,NULL,0,&boundary_event) && boundary_event.error==30);
            assert(reads==2u+(unsigned)early);
        }
    }
    ticks=saved;
    one_ns_early=0;
    expire_at=0;
    // An expired row must not poison the next row in the same window.
    // Reads 1 and 2 start the batch and preflight. Read 5 checks row 1
    // on exit. Each remaining empty row gets a fresh deadline.
    bc3_event results[3];
    const uint32_t ends[]={0,0,0,0};
    bc3_limits limits={.total_fuel=3ULL*BC3_FUEL_MAX,.deadline_ms=1000,
                       .workspace_bytes=1<<20,.output_bytes=sizeof results,.workers=1,.chunk_rows=2};
    bc3_progress progress;
    bc3_workspace prior={0};
    assert(!bc3_current_workspace);
    bc3_current_workspace=&prior;
    bindings=0;
    reads=0;
    expire_at=5;
    assert(!table.previous.bulk_bytes(ctx,plan,NULL,0,ends,3,&limits,results,3,&progress));
    assert(bindings==1); /* Two windows share one binding. */
    assert(progress.fast && progress.completed==3 && progress.fuel_used==3*e.fuel_used);
    assert(results[0].error==30 && !results[0].value && results[0].fuel_used==e.fuel_used);
    assert(!memcmp(results+1,&e,sizeof e) && !memcmp(results+2,&e,sizeof e));
    assert(bc3_current_workspace==&prior && bc3_revoked());

    // Expire the batch before row 2. No part of the window may escape.
    limits.deadline_ms=10;
    memset(results,0x5a,sizeof results);
    bc3_event untouched[3];
    memcpy(untouched,results,sizeof results);
    reads=0;
    expire_at=6;
    assert(table.previous.bulk_bytes(ctx,plan,NULL,0,ends,3,&limits,results,3,&progress)==BC3_DEADLINE);
    assert(bindings==2); /* A new request binds again, even on timeout. */
    assert(!progress.completed && progress.fuel_used==e.fuel_used);
    assert(!memcmp(results,untouched,sizeof results));
    assert(bc3_current_workspace==&prior && bc3_revoked());
    bc3_current_workspace=NULL;
    expire_at=0;
    assert(!typed->eval_bytes(ctx,plan,NULL,0,results) && !memcmp(results,&e,sizeof e));
    // Revoke after the first VM generation check. Even with a
    // 256-PC clock interval the next 16-PC poll must stop this row.
    reads=0;
    expire_at=3;
    assert(!typed->eval_bytes(ctx,plan,&byte,1,&e) && e.error==30);
    expire_at=0;
    reads=0;
    revoke_api=api;
    revoke_plan=plan;
    memcpy(results,untouched,sizeof results);
    assert(policies.bulk_bytes_policy(ctx,plan,&byte,1,offsets,1,&budget,256,
                                      results,1,&progress)==BC3_REVOKED);
    assert(!revoke_plan && progress.fast && !progress.completed && progress.fuel_used==e.fuel_used);
    assert(!memcmp(results,untouched,sizeof results));
    revoke_api=NULL;
    puts("PASS compact serial windows, per-row expiry, staged timeout and TLS restoration");
    assert(!api->release(plan) && !api->release(ctx));
    // A precomputed return still pays the entry prefix on an expired
    // first poll and the full debit when the exit clock expires.
    const char guarded[]="module main;pub fn i32 evaluate(ref u8[] x){"
                         "if(x[0]==42){return -27;}return 19;}";
    assert(!typed->compile_bytes((const uint8_t *)guarded,strlen(guarded),1,&p,&e));
    memcpy(a.digest,p.digest,64);
    assert(!api->context(&ctx) && !api->plan(p.id,&a,BC3_FUEL_MAX,10,&plan));
    assert(!api->release(p.id));
    for(unsigned stop=4;stop<=5;stop++){
        bc3_event pair[2];
        for(unsigned ref=0;ref<2;ref++){
            budget.flags=ref?BC3_REFERENCE:0;
            reads=0;
            expire_at=stop;
            assert(!table.previous.bulk_bytes(ctx,plan,&byte,1,offsets,1,&budget,pair+ref,1,&progress));
            assert(progress.completed==1 && progress.fast==!ref && pair[ref].error==30);
        }
        assert(!memcmp(pair,pair+1,sizeof *pair));
    }
    budget.flags=0;
    expire_at=0;
    assert(!api->release(plan) && !api->release(ctx));
    puts("PASS byte entry, 16-instruction polling across branches and exit deadline");
    // Expire each interior poll through the length-mismatch return.
    const char compound_header[]=BC3_HEADER_RULE;
    const uint8_t short_row[]={23,17,1,0,9,0,0};
    const uint32_t short_ends[]={0,sizeof short_row};
    assert(!typed->compile_bytes((const uint8_t *)compound_header,strlen(compound_header),8,&p,&e));
    memcpy(a.digest,p.digest,64);
    assert(!api->context(&ctx) && !api->plan(p.id,&a,BC3_FUEL_MAX,10,&plan));
    assert(!api->release(p.id));
    for(unsigned stop=4;stop<=8;stop++){
        bc3_event pair[2];
        for(unsigned ref=0;ref<2;ref++){
            budget.flags=ref?BC3_REFERENCE:0;
            reads=0;
            expire_at=stop;
            assert(!table.previous.bulk_bytes(ctx,plan,short_row,sizeof short_row,short_ends,1,
                                              &budget,pair+ref,1,&progress));
            assert(progress.completed==1 && progress.fast==!ref && pair[ref].error==30);
        }
        assert(!memcmp(pair,pair+1,sizeof *pair));
    }
    budget.flags=0;
    expire_at=0;
    assert(!api->release(plan) && !api->release(ctx));
    const char fields[]="module main;pub fn i32 evaluate(ref u8[] x){"
                        "var usize pos=0;var i32 total=0;"
                        "for(var usize i=0;i<16;i=i+1){"
                        "let i32 word=(x[pos+2] as i32)+256*(x[pos+3] as i32);"
                        "total=total+word;pos=pos+4;}return total;}";
    uint8_t rows[64];
    memset(rows,1,sizeof rows);
    assert(!typed->compile_bytes((const uint8_t *)fields,strlen(fields),sizeof rows,&p,&e));
    assert(!table.byte_path(p.id,&path) && path==BC3_BYTE_COMPACT);
    memcpy(a.digest,p.digest,64);
    assert(!api->context(&ctx) && !api->plan(p.id,&a,BC3_FUEL_MAX,10,&plan));
    assert(!api->release(p.id));
    // 1.34 charges across all polls, including between adjacent reads.
    const uint64_t fields_fuel[]={
        180289,180594,180755,180916,181077,181383,181399,181705,181721,182027,
        182188,182349,182510,182671,182977,182993,183299,183315,183621,183637,
        183943,184104,184265,184426,184587,184893,184909,185215,185231,185537,384335
    };
    for(unsigned stop=2;stop<2+sizeof fields_fuel/sizeof fields_fuel[0];stop++){
        reads=0;
        expire_at=stop;
        assert(!typed->eval_bytes(ctx,plan,rows,sizeof rows,&e));
        assert(e.fuel_used==fields_fuel[stop-2]);
        assert(e.error==30 && !e.value && reads==stop);
    }
    expire_at=0;
    assert(!typed->eval_bytes(ctx,plan,rows,sizeof rows,&e) && !e.error && e.value==4112);
    assert(!api->release(plan) && !api->release(ctx));
    const char header[]="module main;pub fn i32 evaluate(ref u8[] x){"
                        "if(x[0]!=70 || x[1]!=66 || x[2]!=1){return 1;}"
                        "let usize n=x[3] as usize;"
                        "if(n>2 || x.len!=4+2*n){return 2;}"
                        "if(x[4]==5 && x[5]==8){return 42;}return 3;}";
    const uint8_t packet[]={70,66,1,1,5,8};
    assert(!typed->compile_bytes((const uint8_t *)header,strlen(header),8,&p,&e));
    assert(!table.byte_path(p.id,&path) && path==BC3_BYTE_COMPACT);
    memcpy(a.digest,p.digest,64);
    assert(!api->context(&ctx) && !api->plan(p.id,&a,BC3_FUEL_MAX,10,&plan));
    assert(!api->release(p.id));
    // 1.32 entry, interior polls and final exit on the valid header.
    const uint64_t header_fuel[]={180231,180681,181131,181437,380227};
    for(unsigned stop=2;stop<2+sizeof header_fuel/sizeof header_fuel[0];stop++){
        reads=0;
        expire_at=stop;
        assert(!typed->eval_bytes(ctx,plan,packet,sizeof packet,&e));
        assert(e.fuel_used==header_fuel[stop-2]);
        assert(e.error==30 && !e.value && reads==stop);
    }
    expire_at=0;
    assert(!typed->eval_bytes(ctx,plan,packet,sizeof packet,&e) && !e.error && e.value==42);
    assert(!api->release(plan) && !api->release(ctx));
    // v1.39 charges through a length range, chained byte comparisons
    // and a bounded size expression. Include both short-circuit exits.
    const char bounds[]="module main;pub fn i32 evaluate(ref u8[] x){let usize len=x.len;"
                        "if(len>7){return -7;}if(len<2){return -2;}"
                        "if(x[1]!=91 || x[2]!=33 || x[3]!=254){return -3;}"
                        "let usize n=x[0] as usize;if(n>1 || len!=4+3*n){return -4;}"
                        "if(n==0){return 17;}return 18;}";
    const uint8_t frames[][7]={{1,91,33,254},{1,91,0},{255,91,33,254}};
    assert(!typed->compile_bytes((const uint8_t *)bounds,strlen(bounds),7,&p,&e));
    memcpy(a.digest,p.digest,64);
    assert(!api->context(&ctx) && !api->plan(p.id,&a,BC3_FUEL_MAX,10,&plan));
    assert(!api->release(p.id));
    const uint64_t guard_cost[][5]={
        {180232,180826,181132,181148,379934},
        {180232,180826,379622},
        {180232,180826,181132,379926}
    };
    const int answers[]={18,-3,-4};
    for(unsigned i=0;i<3;i++){
        for(unsigned j=0;j<5 && guard_cost[i][j];j++){
            reads=0;
            expire_at=j+2;
            assert(!typed->eval_bytes(ctx,plan,frames[i],7,&e));
            assert(e.error==30 && !e.value && reads==j+2);
            assert(e.fuel_used==guard_cost[i][j]);
        }
        expire_at=0;
        assert(!typed->eval_bytes(ctx,plan,frames[i],7,&e));
        assert(!e.error && e.value==answers[i]);
    }
    assert(!api->release(plan) && !api->release(ctx));
    // The second VM poll lands before the wrapper close, before
    // its return, or inside the negative literal after one extra guard.
    const char *guards[]={
        "if(x[0]!=42){return -27;}",
        "if(x[0]!=42){return 27;}",
        "if(n<1){return 2;}if(x[0]!=42){return -27;}"
    };
    const int guarded_values[]={-27,27,-27};
    for(unsigned k=0;k<3;k++){
        char rule[320];
        int size=snprintf(rule,sizeof rule,
            "module main;fn i32 decide(ref u8[] x){let usize n=x.len;if(n>7){return 1;}"
            "%sreturn 9;}pub fn i32 evaluate(ref u8[] x){return decide(ref x);}",guards[k]);
        assert(size>0 && (size_t)size<sizeof rule);
        assert(!typed->compile_bytes((const uint8_t *)rule,size,7,&p,&e));
        memcpy(a.digest,p.digest,64);
        assert(!api->context(&ctx) && !api->plan(p.id,&a,BC3_FUEL_MAX,10,&plan));
        assert(!api->release(p.id));
        bc3_event stopped[2];
        for(unsigned ref=0;ref<2;ref++){
            bc3_progress report;
            budget.flags=ref?BC3_REFERENCE:0;
            reads=0;
            expire_at=5;
            assert(!table.previous.bulk_bytes(ctx,plan,packet,1,offsets,1,&budget,&stopped[ref],1,&report));
            assert(report.completed==1 && report.fast==!ref && stopped[ref].error==30);
        }
        assert(!memcmp(stopped,stopped+1,sizeof *stopped));
        budget.flags=0;
        expire_at=0;
        assert(!typed->eval_bytes(ctx,plan,packet,1,&e) && !e.error && e.value==guarded_values[k]);
        assert(!api->release(plan) && !api->release(ctx));
    }
    /* Poll immediately before or after the forwarding wrapper closes its view.
       Each row records the three deadline stops observed with 1.40. */
    const char *forwarded[]={
        "module main;fn i32 decide(ref u8[] x){let i32 y=1+1+1+1+1;return -27;}"
        "pub fn i32 evaluate(ref u8[] x){return decide(ref x);}",
        "module main;fn i32 decide(ref u8[] x){let i32 y=-1+1+1+1;return -27;}"
        "pub fn i32 evaluate(ref u8[] x){return decide(ref x);}"
    };
    const uint64_t forward_cost[][3]={{180231,529016,727802},{180231,529144,727801}};
    for(unsigned k=0;k<2;k++){
        assert(!typed->compile_bytes((const uint8_t *)forwarded[k],strlen(forwarded[k]),7,&p,&e));
        assert(!table.byte_path(p.id,&path) && path==BC3_BYTE_COMPACT);
        memcpy(a.digest,p.digest,64);
        assert(!api->context(&ctx) && !api->plan(p.id,&a,BC3_FUEL_MAX,10,&plan));
        assert(!api->release(p.id));
        for(unsigned i=0;i<3;i++){
            reads=0;
            expire_at=i+2;
            assert(!typed->eval_bytes(ctx,plan,packet,6,&e));
            assert(e.error==30 && !e.value && reads==i+2 && e.fuel_used==forward_cost[k][i]);
        }
        expire_at=0;
        assert(!typed->eval_bytes(ctx,plan,packet,6,&e) && !e.error && e.value==-27);
        assert(!api->release(plan) && !api->release(ctx));
    }
    const char counted[]="module main;pub fn i32 evaluate(ref u8[] x){var i32 s=0;"
                         "for(var usize i=0;i<x.len;i=i+1){s=s+(x[i] as i32);}return s;}";
    uint8_t data[32];
    memset(data,3,sizeof data);
    assert(!typed->compile_bytes((const uint8_t *)counted,strlen(counted),sizeof data,&p,&e));
    assert(!table.byte_path(p.id,&path) && path==BC3_BYTE_COMPACT);
    memcpy(a.digest,p.digest,64);
    assert(!api->context(&ctx) && !api->plan(p.id,&a,BC3_FUEL_MAX,10,&plan));
    assert(!api->release(p.id));
    // 1.27 charges for 16-instruction polls moving through the 15-PC
    // loop, including the length and index metadata debits.
    const uint64_t charged[]={
        180257,180706,181011,181316,181621,181926,182231,182680,182985,183290,
        183595,183900,184350,184655,184960,185265,185570,185875,186180
    };
    for(unsigned stop=2;stop<2+sizeof charged/sizeof charged[0];stop++){
        reads=0;
        expire_at=stop;
        assert(!typed->eval_bytes(ctx,plan,data,sizeof data,&e));
        assert(e.error==30 && !e.value && reads==stop);
        assert(e.fuel_used==charged[stop-2]);
    }
    // Five setup PCs plus 15 per byte place the last poll at each
    // of the four PCs of the terminating test for lengths 5 through 8.
    for(unsigned n=5;n<=8;n++){
        const uint32_t ends[]={0,n};
        bc3_event expected,actual;
        bc3_progress report;
        budget.total_fuel=BC3_FUEL_MAX;
        budget.flags=BC3_REFERENCE;
        reads=0;
        expire_at=4+n;
        assert(!table.previous.bulk_bytes(ctx,plan,data,n,ends,1,&budget,&expected,1,&report));
        assert(expected.error==30 && report.completed==1 && !report.fast);
        budget.flags=0;
        reads=0;
        assert(!table.previous.bulk_bytes(ctx,plan,data,n,ends,1,&budget,&actual,1,&report));
        assert(report.completed==1 && report.fast && reads==expire_at+1);
        assert(!memcmp(&actual,&expected,sizeof actual));
    }
    expire_at=0;
    assert(!typed->eval_bytes(ctx,plan,data,sizeof data,&e) && !e.error && e.value==96);
    assert(!api->release(plan));
    // Compare every interior clock in three full 16-byte cycles with
    // the saved VM. Start one byte into storage and leave an odd tail.
    const char *sums[]={counted,
        "module main;pub fn i32 evaluate(ref u8[] x){let usize end=x.len;var i32 s=0;"
        "for(var usize i=0;i<end;i=i+1){s=s+(x[i] as i32);}return s;}"};
    uint8_t storage[66];
    for(unsigned i=0;i<sizeof storage;i++)storage[i]=(uint8_t)(i*137);
    const uint32_t sum_ends[]={0,65};
    budget.total_fuel=BC3_FUEL_MAX;
    for(unsigned shape=0;shape<2;shape++){
        assert(!typed->compile_bytes((const uint8_t *)sums[shape],strlen(sums[shape]),65,&p,&e));
        assert(!table.byte_path(p.id,&path) && path==BC3_BYTE_COMPACT);
        memcpy(a.digest,p.digest,64);
        assert(!api->plan(p.id,&a,BC3_FUEL_MAX,10,&plan));
        assert(!api->release(p.id));
        for(unsigned mode=16;mode<=256;mode*=4){
            for(unsigned poll=0;poll<=48;poll+=mode/16){
                bc3_progress report;
                bc3_event expected,actual;
                budget.flags=BC3_REFERENCE;
                reads=0;
                expire_at=4+poll;
                assert(!table.previous.bulk_bytes(ctx,plan,storage+1,65,sum_ends,1,&budget,&expected,1,&report));
                assert(expected.error==30 && report.completed==1 && !report.fast);
                budget.flags=0;
                reads=0;
                expire_at=4+poll/(mode/16);
                assert(!policies.bulk_bytes_policy(ctx,plan,storage+1,65,sum_ends,1,&budget,mode,&actual,1,&report));
                assert(report.completed==1 && report.fast && report.fuel_used==expected.fuel_used);
                assert(!memcmp(&actual,&expected,sizeof actual));
            }
        }
        expire_at=0;
        assert(!api->release(plan));
    }
    // Original v1.35 debits at polls inside a guarded strided sum.
    const char records[]="module main;pub fn i32 evaluate(ref u8[] x){var usize pos=0;var i32 s=0;"
                         "while(pos+2<x.len){if(x[pos+1]>250){return s;}"
                         "s=s+(x[pos+2] as i32);pos=pos+2;}return s;}";
    assert(!typed->compile_bytes((const uint8_t *)records,strlen(records),sizeof data,&p,&e));
    memcpy(a.digest,p.digest,64);
    assert(!api->plan(p.id,&a,BC3_FUEL_MAX,10,&plan));
    assert(!api->release(p.id));
    const uint64_t record_fuel[]={
        180257,180706,180867,181172,181477,181783,182088,182249,182699,
        182859,183165,183470,183775,184081,184386,184547,184852,185157,
        185463,185768,185929,186379,186539,186845,187150,187455,386243
    };
    for(unsigned stop=2;stop<2+sizeof record_fuel/sizeof record_fuel[0];stop++){
        reads=0;
        expire_at=stop;
        assert(!typed->eval_bytes(ctx,plan,data,sizeof data,&e));
        assert(e.error==30 && !e.value && reads==stop);
        assert(e.fuel_used==record_fuel[stop-2]);
    }
    expire_at=0;
    assert(!typed->eval_bytes(ctx,plan,data,sizeof data,&e) && !e.error && e.value==45);
    assert(!api->release(plan));
    // v1.35 polls across signed multiply-add, saved key and both steps.
    const char weighted[]="module main;pub fn i32 evaluate(ref u8[] x){var usize pos=0;var i32 s=0;"
                          "var u8 prev=0;let i32 factor=-7;"
                          "for(var usize i=0;i<16;i=i+1){let u8 k=x[pos];if(k<prev){return -1;}"
                          "let i32 q=x[pos+1] as i32;s=s+q*factor;prev=k;pos=pos+2;}return s;}";
    assert(!typed->compile_bytes((const uint8_t *)weighted,strlen(weighted),sizeof data,&p,&e));
    memcpy(a.digest,p.digest,64);
    assert(!api->plan(p.id,&a,BC3_FUEL_MAX,10,&plan));
    assert(!api->release(p.id));
    const uint64_t weighted_fuel[]={
        180257,180417,180723,180884,181045,181351,181367,181673,
        181689,181995,182156,182317,182623,182639,182945,182961,
        183267,183428,183589,183895,183911,184217,184233,184539,
        184700,184861,185167,185183,185489,185505,384291
    };
    for(unsigned stop=2;stop<2+sizeof weighted_fuel/sizeof weighted_fuel[0];stop++){
        reads=0;
        expire_at=stop;
        assert(!typed->eval_bytes(ctx,plan,data,sizeof data,&e));
        assert(e.error==30 && !e.value && reads==stop);
        assert(e.fuel_used==weighted_fuel[stop-2]);
    }
    expire_at=0;
    assert(!typed->eval_bytes(ctx,plan,data,sizeof data,&e) && !e.error && e.value==-336);
    assert(!api->release(plan));
    // A bound held in a register makes this a 14-PC reduction. Begin
    // at a nonzero offset and check polls after multiple full cycles.
    const char range[]="module main;pub fn i32 evaluate(ref u8[] x){let usize end=x.len;"
                       "var i32 s=7;for(var usize i=3;i<end;i=i+1){s=s+(x[i] as i32);}return s;}";
    assert(!typed->compile_bytes((const uint8_t *)range,strlen(range),sizeof data,&p,&e));
    memcpy(a.digest,p.digest,64);
    assert(!api->plan(p.id,&a,BC3_FUEL_MAX,10,&plan));
    assert(!api->release(p.id));
    const uint64_t range_fuel[]={
        180257,180706,180867,181028,181189,181350,181656,181817,181978,
        182139,182300,182461,182622,182928,183089,183250,183411,183572,
        183733,183894,184200,184361,184522,184683,184844,185005,185166,383952
    };
    for(unsigned stop=2;stop<2+sizeof range_fuel/sizeof range_fuel[0];stop++){
        reads=0;
        expire_at=stop;
        assert(!typed->eval_bytes(ctx,plan,data,sizeof data,&e));
        assert(e.error==30 && !e.value && reads==stop);
        assert(e.fuel_used==range_fuel[stop-2]);
    }
    expire_at=0;
    assert(!typed->eval_bytes(ctx,plan,data,sizeof data,&e) && !e.error && e.value==94);
    assert(!api->release(plan));
    // Poll charges from 1.37 across ordered key guards and loop exits.
    const char ordered[]="module main;pub fn i32 evaluate(ref u8[] x){var usize pos=0;"
                         "var u8 prev=0;var i32 s=0;let usize n=x.len;while(pos<n){"
                         "let u8 k=x[pos];if(k<=prev){return -1;}prev=k;"
                         "s=s+(x[pos+1] as i32);pos=pos+2;}return s;}";
    uint8_t pairs[32];
    for(unsigned i=0;i<sizeof pairs;i++)pairs[i]=(uint8_t)(i+1);
    assert(!typed->compile_bytes((const uint8_t *)ordered,strlen(ordered),sizeof pairs,&p,&e));
    memcpy(a.digest,p.digest,64);
    assert(!api->plan(p.id,&a,BC3_FUEL_MAX,10,&plan));
    assert(!api->release(p.id));
    const uint64_t ordered_fuel[]={
        180257,180706,180867,181173,181334,181640,181801,182107,
        182268,182429,182735,183041,183202,183363,183669,183830,
        184136,184297,184603,184764,184925,185231,185537,384335
    };
    for(unsigned stop=2;stop<2+sizeof ordered_fuel/sizeof ordered_fuel[0];stop++){
        reads=0;
        expire_at=stop;
        assert(!typed->eval_bytes(ctx,plan,pairs,sizeof pairs,&e));
        assert(e.error==30 && !e.value && reads==stop);
        assert(e.fuel_used==ordered_fuel[stop-2]);
    }
    expire_at=0;
    assert(!typed->eval_bytes(ctx,plan,pairs,sizeof pairs,&e) && !e.error && e.value==272);
    assert(!api->release(plan));
    // Ordered records with a checked quantity and little-endian price.
    // Compare every interior clock against the original 16-PC interpreter.
    const char priced[]="module main;pub fn i32 evaluate(ref u8[] x){"
        "let usize count=x[0] as usize;var usize pos=1;var u8 prev=0;var i32 s=0;"
        "for(var usize i=0;i<count;i=i+1){let u8 k=x[pos];if(k<=prev){return -4;}"
        "let i32 q=x[pos+1] as i32;if(q==0){return -5;}"
        "let i32 w=(x[pos+2] as i32)+256*(x[pos+3] as i32);"
        "s=s+q*w;prev=k;pos=pos+4;}return s;}";
    uint8_t prices[49]={12};
    for(unsigned i=0;i<12;i++){
        prices[1+i*4]=i+1;
        prices[2+i*4]=i+2;
        prices[3+i*4]=3;
        prices[4+i*4]=1;
    }
    assert(!typed->compile_bytes((const uint8_t *)priced,strlen(priced),sizeof prices,&p,&e));
    assert(!table.byte_path(p.id,&path) && path==BC3_BYTE_COMPACT);
    memcpy(a.digest,p.digest,64);
    assert(!api->plan(p.id,&a,BC3_FUEL_MAX,10,&plan));
    assert(!api->release(p.id));
    const uint32_t price_ends[]={0,sizeof prices};
    for(unsigned mode=16;mode<=256;mode*=4){
        for(unsigned poll=0;poll<=32;poll+=mode/16){
            bc3_progress report;
            bc3_event expected,actual;
            budget.flags=BC3_REFERENCE;
            reads=0;
            expire_at=4+poll;
            assert(!table.previous.bulk_bytes(ctx,plan,prices,sizeof prices,price_ends,1,
                                              &budget,&expected,1,&report));
            assert(expected.error==30 && report.completed==1 && !report.fast);
            budget.flags=0;
            reads=0;
            expire_at=4+poll/(mode/16);
            assert(!policies.bulk_bytes_policy(ctx,plan,prices,sizeof prices,price_ends,1,
                                               &budget,mode,&actual,1,&report));
            assert(report.completed==1 && report.fast && report.fuel_used==expected.fuel_used);
            assert(!memcmp(&actual,&expected,sizeof actual));
        }
    }
    expire_at=0;
    assert(!typed->eval_bytes(ctx,plan,prices,sizeof prices,&e) && !e.error && e.value==90*259);
    assert(!api->release(plan));
    // Eleven caller PCs leave five credits inside the nine-PC setup.
    // Interrupt before the third literal and compare the paid prefix.
    const char setup[]="module main;fn i32 sum(ref u8[] x){"
        "var usize pos=1;var u8 prev=0;var i32 s=7;"
        "for(var usize i=0;i<1;i=i+1){let u8 k=x[pos];if(k<=prev){return -4;}"
        "let i32 q=x[pos+1] as i32;if(q==0){return -5;}"
        "let i32 w=(x[pos+2] as i32)+256*(x[pos+3] as i32);"
        "s=s+q*w;prev=k;pos=pos+4;}return s;}"
        "pub fn i32 evaluate(ref u8[] x){let i32 v=(x[0] as i32)+1+1+1;return sum(ref x)+v;}";
    assert(!typed->compile_bytes((const uint8_t *)setup,strlen(setup),sizeof prices,&p,&e));
    memcpy(a.digest,p.digest,64);
    assert(!api->plan(p.id,&a,BC3_FUEL_MAX,10,&plan));
    assert(!api->release(p.id));
    bc3_event interrupted[2];
    for(unsigned ref=0;ref<2;ref++){
        bc3_progress report;
        budget.flags=ref?BC3_REFERENCE:0;
        reads=0;
        expire_at=5;
        assert(!table.previous.bulk_bytes(ctx,plan,prices,sizeof prices,price_ends,1,
                                          &budget,&interrupted[ref],1,&report));
        assert(report.completed==1 && report.fast==!ref && interrupted[ref].error==30);
    }
    assert(!memcmp(interrupted,interrupted+1,sizeof *interrupted));
    budget.flags=0;
    expire_at=0;
    assert(!typed->eval_bytes(ctx,plan,prices,sizeof prices,&e) && !e.error && e.value==540);
    assert(!api->release(plan));
    // Vary the call alignment so the 16-PC clock can split any
    // literal/store pair, the loop comparison or the callee return.
    const uint8_t zero=0;
    for(unsigned pad=0;pad<16;pad++){
        char source_text[640];
        int size=snprintf(source_text,sizeof source_text,BC3_RECORD_HELPER
            "pub fn i32 evaluate(ref u8[] x){let i32 y=%s1%.*s;"
            "return accumulate(ref x,x[0] as usize)+y;}",
            pad%2?"-":"",(int)(pad/2)*2,"+1+1+1+1+1+1+1");
        assert(size>0 && (size_t)size<sizeof source_text);
        assert(!typed->compile_bytes((const uint8_t *)source_text,size,1,&p,&e));
        memcpy(a.digest,p.digest,64);
        assert(!api->plan(p.id,&a,BC3_FUEL_MAX,10,&plan));
        assert(!api->release(p.id));
        for(unsigned ref=0;ref<2;ref++){
            bc3_progress report;
            budget.flags=ref?BC3_REFERENCE:0;
            reads=0;
            expire_at=5+(5+pad)/16;
            assert(!table.previous.bulk_bytes(ctx,plan,&zero,1,offsets,1,
                                              &budget,&interrupted[ref],1,&report));
            assert(report.completed==1 && report.fast==!ref && interrupted[ref].error==30);
        }
        assert(!memcmp(interrupted,interrupted+1,sizeof *interrupted));
        budget.flags=0;
        expire_at=0;
        assert(!typed->eval_bytes(ctx,plan,&zero,1,&e) && !e.error);
        assert(e.value==7+(pad%2?-1:1)+(int)(pad/2));
        assert(!api->release(plan));
    }
    // Move the poll through the checksum exit, caller branch and
    // forwarded result. Compare the original interrupted Fuel prefix.
    const uint8_t checksum[]={13,20,6};
    const uint32_t checksum_ends[]={0,3};
    for(unsigned pad=0;pad<16;pad++){
        char source_text[640];
        int size=snprintf(source_text,sizeof source_text,"%s"
            "pub fn i32 evaluate(ref u8[] x){let i32 y=%s1%.*s;return check(ref x,2)+y;}",
            BC3_CHECKSUM_HELPERS,pad%2?"-":"",(int)(pad/2)*2,"+1+1+1+1+1+1+1");
        assert(size>0 && (size_t)size<sizeof source_text);
        assert(!typed->compile_bytes((const uint8_t *)source_text,size,3,&p,&e));
        memcpy(a.digest,p.digest,64);
        assert(!api->plan(p.id,&a,BC3_FUEL_MAX,10,&plan));
        assert(!api->release(p.id));
        for(unsigned ref=0;ref<2;ref++){
            bc3_progress report;
            budget.flags=ref?BC3_REFERENCE:0;
            reads=0;
            expire_at=4+(42+pad+15)/16;
            assert(!table.previous.bulk_bytes(ctx,plan,checksum,3,checksum_ends,1,
                                              &budget,&interrupted[ref],1,&report));
            assert(report.completed==1 && report.fast==!ref && interrupted[ref].error==30);
        }
        assert(!memcmp(interrupted,interrupted+1,sizeof *interrupted));
        budget.flags=0;
        expire_at=0;
        assert(!typed->eval_bytes(ctx,plan,checksum,3,&e) && !e.error);
        assert(e.value==6+(pad%2?-1:1)+(int)(pad/2));
        assert(!api->release(plan));
    }
    // Cross repeated two-byte poll windows and compare every sampled
    // deadline against the equivalent original 16-PC boundary.
    const char long_check[]=BC3_CHECKSUM_HELPERS
        "pub fn i32 evaluate(ref u8[] x){return check(ref x,64);}";
    uint8_t many[65]={0};
    many[64]=7;
    assert(!typed->compile_bytes((const uint8_t *)long_check,strlen(long_check),65,&p,&e));
    memcpy(a.digest,p.digest,64);
    assert(!api->plan(p.id,&a,BC3_FUEL_MAX,10,&plan));
    assert(!api->release(p.id));
    for(unsigned mode=16;mode<=256;mode*=4){
        for(unsigned poll=0;poll<=56;poll+=mode/16){
            bc3_progress report;
            budget.flags=BC3_REFERENCE;
            reads=0;
            expire_at=4+poll;
            assert(!table.previous.bulk_bytes(ctx,plan,many,65,sum_ends,1,&budget,interrupted,1,&report));
            assert(report.completed==1 && !report.fast && interrupted[0].error==30);
            budget.flags=0;
            reads=0;
            expire_at=4+poll/(mode/16);
            assert(!policies.bulk_bytes_policy(ctx,plan,many,65,sum_ends,1,&budget,mode,
                                               interrupted+1,1,&report));
            assert(report.completed==1 && report.fast);
            assert(!memcmp(interrupted,interrupted+1,sizeof *interrupted));
        }
    }
    expire_at=0;
    assert(!typed->eval_bytes(ctx,plan,many,65,&e) && !e.error && e.value==7);
    assert(!api->release(plan));
    // Match every original poll through both linked calls, including
    // the boundary immediately before the checksum call.
    const char linked[]=BC3_LINKED_RULE;
    uint8_t linked_row[]={17,23,1,0,14,0,0,0,3};
    assert(!typed->compile_bytes((const uint8_t *)linked,strlen(linked),17,&p,&e));
    memcpy(a.digest,p.digest,64);
    assert(!api->plan(p.id,&a,BC3_FUEL_MAX,10,&plan));
    assert(!api->release(p.id));
    for(unsigned n=5;n<=9;n+=4){
        const uint32_t ends[]={0,n};
        if(n==9){linked_row[3]=1;linked_row[4]=5;}
        for(unsigned mode=16;mode<=256;mode*=4){
            for(unsigned poll=0;poll<(n==5?9u:16u);poll+=mode/16){
                bc3_progress report;
                budget.flags=BC3_REFERENCE;
                reads=0;
                expire_at=4+poll;
                assert(!table.previous.bulk_bytes(ctx,plan,linked_row,n,ends,1,&budget,interrupted,1,&report));
                assert(report.completed==1 && !report.fast && interrupted[0].error==30);
                budget.flags=0;
                reads=0;
                expire_at=4+poll/(mode/16);
                assert(!policies.bulk_bytes_policy(ctx,plan,linked_row,n,ends,1,&budget,mode,
                                                   interrupted+1,1,&report));
                assert(report.completed==1 && report.fast);
                assert(!memcmp(interrupted,interrupted+1,sizeof *interrupted));
            }
        }
    }
    expire_at=0;
    assert(!api->release(plan));
    // A 17-PC recurrence sometimes crosses two polls. Check every
    // original 1.41 deadline debit, including the last result check.
    const char recurrence[]="module main;pub fn i32 evaluate(ref u8[] x){var i32 s=x[0] as i32;"
                            "for(var i32 i=0;i<32;i=i+1){s=(s*3+i)%251;}return s;}";
    assert(!typed->compile_bytes((const uint8_t *)recurrence,strlen(recurrence),sizeof data,&p,&e));
    assert(!table.byte_path(p.id,&path) && path==BC3_BYTE_COMPACT);
    memcpy(a.digest,p.digest,64);
    assert(!api->plan(p.id,&a,BC3_FUEL_MAX,10,&plan));
    assert(!api->release(p.id));
    for(unsigned stop=2;stop<=37;stop++){
        reads=0;
        expire_at=stop;
        assert(!typed->eval_bytes(ctx,plan,data,sizeof data,&e));
        assert(e.error==30 && !e.value && reads==stop);
        uint64_t expected=stop==2?180257:stop==37?379888:180562+16*(stop-3);
        assert(e.fuel_used==expected);
    }
    expire_at=0;
    assert(!typed->eval_bytes(ctx,plan,data,sizeof data,&e) && !e.error && e.value==85);
    assert(!api->release(plan));
    // Closed-form accumulation must still stop at every original poll.
    const char series[]="module main;pub fn i32 evaluate(ref u8[] x){var i32 s=0;"
                        "for(var i32 i=7;i<71;i=i+1){s=s+i;}return s;}";
    assert(!typed->compile_bytes((const uint8_t *)series,strlen(series),sizeof data,&p,&e));
    memcpy(a.digest,p.digest,64);
    assert(!api->plan(p.id,&a,BC3_FUEL_MAX,10,&plan));
    assert(!api->release(p.id));
    for(unsigned stop=2;stop<=52;stop++){
        reads=0;
        expire_at=stop;
        assert(!typed->eval_bytes(ctx,plan,data,sizeof data,&e));
        assert(e.error==30 && !e.value && reads==stop);
        if(stop>=4)assert(e.fuel_used==last+16);
        last=e.fuel_used;
    }
    expire_at=0;
    assert(!typed->eval_bytes(ctx,plan,data,sizeof data,&e) && !e.error && e.value==2464);
    assert(!api->release(plan) && !api->release(ctx));
}

int main(void){
    bc3_api api;
    assert(!bc_get_api_v3(3,sizeof api,&api) && api.size==sizeof api);
    const char source[]="module main; fn i32 inc(i32 x){return x+1;}"
                        "fn i32 evaluate(i32 x){return inc(x);}";
    bc3_program program;
    bc3_event diag;
    assert(!api.compile((const uint8_t *)source,strlen(source),32,&program,&diag));
    bc3_approval approval={.generation=1,.fuel_ceiling=256,.deadline_ceiling_ms=1000};
    memcpy(approval.digest,program.digest,64);
    bc3_handle plan,ctx;
    assert(!api.plan(program.id,&approval,256,10,&plan));
    assert(!api.release(program.id) && !api.context(&ctx));

    ticks=10000000;
    bc3_event full;
    assert(!api.eval(ctx,plan,76,&full) && !full.error && full.value==77);
    const uint64_t duration=10*10000; /* 10 ms in 100 ns ticks */
    uint64_t previous_charge=0;
    for(unsigned boundary=0;boundary<3;++boundary){
        const uint64_t start=ticks+duration;
        ticks=start;
        assert(!api.begin(ctx,plan,76));
        bc3_event event;
        memset(&event,0x5a,sizeof event);
        bc3_event original;
        memcpy(&original,&event,sizeof event);
        ticks=start+duration/2;
        assert(api.step(ctx,1,&event)==BC3_YIELD);
        assert(!memcmp(&event,&original,sizeof event));
        assert(api.release(plan)==BC3_BUSY);
        ticks=start+duration-1+boundary;
        assert(!api.step(ctx,32,&event));
        if(boundary==0){
            assert(!memcmp(&event,&full,sizeof event));
        }else{
            assert(event.error==30 && event.value==0);
            assert(event.fuel_used>0 && event.fuel_used<full.fuel_used);
            if(boundary==1)previous_charge=event.fuel_used;
            else assert(event.fuel_used==previous_charge);
        }
        memcpy(&original,&event,sizeof event);
        assert(api.step(ctx,1,&event)==BC3_INVALID);
        assert(!memcmp(&event,&original,sizeof event));
        assert(api.cancel(ctx)==BC3_INVALID);
        assert(!api.eval(ctx,plan,76,&event) && !memcmp(&event,&full,sizeof event));
    }
    assert(!api.release(plan) && !api.release(ctx));
    byte_poll_interval();
    puts("PASS yielded invocation preserves absolute deadline and releases terminal state");
}
