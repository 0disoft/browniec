#ifndef BC_PROJECT_ADAPTER_ROUTES_H
#define BC_PROJECT_ADAPTER_ROUTES_H

#include "host_adapter_process_types.h"
#include "restricted_worker_frame.h"

enum { PROJECT_ROUTE_COUNT = 64, PROJECT_ROUTE_WORDS = 4 };

/* Request and reply limits include the worker's import ID and result tag. */
static inline size_t project_adapter_wire(size_t request, size_t reply) {
    return 2 * BC_ADAPTER_HEADER_BYTES + (request - 4) + reply;
}

static inline bool project_adapter_fits(size_t transport, size_t fixed,
    size_t calls, size_t request, size_t reply) {
    const size_t worker_wire = 2 * BC_WORKER_FRAME_BYTES + request + reply;
    return fixed <= transport && calls <= (transport - fixed) /
        (worker_wire + project_adapter_wire(request, reply));
}

#endif
