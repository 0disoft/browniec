#ifndef BC_LINUX_CLI_IO_H
#define BC_LINUX_CLI_IO_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#define BC_LINUX_PATH_MAX 3072
enum bc_linux_input_status {
    BC_LINUX_INPUT_OK = 0, BC_LINUX_INPUT_IO = 1, BC_LINUX_INPUT_LIMIT = 2,
    BC_LINUX_INPUT_ALLOC = 5, BC_LINUX_INPUT_CANCELLED = 6, BC_LINUX_INPUT_DEADLINE = 7
};

bool bc_linux_path(const uint8_t *path, size_t length, char name[BC_LINUX_PATH_MAX + 1]);
uint32_t bc_linux_read(int fd, uint8_t *data, size_t limit, size_t *used);
uint32_t bc_cli_enable_cancel(void);
uint32_t bc_cli_cancel_requested(void);
uintptr_t bc_runtime_engine_monotonic_ticks(void);
#endif
