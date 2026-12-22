// Single-threaded Linux native probe. Trigger interruptions at actual clock
// reads so they cannot slip outside the pinned call due to scheduling.
#define _GNU_SOURCE
#include "brownie_engine_v1.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>

static bc5_api api;
static bc5_image *revoke_image;
static uint32_t release_handle;
static unsigned expire;

int clock_gettime(clockid_t id, struct timespec *out) {
    if (id != CLOCK_BOOTTIME) return (int)syscall(SYS_clock_gettime,id,out);
    if (release_handle) {
        uint32_t h = release_handle;
        release_handle = 0;
        assert(!bc5_engine_release(h));
    }
    if (revoke_image) {
        bc5_image *im = revoke_image;
        revoke_image = NULL;
        assert(!api.revoke(im,1));
    }
    *out = (struct timespec){.tv_sec=expire && --expire==0 ? 102 : 100};
    return 0;
}

int main(int argc, char **argv) {
    int dump = argc == 2 && !strcmp(argv[1], "--json");
    static const uint8_t src[] = "rule f(x: i32, y: i32): i32 { return x + y }";
    static const uint8_t sig[] = {BC5_I32,2,1,'f',BC5_I32,1,'x',BC5_I32,1,'y'};
    enum { INPUT=64, EVENTS=80, REPORT=EVENTS+2*BC5_E_SIZE, SIZE=REPORT+BC5_T_REPORT_SIZE };
    uint8_t arena[SIZE]={0}, scratch[2*BC5_E_SIZE];
    bc5_engine_tick_v1 ticks;
    assert(!bc5_query_extension(BC5_EXT_ENGINE_TICK,1,sizeof ticks,&ticks));
    memcpy(arena,src,sizeof src-1);
    memcpy(arena+INPUT,sig,sizeof sig);
    assert(!bc5_engine_prepare(0,arena,SIZE,0,sizeof src-1,INPUT,sizeof sig,5,1000,16,EVENTS));
    uint32_t req[]={0,INPUT,16,5};
    memcpy(req,arena+EVENTS,4);
    memcpy(arena,req,sizeof req);
    memcpy(arena+sizeof req,req,sizeof req);
    memset(arena+INPUT,0,16);
    if (dump) printf("{");
    for (unsigned pass=0;pass<2;++pass) {
        memset(arena+EVENTS,0xa5,REPORT-EVENTS);
        if (pass) release_handle=req[0];
        else expire=2;
        assert(!ticks.tick_into(arena,SIZE,0,2,10,EVENTS,REPORT,scratch,sizeof scratch));
        uint32_t fields[4];
        uint64_t spent;
        memcpy(fields,arena+REPORT,sizeof fields);
        memcpy(&spent,arena+REPORT+BC5_T_SPENT,8);
        assert(fields[0]==BC5_T_HOST && fields[1]==pass);
        assert(fields[2]==(pass ? BC5_DENIED : BC5_DEADLINE));
        assert(fields[3]==1-pass && spent==5*pass);
        for (unsigned i=EVENTS;i<REPORT;++i) assert(arena[i]==0xa5);
        if (dump) {
            printf("\"%s\":{\"stop\":%u,\"index\":%u,\"status\":%u,"
                   "\"unknown\":%u,\"spent\":%llu,\"committed\":false},",
                   pass ? "release" : "deadline", fields[0], fields[1], fields[2],
                   fields[3], (unsigned long long)spent);
        }
    }
    assert(!release_handle && !expire);
    assert(!bc_get_api_v5(5,sizeof api,&api));
    bc5_descriptor desc;
    bc5_image *image;
    bc5_plan *plan;
    bc5_result event={0};
    assert(!api.compile(src,sizeof src-1,&image,&desc,&event));
    bc5_approval grant={.generation=1,.limits={5,1000,16}};
    memcpy(grant.digest,desc.digest,sizeof grant.digest);
    assert(!api.approve(image,&grant,&plan));
    revoke_image=image;
    event.value=123;
    bc5_result before;
    memcpy(&before,&event,sizeof before);
    uint32_t status=api.execute(plan,&grant.limits,arena+INPUT,16,&event);
    assert(status==BC5_REVOKED && !memcmp(&before,&event,sizeof before));
    assert(!revoke_image && event.value==123);
    api.drop_plan(plan);
    api.drop_image(image);
    if (dump) printf("\"revoke\":{\"status\":%u,\"committed\":false}}\n",status);
    else puts("PASS tick deadline, release during first row and in-flight plan revocation");
}
