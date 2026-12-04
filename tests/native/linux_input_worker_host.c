/* Exercise the actual child transport and broker reap with controlled exits. */
#include "../../native/linux-input-worker.c"

#include <assert.h>

uint32_t bc_cli_enable_cancel(void) { return 1; }
uint32_t bc_cli_cancel_requested(void) { return 0; }

static void exchange(size_t sent, int exit_status, int expected) {
    uint8_t bytes[2] = {77, 42};
    size_t length = SIZE_MAX;
    uint32_t state = bc_linux_input_worker_begin(bytes, 1, &length);
    if (state == WORKER_CHILD) {
        if (sent) assert(write(worker_socket, bytes, sent) == (ssize_t)sent);
        assert(close(worker_socket) == 0);
        _exit(exit_status);
    }
    assert(state == (uint32_t)expected);
    assert(length == (expected == WORKER_RESULT ? 1 : SIZE_MAX));
    assert(waitpid(-1, NULL, WNOHANG) == -1 && errno == ECHILD);
}

int main(void) {
    exchange(1, 0, WORKER_RESULT);
    exchange(0, 0, WORKER_IO);
    exchange(2, 0, WORKER_IO);
    exchange(1, 7, WORKER_IO);
    return 0;
}
