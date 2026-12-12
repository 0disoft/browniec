#define _GNU_SOURCE
#include "native/linux-cli-io.h"
#include "native/linux-worker-broker.h"
#include "native/restricted_worker_payload.h"
#include "native/restricted_worker_frame.c"

#include <errno.h>
#include <fcntl.h>
#include <linux/audit.h>
#include <linux/filter.h>
#include <linux/seccomp.h>
#include <poll.h>
#include <signal.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <sys/prctl.h>
#include <sys/resource.h>
#include <sys/socket.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

enum { WORKER_UNAVAILABLE = 0, WORKER_CHILD = 1, WORKER_RESULT = 2,
       WORKER_CANCELLED = 3, WORKER_IO = 5, WORKER_DEADLINE = 6 };
enum { RESULT_LIMIT = 256, CHECK_CANCEL_MS = 20, ISOLATED_WALL_MS = 5000,
       ISOLATED_MEMORY = 256 * 1024 * 1024, SETUP_FAILED = 126 };
enum { PROJECT_RESULT_LIMIT = 1048576 + RESULT_LIMIT + 7, TICKS_PER_MS = 10000 };
enum { HOST_REQUEST_DEADLINE_OFFSET = 24 };
static int worker_socket = -1;
static size_t worker_result_limit = RESULT_LIMIT;
static const bc_linux_worker_broker *worker_broker;
static uint64_t worker_sequence = 2;

static uint64_t monotonic_ms(void) {
    struct timespec now;
    if (clock_gettime(CLOCK_BOOTTIME, &now)) return UINT64_MAX;
    return (uint64_t)now.tv_sec * 1000 + (uint64_t)now.tv_nsec / 1000000;
}

static bool expired(uint64_t deadline) {
    return deadline && monotonic_ms() >= deadline;
}

static uint64_t earlier(uint64_t deadline, uint64_t other) {
    return deadline && (!other || deadline < other) ? deadline : other;
}

static uint64_t limit_after(uint64_t deadline, uint64_t duration) {
    const uint64_t start = monotonic_ms();
    return earlier(deadline, start <= UINT64_MAX - duration ? start + duration : start);
}

static int wait_ms(uint64_t deadline) {
    if (!deadline) return CHECK_CANCEL_MS;
    const uint64_t now = monotonic_ms();
    if (now >= deadline) return 0;
    const uint64_t remaining = deadline - now;
    return remaining < CHECK_CANCEL_MS ? (int)remaining : CHECK_CANCEL_MS;
}

static bool lower_limit(int kind, rlim_t soft, rlim_t hard) {
    struct rlimit limit;
    if (getrlimit(kind, &limit)) return false;
    if (limit.rlim_max > hard) limit.rlim_max = hard;
    if (limit.rlim_cur > soft) limit.rlim_cur = soft;
    if (limit.rlim_cur > limit.rlim_max) limit.rlim_cur = limit.rlim_max;
    return setrlimit(kind, &limit) == 0;
}

#define ALLOW_SYSCALL(name) \
    BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, __NR_##name, 0, 1), \
    BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ALLOW)

/* The VM takes only memory snapshots. No filesystem, process creation, or
   network syscalls are needed. Keep one descriptor for the result socket. */
static bool isolate_worker(rlim_t memory, bool brokered) {
    if (worker_socket != 3) {
        if (dup3(worker_socket, 3, O_CLOEXEC) < 0) return false;
        worker_socket = 3;
    }
    if (syscall(SYS_close_range, 4u, ~0u, 0u) ||
        !lower_limit(RLIMIT_CORE, 0, 0) ||
        !lower_limit(RLIMIT_AS, memory, memory) ||
        !lower_limit(RLIMIT_CPU, 2, 3) ||
        prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0)) return false;
    /* libc may seed its allocator with getrandom on the first allocation.
       Initialize it under the worker's limits before installing seccomp.
       Keep the allocation observable even in optimized native builds. */
    void *volatile heap_probe = malloc(1);
    if (!heap_probe) return false;
    free(heap_probe);
    struct sock_filter code[] = {
        BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, arch)),
#if defined(__x86_64__) && !defined(__ILP32__)
        BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, AUDIT_ARCH_X86_64, 1, 0),
