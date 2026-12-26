#ifndef BROWNIE_POLICY_V1_H
#define BROWNIE_POLICY_V1_H
#include "brownie_v6.h"
#ifdef __cplusplus
extern "C" {
#endif
#define BP_MAX 16
#define BP_ARGS 8
#define BP_SAFE_GENERATION UINT64_C(9007199254740991)
enum bp_type { BP_I32=1, BP_BOOL=2, BP_I8=3, BP_I16=4, BP_U16=5, BP_U64=6,
               BP_I64=9, BP_U8=10, BP_U32=11, BP_INDEX=12 };
enum bp_error { BP_DUPLICATE=20, BP_CYCLE, BP_BINDING, BP_TYPE, BP_WAIT, BP_REVIEW };
typedef struct bp_graph bp_graph;
typedef struct bp_plan bp_plan;
typedef struct bp_session bp_session;
typedef struct bp_route bp_route;
typedef struct { char name[65]; uint32_t type; uint64_t min,max; } bp_field;
typedef struct { char name[65]; uint32_t type; uint64_t bits; } bp_fact;
/* Exactly one source per parameter. An empty field name selects a producer. */
typedef struct { char parameter[65],field[65]; uint32_t producer; } bp_edge;
typedef struct {
    uint32_t id, publish, reason, count;
    const uint8_t *source;
    size_t bytes;
    bc6_contract contract;
    bp_edge edges[BP_ARGS];
} bp_node;
typedef struct {
    uint32_t size,abi,target,fuel_version,field_count,node_count;
    bp_field fields[BP_MAX];
    bp_node nodes[BP_MAX];
} bp_spec;
typedef struct {
    char digest[64];
    uint64_t fuel, memory, bounds[BP_MAX];
    uint32_t count, order[BP_MAX], culprit, argument;
} bp_proof;
typedef struct {
    char digest[64];
    uint64_t generation, fuel, memory, deadline_ms, calls;
    uint32_t details, safe_integer;
} bp_grant;
typedef struct { uint32_t id, type; uint64_t bits; } bp_value;
typedef struct {
    bc6_output decision;
    uint32_t winner, count;
    bp_value values[BP_MAX];
} bp_result;
typedef struct {
    uint32_t id, tag, reason, guest, error;
    uint64_t fuel, offset;
} bp_trace;
typedef struct {
    uint64_t generation, spent, required, offset;
    uint32_t produced, completed, node, guest, error, known, truncated, details;
    char failure[65];
    uint32_t matches, match_ids[BP_MAX], match_reasons[BP_MAX], match_tags[BP_MAX];
    bp_trace trace[BP_MAX];
} bp_report;
typedef struct { uint32_t first_id, different; uint64_t active, candidate; } bp_diff;
/* The owner serializes route operations. Independent sessions can execute
   concurrently. Hold object references throughout calls and close exactly once.
   A zero VM ceiling means use the proven bound. Slice is the current allowance. */
typedef struct {
    uint32_t version,size;
    uint32_t (*compile)(const bp_spec *,bp_graph **,bp_proof *);
    uint32_t (*approve)(bp_graph *,const bp_grant *,bp_plan **);
    uint32_t (*open)(bp_plan *,const bp_fact *,size_t,void *,size_t,bp_session **);
    uint32_t (*step)(bp_session *,uint64_t slice,uint64_t vm_ceiling,bp_result *,bp_report *);
    uint32_t (*revoke)(bp_plan *);
    void (*close)(bp_session *);
    void (*drop_plan)(bp_plan *);
    void (*drop_graph)(bp_graph *);
    uint32_t (*route)(bp_plan *,bp_route **);
    uint32_t (*acquire)(bp_route *,uint64_t expected,bp_plan **);
    uint32_t (*compare)(bp_route *,const bp_session *,const bp_session *,bp_diff *);
    uint32_t (*publish)(bp_route *,uint64_t expected,bp_plan *,const char reviewed[64]);
    void (*drop_route)(bp_route *);
} bp_api;
uint32_t bc_get_policy_v1(uint32_t,size_t,bp_api *);

/* One source per schema entry. Item offsets 0,1 are tag and length,
   offsets 2..7 select a byte within the item's declared data. */
enum bp_source { BP_HOST=0, BP_VERSION, BP_KIND, BP_FLAGS, BP_HAS_SEQUENCE,
                 BP_SEQUENCE, BP_STATUS, BP_COUNT, BP_TOTAL, BP_ITEM_BASE=10 };
typedef struct {
    uint32_t version,size;
    uint32_t (*compile)(const bp_spec *,const bc6_packet *,const uint32_t *sources,
                        size_t count,bp_graph **,bp_proof *);
    /* Use bp_api for all other operations. NULL result requests backpressure. */
    uint32_t (*step)(bp_session *,uint64_t generation,const uint8_t *,size_t,
                     uint32_t final,bp_result *,bc6_event *,bp_report *);
} bp_frame_api;
uint32_t bc_get_frame_policy_v1(uint32_t,size_t,bp_frame_api *);

/* Offline review only. The owner supplies completed sessions from one
   approved test snapshot and serializes inspection with close. */
#define BP_PROBES 256
typedef struct { uint32_t node,offset,spent; } bp_site;
typedef struct {
    uint32_t count,truncated,probes,fuel;
    /* Descriptor order. A binding below BP_MAX selects a schema field.
       Larger bindings select the producer at binding minus BP_MAX. */
    uint32_t counts[BP_MAX],bindings[BP_MAX][BP_ARGS];
    bp_site sites[BP_PROBES];
} bp_path;
typedef struct {
    uint32_t version,size;
    uint32_t (*path)(bp_session *,uint32_t probe_limit,bp_path *);
    /* Bit i compares scalar results at the same logical plan position. */
    uint32_t (*changes)(const bp_session *,const bp_session *,uint32_t *mask);
} bp_review_api;
uint32_t bc_get_review_v1(uint32_t,size_t,bp_review_api *);

/* Closed single-u8 vote tables. An equality hint is never a proof.
   BP_ALWAYS keeps a rule on the mandatory scalar path. */
#define BP_TAGS 256
#define BP_ALWAYS 256
typedef struct bt_image bt_image;
typedef struct bt_plan bt_plan;
typedef struct {
    uint32_t id,equals,allow,deny;
    const uint8_t *source;
    size_t bytes;
} bt_rule;
typedef struct {
    char digest[64];
    uint64_t fuel,memory,image,index_bytes,cert_fuel;
    uint32_t count,culprit;
} bt_proof;
typedef struct {
    char digest[64];
    uint64_t generation,fuel,memory,image,cert_fuel,deadline_ms;
    uint32_t details,indexed;
} bt_grant;
typedef struct { bc6_output decision; uint32_t winner; } bt_result;
typedef struct {
    uint64_t generation,spent;
    uint32_t produced,completed,node,known,details,truncated,skipped;
    bp_trace stop,trace[BP_TAGS];
    char failure[65];
} bt_report;
typedef struct {
    uint32_t version,size;
    uint32_t (*compile)(const bt_rule *,size_t,bt_image **,bt_proof *);
    uint32_t (*approve)(bt_image *,const bt_grant *,bt_plan **);
    /* One call per snapshot. The caller holds the plan throughout the call
       and supplies disjoint, eight-byte aligned workspace for each thread. */
    uint32_t (*run)(bt_plan *,uint64_t generation,uint32_t tag,uint32_t indexed,
                    uint64_t vm_ceiling,void *,size_t,bt_result *,bt_report *);
    uint32_t (*revoke)(bt_plan *);
    void (*drop_plan)(bt_plan *);
    void (*drop_image)(bt_image *);
} bt_api;
uint32_t bc_get_tag_table_v1(uint32_t,size_t,bt_api *);
#ifdef __cplusplus
}
#endif
#endif
