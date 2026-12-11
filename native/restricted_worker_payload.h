#ifndef BC_RESTRICTED_WORKER_PAYLOAD_H
#define BC_RESTRICTED_WORKER_PAYLOAD_H

#include <stdint.h>

enum {
    BC_SCALAR_EVAL_I32 = 2,
    BC_SCALAR_EVAL_I64 = 3,
    BC_SCALAR_I32_HEADER = 9,
    BC_SCALAR_I64_HEADER = 13,
    BC_SCALAR_SOURCE_MAX = 4096,
    BC_SCALAR_START_MAX = BC_SCALAR_I64_HEADER + BC_SCALAR_SOURCE_MAX,
    BC_SCALAR_RESULT_MAX = 256,
    BC_PROJECT_START_MAX = 25 + 3 * 65536 + 16384 + 2 * 16 + 4096 + 1048576,
    BC_PROJECT_RESULT_BASE = 4 + BC_SCALAR_RESULT_MAX,
    BC_PROJECT_OUTPUT_MAX = 1048576,
    BC_PROJECT_HOST_MAX = 1048576,
    BC_PROJECT_BATCH_VERSION = 10,
    BC_PROJECT_WIDE_INPUT = 11,
    BC_PROJECT_BUFFER_RUN = 12,
    BC_PROJECT_WIDE_START_MAX = 21 + 3 * 65536 + 2 * 16 + 16384 + 1048576,
    BC_PROJECT_BATCH_INPUT_MAX = 4096,
    BC_PROJECT_BATCH_REQUEST_MAX = 4 + BC_PROJECT_RESULT_BASE + 3 + BC_PROJECT_BATCH_INPUT_MAX,
    BC_PROJECT_RESULT_MAX = BC_PROJECT_RESULT_BASE + 3 + BC_PROJECT_OUTPUT_MAX
};

static inline void bc_pack_scalar_eval(uint8_t *request, uint8_t operation, uint32_t fuel, int64_t argument) {
    request[0] = operation;
    for (unsigned i = 0; i < 4; ++i) request[i + 1] = (uint8_t)(fuel >> (8 * i));
    const unsigned width = operation == BC_SCALAR_EVAL_I64 ? 8 : 4;
    for (unsigned i = 0; i < width; ++i) request[i + 5] = (uint8_t)((uint64_t)argument >> (8 * i));
}

#endif
