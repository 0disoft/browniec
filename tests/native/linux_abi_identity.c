/* Standalone checks for the Linux coordinator, independent of the Fairy registry. */
#include <assert.h>
#include <pthread.h>
#include <stdio.h>
#include <sys/wait.h>
#include <unistd.h>
#include "linux-abi-thread-identity.inc"

static bc_abi_thread_identity acquire(void) {
    bc_abi_thread_identity id = {0};
    assert(bc_abi_guard_enter(&id) == 0);
    assert(id.thread == (uint64_t)gettid() && id.lifetime);
    assert(bc_abi_thread_matches(id));
    assert(bc_abi_guard_leave(id) == 0);
    return id;
}

static bc_abi_thread_identity parent;
static void *new_thread(void *arg) {
    assert(!bc_abi_thread_matches(parent));
    bc_abi_thread_identity id = acquire();
    assert(!bc_abi_thread_matches(parent));
    assert(id.thread != parent.thread && id.lifetime != parent.lifetime);
    *(uint64_t *)arg = id.lifetime;
    return NULL;
}

int main(void) {
    assert(bc_abi_guard_enter(NULL) == 1);
    parent = acquire();
    for (unsigned i = 0; i < 10000; ++i) {
        bc_abi_thread_identity id = {0}, untouched = {42, 43};
        assert(bc_abi_guard_enter(&id) == 0 && bc_abi_thread_matches(parent));
        assert(bc_abi_guard_enter(&untouched) == 3 && untouched.thread == 42 && untouched.lifetime == 43);
        bc_abi_thread_identity stale = id;
        ++stale.lifetime;
        assert(!bc_abi_thread_matches(stale) && bc_abi_guard_leave(stale) == 7);
        stale = id;
        ++stale.thread;
        assert(!bc_abi_thread_matches(stale) && bc_abi_guard_leave(stale) == 10);
        assert(bc_abi_guard_leave(id) == 0 && bc_abi_guard_leave(id) == 7);
    }
    pid_t child = fork();
    assert(child >= 0);
    if (!child) {
        assert(!bc_abi_thread_matches(parent));
        bc_abi_thread_identity id = acquire();
        assert(id.thread != parent.thread && id.lifetime != parent.lifetime);
        _exit(0);
    }
    int status;
    assert(waitpid(child, &status, 0) == child && WIFEXITED(status) && WEXITSTATUS(status) == 0);
    uint64_t previous = parent.lifetime;
    for (unsigned i = 0; i < 16; ++i) {
        pthread_t worker;
        uint64_t lifetime = 0;
        assert(pthread_create(&worker, NULL, new_thread, &lifetime) == 0);
        assert(pthread_join(worker, NULL) == 0 && lifetime > previous);
        previous = lifetime;
    }
    assert(bc_abi_thread_matches(parent));
    puts("PASS Linux coordinator: reuse, lifetime, recursion, invalid leave, fork and thread turnover");
}
