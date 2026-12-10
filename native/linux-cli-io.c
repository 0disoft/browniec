#define _GNU_SOURCE
#include "native/linux-cli-io.h"
#include "native/cli-console.h"

#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#define INPUT_MAX (1024u * 1024u)
#define TICKS_PER_MILLISECOND 10000u

typedef struct { size_t length; uint8_t bytes[]; } input_snapshot;
static volatile sig_atomic_t cancelled;
static bool cancel_installed;

static void cancel_run(int number) { (void)number; cancelled = 1; }

uint32_t bc_cli_enable_cancel(void) {
    if (cancel_installed) return 1;
    struct sigaction action = {.sa_handler = cancel_run};
    if (sigemptyset(&action.sa_mask) || sigaction(SIGINT, &action, NULL)) return 0;
    cancel_installed = true;
    return 1;
}

uint32_t bc_cli_cancel_requested(void) { return cancelled != 0; }

bool bc_linux_path(const uint8_t *path, size_t length, char name[BC_LINUX_PATH_MAX + 1]) {
    if (!path || !length || length > BC_LINUX_PATH_MAX || memchr(path, 0, length)) return false;
    memcpy(name, path, length);
    name[length] = 0;
    return true;
}

static uint32_t wait_for_io(int fd, short events, uintptr_t deadline) {
    sigset_t interrupt, previous;
    if (sigemptyset(&interrupt) || sigaddset(&interrupt, SIGINT) ||
        sigprocmask(SIG_BLOCK, &interrupt, &previous)) return BC_LINUX_INPUT_IO;

    uint32_t status = BC_LINUX_INPUT_OK;
    while (!cancelled) {
        struct timespec remaining;
        const struct timespec *timeout = NULL;
        if (deadline) {
            const uintptr_t now = bc_runtime_engine_monotonic_ticks();
            if (now >= deadline) { status = BC_LINUX_INPUT_DEADLINE; break; }
            const uintptr_t ms = (deadline - now + TICKS_PER_MILLISECOND - 1) / TICKS_PER_MILLISECOND;
            remaining.tv_sec = (time_t)(ms / 1000);
            remaining.tv_nsec = (long)(ms % 1000) * 1000000L;
            timeout = &remaining;
        }
        struct pollfd ready = {.fd = fd, .events = events};
        /* Apply the original mask atomically with the wait so a pending SIGINT wakes it. */
        const int polled = ppoll(&ready, 1, timeout, &previous);
        if (polled < 0 && errno == EINTR) continue;
        if (polled < 0 || (ready.revents & (POLLERR | POLLNVAL))) status = BC_LINUX_INPUT_IO;
        else if (polled == 0) status = BC_LINUX_INPUT_DEADLINE;
        break;
    }
    if (sigprocmask(SIG_SETMASK, &previous, NULL)) return BC_LINUX_INPUT_IO;
    return cancelled ? BC_LINUX_INPUT_CANCELLED : status;
}

static uint32_t console_ready(int fd, short events, uintptr_t deadline) {
    switch (wait_for_io(fd, events, deadline)) {
        case BC_LINUX_INPUT_OK: return BC_CONSOLE_OK;
        case BC_LINUX_INPUT_CANCELLED: return BC_CONSOLE_CANCELLED;
        case BC_LINUX_INPUT_DEADLINE: return BC_CONSOLE_DEADLINE;
        default: return BC_CONSOLE_IO;
    }
}

static uint32_t console_next(void *context, uint8_t *byte) {
    const uintptr_t deadline = *(const uintptr_t *)context;
    for (;;) {
        const uint32_t ready = console_ready(STDIN_FILENO, POLLIN, deadline);
        if (ready) return ready;
        const ssize_t n = read(STDIN_FILENO, byte, 1);
        if (n > 0) return BC_CONSOLE_OK;
        if (n == 0) return BC_CONSOLE_EOF;
        if (errno != EINTR && errno != EAGAIN) return BC_CONSOLE_IO;
    }
}

uint32_t bc_cli_console_read(uint8_t *data, size_t capacity, size_t *length, uintptr_t deadline) {
    return bc_console_line(console_next, &deadline, data, capacity, length);
}

