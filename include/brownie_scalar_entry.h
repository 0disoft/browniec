/* Optional typed scalar entry for the Brownie C ABI 2 SDK. */
#ifndef BROWNIE_SCALAR_ENTRY_H
#define BROWNIE_SCALAR_ENTRY_H
#include "brownie.h"
#include "brownie_compile_session.h"

#ifdef __cplusplus
extern "C" {
#endif

#define BC_SCALAR_ENTRY_REVISION 1u
#define BC_SCALAR_I32 1u
#define BC_SCALAR_I64 2u

typedef struct bc_scalar_entry_info {
    uint32_t struct_size, revision, parameter_kind, result_kind;
} bc_scalar_entry_info;

typedef struct bc_scalar_entry_api {
    uint32_t struct_size, revision, max_source_bytes, reserved;
    uint32_t (BC_CALL *compile)(bc_handle engine, bc_slice source, bc_handle *program, bc_diagnostic *diagnostic);
    uint32_t (BC_CALL *entry_info)(bc_handle engine, bc_handle program, bc_scalar_entry_info *out,
        bc_diagnostic *diagnostic);
    uint32_t (BC_CALL *instance_create)(bc_handle engine, bc_handle program, int32_t argument,
        bc_slice run_config_json, bc_handle *instance, bc_diagnostic *diagnostic);
} bc_scalar_entry_api;

/* Resolve dynamically for compatibility with SDKs that predate the extension.
   The entry is always module main, evaluate(i32) returning i32. */
BC_API uint32_t BC_CALL bc_get_scalar_entry_api_v1(uint32_t requested_revision,
    uint32_t out_capacity, bc_scalar_entry_api *out);

#define BC_SCALAR_I64_ENTRY_REVISION 1u

/* Pure main::evaluate(i64). Only the typed step consumes these Instances.
   Event kinds, diagnostics, Fuel and terminal replay use ABI 2 meanings. */
typedef struct bc_scalar_i64_event {
    uint32_t struct_size, kind, trap_code, reserved;
    int64_t return_i64;
    uint64_t fuel_used, peak_accounted_bytes, elapsed_us;
    bc_diagnostic diagnostic;
} bc_scalar_i64_event;

typedef struct bc_scalar_i64_entry_api {
    uint32_t struct_size, revision, max_source_bytes, reserved;
    uint32_t (BC_CALL *compile)(bc_handle engine, bc_slice source, bc_handle *program, bc_diagnostic *diagnostic);
    uint32_t (BC_CALL *entry_info)(bc_handle engine, bc_handle program, bc_scalar_entry_info *out,
        bc_diagnostic *diagnostic);
    uint32_t (BC_CALL *instance_create)(bc_handle engine, bc_handle program, int64_t argument,
        bc_slice run_config_json, bc_handle *instance, bc_diagnostic *diagnostic);
    uint32_t (BC_CALL *step)(bc_handle instance, uint32_t quantum, bc_scalar_i64_event *out);
} bc_scalar_i64_entry_api;

BC_API uint32_t BC_CALL bc_get_scalar_i64_entry_api_v1(uint32_t requested_revision,
    uint32_t out_capacity, bc_scalar_i64_entry_api *out);

/* Optional ABI 2 extension. One immutable configuration per live scalar
   Program. Keep the returned token intact on its Engine's owner thread.
   Release the token to rebind. Program release also invalidates the token.
   Already-created Instances remain independent of both lifetimes. */
#define BC_SCALAR_RUN_REVISION 1u
typedef struct bc_scalar_run {
    bc_handle program;
    uint64_t generation;
} bc_scalar_run;

typedef struct bc_scalar_run_api {
    uint32_t struct_size, revision;
    uint32_t (BC_CALL *prepare)(bc_handle engine, bc_handle program, bc_slice run_config_json,
        bc_scalar_run *out, bc_diagnostic *diagnostic);
    uint32_t (BC_CALL *instance_i32)(bc_handle engine, bc_scalar_run run, int32_t argument,
        bc_handle *instance, bc_diagnostic *diagnostic);
    uint32_t (BC_CALL *instance_i64)(bc_handle engine, bc_scalar_run run, int64_t argument,
        bc_handle *instance, bc_diagnostic *diagnostic);
    uint32_t (BC_CALL *release)(bc_handle engine, bc_scalar_run run);
} bc_scalar_run_api;

BC_API uint32_t BC_CALL bc_get_scalar_run_api_v1(uint32_t requested_revision,
    uint32_t out_capacity, bc_scalar_run_api *out);

/* Synchronous, owner-thread evaluation of a prepared pure scalar Program.
   No public Instance or yield. On BC_OK inspect the terminal event, including
   guest traps. On admission failure the caller's event stays unchanged. */
#define BC_SCALAR_EVAL_REVISION 1u
typedef struct bc_scalar_eval_api {
    uint32_t struct_size, revision;
    uint32_t (BC_CALL *eval_i32)(bc_handle engine, bc_scalar_run run, int32_t argument, bc_event *out);
    uint32_t (BC_CALL *eval_i64)(bc_handle engine, bc_scalar_run run, int64_t argument, bc_scalar_i64_event *out);
} bc_scalar_eval_api;

BC_API uint32_t BC_CALL bc_get_scalar_eval_api_v1(uint32_t requested_revision,
    uint32_t out_capacity, bc_scalar_eval_api *out);

/* Synchronous prepared evaluation, 1..64 rows in input order. A guest
   trap or deadline is a row result. A non-OK API status leaves out unchanged.
   Capacity counts results, not bytes. Only BC_DONE carries a signed value. */
#define BC_SCALAR_BATCH_REVISION 1u
#define BC_SCALAR_BATCH_MAX 64u
typedef struct bc_scalar_batch_result {
    int64_t value;
    uint64_t fuel_used, peak_accounted_bytes;
    uint32_t kind, trap_code, diagnostic_code, source_index, byte_start, byte_end;
} bc_scalar_batch_result;

typedef struct bc_scalar_batch_api {
    uint32_t struct_size, revision, max_rows, result_size;
    uint32_t (BC_CALL *eval_i32)(bc_handle engine, bc_scalar_run run, const int32_t *inputs,
        uint32_t count, bc_scalar_batch_result *out, uint32_t capacity);
    uint32_t (BC_CALL *eval_i64)(bc_handle engine, bc_scalar_run run, const int64_t *inputs,
        uint32_t count, bc_scalar_batch_result *out, uint32_t capacity);
} bc_scalar_batch_api;

BC_API uint32_t BC_CALL bc_get_scalar_batch_api_v1(uint32_t requested_revision,
    uint32_t out_capacity, bc_scalar_batch_api *out);

#define BC_SCALAR_COMPILE_SESSION_REVISION 1u
typedef struct bc_scalar_compile_session_api {
    uint32_t struct_size, revision, max_source_bytes, reserved;
    uint32_t (BC_CALL *begin)(bc_handle engine, bc_slice source, uint64_t *session, bc_diagnostic *diagnostic);
    uint32_t (BC_CALL *step)(bc_handle engine, uint64_t session, bc_compile_progress *progress,
        bc_compile_step_work *work, bc_diagnostic *diagnostic);
    uint32_t (BC_CALL *cancel)(bc_handle engine, uint64_t session);
} bc_scalar_compile_session_api;

/* Optional, bounded main::evaluate(i32) compiler. A ready Program is used
   with bc_scalar_entry_api and released through the ordinary ABI 2 API. */
BC_API uint32_t BC_CALL bc_get_scalar_compile_session_api_v1(uint32_t requested_revision,
    uint32_t out_capacity, bc_scalar_compile_session_api *out);

#define BC_SCALAR_PROJECT_COMPILE_SESSION_REVISION 1u
typedef struct bc_scalar_project_compile_session_api {
    uint32_t struct_size, revision, max_source_bytes, max_source_files, max_file_bytes, reserved;
    uint32_t (BC_CALL *begin)(bc_handle engine, const bc_source *sources, uint32_t count,
        bc_slice module, bc_slice function, uint64_t *session, bc_diagnostic *diagnostic);
    uint32_t (BC_CALL *step)(bc_handle engine, uint64_t session, bc_compile_progress *progress,
        bc_compile_step_work *work, bc_diagnostic *diagnostic);
    uint32_t (BC_CALL *cancel)(bc_handle engine, uint64_t session);
} bc_scalar_project_compile_session_api;

/* Optional pure i32 project profile. Every source contains one public i32
   function taking one i32. The host selects the entry and uses the ABI 2
   scalar entry table to create instances of the resulting Program. */
BC_API uint32_t BC_CALL bc_get_scalar_project_compile_session_api_v1(uint32_t requested_revision,
    uint32_t out_capacity, bc_scalar_project_compile_session_api *out);

#define BC_SCALAR_PROJECT_COMPILE_SESSION_REVISION_V2 2u
enum bc_scalar_project_compile_phase {
    BC_SCALAR_PROJECT_COMPILE_CONTEXT=13, BC_SCALAR_PROJECT_COMPILE_SIGNATURES=14
};
typedef bc_scalar_project_compile_session_api bc_scalar_project_compile_session_api_v2;

/* Uses the v1 grammar with resumable context and signature preparation.
   The revision-2 table owns its session tokens and reports the new phases. */
BC_API uint32_t BC_CALL bc_get_scalar_project_compile_session_api_v2(uint32_t requested_revision,
    uint32_t out_capacity, bc_scalar_project_compile_session_api_v2 *out);

#define BC_SCALAR_PROJECT_COMPILE_SESSION_REVISION_V3 3u
#define BC_SCALAR_PROJECT_MAX_FUNCTIONS_PER_FILE 2u
#define BC_SCALAR_PROJECT_MAX_CALL_FRAMES 8u
typedef bc_scalar_project_compile_session_api bc_scalar_project_compile_session_api_v3;

/* Revision 3 admits one optional private i32 helper after each public
   function. Local and imported terminal calls use one scalar argument.
   The whole project's call graph must be acyclic. */
BC_API uint32_t BC_CALL bc_get_scalar_project_compile_session_api_v3(uint32_t requested_revision,
    uint32_t out_capacity, bc_scalar_project_compile_session_api_v3 *out);

#define BC_SCALAR_PROJECT_COMPILE_SESSION_REVISION_V4 4u
typedef bc_scalar_project_compile_session_api bc_scalar_project_compile_session_api_v4;

/* Revision 4 has the revision-3 project shape with only i64 functions and
   an i64 entry. Use bc_scalar_i64_entry_api to create and step Instances. */
BC_API uint32_t BC_CALL bc_get_scalar_project_compile_session_api_v4(uint32_t requested_revision,
    uint32_t out_capacity, bc_scalar_project_compile_session_api_v4 *out);

#ifdef __cplusplus
}
#endif
#endif
