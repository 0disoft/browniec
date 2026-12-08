/* Unavailable Windows delivery interfaces. The CLI rejects these routes before I/O. */
#include <stdint.h>

uint32_t bc_cli_windows_features(void) { return 0; }

void bc_project_worker_compile_begin(void) {}
void bc_project_worker_compile_end(void) {}
