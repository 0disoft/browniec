#ifndef BROWNIE_V5_H
#define BROWNIE_V5_H
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
#define BC5_SOURCE_MAX 65536u
#define BC5_INPUT_MAX 1048576u
#define BC5_FUEL_MAX 16000000u
#define BC5_MS_MAX 60000u
#define BC5_BATCH_MAX 4096u
#define BC5_PARAM_MAX 8u
#define BC5_FUNCTION_MAX 128u
#define BC5_INSTRUCTION_MAX 4096u
#define BC5_CELL_BYTES 8u
#define BC5_OVER_BUDGET 16000001u
#define BC5_UNKNOWN_BOUND 16000002u
enum bc5_type {BC5_I32=1, BC5_BOOL=2, BC5_I8=3, BC5_I16=4, BC5_U16=5, BC5_U64=6, BC5_BYTES=7, BC5_I64=9, BC5_U8=10, BC5_U32=11, BC5_INDEX=12};
enum bc5_status {BC5_OK,BC5_ARGUMENT,BC5_LIMIT,BC5_COMPILE,BC5_DENIED,BC5_REVOKED,BC5_DEADLINE};
enum bc5_outcome {BC5_RETURN,BC5_FAIL,BC5_TRAP};
typedef struct bc5_image bc5_image;
typedef struct bc5_plan bc5_plan;
typedef struct { char name[65]; uint8_t type; } bc5_field;
typedef struct {
    uint32_t size,revision;
    char digest[64],rule[65];
    uint8_t output;
    uint32_t count,instructions,functions,cost_revision;
    bc5_field fields[BC5_PARAM_MAX];
} bc5_descriptor;
typedef struct { uint64_t fuel,deadline_ms,input_bytes; } bc5_limits;
typedef struct { char digest[64]; uint64_t generation; bc5_limits limits; } bc5_approval;
typedef struct {
    uint64_t value,fuel_used,offset,generation;
    uint32_t outcome,error;
    char reason[65];
} bc5_result;
/* Linux AMD64. Typed scalars use one LE 64-bit cell per field, sign
   extended for signed fields. Bytes use the raw payload, including empty.
   Plans retain their immutable image. Keep handles live throughout calls.
   Release each returned handle once. Only the trusted host can approve. */
typedef struct {
    uint32_t revision,size;
    uint32_t (*compile)(const uint8_t *,size_t,bc5_image **,bc5_descriptor *,bc5_result *);
    uint32_t (*approve)(bc5_image *,const bc5_approval *,bc5_plan **);
    uint32_t (*execute)(bc5_plan *,const bc5_limits *,const uint8_t *,size_t,bc5_result *);
    uint32_t (*revoke)(bc5_image *,uint64_t through);
    void (*drop_image)(bc5_image *);
    void (*drop_plan)(bc5_plan *);
    uint32_t (*migrate)(const uint8_t *,size_t,uint8_t *,size_t,size_t *,bc5_result *);
} bc5_api;
/* Optional SDK 3.2 symbols. Existing API table and descriptors stay unchanged.
   n is the input byte ceiling. Counts describe the complete source unit. */
typedef struct {
    uint64_t fuel_upper,range_loops,slice_loops,record_loops,bounded_loops;
    uint64_t reductions,compare_masks,field_sums,max_lane_bytes;
} bc5_proof;
uint32_t bc5_analyze(const bc5_image *,size_t n,bc5_proof *);
/* 0 auto, 1 reference, 16 SSE2 ceiling, 32 require AVX2 support. */
uint32_t bc5_execute_mode(uint32_t,bc5_plan *,const bc5_limits *,const uint8_t *,size_t,bc5_result *);
/* SDK 3.4 extensions. Query version 1 with sizeof the matching table.
   Unknown IDs/versions and insufficient capacity leave the output untouched. */
