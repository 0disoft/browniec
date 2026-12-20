#ifndef MOVE_X_V1_H
#define MOVE_X_V1_H

#include "brownie_v5.h"
#include <string.h>

/* Single-owner example. The host supplies a trusted rule and owns world state. */
typedef struct {
    bc5_image *image;
    bc5_plan *plan;
    bc5_limits limits;
    uint64_t generation;
} move_rule;

static void move_close(const bc5_api *api, move_rule *rule) {
    if (rule->plan) api->drop_plan(rule->plan);
    if (rule->image) api->drop_image(rule->image);
    *rule = (move_rule){0};
}

static uint32_t move_prepare(const bc5_api *api, move_rule *current,
                             const uint8_t *source, size_t size, uint64_t fuel,
                             bc5_result *diagnostic) {
    if (current->generation == UINT64_MAX) return BC5_LIMIT;
    move_rule next = {.limits = {fuel, 1000, 2 * BC5_CELL_BYTES},
                      .generation = current->generation + 1};
    bc5_descriptor d;
    uint32_t status = api->compile(source, size, &next.image, &d, diagnostic);
    if (status) return status;
    if (d.revision != 5 || d.size != sizeof d || d.cost_revision != 4 ||
        strcmp(d.rule, "move_x") || d.count != 2 || d.output != BC5_I32 ||
        strcmp(d.fields[0].name, "x") || d.fields[0].type != BC5_I32 ||
        strcmp(d.fields[1].name, "dx") || d.fields[1].type != BC5_I32) {
        api->drop_image(next.image);
        return BC5_ARGUMENT;
    }
    bc5_analysis_v2 analysis;
    status = bc5_query_extension(BC5_EXT_ANALYSIS, 2, sizeof analysis, &analysis);
    if (!status) {
        bc5_approval grant = {.limits = next.limits, .generation = next.generation};
        memcpy(grant.digest, d.digest, sizeof grant.digest);
        status = analysis.approve_proven(next.image, &grant, &next.plan);
    }
    if (status) {
        api->drop_image(next.image);
        return status;
    }
    move_close(api, current);
    *current = next;
    return BC5_OK;
}

static uint32_t move_tick(const bc5_api *api, const move_rule *rule, int32_t *x,
                          int32_t dx, bc5_result *event) {
    if (!rule->plan) return BC5_ARGUMENT;
    /* ABI 5 on Linux AMD64 uses sign-extended little-endian cells. */
    const int64_t cells[2] = {*x, dx};
    uint32_t status = api->execute(rule->plan, &rule->limits, (const uint8_t *)cells,
                                   sizeof cells, event);
    if (status) return status;
    if (event->generation != rule->generation || event->fuel_used > rule->limits.fuel)
        return BC5_ARGUMENT;
    if (event->outcome == BC5_FAIL || event->outcome == BC5_TRAP) return BC5_OK;
    int64_t value;
    memcpy(&value, &event->value, sizeof value);
    if (event->outcome != BC5_RETURN || event->error || value < INT32_MIN || value > INT32_MAX)
        return BC5_ARGUMENT;
    *x = (int32_t)value;
    return BC5_OK;
}
#endif
