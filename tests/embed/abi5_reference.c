#define _GNU_SOURCE
#include "brownie_engine_v1.h"
#include <assert.h>
#include <inttypes.h>
#include <stdio.h>
#include <string.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>

static bc5_api api;
static bc5_plan *plan;
static bc5_approval grant;
static uint8_t packet[1024];
static int missing, nested, expire, high_clock;

int clock_gettime(clockid_t id, struct timespec *out) {
    if (id != CLOCK_BOOTTIME) return (int)syscall(SYS_clock_gettime, id, out);
    if (missing) return -1;
    if (high_clock) {
        // The one-second deadline crosses bit 63 while the clock stays below it.
        *out = (struct timespec){.tv_sec = INT64_MAX / 10000000};
        return 0;
    }
    if (nested == 1) {
        nested = 2;
        bc5_result ignored = {.value = 999};
        assert(api.execute(plan, &grant.limits, packet, 8, &ignored) == BC5_DENIED);
        assert(ignored.value == 999);
    }
    if (expire) {
        *out = (struct timespec){.tv_sec = expire++ == 1 ? 100 : 102};
        return 0;
    }
    return (int)syscall(SYS_clock_gettime, id, out);
}

static void reference_checks(bc5_image *image) {
    bc5_analysis_v1 analysis;
    bc5_execution_v4 execution;
    const uint64_t supported = BC5_FEATURE(BC5_EXT_ANALYSIS) | BC5_FEATURE(BC5_EXT_EXECUTION)
                             | BC5_FEATURE(BC5_EXT_INPUT) | BC5_FEATURE(BC5_EXT_LAYOUTS)
                             | BC5_FEATURE(BC5_EXT_ENGINE_TICK);
    assert(!bc5_query_extension(BC5_EXT_ANALYSIS, 1, sizeof analysis, &analysis));
    assert(analysis.header.features == supported);
    assert(!bc5_query_extension(BC5_EXT_EXECUTION, 4, sizeof execution, &execution));
    for (unsigned id = BC5_EXT_PIPELINE; id <= BC5_EXT_SHADOW; ++id) {
        uint8_t storage[512] = {0};
        assert(bc5_query_extension(id, 1, sizeof storage, storage) == BC5_ARGUMENT);
        for (size_t j = 0; j < sizeof storage; ++j) assert(!storage[j]);
    }
    bc5_result event = {.value = 999};
    for (unsigned mode = 16; mode <= 32; mode *= 2)
        assert(bc5_execute_mode(mode, plan, &grant.limits, packet, 8, &event) == BC5_ARGUMENT);
    missing = 1;
    assert(!bc5_engine_features());
    assert(!bc5_query_extension(BC5_EXT_ANALYSIS, 1, sizeof analysis, &analysis));
    assert(analysis.header.features == (supported & ~(BC5_FEATURE(BC5_EXT_EXECUTION) | BC5_FEATURE(BC5_EXT_ENGINE_TICK))));
    assert(bc5_query_extension(BC5_EXT_EXECUTION, 4, sizeof execution, &execution) == BC5_DENIED);
    bc5_engine_tick_v1 tick;
    assert(bc5_query_extension(BC5_EXT_ENGINE_TICK, 1, sizeof tick, &tick) == BC5_DENIED);
    bc5_plan *denied = NULL;
    assert(api.approve(image, &grant, &denied) == BC5_DENIED && !denied);
    assert(api.execute(plan, &grant.limits, packet, 8, &event) == BC5_DEADLINE);
    missing = 0;
    expire = 1;
    assert(api.execute(plan, &grant.limits, packet, 8, &event) == BC5_DEADLINE);
    assert(event.value == 999);
    expire = 0;
    nested = 1;
    assert(!api.execute(plan, &grant.limits, packet, 8, &event));
    assert(nested == 2 && event.outcome == BC5_RETURN);
}

int main(int argc, char **argv) {
    assert(argc == 2);
    int reference = !strcmp(argv[1], "scalar-reference");
    assert(reference || !strcmp(argv[1], "native"));
    assert(!bc_get_api_v5(5, sizeof api, &api));
    const char *rules[] = {
        "layout P { id: u16le\nv: i32le\nf: u16be }\n"
        "rule s(x: bytes): i64 { return sum(i64, records[P](x).v) }",
        "layout P { v: i16be }\nrule s(x: bytes): index { return find(records[P](x).v, -1) }",
        "rule s(x: bytes): i64 { return sum(i64, x) }",
        "rule s(x: bytes): index { return count(x, 255) }",
        "rule s(x: bytes): bool { return equal(x[0..32],x[32..64]) }",
        "rule s(x: bytes): u8 { if x.len == 0 { fail Empty }\nreturn min(x) }"
    };
    for (size_t i = 0; i < sizeof packet; ++i) packet[i] = (uint8_t)(i * 73 + 5);
    packet[0] = packet[1] = 255;
    for (size_t i = 0; i < sizeof rules/sizeof *rules; ++i) {
        bc5_image *image;
        bc5_descriptor d;
        bc5_result diag;
        assert(!api.compile((const uint8_t *)rules[i], strlen(rules[i]), &image, &d, &diag));
        grant = (bc5_approval){.generation = 9, .limits = {10000, 1000, sizeof packet}};
        memcpy(grant.digest, d.digest, sizeof grant.digest);
        assert(!api.approve(image, &grant, &plan));
        bc5_proof proof;
        assert(!bc5_analyze(image, sizeof packet, &proof));
        assert(reference ? proof.max_lane_bytes == 1 : proof.max_lane_bytes >= 16);
        if (!i) {
            high_clock = 1;
            assert(!api.execute(plan, &grant.limits, packet, 8, &diag));
            assert(diag.outcome == BC5_RETURN);
            high_clock = 0;
            if (reference) reference_checks(image);
        }
        for (size_t n = 0; n <= sizeof packet; ++n) {
            bc5_result e;
            uint32_t status = api.execute(plan, &grant.limits, packet, n, &e);
            assert(!status);
            if (!i) assert(n % 8 ? e.outcome == BC5_TRAP && e.error == 14 : e.outcome == BC5_RETURN);
            printf("%zu %zu %u %u %u %" PRIu64 " %" PRIu64 " %" PRIu64 " %" PRIu64 " %s\n",
                   i, n, status, e.outcome, e.error, e.value, e.offset, e.fuel_used, e.generation, e.reason);
        }
        assert(!api.revoke(image, 9));
        assert(api.execute(plan, &grant.limits, packet, 8, &diag) == BC5_REVOKED);
        api.drop_plan(plan);
        api.drop_image(image);
    }
}
