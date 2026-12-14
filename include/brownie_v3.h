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
    BC3_REVOKED, BC3_WRONG_THREAD, BC3_BUSY, BC3_MISMATCH, BC3_YIELD, BC3_DEADLINE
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
/* Optional 1.1 table. Pass sizeof(bc3_api_11) and &table.base to the
   existing query, then verify base.size before reading the extension. */
enum bc3_proof { BC3_UNKNOWN, BC3_PROVEN, BC3_EXCEEDS };
enum bc3_switch { BC3_DRAIN, BC3_REVOKE_OLD };
typedef struct bc3_cost {
    uint64_t maximum_fuel, maximum_frames;
    uint32_t status, reserved;
} bc3_cost;
typedef struct bc3_api_11 {
    bc3_api base;
    uint32_t (*analyze)(bc3_handle program, uint64_t budget, bc3_cost *out);
    /* Route retains an independent Plan snapshot. Epoch starts at 1.
       require_proof=1 rejects unknown or over-budget Plans on every install.
       Use a Route in place of a Plan for eval, batch, begin and revoke. */
    uint32_t (*route)(bc3_handle plan, uint32_t require_proof, bc3_handle *out);
    uint32_t (*replace)(bc3_handle route, uint64_t expected_epoch,
                        bc3_handle plan, uint32_t mode, uint64_t *new_epoch);
} bc3_api_11;
/* 1.2 uses the same size negotiation. Inputs are immutable until return.
   Results are published in ordered chunks, never a partially filled chunk. */
#define BC3_BULK_MAX 1048576u
#define BC3_CHUNK_MAX 16384u
#define BC3_WORKERS_MAX 16u
enum bc3_bulk_flags { BC3_REQUIRE_PROOF=1, BC3_REFERENCE=2 };
typedef struct bc3_limits {
    uint64_t total_fuel, deadline_ms, workspace_bytes, output_bytes;
    uint32_t workers, chunk_rows, flags, reserved;
} bc3_limits;
typedef struct bc3_progress {
    uint64_t completed, fuel_reserved, fuel_used, workspace_bytes;
    uint32_t workers, fast;
} bc3_progress;
typedef struct bc3_api_12 {
    bc3_api_11 previous;
    /* The Context belongs to the calling thread. A Plan or Route is pinned
       for the entire operation. On error use only the first completed rows.
       With valid output pointers progress is initialized even on rejection.
       fuel_used includes work in a discarded final chunk. */
    uint32_t (*bulk)(bc3_handle context,bc3_handle plan,const int64_t *inputs,
                     size_t count,const bc3_limits *,bc3_event *out,
                     size_t capacity,bc3_progress *progress);
} bc3_api_12;
/* Optional 1.11 table. Blocks are indexed by instruction PC. cost==0
   marks a non-leader. For finite proofs, visits counts occurrences on one
   maximum-Fuel path. Edges for unvisited blocks are not a witness. */
#define BC3_NO_PC 256u
enum bc3_reason { BC3_FINITE, BC3_CYCLE, BC3_PROOF_LIMIT };
typedef struct bc3_block {
    uint64_t cost, offset, function_id, successor, callee, visits;
} bc3_block;
typedef struct bc3_trace {
    bc3_block blocks[BC3_NO_PC];
    uint64_t entry, reason, unresolved;
} bc3_trace;
enum bc3_stage { BC3_COMPILING, BC3_RUNNING };
typedef struct bc3_diagnostic {
    const char *name, *message; /* Static library strings, never free. */
    uint64_t line, byte_column; /* One-based. Zero when unavailable. */
    uint32_t stage, error;
} bc3_diagnostic;
typedef struct bc3_api_111 {
    bc3_api_12 previous;
    uint32_t (*explain)(bc3_handle program, bc3_trace *out);
    /* Supply source bytes, concatenated in project order without framing,
       or NULL,0 for names only. The event is never modified. */
    uint32_t (*describe)(uint32_t stage, const bc3_event *event,
                         const uint8_t *source, size_t length, bc3_diagnostic *out);
} bc3_api_111;
/* Optional 1.13 table. The byte limit (1..BC3_INPUT_MAX) is sealed in
   the program digest. Only eval_bytes accepts these Plans or Routes.
   Input must remain immutable until return. NULL is valid for length zero. */
#define BC3_INPUT_MAX 1048576u
typedef struct bc3_api_113 {
    bc3_api_111 previous;
    uint32_t (*compile_bytes)(const uint8_t *source, size_t length, uint32_t max_length,
                              bc3_program *out, bc3_event *diagnostic);
    uint32_t (*eval_bytes)(bc3_handle context, bc3_handle plan, const uint8_t *input,
                           size_t length, bc3_event *out);
} bc3_api_113;
/* Optional 1.14 table. Offsets has count+1 immutable entries from zero
   through length, nondecreasing. Equal offsets encode an empty record.
   Payload may be NULL only for length zero. Same publication rules as bulk.
   Since 1.17 each worker reuses private row scratch until the call ends.
   BC3_REFERENCE selects fresh row allocations and full register clearing. */
#define BC3_BULK_BYTES_MAX 67108864u
typedef struct bc3_api_114 {
    bc3_api_113 previous;
    uint32_t (*bulk_bytes)(bc3_handle context, bc3_handle plan,
                           const uint8_t *payload, size_t length,
                           const uint32_t *offsets, size_t count,
                           const bc3_limits *, bc3_event *out,
                           size_t capacity, bc3_progress *progress);
} bc3_api_114;
/* Optional 1.18 table. Query the default byte execution path before
   planning. BC3_REFERENCE always selects the general VM for byte bulk. */
enum bc3_byte_path { BC3_BYTE_GENERAL=0, BC3_BYTE_COMPACT=1 };
typedef struct bc3_api_118 {
    bc3_api_114 previous;
    uint32_t (*byte_path)(bc3_handle program, uint32_t *out);
} bc3_api_118;
/* Optional 1.19 table. Auto treats workers and chunk_rows as ceilings.
   The actual publication window and worker count are reported per call.
   Manual bulk and bulk_bytes retain their original window semantics. */
typedef struct bc3_auto_progress {
    bc3_progress progress;
    uint32_t chunk_rows, reserved;
} bc3_auto_progress;
typedef struct bc3_api_119 {
    bc3_api_118 previous;
    uint32_t (*bulk_bytes_auto)(bc3_handle context, bc3_handle plan,
                                const uint8_t *payload, size_t length,
                                const uint32_t *offsets, size_t count,
                                const bc3_limits *, bc3_event *out,
                                size_t capacity, bc3_auto_progress *progress);
} bc3_api_119;
/* Optional 1.44 table. Existing calls always use Strict. The other
   policies require manual workers=1 and a compact non-reference byte
   plan. They delay deadline detection, potentially changing timeout Fuel.
   Revocation is still checked every 16 original instructions. */
enum bc3_deadline_policy {
    BC3_DEADLINE_STRICT=16, BC3_DEADLINE_BALANCED=64, BC3_DEADLINE_THROUGHPUT=256
};
typedef struct bc3_api_144 {
    bc3_api_119 previous;
    uint32_t (*bulk_bytes_policy)(bc3_handle context, bc3_handle plan,
                                  const uint8_t *payload, size_t length,
                                  const uint32_t *offsets, size_t count,
                                  const bc3_limits *, uint32_t policy, bc3_event *out,
                                  size_t capacity, bc3_progress *progress);
} bc3_api_144;
uint32_t bc_get_api_v3(uint32_t revision, size_t capacity, bc3_api *out);
#ifdef __cplusplus
}
#endif
#endif