uint32_t bc_cli_console_write(const uint8_t *data, size_t length, uintptr_t deadline) {
    sigset_t pipe, previous, pending;
    if (sigemptyset(&pipe) || sigaddset(&pipe, SIGPIPE) ||
        sigprocmask(SIG_BLOCK, &pipe, &previous)) return BC_CONSOLE_IO;
    uint32_t status = BC_CONSOLE_IO;
    if (!sigpending(&pending)) {
        const bool was_pending = sigismember(&pending, SIGPIPE) == 1;
        status = BC_CONSOLE_OK;
        while (length) {
            status = console_ready(STDOUT_FILENO, POLLOUT, deadline);
            if (status) break;
            const ssize_t n = write(STDOUT_FILENO, data, length);
            if (n > 0) { data += n; length -= (size_t)n; continue; }
            if (n < 0 && (errno == EINTR || errno == EAGAIN)) continue;
            if (n < 0 && errno == EPIPE && !was_pending) {
                const struct timespec immediate = {0};
                while (sigtimedwait(&pipe, NULL, &immediate) < 0 && errno == EINTR) {}
            }
            status = BC_CONSOLE_IO;
            break;
        }
    }
    if (sigprocmask(SIG_SETMASK, &previous, NULL)) return BC_CONSOLE_IO;
    return status;
}

static uint32_t read_bytes(int fd, uint8_t *data, size_t limit, size_t *used, uintptr_t deadline, bool pipe) {
    size_t at = 0;
    for (;;) {
        if (cancelled) return BC_LINUX_INPUT_CANCELLED;
        if (pipe) {
            const uint32_t status = wait_for_io(fd, POLLIN, deadline);
            if (status) return status;
        }
        uint8_t extra;
        const ssize_t n = read(fd, at < limit ? data + at : &extra, at < limit ? limit - at : 1);
        if (pipe && cancelled) return BC_LINUX_INPUT_CANCELLED;
        if (n < 0 && errno == EINTR) continue;
        if (n < 0) return BC_LINUX_INPUT_IO;
        if (n == 0) { *used = at; return BC_LINUX_INPUT_OK; }
        if (at == limit) return BC_LINUX_INPUT_LIMIT;
        at += (size_t)n;
    }
}

uint32_t bc_linux_cli_read_source(const uint8_t *path, size_t length, uint8_t *data,
                                 size_t limit, size_t *used) {
    char name[4097];
    if (!length || length >= sizeof(name) || memchr(path, 0, length)) return BC_LINUX_INPUT_IO;
    memcpy(name, path, length);
    name[length] = 0;
    int fd;
    do { fd = open(name, O_RDONLY | O_NONBLOCK | O_CLOEXEC); } while (fd < 0 && errno == EINTR);
    if (fd < 0) return BC_LINUX_INPUT_IO;
    struct stat kind;
    uint32_t status = BC_LINUX_INPUT_IO;
    if (fstat(fd, &kind) == 0 && S_ISREG(kind.st_mode)) {
        status = read_bytes(fd, data, limit, used, 0, false);
    }
    close(fd);
    return status;
}

uint32_t bc_linux_read(int fd, uint8_t *data, size_t limit, size_t *used) {
    struct stat before, after;
    if (fstat(fd, &before) || !S_ISREG(before.st_mode) || before.st_size < 0) return BC_LINUX_INPUT_IO;
    if ((uintmax_t)before.st_size > limit) return BC_LINUX_INPUT_LIMIT;
    uint32_t status = read_bytes(fd, data, limit, used, 0, false);
    if (status) return status;
    if (fstat(fd, &after) || before.st_size != after.st_size || (uintmax_t)after.st_size != *used ||
        before.st_mtim.tv_sec != after.st_mtim.tv_sec || before.st_mtim.tv_nsec != after.st_mtim.tv_nsec ||
        before.st_ctim.tv_sec != after.st_ctim.tv_sec || before.st_ctim.tv_nsec != after.st_ctim.tv_nsec)
        return BC_LINUX_INPUT_IO;
    return BC_LINUX_INPUT_OK;
}

