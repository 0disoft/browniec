/* Linux clock provider for the single-owner reference build.
   The VM uses absolute 100 ns ticks. Failure must never disable the deadline. */
#include <stdint.h>
#include <time.h>

uintptr_t bc5_platform_ticks(void) {
    struct timespec now;
    if (clock_gettime(CLOCK_BOOTTIME, &now) || now.tv_sec < 0) return UINTPTR_MAX;
    uintptr_t fraction = (uintptr_t)now.tv_nsec / 100;
    if ((uint64_t)now.tv_sec > (UINTPTR_MAX - fraction) / 10000000) return UINTPTR_MAX;
    return (uintptr_t)now.tv_sec * 10000000 + fraction;
}
