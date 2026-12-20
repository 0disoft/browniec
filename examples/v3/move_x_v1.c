#define _POSIX_C_SOURCE 200809L
#include "move_x_v1.h"
#include <inttypes.h>
#include <stdio.h>
#include <time.h>

static uint64_t now_ns(void) {
    struct timespec t;
    if (clock_gettime(CLOCK_MONOTONIC, &t)) return 0;
    return (uint64_t)t.tv_sec * 1000000000 + t.tv_nsec;
}

static int example(const bc5_api *api, const move_rule *rule, int32_t x, int32_t dx) {
    bc5_result event;
    uint32_t status = move_tick(api, rule, &x, dx, &event);
    if (status) {
        fprintf(stderr, "move_x host status %u\n", status);
        return 1;
    }
    printf("{\"outcome\":\"%s\",\"x\":%" PRId32 ",\"error\":%u,\"offset\":%" PRIu64
           ",\"fuel_used\":%" PRIu64 ",\"generation\":%" PRIu64 "}\n",
           event.outcome == BC5_RETURN ? "return" : event.outcome == BC5_FAIL ? "fail" : "trap",
           x, event.error, event.offset, event.fuel_used, event.generation);
    return 0;
}

static int benchmark(const bc5_api *api, const move_rule *rule, uint64_t prepared) {
    const unsigned ticks = 100000;
    int32_t x = 10;
    uint64_t start = now_ns();
    for (unsigned i = 0; i < ticks; ++i) {
        bc5_result event;
        uint32_t status = move_tick(api, rule, &x, i % 2 ? 3 : -3, &event);
        if (status || event.outcome != BC5_RETURN || x != (i % 2 ? 10 : 7)) {
            fprintf(stderr, "move_x tick %u failed, host status %u\n", i, status);
            return 1;
        }
    }
    uint64_t end = now_ns();
    if (!start || end <= start) return 1;
    printf("{\"prepare_ns\":%" PRIu64 ",\"ticks\":%u,\"execute_ns\":%" PRIu64
           ",\"final_x\":%" PRId32 "}\n", prepared, ticks, end - start, x);
    return 0;
}

int main(int argc, char **argv) {
    if (argc < 2 || argc > 3 || (argc == 3 && strcmp(argv[2], "--bench"))) {
        fprintf(stderr, "usage: move_x_v1 move_x_v1.brc [--bench]\n");
        return 2;
    }
    FILE *file = fopen(argv[1], "rb");
    if (!file) { perror(argv[1]); return 1; }
    uint8_t source[BC5_SOURCE_MAX + 1];
    size_t size = fread(source, 1, sizeof source, file);
    int failed = ferror(file);
    if (fclose(file) || failed || !size || size > BC5_SOURCE_MAX) {
        fprintf(stderr, "invalid or unreadable rule: %s\n", argv[1]);
        return 1;
    }
    bc5_api api;
    if (bc_get_api_v5(5, sizeof api, &api) || api.revision != 5 || api.size != sizeof api)
        return 1;
    move_rule rule = {0};
    bc5_result diag = {0};
    uint64_t start = now_ns();
    uint32_t status = move_prepare(&api, &rule, source, size, 5, &diag);
    uint64_t end = now_ns();
    if (status) {
        fprintf(stderr, "move_x prepare status %u, error %u at %" PRIu64 "\n",
                status, diag.error, diag.offset);
        return 1;
    }
    int rc = argc == 3 ? (!start || end <= start || benchmark(&api, &rule, end - start))
                       : (example(&api, &rule, 10, -3) || example(&api, &rule, INT32_MAX, 1));
    move_close(&api, &rule);
    return rc;
}
