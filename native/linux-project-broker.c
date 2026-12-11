#define _GNU_SOURCE
#define FY_PROJECT_PRIVATE_BINDINGS
#include "fy_bootstrap.h"
#include "native/host_adapter_process_types.h"
#include "native/linux-cli-io.h"
#include "native/linux-worker-broker.h"
#include "native/project-adapter-routes.h"
#include "native/restricted_worker_payload.h"

#include "native/project-batch-exchange.h"

#include <sys/random.h>
#include <string.h>

#define worker_entry fy_private_fn_776f726b65725f70726f6a6563745f636f6d6d616e643a3a65786563757465
#define replay_reply fy_private_fn_776f726b65725f70726f6a6563745f62726f6b65723a3a726573706f6e645f686f7374
#define request_header fy_private_fn_776f726b65725f70726f6a6563745f62726f6b65723a3a70726f636573735f686561646572
#define decode_reply fy_private_fn_776f726b65725f70726f6a6563745f62726f6b65723a3a70726f636573735f7265706c79
typedef fy_private_type_686f73745f70726f636573735f616461707465723a3a526f757465 project_route;

extern void *bc_cli_adapter_slot(void);
extern void bc_cli_adapter_wait(void);
extern uint32_t bc_cli_adapter_reap(void);

enum { TICKS_PER_MS = 10000 };

typedef struct process_route {
    const uintptr_t *routes;
    uintptr_t run;
    uint64_t deadline_ms;
    uint32_t timeout_ms;
} process_route;

