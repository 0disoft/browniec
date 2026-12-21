#include "brownie_engine_v1.h"

/* Registry ownership is one plan reference per occupied slot. A call pins
   its own reference before leaving the lock. No VM work runs under it. */
typedef struct {
    bc5_plan *plan;
    uint32_t generation;
} engine_slot;
static engine_slot engine_slots[BC5_ENGINE_SLOTS];
_Static_assert(BC5_ENGINE_SLOTS == 256, "eight slot bits");

uint32_t bc5_engine_version(void) { return BC5_ENGINE_VERSION; }
uint32_t bc5_engine_features(void) {
    if (!bc5_has_clock()) return 0;
    return BC5_ENGINE_PROVEN | BC5_ENGINE_REPLACE | BC5_ENGINE_BYTES | BC5_ENGINE_TICK |
           BC5_ENGINE_TICK_WORKSPACE;
}

static int engine_span(uint32_t size, uint32_t offset, uint32_t length) {
    return offset <= size && length <= size - offset;
}

static int engine_signature(const bc5_descriptor *d, const uint8_t *data, uint32_t size) {
    if (size < 2 || data[0] != d->output || data[1] != d->count) return 0;
    size_t pos = 2;
    for (size_t i = 0; i <= d->count; ++i) {
        if (i && (pos >= size || data[pos++] != d->fields[i-1].type)) return 0;
        const char *name = i ? d->fields[i-1].name : d->rule;
        size_t n = strlen(name);
        if (pos >= size || data[pos++] != n || n > size - pos || memcmp(data + pos, name, n))
            return 0;
        pos += n;
    }
    return pos == size;
}

/* Linux AMD64 is little-endian. Copy individual fields, never struct padding. */
static void engine_write(uint8_t *out, uint32_t handle, const bc5_result *event) {
    memset(out, 0, BC5_E_SIZE);
    memcpy(out + BC5_E_HANDLE, &handle, 4);
    if (!event) return;
    uint32_t offset = (uint32_t)event->offset; /* bounded by BC5_SOURCE_MAX */
    memcpy(out + BC5_E_ERROR, &event->error, 4);
    memcpy(out + BC5_E_OFFSET, &offset, 4);
    if (!handle) return;
    memcpy(out + BC5_E_OUTCOME, &event->outcome, 4);
    memcpy(out + BC5_E_VALUE, &event->value, 8);
    memcpy(out + BC5_E_FUEL, &event->fuel_used, 8);
    memcpy(out + BC5_E_REASON, event->reason, sizeof event->reason);
}

/* Caller owns registry access. Exhausted generations permanently retire a slot. */
static bc5_plan *engine_lookup(uint32_t handle) {
    engine_slot *s = &engine_slots[handle & 255u];
    return s->generation == (handle >> 8) ? s->plan : NULL;
}

uint32_t bc5_engine_prepare(uint32_t previous, uint8_t *arena, uint32_t size,
                            uint32_t source, uint32_t length, uint32_t signature,
                            uint32_t signature_length, uint32_t fuel, uint32_t deadline_ms,
                            uint32_t input_bytes, uint32_t output) {
    if (bc5_busy()) return BC5_DENIED;
    if (!arena || !engine_span(size, output, BC5_E_SIZE) ||
        !engine_span(size, source, length) || !engine_span(size, signature, signature_length))
        return BC5_ARGUMENT;
    bc5_image *image;
    bc5_descriptor d;
    bc5_result diagnostic;
    uint32_t status = compile(arena + source, length, &image, &d, &diagnostic);
    if (status) {
        if (status == BC5_COMPILE) engine_write(arena + output, 0, &diagnostic);
        return status;
    }
    if (!engine_signature(&d, arena + signature, signature_length)) {
        drop_image(image);
        return BC5_ARGUMENT;
    }

    /* Each image has exactly one approval. Registry generations belong to
       slots, independently of the approval generation on each fresh image. */
    bc5_approval grant = {.generation = 1, .limits = {fuel, deadline_ms, input_bytes}};
    memcpy(grant.digest, d.digest, sizeof grant.digest);
    bc5_plan *next;
    status = approve_proven(image, &grant, &next);
    drop_image(image);
    if (status) return status;

    engine_enter();
    size_t index = previous & 255u;
    if (!previous) {
        while (index < BC5_ENGINE_SLOTS && (engine_slots[index].plan ||
               engine_slots[index].generation == (UINT32_MAX >> 8))) ++index;
    }
    if (previous && !engine_lookup(previous)) status = BC5_DENIED;
    else if (index == BC5_ENGINE_SLOTS || engine_slots[index].generation == (UINT32_MAX >> 8))
        status = BC5_LIMIT;
    if (status) {
        engine_leave();
        drop_plan(next);
        return status;
    }
    engine_slot *slot = &engine_slots[index];
    bc5_plan *old = slot->plan;
    uint32_t generation = slot->generation + 1;
    slot->plan = next;
    slot->generation = generation;
    engine_write(arena + output, (generation << 8) | (uint32_t)index, NULL);
    engine_leave();
    drop_plan(old);
    return BC5_OK;
}

static bc5_plan *engine_acquire(uint32_t handle) {
    engine_enter();
    bc5_plan *plan = engine_lookup(handle);
    if (plan) atomic_fetch_add(&plan->refs, 1);
    engine_leave();
    return plan;
}

