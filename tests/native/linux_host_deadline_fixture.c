#define _GNU_SOURCE
#include "native/restricted_worker_frame.h"

#include <dlfcn.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>

typedef struct {
    atomic_bool delayed;
    atomic_uint launches;
} observations;

static observations *shared;
static bool delay_request;
static ssize_t (*send_bytes)(int, const void *, size_t, int);
static int (*launch)(const char *, char *const []);

__attribute__((constructor)) static void initialize(void) {
    send_bytes = dlsym(RTLD_NEXT, "send");
    launch = dlsym(RTLD_NEXT, "execv");
    shared = mmap(NULL, sizeof(*shared), PROT_READ | PROT_WRITE, MAP_SHARED | MAP_ANONYMOUS, -1, 0);
    if (!send_bytes || !launch || shared == MAP_FAILED) _exit(99);
    atomic_init(&shared->delayed, false);
    atomic_init(&shared->launches, 0);
    delay_request = getenv("BC_TEST_DELAY_HOST_REQUEST") != NULL;
}

__attribute__((destructor)) static void report(void) {
    fprintf(stderr, "delayed=%d execs=%u\n", atomic_load(&shared->delayed), atomic_load(&shared->launches));
}

static uint64_t milliseconds(void) {
    struct timespec time;
    if (clock_gettime(CLOCK_BOOTTIME, &time)) _exit(98);
    return (uint64_t)time.tv_sec * 1000 + (uint64_t)time.tv_nsec / 1000000;
}

ssize_t send(int fd, const void *data, size_t length, int flags) {
    const uint8_t *frame = data;
    if (delay_request && fd == 3 && length == BC_WORKER_FRAME_BYTES && !memcmp(frame, "BCWK", 4) &&
        frame[6] == BC_WORKER_HOST_REQUEST && frame[7] == 0 && !atomic_load(&shared->delayed)) {
        const uint64_t until = milliseconds() + 750;
        /* The isolated child can read the clock while blocked from sleeping or writing a test log. */
        while (milliseconds() < until) {}
        atomic_store(&shared->delayed, true);
    }
    return send_bytes(fd, data, length, flags);
}

int execv(const char *path, char *const arguments[]) {
    atomic_fetch_add(&shared->launches, 1);
    return launch(path, arguments);
}
