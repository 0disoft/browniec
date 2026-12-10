#define _GNU_SOURCE
#include "native/host_adapter_process_types.h"
#include "native/linux-cli-io.h"

#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <string.h>
#include <sys/prctl.h>
#include <sys/socket.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

enum phase { SEND, READ_HEADER, READ_BODY, READ_EOF, REAP_READY };

struct bc_adapter_process {
    pid_t child;
    int stream;
    int exit_fd;
    enum phase phase;
    bc_adapter_state state;
    uintptr_t deadline;
    size_t offset, length, reply_limit;
    uint8_t frame[BC_ADAPTER_HEADER_BYTES + BC_ADAPTER_BODY_LIMIT];
};

static bc_adapter_process process_storage;
static bc_adapter_budget budget = {
    .live_limit = 1,
    .launch_limit = 65535,
    .wire_limit = 65535 * (2 * BC_ADAPTER_HEADER_BYTES + 2 * BC_ADAPTER_BODY_LIMIT + 1)
};
static bc_adapter_slot cli_slot = {.budget = &budget};

static size_t wire_size(size_t request, size_t reply) {
    return 2 * BC_ADAPTER_HEADER_BYTES + request + reply + 1;
}

uint32_t bc_adapter_slot_admits(const void *owner, size_t request, size_t reply) {
    const bc_adapter_slot *slot = owner;
    if (slot != &cli_slot || slot->process || slot->generation == UINTPTR_MAX ||
        request > BC_ADAPTER_BODY_LIMIT || reply > BC_ADAPTER_BODY_LIMIT) return 0;
    return budget.live < budget.live_limit && budget.launches < budget.launch_limit &&
        budget.wire <= budget.wire_limit && wire_size(request, reply) <= budget.wire_limit - budget.wire;
}

void *bc_adapter_slot_process(const void *owner, const void *engine, uintptr_t generation) {
    const bc_adapter_slot *slot = owner;
    if (slot != &cli_slot || slot->engine != engine || slot->generation != generation) return NULL;
    return slot->process;
}

static bool expired(uintptr_t deadline) {
    return deadline && bc_runtime_engine_monotonic_ticks() >= deadline;
}

/* Keep process setup correct even if the caller closed a standard descriptor. */
static bool reserve_socket(int *fd) {
    if (*fd >= 3) return true;
    const int copy = fcntl(*fd, F_DUPFD_CLOEXEC, 3);
    if (copy < 0) return false;
    close(*fd);
    *fd = copy;
    return true;
}

static void execute(const char *file, int peer, pid_t parent) {
    if (setpgid(0, 0) || prctl(PR_SET_PDEATHSIG, SIGKILL) || getppid() != parent ||
        dup2(peer, STDIN_FILENO) < 0 || dup2(peer, STDOUT_FILENO) < 0) _exit(125);
    const int null_fd = open("/dev/null", O_WRONLY);
    if (null_fd < 0 || dup2(null_fd, STDERR_FILENO) < 0 ||
        syscall(SYS_close_range, 3u, ~0u, 0u)) _exit(125);
    char *const args[] = {(char *)file, NULL};
    execv(file, args);
    _exit(126);
}

int bc_adapter_path_valid(const uint8_t *path, size_t length) {
    return path && length >= 2 && length <= 4096 && path[0] == '/' && !memchr(path, 0, length);
}

uintptr_t bc_adapter_slot_start(void *owner, const void *engine, const uint8_t *path,
    size_t path_length, const uint8_t *header, const uint8_t *body, size_t body_length,
    size_t reply_limit, uintptr_t deadline) {
    if (!engine || !header || (body_length && !body) || !bc_adapter_slot_admits(owner, body_length, reply_limit))
        return 0;
    ++budget.launches;
    budget.wire += wire_size(body_length, reply_limit);
    if (!bc_adapter_path_valid(path, path_length) || expired(deadline) || bc_cli_cancel_requested()) return 0;

    /* An inherited SIG_IGN or SA_NOCLDWAIT must never auto-reap the child. */
    struct sigaction child_signal = {.sa_handler = SIG_DFL};
    if (sigemptyset(&child_signal.sa_mask) || sigaction(SIGCHLD, &child_signal, NULL)) return 0;

    char file[4097];
    memcpy(file, path, path_length);
    file[path_length] = 0;
    int pair[2];
    if (socketpair(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0, pair)) return 0;
    if (!reserve_socket(&pair[0]) || !reserve_socket(&pair[1])) {
        close(pair[0]);
        close(pair[1]);
        return 0;
    }

    const pid_t parent = getpid();
    const pid_t child = fork();
    if (child == 0) execute(file, pair[1], parent);
    close(pair[1]);
    if (child < 0) {
        close(pair[0]);
        return 0;
    }

    bc_adapter_process *session = &process_storage;
    session->child = child;
    session->stream = pair[0];
    session->exit_fd = -1;
    session->phase = SEND;
    session->state = BC_ADAPTER_PENDING;
    session->deadline = deadline;
    session->offset = 0;
    session->length = BC_ADAPTER_HEADER_BYTES + body_length;
    session->reply_limit = reply_limit;
    memcpy(session->frame, header, BC_ADAPTER_HEADER_BYTES);
    if (body_length) memcpy(session->frame + BC_ADAPTER_HEADER_BYTES, body, body_length);
    ++budget.live;
    cli_slot.process = session;
    cli_slot.engine = engine;
    return ++cli_slot.generation;
}

