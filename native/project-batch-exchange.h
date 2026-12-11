#ifndef BC_PROJECT_BATCH_EXCHANGE_H
#define BC_PROJECT_BATCH_EXCHANGE_H

#include <string.h>

/* The input owner lives through this synchronous copy. The broker owns
   a distinct response buffer. Byte zero is the input-presence tag. */
size_t bc_project_batch_input(const uint8_t *data, size_t length, uint8_t *reply, size_t capacity) {
    if (!reply || capacity != 1 + BC_PROJECT_BATCH_INPUT_MAX || length >= capacity ||
        (length && !data)) return 0;
    reply[0] = 2;
    if (length) memcpy(reply + 1, data, length);
    return 1 + length;
}

/* Caller-owned state stays pinned for this synchronous broker invocation. */
typedef struct project_batch_exchange {
    void *state, *active;
    const void *rows, *run, *catalog, *fallback, *source;
    const uint8_t *data;
} project_batch_exchange;

static size_t exchange_batch(const project_batch_exchange *row,
    const uint8_t *request, size_t length, uint8_t *reply, size_t capacity) {
    return fy_private_fn_636c695f746573745f70726f6a6563743a3a62617463685f65786368616e6765(
        row->state, row->active, row->rows, row->run, row->catalog, row->fallback,
        row->source, row->data, request, length, reply, capacity);
}

/* Reserve the maximum wire cost per accepted frame and let the configured
   broker enforce the total. Guest host-call allowances apply per Instance. */
static size_t batch_calls(size_t transport, size_t request, size_t result, size_t rows) {
    const size_t fixed = 5 * BC_WORKER_FRAME_BYTES + request + result + 1;
    const size_t round_trip = 2 * BC_WORKER_FRAME_BYTES +
        BC_PROJECT_BATCH_REQUEST_MAX + 1 + BC_PROJECT_BATCH_INPUT_MAX;
    if (!rows || fixed >= transport) return 0;
    const size_t capacity = (transport - fixed) / round_trip;
    return rows < capacity ? capacity : 0;
}

#endif
