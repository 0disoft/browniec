/* Linux clock provider for both ABI 5 profiles.
   The VM uses absolute 100 ns ticks. Failure must never disable the deadline. */
#include <stdint.h>
#include <time.h>

uint64_t bc5_platform_ticks(void) {
    struct timespec now;
    if (clock_gettime(CLOCK_BOOTTIME, &now) || now.tv_sec < 0) return UINT64_MAX;
    uint64_t fraction = (uint64_t)now.tv_nsec / 100;
    if ((uint64_t)now.tv_sec > (UINT64_MAX - fraction) / 10000000) return UINT64_MAX;
    return (uint64_t)now.tv_sec * 10000000 + fraction;
}
