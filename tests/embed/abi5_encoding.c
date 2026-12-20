#include "brownie_v5.h"
#include <assert.h>
#include <inttypes.h>
#include <stdio.h>
#include <string.h>

/* Observe logical instruction identities through proof and dispatch, without
   exposing a compiler struct or relying on the host's private register IDs. */
static bc5_api api;
static bc5_analysis_v2 analysis;
static bc5_cost_node nodes[BC5_INSTRUCTION_MAX];

static void check(const char *source, unsigned instructions, unsigned functions,
                  unsigned calls, uint64_t input, int64_t expected,
                  uint64_t bound, uint64_t debit, uint64_t offset) {
    bc5_image *image;
    bc5_descriptor d;
    bc5_result event;
    assert(!api.compile((const uint8_t *)source, strlen(source), &image, &d, &event));
    assert(d.instructions == instructions);
    assert(d.functions == functions);
    bc5_explanation report;
    assert(!analysis.explain(image, d.count * 8, &report, nodes, BC5_INSTRUCTION_MAX));
    unsigned found = 0;
    for (size_t i = 0; i < report.node_count; ++i) {
        if (nodes[i].kind == BC5_CALL) {
            assert(nodes[i].count == 1 && nodes[i].cost >= 8);
            ++found;
        }
    }
    assert(found == calls);
    uint64_t upper = report.proof.fuel_upper;
    assert(upper == bound);
    bc5_approval grant = {.generation = 1, .limits = {upper, 1000, d.count * 8}};
    memcpy(grant.digest, d.digest, sizeof grant.digest);
    bc5_plan *plan;
    assert(!analysis.approve_proven(image, &grant, &plan));
    const uint8_t *row = (const uint8_t *)&input;
    assert(!api.execute(plan, &grant.limits, row, d.count * 8, &event));
    assert(event.outcome == BC5_RETURN && event.value == (uint64_t)expected);
    assert(event.fuel_used == debit && event.fuel_used <= upper);
    uint64_t used = event.fuel_used;
    api.drop_plan(plan);
    assert(!api.approve(image, &grant, &plan));
    api.drop_image(image);
    grant.limits.fuel = used - 1;
    assert(!api.execute(plan, &grant.limits, row, d.count * 8, &event));
    assert(event.outcome == BC5_TRAP && event.error == 8);
    assert(event.offset == offset);
    assert(event.offset < strlen(source) && !strncmp(source + event.offset, "return", 6));
    assert(event.fuel_used == used - 1);
    printf("%s %u %u %" PRId64 " %" PRIu64 " %" PRIu64 " %" PRIu64 " %" PRIu64 "\n",
           d.rule, d.instructions, d.functions, expected, upper, used, event.fuel_used, event.offset);
    api.drop_plan(plan);
}

int main(void) {
    assert(!bc_get_api_v5(5, sizeof api, &api));
    assert(!bc5_query_extension(BC5_EXT_ANALYSIS, 2, sizeof analysis, &analysis));
    char source[BC5_SOURCE_MAX];
    size_t pos = sprintf(source, "rule exact(): i32 {\nvar x := 0\n");
    for (unsigned i = 0; i < 1364; ++i) pos += sprintf(source + pos, "x += 1\n");
    strcpy(source + pos, "return -x\n}");
    /* Bounds, debits and final return offsets captured with SDK 3.25.0. */
    check(source, 4096, 1, 0, 0, -1364, 4097, 4097, 9579);
    strcpy(source + pos, "return -(-x)\n}");
    bc5_image *image;
    bc5_descriptor d;
    bc5_result error;
    assert(api.compile((const uint8_t *)source, strlen(source), &image, &d, &error) == BC5_COMPILE);
    assert(error.error == 4);

    pos = sprintf(source, "fn f0(x: i32): i32 { return x + 1 }\n");
    for (unsigned i = 1; i < 127; ++i)
        pos += sprintf(source + pos, "fn f%u(x: i32): i32 { return f%u(x) + 1 }\n", i, i-1);
    strcpy(source + pos, "rule chain(x: i32): i32 { return f126(x) }");
    check(source, 764, 128, 127, 9, 136, 1527, 1527, 5388);

    pos = sprintf(source, "fn bump(a: edit[i32]): i32 { a[0] = a[0] + 1\nreturn a[0] }\n"
                          "rule array(x: i32): i32 { var v: [1024]i32 = [");
    for (unsigned i = 0; i < 1023; ++i) pos += sprintf(source + pos, "0,");
    strcpy(source + pos, "x]\nif x < 5 { return bump(edit v[1023..1024]) }\nreturn v[1023] }");
    check(source, 3093, 2, 1, 4, 5, 3097, 3097, 2165);
    check(source, 3093, 2, 1, 9, 9, 3097, 3080, 2199);
}
