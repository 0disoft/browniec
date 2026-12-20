#ifndef BROWNIE_ENGINE_V1_H
#define BROWNIE_ENGINE_V1_H

#include "brownie_v5.h" /* BC5 status, outcome and type numbers */
#ifdef __cplusplus
extern "C" {
#endif

#define BC5_ENGINE_VERSION 1u
#define BC5_ENGINE_PROVEN 1u
#define BC5_ENGINE_REPLACE 2u
#define BC5_ENGINE_BYTES 4u
#define BC5_ENGINE_SLOTS 256u

/* Little-endian byte offsets. No alignment or native struct layout required.
   Prepare writes the handle on success, or error and offset on BC5_COMPILE.
   Execute writes a complete event only on BC5_OK. Reason is 65 bytes including
   its terminator. Reserved bytes are zero. All other errors leave output intact. */
enum {
    BC5_E_HANDLE = 0, BC5_E_OUTCOME = 4, BC5_E_ERROR = 8, BC5_E_OFFSET = 12,
    BC5_E_VALUE = 16, BC5_E_FUEL = 24, BC5_E_REASON = 32, BC5_E_SIZE = 104
};

uint32_t bc5_engine_version(void);
uint32_t bc5_engine_features(void);

/* Trusted host supplies one live arena per call. All offsets and lengths are
   bytes within it. Signature: output type, parameter count, length-prefixed
   rule name, then (type, length-prefixed name) per parameter. Each type,
   count and ASCII name length occupies one byte. No trailing bytes.
   Pass zero to allocate or a live handle to replace on successful approval. */
uint32_t bc5_engine_prepare(uint32_t previous, uint8_t *arena, uint32_t size,
                            uint32_t source, uint32_t length, uint32_t signature,
                            uint32_t signature_length, uint32_t fuel, uint32_t deadline_ms,
                            uint32_t input_bytes, uint32_t output);
uint32_t bc5_engine_execute(uint32_t handle, uint8_t *arena, uint32_t size,
                            uint32_t input, uint32_t length, uint32_t output);
uint32_t bc5_engine_release(uint32_t handle);

#ifdef __cplusplus
}
#endif
#endif
