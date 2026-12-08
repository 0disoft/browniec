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

#ifdef __cplusplus
}
#endif
#endif
