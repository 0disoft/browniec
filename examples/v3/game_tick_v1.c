/* Single-owner game host. All rules read the same starting snapshot. */
#include "brownie_engine_v1.h"
#include <inttypes.h>
#include <stdio.h>
#include <string.h>

enum { MOVE, HURT, COOL, N };
static const char *names[N] = {"move", "hurt", "cool"};
static const char *rules[N] = {
    "rule move(v: i32, d: i32): i32 { return v + d }",
    "rule hurt(v: i32, d: i32): i32 { return v - d }",
    "rule cool(v: i32, d: i32): i32 { return v - d }"
};
typedef struct { int32_t value[N]; } world;

static uint32_t read32(const uint8_t *p) {
    uint32_t v;
    memcpy(&v, p, sizeof v);
    return v;
}

static uint32_t prepare(unsigned i, uint32_t *handle) {
    uint8_t buf[256] = {0};
    uint8_t signature[] = {BC5_I32, 2, 4, 0,0,0,0, BC5_I32,1,'v', BC5_I32,1,'d'};
    memcpy(signature + 3, names[i], 4);
    memcpy(buf, rules[i], strlen(rules[i]));
    memcpy(buf + 96, signature, sizeof signature);
    uint32_t status = bc5_engine_prepare(0, buf, sizeof buf, 0, strlen(rules[i]),
                                         96, sizeof signature, 10, 1000, 16, 128);
    if (!status) *handle = read32(buf + 128 + BC5_E_HANDLE);
    return status;
}

static int tick(world *state, const uint32_t handles[N], const int32_t delta[N], uint64_t fuel) {
    enum { INPUT = N * BC5_T_REQUEST_SIZE, EVENTS = INPUT + N * 16,
           REPORT = EVENTS + N * BC5_E_SIZE };
    uint8_t arena[REPORT + BC5_T_REPORT_SIZE];
    for (unsigned i = 0; i < N; ++i) {
        uint32_t request[] = {handles[i], INPUT + i * 16, 16, 8};
        int64_t cells[] = {state->value[i], delta[i]};
        memcpy(arena + i * BC5_T_REQUEST_SIZE, request, sizeof request);
        memcpy(arena + request[1], cells, sizeof cells);
    }
    uint32_t status = bc5_engine_tick(arena, sizeof arena, 0, N, fuel, EVENTS, REPORT);
    if (status) {
        fprintf(stderr, "tick setup status %u\n", status);
        return -1;
    }
    const uint8_t *report = arena + REPORT;
    uint32_t outcome = read32(report + BC5_T_STATE);
    uint64_t spent;
    memcpy(&spent, report + BC5_T_SPENT, sizeof spent);
    if (outcome == BC5_T_COMMITTED) {
        world pending;
        for (unsigned i = 0; i < N; ++i) {
            const uint8_t *event = arena + EVENTS + i * BC5_E_SIZE;
            int64_t value;
            memcpy(&value, event + BC5_E_VALUE, sizeof value);
            if (read32(event + BC5_E_HANDLE) != handles[i] ||
                read32(event + BC5_E_OUTCOME) != BC5_RETURN ||
                value < INT32_MIN || value > INT32_MAX) return -1;
            pending.value[i] = (int32_t)value;
        }
        *state = pending;
        printf("committed");
    } else {
        unsigned i = read32(report + BC5_T_INDEX);
        const uint8_t *event = report + BC5_T_EVENT;
        if (i >= N) return -1;
        printf("stopped rule=%s ", names[i]);
        if (outcome == BC5_T_DEFERRED) printf("budget");
        else if (outcome == BC5_T_HOST)
            printf("host=%u unknown=%u", read32(report + BC5_T_STATUS), read32(report + BC5_T_UNKNOWN));
        else if (read32(event + BC5_E_OUTCOME) == BC5_FAIL)
            printf("fail=%s", (const char *)event + BC5_E_REASON);
        else printf("trap=%u", read32(event + BC5_E_ERROR));
    }
    printf(" spent=%" PRIu64 " x=%d hp=%d cooldown=%d\n", spent,
           state->value[MOVE], state->value[HURT], state->value[COOL]);
    return (int)outcome;
}

int main(int argc, char **argv) {
    if (bc5_engine_version() != 1 || !(bc5_engine_features() & BC5_ENGINE_TICK)) return 1;
    uint32_t handles[N] = {0};
    unsigned ready = 0;
    int rc = 1;
    while (ready < N) {
        uint32_t status = prepare(ready, &handles[ready]);
        if (status) {
            fprintf(stderr, "%s prepare status %u\n", names[ready], status);
            goto close;
        }
        ++ready;
    }
    world state = {{10, 100, 3}};
    const int32_t delta[N] = {-3, 20, 1}, overflow[N] = {-3, INT32_MIN, 1};
    if (argc == 2 && !strcmp(argv[1], "--session")) {
        /* One process per pinned SDK. Probe on a disposable world. */
        world probe = state;
        if (tick(&probe, handles, delta, 15) != BC5_T_COMMITTED ||
            probe.value[MOVE] != 7 || probe.value[HURT] != 80 ||
            probe.value[COOL] != 2 || fflush(stdout)) goto close;
        char line[16];
        while (fgets(line, sizeof line, stdin)) {
            if (strcmp(line, "tick\n") ||
                tick(&state, handles, delta, 15) != BC5_T_COMMITTED ||
                fflush(stdout)) goto close;
        }
        rc = ferror(stdin) != 0;
        goto close;
    }
    rc = tick(&state, handles, delta, 15) != BC5_T_COMMITTED ||
         tick(&state, handles, delta, 14) != BC5_T_DEFERRED ||
         tick(&state, handles, overflow, 15) != BC5_T_GUEST;
close:
    while (ready) if (bc5_engine_release(handles[--ready])) rc = 1;
    return rc;
}
