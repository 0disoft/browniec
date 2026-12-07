#define _GNU_SOURCE
#include "native/linux-cli-io.h"

#include <errno.h>
#include <fcntl.h>
#include <linux/audit.h>
#include <linux/filter.h>
#include <linux/seccomp.h>
#include <poll.h>
#include <signal.h>
#include <stddef.h>
#include <stdio.h>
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
static int worker_socket = -1;
static size_t worker_result_limit = RESULT_LIMIT;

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
static bool isolate_worker(rlim_t memory) {
    if (worker_socket != 3) {
        if (dup3(worker_socket, 3, O_CLOEXEC) < 0) return false;
        worker_socket = 3;
    }
    if (syscall(SYS_close_range, 4u, ~0u, 0u) ||
        !lower_limit(RLIMIT_CORE, 0, 0) ||
        !lower_limit(RLIMIT_AS, memory, memory) ||
        !lower_limit(RLIMIT_CPU, 2, 3) ||
        prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0)) return false;
    struct sock_filter code[] = {
        BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, arch)),
        BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, AUDIT_ARCH_X86_64, 1, 0),
        BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_KILL_PROCESS),
        BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, nr)),
        ALLOW_SYSCALL(brk),
        ALLOW_SYSCALL(munmap),
        ALLOW_SYSCALL(madvise),
        ALLOW_SYSCALL(clock_gettime),
        ALLOW_SYSCALL(gettid),
        ALLOW_SYSCALL(rt_sigreturn),
        ALLOW_SYSCALL(exit),
        ALLOW_SYSCALL(exit_group),
        BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, __NR_sendto, 0, 4),
        BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, args[0])),
        BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, 3, 0, 1),
        BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ALLOW),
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
                             const worker_limits *limits) {
    if (worker_socket >= 0 || !result || !length || !capacity || !bc_cli_enable_cancel())
        return WORKER_UNAVAILABLE;
    if (bc_cli_cancel_requested()) return WORKER_CANCELLED;
    const uint64_t deadline = limits->deadline;
    const bool configured = limits->startup_ms != 0;
    uint64_t read_deadline = configured ? limit_after(deadline, limits->startup_ms) : deadline;
    if (expired(read_deadline)) return WORKER_DEADLINE;
    int pair[2];
    if (socketpair(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0, pair)) return WORKER_UNAVAILABLE;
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
                         !isolate_worker(limits->memory))) {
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
        return WORKER_CHILD;
    }
    close(pair[1]);
    if (child < 0) { close(pair[0]); return WORKER_UNAVAILABLE; }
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
        read_result(pair[0], result, capacity, &received, deadline, limits->idle_ms, &read_deadline);
    const bool read_timeout = expired(read_deadline);
    close(pair[0]);
    const uint64_t reap_deadline = configured ? limit_after(deadline, limits->shutdown_ms) : deadline;
    const bool report = candidate || (setup_report && ready == 0);
    // Open the descriptor after EOF, in the parent. waitpid remains the only
    // authority for the child's exit status and consumes the waitable child.
    const int exit_fd = report ? worker_exit_descriptor(child) : -1;
    const uint32_t status = reap(child, exit_fd, report, reap_deadline);
    if (exit_fd >= 0) close(exit_fd);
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
    return begin_worker(result, capacity, length, isolated != 0, &limits);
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
    return begin_worker(result, capacity, length, true, &limits);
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