#elif defined(__AARCH64EL__) && !defined(__ILP32__)
        BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, AUDIT_ARCH_AARCH64, 1, 0),
#else
#error Unsupported Linux worker architecture
#endif
        BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_KILL_PROCESS),
        BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, nr)),
        ALLOW_SYSCALL(brk),
        ALLOW_SYSCALL(munmap),
        ALLOW_SYSCALL(madvise),
        ALLOW_SYSCALL(clock_gettime),
        /* The ABI guard records the child process on first Engine bind. */
        ALLOW_SYSCALL(getpid),
        ALLOW_SYSCALL(gettid),
        ALLOW_SYSCALL(rt_sigreturn),
        ALLOW_SYSCALL(exit),
        ALLOW_SYSCALL(exit_group),
        BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, __NR_sendto, 0, 4),
        BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, args[0])),
        BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, 3, 0, 1),
        BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ALLOW),
        BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_KILL_PROCESS),
        BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, __NR_recvfrom, 0, 4),
        BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, args[0])),
        BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, 3, 0, 1),
        BPF_STMT(BPF_RET | BPF_K, brokered ? SECCOMP_RET_ALLOW : SECCOMP_RET_KILL_PROCESS),
        BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_KILL_PROCESS),
        BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, __NR_close, 0, 4),
        BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, args[0])),
        BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, 3, 0, 1),
        BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ALLOW),
        BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_KILL_PROCESS),
        BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, __NR_mmap, 0, 5),
        BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, args[2])),
        BPF_JUMP(BPF_JMP | BPF_JSET | BPF_K, PROT_EXEC, 3, 0),
        BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, args[3])),
        BPF_JUMP(BPF_JMP | BPF_JSET | BPF_K, MAP_ANONYMOUS, 0, 1),
        BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ALLOW),
        BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_KILL_PROCESS),
        BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_KILL_PROCESS),
    };
    struct sock_fprog filter = {.len = sizeof(code) / sizeof(*code), .filter = code};
    return syscall(SYS_seccomp, SECCOMP_SET_MODE_FILTER, 0, &filter) == 0;
}

static bool wait_readable(int fd, uint64_t deadline) {
    while (!bc_cli_cancel_requested()) {
        const int timeout = wait_ms(deadline);
        if (!timeout) return false;
        struct pollfd state = {.fd = fd, .events = POLLIN};
        const int ready = poll(&state, 1, timeout);
        if (ready == 0 || (ready < 0 && errno == EINTR)) continue;
        return ready > 0 && !(state.revents & (POLLERR | POLLNVAL));
    }
    return false;
}

static bool read_result(int fd, uint8_t *result, size_t capacity, size_t *length,
                        uint64_t deadline, uint64_t idle_ms, uint64_t *read_deadline) {
    size_t received = 0;
    while (wait_readable(fd, *read_deadline)) {
        uint8_t trailing;
        const ssize_t bytes = read(fd, received < capacity ? result + received : &trailing,
                                   received < capacity ? capacity - received : 1);
        if (bytes < 0 && errno == EINTR) continue;
        if (bytes < 0) return false;
        if (!bytes) { *length = received; return received != 0; }
        if (received == capacity) return false;
        received += (size_t)bytes;
        if (idle_ms) *read_deadline = limit_after(deadline, idle_ms);
    }
    return false;
}

static int worker_exit_descriptor(pid_t worker) {
#ifdef SYS_pidfd_open
    return (int)syscall(SYS_pidfd_open, worker, 0u);
#else
    (void)worker;
    return -1;
#endif
}

static uint32_t reap(pid_t worker, int exit_fd, bool candidate, uint64_t deadline) {
    bool terminated = false;
    for (;;) {
        const bool stop = bc_cli_cancel_requested() || expired(deadline);
        int status;
        const pid_t done = waitpid(worker, &status, terminated ? 0 : WNOHANG);
        if (done < 0 && errno == EINTR) continue;
        if (done < 0) return WORKER_IO;
        if (done == worker) {
            if (deadline && WIFEXITED(status) && WEXITSTATUS(status) == SETUP_FAILED)
                return WORKER_UNAVAILABLE;
            return !terminated && candidate && WIFEXITED(status) && WEXITSTATUS(status) == 0
                ? WORKER_RESULT : WORKER_IO;
        }
        if (stop || !candidate) {
            kill(worker, SIGKILL);
            terminated = true;
            continue;
        }
        const int timeout = wait_ms(deadline);
        if (exit_fd >= 0) {
            struct pollfd state = {.fd = exit_fd, .events = POLLIN};
            const int ready = poll(&state, 1, timeout);
            if (ready == 0 || (ready < 0 && errno == EINTR) ||
                (ready > 0 && (state.revents & (POLLIN | POLLHUP)))) continue;
            // Keep the existing timed wait if the exit notification fails.
            exit_fd = -1;
        }
        const struct timespec interval = {.tv_nsec = timeout * 1000000L};
        nanosleep(&interval, NULL);
    }
}