enum bc5_extension { BC5_EXT_ANALYSIS=1, BC5_EXT_EXECUTION=2, BC5_EXT_INPUT=3, BC5_EXT_LAYOUTS=4, BC5_EXT_PIPELINE=5, BC5_EXT_STREAM=6, BC5_EXT_ROUTE=7, BC5_EXT_TELEMETRY=8, BC5_EXT_COMPATIBILITY=9, BC5_EXT_PIPELINE_STREAM=10, BC5_EXT_SHADOW=11, BC5_EXT_ENGINE_TICK=12 };
#define BC5_FEATURE(id) (UINT64_C(1) << ((id)-1))
typedef struct {
    uint32_t version,size;
    uint64_t features;
} bc5_extension_header;
typedef struct {
    bc5_extension_header header;
    uint32_t (*analyze)(const bc5_image *,size_t,bc5_proof *);
} bc5_analysis_v1;
typedef struct {
    bc5_extension_header header;
    uint32_t (*execute_mode)(uint32_t,bc5_plan *,const bc5_limits *,const uint8_t *,size_t,bc5_result *);
} bc5_execution_v1;
/* Use NUL-terminated field names and exact type IDs. Convert signed values
   directly to uint64_t (modulo 2^64). Encode stages all output before copying. */
typedef struct { bc5_field field; uint64_t value; } bc5_named_cell;
typedef struct {
    bc5_extension_header header;
    uint32_t (*encode)(const bc5_image *,const bc5_named_cell *,size_t count,
                       uint8_t *out,size_t capacity);
} bc5_input_v1;
/* SDK 3.5 analysis v2. A node's local cost includes nested work.
   Allocate descriptor.instructions nodes. Counts for while include
   the final check. Sentinel values apply to cost and loop count. */
enum bc5_cost_kind { BC5_RANGE=1, BC5_SLICE, BC5_RECORD, BC5_WHILE, BC5_REDUCTION, BC5_CALL };
typedef struct { uint64_t kind,offset,count,cost; } bc5_cost_node;
typedef struct {
    bc5_proof proof;
    uint64_t admission,continuation_bytes,continuation_upper,early_upper,node_count;
} bc5_explanation;
typedef struct {
    bc5_extension_header header;
    uint32_t (*analyze)(const bc5_image *,size_t,bc5_proof *);
    uint32_t (*explain)(const bc5_image *,size_t,bc5_explanation *,bc5_cost_node *,size_t);
    uint32_t (*approve_proven)(bc5_image *,const bc5_approval *,bc5_plan **);
} bc5_analysis_v2;
/* SDK 3.10 analysis v3. Ranges use zero-based descriptor field indices
   and inclusive canonical cell endpoints (signed cells sign-extended).
   context.field is one-based, zero for no direct input dependency.
   calls contains byte offsets from the entry towards this node. */
typedef struct { uint64_t field,minimum,maximum; } bc5_range;
typedef struct {
    bc5_cost_node node;
    uint64_t field,depth,calls[BC5_FUNCTION_MAX];
} bc5_context;
typedef struct {
    bc5_explanation summary;
    uint64_t specializations,fallbacks;
} bc5_report;
typedef struct {
    bc5_analysis_v2 base;
    uint32_t (*analyze_ranges)(const bc5_image *,size_t,const bc5_range *,size_t,
                               bc5_report *,bc5_context *,size_t);
    uint32_t (*approve_ranges)(bc5_image *,const bc5_approval *,const bc5_range *,size_t,bc5_plan **);
} bc5_analysis_v3;
/* SDK 3.7 execution v2. Use disjoint input and output buffers.
   Each row gets fresh limits. Returns, failures and traps all complete
   a row. A host error stops before publishing that row. Only the first
   *completed results are written. Zero rows permit NULL rows and out. */
typedef struct { const uint8_t *data; size_t size; } bc5_row;
typedef struct {
    bc5_extension_header header;
    uint32_t (*execute_mode)(uint32_t,bc5_plan *,const bc5_limits *,const uint8_t *,size_t,bc5_result *);
    uint32_t (*execute_batch)(uint32_t,bc5_plan *,const bc5_limits *,const bc5_row *,size_t count,
                              bc5_result *out,size_t capacity,size_t *completed);
} bc5_execution_v2;
/* SDK 3.8 execution v3. deadline_after returns an absolute deadline
   in 100 ns CLOCK_BOOTTIME ticks, or zero for clock/overflow errors.
   Reuse it across batches in this boot. Zero is already expired.
   execute_until retains the per-row limits and v2 prefix semantics. */
