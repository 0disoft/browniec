/* Private to a standalone scalar work verifier. Never installed or exported. */
#ifndef BC_SCALAR_WORK_PROBE_H
#define BC_SCALAR_WORK_PROBE_H
#include "brownie_compile_session.h"
#include <stdbool.h>

typedef struct scalar_work_observation {
    uint64_t checked_rows, source_rows, saved_rows;
    uint64_t source_bytes, source_name_bytes, entry_name_bytes, snapshot_bridge_bytes;
    uint64_t native_requests, native_requested_bytes, native_releases, compile_fuel, published_ir;
} scalar_work_observation;

void bc_scalar_work_observe(scalar_work_observation *work);
void bc_scalar_work_fail_allocation(void);
void bc_sdk_compile_measure(bc_compile_step_work *work);
uint32_t bc_scalar_work_control(bc_handle engine,size_t bytes,bool refund);
bool bc_output_project_same_ir(bc_handle engine,bc_handle sync,bc_handle staged);
#endif
