#ifndef BC_CLI_CONSOLE_H
#define BC_CLI_CONSOLE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

enum bc_console_status {
    BC_CONSOLE_OK = 0, BC_CONSOLE_EOF = 1, BC_CONSOLE_LIMIT = 2,
    BC_CONSOLE_IO = 3, BC_CONSOLE_CANCELLED = 4, BC_CONSOLE_DEADLINE = 5
};

uint32_t bc_cli_cancel_requested(void);
uintptr_t bc_runtime_engine_monotonic_ticks(void);
uint32_t bc_cli_console_read(uint8_t *, size_t, size_t *, uintptr_t);
uint32_t bc_cli_console_write(const uint8_t *, size_t, uintptr_t);

typedef uint32_t (*bc_console_next)(void *, uint8_t *);

/* One extra byte distinguishes a trailing CR from an actual overflow. */
static uint32_t bc_console_line(bc_console_next next, void *context,
                               uint8_t *output, size_t capacity, size_t *length) {
    size_t used = 0;
    bool extra = false, overflow = false;
    uint8_t last = 0;
    for (;;) {
        uint8_t byte;
        const uint32_t status = next(context, &byte);
        if (status != BC_CONSOLE_OK && status != BC_CONSOLE_EOF) return status;
        if (status == BC_CONSOLE_EOF || byte == '\n') {
            if (status == BC_CONSOLE_OK && last == '\r') {
                if (extra) extra = false;
                else --used;
            }
            if (extra || overflow) return BC_CONSOLE_LIMIT;
            if (status == BC_CONSOLE_EOF && !used) return BC_CONSOLE_EOF;
            *length = used;
            return BC_CONSOLE_OK;
        }
        last = byte;
        if (used < capacity) output[used++] = byte;
        else if (extra) overflow = true;
        else extra = true;
    }
}
#endif
