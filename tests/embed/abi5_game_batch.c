#define _POSIX_C_SOURCE 200809L
#include "brownie_v5.h"
#include <assert.h>
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/resource.h>
#include <time.h>

// Standalone measurement fixture for two trusted move rules. Only independent
// rows known to return normally may run ahead of the publication cursor.
enum { N = 1000, SAMPLES = 40 };
static bc5_api api;
static bc5_analysis_v2 analysis;
static bc5_execution_v4 exec;
static const bc5_limits limits = {5, 1000, 16};
static bc5_plan *plans[2];
static bc5_image *images[2];
static uint64_t scratch[32], bound[2];
static int64_t input[N][2];
static bc5_row rows[N];
static unsigned target[N], dependent[N];
static bc5_result events[N];

static uint64_t now(void) {
    struct timespec t;
    assert(!clock_gettime(CLOCK_MONOTONIC, &t));
    return (uint64_t)t.tv_sec * 1000000000 + t.tv_nsec;
}

static void prepare(unsigned id) {
    const char *src = id ? "rule move_x(x: i32, dx: i32): i32 {\n    return x - dx\n}\n"
                         : "rule move_x(x: i32, dx: i32): i32 {\n    return x + dx\n}\n";
    bc5_descriptor d;
    bc5_result e;
    bc5_proof proof;
    bc5_workspace_size size;
    assert(!api.compile((const uint8_t *)src, strlen(src), &images[id], &d, &e));
    assert(!analysis.analyze(images[id], 16, &proof));
    assert(proof.fuel_upper == 5);
    bound[id] = proof.fuel_upper;
    bc5_approval a = {.generation = id + 1, .limits = limits};
    memcpy(a.digest, d.digest, 64);
    assert(!analysis.approve_proven(images[id], &a, &plans[id]));
    assert(!exec.workspace_size(plans[id], &size) && size.words <= 32);
}

static int independent(size_t i) {
    if (dependent[i] || rows[i].size != 16) return 0;
    int64_t x = input[i][0], dx = input[i][1];
    if (x < INT32_MIN || x > INT32_MAX || dx < INT32_MIN || dx > INT32_MAX) return 0;
    int64_t result = target[i] ? x - dx : x + dx;
    return result >= INT32_MIN && result <= INT32_MAX;
}

typedef struct {
    size_t completed, calls;
    uint64_t spent;
    uint32_t status;
} Run;

static Run run(size_t count, int group, uint64_t budget, uint64_t deadline) {
    Run r = {0};
    while (r.completed < count) {
        size_t i = r.completed, n = 1, done = 0;
        unsigned id = target[i];
        uint64_t left = budget - r.spent;
        if (left < bound[id]) break;
        if (group && i + 1 < count && target[i+1] == id && independent(i)) {
            while (i+n < count && target[i+n] == id && independent(i+n)) n++;
            if (n > left / bound[id]) n = 1;
        }
        r.calls++;
        r.status = exec.execute_into(0, plans[id], &limits, rows+i, n, events+i, n,
                                     &done, deadline, scratch, 32);
        for (size_t k = 0; k < done; k++) {
            bc5_result *e = &events[i+k];
            r.spent += e->fuel_used;
            r.completed++;
            if (e->outcome != BC5_RETURN) return r;
        }
        if (r.status) return r;
        assert(done == n);
    }
    return r;
}

static void parity(uint64_t fuel, uint64_t deadline, unsigned status, size_t completed,
                   unsigned error, size_t calls) {
    bc5_result expected[6];
    memset(events, 0xa5, sizeof expected);
    Run a = run(6, 0, fuel, deadline);
    memcpy(expected, events, sizeof expected);
    memset(events, 0xa5, sizeof expected);
    Run b = run(6, 1, fuel, deadline);
    assert(a.status == status && b.status == status && b.calls == calls);
    assert(a.completed == completed && b.completed == completed && a.spent == b.spent);
    if (completed) assert(events[completed-1].error == error);
    for (size_t i = 0; i < completed; i++) {
        bc5_result x = events[i], y = expected[i];
        assert(x.value == y.value && x.fuel_used == y.fuel_used && x.generation == y.generation);
        assert(x.outcome == y.outcome && x.error == y.error && x.offset == y.offset);
        assert(!strcmp(x.reason, y.reason));
    }
    for (size_t i = completed; i < 6; i++) {
        assert(!memcmp(&events[i], &expected[i], sizeof events[i]));
        assert(events[i].value == UINT64_C(0xa5a5a5a5a5a5a5a5));
    }
}

