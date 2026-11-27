#define FY_PROJECT_PRIVATE_BINDINGS
#include "fy_project.h"

typedef fy_private_type_76616c75655f696e766f636174696f6e3a3a496e766f636174696f6e bc_value_invocation;
#define drive_inner fy_private_fn_76616c75655f696e766f636174696f6e3a3a64726976655f696e6e6572

/* Project disjoint fields from one live Fairy-owned invocation. */
void bc_value_invocation_drive(void *raw, const void *program, uintptr_t visits,
                               uintptr_t allowance, void *result) {
    bc_value_invocation *owner = raw;
    drive_inner(program, &owner->f_1, &owner->f_2, &owner->f_3, &owner->f_4,
        &owner->f_5, &owner->f_6, &owner->f_7, &owner->f_8, &owner->f_9,
        &owner->f_10, &owner->f_11, &owner->f_12, &owner->f_13, &owner->f_14,
        &owner->f_15, &owner->f_16, &owner->f_17, &owner->f_18, &owner->f_19,
        &owner->f_20, &owner->f_21, &owner->f_22, &owner->f_23, &owner->f_24,
        visits, allowance, result);
}
