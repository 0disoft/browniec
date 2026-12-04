#include <stdint.h>
#if defined(__linux__)
#include <time.h>
#define BC_ENGINE_THREAD_LOCAL _Thread_local

uintptr_t bc_runtime_engine_monotonic_ticks(void){
 struct timespec now;
 if(clock_gettime(CLOCK_BOOTTIME,&now)!=0)return UINTPTR_MAX;
 return (uintptr_t)now.tv_sec*10000000u+(uintptr_t)now.tv_nsec/100u;
}
#else
#include <windows.h>
#pragma comment(lib, "mincore.lib")
#define BC_ENGINE_THREAD_LOCAL __declspec(thread)

#ifndef BC_ENGINE_INTERRUPT_TIME
#define BC_ENGINE_INTERRUPT_TIME QueryInterruptTimePrecise
#endif
uintptr_t bc_runtime_engine_monotonic_ticks(void){
 ULONGLONG now;
 BC_ENGINE_INTERRUPT_TIME(&now);
 return (uintptr_t)now;
}
#endif

/* Only the project worker installs a probe, for one synchronous compile. */
typedef uint32_t (*bc_compile_stop_probe)(void);
static BC_ENGINE_THREAD_LOCAL bc_compile_stop_probe compile_stop_probe;
static BC_ENGINE_THREAD_LOCAL uint32_t compile_stop_cause;

void bc_runtime_engine_compile_stop_begin(bc_compile_stop_probe probe){
    compile_stop_cause = 0;
    compile_stop_probe = probe;
}

uint32_t bc_runtime_engine_compile_stop_end(void){
    const uint32_t cause = compile_stop_cause;
    compile_stop_probe = NULL;
    compile_stop_cause = 0;
    return cause;
}

uint32_t bc_runtime_engine_deadline_reached(uintptr_t deadline){
    if (compile_stop_cause) return 1;
    const int expired = deadline && bc_runtime_engine_monotonic_ticks() >= deadline;
    if (compile_stop_probe)
        compile_stop_cause = expired ? 3 : compile_stop_probe();
    return expired || compile_stop_cause != 0;
}