static int cmp(const void *a, const void *b) {
    const double x = *(const double *)a, y = *(const double *)b;
    return (x > y) - (x < y);
}

static void measure(size_t count, int mixed) {
    for (size_t i = 0; i < count; i++) target[i] = mixed && i % 2;
    double times[2][SAMPLES];
    size_t repeats = 10000 / count;
    for (int pair = -4; pair < SAMPLES; pair++) {
        for (int k = 0; k < 2; k++) {
            int mode = (pair + 4 + k) % 2;
            uint64_t start = now();
            for (size_t j = 0; j < repeats; j++) {
                Run r = run(count, mode, count * 5, UINT64_MAX);
                assert(!r.status && r.completed == count && r.spent == count * 5);
                assert(r.calls == (mode && !mixed ? 1 : count));
            }
            double ns = (double)(now() - start) / repeats;
            if (pair >= 0) times[mode][pair] = ns;
            for (size_t i = 0; i < count; i++) {
                assert(events[i].outcome == BC5_RETURN && events[i].fuel_used == 5);
                assert(events[i].value == i + (target[i] ? 13 : 7));
                assert(events[i].generation == target[i] + 1);
            }
        }
    }
    printf("%s %zu", mixed ? "alternating" : "single", count);
    for (int mode = 0; mode < 2; mode++) {
        qsort(times[mode], SAMPLES, sizeof(double), cmp);
        printf(" %.1f %.1f", times[mode][19], times[mode][37]);
    }
    puts("");
}

int main(void) {
    assert(!bc_get_api_v5(5, sizeof api, &api));
    assert(!bc5_query_extension(BC5_EXT_ANALYSIS, 2, sizeof analysis, &analysis));
    assert(!bc5_query_extension(BC5_EXT_EXECUTION, 4, sizeof exec, &exec));
    for (unsigned i = 0; i < 2; i++) {
        uint64_t start = now();
        prepare(i);
        printf("prepare %u %" PRIu64 " ns\n", i, now() - start);
    }
    for (size_t i = 0; i < N; i++) {
        input[i][0] = 10 + i;
        input[i][1] = -3;
        rows[i] = (bc5_row){(const uint8_t *)input[i], 16};
    }
    puts("plans rows sequential_p50_ns sequential_p95_ns grouped_p50_ns grouped_p95_ns");
    for (int mixed = 0; mixed < 2; mixed++) {
        measure(1, mixed);
        measure(100, mixed);
        measure(N, mixed);
    }
    memset(target, 0, sizeof target);
    parity(30, UINT64_MAX, BC5_OK, 6, 0, 1);
    parity(29, UINT64_MAX, BC5_OK, 5, 0, 5);
    parity(30, 0, BC5_DEADLINE, 0, 0, 1);
    dependent[2] = 1;
    parity(30, UINT64_MAX, BC5_OK, 6, 0, 3);
    dependent[2] = 0;
    rows[2].size = 15;
    parity(30, UINT64_MAX, BC5_ARGUMENT, 2, 0, 2);
    rows[2].size = 16;
    input[2][0] = INT32_MIN;
    parity(30, UINT64_MAX, BC5_OK, 3, 6, 2);
    input[2][0] = 12;
    target[2] = target[3] = 1;
    assert(!api.revoke(images[1], 2));
    parity(30, UINT64_MAX, BC5_REVOKED, 2, 0, 2);
    for (unsigned i = 0; i < 2; i++) {
        api.drop_plan(plans[i]);
        api.drop_image(images[i]);
    }
    struct rusage usage;
    assert(!getrusage(RUSAGE_SELF, &usage));
    printf("PASS parity, peak RSS %ld KiB\n", usage.ru_maxrss);
}
