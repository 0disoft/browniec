#include "abi_thread_identity.h"

#include <errno.h>
#include <pthread.h>
#include <stdbool.h>
#include <unistd.h>

static pthread_mutex_t registry_guard = PTHREAD_MUTEX_INITIALIZER;
static _Thread_local uint64_t lifetime;
static _Thread_local bool owns_registry_guard;
static uint64_t next_lifetime = 1;

uint32_t bc_abi_guard_enter(bc_abi_thread_identity *identity) {
    if (!identity) return 1;
    if (owns_registry_guard) return 3;
#ifdef BC_ABI_WAIT_FOR_METADATA
    int status = pthread_mutex_lock(&registry_guard);
#else
    int status = pthread_mutex_trylock(&registry_guard);
#endif
    if (status != 0) return status == EBUSY ? 3 : 7;
    if (!lifetime) {
        if (!next_lifetime) return pthread_mutex_unlock(&registry_guard) == 0 ? 8 : 7;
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
    return pthread_mutex_unlock(&registry_guard) == 0 ? 0 : 7;
}
