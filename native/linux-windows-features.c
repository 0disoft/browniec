/* Unavailable Windows delivery interfaces. The CLI rejects these routes before I/O. */
#include <stddef.h>
#include <stdint.h>

#define UNUSED __attribute__((unused))

uint32_t bc_cli_windows_features(void) { return 0; }

uint32_t bc_scalar_broker_invoke(const uint8_t *profile UNUSED, size_t profile_length UNUSED,
    const uint8_t *source UNUSED, size_t source_length UNUSED, uint32_t operation UNUSED,
    size_t fuel UNUSED, int64_t argument UNUSED, uint8_t *reply UNUSED, size_t *length UNUSED) { return 0; }
size_t bc_scalar_worker_start(uint8_t *request UNUSED, size_t capacity UNUSED) { return 0; }
void bc_project_worker_compile_begin(void) {}
void bc_project_worker_compile_end(void) {}
