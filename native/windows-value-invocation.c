#ifndef BC_VALUE_TRANSPORT
#ifndef FY_PROJECT_PRIVATE_BINDINGS
#define FY_PROJECT_PRIVATE_BINDINGS
#include "fy_project.h"
#endif
typedef fy_private_type_76616c75655f696e766f636174696f6e3a3a496e766f636174696f6e bc_value_invocation;
#define drive_inner fy_private_fn_76616c75655f696e766f636174696f6e3a3a64726976655f696e6e6572
#else
#define drive_inner B64
#endif
#include <stddef.h>
#include <string.h>

uintptr_t bc_value_invocation_width(void) { return sizeof(bc_value_invocation); }

/* All std::vec descriptors share this field across element types. */
uintptr_t bc_value_invocation_element_width(const void *raw) {
    typedef __typeof__(((bc_value_invocation *)0)->f_3) bc_std_vec;
    uintptr_t width;
    memcpy(&width, (const unsigned char *)raw + offsetof(bc_std_vec, f_4), sizeof(width));
    return width;
}

/* Project disjoint fields from one live Fairy-owned invocation. */
static void drive_invocation(void *raw, const void *program, uintptr_t visits,
                             uintptr_t allowance, uintptr_t deadline, uint32_t staged, void *result) {
    bc_value_invocation *owner = raw;
    drive_inner(program, &owner->f_1, &owner->f_2, &owner->f_3, &owner->f_4,
        &owner->f_5, &owner->f_6, &owner->f_7, &owner->f_8, &owner->f_9,
        &owner->f_10, &owner->f_11, &owner->f_12, &owner->f_13, &owner->f_14,
        &owner->f_15, &owner->f_16, &owner->f_17, &owner->f_18, &owner->f_19,
        &owner->f_20, &owner->f_21, &owner->f_22, &owner->f_23, &owner->f_24,
        &owner->f_25, visits, allowance, deadline, staged, owner->f_0, result);
}

void bc_value_invocation_drive(void *raw, const void *program, uintptr_t visits,
                               uintptr_t allowance, uintptr_t deadline, void *result) {
    drive_invocation(raw, program, visits, allowance, deadline, 0, result);
}

void bc_value_invocation_finish_buffer(void *raw, const void *program, void *terminal) {
    drive_invocation(raw, program, 0, 0, 0, 2, terminal);
}

/* The Engine owns a one-element typed backing vector after preparation. */
#ifdef BC_VALUE_ENGINE_OWNER
uint32_t bc_runtime_engine_reserve_invocation(void *raw) {
    __typeof__(((bc_engine_output *)0)->f_4) *storage = raw;
    const size_t size = sizeof(bc_value_invocation), align = _Alignof(bc_value_invocation);
    if (!storage || storage->f_0 || storage->f_1 || storage->f_2 || storage->f_3 ||
        storage->f_4 != size || storage->f_5 != align) return 1;
    return reserve_single_slot(&storage->f_0, &storage->f_1, &storage->f_2, size, align);
}

void bc_runtime_engine_drive_values(void *raw, const void *program, uintptr_t quantum,
                                    uintptr_t deadline, void *result, uintptr_t *remaining) {
    bc_engine_output *output = raw;
    bc_value_invocation *owner = output->f_4.f_0;
    drive_invocation(owner, program, quantum, 4096, deadline, 1, result);
    *remaining = owner->f_1.f_2;
}
#endif