static uint32_t read_u32(const uint8_t *p) {
    return (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24;
}

void bc_project_broker_store_route(void *table, size_t id, const void *route, const uint8_t *path,
    size_t length, size_t capacity) {
    uintptr_t *row = (uintptr_t *)table + id * PROJECT_ROUTE_WORDS;
    row[0] = (uintptr_t)route;
    row[1] = (uintptr_t)path;
    row[2] = length;
    row[3] = capacity;
}

static size_t respond_process(void *context, uint64_t call, const uint8_t *request, size_t length,
    uint8_t *reply, size_t capacity, uint64_t *idle_deadline) {
    process_route *session = context;
    if (length < 4 || !capacity) return 0;
    const uint32_t id = read_u32(request);
    if (id >= PROJECT_ROUTE_COUNT) return 0;
    const uintptr_t *row = session->routes + id * PROJECT_ROUTE_WORDS;
    const project_route *route = (const project_route *)row[0];
    if (!route) return 0;
    uint8_t header[BC_ADAPTER_HEADER_BYTES];
    if (!request_header(route, session->run, call, request, length, header)) return 0;
    if (!session->deadline_ms)
        session->deadline_ms = bc_runtime_engine_monotonic_ticks() / TICKS_PER_MS + session->timeout_ms;
    if (session->deadline_ms < *idle_deadline) *idle_deadline = session->deadline_ms;
    void *slot = bc_cli_adapter_slot();
    const uintptr_t generation = bc_adapter_slot_start(slot, context, (const uint8_t *)row[1], row[2],
        header, request + 4, length - 4, capacity - 1, *idle_deadline * TICKS_PER_MS);
    if (!generation) return 0;
    bc_adapter_process *process = bc_adapter_slot_process(slot, context, generation);
    size_t accepted = 0;
    if (process) for (;;) {
        const bc_adapter_state state = bc_adapter_process_step(process);
        if (state == BC_ADAPTER_PENDING) {
            bc_cli_adapter_wait();
            continue;
        }
        if (state != BC_ADAPTER_HEADER && state != BC_ADAPTER_READY) break;
        size_t size = 0;
        const uint8_t *frame = bc_adapter_process_frame(process, &size);
        if (state == BC_ADAPTER_READY) {
            accepted = decode_reply(route, session->run, call, frame, size, reply, capacity);
            break;
        }
        const size_t expected = decode_reply(route, session->run, call, frame, size, NULL, capacity - 1);
        if (!expected || !bc_adapter_process_accept_body(process, expected - 1)) break;
    }
    return bc_cli_adapter_reap() ? accepted : 0;
}

typedef struct project_replay {
    const void *catalog, *run, *responses;
} project_replay;

static size_t respond_replay(void *context, uint64_t call, const uint8_t *request, size_t length,
    uint8_t *reply, size_t capacity, uint64_t *idle_deadline) {
    (void)call;
    (void)idle_deadline;
    const project_replay *replay = context;
    return replay_reply(replay->catalog, replay->run, replay->responses, request, length, reply, capacity);
}

uint32_t bc_project_broker_invoke(const uint8_t *request, size_t request_length, uint32_t run,
    const uint8_t *lengths, size_t lengths_count, const uint8_t *configuration, size_t config_size,
    uint32_t output, size_t output_limit, const uint8_t *host_limits,
    const void *catalog, const void *host_run, const void *responses,
    const void *route_table, size_t route_slots, uint8_t *reply, size_t capacity, size_t *reply_length, size_t *starts) {
    if ((catalog != NULL) != (host_run != NULL) || (catalog != NULL) != (responses != NULL) ||
        !request || request_length < 21 || request_length > BC_PROJECT_START_MAX || run != 1 ||
        !lengths || !lengths_count || lengths_count > 32 || lengths_count % 2 ||
        !configuration || config_size != 28 || !host_limits ||
        output > 1 || (!output && output_limit) || output_limit > BC_PROJECT_OUTPUT_MAX ||
        !reply || !reply_length || capacity != BC_PROJECT_RESULT_BASE + (output ? 3 + output_limit : 0))
        return 0;
    const size_t transport = read_u32(configuration + 24);
    bc_linux_worker_broker broker = {.request = request, .request_length = request_length,
        .run_child = worker_entry, .starts = starts};
    if (request[0] == 6 || request[0] == BC_PROJECT_WIDE_INPUT || request[0] == BC_PROJECT_BUFFER_RUN) {
        if (request[0] == BC_PROJECT_BUFFER_RUN &&
            (request_length < 22 || request[13] != 3 || !output || output_limit > 65536 ||
             read_u32(request + 5) != output_limit || read_u32(request + 9) > 65536 || lengths_count > 8)) return 0;
        if (request[0] == BC_PROJECT_WIDE_INPUT && (output || request_length > BC_PROJECT_WIDE_START_MAX)) return 0;
        if (catalog || route_table || route_slots || 5 * BC_WORKER_FRAME_BYTES + request_length + capacity + 1 > transport ||
            getrandom(broker.nonce, sizeof(broker.nonce), 0) != (ssize_t)sizeof(broker.nonce)) return 0;
        const uint32_t status = bc_linux_worker_broker_begin(reply, capacity, reply_length, configuration, &broker);
        return status == 2 ? 1 : status == 6 ? 2 : status == 3 ? 3 : 0;
    }
    if (request_length < 25 || (request[0] != 8 && request[0] != 9) ||
        ((route_table != NULL) != (route_slots != 0)) || ((catalog != NULL) == (route_table != NULL))) return 0;
    broker.calls = read_u32(host_limits);
    broker.request_limit = read_u32(host_limits + 4);
    broker.reply_limit = read_u32(host_limits + 8);
    if (broker.calls > 65535 || broker.request_limit < 4 || broker.request_limit > 4100 ||
        !broker.reply_limit || broker.reply_limit > 4097) return 0;
    if (catalog) {
        project_replay context = {catalog, host_run, responses};
        const size_t fixed = 5 * BC_WORKER_FRAME_BYTES + request_length + capacity + 1;
        const size_t per_call = 2 * BC_WORKER_FRAME_BYTES + broker.request_limit + broker.reply_limit;
        if (fixed > transport || broker.calls > (transport - fixed) / per_call ||
            getrandom(broker.nonce, sizeof(broker.nonce), 0) != (ssize_t)sizeof(broker.nonce)) return 0;
        broker.context = &context;
        broker.respond = respond_replay;
        const uint32_t status = bc_linux_worker_broker_begin(reply, capacity, reply_length, configuration, &broker);
        return status == 2 ? 1 : status == 6 ? 2 : status == 3 ? 3 : 0;
    }
    const uintptr_t *routes = route_table;
    if (route_slots > PROJECT_ROUTE_COUNT) return 0;
    size_t count = 0;
    bool paths_valid = true;
    for (size_t id = 0; id < PROJECT_ROUTE_COUNT; ++id) {
        const uintptr_t *row = routes + PROJECT_ROUTE_WORDS * id;
        if (!row[0]) continue;
        if (++count > route_slots || !row[1] || row[2] < 2 || row[2] > row[3] || row[2] > 4096) return 0;
        paths_valid = paths_valid && bc_adapter_path_valid((const uint8_t *)row[1], row[2]);
    }
    process_route session = {.routes = routes, .timeout_ms = read_u32(host_limits + 16)};
    if (!count || !session.timeout_ms || (count > 1 && !paths_valid)) return 0;
    broker.context = &session;
    broker.respond = respond_process;
    /* Preserve the existing single-route Linux allowance. The multi-route
       contract reserves the same fixed framing allowance on both hosts. */
    const size_t fixed = 1 + request_length + capacity +
        (count == 1 ? 1 : 5) * BC_WORKER_FRAME_BYTES;
    if (!project_adapter_fits(transport, fixed, broker.calls, broker.request_limit, broker.reply_limit) ||
        getrandom(broker.nonce, sizeof(broker.nonce), 0) != (ssize_t)sizeof(broker.nonce)) return 0;
    memcpy(&session.run, broker.nonce, sizeof(session.run));
    if (!session.run) return 0;
    const uint32_t status = bc_linux_worker_broker_begin(reply, capacity, reply_length, configuration, &broker);
    /* The common Fairy C broker maps transport statuses to CLI outcomes. */
    return status == 2 ? 1 : status == 6 ? 2 : status == 3 ? 3 : 0;
}

static size_t respond_batch(void *context, uint64_t call, const uint8_t *request, size_t length,
    uint8_t *reply, size_t capacity, uint64_t *idle) {
    (void)call;
    (void)idle;
    return exchange_batch(context, request, length, reply, capacity);
}

uint32_t bc_project_batch_invoke(const uint8_t *request, size_t length, const uint8_t *configuration,
    const uint8_t *bounds, size_t bound_count, uint32_t output, size_t output_limit, size_t rows,
    void *state, void *active, const void *cases, const void *run, const void *catalog,
    const void *fallback, const void *source, const uint8_t *data,
    uint8_t *result, size_t capacity, size_t *written, size_t *starts) {
    (void)bounds;
    (void)bound_count;
    (void)output;
    (void)output_limit;
    if (length < 23 || length > 1 + BC_PROJECT_START_MAX || request[0] != BC_PROJECT_BATCH_VERSION) return 0;
    const size_t calls = batch_calls(read_u32(configuration + 24), length, capacity, rows);
    project_batch_exchange exchange = {state, active, cases, run, catalog, fallback, source, data};
    bc_linux_worker_broker broker = {.request = request, .request_length = length, .calls = calls,
        .request_limit = BC_PROJECT_BATCH_REQUEST_MAX, .reply_limit = 1 + BC_PROJECT_BATCH_INPUT_MAX,
        .run_child = worker_entry, .respond = respond_batch, .context = &exchange, .starts = starts};
    if (!calls || getrandom(broker.nonce, sizeof(broker.nonce), 0) != (ssize_t)sizeof(broker.nonce)) return 0;
    const uint32_t status = bc_linux_worker_broker_begin(result, capacity, written, configuration, &broker);
    return status == 2 ? 1 : status == 6 ? 2 : status == 3 ? 3 : 0;
}
