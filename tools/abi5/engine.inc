#include "brownie_engine_v1.h"

/* Registry ownership is one plan reference per occupied slot. A call pins
   its own reference before leaving the lock. No VM work runs under it. */
typedef struct {
    bc5_plan *plan;
    uint32_t generation;
} engine_slot;
static engine_slot engine_slots[BC5_ENGINE_SLOTS];
static pthread_mutex_t engine_lock = PTHREAD_MUTEX_INITIALIZER;
_Static_assert(BC5_ENGINE_SLOTS == 256, "eight slot bits");

uint32_t bc5_engine_version(void) { return BC5_ENGINE_VERSION; }
uint32_t bc5_engine_features(void) {
    return BC5_ENGINE_PROVEN | BC5_ENGINE_REPLACE | BC5_ENGINE_BYTES;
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

/* Caller holds engine_lock. Exhausted generations permanently retire a slot. */
static bc5_plan *engine_lookup(uint32_t handle) {
    engine_slot *s = &engine_slots[handle & 255u];
    return s->generation == (handle >> 8) ? s->plan : NULL;
}

uint32_t bc5_engine_prepare(uint32_t previous, uint8_t *arena, uint32_t size,
                            uint32_t source, uint32_t length, uint32_t signature,
                            uint32_t signature_length, uint32_t fuel, uint32_t deadline_ms,
                            uint32_t input_bytes, uint32_t output) {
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

    pthread_mutex_lock(&engine_lock);
    size_t index = previous & 255u;
    if (!previous) {
        while (index < BC5_ENGINE_SLOTS && (engine_slots[index].plan ||
               engine_slots[index].generation == (UINT32_MAX >> 8))) ++index;
    }
    if (previous && !engine_lookup(previous)) status = BC5_DENIED;
    else if (index == BC5_ENGINE_SLOTS || engine_slots[index].generation == (UINT32_MAX >> 8))
        status = BC5_LIMIT;
    if (status) {
        pthread_mutex_unlock(&engine_lock);
        drop_plan(next);
        return status;
    }
    engine_slot *slot = &engine_slots[index];
    bc5_plan *old = slot->plan;
    uint32_t generation = slot->generation + 1;
    slot->plan = next;
    slot->generation = generation;
    engine_write(arena + output, (generation << 8) | (uint32_t)index, NULL);
    pthread_mutex_unlock(&engine_lock);
    drop_plan(old);
    return BC5_OK;
}

uint32_t bc5_engine_execute(uint32_t handle, uint8_t *arena, uint32_t size,
                            uint32_t input, uint32_t length, uint32_t output) {
    if (!arena || !engine_span(size, input, length) || !engine_span(size, output, BC5_E_SIZE))
        return BC5_ARGUMENT;
    pthread_mutex_lock(&engine_lock);
    bc5_plan *plan = engine_lookup(handle);
    if (plan) atomic_fetch_add(&plan->refs, 1);
    pthread_mutex_unlock(&engine_lock);
    if (!plan) return BC5_DENIED;
    bc5_result event;
    uint32_t status = bc5_execute_mode(0, plan, &plan->grant.limits, arena + input, length, &event);
    drop_plan(plan);
    if (!status) engine_write(arena + output, handle, &event);
    return status;
}

uint32_t bc5_engine_release(uint32_t handle) {
    pthread_mutex_lock(&engine_lock);
    bc5_plan *plan = engine_lookup(handle);
    if (plan) engine_slots[handle & 255u].plan = NULL;
    pthread_mutex_unlock(&engine_lock);
    if (!plan) return BC5_DENIED;
    drop_plan(plan);
    return BC5_OK;
}
