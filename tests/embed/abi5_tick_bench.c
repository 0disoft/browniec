// Linux AMD64. Build separately with -DCOUNT_ALLOCATIONS for the glibc probe.
#define _POSIX_C_SOURCE 200809L
#include "brownie_engine_v1.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

enum { INPUT = BC5_BATCH_MAX * BC5_T_REQUEST_SIZE, EVENTS = INPUT + 16,
       REPORT = EVENTS + BC5_BATCH_MAX * BC5_E_SIZE, SIZE = REPORT + BC5_T_REPORT_SIZE };
static uint8_t arena[SIZE], scratch[BC5_BATCH_MAX * BC5_E_SIZE], expected[SIZE];
static bc5_engine_tick_v1 ticks;

#ifdef COUNT_ALLOCATIONS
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
    uint32_t status = reuse ?
        ticks.tick_into(arena,SIZE,0,n,5*n,EVENTS,REPORT,scratch,sizeof scratch) :
        bc5_engine_tick(arena,SIZE,0,n,5*n,EVENTS,REPORT);
    assert(status == BC5_OK);
}

static void measure(uint32_t n) {
    size_t bytes;
    assert(!ticks.workspace_size(n,&bytes) && bytes == n*BC5_E_SIZE);
    memset(arena+EVENTS,0xa5,SIZE-EVENTS);
    run(n,0);
    uint32_t state, index;
    uint64_t spent;
    memcpy(&state,arena+REPORT+BC5_T_STATE,4);
    memcpy(&index,arena+REPORT+BC5_T_INDEX,4);
    memcpy(&spent,arena+REPORT+BC5_T_SPENT,8);
    assert(state == BC5_T_COMMITTED && index == n && spent == 5*n);
    memcpy(expected,arena,SIZE);
    memset(arena+EVENTS,0xa5,SIZE-EVENTS);
    run(n,1);
    assert(!memcmp(arena,expected,SIZE));
#ifdef COUNT_ALLOCATIONS
    for (int reuse=0; reuse<2; ++reuse) {
        allocations = 0;
        for (unsigned i=0; i<100; ++i) run(n,reuse);
        unsigned calls = allocations;
        assert(calls == (reuse ? 0u : 100u));
        printf("rows=%u reuse=%d malloc/100=%u\n",n,reuse,calls);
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

int main(void) {
    assert(!bc5_query_extension(BC5_EXT_ENGINE_TICK,1,sizeof ticks,&ticks));
    const char source[] = "rule f(x: i32, y: i32): i32 { return x + y }";
    const uint8_t sig[] = {BC5_I32,2,1,'f',BC5_I32,1,'x',BC5_I32,1,'y'};
    memcpy(arena,source,sizeof source-1);
    memcpy(arena+90,sig,sizeof sig);
    assert(!bc5_engine_prepare(0,arena,SIZE,0,sizeof source-1,90,sizeof sig,5,1000,16,EVENTS));
    uint32_t req[] = {0,INPUT,16,5};
    memcpy(req,arena+EVENTS,4);
    for (unsigned i=0; i<BC5_BATCH_MAX; ++i) memcpy(arena+i*sizeof req,req,sizeof req);
    const int64_t values[] = {10,-3};
    memcpy(arena+INPUT,values,sizeof values);
    measure(1);
    measure(100);
    measure(1000);
    measure(4096);
    assert(!bc5_engine_release(req[0]));
}