/* The caller has frozen the program and file bytes and closed the file before
   fork. The trusted child inherits those immutable snapshots. Only a bounded
   result can flow back, and publication waits for EOF and a clean reap. */
typedef struct worker_limits {
    uint64_t deadline, startup_ms, idle_ms, shutdown_ms;
    rlim_t memory;
} worker_limits;

/* The parent uses bounded nonblocking I/O. The child can block on its only
   socket because the parent can always close it and reap the child. */
static bool transfer(int fd, uint8_t *read_into, const uint8_t *write_from, size_t length,
    const worker_limits *limits, uint64_t *idle) {
    while (length) {
        if (limits && (bc_cli_cancel_requested() || expired(*idle))) return false;
        const int flags = limits ? MSG_DONTWAIT : 0;
        const ssize_t n = read_into ? recv(fd, read_into, length, flags) :
            send(fd, write_from, length, flags | MSG_NOSIGNAL);
        if (n < 0 && errno == EINTR) continue;
        if (n < 0 && limits && (errno == EAGAIN || errno == EWOULDBLOCK)) {
            struct pollfd pending = {.fd = fd, .events = read_into ? POLLIN : POLLOUT};
            const int ready = poll(&pending, 1, wait_ms(*idle));
            if ((ready < 0 && errno != EINTR) ||
                (ready > 0 && (pending.revents & (POLLERR | POLLNVAL)))) return false;
            continue;
        }
        if (n <= 0) return false;
        if (read_into) read_into += n;
        else write_from += n;
        length -= (size_t)n;
        if (limits && limits->idle_ms) *idle = limit_after(limits->deadline, limits->idle_ms);
    }
    return true;
}

static bc_worker_frame broker_frame(const bc_linux_worker_broker *broker,
    bc_worker_frame_kind kind, uint64_t sequence, uint64_t correlation, size_t length) {
    bc_worker_frame frame = {.kind = kind, .sequence = sequence, .correlation = correlation,
        .length = (uint32_t)length};
    memcpy(frame.nonce, broker->nonce, sizeof(frame.nonce));
    return frame;
}

static bool send_frame(int fd, const bc_worker_frame *frame, const uint8_t *body,
    const worker_limits *limits, uint64_t *idle) {
    uint8_t raw[BC_WORKER_FRAME_BYTES];
    return bc_worker_frame_encode(raw, frame) &&
        transfer(fd, NULL, raw, sizeof(raw), limits, idle) &&
        transfer(fd, NULL, body, frame->length, limits, idle);
}