typedef struct {
    bc5_execution_v2 base;
    uint64_t (*deadline_after)(uint64_t milliseconds);
    uint32_t (*execute_until)(uint32_t,bc5_plan *,const bc5_limits *,const bc5_row *,size_t count,
                              bc5_result *out,size_t capacity,size_t *completed,uint64_t deadline);
} bc5_execution_v3;
/* SDK 3.11 execution v4. Allocate words uint64_t cells, exclusively
   writable for the call and disjoint from rows, results and completed.
   No initialization required. UINT64_MAX disables the shared cutoff. */
typedef struct {
    size_t words,values,views,flags,frames;
} bc5_workspace_size;
typedef struct {
    bc5_execution_v3 base;
    uint32_t (*workspace_size)(const bc5_plan *,bc5_workspace_size *);
    uint32_t (*execute_into)(uint32_t,bc5_plan *,const bc5_limits *,const bc5_row *,size_t,
                             bc5_result *,size_t,size_t *,uint64_t,uint64_t *,size_t);
} bc5_execution_v4;
/* SDK 3.12. Fields are stored in declaration order. The caller owns
   the catalog and may keep it after the image has been dropped. */
typedef struct { char name[65]; uint32_t width,first,count; } bc5_layout;
typedef struct { char name[65]; uint32_t offset,type,big_endian; } bc5_wire_field;
typedef struct {
    uint32_t count,field_count;
    bc5_layout layouts[64];
    bc5_wire_field fields[512];
} bc5_catalog;
typedef struct {
    bc5_extension_header header;
    uint32_t (*describe)(const bc5_image *,bc5_catalog *);
} bc5_layouts_v1;
/* SDK 3.13. Both handles retain their approved plans. Inputs and outputs
   must be disjoint. Close each handle once, after its final use. */
#define BC5_STAGE_MAX 8u
typedef struct bc5_pipeline bc5_pipeline;
typedef struct { bc5_plan *plan; bc5_limits limits; } bc5_stage;
typedef struct {
    size_t count; /* published stages, including the first fail/trap */
    bc5_result stages[BC5_STAGE_MAX];
} bc5_pipeline_result;
typedef struct {
    bc5_extension_header header;
    uint32_t (*open)(const bc5_stage *,size_t,bc5_pipeline **);
    uint32_t (*execute)(const bc5_pipeline *,const uint8_t *,size_t,bc5_pipeline_result *);
    uint32_t (*execute_batch)(const bc5_pipeline *,const bc5_row *,size_t,
                              bc5_pipeline_result *,size_t,size_t *completed);
    void (*close)(bc5_pipeline *);
} bc5_pipeline_v1;

typedef struct bc5_stream bc5_stream;
enum bc5_stream_state { BC5_NEED_INPUT, BC5_NEED_OUTPUT, BC5_COMPLETE, BC5_STOPPED };
enum bc5_stream_detail { BC5_NO_DETAIL, BC5_SHORT_HEADER, BC5_SHORT_PAYLOAD, BC5_OVERSIZED };
typedef struct {
    size_t consumed,produced;
    uint64_t index; /* next row, or failing row */
    uint32_t state,detail;
} bc5_progress;
/* Single owner. LE uint32 frame length followed by raw payload. Submit
   only the unconsumed suffix and repeat final=1 on final chunk retries.
   produced is valid even on a terminal error. No input pointer is kept. */
typedef struct {
    bc5_extension_header header;
    uint32_t (*open)(bc5_plan *,const bc5_limits *,bc5_stream **);
    uint32_t (*feed)(bc5_stream *,const uint8_t *,size_t,uint32_t final,
                     bc5_result *,size_t,bc5_progress *);
    void (*close)(bc5_stream *);
} bc5_stream_v1;
/* SDK 3.18. Retains the pipeline snapshot. Same progress and retry
   rules as stream v1. One deadline covers all frames and pauses. */
