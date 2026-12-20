#include "brownie_engine_v1.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

enum { REQS = 1, INPUT = 51, EVENTS = 101, REPORT = EVENTS + 3 * BC5_E_SIZE,
       SIZE = REPORT + BC5_T_REPORT_SIZE, STOP = REPORT + BC5_T_EVENT };
static uint8_t arena[SIZE];

static uint32_t word(unsigned at) {
    uint32_t v;
    memcpy(&v, arena + at, sizeof v);
    return v;
}
static uint64_t cell(unsigned at) {
    uint64_t v;
    memcpy(&v, arena + at, sizeof v);
    return v;
}
static uint32_t prepare(const char *src) {
    const uint8_t sig[] = {BC5_I32, 2, 1, 'f', BC5_I32, 1, 'x', BC5_I32, 1, 'y'};
    memcpy(arena, src, strlen(src));
    memcpy(arena + 90, sig, sizeof sig);
    assert(!bc5_engine_prepare(0, arena, SIZE, 0, strlen(src), 90, sizeof sig,
                               100, 1000, 16, EVENTS));
    return word(EVENTS);
}
static void row(unsigned i, uint32_t handle, int32_t x, int32_t y, uint32_t cap) {
    uint32_t request[] = {handle, INPUT + 16*i, 16, cap};
    int64_t values[] = {x,y};
    memcpy(arena + REQS + i*BC5_T_REQUEST_SIZE, request, sizeof request);
    memcpy(arena + request[1], values, sizeof values);
}
static void check(uint64_t fuel, unsigned state, unsigned index, uint64_t spent,
                  unsigned status, unsigned unknown) {
    memset(arena + EVENTS, 0xa5, SIZE - EVENTS);
    assert(bc5_engine_tick(arena, SIZE, REQS, 3, fuel, EVENTS, REPORT) == BC5_OK);
    assert(word(REPORT + BC5_T_STATE) == state);
    assert(word(REPORT + BC5_T_INDEX) == index);
    assert(word(REPORT + BC5_T_STATUS) == status);
    assert(word(REPORT + BC5_T_UNKNOWN) == unknown);
    assert(cell(REPORT + BC5_T_SPENT) == spent);
    if (state != BC5_T_COMMITTED) {
        assert(word(STOP) == word(REQS + index * BC5_T_REQUEST_SIZE));
        for (unsigned i = EVENTS; i < REPORT; ++i) assert(arena[i] == 0xa5);
    }
}

int main(void) {
    assert(bc5_engine_features() & BC5_ENGINE_TICK);
    uint32_t add = prepare("rule f(x: i32, y: i32): i32 { return x + y }");
    uint32_t fail = prepare("rule f(x: i32, y: i32): i32 { fail Blocked }");
    uint32_t branch = prepare("rule f(x: i32, y: i32): i32 { if x < 0 { return x }\nreturn x + y }");
    row(0, add, 10, -3, 10);
    row(1, add, 1, 2, 5);
    row(2, add, 0, -2, 100);
    check(15, BC5_T_COMMITTED, 3, 15, 0, 0);
    assert(cell(EVENTS + BC5_E_VALUE) == 7);
    assert(cell(EVENTS + BC5_E_SIZE + BC5_E_VALUE) == 3);
    assert(cell(EVENTS + 2*BC5_E_SIZE + BC5_E_VALUE) == UINT64_MAX-1);
    check(14, BC5_T_DEFERRED, 2, 10, 0, 0);
    check(0, BC5_T_DEFERRED, 0, 0, 0, 0);
    row(1, add, 1, 2, 4);
    check(UINT64_MAX, BC5_T_DEFERRED, 1, 5, 0, 0);
    row(1, add, INT32_MAX, 1, 5);
    check(15, BC5_T_GUEST, 1, 9, 0, 0);
    assert(word(STOP + BC5_E_OUTCOME) == BC5_TRAP && word(STOP + BC5_E_ERROR) == 6);
    assert(cell(STOP + BC5_E_FUEL) == 4);
    row(1, fail, 1, 2, 5);
    check(15, BC5_T_GUEST, 1, 9, 0, 0);
    assert(word(STOP + BC5_E_OUTCOME) == BC5_FAIL);
    assert(!strcmp((char *)arena + STOP + BC5_E_REASON, "Blocked"));
    assert(!bc5_engine_release(fail));
    check(15, BC5_T_HOST, 1, 5, BC5_DENIED, 0);
    row(1, add, 1, 2, 5);
    uint32_t bad = UINT32_MAX;
    memcpy(arena + REQS + BC5_T_REQUEST_SIZE + BC5_T_INPUT, &bad, 4);
    check(15, BC5_T_HOST, 1, 5, BC5_ARGUMENT, 0);
    row(1, add, 1, 2, 5);
    arena[INPUT + 16 + 7] = 1; /* noncanonical i32, no VM event */
    check(15, BC5_T_HOST, 1, 5, BC5_ARGUMENT, 1);
    row(1, branch, -1, 2, 100);
    /* The faster branch spends seven of its eight proven units. */
    check(17, BC5_T_COMMITTED, 3, 17, 0, 0);
    assert(cell(EVENTS + BC5_E_SIZE + BC5_E_FUEL) == 7);
    memset(arena + EVENTS, 0xa5, SIZE - EVENTS);
    assert(bc5_engine_tick(arena, SIZE, REQS, 0, 9, EVENTS, REPORT) == BC5_ARGUMENT);
    assert(bc5_engine_tick(arena, SIZE, REQS, BC5_BATCH_MAX+1, 9, EVENTS, REPORT) == BC5_LIMIT);
    assert(bc5_engine_tick(arena, SIZE, UINT32_MAX, 3, 9, EVENTS, REPORT) == BC5_ARGUMENT);
    assert(bc5_engine_tick(arena, SIZE, REQS, 3, 9, EVENTS, REPORT-1) == BC5_ARGUMENT);
    assert(bc5_engine_tick(arena, SIZE-1, REQS, 3, 9, EVENTS, REPORT) == BC5_ARGUMENT);
    for (unsigned i = EVENTS; i < SIZE; ++i) assert(arena[i] == 0xa5);
    assert(!bc5_engine_release(branch));
    assert(!bc5_engine_release(add));
    puts("PASS atomic ticks, actual Fuel, deferred caps, guest and host stops");
}
