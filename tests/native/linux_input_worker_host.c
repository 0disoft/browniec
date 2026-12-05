/* Exercise the actual child transport and broker reap with controlled exits. */
#include "../../native/linux-input-worker.c"

#include <assert.h>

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
        if (denied) (void)open("/dev/null", O_RDONLY);
        const uint8_t value = 77;
        (void)bc_linux_input_worker_finish(&value, 1);
        _exit(1);
    }
    assert(state == (denied ? WORKER_IO : WORKER_RESULT));
    assert(length == (denied ? SIZE_MAX : 1));
    if (!denied) assert(result == 77);
    assert(waitpid(-1, NULL, WNOHANG) == -1 && errno == ECHILD);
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

int main(void) {
    exchange(1, 0, WORKER_RESULT);
    exchange(0, 0, WORKER_IO);
    exchange(2, 0, WORKER_IO);
    exchange(1, 7, WORKER_IO);
    isolated_exchange(false);
    isolated_exchange(true);
    configured_exchange(512, true, ISOLATED_MEMORY, WORKER_RESULT);
    configured_exchange(513, true, ISOLATED_MEMORY, WORKER_IO);
    configured_exchange(512, false, ISOLATED_MEMORY, WORKER_IO);
    configured_exchange(512, true, 1, WORKER_UNAVAILABLE);
    return 0;
}
