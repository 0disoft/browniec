#include "move_x_v1.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
    bc5_api api;
    assert(bc_get_api_v5(5, sizeof api, &api) == BC5_OK);
    move_rule active = {0};
    bc5_result event = {0};
    const uint8_t add[] = "rule move_x(x: i32, dx: i32): i32 { return x + dx }";
    const uint8_t sub[] = "rule move_x(x: i32, dx: i32): i32 { return x - dx }";
    const uint8_t fail[] = "rule move_x(x: i32, dx: i32): i32 { fail Blocked }";
    const char *wrong[] = {
        "rule other(x: i32, dx: i32): i32 { return x }",
        "rule move_x(x: i32): i32 { return x }",
        "rule move_x(dx: i32, x: i32): i32 { return x }",
        "rule move_x(x: u32, dx: i32): i32 { return dx }",
        "rule move_x(x: i32, dx: u32): i32 { return x }",
        "rule move_x(x: i32, dx: i32): i64 { return i64(x) }"
    };
    int32_t x = 10;
    assert(move_prepare(&api, &active, add, sizeof add - 1, 5, &event) == BC5_OK);
    assert(move_tick(&api, &active, &x, -3, &event) == BC5_OK && x == 7);
    assert(move_prepare(&api, &active, sub, sizeof sub - 1, 4, &event) == BC5_DENIED);
    assert(move_prepare(&api, &active, sub, 4, 5, &event) == BC5_COMPILE);
    for (size_t i = 0; i < sizeof wrong / sizeof *wrong; ++i)
        assert(move_prepare(&api, &active, (const uint8_t *)wrong[i], strlen(wrong[i]),
                            5, &event) == BC5_ARGUMENT);
    assert(move_tick(&api, &active, &x, -3, &event) == BC5_OK && x == 4 && event.generation == 1);
    assert(move_prepare(&api, &active, sub, sizeof sub - 1, 5, &event) == BC5_OK);
    assert(move_tick(&api, &active, &x, -3, &event) == BC5_OK && x == 7 && event.generation == 2);
    assert(api.revoke(active.image, active.generation) == BC5_OK);
    assert(move_tick(&api, &active, &x, 10, &event) == BC5_REVOKED && x == 7);
    assert(move_prepare(&api, &active, fail, sizeof fail - 1, 5, &event) == BC5_OK);
    assert(move_tick(&api, &active, &x, 10, &event) == BC5_OK && x == 7);
    assert(event.generation == 3 && event.outcome == BC5_FAIL && !strcmp(event.reason, "Blocked"));
    move_close(&api, &active);
    assert(!active.plan && !active.image);
    assert(move_tick(&api, &active, &x, 10, &event) == BC5_ARGUMENT && x == 7);
    puts("PASS movement signature, retained approval, replacement, revocation, fail and close");
}
