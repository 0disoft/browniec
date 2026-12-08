/* ABI revision 2 examples. Build inside the extracted embed directory. */
#include "brownie.h"
#include "brownie_compile_session.h"
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#undef TEXT
#else
#include <dlfcn.h>
#endif
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define TEXT(s) ((bc_slice){(const uint8_t *)(s), sizeof(s) - 1})
static const char bytes_source[] = "module main;pub fn i32 main(ref u8[] data){"
    "output::emit(ref data);return 77;}";
static const char host_source[] = "module main;import host::example as api;"
    "pub fn i32 main(){return api::check(41)+35;}";
static const char catalog[] = "{\"schema\":\"brownie.catalog/1\",\"imports\":["
    "{\"id\":0,\"module\":\"host::example\",\"symbol\":\"check\","
    "\"parameters\":[\"i32\"],\"result\":\"Result<i32,u32>\",\"effect\":\"read\","
    "\"capability\":\"host.example.check\",\"adapter_revision\":\"v1\"}]}";
static const uint8_t binary[] = {65, 0};

static int report(uint32_t status, const char *operation, const bc_diagnostic *diagnostic) {
    if (status == BC_OK) return 1;
    fprintf(stderr, "%s failed (%" PRIu32 ") %s\n", operation, status,
        diagnostic ? diagnostic->message : "");
    return 0;
}

static bc_slice read_fixture(const char *path, uint8_t *bytes, size_t capacity) {
#ifdef _WIN32
    FILE *file = NULL;
    if (fopen_s(&file, path, "rb") || !file) return (bc_slice){0};
#else
    FILE *file = fopen(path, "rb");
    if (!file) return (bc_slice){0};
#endif
    size_t length = fread(bytes, 1, capacity, file);
    int valid = length && feof(file) && !ferror(file);
    if (fclose(file) || !valid) return (bc_slice){0};
    return (bc_slice){bytes, length};
}

static int drive(bc_handle instance, int host) {
    /* Request contains one little-endian i32 TLV (tag 3) with value 41. */
    const uint8_t request[] = {1, 0, 3, 0, 0, 0, 4, 0, 0, 0, 41, 0, 0, 0};
    const uint8_t reply[] = {3, 0, 0, 0, 4, 0, 0, 0, 42, 0, 0, 0};
    bc_diagnostic diagnostic = {.struct_size = sizeof(diagnostic)};
    int replied = 0;
    for (unsigned i = 0; i < 4096; ++i) {
        bc_event event = {.struct_size = sizeof(event)};
        if (!report(bc_step(instance, 64, &event), "bc_step", NULL)) return 0;
        switch (event.kind) {
            case BC_YIELD: break;
            case BC_HOST_REQUEST:
                /* Consume the borrowed request before replying on this Instance. */
                if (!host || replied || event.import_id != 0 || !event.request_id ||
                    event.payload.len != sizeof(request) ||
                    memcmp(event.payload.data, request, sizeof(request))) return 0;
                if (!report(bc_host_reply(instance, event.request_id, BC_REPLY_OK,
                    (bc_slice){reply, sizeof(reply)}, &diagnostic), "bc_host_reply", &diagnostic)) return 0;
                replied = 1;
                break;
            case BC_DONE:
                if (event.return_i32 != 77) return 0;
                if (host) return replied && !event.payload.len;
                /* Consume the sealed bytes before destroying the Instance. */
                return event.payload.len == sizeof(binary) &&
                    !memcmp(event.payload.data, binary, sizeof(binary));
            default:
                fprintf(stderr, "Unexpected event %" PRIu32 " (%s)\n", event.kind,
                    event.diagnostic.message);
                return 0;
        }
    }
    return 0;
}

static int expect_status(uint32_t actual, uint32_t expected, const char *operation) {
    if (actual == expected) return 1;
    fprintf(stderr, "%s returned %" PRIu32 ", expected %" PRIu32 "\n", operation, actual, expected);
    return 0;
}

static int drive_rule(bc_handle instance, uint32_t kind, int32_t value) {
    for (unsigned i = 0; i < 4096; ++i) {
        bc_event event = {.struct_size = sizeof(event)};
        if (!report(bc_step(instance, 64, &event), "bc_step", NULL)) return 0;
        if (event.kind == BC_YIELD) continue;
        return expect_status(event.kind, kind, "rule event") && event.return_i32 == value &&
            !event.payload.len && (kind == BC_DONE || event.diagnostic.code == 33);
    }
    return 0;
}

/* This state lives on the Engine's owning OS thread. The service changes the
   active handle only after a candidate has been compiled and inspected. */
