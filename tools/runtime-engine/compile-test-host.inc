/* Include after generated.c, bindings.h and bridge.inc in the native fixture.
 * Read scalar counters only; never copy ownership or consume an admission.
 * Each call authenticates the current owner and requires no active operation.
 */
#include <assert.h>
#include <stdint.h>

uintptr_t bc_runtime_engine_test_compile_epoch(const void *raw){
    const bc_engine *e=raw;
    assert(bc_runtime_engine_control_access(raw)==0);
    return e->f_0.f_4;
}

uintptr_t bc_runtime_engine_test_compile_next(const void *raw){
    const bc_engine *e=raw;
    assert(bc_runtime_engine_control_access(raw)==0);
    return e->f_0.f_5;
}

uintptr_t bc_runtime_engine_test_compile_phase(const void *raw){
    const bc_engine *e=raw;
    assert(bc_runtime_engine_control_access(raw)==0 && e->f_9.f_3==1);
    const bc_compile_work *job=e->f_9.f_0;
    return job->f_1;
}

uintptr_t bc_runtime_engine_test_compile_copied(const void *raw){
    const bc_engine *e=raw;
    assert(bc_runtime_engine_control_access(raw)==0 && e->f_9.f_3==1);
    const bc_compile_work *job=e->f_9.f_0;
    assert(job->f_1>=16 && job->f_1<=18 && e->f_13.f_3==1);
    const bc_output_program *owner=e->f_13.f_0;
    assert(owner->f_0.f_3==(job->f_1==18));
    return job->f_20;
}
uintptr_t bc_runtime_engine_test_compile_copy_bytes(void){
    return BC_OUTPUT_RETENTION_BYTES;
}

uintptr_t bc_runtime_engine_test_freeze_position(const void *raw,uint32_t cursor){
    const bc_engine *e=raw;
    assert(bc_runtime_engine_control_access(raw)==0 && e->f_9.f_3==1);
    const bc_compile_work *job=e->f_9.f_0;
    assert(job->f_1==7 && job->f_12!=0);
    return cursor?job->f_21.f_2:job->f_21.f_0;
}
