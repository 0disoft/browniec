// Linux AMD64. Build separately with -DCOUNT_ALLOCATIONS for the glibc probe.
#define _POSIX_C_SOURCE 200809L
#include "brownie_engine_v1.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

enum { INPUT = BC5_BATCH_MAX * BC5_T_REQUEST_SIZE, EVENTS = INPUT + 32,
       REPORT = EVENTS + BC5_BATCH_MAX * BC5_E_SIZE, SIZE = REPORT + BC5_T_REPORT_SIZE };
static uint8_t arena[SIZE], scratch[BC5_BATCH_MAX * BC5_E_SIZE], expected[SIZE];
static bc5_engine_tick_v1 ticks;

enum workload { SAME, ALTERNATE, STOP };
static const char *const labels[] = {"same","alternate","stop"};

#ifdef PAIR_SDK
#include <dlfcn.h>
static bc5_engine_tick_v1 previous;
static __typeof__(&bc5_engine_prepare) prepare_old;
static __typeof__(&bc5_engine_release) release_old;
#endif

#ifdef PROFILE_TICK
extern uint64_t phases[10], hits[10];
#elif defined(COUNT_ALLOCATIONS)
extern void *__libc_malloc(size_t);
static volatile unsigned allocations;
void *malloc(size_t bytes) {
    ++allocations;
    return __libc_malloc(bytes);
}
#else
static uint64_t now(void) {
    struct timespec ts;
    assert(!clock_gettime(CLOCK_MONOTONIC_RAW, &ts));
    return (uint64_t)ts.tv_sec * 1000000000 + ts.tv_nsec;
}
static int order(const void *a, const void *b) {
    uint64_t x = *(const uint64_t *)a, y = *(const uint64_t *)b;
    return (x > y) - (x < y);
}
#endif

static void run(uint32_t n, int reuse) {
#ifdef PAIR_SDK
    uint32_t status = (reuse ? ticks.tick_into : previous.tick_into)(
        arena,SIZE,0,n,5*n,EVENTS,REPORT,scratch,sizeof scratch);
#else
    uint32_t status = reuse ?
        ticks.tick_into(arena,SIZE,0,n,5*n,EVENTS,REPORT,scratch,sizeof scratch) :
        bc5_engine_tick(arena,SIZE,0,n,5*n,EVENTS,REPORT);
#endif
    assert(status == BC5_OK);
}

static void measure(uint32_t n, enum workload workload) {
    size_t bytes;
    assert(!ticks.workspace_size(n,&bytes) && bytes == n*BC5_E_SIZE);
#ifdef PAIR_SDK
    size_t old_bytes;
    assert(!previous.workspace_size(n,&old_bytes) && old_bytes==bytes);
#endif
    memset(arena+EVENTS,0xa5,SIZE-EVENTS);
    run(n,0);
    uint32_t state, index;
    uint64_t spent;
    memcpy(&state,arena+REPORT+BC5_T_STATE,4);
    memcpy(&index,arena+REPORT+BC5_T_INDEX,4);
    memcpy(&spent,arena+REPORT+BC5_T_SPENT,8);
    if (workload==STOP) {
        assert(state==BC5_T_GUEST && index==n/2 && spent==5*(n/2)+4);
        for (unsigned i=EVENTS; i<REPORT; ++i) assert(arena[i]==0xa5);
    } else {
        assert(state == BC5_T_COMMITTED && index == n && spent == 5*n);
        for (unsigned i=0; i<n; ++i) {
            uint64_t value;
            memcpy(&value,arena+EVENTS+i*BC5_E_SIZE+BC5_E_VALUE,8);
            assert(value==(workload==ALTERNATE && (i&1) ? 13u : 7u));
        }
    }
    memcpy(expected,arena,SIZE);
    memset(arena+EVENTS,0xa5,SIZE-EVENTS);
    run(n,1);
    assert(!memcmp(arena,expected,SIZE));
#ifndef COUNT_ALLOCATIONS
    printf("case=%s ",labels[workload]);
#endif
#ifdef PROFILE_TICK
    for (int i=0; i<100; ++i) run(n,1);
    memset(phases,0,sizeof phases);
    memset(hits,0,sizeof hits);
    for (int i=0; i<500; ++i) run(n,1);
    const char *names[] = {"","pin","admit","stack","pre","vm","post","drop","write","copy"};
    printf("rows=%u",n);
    for (int k=1;k<=9;++k)
        printf(" %s=%.2f",names[k],hits[k] ? (double)phases[k]/hits[k] : 0);
    puts("");
#elif defined(COUNT_ALLOCATIONS)
    for (int reuse=0; reuse<2; ++reuse) {
        allocations = 0;
        for (unsigned i=0; i<100; ++i) run(n,reuse);
        unsigned calls = allocations;
        assert(calls == (reuse ? 0u : 100u));
        printf("case=%s rows=%u reuse=%d malloc/100=%u\n",labels[workload],n,reuse,calls);
    }
#else
    enum { MAX = 10001 };
    uint64_t samples[2][MAX];
    unsigned count = n==1 ? MAX : n<=1000 ? 1001 : 501;
    for (unsigned i=0; i<100; ++i) run(n,i&1);
    for (unsigned i=0; i<count; ++i) {
        for (int j=0; j<2; ++j) {
            int reuse = (i&1)^j;
            uint64_t start = now();
            run(n,reuse);
            samples[reuse][i] = now()-start;
        }
    }
    for (int j=0; j<2; ++j) qsort(samples[j],count,sizeof(uint64_t),order);
    unsigned k = count*95/100;
    printf("rows=%u samples=%u p95_ns=%lu/%lu change=%.2f%%\n",n,count,
           samples[0][k],samples[1][k],100.0*((double)samples[1][k]/samples[0][k]-1));
#endif
    assert(!memcmp(arena,expected,SIZE));

    if (workload==STOP) return;
    // A stale handle after a successful prefix must never publish that prefix.
    uint8_t *middle = arena + (n/2)*BC5_T_REQUEST_SIZE;
    uint32_t handle;
    memcpy(&handle,middle,4);
    memset(middle,0,4);
    memset(arena+EVENTS,0xa5,SIZE-EVENTS);
    run(n,0);
    memcpy(expected,arena,SIZE);
    memcpy(&state,arena+REPORT+BC5_T_STATE,4);
    memcpy(&index,arena+REPORT+BC5_T_INDEX,4);
    memcpy(&spent,arena+REPORT+BC5_T_SPENT,8);
    assert(state==BC5_T_HOST && index==n/2 && spent==5*(n/2));
    memset(arena+EVENTS,0xa5,SIZE-EVENTS);
    run(n,1);
    assert(!memcmp(arena,expected,SIZE));
    for (unsigned i=EVENTS; i<REPORT; ++i) assert(arena[i]==0xa5);
    memcpy(middle,&handle,4);
}

