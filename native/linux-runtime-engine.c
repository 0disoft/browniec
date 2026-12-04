#define _GNU_SOURCE
#define FY_PROJECT_PRIVATE_BINDINGS
#include "fy_bootstrap.h"
#include "native/abi_thread_identity.h"

#include <stdatomic.h>
#include <stdbool.h>
#include <unistd.h>

static atomic_flag registry_guard = ATOMIC_FLAG_INIT;
static _Thread_local uint64_t lifetime;
static _Thread_local bool owns_registry_guard;
static uint64_t next_lifetime = 1;

uint32_t bc_abi_guard_enter(bc_abi_thread_identity *identity) {
    if (!identity) return 1;
    if (atomic_flag_test_and_set_explicit(&registry_guard, memory_order_acquire)) return 3;
    if (!lifetime) {
        if (!next_lifetime) {
            atomic_flag_clear_explicit(&registry_guard, memory_order_release);
            return 8;
        }
        lifetime = next_lifetime++;
    }
    owns_registry_guard = true;
    *identity = (bc_abi_thread_identity){.thread = (uint64_t)gettid(), .lifetime = lifetime};
    return 0;
}

uint32_t bc_abi_guard_leave(bc_abi_thread_identity identity) {
    if (identity.thread != (uint64_t)gettid()) return 10;
    if (!owns_registry_guard || !identity.lifetime || identity.lifetime != lifetime) return 7;
    owns_registry_guard = false;
    atomic_flag_clear_explicit(&registry_guard, memory_order_release);
    return 0;
}

#include "native/runtime-engine/application.inc"
