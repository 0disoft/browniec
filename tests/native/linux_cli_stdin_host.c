#define _GNU_SOURCE
#include "native/linux-cli-io.h"

#include <assert.h>
#include <poll.h>
#include <signal.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

void *bc_cli_read_stdin(size_t limit, size_t timeout_ms, uint32_t *status);
int __real_poll(struct pollfd *fds, nfds_t count, int timeout);
int __real_ppoll(struct pollfd *fds, nfds_t count, const struct timespec *timeout,
                 const sigset_t *mask);

static bool interrupt_before_wait;

uintptr_t bc_runtime_engine_monotonic_ticks(void) {
    struct timespec now;
    assert(clock_gettime(CLOCK_MONOTONIC, &now) == 0);
    return (uintptr_t)now.tv_sec * 10000000u + (uintptr_t)now.tv_nsec / 100u;
}

int __wrap_poll(struct pollfd *fds, nfds_t count, int timeout) {
    if (interrupt_before_wait) assert(raise(SIGINT) == 0);
    return __real_poll(fds, count, timeout);
}

int __wrap_ppoll(struct pollfd *fds, nfds_t count, const struct timespec *timeout,
                 const sigset_t *mask) {
    if (interrupt_before_wait) assert(raise(SIGINT) == 0);
    return __real_ppoll(fds, count, timeout, mask);
}

static void pipe_wait(size_t timeout, bool cancel, uint32_t expected) {
    const pid_t child = fork();
    assert(child >= 0);
    if (child == 0) {
        int input[2];
        assert(pipe(input) == 0);
        assert(dup2(input[0], STDIN_FILENO) == STDIN_FILENO);
        assert(close(input[0]) == 0);
        interrupt_before_wait = cancel;
        alarm(2);
        uint32_t status;
        assert(bc_cli_read_stdin(16, timeout, &status) == NULL);
        assert(status == expected && bc_cli_cancel_requested() == (uint32_t)cancel);
        sigset_t mask;
        assert(sigprocmask(SIG_SETMASK, NULL, &mask) == 0 && sigismember(&mask, SIGINT) == 0);
        assert(close(input[1]) == 0);
        _exit(0);
    }
    int status;
    assert(waitpid(child, &status, 0) == child);
    assert(WIFEXITED(status) && WEXITSTATUS(status) == 0);
}

int main(void) {
    pipe_wait(30, true, BC_LINUX_INPUT_CANCELLED);
    pipe_wait(0, true, BC_LINUX_INPUT_CANCELLED);
    pipe_wait(30, false, BC_LINUX_INPUT_DEADLINE);
    return 0;
}
