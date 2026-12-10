/* Optional staged compiler extension. See docs/embedding/staged-compile.md. */
#ifndef BROWNIE_COMPILE_SESSION_H
#define BROWNIE_COMPILE_SESSION_H
#include "brownie.h"

#ifdef __cplusplus
extern "C" {
#endif

#define BC_COMPILE_SESSION_REVISION 1u
enum bc_compile_progress_kind {
    BC_COMPILE_PENDING=1, BC_COMPILE_READY=2, BC_COMPILE_FAILED=3
};
typedef struct bc_compile_progress {
    uint32_t struct_size, kind;
    uint64_t batches;
    bc_handle program;
} bc_compile_progress;

typedef struct bc_compile_session_api {
    uint32_t struct_size, revision, max_source_bytes, reserved;
    uint32_t (BC_CALL *begin)(bc_handle engine, bc_slice source, uint64_t *session, bc_diagnostic *diagnostic);
    uint32_t (BC_CALL *step)(bc_handle engine, uint64_t session, bc_compile_progress *progress, bc_diagnostic *diagnostic);
    uint32_t (BC_CALL *cancel)(bc_handle engine, uint64_t session);
} bc_compile_session_api;

/* Resolve this symbol dynamically if the host also supports earlier SDKs.
   Revision and capacity are checked before the output pointer. */
BC_API uint32_t BC_CALL bc_get_compile_session_api_v1(uint32_t requested_revision,
    uint32_t out_capacity, bc_compile_session_api *out);

#define BC_PROJECT_COMPILE_SESSION_REVISION 1u
typedef struct bc_project_compile_session_api {
    uint32_t struct_size, revision, max_source_bytes, max_source_files, max_file_bytes, reserved;
    uint32_t (BC_CALL *begin)(bc_handle engine, const bc_source *sources, uint32_t count,
        bc_slice module, bc_slice function, uint64_t *session, bc_diagnostic *diagnostic);
    uint32_t (BC_CALL *step)(bc_handle engine, uint64_t session, bc_compile_progress *progress,
        bc_diagnostic *diagnostic);
    uint32_t (BC_CALL *cancel)(bc_handle engine, uint64_t session);
} bc_project_compile_session_api;

/* Optional trusted byte-entry project profile, with the same session lifecycle. */
BC_API uint32_t BC_CALL bc_get_project_compile_session_api_v1(uint32_t requested_revision,
    uint32_t out_capacity, bc_project_compile_session_api *out);

#define BC_PROJECT_COMPILE_SESSION_REVISION_V2 2u
enum bc_project_compile_phase {
    BC_PROJECT_COMPILE_ELIGIBILITY=1, BC_PROJECT_COMPILE_INDEX=2,
    BC_PROJECT_COMPILE_IMPORTS=3, BC_PROJECT_COMPILE_SOURCE_NAMES=4,
    BC_PROJECT_COMPILE_ENTRY=5, BC_PROJECT_COMPILE_LOWER=6
};
typedef struct bc_project_compile_work {
    uint32_t struct_size, phase;
    uint32_t metadata_bound, read_bytes_bound, copied_bytes_bound, reserved;
} bc_project_compile_work;

typedef struct bc_project_compile_session_api_v2 {
    uint32_t struct_size, revision, max_source_bytes, max_source_files, max_file_bytes, reserved;
    uint32_t (BC_CALL *begin)(bc_handle engine, const bc_source *sources, uint32_t count,
        bc_slice module, bc_slice function, uint64_t *session, bc_diagnostic *diagnostic);
    uint32_t (BC_CALL *step)(bc_handle engine, uint64_t session, bc_compile_progress *progress,
        bc_project_compile_work *work, bc_diagnostic *diagnostic);
    uint32_t (BC_CALL *cancel)(bc_handle engine, uint64_t session);
} bc_project_compile_session_api_v2;

/* Revision 2 defers eligibility and binding to step. The work output supplies
   a bound for the preparation phase performed by that call. */
BC_API uint32_t BC_CALL bc_get_project_compile_session_api_v2(uint32_t requested_revision,
    uint32_t out_capacity, bc_project_compile_session_api_v2 *out);

#define BC_PROJECT_COMPILE_SESSION_REVISION_V3 3u
enum bc_project_compile_detail {
    BC_COMPILE_INITIALIZE=7, BC_COMPILE_BODY=8, BC_COMPILE_VERIFY=9,
    BC_COMPILE_IMAGE=10, BC_COMPILE_PUBLISH=11, BC_COMPILE_CLEANUP=12
};
typedef struct bc_compile_step_work {
    uint32_t struct_size, phase;
    uint32_t metadata_bound, preparation_read_bytes_bound;
    uint32_t preparation_copy_bytes_bound, reserved;
    uint64_t heap_requests, heap_requested_bytes, heap_releases;
    uint64_t bridge_copied_bytes, bridge_cleared_bytes, elapsed_ns;
} bc_compile_step_work;

typedef struct bc_project_compile_session_api_v3 {
    uint32_t struct_size, revision, max_source_bytes, max_source_files, max_file_bytes, reserved;
    uint32_t (BC_CALL *begin)(bc_handle engine, const bc_source *sources, uint32_t count,
        bc_slice module, bc_slice function, uint64_t *session, bc_diagnostic *diagnostic);
    uint32_t (BC_CALL *step)(bc_handle engine, uint64_t session, bc_compile_progress *progress,
        bc_compile_step_work *work, bc_diagnostic *diagnostic);
    uint32_t (BC_CALL *cancel)(bc_handle engine, uint64_t session, bc_compile_step_work *work);
} bc_project_compile_session_api_v3;

/* Uses the v2 language and admission rules. Work is filled only when an
   operation runs. Preparation bounds and observed heap/bridge work use
   different units. See staged-compile.md for their coverage. */
BC_API uint32_t BC_CALL bc_get_project_compile_session_api_v3(uint32_t requested_revision,
    uint32_t out_capacity, bc_project_compile_session_api_v3 *out);

#define BC_PROJECT_OUTPUT_COMPILE_SESSION_REVISION 1u
typedef struct bc_project_output_compile_session_api {
    uint32_t struct_size, revision, max_source_bytes, max_source_files, max_file_bytes, max_output_bytes;
    uint32_t (BC_CALL *begin)(bc_handle engine, const bc_source *sources, uint32_t count,
        bc_slice module, bc_slice function, uint32_t output_bytes, uint64_t *session, bc_diagnostic *diagnostic);
    uint32_t (BC_CALL *step)(bc_handle engine, uint64_t session, bc_compile_progress *progress,
        bc_compile_step_work *work, bc_diagnostic *diagnostic);
    uint32_t (BC_CALL *cancel)(bc_handle engine, uint64_t session, bc_compile_step_work *work);
} bc_project_output_compile_session_api;

/* The named byte-input entry emits one fixed prefix within output_bytes.
   Resolve dynamically when loading an earlier SDK. */
BC_API uint32_t BC_CALL bc_get_project_output_compile_session_api_v1(uint32_t requested_revision,
    uint32_t out_capacity, bc_project_output_compile_session_api *out);

#define BC_HOST_PROJECT_COMPILE_SESSION_REVISION 1u
enum bc_host_project_compile_phase {
    BC_HOST_PROJECT_INDEX=1, BC_HOST_PROJECT_BIND=2, BC_HOST_PROJECT_LOWER=3,
    BC_HOST_PROJECT_VERIFY=4, BC_HOST_PROJECT_PUBLISH=5
};
typedef struct bc_host_project_compile_work {
    uint32_t struct_size, phase;
    uint64_t compile_fuel_limit, compile_fuel_used;
} bc_host_project_compile_work;

typedef struct bc_host_project_compile_session_api {
    uint32_t struct_size, revision, max_source_files, max_file_bytes, max_json_bytes, reserved;
    uint32_t (BC_CALL *begin)(bc_handle engine, const bc_source *sources, uint32_t count,
        bc_slice catalog_json, bc_slice run_json, bc_slice module, bc_slice function,
        uint64_t *session, bc_diagnostic *diagnostic);
    uint32_t (BC_CALL *step)(bc_handle engine, uint64_t session, bc_compile_progress *progress,
        bc_host_project_compile_work *work, bc_diagnostic *diagnostic);
    uint32_t (BC_CALL *cancel)(bc_handle engine, uint64_t session);
} bc_host_project_compile_session_api;

/* Optional catalog-backed project profile. Begin owns its inputs and pins
   the run authority to this compile. Ready transfers one ordinary Program. */
BC_API uint32_t BC_CALL bc_get_host_project_compile_session_api_v1(uint32_t requested_revision,
    uint32_t out_capacity, bc_host_project_compile_session_api *out);

#ifdef __cplusplus
}
#endif
#endif
