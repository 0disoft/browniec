/* Included in the SDK runtime before the pinned system heap implementation. */
#include "brownie_compile_session.h"
#include <stdlib.h>
#ifdef _WIN32
#include <windows.h>
#define BC_WORK_LOCAL __declspec(thread)
#else
#include <time.h>
#define BC_WORK_LOCAL _Thread_local
#endif

static BC_WORK_LOCAL bc_compile_step_work *compile_measurement;
#ifdef BC_SCALAR_WORK_PROBE
#include "scalar_work_probe.h"
static BC_WORK_LOCAL bool fail_compile_allocation;
void bc_scalar_work_fail_allocation(void){fail_compile_allocation=true;}
#endif

static void *measured_malloc(size_t bytes){
    if(compile_measurement){
        ++compile_measurement->heap_requests;
        compile_measurement->heap_requested_bytes+=bytes;
    }
#ifdef BC_SCALAR_WORK_PROBE
    if(fail_compile_allocation){
        fail_compile_allocation=false;
        return NULL;
    }
#endif
    return malloc(bytes);
}

static void measured_free(void *data){
    if(compile_measurement && data){++compile_measurement->heap_releases;}
    free(data);
}

void bc_sdk_compile_measure(bc_compile_step_work *work){compile_measurement=work;}

void bc_sdk_compile_memory(size_t bytes,int clear){
    if(compile_measurement){
        if(clear){compile_measurement->bridge_cleared_bytes+=bytes;}
        else{compile_measurement->bridge_copied_bytes+=bytes;}
    }
}

uint64_t bc_sdk_compile_clock(void){
#ifdef _WIN32
    LARGE_INTEGER frequency,ticks;
    if(!QueryPerformanceFrequency(&frequency) || !QueryPerformanceCounter(&ticks) || frequency.QuadPart<=0){return 0;}
    const uint64_t count=(uint64_t)ticks.QuadPart,rate=(uint64_t)frequency.QuadPart;
    return count/rate*UINT64_C(1000000000)+(count%rate)*UINT64_C(1000000000)/rate;
#else
    struct timespec now;
    if(clock_gettime(CLOCK_MONOTONIC,&now)){return 0;}
    return (uint64_t)now.tv_sec*UINT64_C(1000000000)+(uint64_t)now.tv_nsec;
#endif
}

#ifdef BC3_BYTE_HEAP
#include "byte_heap.h"
#else
#define FY_STD_SYSTEM_HEAP_MALLOC_V0 measured_malloc
#define FY_STD_SYSTEM_HEAP_FREE_V0 measured_free
#endif
