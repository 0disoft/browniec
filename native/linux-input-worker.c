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
static int worker_socket = -1;

static uint64_t monotonic_ms(void) {
    struct timespec now;
    if (clock_gettime(CLOCK_MONOTONIC, &now)) return UINT64_MAX;
    return (uint64_t)now.tv_sec * 1000 + (uint64_t)now.tv_nsec / 1000000;
}

static bool expired(uint64_t deadline) {
    return deadline && monotonic_ms() >= deadline;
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
static bool isolate_worker(void) {
    if (worker_socket != 3) {
        if (dup3(worker_socket, 3, O_CLOEXEC) < 0) return false;
        worker_socket = 3;
    }
    if (syscall(SYS_close_range, 4u, ~0u, 0u) ||
        !lower_limit(RLIMIT_CORE, 0, 0) ||
        !lower_limit(RLIMIT_AS, ISOLATED_MEMORY, ISOLATED_MEMORY) ||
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

static bool read_result(int fd, uint8_t *result, size_t capacity, size_t *length, uint64_t deadline) {
    size_t received = 0;
    while (!bc_cli_cancel_requested() && !expired(deadline)) {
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

static uint32_t reap(pid_t worker, bool candidate, uint64_t deadline) {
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
        const struct timespec interval = {.tv_nsec = CHECK_CANCEL_MS * 1000000};
        nanosleep(&interval, NULL);
    }
}

/* The caller has frozen the program and file bytes and closed the file before
   fork. The trusted child inherits those immutable snapshots. Only a bounded
   result can flow back, and publication waits for EOF and a clean reap. */
uint32_t bc_linux_input_worker_begin(uint8_t *result, size_t capacity, size_t *length, uint32_t isolated) {
    if (worker_socket >= 0 || !result || !length || !capacity || capacity > RESULT_LIMIT ||
        !bc_cli_enable_cancel()) return WORKER_UNAVAILABLE;
    if (bc_cli_cancel_requested()) return WORKER_CANCELLED;
    uint64_t deadline = 0;
    if (isolated) {
        const uint64_t start = monotonic_ms();
        if (start > UINT64_MAX - ISOLATED_WALL_MS) return WORKER_UNAVAILABLE;
        deadline = start + ISOLATED_WALL_MS;
    }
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
        if (isolated && !isolate_worker()) {
            /* Wake the result reader without letting EOF trigger early kill. */
            const uint8_t failed = 0;
            (void)send(worker_socket, &failed, sizeof(failed), MSG_NOSIGNAL);
            _exit(SETUP_FAILED);
        }
        return WORKER_CHILD;
    }
    close(pair[1]);
    if (child < 0) { close(pair[0]); return WORKER_UNAVAILABLE; }
    size_t received = 0;
    const bool candidate = read_result(pair[0], result, capacity, &received, deadline);
    close(pair[0]);
    const uint32_t status = reap(child, candidate, deadline);
    if (bc_cli_cancel_requested()) return WORKER_CANCELLED;
    if (expired(deadline)) return WORKER_DEADLINE;
    if (status != WORKER_RESULT) return status;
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