static input_snapshot *snapshot(size_t limit, uint32_t *status) {
    if (limit > INPUT_MAX) { *status = BC_LINUX_INPUT_LIMIT; return NULL; }
    input_snapshot *owner = malloc(sizeof(*owner) + (limit ? limit : 1));
    if (!owner) *status = BC_LINUX_INPUT_ALLOC;
    return owner;
}

void *bc_cli_read_input(const uint8_t *path, size_t length, size_t limit, uint32_t *status) {
    char name[BC_LINUX_PATH_MAX + 1];
    *status = BC_LINUX_INPUT_IO;
    if (!bc_linux_path(path, length, name)) return NULL;
    int fd = open(name, O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW);
    if (fd < 0) return NULL;
    input_snapshot *owner = snapshot(limit, status);
    if (owner) *status = bc_linux_read(fd, owner->bytes, limit, &owner->length);
    if (close(fd) && *status == BC_LINUX_INPUT_OK) *status = BC_LINUX_INPUT_IO;
    if (*status) { free(owner); return NULL; }
    return owner;
}

void *bc_cli_read_stdin(size_t limit, size_t timeout_ms, uint32_t *status) {
    struct stat kind;
    *status = BC_LINUX_INPUT_IO;
    if (timeout_ms > 60000 || fstat(STDIN_FILENO, &kind)) return NULL;
    const bool pipe = S_ISFIFO(kind.st_mode);
    if ((!pipe && !S_ISREG(kind.st_mode)) || (pipe && !bc_cli_enable_cancel())) return NULL;
    input_snapshot *owner = snapshot(limit, status);
    if (!owner) return NULL;
    const uintptr_t deadline = timeout_ms ? bc_runtime_engine_monotonic_ticks() + timeout_ms * TICKS_PER_MILLISECOND : 0;
    *status = read_bytes(STDIN_FILENO, owner->bytes, limit, &owner->length, deadline, pipe);
    if (*status) { free(owner); return NULL; }
    return owner;
}

size_t bc_cli_input_length(void *owner) { return ((input_snapshot *)owner)->length; }
const uint8_t *bc_cli_input_bytes(void *owner) { return ((input_snapshot *)owner)->bytes; }
void bc_cli_input_close(void *owner) { free(owner); }

static bool write_bytes(int fd, const uint8_t *bytes, size_t size) {
    while (size) {
        if (cancelled) return false;
        const ssize_t n = write(fd, bytes, size);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) return false;
        bytes += n;
        size -= (size_t)n;
    }
    return true;
}

uint32_t bc_cli_write_output(const uint8_t *path, size_t length, const uint8_t *data, size_t count) {
    char name[BC_LINUX_PATH_MAX + 1];
    if (count > INPUT_MAX || !bc_linux_path(path, length, name)) return 0;
    char *leaf = strrchr(name, '/');
    const char *parent = ".";
    if (leaf) { *leaf++ = 0; parent = *name ? name : "/"; } else { leaf = name; }
    if (!*leaf || !strcmp(leaf, ".") || !strcmp(leaf, "..")) return 0;
    const int dir = open(parent, O_RDONLY | O_DIRECTORY | O_CLOEXEC);
    if (dir < 0) return 0;
    const int fd = openat(dir, ".", O_TMPFILE | O_WRONLY | O_CLOEXEC, 0600);
    bool published = false;
    if (fd >= 0) {
        if (write_bytes(fd, data, count) && fsync(fd) == 0 && !cancelled) {
            published = linkat(fd, "", dir, leaf, AT_EMPTY_PATH) == 0;
            if (!published && (errno == ENOENT || errno == EPERM)) {
                /* Unprivileged callers may need to name the same pinned descriptor. */
                char descriptor[64];
                snprintf(descriptor, sizeof(descriptor), "/proc/self/fd/%d", fd);
                if (!cancelled) published = linkat(AT_FDCWD, descriptor, dir, leaf, AT_SYMLINK_FOLLOW) == 0;
            }
        }
        close(fd);
    }
    close(dir);
    return published;
}
