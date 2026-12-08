/* Verify the scalar tables in an installed C SDK. */
#include <assert.h>
#include <errno.h>
#include <inttypes.h>
#include <stdio.h>
#include <string.h>

#include "brownie_scalar_entry.h"

static bc_slice text(const char *s) {
    return (bc_slice){(const uint8_t *)s, strlen(s)};
}

static bc_slice read_policy(uint8_t *buffer, size_t capacity) {
#ifdef _WIN32
    FILE *file = NULL;
    assert(fopen_s(&file, "policy.json", "rb") == 0);
#else
    FILE *file = fopen("policy.json", "rb");
    assert(file);
#endif
    const size_t length = fread(buffer, 1, capacity, file);
    assert(length && length < capacity && feof(file) && !ferror(file));
    assert(fclose(file) == 0);
    return (bc_slice){buffer, length};
}

static bc_slice run_config(void) {
    return text("{\"schema\":\"brownie.run/0.3\",\"entry\":{\"module\":\"main\",\"function\":\"evaluate\"},"
                "\"requires\":[],\"grants\":[],\"limits\":{\"memory_bytes\":16777216,\"object_bytes\":4194304,"
                "\"call_frames\":32,\"input_bytes\":0,\"output_bytes\":0,\"host_request_bytes\":1,"
                "\"host_response_bytes\":1,\"host_calls\":0,\"owner_entries\":1,\"descriptor_entries\":1,"
                "\"fuel\":256,\"deadline_ms\":1000}}");
}

static bc_handle compile_project(bc_handle engine, const bc_scalar_project_compile_session_api *api,
                                 unsigned revision, const bc_source *sources) {
    assert(api->revision == revision && api->struct_size == sizeof(*api) && !api->reserved);
    assert(api->max_source_bytes == 16384 && api->max_source_files == 4 && api->max_file_bytes == 4096);
    bc_diagnostic diagnostic = {.struct_size = sizeof(diagnostic)};
    uint64_t session = 0;
    assert(api->begin(engine, sources, 2, text("main"), text("evaluate"), &session, &diagnostic) == BC_OK);
    assert(session);
    bc_compile_progress progress = {.struct_size = sizeof(progress)};
    bc_compile_step_work work = {.struct_size = sizeof(work)};
    for (unsigned turn = 0; turn < 12000; ++turn) {
        assert(api->step(engine, session, &progress, &work, &diagnostic) == BC_OK);
        if (progress.kind == BC_COMPILE_READY) {
            assert(progress.program);
            return progress.program;
        }
        assert(progress.kind == BC_COMPILE_PENDING && !progress.program);
    }
    assert(!"Installed scalar project did not publish");
    return 0;
}

static void run_i64(const bc_scalar_i64_entry_api *api, bc_handle engine,
                    bc_handle program, int argc, char **argv) {
    bc_diagnostic diagnostic = {.struct_size = sizeof(diagnostic)};
    bc_scalar_entry_info info = {.struct_size = sizeof(info)};
    assert(api->entry_info(engine, program, &info, &diagnostic) == BC_OK);
    assert(info.parameter_kind == BC_SCALAR_I64 && info.result_kind == BC_SCALAR_I64);
    for (int i = 1; i < argc; ++i) {
        char *end = NULL;
        errno = 0;
        const intmax_t value = strtoimax(argv[i], &end, 10);
        assert(errno == 0 && end != argv[i] && *end == '\0');
        bc_handle instance = 0;
        assert(api->instance_create(engine, program, (int64_t)value, run_config(), &instance, &diagnostic) == BC_OK);
        bc_scalar_i64_event event = {.struct_size = sizeof(event)};
        for (unsigned step = 0; step < 256; ++step) {
            assert(api->step(instance, 1, &event) == BC_OK);
            if (event.kind != BC_YIELD) break;
        }
        assert(event.kind == BC_DONE && event.return_i64 == value);
        assert(bc_instance_destroy(instance) == BC_OK);
    }
    assert(bc_program_release(engine, program) == BC_OK);
}

int main(int argc, char **argv) {
    assert(argc == 4);
    uint8_t policy[4096];
    bc_diagnostic diagnostic = {.struct_size = sizeof(diagnostic)};
    bc_handle engine = 0, program = 0, instance = 0;
    assert(bc_engine_create(BC_ABI_REVISION, read_policy(policy, sizeof(policy)), &engine, &diagnostic) == BC_OK);

    bc_scalar_i64_entry_api wide = {0};
    assert(bc_get_scalar_i64_entry_api_v1(1, sizeof(wide) - 1, &wide) == BC_ABI_MISMATCH);
    assert(bc_get_scalar_i64_entry_api_v1(1, sizeof(wide), &wide) == BC_OK);
    assert(wide.revision == 1 && wide.struct_size == sizeof(wide) && wide.max_source_bytes == 4096);
    assert(wide.compile(engine, text("module main; fn i64 evaluate(i64 x){return x;}"), &program, &diagnostic) == BC_OK);
    run_i64(&wide, engine, program, argc, argv);

    bc_scalar_entry_api narrow = {0};
    assert(bc_get_scalar_entry_api_v1(1, sizeof(narrow), &narrow) == BC_OK);
    bc_scalar_project_compile_session_api_v3 v3 = {0};
    assert(bc_get_scalar_project_compile_session_api_v3(3, sizeof(v3) - 1, &v3) == BC_ABI_MISMATCH);
    assert(bc_get_scalar_project_compile_session_api_v3(3, sizeof(v3), &v3) == BC_OK);
    const bc_source narrow_sources[] = {
        {text("main"), text("module main; import base as b; pub fn i32 evaluate(i32 x){return b::pass(x);}")},
        {text("base"), text("module base; pub fn i32 pass(i32 x){return x;}")},
    };
    program = compile_project(engine, &v3, 3, narrow_sources);
    assert(narrow.instance_create(engine, program, 77, run_config(), &instance, &diagnostic) == BC_OK);
    bc_event event = {.struct_size = sizeof(event)};
    for (unsigned step = 0; step < 256; ++step) {
        assert(bc_step(instance, 1, &event) == BC_OK);
        if (event.kind != BC_YIELD) break;
    }
    assert(event.kind == BC_DONE && event.return_i32 == 77);
    assert(bc_instance_destroy(instance) == BC_OK && bc_program_release(engine, program) == BC_OK);
    puts("PASS installed i64 entry and scalar project v3");

#ifdef BC_SCALAR_PROJECT_COMPILE_SESSION_REVISION_V4
    bc_scalar_project_compile_session_api_v4 v4 = {0};
    assert(bc_get_scalar_project_compile_session_api_v4(4, sizeof(v4) - 1, &v4) == BC_ABI_MISMATCH);
    assert(bc_get_scalar_project_compile_session_api_v4(4, sizeof(v4), &v4) == BC_OK);
    const bc_source wide_sources[] = {
        {text("main"), text("module main; import base as b; pub fn i64 evaluate(i64 x){return b::pass(x);}")},
        {text("base"), text("module base; pub fn i64 pass(i64 x){return x;}")},
    };
    program = compile_project(engine, &v4, 4, wide_sources);
    run_i64(&wide, engine, program, argc, argv);
    puts("PASS installed scalar project v4");
#endif
    assert(bc_engine_destroy(engine) == BC_OK);
    return 0;
}
