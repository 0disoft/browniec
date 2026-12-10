#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include "native/restricted_worker_frame.h"
#include "native/restricted_worker_payload.h"
#include "native/windows-scalar-worker.h"

static HANDLE input_pipe, result_pipe;
static bc_worker_frame result_frame;
static size_t start_length, result_capacity;
static uint64_t next_call;
static bool start_read, host_cancelled, compile_cancelled;

extern void bc_runtime_engine_compile_stop_begin(uint32_t (*probe)(void));
extern uint32_t bc_runtime_engine_compile_stop_end(void);

static bool confined(void) {
    BOOL assigned = FALSE;
    HANDLE token = NULL;
    if (!IsProcessInJob(GetCurrentProcess(), NULL, &assigned) || !assigned ||
        !OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) return false;
    DWORD app_container = 0, size = 0;
    const BOOL read = GetTokenInformation(token, TokenIsAppContainer,
        &app_container, sizeof(app_container), &size);
    CloseHandle(token);
    return read && app_container;
}

static bool client_pipe(HANDLE pipe, ULONG *pid) {
    DWORD flags;
    return GetNamedPipeInfo(pipe, &flags, NULL, NULL, NULL) &&
        !(flags & (PIPE_SERVER_END | PIPE_TYPE_MESSAGE)) &&
        GetNamedPipeServerProcessId(pipe, pid) && *pid && *pid != GetCurrentProcessId();
}

static bool transfer(HANDLE pipe, uint8_t *in, const uint8_t *out, DWORD length) {
    size_t used = 0;
    while (used < length) {
        DWORD count = 0;
        const DWORD pending = length - (DWORD)used;
        const BOOL ok = in ? ReadFile(pipe, in + used, pending, &count, NULL) :
            WriteFile(pipe, out + used, pending, &count, NULL);
        if (!ok || !count || count > pending) return false;
        used += count;
    }
    return true;
}

static bool receive(HANDLE input, const bc_worker_frame *expected, bc_worker_frame *received) {
    uint8_t wire[BC_WORKER_FRAME_BYTES];
    return transfer(input, wire, NULL, sizeof(wire)) &&
        bc_worker_frame_preflight(wire, sizeof(wire), expected, received);
}

static bool send(HANDLE output, const bc_worker_frame *frame) {
    uint8_t wire[BC_WORKER_FRAME_BYTES];
    return bc_worker_frame_encode(wire, frame) && transfer(output, NULL, wire, sizeof(wire));
}

/* The broker is the sole pipe writer. Never wait for an incomplete header. */
static uint32_t poll_compile_stop(void) {
    DWORD available = 0;
    if (!PeekNamedPipe(input_pipe, NULL, 0, NULL, &available, NULL)) return 2;
    if (available < BC_WORKER_FRAME_BYTES) return 0;
    bc_worker_frame expected = result_frame, received;
    expected.kind = BC_WORKER_CANCEL;
    expected.sequence = 2 + next_call;
    expected.length = 0;
    return receive(input_pipe, &expected, &received) ? 1 : 2;
}

void bc_project_worker_compile_begin(void) {
    bc_runtime_engine_compile_stop_begin(poll_compile_stop);
}

void bc_project_worker_compile_end(void) {
    const uint32_t cause = bc_runtime_engine_compile_stop_end();
    if (cause == 1) compile_cancelled = true;
    if (cause == 2) result_pipe = NULL;
}