static uint32_t prepare(const char *source) {
    const uint8_t sig[] = {BC5_I32,2,1,'f',BC5_I32,1,'x',BC5_I32,1,'y'};
    memcpy(arena,source,strlen(source));
    memcpy(arena+90,sig,sizeof sig);
    assert(!bc5_engine_prepare(0,arena,SIZE,0,strlen(source),90,sizeof sig,5,1000,16,EVENTS));
    uint32_t handle;
    memcpy(&handle,arena+EVENTS,4);
#ifdef PAIR_SDK
    assert(!prepare_old(0,arena,SIZE,0,strlen(source),90,sizeof sig,5,1000,16,EVENTS));
    assert(!memcmp(&handle,arena+EVENTS,4));
#endif
    return handle;
}

int main(void) {
#ifdef PROFILE_TICK
    struct timespec first, last;
    assert(!clock_gettime(CLOCK_MONOTONIC_RAW,&first));
    for (unsigned i=0;i<100000;++i) assert(!clock_gettime(CLOCK_MONOTONIC_RAW,&last));
    printf("clock_ns=%.2f\n",((last.tv_sec-first.tv_sec)*1e9+last.tv_nsec-first.tv_nsec)/100000);
#endif
#ifdef PAIR_SDK
    assert(getenv("BC5_BASELINE"));
    void *old = dlopen(getenv("BC5_BASELINE"),RTLD_NOW|RTLD_LOCAL|RTLD_DEEPBIND);
    assert(old);
    __typeof__(&bc5_query_extension) query = dlsym(old,"bc5_query_extension");
    prepare_old = dlsym(old,"bc5_engine_prepare");
    release_old = dlsym(old,"bc5_engine_release");
    assert(query && prepare_old && release_old);
    assert(!query(BC5_EXT_ENGINE_TICK,1,sizeof previous,&previous));
#endif
    assert(!bc5_query_extension(BC5_EXT_ENGINE_TICK,1,sizeof ticks,&ticks));
#ifdef PAIR_SDK
    assert(previous.tick_into!=ticks.tick_into);
#endif
    const uint32_t handles[] = {
        prepare("rule f(x: i32, y: i32): i32 { return x + y }"),
        prepare("rule f(x: i32, y: i32): i32 { return x - y }")
    };
    const int64_t values[] = {10,-3,INT32_MAX,1};
    memcpy(arena+INPUT,values,sizeof values);
    const unsigned sizes[] = {1,100,1000,4096};
    for (int mode=SAME;mode<=STOP;++mode) {
        for (unsigned j=0;j<sizeof sizes/sizeof *sizes;++j) {
            uint32_t n=sizes[j];
            for (unsigned i=0;i<n;++i) {
                uint32_t req[] = {handles[mode==ALTERNATE && (i&1)],
                    mode==STOP && i==n/2 ? INPUT+16 : INPUT,16,5};
                memcpy(arena+i*sizeof req,req,sizeof req);
            }
            measure(n,mode);
        }
    }
    for (unsigned i=0;i<2;++i) {
        assert(!bc5_engine_release(handles[i]));
#ifdef PAIR_SDK
        assert(!release_old(handles[i]));
#endif
    }
}