static uint32_t load_rule(bc_handle engine, bc_slice text, bc_handle *out) {
    const bc_source source = {TEXT("main"), text};
    bc_diagnostic diagnostic = {.struct_size = sizeof(diagnostic)};
    bc_handle candidate = 0;
    const uint32_t status = bc_compile(engine, &source, 1, (bc_slice){0}, &candidate, &diagnostic);
    if (status != BC_OK) return status;

    bc_entry_info entry = {.struct_size = sizeof(entry)};
    uint32_t checked = bc_program_entry_info(engine, candidate, TEXT("main"), TEXT("main"), &entry, &diagnostic);
    if (checked == BC_OK && (entry.input_kind != BC_INPUT_NONE ||
        entry.required_capabilities_json.len != 2 || memcmp(entry.required_capabilities_json.data, "[]", 2)))
        checked = BC_POLICY_ERROR;
    if (checked != BC_OK) {
        const uint32_t released = bc_program_release(engine, candidate);
        return released == BC_OK ? checked : released;
    }
    *out = candidate;
    return BC_OK;
}

static int replace_rule(const char *policy_path, const char *run_path) {
    uint8_t policy_bytes[4096], run_bytes[4096];
    const bc_slice policy = read_fixture(policy_path, policy_bytes, sizeof(policy_bytes));
    const bc_slice run = read_fixture(run_path, run_bytes, sizeof(run_bytes));
    if (!policy.len || !run.len) return 0;

    const bc_slice first = TEXT("module main;pub fn i32 main(){return 77;}");
    const bc_slice second = TEXT("module main;pub fn i32 main(){return 88;}");
    const bc_slice third = TEXT("module main;pub fn i32 main(){return 99;}");
    const bc_slice invalid = TEXT("module main;pub fn i32 main(){return missing;}");
    const bc_slice empty = {0};
    bc_diagnostic diagnostic = {.struct_size = sizeof(diagnostic)};
    bc_handle engine = 0, active = 0, candidate = 0, retired = 0;
    bc_handle old_request = 0, new_request = 0, abandoned_request = 0;
    int passed = 0;
    if (!report(bc_engine_create(BC_ABI_REVISION, policy, &engine, &diagnostic), "create engine", &diagnostic))
        goto cleanup;
    if (!report(load_rule(engine, first, &active), "load first rule", NULL) ||
        !report(bc_instance_create(engine, active, empty, run, &old_request, &diagnostic), "start old request", &diagnostic))
        goto cleanup;
    if (!expect_status(load_rule(engine, invalid, &candidate), BC_COMPILE_ERROR, "reject invalid rule") || candidate ||
        !report(load_rule(engine, second, &candidate), "load replacement", NULL))
        goto cleanup;

    retired = active;
    active = candidate;
    candidate = 0;
    if (!report(bc_program_release(engine, retired), "release retired handle", NULL)) goto cleanup;
    retired = 0;

    /* The old Instance still pins its Program and the policy admits two live
       Programs. Back pressure leaves the active handle untouched. */
    if (!expect_status(load_rule(engine, third, &candidate), BC_RESOURCE_LIMIT, "reject third live program") || candidate ||
        !report(bc_instance_create(engine, active, empty, run, &new_request, &diagnostic), "start new request", &diagnostic) ||
        !drive_rule(new_request, BC_DONE, 88) || !drive_rule(old_request, BC_DONE, 77) ||
        !report(bc_instance_destroy(old_request), "finish old request", NULL))
        goto cleanup;
    old_request = 0;

    if (!report(load_rule(engine, third, &candidate), "compile after retirement", NULL) ||
        !report(bc_instance_create(engine, candidate, empty, run, &abandoned_request, &diagnostic), "start candidate test", &diagnostic) ||
        !report(bc_cancel(abandoned_request), "cancel candidate test", NULL) ||
        !drive_rule(abandoned_request, BC_FAILED, 0))
        goto cleanup;
    passed = 1;

cleanup:
    if (abandoned_request) passed &= report(bc_instance_destroy(abandoned_request), "destroy cancelled request", NULL);
    if (new_request) passed &= report(bc_instance_destroy(new_request), "destroy new request", NULL);
    if (old_request) passed &= report(bc_instance_destroy(old_request), "destroy old request", NULL);
    if (candidate) passed &= report(bc_program_release(engine, candidate), "release candidate", NULL);
    if (retired) passed &= report(bc_program_release(engine, retired), "release retired handle", NULL);
    if (active) passed &= report(bc_program_release(engine, active), "release active handle", NULL);
    if (engine) passed &= report(bc_engine_destroy(engine), "destroy engine", NULL);
    if (passed) puts("PASS replacement: old 77, new 88, invalid and over-quota candidates, cancelled candidate test");
    return passed;
}

