#ifndef BROWNIE_V6_H
#define BROWNIE_V6_H
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
#define BC6_ABI 6u
#define BC6_FUEL 5u
#define BC6_LINUX_AMD64 1u
#define BC6_SPAN_FEATURE 8u
#define BC6_PACKET_FEATURE 16u
#define BC6_STREAM_FEATURE 32u
#define BC6_FEATURES 63u
#define BC6_UNKNOWN UINT64_MAX
enum bc6_status { B6_OK, B6_ARGUMENT, B6_UNSUPPORTED, B6_COMPILE, B6_UNPROVEN,
    B6_LIMIT, B6_DENIED, B6_STALE, B6_BUSY, B6_STOPPED, B6_INPUT, B6_DEADLINE, B6_CANCELLED };
enum bc6_wire { B6_CELLS=1, B6_FIXED, B6_U32LE, B6_SPAN, B6_PACKET, B6_STREAM };
enum bc6_order { B6_LE=1, B6_BE };
enum bc6_frame_error { B6_LENGTH_ARITHMETIC=1, B6_BELOW_MIN, B6_ABOVE_MAX,
    B6_PARENT_END, B6_TRAILING, B6_TRUNCATED, B6_BAD_VERSION=101, B6_BAD_KIND,
    B6_BAD_FLAGS, B6_BAD_COUNT, B6_BAD_LENGTH, B6_MISSING_SLOT, B6_SLOT_RANGE };
enum bc6_progress { B6_READY, B6_NEED_INPUT, B6_NEED_OUTPUT, B6_COMPLETE, B6_HALTED };
enum bc6_guest { B6_NONE, B6_RETURN, B6_FAIL, B6_TRAP, B6_INVALID };
#include "brownie_v6_tags.h"
typedef struct bc6_image bc6_image;
typedef struct bc6_plan bc6_plan;
typedef struct bc6_session bc6_session;
typedef struct { uint64_t field, minimum, maximum; } bc6_range;
typedef struct {
    uint32_t size, abi, fuel_version, target, features, wire, input_bytes, range_count;
    uint32_t decision, allow_reason, deny_reason, reserved;
    bc6_range ranges[8];
} bc6_contract;
/* For wire B6_SPAN pass &contract.base with size=sizeof(bc6_frame_contract).
   Lengths count units of unit_bytes. Bounds are inclusive payload bytes.
   An all-zero field selects an opaque body. Otherwise the trailing region
   begins with its own length at field_offset bytes into the body. */
typedef struct {
    uint32_t width, order, unit_bytes, includes_prefix, minimum, maximum;
} bc6_length;
typedef struct {
    bc6_length prefix, field;
    uint32_t field_offset, reserved;
} bc6_frame;
typedef struct { bc6_contract base; bc6_frame frame; } bc6_frame_contract;
/* B6_PACKET projects fields, B6_STREAM exposes the validated raw body.
   Both use u16be body length 3..30, depth two and 5+3*items fields. */
typedef struct { uint32_t depth, items, data_bytes, fields; } bc6_packet;
typedef struct { bc6_contract base; bc6_packet packet; } bc6_packet_contract;
typedef struct {
    char digest[64], rule[65];
    uint8_t output, count, types[8];
    uint64_t frame_fuel, session_bytes;
} bc6_proof;
typedef struct {
    uint32_t size, abi;
    char digest[64];
    uint64_t generation, frame_fuel, total_fuel, memory, frames, feeds, deadline_ms;
} bc6_approval;
typedef struct { uint32_t tag, reason; uint64_t bits; } bc6_output;
typedef struct {
    uint32_t progress, guest, error, produced, fuel_known, final;
    uint64_t consumed, required, available, generation, frame_index, relative_offset,
             absolute_offset, source_offset, fuel_used, field_index;
    char reason[65];
} bc6_event;
/* Linux AMD64. Keep handles live throughout calls. Session memory must
   be disjoint, 8-byte aligned and exclusively owned until close.
   Each successful publication transfers one complete output. */
typedef struct {
    uint32_t size, abi, features, fuel_version;
    uint32_t (*compile)(const uint8_t *,size_t,const bc6_contract *,bc6_image **);
    uint32_t (*inspect)(const bc6_image *,bc6_proof *);
    uint32_t (*approve)(bc6_image *,const bc6_approval *,bc6_plan **);
    uint32_t (*open)(bc6_plan *,void *,size_t,bc6_session **);
    uint32_t (*step)(bc6_session *,uint64_t,const uint8_t *,size_t,uint32_t,
                     bc6_output *,bc6_event *);
    uint32_t (*cancel)(bc6_session *);
    uint32_t (*revoke)(bc6_image *,uint64_t);
    void (*close)(bc6_session *);
    void (*drop_plan)(bc6_plan *);
    void (*drop_image)(bc6_image *);
} bc6_api;
uint32_t bc_get_api_v6(uint32_t abi,size_t capacity,bc6_api *);
/* Optional physical execution controls for the tagged u16 sum profile.
   Input is borrowed only for the duration of a step. The same approval,
   session, event and ownership rules apply as for bc6_api.step. */
enum bc6_segment_flags { B6_LANES=1, B6_BORROW=2, B6_COPY_SEGMENTS=4 };
typedef struct {
    uint64_t copied,borrowed,vector_bytes,scalar_bytes;
} bc6_segment_stats;
typedef struct {
    uint32_t version,size;
    uint32_t (*step)(bc6_session *,uint64_t,const uint8_t *,size_t,uint32_t,
                     bc6_output *,bc6_event *,uint32_t flags,bc6_segment_stats *);
} bc6_segment_api;
uint32_t bc_get_segments_v1(uint32_t,size_t,bc6_segment_api *);
#ifdef __cplusplus
}
#endif
#endif