static bool read_broker_result(int fd, uint8_t *result, size_t capacity, size_t *length,
    const worker_limits *limits, uint64_t *idle, const bc_linux_worker_broker *broker) {
    uint8_t raw[BC_WORKER_FRAME_BYTES], request[BC_PROJECT_BATCH_REQUEST_MAX], reply[1 + BC_PROJECT_BATCH_INPUT_MAX];
    for (uint64_t call = 1; ; ++call) {
        bc_worker_frame frame;
        if (!transfer(fd, raw, NULL, sizeof(raw), limits, idle)) return false;
        bc_worker_frame expected = broker_frame(broker, BC_WORKER_RESULT, call + 1, 0, capacity);
        if (bc_worker_frame_preflight(raw, sizeof(raw), &expected, &frame)) {
            if (!frame.length || !transfer(fd, result, NULL, frame.length, limits, idle)) return false;
            uint8_t trailing;
            ssize_t tail;
            do {
                if (!wait_readable(fd, *idle)) return false;
                tail = recv(fd, &trailing, 1, MSG_DONTWAIT);
            } while (tail < 0 && errno == EINTR);
            if (tail != 0) return false;
            *length = frame.length;
            return true;
        }
        /* On this private request, sequence identifies the call and correlation carries its deadline. */
        const uint64_t deadline = get_le(raw + HOST_REQUEST_DEADLINE_OFFSET, 8);
        expected = broker_frame(broker, BC_WORKER_HOST_REQUEST, call + 1, deadline, broker->request_limit);
        if (call > broker->calls || !deadline || !bc_worker_frame_preflight(raw, sizeof(raw), &expected, &frame) ||
            frame.length < 4 || !transfer(fd, request, NULL, frame.length, limits, idle)) return false;
        *idle = earlier(*idle, deadline);
        if (expired(*idle) || bc_cli_cancel_requested()) return false;
        const size_t size = broker->respond(broker->context, call, request, frame.length,
            reply, broker->reply_limit, idle);
        if (!size || size > broker->reply_limit) return false;
        const bc_worker_frame response = broker_frame(broker, BC_WORKER_HOST_REPLY, call + 1, call, size);
        if (!send_frame(fd, &response, reply, limits, idle)) return false;
    }
}

static bool within_address_space(rlim_t memory) {
    const long page = sysconf(_SC_PAGESIZE);
    FILE *statm = fopen("/proc/self/statm", "r");
    if (!statm) return false;
    unsigned long long pages = 0;
    const bool fits = page > 0 && fscanf(statm, "%llu", &pages) == 1 &&
        pages && pages <= memory / (unsigned long)page;
    return fclose(statm) == 0 && fits;
}

static uint32_t begin_worker(uint8_t *result, size_t capacity, size_t *length, bool isolated,
                             const worker_limits *limits, const bc_linux_worker_broker *broker) {
    if (worker_socket >= 0 || !result || !length || !capacity || !bc_cli_enable_cancel())
        return WORKER_UNAVAILABLE;
    if (bc_cli_cancel_requested()) return WORKER_CANCELLED;
    const uint64_t deadline = limits->deadline;
    const bool configured = limits->startup_ms != 0;
    uint64_t read_deadline = configured ? limit_after(deadline, limits->startup_ms) : deadline;
    if (expired(read_deadline)) return WORKER_DEADLINE;
    struct sigaction child_signal;
    if (sigaction(SIGCHLD, NULL, &child_signal)) return WORKER_UNAVAILABLE;
    const bool auto_reap = child_signal.sa_handler == SIG_IGN || (child_signal.sa_flags & SA_NOCLDWAIT);
    int pair[2];
    if (socketpair(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0, pair)) return WORKER_UNAVAILABLE;
    struct sigaction waitable = {.sa_handler = SIG_DFL};
    /* Keep the exit status available until the parent verifies the result. */
    if (auto_reap && (sigemptyset(&waitable.sa_mask) || sigaction(SIGCHLD, &waitable, NULL))) {
        close(pair[0]);
        close(pair[1]);
        return WORKER_UNAVAILABLE;
    }
    const pid_t parent = getpid();
    const pid_t child = fork();
    if (child == 0) {
        close(pair[0]);
        if (prctl(PR_SET_PDEATHSIG, SIGKILL) || getppid() != parent) _exit(isolated ? SETUP_FAILED : 4);
        worker_socket = pair[1] >= 3 ? pair[1] : fcntl(pair[1], F_DUPFD_CLOEXEC, 3);
        if (worker_socket < 0) _exit(isolated ? SETUP_FAILED : 4);
        close(STDIN_FILENO);
        close(STDOUT_FILENO);
        close(STDERR_FILENO);
        if (isolated && ((configured && !within_address_space(limits->memory)) ||
                         !isolate_worker(limits->memory, broker && broker->respond))) {
            /* Wake the result reader without letting EOF trigger early kill. */
            const uint8_t failed = 0;
            (void)send(worker_socket, &failed, sizeof(failed), MSG_NOSIGNAL);
            _exit(SETUP_FAILED);
        }
        if (configured) {
            const uint8_t ready = 1;
            if (send(worker_socket, &ready, sizeof(ready), MSG_NOSIGNAL) != sizeof(ready)) _exit(4);
        }
        worker_result_limit = capacity;
        if (broker) {
            worker_broker = broker;
            _exit(broker->run_child());
        }
        return WORKER_CHILD;
    }
    close(pair[1]);
    if (child < 0) {
        close(pair[0]);
        if (auto_reap) (void)sigaction(SIGCHLD, &child_signal, NULL);
        return WORKER_UNAVAILABLE;
    }
    if (broker && broker->starts) ++*broker->starts;
    size_t received = 0;
    uint8_t ready = 0;
    bool setup_report = false;
    if (configured) {
        while (wait_readable(pair[0], read_deadline)) {
            const ssize_t marker = read(pair[0], &ready, 1);
            if (marker < 0 && errno == EINTR) continue;
            setup_report = marker == 1;
            break;
        }
        if (ready == 1 && !expired(read_deadline)) read_deadline = limit_after(deadline, limits->idle_ms);
    }
    const bool candidate = (!configured || ready == 1) &&
        (broker ? read_broker_result(pair[0], result, capacity, &received, limits, &read_deadline, broker) :
            read_result(pair[0], result, capacity, &received, deadline, limits->idle_ms, &read_deadline));
    const bool read_timeout = expired(read_deadline);
    close(pair[0]);
    const uint64_t reap_deadline = configured ? limit_after(deadline, limits->shutdown_ms) : deadline;
    const bool report = candidate || (setup_report && ready == 0);
    // Open the descriptor after EOF, in the parent. waitpid remains the only
    // authority for the child's exit status and consumes the waitable child.
    const int exit_fd = report ? worker_exit_descriptor(child) : -1;
    const uint32_t status = reap(child, exit_fd, report, reap_deadline);
    if (exit_fd >= 0) close(exit_fd);
    if (auto_reap && sigaction(SIGCHLD, &child_signal, NULL)) return WORKER_IO;
    if (bc_cli_cancel_requested()) return WORKER_CANCELLED;
    if (read_timeout || expired(reap_deadline)) return WORKER_DEADLINE;
    if (status != WORKER_RESULT) return status;
    if (!candidate) return WORKER_IO;
    *length = received;
    return WORKER_RESULT;
}