typedef uint32_t (BC_CALL *compile_query)(uint32_t, uint32_t, bc_compile_session_api *);
static compile_query find_compile_query(void) {
#ifdef _WIN32
    HMODULE library;
    if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS|GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                            (LPCWSTR)bc_engine_create, &library)) return NULL;
    return (compile_query)GetProcAddress(library, "bc_get_compile_session_api_v1");
#else
    return (compile_query)dlsym(RTLD_DEFAULT, "bc_get_compile_session_api_v1");
#endif
}

static int drain_compile(const bc_compile_session_api *api, bc_handle engine, uint64_t *job,
                         bc_handle *candidate, bc_diagnostic *diagnostic) {
    bc_compile_progress progress = {.struct_size = sizeof(progress)};
    for (unsigned i = 0; i < 8192; ++i) {
        uint64_t previous = progress.batches;
        uint32_t status = api->step(engine, *job, &progress, diagnostic);
        if (progress.kind == BC_COMPILE_FAILED) *job = 0;
        if (!report(status, "compile step", diagnostic)) return 0;
        if (progress.batches < previous || progress.batches - previous > 1) return 0;
        if (progress.kind == BC_COMPILE_READY && progress.program && i > 0) {
            *candidate = progress.program;
            *job = 0;
            return 1;
        }
        if (progress.kind != BC_COMPILE_PENDING || progress.program) return 0;
    }
    return 0;
}

static int staged_replace(const char *policy_path, const char *run_path) {
    const compile_query query = find_compile_query();
    bc_compile_session_api api = {0};
    if (!query || query(BC_COMPILE_SESSION_REVISION, sizeof(api), &api) != BC_OK) {
        return replace_rule(policy_path, run_path);
    }
    if (api.struct_size != sizeof(api) || api.revision != BC_COMPILE_SESSION_REVISION ||
        api.max_source_bytes != 4096 || api.reserved || !api.begin || !api.step || !api.cancel ||
        query(2, sizeof(api), NULL) != BC_ABI_MISMATCH ||
        query(api.revision, sizeof(api)-1, NULL) != BC_ABI_MISMATCH) return 0;
    uint8_t policy_bytes[4096], run_bytes[4096], candidate_source[4097];
    const bc_slice policy = read_fixture(policy_path, policy_bytes, sizeof(policy_bytes));
    const bc_slice run = read_fixture(run_path, run_bytes, sizeof(run_bytes));
    const bc_slice empty = {0};
    const bc_slice first = TEXT("module main;pub fn i32 main(){return 77;}");
    const bc_slice second = TEXT("module main;pub fn i32 main(ref u8[] data){return data[0] as i32;}");
    const bc_slice ineligible = TEXT("module main;pub fn i32 main(){return 8+80;}");
    const uint8_t input = 88;
    bc_diagnostic diagnostic = {.struct_size = sizeof(diagnostic)};
    bc_compile_progress progress = {.struct_size = sizeof(progress)};
    bc_handle engine = 0, active = 0, candidate = 0, old_request = 0, new_request = 0;
    uint64_t job = 0, other = 0;
    int passed = 0;
    if (!report(bc_engine_create(BC_ABI_REVISION, policy, &engine, &diagnostic), "create engine", &diagnostic) ||
        !report(load_rule(engine, first, &active), "load first rule", NULL) ||
        !report(bc_instance_create(engine, active, empty, run, &old_request, &diagnostic), "start old request", &diagnostic))
        goto cleanup;
    memset(candidate_source, ' ', sizeof(candidate_source));
    memcpy(candidate_source, second.data, second.len);
    bc_slice source = {candidate_source, sizeof(candidate_source)};
    if (!expect_status(api.begin(engine, source, &job, &diagnostic), BC_RESOURCE_LIMIT, "reject 4097 bytes") ||
        !expect_status(api.begin(engine, ineligible, &job, &diagnostic), BC_POLICY_ERROR, "reject wider syntax") || job)
        goto cleanup;
    source.len--;
    if (!report(api.begin(engine, source, &job, &diagnostic), "begin first candidate", &diagnostic) || !job ||
        !expect_status(api.begin(engine, source, &other, &diagnostic), BC_BUSY, "second job while busy") || other ||
        !report(api.step(engine, job, &progress, &diagnostic), "initial compile step", &diagnostic) ||
        progress.kind != BC_COMPILE_PENDING || progress.program ||
        !report(api.cancel(engine, job), "cancel candidate", NULL) ||
        !expect_status(api.cancel(engine, job), BC_INVALID_HANDLE, "cancel stale token"))
        goto cleanup;
    job = 0;
    if (!report(api.begin(engine, source, &job, &diagnostic), "begin replacement", &diagnostic)) goto cleanup;
    memset(candidate_source, 0, sizeof(candidate_source));
    bc_event old_step = {.struct_size = sizeof(old_step)};
    if (!report(bc_step(old_request, 1, &old_step), "step old request during compilation", NULL) ||
        old_step.kind != BC_YIELD ||
        !drain_compile(&api, engine, &job, &candidate, &diagnostic) ||
        !report(bc_program_release(engine, active), "release retired Program", NULL)) goto cleanup;
    active = 0;
    if (!report(bc_instance_create(engine, candidate, (bc_slice){&input,1}, run, &new_request, &diagnostic),
                "start replacement request", &diagnostic) ||
        !drive_rule(new_request, BC_DONE, 88) || !drive_rule(old_request, BC_DONE, 77))
        goto cleanup;
    passed = 1;
cleanup:
    if (job) passed &= report(api.cancel(engine, job), "cancel the remaining job", NULL);
    if (new_request) passed &= report(bc_instance_destroy(new_request), "destroy new request", NULL);
    if (old_request) passed &= report(bc_instance_destroy(old_request), "destroy old request", NULL);
    if (candidate) passed &= report(bc_program_release(engine, candidate), "release candidate", NULL);
    if (active) passed &= report(bc_program_release(engine, active), "release active handle", NULL);
    if (engine) passed &= report(bc_engine_destroy(engine), "destroy engine", NULL);
    if (passed) puts("PASS staged replacement: snapshot, cancellation, old 77 and new 88");
    return passed;
}

