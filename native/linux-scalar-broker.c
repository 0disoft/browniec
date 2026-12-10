#define _GNU_SOURCE
#define FY_PROJECT_PRIVATE_BINDINGS
#include "fy_bootstrap.h"
#include "native/linux-worker-broker.h"
#include "native/restricted_worker_payload.h"

#include <string.h>
#include <sys/random.h>

#define scalar_worker_entry fy_private_fn_776f726b65725f7363616c61725f636f6d6d616e643a3a65786563757465

uint32_t bc_scalar_broker_invoke(const uint8_t *profile, size_t profile_length,
    const uint8_t *source, size_t source_length, uint32_t operation, size_t fuel,
    int64_t argument, uint8_t *reply, size_t *length) {
    const bool wide = operation == BC_SCALAR_EVAL_I64;
    if (profile || profile_length || !source ||
        (!wide && (operation != BC_SCALAR_EVAL_I32 || argument < INT32_MIN || argument > INT32_MAX)) ||
        source_length > BC_SCALAR_SOURCE_MAX || fuel > UINT32_MAX || !reply || !length) return 0;
    *length = 0;
    uint8_t request[BC_SCALAR_START_MAX];
    const size_t header = wide ? BC_SCALAR_I64_HEADER : BC_SCALAR_I32_HEADER;
    bc_pack_scalar_eval(request, (uint8_t)operation, (uint32_t)fuel, argument);
    memcpy(request + header, source, source_length);
    bc_linux_worker_broker broker = {.request = request, .request_length = header + source_length,
        .run_child = scalar_worker_entry};
    if (getrandom(broker.nonce, sizeof(broker.nonce), 0) != (ssize_t)sizeof(broker.nonce)) return 0;
    return bc_linux_scalar_worker_begin(reply, BC_SCALAR_RESULT_MAX, length, &broker);
}
