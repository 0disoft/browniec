#include <stdint.h>
#include <windows.h>

static uintptr_t test_deadline;
static uintptr_t reads_until_expiry;
static uintptr_t test_reads;

void bc_typed_test_expire_on_read(uintptr_t deadline, uintptr_t reads) {
    test_deadline = deadline;
    reads_until_expiry = reads;
    test_reads = 0;
}

uintptr_t bc_typed_test_clock_reads(void) {
    return test_reads;
}

void bc_typed_test_restore_clock(void) {
    test_deadline = 0;
}

static void test_interrupt_time(ULONGLONG *now) {
    if (!test_deadline) {
        QueryInterruptTimePrecise(now);
        return;
    }
    ++test_reads;
    if (reads_until_expiry) --reads_until_expiry;
    *now = test_deadline - (reads_until_expiry != 0);
}

#define BC_ENGINE_INTERRUPT_TIME test_interrupt_time
