/* Exercise the actual child transport and broker reap with controlled exits. */
#include "../../native/linux-input-worker.c"

#include <assert.h>
#include <stdlib.h>

uint32_t bc_cli_enable_cancel(void) { return 1; }
uint32_t bc_cli_cancel_requested(void) { return 0; }

static void exchange(size_t sent, int exit_status, int expected) {
    uint8_t bytes[2] = {77, 42};
    size_t length = SIZE_MAX;
    uint32_t state = bc_linux_input_worker_begin(bytes, 1, &length, 0);
    if (state == WORKER_CHILD) {
        if (sent) assert(write(worker_socket, bytes, sent) == (ssize_t)sent);
        assert(close(worker_socket) == 0);
        _exit(exit_status);
    }
    assert(state == (uint32_t)expected);
    assert(length == (expected == WORKER_RESULT ? 1 : SIZE_MAX));
    assert(waitpid(-1, NULL, WNOHANG) == -1 && errno == ECHILD);
}

static void isolated_exchange(bool denied) {
    uint8_t result = 0;
    size_t length = SIZE_MAX;
    uint32_t state = bc_linux_input_worker_begin(&result, 1, &length, 1);
    if (state == WORKER_CHILD) {
        /* A first Engine bind reads both identifiers after isolation. */
        assert(getpid() == gettid());
        if (denied) (void)open("/dev/null", O_RDONLY);
        /* The worker must be able to make its first guest heap allocation. */
        uint8_t *volatile data = malloc(64);
        assert(data);
        data[0] = 77;
        const uint8_t value = data[0];
        free(data);
        (void)bc_linux_input_worker_finish(&value, 1);
        _exit(1);
    }
    assert(state == (denied ? WORKER_IO : WORKER_RESULT));
    assert(length == (denied ? SIZE_MAX : 1));
    if (!denied) assert(result == 77);
    assert(waitpid(-1, NULL, WNOHANG) == -1 && errno == ECHILD);
}

static void auto_reap_exchange(void (*handler)(int), int flags) {
    struct sigaction action = {.sa_handler = handler, .sa_flags = flags};
    struct sigaction previous, actual;
    assert(sigemptyset(&action.sa_mask) == 0);
    assert(sigaction(SIGCHLD, &action, &previous) == 0);
    isolated_exchange(false);
    assert(sigaction(SIGCHLD, NULL, &actual) == 0);
    assert(actual.sa_handler == handler && (actual.sa_flags & SA_NOCLDWAIT) == flags);
    exchange(1, 7, WORKER_IO);
    assert(sigaction(SIGCHLD, &previous, NULL) == 0);
}

static void configured_exchange(size_t sent, bool clean, size_t memory, uint32_t expected) {
    uint8_t result[512] = {0};
    size_t length = SIZE_MAX;
    const size_t deadline = (monotonic_ms() + 1000) * TICKS_PER_MS;
    uint32_t state = bc_linux_project_worker_begin(result, sizeof(result), &length,
                                                    memory, 1000, 4096, 800, 800, 200, 1000, deadline);
    if (state == WORKER_CHILD) {
        uint8_t candidate[513] = {77};
        if (clean) (void)bc_linux_input_worker_finish(candidate, sent);
        (void)send(worker_socket, candidate, sent, MSG_NOSIGNAL);
        _exit(4);
    }
    assert(state == expected);
    assert(length == (expected == WORKER_RESULT ? sent : SIZE_MAX));
    if (expected == WORKER_RESULT) assert(result[0] == 77 && result[sent - 1] == 0);
    assert(waitpid(-1, NULL, WNOHANG) == -1 && errno == ECHILD);
}

static void reap_without_notification(void) {
    const pid_t child = fork();
    assert(child >= 0);
    if (child == 0) {
        const struct timespec pause = {.tv_nsec = 10000000};
        nanosleep(&pause, NULL);
        _exit(0);
    }
    assert(reap(child, -1, true, limit_after(0, 1000)) == WORKER_RESULT);
    assert(waitpid(-1, NULL, WNOHANG) == -1 && errno == ECHILD);
}

static void deadline_after_eof(void) {
    uint8_t result = 0;
    size_t length = SIZE_MAX;
    const worker_limits limits = {.deadline = limit_after(0, 3000), .startup_ms = 1000,
                                  .idle_ms = 1000, .shutdown_ms = 10};
    const uint32_t state = begin_worker(&result, 1, &length, false, &limits, NULL);
    if (state == WORKER_CHILD) {
        const uint8_t value = 77;
        assert(write(worker_socket, &value, 1) == 1);
        assert(close(worker_socket) == 0);
        for (;;) pause();
    }
    assert(state == WORKER_DEADLINE && length == SIZE_MAX);
    assert(waitpid(-1, NULL, WNOHANG) == -1 && errno == ECHILD);
}

