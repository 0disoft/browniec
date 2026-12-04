#define _GNU_SOURCE
#include "native/linux-cli-io.h"

#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <sys/prctl.h>
#include <sys/socket.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

enum { WORKER_UNAVAILABLE = 0, WORKER_CHILD = 1, WORKER_RESULT = 2,
       WORKER_CANCELLED = 3, WORKER_IO = 5 };
enum { RESULT_LIMIT = 256, CHECK_CANCEL_MS = 20 };
static int worker_socket = -1;

static bool read_result(int fd, uint8_t *result, size_t capacity, size_t *length) {
    size_t received = 0;
    while (!bc_cli_cancel_requested()) {
        struct pollfd state = {.fd = fd, .events = POLLIN};
        const int ready = poll(&state, 1, CHECK_CANCEL_MS);
        if (ready == 0 || (ready < 0 && errno == EINTR)) continue;
        if (ready < 0 || (state.revents & (POLLERR | POLLNVAL))) return false;
        uint8_t trailing;
        const ssize_t bytes = read(fd, received < capacity ? result + received : &trailing,
                                   received < capacity ? capacity - received : 1);
        if (bytes < 0 && errno == EINTR) continue;
        if (bytes < 0) return false;
        if (!bytes) { *length = received; return received != 0; }
        if (received == capacity) return false;
        received += (size_t)bytes;
    }
    return false;
}

static bool reap(pid_t worker, bool candidate) {
    bool terminated = false;
    for (;;) {
        if (!candidate || bc_cli_cancel_requested()) {
            if (!terminated) { kill(worker, SIGKILL); terminated = true; }
        }
        int status;
        const pid_t done = waitpid(worker, &status, terminated ? 0 : WNOHANG);
        if (done < 0 && errno == EINTR) continue;
        if (done < 0) return false;
        if (done == worker) return !terminated && WIFEXITED(status) && WEXITSTATUS(status) == 0;
        const struct timespec interval = {.tv_nsec = CHECK_CANCEL_MS * 1000000};
        nanosleep(&interval, NULL);
    }
}

/* The caller has frozen the program and file bytes and closed the file before
   fork. The trusted child inherits those immutable snapshots. Only a bounded
   result can flow back, and publication waits for EOF and a clean reap. */
uint32_t bc_linux_input_worker_begin(uint8_t *result, size_t capacity, size_t *length) {
    if (worker_socket >= 0 || !result || !length || !capacity || capacity > RESULT_LIMIT ||
        !bc_cli_enable_cancel()) return WORKER_UNAVAILABLE;
    if (bc_cli_cancel_requested()) return WORKER_CANCELLED;
    int pair[2];
    if (socketpair(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0, pair)) return WORKER_UNAVAILABLE;
    const pid_t parent = getpid();
    const pid_t child = fork();
    if (child == 0) {
        close(pair[0]);
        if (prctl(PR_SET_PDEATHSIG, SIGKILL) || getppid() != parent) _exit(4);
        worker_socket = pair[1] >= 3 ? pair[1] : fcntl(pair[1], F_DUPFD_CLOEXEC, 3);
        if (worker_socket < 0) _exit(4);
        close(STDIN_FILENO);
        close(STDOUT_FILENO);
        close(STDERR_FILENO);
        return WORKER_CHILD;
    }
    close(pair[1]);
    if (child < 0) { close(pair[0]); return WORKER_UNAVAILABLE; }
    size_t received = 0;
    const bool candidate = read_result(pair[0], result, capacity, &received);
    close(pair[0]);
    const bool clean = reap(child, candidate);
    if (bc_cli_cancel_requested()) return WORKER_CANCELLED;
    if (!candidate || !clean) return WORKER_IO;
    *length = received;
    return WORKER_RESULT;
}

uint32_t bc_linux_input_worker_finish(const uint8_t *data, size_t length) {
    if (worker_socket < 0) return 0;
    if (!data || !length || length > RESULT_LIMIT) _exit(4);
    while (length) {
        const ssize_t count = send(worker_socket, data, length, MSG_NOSIGNAL);
        if (count < 0 && errno == EINTR) continue;
        if (count <= 0) _exit(4);
        data += count;
        length -= (size_t)count;
    }
    close(worker_socket);
    _exit(0);
}
