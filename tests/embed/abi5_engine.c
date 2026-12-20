#include "brownie_engine_v1.h"
#include <assert.h>
#include <limits.h>
#include <stdio.h>
#include <string.h>

enum { SOURCE = 1, SIG = 101, INPUT = 131, OUT = 151, SIZE = OUT + BC5_E_SIZE };
static uint8_t buf[SIZE];
static const uint8_t movement[] = {
    BC5_I32, 2, 6, 'm','o','v','e','_','x', BC5_I32, 1,'x', BC5_I32, 2,'d','x'
};
static const char add[] = "rule move_x(x: i32, dx: i32): i32 {\n    return x + dx\n}\n";
static const char sub[] = "rule move_x(x: i32, dx: i32): i32 { return x - dx }";
static const char fail[] = "rule move_x(x: i32, dx: i32): i32 { fail Blocked }";

static uint32_t word(size_t offset) {
    uint32_t n;
    memcpy(&n, buf + OUT + offset, sizeof n);
    return n;
}
static uint64_t cell(size_t offset) {
    uint64_t n;
    memcpy(&n, buf + OUT + offset, sizeof n);
    return n;
}
static uint32_t prepare(uint32_t previous, const char *src, uint32_t fuel) {
    assert(strlen(src) < SIG - SOURCE);
    memcpy(buf + SOURCE, src, strlen(src));
    return bc5_engine_prepare(previous, buf, SIZE, SOURCE, strlen(src), SIG,
                              sizeof movement, fuel, 1000, 16, OUT);
}
static uint32_t tick(uint32_t h, int32_t x, int32_t dx) {
    int64_t cells[2] = {x, dx};
    memcpy(buf + INPUT, cells, sizeof cells);
    return bc5_engine_execute(h, buf, SIZE, INPUT, sizeof cells, OUT);
}

int main(void) {
    assert(bc5_engine_version() == 1);
    uint32_t required = BC5_ENGINE_PROVEN | BC5_ENGINE_REPLACE | BC5_ENGINE_BYTES;
    assert((bc5_engine_features() & required) == required);
    memcpy(buf + SIG, movement, sizeof movement);
    assert(bc5_engine_prepare(0, buf, SIZE, UINT32_MAX, 2, SIG, 16, 5, 1000, 16, OUT) == BC5_ARGUMENT);
    assert(bc5_engine_prepare(0, buf, SIZE, SOURCE, 1, SIG, UINT32_MAX, 5, 1000, 16, OUT) == BC5_ARGUMENT);
    assert(bc5_engine_prepare(0, buf, SIZE-1, SOURCE, 1, SIG, 16, 5, 1000, 16, OUT) == BC5_ARGUMENT);
    assert(prepare(0, add, 5) == BC5_OK);
    uint32_t h = word(BC5_E_HANDLE);
    assert(h && tick(h, 10, -3) == BC5_OK && word(BC5_E_HANDLE) == h);
    assert(word(BC5_E_OUTCOME) == BC5_RETURN && cell(BC5_E_VALUE) == 7 && cell(BC5_E_FUEL) == 5);
    assert(tick(h, INT32_MAX, 1) == BC5_OK && word(BC5_E_OUTCOME) == BC5_TRAP);
    assert(word(BC5_E_ERROR) == 6 && word(BC5_E_OFFSET) == 49 && cell(BC5_E_FUEL) == 4);
    memset(buf + OUT, 0xab, BC5_E_SIZE);
    assert(bc5_engine_execute(h, buf, SIZE, INPUT, 15, OUT) == BC5_ARGUMENT);
    assert(bc5_engine_execute(h, buf, SIZE, INPUT, 17, OUT) == BC5_DENIED);
    assert(bc5_engine_execute(h, buf, SIZE, UINT32_MAX, 16, OUT) == BC5_ARGUMENT);
    assert(bc5_engine_execute(h, buf, SIZE, INPUT, 16, UINT32_MAX) == BC5_ARGUMENT);
    assert(bc5_engine_execute(h, buf, SIZE-1, INPUT, 16, OUT) == BC5_ARGUMENT);
    assert(bc5_engine_execute(h, NULL, SIZE, INPUT, 16, OUT) == BC5_ARGUMENT);
    for (size_t i = OUT; i < SIZE; ++i) assert(buf[i] == 0xab);

    assert(prepare(h, "rule move_x(", 5) == BC5_COMPILE);
    assert(!word(BC5_E_HANDLE) && word(BC5_E_ERROR) && word(BC5_E_OFFSET));
    assert(prepare(h, sub, 4) == BC5_DENIED);
    for (size_t i = 0; i < sizeof movement; ++i) {
        buf[SIG+i] ^= 1;
        assert(prepare(h, sub, 5) == BC5_ARGUMENT);
        buf[SIG+i] ^= 1;
    }
    assert(tick(h, 10, -3) == BC5_OK && cell(BC5_E_VALUE) == 7);
    assert(prepare(h, sub, 5) == BC5_OK);
    uint32_t next = word(BC5_E_HANDLE);
    assert(next != h && tick(h, 10, -3) == BC5_DENIED);
    assert(prepare(h, add, 5) == BC5_DENIED && bc5_engine_release(h) == BC5_DENIED);
    assert(tick(next, 10, -3) == BC5_OK && cell(BC5_E_VALUE) == 13);
    assert(prepare(next, fail, 5) == BC5_OK);
    h = word(BC5_E_HANDLE);
    assert(tick(h, 1, 2) == BC5_OK && word(BC5_E_OUTCOME) == BC5_FAIL);
    assert(!strcmp((char *)buf + OUT + BC5_E_REASON, "Blocked"));
    assert(bc5_engine_release(h) == BC5_OK && bc5_engine_release(h) == BC5_DENIED);
    assert(bc5_engine_release(0) == BC5_DENIED);

    const char bytes[] = "rule n(b: bytes): index { return b.len }";
    const uint8_t sig[] = {BC5_INDEX,1,1,'n',BC5_BYTES,1,'b'};
    memcpy(buf + SIG, sig, sizeof sig);
    memcpy(buf + SOURCE, bytes, sizeof bytes - 1);
    assert(!bc5_engine_prepare(0, buf, SIZE, SOURCE, sizeof bytes - 1, SIG, sizeof sig,
                               100, 1000, 64, OUT));
    next = word(BC5_E_HANDLE);
    assert(next != h && bc5_engine_execute(h, buf, SIZE, INPUT, 3, OUT) == BC5_DENIED);
    assert(!bc5_engine_execute(next, buf, SIZE, SIZE, 0, OUT) && cell(BC5_E_VALUE) == 0);
    assert(!bc5_engine_execute(next, buf, SIZE, OUT, 3, OUT) && cell(BC5_E_VALUE) == 3);
    assert(!bc5_engine_release(next));

    memcpy(buf + SIG, movement, sizeof movement);
    uint32_t handles[BC5_ENGINE_SLOTS];
    for (unsigned i = 0; i < BC5_ENGINE_SLOTS; ++i) {
        assert(!prepare(0, add, 5));
        handles[i] = word(BC5_E_HANDLE);
    }
    assert(prepare(0, add, 5) == BC5_LIMIT);
    assert(!prepare(handles[0], sub, 5));
    handles[0] = word(BC5_E_HANDLE);
    for (unsigned i = 0; i < BC5_ENGINE_SLOTS; ++i) assert(!bc5_engine_release(handles[i]));
    puts("PASS engine signatures, approval, events, bounds, stale handles and full registry");
}
