#include "brownie_engine_v1.h"
#include "../../tools/abi5/cell_codec.h"
#include <assert.h>
#include <stdio.h>

static const uint64_t patterns[] = {
    0, UINT64_MAX, UINT64_C(1)<<31, UINT32_MAX, UINT64_C(1)<<32,
    (UINT64_C(1)<<53)+1, INT64_MAX, UINT64_C(1)<<63,
    UINT64_C(0x89abcdef01234567)
};

static uint32_t word(const uint8_t *p) {
    uint32_t n;
    memcpy(&n, p, sizeof n);
    return n;
}

static void check_cells(uint8_t type, const char *name, int dump) {
    uint8_t arena[256];
    const uint8_t sig[] = {type, 1, 2, 'i','d', type, 1, 'x'};
    int length = snprintf((char *)arena, 96, "rule id(x: %s): %s { return x + 0 }", name, name);
    assert(length > 0 && length < 96);
    memcpy(arena+96, sig, sizeof sig);
    uint8_t *out = arena+129;
    assert(!bc5_engine_prepare(0, arena, sizeof arena, 0, length, 96, sizeof sig, 5, 1000, 8, 129));
    uint32_t handle = word(out);
    for (size_t i = 0; i < sizeof patterns/sizeof *patterns; ++i) {
        uint64_t bits = patterns[i];
        uint32_t lo = (uint32_t)bits, hi = (uint32_t)(bits >> 32);
        int64_t cell = bc5_cell_from_words(lo, hi);
        assert(bc5_cell_low(cell) == lo && bc5_cell_high(cell) == hi);
        assert(bc5_join_words(lo, hi) == bits);
        memcpy(arena+113, &bits, 8);
        assert(!bc5_engine_execute(handle, arena, sizeof arena, 113, 8, 129));
        assert(word(out) == handle && word(out+BC5_E_OUTCOME) == BC5_RETURN);
        assert(!word(out+BC5_E_ERROR) && !word(out+BC5_E_OFFSET));
        assert(word(out+BC5_E_VALUE) == lo && word(out+BC5_E_VALUE+4) == hi);
        assert(word(out+BC5_E_FUEL) == 5 && !word(out+BC5_E_FUEL+4));
        if (dump) assert(fwrite(out, 1, BC5_E_SIZE, stdout) == BC5_E_SIZE);
    }
    assert(!bc5_engine_release(handle));
}

static void check_events(void) {
    bc5_api api;
    assert(!bc_get_api_v5(5, sizeof api, &api));
    static uint8_t src[BC5_SOURCE_MAX];
    memset(src, ' ', sizeof src);
    bc5_image *image;
    bc5_descriptor d;
    bc5_result e;
    assert(api.compile(src, sizeof src, &image, &d, &e) == BC5_COMPILE);
    assert(e.error == 2 && e.offset == BC5_SOURCE_MAX);
    const char rule[] = "rule f(x: i64): i64 { if x < 0 { fail Negative }\nreturn x + 1 }";
    memcpy(src, rule, sizeof rule-1);
    assert(!api.compile(src, sizeof rule-1, &image, &d, &e));
    bc5_approval grant = {.generation = UINT64_MAX, .limits = {100, 1000, 8}};
    memcpy(grant.digest, d.digest, sizeof d.digest);
    bc5_plan *plan;
    assert(!api.approve(image, &grant, &plan));
    api.drop_image(image);
    int64_t x = -1;
    assert(!api.execute(plan, &grant.limits, (const uint8_t *)&x, 8, &e));
    assert(e.outcome == BC5_FAIL && e.error == 40 && e.fuel_used == 6);
    assert(e.offset == (size_t)(strstr(rule, "Negative")-rule) && !strcmp(e.reason, "Negative"));
    x = INT64_MAX;
    assert(!api.execute(plan, &grant.limits, (const uint8_t *)&x, 8, &e));
    assert(e.outcome == BC5_TRAP && e.error == 6 && e.fuel_used == 7);
    assert(e.offset == (size_t)(strchr(rule, '+')-rule) && e.generation == UINT64_MAX);
    api.drop_plan(plan);
}

int main(int argc, char **argv) {
    int dump = argc == 2 && !strcmp(argv[1], "--dump");
    check_cells(BC5_I64, "i64", dump);
    check_cells(BC5_U64, "u64", dump);
    check_cells(BC5_INDEX, "index", dump);
    check_events();
    if (!dump) puts("PASS fixed-width cell words, 27 engine returns, diagnostics, fail and trap");
}
