#define _GNU_SOURCE
#include "brownie_v5.h"
#include <assert.h>
#include <pthread.h>
#include <stdio.h>
#include <string.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>

static bc5_api api;
static bc5_route_v1 routes;
static bc5_pipeline_v1 pipes;
static bc5_telemetry_v1 meters;
static bc5_route *route;
static _Thread_local int during;
static unsigned reads;
static void *swap(void *unused){
    (void)unused;
    assert(!routes.publish(route,1,2));
    return NULL;
}
// Publish from another thread during the first stage's VM poll.
int clock_gettime(clockid_t id,struct timespec *out){
    if(!during || id!=CLOCK_BOOTTIME)return (int)syscall(SYS_clock_gettime,id,out);
    if(during==1 && ++reads==3){
        pthread_t worker;
        assert(!pthread_create(&worker,NULL,swap,NULL));
        assert(!pthread_join(worker,NULL));
    }
    out->tv_sec=during==2 && reads++>0?110:100;
    out->tv_nsec=0;
    return 0;
}
static bc5_stage prepare(const char *src,uint64_t gen,bc5_image **image,bc5_approval *grant){
    bc5_descriptor d;
    bc5_result event;
    assert(!api.compile((const uint8_t *)src,strlen(src),image,&d,&event));
    *grant=(bc5_approval){.generation=gen,.limits={1000,1000,8}};
    memcpy(grant->digest,d.digest,64);
    bc5_plan *plan;
    assert(!api.approve(*image,grant,&plan));
    return (bc5_stage){plan,grant->limits};
}
static void check_events(void){
    bc5_image *im;
    bc5_approval grant;
    bc5_stage s=prepare("rule calc(x: i64): i64 { if x < 0 { fail Negative }\nreturn 12 / x }",5,&im,&grant);
    bc5_counters stats;
    assert(meters.read(s.plan,&stats)==BC5_DENIED);
    assert(!meters.enable(s.plan));
    uint64_t fuel=0;
    bc5_result result;
    for(int64_t x=-1;x<=1;x++){
        assert(!api.execute(s.plan,&s.limits,(const uint8_t *)&x,8,&result));
        fuel+=result.fuel_used;
    }
    assert(!meters.enable(s.plan));
    int64_t x=1;
    assert(api.execute(s.plan,&s.limits,(const uint8_t *)&x,7,&result)==BC5_ARGUMENT);
    reads=0;during=2;
    assert(api.execute(s.plan,&s.limits,(const uint8_t *)&x,8,&result)==BC5_DEADLINE);
    during=0;
    assert(!api.revoke(im,5));
    assert(api.execute(s.plan,&s.limits,(const uint8_t *)&x,8,&result)==BC5_REVOKED);
    assert(!meters.read(s.plan,&stats));
    assert(stats.generation==5 && stats.executions==6 && stats.fuel==fuel);
    assert(stats.returned==1 && stats.failed==1 && stats.trapped==1);
    assert(stats.deadlines==1 && stats.revoked==1 && stats.rejected==1);
    api.drop_plan(s.plan);
    api.drop_image(im);
}
static bc5_shadow_v1 shadows;
static uint64_t delivered;
static uint64_t respond(void *ctx,const bc5_pipeline_result *active){
    assert(active->count==1 && active->stages[0].generation==1);
    delivered++;
    unsigned mode=*(unsigned *)ctx;
    if(mode==1){reads=0;during=2;}
    if(mode==2)assert(!routes.discard(route,2));
    if(mode==3){
        assert(active->stages[0].outcome==BC5_FAIL);
        assert(!strcmp(active->stages[0].reason,"Negative"));
    }else assert(active->stages[0].value==7);
    return 1;
}

