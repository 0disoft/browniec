/* Private to the standalone SDK work verifier. */
#ifndef BC_OUTPUT_RUN_PROBE_H
#define BC_OUTPUT_RUN_PROBE_H
#include <stddef.h>
#include <stdint.h>

typedef struct bc_output_work_probe {
    size_t advances, cancels, seals, expires;
    size_t dispatches, metadata, copied;
    size_t owner_swaps, moved_bytes;
    uint32_t before, after;
} bc_output_work_probe;

void bc_output_work_observe(bc_output_work_probe *work);
#endif
