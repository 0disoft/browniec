/* Unavailable Windows delivery interfaces. The CLI rejects these routes before I/O. */
#include <stddef.h>
#include <stdint.h>

#define UNUSED __attribute__((unused))

uint32_t bc_cli_windows_features(void) { return 0; }
void *bc_cli_adapter_slot(void) { return NULL; }
void bc_cli_adapter_wait(void) {}
uint32_t bc_cli_adapter_reap(void) { return 1; }
uint32_t bc_adapter_slot_admits(void *slot UNUSED, size_t request UNUSED, size_t reply UNUSED) { return 0; }
void *bc_adapter_slot_process(void *slot UNUSED, const void *owner UNUSED, size_t generation UNUSED) { return NULL; }
size_t bc_adapter_slot_start(void *slot UNUSED, const void *owner UNUSED, const uint8_t *path UNUSED,
    size_t path_length UNUSED, const uint8_t *header UNUSED, const uint8_t *body UNUSED,
    size_t body_length UNUSED, size_t reply_limit UNUSED, size_t deadline UNUSED) { return 0; }
uint32_t bc_adapter_process_step(void *process UNUSED) { return 0; }
const uint8_t *bc_adapter_process_frame(void *process UNUSED, size_t *length UNUSED) { return NULL; }
int32_t bc_adapter_process_accept_body(void *process UNUSED, size_t length UNUSED) { return 0; }
void bc_adapter_process_cancel(void *process UNUSED) {}

uint32_t bc_scalar_broker_invoke(const uint8_t *profile UNUSED, size_t profile_length UNUSED,
    const uint8_t *source UNUSED, size_t source_length UNUSED, uint32_t operation UNUSED,
    size_t fuel UNUSED, int64_t argument UNUSED, uint8_t *reply UNUSED, size_t *length UNUSED) { return 0; }
uint32_t bc_project_broker_invoke(const uint8_t *request UNUSED, size_t request_length UNUSED,
    uint32_t run UNUSED, const uint8_t *lengths UNUSED, size_t lengths_count UNUSED,
    const uint8_t *configuration UNUSED, size_t config_size UNUSED, uint32_t output UNUSED,
    size_t output_limit UNUSED, const uint8_t *host_limits UNUSED, const void *context UNUSED,
    const void *routes UNUSED, size_t route_slots UNUSED, uint8_t *reply UNUSED,
    size_t capacity UNUSED, size_t *reply_length UNUSED) { return 0; }
void bc_project_broker_store_route(void *table UNUSED, size_t id UNUSED, const void *route UNUSED,
    const uint8_t *path UNUSED, size_t length UNUSED, size_t capacity UNUSED) {}
size_t bc_scalar_worker_start(uint8_t *request UNUSED, size_t capacity UNUSED) { return 0; }
size_t bc_project_worker_begin(void) { return 0; }
uint32_t bc_project_worker_read(uint8_t *request UNUSED, size_t length UNUSED) { return 0; }
uint32_t bc_project_worker_host(const uint8_t *request UNUSED, size_t request_length UNUSED,
    uint8_t *reply UNUSED, size_t capacity UNUSED, size_t *reply_length UNUSED) { return 0; }
void bc_project_worker_compile_begin(void) {}
void bc_project_worker_compile_end(void) {}
uint32_t bc_scalar_worker_finish(const uint8_t *result UNUSED, size_t length UNUSED) { return 0; }