uint32_t bc5_engine_execute(uint32_t handle, uint8_t *arena, uint32_t size,
                            uint32_t input, uint32_t length, uint32_t output) {
    if (bc5_busy()) return BC5_DENIED;
    if (!arena || !engine_span(size, input, length) || !engine_span(size, output, BC5_E_SIZE))
        return BC5_ARGUMENT;
    bc5_plan *plan = engine_acquire(handle);
    if (!plan) return BC5_DENIED;
    bc5_result event;
    uint32_t status = bc5_execute_mode(0, plan, &plan->grant.limits, arena + input, length, &event);
    drop_plan(plan);
    if (!status) engine_write(arena + output, handle, &event);
    return status;
}

uint32_t bc5_engine_release(uint32_t handle) {
    if (bc5_busy()) return BC5_DENIED;
    engine_enter();
    bc5_plan *plan = engine_lookup(handle);
    if (plan) engine_slots[handle & 255u].plan = NULL;
    engine_leave();
    if (!plan) return BC5_DENIED;
    drop_plan(plan);
    return BC5_OK;
}

static uint32_t engine_u32(const uint8_t *data) {
    uint32_t value;
    memcpy(&value, data, sizeof value);
    return value;
}

static uint32_t tick_workspace_size(uint32_t count, size_t *bytes) {
    if (!bytes || !count) return BC5_ARGUMENT;
    if (count > BC5_BATCH_MAX) return BC5_LIMIT;
    *bytes = count * BC5_E_SIZE;
    return BC5_OK;
}

static uint32_t engine_tick_run(uint8_t *arena, uint32_t size, uint32_t requests,
                                uint32_t count, uint64_t fuel, uint32_t events,
                                uint32_t report, uint8_t *scratch, size_t capacity) {
    if (bc5_busy()) return BC5_DENIED;
    if (!arena) return BC5_ARGUMENT;
    size_t bytes;
    uint32_t check = tick_workspace_size(count, &bytes);
    if (check) return check;
    if (!engine_span(size, requests, count * BC5_T_REQUEST_SIZE) ||
        !engine_span(size, events, bytes) || !engine_span(size, report, BC5_T_REPORT_SIZE) ||
        (events < report + BC5_T_REPORT_SIZE && report < events + bytes))
        return BC5_ARGUMENT;

    uint8_t *staged = scratch;
    if (scratch) {
        if (capacity < bytes) return BC5_LIMIT;
        uintptr_t a = (uintptr_t)arena, b = (uintptr_t)scratch;
        if (capacity > UINTPTR_MAX - b || (a <= b ? b - a < size : a - b < capacity))
            return BC5_ARGUMENT;
    } else {
        staged = malloc(bytes);
        if (!staged) return BC5_LIMIT;
    }
    uint64_t spent = 0;
    uint32_t i = 0, state = BC5_T_COMMITTED, status = BC5_OK, unknown = 0, handle = 0;
    bc5_result event;
    for (; i < count; ++i) {
        const uint8_t *req = arena + requests + i * BC5_T_REQUEST_SIZE;
        handle = engine_u32(req + BC5_T_HANDLE);
        uint32_t input = engine_u32(req + BC5_T_INPUT);
        uint32_t length = engine_u32(req + BC5_T_LENGTH);
        uint32_t cap = engine_u32(req + BC5_T_CAP);
        if (!engine_span(size, input, length)) {
            status = BC5_ARGUMENT;
            state = BC5_T_HOST;
            break;
        }
        bc5_plan *plan = engine_acquire(handle);
        if (!plan) {
            status = BC5_DENIED;
            state = BC5_T_HOST;
            break;
        }
        bc5_limits limits = plan->grant.limits;
        if (limits.fuel > cap) limits.fuel = cap;
        if (limits.fuel > fuel - spent) limits.fuel = fuel - spent;
        if (limits.fuel < plan->minimum_fuel) {
            drop_plan(plan);
            state = BC5_T_DEFERRED;
            break;
        }
        status = bc5_execute_mode(0, plan, &limits, arena + input, length, &event);
        drop_plan(plan);
        if (status) {
            /* No event is available to account for work inside the host call. */
            state = BC5_T_HOST;
            unknown = 1;
            break;
        }
        spent += event.fuel_used;
        if (event.outcome != BC5_RETURN) {
            state = BC5_T_GUEST;
            break;
        }
        engine_write(staged + i * BC5_E_SIZE, handle, &event);
    }

    uint8_t *out = arena + report;
    memcpy(out + BC5_T_STATE, &state, 4);
    memcpy(out + BC5_T_INDEX, &i, 4);
    memcpy(out + BC5_T_STATUS, &status, 4);
    memcpy(out + BC5_T_UNKNOWN, &unknown, 4);
    memcpy(out + BC5_T_SPENT, &spent, 8);
    if (state == BC5_T_COMMITTED) {
        engine_write(out + BC5_T_EVENT, 0, NULL);
        memcpy(arena + events, staged, bytes);
    } else {
        engine_write(out + BC5_T_EVENT, handle, state == BC5_T_GUEST ? &event : NULL);
    }
    if (!scratch) free(staged);
    return BC5_OK;
}

static uint32_t engine_tick_into(uint8_t *arena, uint32_t size, uint32_t requests,
                                 uint32_t count, uint64_t fuel, uint32_t events,
                                 uint32_t report, uint8_t *scratch, size_t capacity) {
    if (!scratch) return BC5_ARGUMENT;
    return engine_tick_run(arena, size, requests, count, fuel, events, report, scratch, capacity);
}

uint32_t bc5_engine_tick(uint8_t *arena, uint32_t size, uint32_t requests,
                         uint32_t count, uint64_t fuel, uint32_t events, uint32_t report) {
    return engine_tick_run(arena, size, requests, count, fuel, events, report, NULL, 0);
}
