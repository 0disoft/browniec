#include "abi_thread_identity.h"

#include <errno.h>
#include <pthread.h>
#include <stdbool.h>
#include <unistd.h>

static pthread_mutex_t registry_guard = PTHREAD_MUTEX_INITIALIZER;
static _Thread_local bc_abi_thread_identity current;
static _Thread_local pid_t current_process;
/* Install the hook under registry_guard before publishing the first identity.
   A fork child changes only its own process marker. Avoid touching dynamic TLS
   in the handler, since the forking thread might never have used the SDK. */
static pid_t process;
static void after_fork(void) { process = getpid(); }

int bc_abi_thread_matches(bc_abi_thread_identity identity) {
    return current.lifetime && current_process == process &&
           identity.thread == current.thread && identity.lifetime == current.lifetime;
}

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
    if (!current.lifetime || current_process != process) {
        if (!next_lifetime) return pthread_mutex_unlock(&registry_guard) == 0 ? 8 : 7;
        if (!process) {
            if (pthread_atfork(NULL, NULL, after_fork) != 0) {
                pthread_mutex_unlock(&registry_guard);
                return 7;
            }
            process = getpid();
        }
        const pid_t tid = gettid();
        if (tid <= 0) {
            pthread_mutex_unlock(&registry_guard);
            return 7;
        }
        current = (bc_abi_thread_identity){.thread = (uint64_t)tid, .lifetime = next_lifetime++};
        current_process = process;
    }
    owns_registry_guard = true;
    *identity = current;
    return 0;
}

uint32_t bc_abi_guard_leave(bc_abi_thread_identity identity) {
    if (!current.lifetime || current_process != process || identity.thread != current.thread) return 10;
    if (!owns_registry_guard || !identity.lifetime || identity.lifetime != current.lifetime) return 7;
    owns_registry_guard = false;
    return pthread_mutex_unlock(&registry_guard) == 0 ? 0 : 7;
}
