#ifndef BROWNIE_V3_H
#define BROWNIE_V3_H
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

/* Linux AMD64, trusted host. All buffers must be valid and disjoint for
   the call. IDs are local to this library instance. No calls after fork. */
#define BC3_BATCH_MAX 64u
#define BC3_REVISION 3u
#define BC3_PROJECT_MAX 6400u
#define BC3_SOURCE_MAX 4096u
#define BC3_FUEL_MAX 16000000u
#define BC3_MS_MAX 60000u
enum bc3_status {
    BC3_OK, BC3_ARGUMENT, BC3_INVALID, BC3_LIMIT, BC3_COMPILE, BC3_DENIED,
    BC3_REVOKED, BC3_WRONG_THREAD, BC3_BUSY, BC3_MISMATCH, BC3_YIELD
};
typedef uint64_t bc3_handle;
typedef struct bc3_program {
    bc3_handle id;
    char digest[64]; /* lowercase SHA-256, no terminator */
} bc3_program;
typedef struct bc3_approval {
    char digest[64];
    uint64_t generation, fuel_ceiling, deadline_ceiling_ms;
} bc3_approval;
typedef struct bc3_event {
    int64_t value;
    uint64_t fuel_used, offset;
    uint32_t error, reserved;
} bc3_event;

/* compile accepts pure main::evaluate, 32 or 64 signed bits. BC3_COMPILE
   writes diagnostic. Only the trusted host may approve a deployment.
   A Plan retains its Program. Releasing a handle never revokes a Plan.
   Revoke through a live Plan, covering generations <= its own for this
   Program, including running evaluations. Contexts are thread-local.
   eval returns BC3_OK for guest traps. Non-OK leaves the event unchanged. */
typedef struct bc3_api {
    uint32_t revision, size;
    uint32_t (*compile)(const uint8_t *, size_t, uint32_t, bc3_program *, bc3_event *);
    uint32_t (*plan)(bc3_handle, const bc3_approval *, uint64_t fuel, uint64_t ms, bc3_handle *);
    uint32_t (*context)(bc3_handle *);
    uint32_t (*eval)(bc3_handle context, bc3_handle plan, int64_t, bc3_event *);
    uint32_t (*revoke)(bc3_handle plan);
    uint32_t (*release)(bc3_handle);
    /* Snapshot: u8 entry module length, u8 function length, both names,
       then 1..16 records (u8 module length, LE u16 source length, module,
       source). Max 4096 source bytes total. No padding or terminators. */
    uint32_t (*compile_project)(const uint8_t *, size_t, uint32_t, bc3_program *, bc3_event *);
    /* 1..64 ordered rows, independent limits. Capacity counts events.
       API failure leaves all rows untouched. Guest errors are row results. */
    uint32_t (*batch)(bc3_handle,bc3_handle,const int64_t *,size_t,bc3_event *,size_t);
    /* One pending call per Context. Quantum is 1..4096 complete blocks.
       BC3_YIELD preserves out and retains the deadline. A terminal result
       or cancellation releases the busy Plan. No event replay. */
    uint32_t (*begin)(bc3_handle,bc3_handle,int64_t);
    uint32_t (*step)(bc3_handle,uint32_t,bc3_event *);
    uint32_t (*cancel)(bc3_handle);
} bc3_api;
uint32_t bc_get_api_v3(uint32_t revision, size_t capacity, bc3_api *out);
#ifdef __cplusplus
}
#endif
#endif