int main(int argc, char **argv) {
    const int replace = argc == 4 && !strcmp(argv[1], "replace");
    const int staged = argc == 4 && !strcmp(argv[1], "staged");
    if (!replace && !staged && (argc != 2 || (strcmp(argv[1], "bytes") && strcmp(argv[1], "host")))) {
        fputs("usage: sdk-host bytes|host or sdk-host replace|staged POLICY RUN\n", stderr);
        return EXIT_FAILURE;
    }
    bc_abi_info abi = {0};
    if (!report(bc_get_abi_info_v2(BC_ABI_REVISION, sizeof(abi), &abi), "bc_get_abi_info_v2", NULL) ||
        abi.struct_size != sizeof(abi) || abi.abi_revision != BC_ABI_REVISION || abi.pointer_bits != 64 ||
        abi.slice_size != sizeof(bc_slice) || abi.source_size != sizeof(bc_source) ||
        abi.diagnostic_size != sizeof(bc_diagnostic) || abi.event_size != sizeof(bc_event) ||
        abi.entry_info_size != sizeof(bc_entry_info)) return EXIT_FAILURE;
    if (replace) return replace_rule(argv[2], argv[3]) ? EXIT_SUCCESS : EXIT_FAILURE;
    if (staged) return staged_replace(argv[2], argv[3]) ? EXIT_SUCCESS : EXIT_FAILURE;
    const int host = !strcmp(argv[1], "host");
    uint8_t policy_bytes[4096], run_bytes[4096];
    const bc_slice policy = read_fixture(host ? "examples/policy-host.json" : "examples/policy-output.json",
        policy_bytes, sizeof(policy_bytes));
    const bc_slice config = read_fixture(host ? "examples/run-host.json" : "examples/run-output.json",
        run_bytes, sizeof(run_bytes));
    if (!policy.len || !config.len) {
        fputs("Could not read example policy and run configuration\n", stderr);
        return EXIT_FAILURE;
    }
    const bc_source source = {TEXT("main"), host ? TEXT(host_source) : TEXT(bytes_source)};
    const bc_slice imports = host ? TEXT(catalog) : (bc_slice){0};
    const bc_slice input = host ? (bc_slice){0} : (bc_slice){binary, sizeof(binary)};
    bc_handle engine = 0, program = 0, instance = 0;
    bc_diagnostic diagnostic = {.struct_size = sizeof(diagnostic)};
    int passed = report(bc_engine_create(BC_ABI_REVISION, policy, &engine, &diagnostic),
            "bc_engine_create", &diagnostic) &&
        report(bc_compile(engine, &source, 1, imports, &program, &diagnostic), "bc_compile", &diagnostic) &&
        report(bc_instance_create(engine, program, input, config, &instance, &diagnostic),
            "bc_instance_create", &diagnostic) && drive(instance, host);
    if (instance) passed &= report(bc_instance_destroy(instance), "bc_instance_destroy", NULL);
    if (program) passed &= report(bc_program_release(engine, program), "bc_program_release", NULL);
    if (engine) passed &= report(bc_engine_destroy(engine), "bc_engine_destroy", NULL);
    if (!passed) return EXIT_FAILURE;
    puts(host ? "PASS host: 77" : "PASS bytes: 77 (41 00)");
    return EXIT_SUCCESS;
}
