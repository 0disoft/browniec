#ifndef BC5_PLATFORM_H
#define BC5_PLATFORM_H

uint64_t bc5_platform_ticks(void);
#ifdef BC5_REFERENCE
/* One owner per loaded reference library. No TLS, callbacks into the VM,
   worker threads or concurrent access to the handle registry. */
#define BC5_LOCAL
static int reading_clock;
static int executing;
static int bc5_busy(void) { return reading_clock || executing; }
static void engine_enter(void) {}
static void engine_leave(void) {}

uint64_t bc_runtime_engine_monotonic_ticks(void) {
    if (reading_clock) return UINT64_MAX;
    reading_clock = 1;
    uint64_t ticks = bc5_platform_ticks();
    reading_clock = 0;
    return ticks;
}
static int bc5_has_clock(void) {
    return bc_runtime_engine_monotonic_ticks() != UINT64_MAX;
}

uint32_t bc5_width(void) { return 1; }
/* The shared Fairy source declares these imports even when width is one.
   A dispatch regression must never silently produce a made-up lane value. */
int64_t bc5_lane16(const uint8_t *data, uintptr_t pos, uintptr_t mode, uintptr_t arg) {
    (void)data; (void)pos; (void)mode; (void)arg;
    abort();
}
int64_t bc5_lane32(const uint8_t *data, uintptr_t pos, uintptr_t mode, uintptr_t arg) {
    (void)data; (void)pos; (void)mode; (void)arg;
    abort();
}
#else
#include <pthread.h>
#include "lanes.h"
uint64_t bc_runtime_engine_monotonic_ticks(void) { return bc5_platform_ticks(); }
#define BC5_LOCAL _Thread_local
static int bc5_busy(void) { return 0; }
static int bc5_has_clock(void) { return 1; }
static pthread_mutex_t engine_lock = PTHREAD_MUTEX_INITIALIZER;
static void engine_enter(void) { pthread_mutex_lock(&engine_lock); }
static void engine_leave(void) { pthread_mutex_unlock(&engine_lock); }
#endif
uint32_t bc5_expired(int64_t until) {
    return bc_runtime_engine_monotonic_ticks() >= (uint64_t)until;
}
#endif
