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
#define BC5_ENGINE_TICK 8u
#define BC5_ENGINE_TICK_WORKSPACE 16u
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

/* Ordered, independent inputs. One request is four little-endian u32s.
   On BC5_OK inspect the report before consuming events. Only COMMITTED
   writes the event array. Other host return codes leave both outputs intact. */
enum {
    BC5_T_HANDLE = 0, BC5_T_INPUT = 4, BC5_T_LENGTH = 8, BC5_T_CAP = 12,
    BC5_T_REQUEST_SIZE = 16
};
enum {
    BC5_T_COMMITTED, BC5_T_DEFERRED, BC5_T_GUEST, BC5_T_HOST
};
enum {
    BC5_T_STATE = 0, BC5_T_INDEX = 4, BC5_T_STATUS = 8, BC5_T_UNKNOWN = 12,
    BC5_T_SPENT = 16, BC5_T_EVENT = 24, BC5_T_REPORT_SIZE = BC5_T_EVENT + BC5_E_SIZE
};
/* count is 1..BC5_BATCH_MAX. Fuel caps are per request. Zero defers.
   INDEX is the first stopped row or count. SPENT is confirmed Fuel only.
   UNKNOWN means the failed host call may have consumed additional Fuel.
   EVENT includes the stopped handle and, for GUEST, the full fail/trap. */
uint32_t bc5_engine_tick(uint8_t *arena, uint32_t size, uint32_t requests,
                         uint32_t count, uint64_t fuel, uint32_t events, uint32_t report);

/* BC5_EXT_ENGINE_TICK v1. Workspace is private to one call, unaligned,
   writable and disjoint from the entire arena. Contents are unspecified
   after use. Only consume the published events on COMMITTED. */
typedef struct {
    bc5_extension_header header;
    uint32_t (*workspace_size)(uint32_t count, size_t *bytes);
    uint32_t (*tick_into)(uint8_t *arena, uint32_t size, uint32_t requests,
                          uint32_t count, uint64_t fuel, uint32_t events,
                          uint32_t report, uint8_t *workspace, size_t capacity);
} bc5_engine_tick_v1;

#ifdef __cplusplus
}
#endif
#endif