typedef struct {
    bc5_extension_header header;
    uint32_t (*open)(bc5_pipeline *,bc5_stream **);
    uint32_t (*feed)(bc5_stream *,const uint8_t *,size_t,uint32_t final,
                     bc5_pipeline_result *,size_t,bc5_progress *);
    void (*close)(bc5_stream *);
} bc5_pipeline_stream_v1;
/* SDK 3.14. Each route slot holds one approved stage or a whole chain
   with a common generation. An acquired pipeline owns a reference.
   Release it with bc5_pipeline_v1.close even for single-stage routes. */
typedef struct bc5_route bc5_route;
typedef struct {
    uint64_t generation;
    size_t count;
    char digests[BC5_STAGE_MAX][64];
    uint64_t revoked_mask;
} bc5_revision;
typedef struct { bc5_revision active,candidate,previous; uint64_t latest; } bc5_route_info;
typedef struct {
    bc5_extension_header header;
    uint32_t (*create)(const bc5_stage *,size_t,bc5_route **);
    uint32_t (*stage)(bc5_route *,uint64_t expected,const bc5_stage *,size_t);
    uint32_t (*publish)(bc5_route *,uint64_t expected,uint64_t candidate);
    uint32_t (*acquire)(bc5_route *,bc5_pipeline **);
    uint32_t (*rollback)(bc5_route *,uint64_t expected,const bc5_approval *,size_t);
    uint32_t (*inspect)(bc5_route *,bc5_route_info *);
    uint32_t (*discard)(bc5_route *,uint64_t candidate);
    void (*close)(bc5_route *);
} bc5_route_v1;

/* SDK 3.15. compare inspects images without approval. stage_strict
   reports differences over the outer interface and all stage layouts.
   Policy changes are advisory. BC5_ARGUMENT with nonzero contract flags
   means incompatible. No failure consumes a generation. */
enum bc5_change {
    BC5_CHANGED_INPUTS=1, BC5_CHANGED_OUTPUT=2, BC5_CHANGED_LAYOUTS=4,
    BC5_CHANGED_POLICY=8
};
typedef struct {
    bc5_extension_header header;
    uint32_t (*compare)(const bc5_image *,const bc5_image *,uint32_t *changes);
    uint32_t (*stage_strict)(bc5_route *,uint64_t expected,const bc5_stage *,size_t,uint32_t *changes);
} bc5_compatibility_v1;

/* SDK 3.20. Single-owner, pinned generation pair. Keep input unchanged
   through execute. deliver receives a call-scoped active result and
   returns a candidate time cap in ms (zero skips). Do not reenter or
   close this session from deliver. execute returns active status only. */
typedef struct bc5_shadow bc5_shadow;
typedef uint64_t (*bc5_deliver)(void *,const bc5_pipeline_result *);
typedef struct {
    uint64_t active,candidate,matched,different,incomparable,skipped;
    uint64_t failure_stage_changes,active_errors,candidate_deadlines,candidate_revocations;
    uint64_t candidate_cpu_ns,clock_errors;
} bc5_shadow_report;
typedef struct {
    bc5_extension_header header;
    uint32_t (*acquire)(bc5_route *,uint64_t active,uint64_t candidate,bc5_shadow **);
    uint32_t (*execute)(bc5_shadow *,const uint8_t *,size_t,bc5_deliver,void *);
    uint32_t (*read)(const bc5_shadow *,bc5_shadow_report *);
    uint32_t (*publish)(bc5_route *,const bc5_shadow *);
    void (*close)(bc5_shadow *);
} bc5_shadow_v1;

/* Plan-local counters. Enabling is idempotent. Fuel includes published
   stage events only. Early admission failures do not enter the row path. */
typedef struct {
    uint64_t generation,executions,returned,failed,trapped,fuel,deadlines,revoked,rejected;
} bc5_counters;
typedef struct {
    bc5_extension_header header;
    uint32_t (*enable)(bc5_plan *);
    uint32_t (*read)(const bc5_plan *,bc5_counters *);
    uint32_t (*enable_stage)(const bc5_pipeline *,size_t);
    uint32_t (*read_stage)(const bc5_pipeline *,size_t,bc5_counters *);
} bc5_telemetry_v1;
uint32_t bc5_query_extension(uint32_t id,uint32_t version,size_t capacity,void *out);
uint32_t bc_get_api_v5(uint32_t,size_t,bc5_api *);
#ifdef __cplusplus
}
#endif
#endif