static void check_shadow(void){
    assert(bc5_query_extension(BC5_EXT_SHADOW,1,sizeof shadows-1,&shadows)==BC5_LIMIT);
    assert(!bc5_query_extension(BC5_EXT_SHADOW,1,sizeof shadows,&shadows));
    bc5_image *a,*b,*c;
    bc5_approval grant;
    const char *gate="rule f(x: i64): i64 { if x < 0 { fail Negative }\nreturn x }";
    bc5_stage initial=prepare(gate,1,&a,&grant);
    bc5_stage stages[]={prepare("rule f(x: i64): i64 { return x }",2,&b,&grant),
                        prepare(gate,2,&c,&grant)};
    assert(!routes.create(&initial,1,&route));
    assert(!routes.stage(route,1,stages,2));
    bc5_shadow *pair;
    assert(shadows.acquire(route,1,3,&pair)==BC5_DENIED);
    assert(!shadows.acquire(route,1,2,&pair));
    int64_t x=7;
    unsigned mode=1;
    assert(!shadows.execute(pair,(uint8_t *)&x,8,respond,&mode));
    during=0;
    bc5_shadow_report report;
    assert(!shadows.read(pair,&report));
    assert(report.incomparable==1 && report.candidate_deadlines==1 && delivered==1);
    mode=3;x=-1;
    assert(!shadows.execute(pair,(uint8_t *)&x,8,respond,&mode));
    assert(!shadows.read(pair,&report));
    assert(report.matched==1 && report.failure_stage_changes==1 && !report.different);
    mode=2;x=7;
    assert(!shadows.execute(pair,(uint8_t *)&x,8,respond,&mode));
    assert(shadows.publish(route,pair)==BC5_DENIED);
    assert(!api.revoke(c,2));
    mode=0;
    assert(!shadows.execute(pair,(uint8_t *)&x,8,respond,&mode));
    assert(!shadows.read(pair,&report));
    assert(delivered==4 && report.matched==2 && report.incomparable==2);
    assert(report.candidate_revocations==1 && !report.clock_errors && report.candidate_cpu_ns);
    shadows.close(pair);
    routes.close(route);
    api.drop_plan(initial.plan);
    api.drop_plan(stages[0].plan);
    api.drop_plan(stages[1].plan);
    api.drop_image(a);
    api.drop_image(b);
    api.drop_image(c);
    puts("PASS shadow delivery, candidate timeout, failure stages, discard and revocation");
}

static uint64_t check_delivery(void *ctx,const bc5_pipeline_result *active){
    const bc5_result *expected=ctx;
    assert(active->count==1);
    const bc5_result *actual=&active->stages[0];
    assert(actual->generation==1 && actual->outcome==expected->outcome);
    assert(actual->error==expected->error && !strcmp(actual->reason,expected->reason));
    if(actual->outcome==BC5_RETURN)assert(actual->value==expected->value);
    delivered++;
    return 1000;
}

static void check_shadow_identity(void){
    bc5_image *a,*b;
    bc5_approval grant;
    bc5_stage old=prepare("rule f(x: i64): i64 { if x < 0 { fail Negative }\n"
                          "return x + 1 }",1,&a,&grant);
    bc5_stage next=prepare("rule f(x: i64): i64 { if x < 0 { fail Invalid }\n"
                           "if x > 10 { return 12 / (x - x) }\n"
                           "if x == 0 { return 1 }\nreturn x + 2 }",2,&b,&grant);
    bc5_route *r;
    bc5_shadow *pair;
    assert(!routes.create(&old,1,&r));
    assert(!routes.stage(r,1,&next,1));
    assert(!shadows.acquire(r,1,2,&pair));
    const int64_t inputs[]={1,-1,INT64_MAX,0};
    uint64_t before=delivered;
    for(size_t i=0;i<sizeof inputs/sizeof inputs[0];i++){
        const uint8_t *row=(const uint8_t *)&inputs[i];
        bc5_result x,y;
        assert(!api.execute(old.plan,&old.limits,row,8,&x));
        assert(!api.execute(next.plan,&next.limits,row,8,&y));
        assert(x.outcome==y.outcome);
        if(inputs[i]==-1){
            assert(x.outcome==BC5_FAIL && x.error==y.error);
            assert(!strcmp(x.reason,"Negative") && !strcmp(y.reason,"Invalid"));
        }else if(inputs[i]==INT64_MAX){
            assert(x.outcome==BC5_TRAP && x.error!=y.error && !strcmp(x.reason,y.reason));
        }else{
            assert(x.outcome==BC5_RETURN && x.error==y.error && !strcmp(x.reason,y.reason));
            assert(x.value==(inputs[i]?2u:1u) && y.value==(inputs[i]?3u:1u));
        }
        assert(!shadows.execute(pair,row,8,check_delivery,&x));
        bc5_shadow_report report;
        assert(!shadows.read(pair,&report));
        assert(delivered==before+i+1);
        assert(report.matched==(inputs[i]==0) && report.different==i+1-report.matched);
        assert(!report.failure_stage_changes && !report.incomparable && !report.skipped);
    }
    shadows.close(pair);
    routes.close(r);
    api.drop_plan(old.plan);
    api.drop_plan(next.plan);
    api.drop_image(a);
    api.drop_image(b);
    puts("PASS shadow equality by return value, failure reason and trap code");
}

