/* Time the native input worker with a minimal successful child result. */
#define _POSIX_C_SOURCE 200809L
#include "native/linux-cli-io.h"

#include <errno.h>
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/wait.h>
#include <time.h>

enum { SAMPLES = 41, WORKER_CHILD = 1, WORKER_RESULT = 2 };
static uint64_t first_wait;

uint32_t bc_linux_input_worker_begin(uint8_t *result, size_t capacity, size_t *length, uint32_t isolated);
uint32_t bc_linux_input_worker_finish(const uint8_t *data, size_t length);

uint32_t bc_cli_enable_cancel(void) { return 1; }
uint32_t bc_cli_cancel_requested(void) { return 0; }

static uint64_t now_ns(void) {
    struct timespec value;
    if (clock_gettime(CLOCK_MONOTONIC, &value) != 0) {
        perror("clock_gettime");
        exit(1);
    }
    return (uint64_t)value.tv_sec * 1000000000 + (uint64_t)value.tv_nsec;
}

extern pid_t __real_waitpid(pid_t worker, int *status, int options);

pid_t __wrap_waitpid(pid_t worker, int *status, int options) {
    if (first_wait == 0) first_wait = now_ns();
    return __real_waitpid(worker, status, options);
}

static int compare(const void *left, const void *right) {
    const uint64_t a = *(const uint64_t *)left, b = *(const uint64_t *)right;
    return (a > b) - (a < b);
}

static void report(const char *key, uint64_t values[SAMPLES]) {
    qsort(values, SAMPLES, sizeof(*values), compare);
    printf("\"%s\":{\"p50Ns\":%" PRIu64 ",\"p95Ns\":%" PRIu64 "}",
           key, values[SAMPLES / 2], values[(95 * SAMPLES + 99) / 100 - 1]);
}

int main(void) {
    uint64_t total[SAMPLES], reap[SAMPLES];
    for (size_t i = 0; i < SAMPLES; ++i) {
        const uint8_t payload = 77;
        uint8_t result = 0;
        size_t length = 0;
        first_wait = 0;
        const uint64_t start = now_ns();
        const uint32_t state = bc_linux_input_worker_begin(&result, sizeof(result), &length, 0);
        if (state == WORKER_CHILD) {
            bc_linux_input_worker_finish(&payload, sizeof(payload));
            return 1;
        }
        const uint64_t end = now_ns();
        if (state != WORKER_RESULT || length != sizeof(payload) || result != payload ||
            first_wait < start || first_wait > end || __real_waitpid(-1, NULL, WNOHANG) != -1 || errno != ECHILD) {
            fputs("Worker result or reap did not match the native contract\n", stderr);
            return 1;
        }
        total[i] = end - start;
        reap[i] = end - first_wait;
    }
    printf("{\"samples\":%d,", SAMPLES);
    report("workerRoundTrip", total);
    putchar(',');
    report("reapAfterEof", reap);
    puts("}");
    return 0;
}
