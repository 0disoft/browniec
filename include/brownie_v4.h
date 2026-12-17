#ifndef BROWNIE_V4_H
#define BROWNIE_V4_H
#include <stdint.h>
#include <stddef.h>
#ifdef __cplusplus
extern "C" {
#endif

/* Linux AMD64. Trusted host, valid disjoint buffers, no calls after fork.
   Hold a live reference throughout each call. Release each returned handle
   exactly once. Calls may cross threads, only one resume per invocation. */
#define BC4_BATCH_MAX 64u
#define BC4_REVISION 4u
#define BC4_FUEL_MAX 16000000u
#define BC4_MS_MAX 60000u
#define BC4_INPUT_MAX 1048576u
#define BC4_NO_NODE UINT32_MAX
enum bc4_status {
    BC4_OK, BC4_ARGUMENT, BC4_LIMIT, BC4_COMPILE, BC4_DENIED, BC4_REVOKED,
    BC4_BUSY, BC4_STALE, BC4_YIELD, BC4_NEED_OUTPUT, BC4_CANCELLED, BC4_DEADLINE,
    BC4_NEED_INPUT, BC4_TRUNCATED, BC4_BAD_FRAME
};
enum bc4_type { BC4_I32=1, BC4_I64, BC4_BYTES, BC4_RECORD };
enum bc4_format { BC4_SOURCE=1, BC4_PROJECT };
enum bc4_feature { BC4_SCALAR=1, BC4_BYTE_INPUT=2, BC4_PROJECT_INPUT=4,
                   BC4_BLOCK_RESUME=8, BC4_VARIABLE_TRACE=16, BC4_ORDERED_BATCH=32, BC4_RECORD_INPUT=64,
                   BC4_BYTE_PROOF=128, BC4_STREAM=256, BC4_PIPELINE=512 };
enum bc4_reason { BC4_FINITE, BC4_CYCLE, BC4_PROOF_LIMIT, BC4_UNSUPPORTED };
enum bc4_proof { BC4_UNKNOWN, BC4_PROVEN, BC4_EXCEEDS };
enum bc4_state { BC4_CREATED, BC4_RUNNING, BC4_PAUSED, BC4_WAIT_OUTPUT,
                 BC4_COMPLETED, BC4_FAILED, BC4_ABORTED };
enum bc4_mode { BC4_DRAIN, BC4_REVOKE_OLD };
enum bc4_flags { BC4_REFERENCE=1, BC4_REQUIRE_PROOF=2 };

typedef struct bc4_object *bc4_handle;
typedef struct { uint32_t input, output, max_bytes, format; } bc4_signature;
typedef struct { uint32_t type, reserved; const void *data; size_t size; } bc4_value;
typedef struct { void *data; size_t capacity; } bc4_buffer;
typedef struct {
    bc4_signature signature;
    char digest[64]; /* Lowercase program digest, no terminator. */
    uint64_t workspace_bytes;
    uint32_t cost_revision, compact;
} bc4_descriptor;
typedef struct {
    char digest[64];
    uint64_t generation, fuel, deadline_ms, workspace_bytes;
    uint32_t input_bytes, flags;
} bc4_approval;
typedef struct {
    uint64_t fuel, deadline_ms;
    uint32_t input_bytes, reserved;
} bc4_limits;
typedef struct {
    uint64_t fuel_used, offset, generation, output_bytes;
    uint32_t error, type, state, reserved;
} bc4_result;
typedef struct {
    uint64_t fuel, frames;
    size_t count;
    uint32_t status, entry, reason, unresolved;
} bc4_proof_info;
typedef struct {
    uint64_t cost, offset, visits;
    uint32_t id, function_id, successor, callee;
} bc4_node;

typedef struct {
    uint32_t revision, size;
    uint64_t features;
    /* A domain retains revocation by digest across independent compilations.
       Persist and restore watermarks in the host across process lifetimes. */
    uint32_t (*domain)(bc4_handle *);
    uint32_t (*compile)(const bc4_signature *,const uint8_t *,size_t,bc4_handle *,bc4_result *);
    uint32_t (*describe)(bc4_handle program,bc4_descriptor *);
    /* NULL,0 queries count. Edges use original IDs, not array indices. */
    uint32_t (*analyze)(bc4_handle program,uint64_t,bc4_proof_info *,bc4_node *,size_t);
    uint32_t (*approve)(bc4_handle domain,bc4_handle program,const bc4_approval *,bc4_handle *);
    uint32_t (*revoke)(bc4_handle domain,const char digest[64],uint64_t through);
    uint32_t (*route)(bc4_handle plan,bc4_handle *);
    uint32_t (*replace)(bc4_handle route,uint64_t epoch,bc4_handle plan,uint32_t mode,uint64_t *);
    /* Execute borrows input until return. Submit snapshots input and pins a
       generation. Integer buffers are exactly 4/8 little-endian bytes.
       Guest errors are BC4_OK with result.error and no published bytes. */
    uint32_t (*execute)(bc4_handle,const bc4_limits *,bc4_value,bc4_buffer,bc4_result *);
    uint32_t (*submit)(bc4_handle,const bc4_limits *,bc4_value,bc4_handle *);
    /* Quantum 1..4096 scalar blocks. A byte row is one scheduling unit
       with internal cancellation and clock checks. Preserve deadline on
       YIELD and NEED_OUTPUT. Only a successful terminal value writes data. */
    uint32_t (*resume)(bc4_handle,uint32_t quantum,bc4_buffer,bc4_result *);
    uint32_t (*cancel)(bc4_handle);
    uint32_t (*release)(bc4_handle);
    /* 1..64 rows with independent limits. Non-OK publishes nothing. */
    uint32_t (*batch)(bc4_handle,const bc4_limits *,const bc4_value *,
                      const bc4_buffer *,size_t count,bc4_result *);
} bc4_api;
/* 2.1 extension. Pass sizeof(bc4_api_21) and &table.base. Check
   base.size before reading layout. A BC4_RECORD signature specifies
   exact packed width. Fields follow evaluate parameter order without
   padding. Names are length-delimited and have no trailing NUL. */
typedef struct { uint8_t type, length; char name[32]; } bc4_field;
typedef struct {
    bc4_api base;
    uint32_t (*layout)(bc4_handle program, bc4_field fields[8]);
} bc4_api_21;
/* 2.4 stream extension. Each frame is LE u32 length followed by the
   ordinary typed input bytes. Open pins the generation and one deadline.
   Fuel resets for each row. Feed consumes at most one frame. Advance by
   *consumed on OK, NEED_INPUT or NEED_OUTPUT. Retry NEED_OUTPUT with a
   larger buffer, even with NULL,0 input. Finish rejects partial frames.
   Cancel and release also accept streams. */
typedef struct {
    bc4_api_21 previous;
    uint32_t (*stream_open)(bc4_handle,const bc4_limits *,bc4_handle *);
    uint32_t (*stream_feed)(bc4_handle,const uint8_t *,size_t,size_t *consumed,
                            bc4_buffer,bc4_result *);
    uint32_t (*stream_finish)(bc4_handle);
} bc4_api_24;
/* One driver, 2..8 approved stages in one domain. Each output type must
   equal the next input type. Sum of per-row budgets <= BC4_FUEL_MAX.
   Pins one snapshot and the earliest absolute deadline at open. Only the
   last value is published. A guest trap is the last event in the report.
   Feed follows stream_feed. Finish, cancel and release accept pipelines. */
#define BC4_STAGE_MAX 8u
typedef struct {
    uint64_t fuel_used;
    size_t count;
    bc4_result events[BC4_STAGE_MAX];
} bc4_report;
typedef struct {
    bc4_api_24 previous;
    uint32_t (*pipeline_open)(const bc4_handle *,const bc4_limits *,size_t,bc4_handle *);
    uint32_t (*pipeline_execute)(bc4_handle,bc4_value,bc4_buffer,bc4_report *);
    uint32_t (*pipeline_feed)(bc4_handle,const uint8_t *,size_t,size_t *,bc4_buffer,bc4_report *);
} bc4_api_25;
uint32_t bc_get_api_v4(uint32_t revision,size_t capacity,bc4_api *out);
#ifdef __cplusplus
}
#endif
#endif