typedef enum broker_case { CLEAN, REPEATED_REQUEST, ABNORMAL_RESULT, EXPIRED_REQUEST } broker_case;
typedef struct broker_probe { broker_case mode; unsigned callbacks; } broker_probe;

static size_t probe_reply(void *context, uint64_t call, const uint8_t *request, size_t length,
    uint8_t *reply, size_t capacity, uint64_t *deadline) {
    broker_probe *probe = context;
    assert(call == 1 && length == 5 && request[4] == 99 && capacity == 1 && !expired(*deadline));
    ++probe->callbacks;
    reply[0] = 77;
    return 1;
}

static int32_t probe_worker(void) {
    const broker_probe *probe = worker_broker->context;
    uint8_t request[5], reply[1];
    size_t length = 0;
    const uint64_t deadline = probe->mode == EXPIRED_REQUEST ? monotonic_ms() : limit_after(0, 1500);
    if (bc_project_worker_begin() != sizeof(request) ||
        !bc_project_worker_read(request, sizeof(request)) ||
        !bc_project_worker_host(request, sizeof(request), reply, sizeof(reply), &length, deadline * TICKS_PER_MS) ||
        length != sizeof(reply)) return 4;
    if (probe->mode == REPEATED_REQUEST) {
        /* Send the same session's already-consumed request a second time. */
        const bc_worker_frame old = broker_frame(worker_broker, BC_WORKER_HOST_REQUEST, 2, deadline, sizeof(request));
        return send_frame(worker_socket, &old, request, NULL, NULL) ? 0 : 4;
    }
    if (!bc_scalar_worker_finish(reply, length)) return 4;
    return probe->mode == ABNORMAL_RESULT ? 4 : 0;
}

static void broker_exchange(broker_case mode, uint32_t expected) {
    const uint8_t request[5] = {0, 0, 0, 0, 99};
    uint8_t result[1] = {0}, configuration[28] = {0};
    size_t length = SIZE_MAX;
    broker_probe probe = {.mode = mode};
    const bc_linux_worker_broker broker = {.request = request, .request_length = sizeof(request),
        .calls = 2, .request_limit = sizeof(request), .reply_limit = sizeof(result), .nonce = {1},
        .run_child = probe_worker, .respond = probe_reply, .context = &probe};
    put_le(configuration, 4, ISOLATED_MEMORY);
    put_le(configuration + 4, 4, 2000);
    put_le(configuration + 8, 4, 1000);
    put_le(configuration + 12, 4, 1000);
    put_le(configuration + 16, 4, 500);
    put_le(configuration + 20, 4, 2000);
    assert(bc_linux_worker_broker_begin(result, sizeof(result), &length, configuration, &broker) == expected);
    assert(probe.callbacks == (mode == EXPIRED_REQUEST ? 0u : 1u));
    assert(length == (expected == WORKER_RESULT ? sizeof(result) : SIZE_MAX));
    if (expected == WORKER_RESULT) assert(result[0] == 77);
    assert(waitpid(-1, NULL, WNOHANG) == -1 && errno == ECHILD);
}

int main(void) {
    exchange(1, 0, WORKER_RESULT);
    exchange(0, 0, WORKER_IO);
    exchange(2, 0, WORKER_IO);
    exchange(1, 7, WORKER_IO);
    isolated_exchange(false);
    isolated_exchange(true);
    auto_reap_exchange(SIG_IGN, 0);
    auto_reap_exchange(SIG_DFL, SA_NOCLDWAIT);
    configured_exchange(512, true, ISOLATED_MEMORY, WORKER_RESULT);
    configured_exchange(513, true, ISOLATED_MEMORY, WORKER_IO);
    configured_exchange(512, false, ISOLATED_MEMORY, WORKER_IO);
    configured_exchange(512, true, 1, WORKER_UNAVAILABLE);
    reap_without_notification();
    deadline_after_eof();
    broker_exchange(CLEAN, WORKER_RESULT);
    broker_exchange(REPEATED_REQUEST, WORKER_IO);
    broker_exchange(ABNORMAL_RESULT, WORKER_IO);
    broker_exchange(EXPIRED_REQUEST, WORKER_DEADLINE);
    return 0;
}