static bool retry(void) { return errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK; }

static bc_adapter_state advance(bc_adapter_process *s) {
    if (s->phase == REAP_READY) {
        siginfo_t exit_status = {0};
        /* Keep the child's identity reserved until close has signalled its group. */
        if (waitid(P_PID, (id_t)s->child, &exit_status, WEXITED | WNOHANG | WNOWAIT))
            return errno == EINTR ? BC_ADAPTER_PENDING : BC_ADAPTER_FAILED;
        if (!exit_status.si_pid) return BC_ADAPTER_PENDING;
        return exit_status.si_code == CLD_EXITED && exit_status.si_status == 0
            ? BC_ADAPTER_READY : BC_ADAPTER_FAILED;
    }
    if (s->phase == READ_EOF) {
        uint8_t extra;
        const ssize_t n = recv(s->stream, &extra, 1, MSG_DONTWAIT);
        if (n < 0 && retry()) return BC_ADAPTER_PENDING;
        if (n != 0) return BC_ADAPTER_FAILED;
        s->phase = REAP_READY;
#ifdef SYS_pidfd_open
        s->exit_fd = (int)syscall(SYS_pidfd_open, s->child, 0u);
#endif
        return BC_ADAPTER_PENDING;
    }
    const bool sending = s->phase == SEND;
    const size_t left = s->length - s->offset;
    const ssize_t n = sending
        ? send(s->stream, s->frame + s->offset, left, MSG_DONTWAIT | MSG_NOSIGNAL)
        : recv(s->stream, s->frame + s->offset, left, MSG_DONTWAIT);
    if (n < 0 && retry()) return BC_ADAPTER_PENDING;
    if (n <= 0) return BC_ADAPTER_FAILED;

    s->offset += (size_t)n;
    if (s->offset != s->length) return BC_ADAPTER_PENDING;
    if (sending) {
        if (shutdown(s->stream, SHUT_WR)) return BC_ADAPTER_FAILED;
        s->phase = READ_HEADER;
        s->offset = 0;
        s->length = BC_ADAPTER_HEADER_BYTES;
        return BC_ADAPTER_PENDING;
    }
    if (s->phase == READ_HEADER) return BC_ADAPTER_HEADER;
    s->phase = READ_EOF;
    return BC_ADAPTER_PENDING;
}

bc_adapter_state bc_adapter_process_step(bc_adapter_process *s) {
    if (bc_cli_cancel_requested()) return s->state = BC_ADAPTER_CANCELLED;
    if (expired(s->deadline)) return s->state = BC_ADAPTER_DEADLINE;
    if (s->state == BC_ADAPTER_PENDING) s->state = advance(s);
    return s->state;
}

const uint8_t *bc_adapter_process_frame(const bc_adapter_process *s, size_t *length) {
    if (s->state != BC_ADAPTER_HEADER && s->state != BC_ADAPTER_READY) return NULL;
    *length = s->length;
    return s->frame;
}

int bc_adapter_process_accept_body(bc_adapter_process *s, size_t length) {
    if (s->state != BC_ADAPTER_HEADER || length > s->reply_limit) return 0;
    s->length = BC_ADAPTER_HEADER_BYTES + length;
    s->phase = length ? READ_BODY : READ_EOF;
    s->state = BC_ADAPTER_PENDING;
    return 1;
}

void bc_adapter_process_cancel(bc_adapter_process *s) {
    s->state = BC_ADAPTER_CANCELLED;
}

void *bc_cli_adapter_slot(void) { return &cli_slot; }
static void pause_adapter(void) {
    const struct timespec interval = {.tv_nsec = 1000000L};
    nanosleep(&interval, NULL);
}

void bc_cli_adapter_wait(void) {
    const bc_adapter_process *s = cli_slot.process;
    if (!s || bc_cli_cancel_requested() || expired(s->deadline)) return;
    struct pollfd ready = {
        .fd = s->phase == REAP_READY ? s->exit_fd : s->stream,
        .events = s->phase == SEND ? POLLOUT : POLLIN
    };
    // Keep the existing cancellation polling interval. Readiness can wake us sooner.
    if (ready.fd < 0 || (poll(&ready, 1, 1) < 0 && errno != EINTR)) pause_adapter();
}

uint32_t bc_cli_adapter_reap(void) {
    bc_adapter_process *s = cli_slot.process;
    if (!s) return 1;
    if (s->stream >= 0) {
        /* Signal the original child before its group. Do not release its PID
           until both signals are sent, even after a successful reply. */
        (void)kill(s->child, SIGKILL);
        (void)kill(-s->child, SIGKILL);
        close(s->stream);
        s->stream = -1;
        if (s->exit_fd >= 0) close(s->exit_fd);
        s->exit_fd = -1;
    }
    const uintptr_t started = bc_runtime_engine_monotonic_ticks();
    for (;;) {
        const pid_t done = waitpid(s->child, NULL, WNOHANG);
        if (done == s->child || (done < 0 && errno == ECHILD)) {
            --budget.live;
            cli_slot.process = NULL;
            cli_slot.engine = NULL;
            return 1;
        }
        if (done < 0 && errno != EINTR) return 0;
        if (bc_runtime_engine_monotonic_ticks() - started >= 10000000u) return 0;
        pause_adapter();
    }
}