static size_t begin(bool project) {
    if (input_pipe || result_pipe || !confined()) return 0;
    HANDLE input = GetStdHandle(STD_INPUT_HANDLE), output = GetStdHandle(STD_OUTPUT_HANDLE);
    ULONG input_pid = 0, output_pid = 0;
    if (input == output || !client_pipe(input, &input_pid) ||
        !client_pipe(output, &output_pid) || input_pid != output_pid) return 0;
    bc_worker_frame expected = {.kind = BC_WORKER_HELLO, .sequence = 1};
    bc_worker_frame session;
    if (!receive(input, &expected, &session)) return 0;
    session.kind = BC_WORKER_READY;
    if (!send(output, &session)) return 0;
    expected = session;
    expected.kind = BC_WORKER_START;
    expected.sequence = 2;
    expected.length = project ? 1 + BC_PROJECT_START_MAX : BC_SCALAR_START_MAX;
    if (!receive(input, &expected, &session) || session.length < (project ? 9u : 5u)) return 0;
    input_pipe = input;
    start_length = session.length;
    start_read = false;
    next_call = project ? 1 : 0;
    host_cancelled = false;
    compile_cancelled = false;
    session.kind = BC_WORKER_RESULT;
    result_frame = session;
    result_pipe = output;
    result_capacity = project ? BC_PROJECT_RESULT_MAX : BC_SCALAR_RESULT_MAX;
    return session.length;
}

static bool read_start(uint8_t *request, size_t length) {
    if (!input_pipe || start_read || !request || length != start_length) return false;
    if (!transfer(input_pipe, request, NULL, (DWORD)start_length)) {
        result_pipe = NULL;
        return false;
    }
    start_read = true;
    return true;
}

size_t bc_scalar_worker_start(uint8_t *request, size_t capacity) {
    if (!request || capacity != BC_SCALAR_START_MAX) return 0;
    const size_t length = begin(false);
    return length && read_start(request, length) ? length : 0;
}

size_t bc_project_worker_begin(void) {
    return begin(true);
}

uint32_t bc_project_worker_read(uint8_t *request, size_t length) {
    return read_start(request, length);
}

uint32_t bc_project_worker_host(const uint8_t *request, size_t request_length,
    uint8_t *reply, size_t reply_capacity, size_t *reply_length, size_t deadline_ticks) {
    (void)deadline_ticks; /* The Windows broker controls this transport's deadline. */
    if (!start_read || !result_pipe || !next_call || host_cancelled || compile_cancelled ||
        !request || !request_length || request_length > BC_PROJECT_HOST_MAX ||
        !reply || !reply_capacity || reply_capacity > BC_PROJECT_HOST_MAX || !reply_length)
        return 0;
    bc_worker_frame host = result_frame;
    host.kind = BC_WORKER_HOST_REQUEST;
    host.correlation = next_call;
    host.length = (uint32_t)request_length;
    if (!send(result_pipe, &host) || !transfer(result_pipe, NULL, request, host.length)) {
        result_pipe = NULL;
        return 0;
    }
    ++result_frame.sequence;

    host.kind = BC_WORKER_HOST_REPLY;
    host.sequence = 2 + next_call;
    host.length = (uint32_t)reply_capacity;
    uint8_t wire[BC_WORKER_FRAME_BYTES];
    bc_worker_frame received;
    if (transfer(input_pipe, wire, NULL, sizeof(wire))) {
        if (bc_worker_frame_preflight(wire, sizeof(wire), &host, &received) &&
            received.length && transfer(input_pipe, reply, NULL, received.length)) {
            ++next_call;
            *reply_length = received.length;
            return 1;
        }
        host.kind = BC_WORKER_CANCEL;
        host.length = 0;
        host.correlation = 0;
        if (bc_worker_frame_preflight(wire, sizeof(wire), &host, &received)) {
            host_cancelled = true;
            return 2;
        }
    }
    result_pipe = NULL;
    return 0;
}

uint32_t bc_scalar_worker_finish(const uint8_t *result, size_t length) {
    if (!start_read || !result_pipe || !result || !length || length > result_capacity) return 0;
    HANDLE output = result_pipe;
    result_pipe = NULL;
    if (compile_cancelled) return 1;
    result_frame.length = (uint32_t)length;
    return send(output, &result_frame) && transfer(output, NULL, result, result_frame.length);
}
