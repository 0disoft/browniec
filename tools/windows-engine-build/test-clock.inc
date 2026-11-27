#include <stdint.h>
#include <windows.h>

static uintptr_t test_before;
static uintptr_t test_after;
static BOOL test_enabled;
static uintptr_t reads_until_expiry;
static uintptr_t test_reads;

void bc_typed_test_advance_on_read(uintptr_t before, uintptr_t after, uintptr_t reads) {
    test_before = before;
    test_after = after;
    test_enabled = TRUE;
    reads_until_expiry = reads;
    test_reads = 0;
}

void bc_typed_test_expire_on_read(uintptr_t deadline, uintptr_t reads) {
    bc_typed_test_advance_on_read(deadline - 1, deadline, reads);
}

uintptr_t bc_typed_test_clock_reads(void) {
    return test_reads;
}

void bc_typed_test_restore_clock(void) {
    test_enabled = FALSE;
}

static void test_interrupt_time(ULONGLONG *now) {
    if (!test_enabled) {
        QueryInterruptTimePrecise(now);
        return;
    }
    ++test_reads;
    if (reads_until_expiry) --reads_until_expiry;
    *now = reads_until_expiry ? test_before : test_after;
}

#define BC_ENGINE_INTERRUPT_TIME test_interrupt_time