uint32_t bc_linux_input_worker_begin(uint8_t *result, size_t capacity, size_t *length, uint32_t isolated) {
    if (capacity > RESULT_LIMIT) return WORKER_UNAVAILABLE;
    const worker_limits limits = {.deadline = isolated ? limit_after(0, ISOLATED_WALL_MS) : 0,
                                  .memory = ISOLATED_MEMORY};
    return begin_worker(result, capacity, length, isolated != 0, &limits, NULL);
}

/* Private Linux configured-project entry. Durations are milliseconds. The VM
   deadline uses the same BOOTTIME clock in 100 ns ticks. One runnable thread
   cannot spend more CPU time than its capped wall time. */
uint32_t bc_linux_project_worker_begin(uint8_t *result, size_t capacity, size_t *length,
                                      size_t memory, size_t cpu, size_t transport, size_t startup,
                                      size_t idle, size_t shutdown, size_t session, size_t deadline) {
    if (capacity > PROJECT_RESULT_LIMIT || capacity >= transport ||
        !memory || !cpu || !startup || !idle || !shutdown || !session || deadline < TICKS_PER_MS)
        return WORKER_UNAVAILABLE;
    const uint64_t ms = earlier(earlier(ISOLATED_WALL_MS, cpu), session);
    const worker_limits limits = {.deadline = limit_after(deadline / TICKS_PER_MS, ms),
        .startup_ms = startup, .idle_ms = idle, .shutdown_ms = shutdown,
        .memory = memory < ISOLATED_MEMORY ? memory : ISOLATED_MEMORY};
    return begin_worker(result, capacity, length, true, &limits, NULL);
}

uint32_t bc_linux_worker_broker_begin(uint8_t *result, size_t capacity, size_t *length,
    const uint8_t *configuration, const bc_linux_worker_broker *broker) {
    const size_t memory = get_le(configuration, 4), cpu = get_le(configuration + 4, 4);
    const size_t startup = get_le(configuration + 8, 4), idle = get_le(configuration + 12, 4);
    const size_t shutdown = get_le(configuration + 16, 4), session = get_le(configuration + 20, 4);
    if (!memory || !cpu || !startup || !idle || !shutdown || !session) return WORKER_UNAVAILABLE;
    const worker_limits limits = {.deadline = limit_after(0, earlier(earlier(ISOLATED_WALL_MS, cpu), session)),
        .startup_ms = startup, .idle_ms = idle, .shutdown_ms = shutdown,
        .memory = memory < ISOLATED_MEMORY ? memory : ISOLATED_MEMORY};
    return begin_worker(result, capacity, length, true, &limits, broker);
}