int main(void){
    assert(!bc_get_api_v5(5,sizeof api,&api));
    assert(bc5_query_extension(BC5_EXT_ROUTE,1,sizeof routes-1,&routes)==BC5_LIMIT);
    assert(!routes.create);
    assert(!bc5_query_extension(BC5_EXT_ROUTE,1,sizeof routes,&routes));
    assert(!bc5_query_extension(BC5_EXT_PIPELINE,1,sizeof pipes,&pipes));
    assert(!bc5_query_extension(BC5_EXT_TELEMETRY,1,sizeof meters,&meters));
    bc5_image *a,*b,*c;
    bc5_approval ga,gb,gc;
    bc5_stage one=prepare("rule f(x: i64): i64 { return x + 1 }",1,&a,&ga);
    bc5_stage two=prepare("rule f(x: i64): i64 { return x + 2 }",2,&b,&gb);
    bc5_stage incompatible=prepare("rule f(y: i64): i64 { return y }",3,&c,&gc);
    bc5_stage old[]={one,one},next[]={two,two},mixed[]={one,two};
    assert(routes.create(mixed,2,&route)==BC5_ARGUMENT);
    assert(!routes.create(old,2,&route));
    bc5_compatibility_v1 review;
    assert(bc5_query_extension(BC5_EXT_COMPATIBILITY,1,sizeof review-1,&review)==BC5_LIMIT);
    assert(!bc5_query_extension(BC5_EXT_COMPATIBILITY,1,sizeof review,&review));
    uint32_t flags;
    assert(!review.compare(a,c,&flags) && flags==BC5_CHANGED_INPUTS);
    assert(review.stage_strict(route,1,&incompatible,1,&flags)==BC5_ARGUMENT);
    assert(flags==(BC5_CHANGED_INPUTS|BC5_CHANGED_POLICY));
    assert(routes.stage(route,1,&incompatible,1)==BC5_ARGUMENT);
    assert(routes.stage(route,2,next,2)==BC5_DENIED);
    assert(!routes.stage(route,1,next,2));
    assert(review.stage_strict(route,1,&incompatible,1,&flags)==BC5_DENIED && !flags);
    assert(routes.publish(route,1,3)==BC5_DENIED);
    bc5_route_info info;
    assert(!routes.inspect(route,&info) && info.active.generation==1 && info.candidate.generation==2);
    bc5_pipeline *before,*after;
    assert(!routes.acquire(route,&before));
    api.drop_plan(one.plan);
    api.drop_plan(two.plan);
    uint64_t x=10;
    bc5_pipeline_result result;
    during=1;
    assert(!pipes.execute(before,(const uint8_t *)&x,8,&result));
    during=0;
    assert(result.count==2 && result.stages[1].value==12);
    assert(result.stages[0].generation==1 && result.stages[1].generation==1);
    assert(review.stage_strict(route,1,&incompatible,1,&flags)==BC5_DENIED && !flags);
    assert(!routes.acquire(route,&after));
    assert(!pipes.execute(after,(const uint8_t *)&x,8,&result));
    assert(result.stages[0].generation==2 && result.stages[1].value==14);
    assert(!api.revoke(a,1));
    assert(pipes.execute(before,(const uint8_t *)&x,8,&result)==BC5_REVOKED);
    bc5_approval grants[]={ga,ga};
    assert(routes.rollback(route,2,grants,2)==BC5_DENIED);
    grants[0].generation=grants[1].generation=3;
    grants[1].digest[0]^=1;
    assert(routes.rollback(route,2,grants,2)==BC5_DENIED);
    assert(!routes.inspect(route,&info) && info.active.generation==2 && info.previous.revoked_mask==3);
    grants[1].digest[0]^=1;
    assert(!routes.rollback(route,2,grants,2));
    assert(pipes.execute(before,(const uint8_t *)&x,8,&result)==BC5_REVOKED);
    bc5_pipeline *current;
    assert(!routes.acquire(route,&current));
    assert(!meters.enable_stage(current,0));
    assert(!routes.inspect(route,&info) && info.latest==3 && info.previous.generation==2);
    assert(!memcmp(info.active.digests[0],ga.digest,64));
    gb.generation=4;
    bc5_plan *candidate;
    assert(!api.approve(b,&gb,&candidate));
    bc5_stage pending={candidate,gb.limits};
    assert(!routes.stage(route,3,&pending,1));
    assert(!api.revoke(b,4));
    assert(routes.publish(route,3,4)==BC5_REVOKED);
    assert(!routes.discard(route,4));
    assert(!routes.inspect(route,&info) && info.latest==4 && !info.candidate.count);
    api.drop_plan(candidate);
    routes.close(route);
    api.drop_image(a);
    api.drop_image(b);
    api.drop_image(c);
    api.drop_plan(incompatible.plan);
    assert(!pipes.execute(current,(const uint8_t *)&x,8,&result));
    assert(result.stages[1].value==12 && result.stages[1].generation==3);
    bc5_counters stats;
    assert(!meters.read_stage(current,0,&stats) && stats.returned==1 && stats.generation==3);
    pipes.close(before);
    pipes.close(after);
    pipes.close(current);
    check_events();
    check_shadow();
    check_shadow_identity();
    puts("PASS atomic route snapshots, reapproval, revocation and per-plan counters");
}