uint32_t bc_linux_scalar_worker_begin(uint8_t *result, size_t capacity, size_t *length,
    const bc_linux_worker_broker *broker) {
    if (capacity != BC_SCALAR_RESULT_MAX) return 0;
    const worker_limits limits = {.deadline = limit_after(0, ISOLATED_WALL_MS), .memory = ISOLATED_MEMORY};
    const uint32_t status = begin_worker(result, capacity, length, true, &limits, broker);
    if (status == WORKER_RESULT) return 1;
    if (status == WORKER_DEADLINE) return 2;
    if (status == WORKER_CANCELLED) return 3;
    return status == WORKER_IO ? 4 : 0;
}

size_t bc_scalar_worker_start(uint8_t *request, size_t capacity) {
    if (!worker_broker || capacity != BC_SCALAR_START_MAX) return 0;
    const size_t length = worker_broker->request_length;
    if (length < BC_SCALAR_I32_HEADER || length > capacity) return 0;
    const uint8_t operation = worker_broker->request[0];
    if (operation != BC_SCALAR_EVAL_I32 && operation != BC_SCALAR_EVAL_I64) return 0;
    const size_t header = operation == BC_SCALAR_EVAL_I64 ? BC_SCALAR_I64_HEADER : BC_SCALAR_I32_HEADER;
    if (length < header || length - header > BC_SCALAR_SOURCE_MAX) return 0;
    memcpy(request, worker_broker->request, length);
    return length;
}

size_t bc_project_worker_begin(void) {
    return worker_broker ? worker_broker->request_length : 0;
}

uint32_t bc_project_worker_read(uint8_t *request, size_t length) {
    if (!request || !worker_broker || length != worker_broker->request_length) return 0;
    memcpy(request, worker_broker->request, length);
    return 1;
}

uint32_t bc_project_worker_host(const uint8_t *request, size_t length, uint8_t *reply,
    size_t capacity, size_t *used, size_t deadline_ticks) {
    const bc_linux_worker_broker *broker = worker_broker;
    const uint64_t call = worker_sequence - 1;
    if (!broker || call > broker->calls || !request || length < 4 ||
        length > broker->request_limit || !reply || !capacity || !used) return 0;
    const uint64_t deadline = deadline_ticks / TICKS_PER_MS;
    const bc_worker_frame frame = broker_frame(broker, BC_WORKER_HOST_REQUEST, worker_sequence, deadline, length);
    if (!send_frame(worker_socket, &frame, request, NULL, NULL)) return 0;
    uint8_t raw[BC_WORKER_FRAME_BYTES];
    bc_worker_frame parsed;
    const size_t limit = capacity < broker->reply_limit ? capacity : broker->reply_limit;
    const bc_worker_frame expected = broker_frame(broker, BC_WORKER_HOST_REPLY, worker_sequence, call, limit);
    if (!transfer(worker_socket, raw, NULL, sizeof(raw), NULL, NULL) ||
        !bc_worker_frame_preflight(raw, sizeof(raw), &expected, &parsed) || !parsed.length ||
        !transfer(worker_socket, reply, NULL, parsed.length, NULL, NULL)) return 0;
    *used = parsed.length;
    ++worker_sequence;
    return 1;
}

uint32_t bc_scalar_worker_finish(const uint8_t *result, size_t length) {
    if (!worker_broker || !result || !length || length > worker_result_limit) return 0;
    const bc_worker_frame frame = broker_frame(worker_broker, BC_WORKER_RESULT, worker_sequence, 0, length);
    return send_frame(worker_socket, &frame, result, NULL, NULL);
}

uint32_t bc_linux_input_worker_finish(const uint8_t *data, size_t length) {
    if (worker_socket < 0) return 0;
    if (!data || !length || length > worker_result_limit) _exit(4);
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
