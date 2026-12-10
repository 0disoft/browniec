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
typedef uint32_t (BC_CALL *project_compile_query)(uint32_t, uint32_t, bc_project_compile_session_api *);
typedef uint32_t (BC_CALL *deferred_compile_query)(uint32_t, uint32_t, bc_project_compile_session_api_v2 *);
typedef uint32_t (BC_CALL *compile_step)(bc_handle, uint64_t, bc_compile_progress *, bc_diagnostic *);
#ifdef _WIN32
static FARPROC find_session_api(const char *name) {
#else
static void *find_session_api(const char *name) {
#endif
#ifdef _WIN32
    HMODULE library;
    if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS|GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                            (LPCWSTR)bc_engine_create, &library)) return NULL;
    return GetProcAddress(library, name);
#else
    return dlsym(RTLD_DEFAULT, name);
#endif
}

static int drain_compile(compile_step step, bc_handle engine, uint64_t *job,
                         bc_handle *candidate, bc_diagnostic *diagnostic, unsigned max_steps) {
    bc_compile_progress progress = {.struct_size = sizeof(progress)};
    for (unsigned i = 0; i < max_steps; ++i) {
        uint64_t previous = progress.batches;
        uint32_t status = step(engine, *job, &progress, diagnostic);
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
    const compile_query query = (compile_query)find_session_api("bc_get_compile_session_api_v1");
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
        !drain_compile(api.step, engine, &job, &candidate, &diagnostic, 8192) ||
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

static int staged_project(const char *policy_path, const char *run_path) {
    const project_compile_query query =
        (project_compile_query)find_session_api("bc_get_project_compile_session_api_v1");
    bc_project_compile_session_api api = {0};
    if (!query || query(BC_PROJECT_COMPILE_SESSION_REVISION, sizeof(api), &api) != BC_OK ||
        api.struct_size != sizeof(api) || api.revision != BC_PROJECT_COMPILE_SESSION_REVISION ||
        api.max_source_bytes != 16384 || api.max_source_files != 16 || api.max_file_bytes != 4096 ||
        api.reserved || !api.begin || !api.step || !api.cancel ||
        query(2, sizeof(api), NULL) != BC_ABI_MISMATCH ||
        query(api.revision, sizeof(api)-1, NULL) != BC_ABI_MISMATCH) return 0;

    uint8_t policy_bytes[4096], run_bytes[4096];
    const bc_slice policy = read_fixture(policy_path, policy_bytes, sizeof(policy_bytes));
    const bc_slice run = read_fixture(run_path, run_bytes, sizeof(run_bytes));
    const bc_slice old_source = TEXT("module main;pub fn i32 main(){return 77;}");
    const bc_slice module = TEXT("app"), function = TEXT("solve");
    const uint8_t one = 1;
    const unsigned max_steps = 16384;
    char names[16][8];
    uint8_t text[16][4096];
    bc_source rows[16];
    memset(text, ' ', sizeof(text));
    for (unsigned i = 0; i < 16; ++i) {
        if (i == 0) {
            memcpy(names[i], "app", sizeof("app"));
        } else {
            const int named = snprintf(names[i], sizeof(names[i]), "lib%u", i);
            if (named <= 0 || (size_t)named >= sizeof(names[i])) return 0;
        }
        char code[128];
        const int length = i == 0
            ? snprintf(code, sizeof(code),
                "module app;import lib1 as rule;pub fn i32 solve(ref u8[] data){return rule::value();}")
            : snprintf(code, sizeof(code), "module %s;pub fn i32 value(){return 88;}", names[i]);
        if (length <= 0 || (size_t)length >= sizeof(code)) return 0;
        memcpy(text[i], code, (size_t)length);
        const size_t bytes = i == 0 ? 4096 : i <= 12 ? 768 : 1024;
        rows[i] = (bc_source){{(const uint8_t *)names[i], strlen(names[i])},{text[i],bytes}};
    }
    bc_diagnostic diagnostic = {.struct_size = sizeof(diagnostic)};
    bc_compile_progress progress = {.struct_size = sizeof(progress)};
    bc_handle engine = 0, active = 0, candidate = 0, request = 0;
    uint64_t job = 0;
    int passed = 0;
    if (!report(bc_engine_create(BC_ABI_REVISION, policy, &engine, &diagnostic), "create project engine", &diagnostic) ||
        !report(load_rule(engine, old_source, &active), "load original rule", NULL)) goto cleanup;
    rows[15].source_utf8.len++;
    if (!expect_status(api.begin(engine, rows, 16, module, function, &job, &diagnostic), BC_RESOURCE_LIMIT,
                       "reject 16385 project bytes") ||
        !expect_status(api.begin(engine, rows, 17, module, function, &job, &diagnostic), BC_RESOURCE_LIMIT,
                       "reject 17 sources") || job) goto cleanup;
    rows[15].source_utf8.len--;
    bc_source too_long = rows[0];
    too_long.source_utf8.len = 4097;
    if (!expect_status(api.begin(engine, &too_long, 1, module, function, &job, &diagnostic), BC_RESOURCE_LIMIT,
                       "reject 4097 bytes in one file") || job) goto cleanup;
    const bc_source saved = rows[15];
    rows[15].source_utf8 = TEXT("module lib15;pub fn i32 value(){return 8+8;}");
    if (!expect_status(api.begin(engine, rows, 16, module, function, &job, &diagnostic), BC_POLICY_ERROR,
                       "reject wider project syntax") || job || diagnostic.source_index != 15) goto cleanup;
    rows[15] = saved;
    const bc_source valid_helper = rows[1];
    rows[1].source_utf8 = TEXT("module lib1;pub fn i32 value(){return 2147483648;}");
    if (!report(api.begin(engine, rows, 16, module, function, &job, &diagnostic), "begin range-error candidate", &diagnostic))
        goto cleanup;
    for (unsigned i = 0; i < max_steps && job; ++i) {
        const uint32_t status = api.step(engine, job, &progress, &diagnostic);
        if (progress.kind == BC_COMPILE_FAILED) {
            job = 0;
            if (status != BC_COMPILE_ERROR || progress.program || diagnostic.source_index != 1 ||
                !diagnostic.byte_start || diagnostic.byte_end <= diagnostic.byte_start) goto cleanup;
        } else if (status != BC_OK || progress.kind != BC_COMPILE_PENDING || progress.program) {
            goto cleanup;
        }
    }
    if (job) goto cleanup;
    rows[1] = valid_helper;
    if (!report(api.begin(engine, rows, 16, module, function, &job, &diagnostic), "begin project candidate", &diagnostic) ||
        !report(api.step(engine, job, &progress, &diagnostic), "first project step", &diagnostic) ||
        progress.kind != BC_COMPILE_PENDING || progress.program ||
        !report(api.cancel(engine, job), "cancel project candidate", NULL)) goto cleanup;
    job = 0;
    if (!report(api.begin(engine, rows, 16, module, function, &job, &diagnostic), "stage replacement project", &diagnostic))
        goto cleanup;
    memset(text, 0, sizeof(text));
    if (!drain_compile(api.step, engine, &job, &candidate, &diagnostic, max_steps) ||
        !report(bc_instance_create(engine, candidate, (bc_slice){&one,1}, run, &request, &diagnostic),
                "run project entry", &diagnostic) || !drive_rule(request, BC_DONE, 88)) goto cleanup;
    passed = 1;
cleanup:
    if (job) passed &= report(api.cancel(engine, job), "cancel remaining project job", NULL);
    if (request) passed &= report(bc_instance_destroy(request), "destroy project request", NULL);
    if (candidate) passed &= report(bc_program_release(engine, candidate), "release project candidate", NULL);
    if (active) passed &= report(bc_program_release(engine, active), "release original rule", NULL);
    if (engine) passed &= report(bc_engine_destroy(engine), "destroy project engine", NULL);
    if (passed) puts("PASS staged project: 16 sources and 16384 bytes, cancellation, snapshot and cross-module result 88");
    return passed;
}

static int staged_deferred(const char *policy_path, const char *run_path, const char *old_run_path) {
    const deferred_compile_query query =
        (deferred_compile_query)find_session_api("bc_get_project_compile_session_api_v2");
    const project_compile_query legacy =
        (project_compile_query)find_session_api("bc_get_project_compile_session_api_v1");
    bc_project_compile_session_api_v2 api = {0};
    bc_project_compile_session_api v1 = {0};
    if (!query || !legacy || query(1, sizeof(api), NULL) != BC_ABI_MISMATCH ||
        query(2, sizeof(api)-1, NULL) != BC_ABI_MISMATCH ||
        query(2, sizeof(api), NULL) != BC_BAD_ARGUMENT ||
        query(2, sizeof(api), &api) != BC_OK || legacy(1, sizeof(v1), &v1) != BC_OK ||
        api.struct_size != sizeof(api) || api.revision != 2 || api.reserved ||
        api.max_source_bytes != 16384 || api.max_source_files != 16 || api.max_file_bytes != 4096 ||
        !api.begin || !api.step || !api.cancel) return 0;

    uint8_t policy_bytes[4096], run_bytes[4096], old_run_bytes[4096], main_bytes[4096];
    const bc_slice policy = read_fixture(policy_path, policy_bytes, sizeof(policy_bytes));
    const bc_slice run = read_fixture(run_path, run_bytes, sizeof(run_bytes));
    const bc_slice old_run = read_fixture(old_run_path, old_run_bytes, sizeof(old_run_bytes));
    const bc_slice module = TEXT("app"), function = TEXT("solve");
    const bc_slice first = TEXT("module main;pub fn i32 main(){return 77;}");
    const bc_slice second = TEXT("module app;import lib as rule;pub fn i32 solve(ref u8[] data){return rule::value();}");
    const bc_slice helper = TEXT("module lib;pub fn i32 value(){return 88;}");
    const bc_slice rejected = TEXT("module lib;pub fn i32 value(){while(false){}return 88;}");
    const uint8_t input = 1;
    bc_source rows[16] = {{module, {main_bytes, sizeof(main_bytes)}}, {TEXT("lib"), helper}};
    const bc_diagnostic empty_diagnostic = {.struct_size = sizeof(bc_diagnostic)};
    bc_diagnostic diagnostic = empty_diagnostic, legacy_diagnostic = empty_diagnostic;
    bc_compile_progress progress = {.struct_size = sizeof(progress)};
    bc_project_compile_work work = {.struct_size = sizeof(work)};
    bc_handle engine = 0, active = 0, candidate = 0, instance = 0;
    uint64_t job = 0, legacy_job = 0;
    int passed = 0;
    if (!report(bc_engine_create(BC_ABI_REVISION, policy, &engine, &diagnostic), "create deferred engine", &diagnostic) ||
        !report(load_rule(engine, first, &active), "load active rule", NULL)) goto cleanup;
    memset(main_bytes, ' ', sizeof(main_bytes));
    memcpy(main_bytes, second.data, second.len);
    rows[1].source_utf8 = rejected;
    if (!expect_status(v1.begin(engine, rows, 2, module, function, &legacy_job, &legacy_diagnostic),
                       BC_POLICY_ERROR, "eligibility rejected by v1 begin") || legacy_job ||
        !report(api.begin(engine, rows, 2, module, function, &job, &diagnostic), "register syntax for later check", &diagnostic) ||
        !report(api.step(engine, job, &progress, &work, &diagnostic), "first eligibility", &diagnostic) ||
        work.phase != BC_PROJECT_COMPILE_ELIGIBILITY || progress.kind != BC_COMPILE_PENDING) goto cleanup;
    uint32_t status = api.step(engine, job, &progress, &work, &diagnostic);
    if (progress.kind == BC_COMPILE_FAILED) job = 0;
    if (!expect_status(status, BC_POLICY_ERROR, "eligibility rejected by v2 step") || job || progress.program ||
        diagnostic.source_index != legacy_diagnostic.source_index ||
        diagnostic.byte_start != legacy_diagnostic.byte_start || diagnostic.byte_end != legacy_diagnostic.byte_end)
        goto cleanup;

    rows[1].source_utf8 = helper;
    for (unsigned phase = BC_PROJECT_COMPILE_ELIGIBILITY; phase <= BC_PROJECT_COMPILE_LOWER; ++phase) {
        if (!report(api.begin(engine, rows, 2, module, function, &job, &diagnostic), "register cancellable project", &diagnostic))
            goto cleanup;
        for (unsigned step = 0;; ++step) {
            if (step == 12 || !report(api.step(engine, job, &progress, &work, &diagnostic), "step to cancellation phase", &diagnostic) ||
                progress.kind != BC_COMPILE_PENDING || progress.program) goto cleanup;
            if (work.phase == phase) break;
        }
        if (!report(api.cancel(engine, job), "cancel prepared project", NULL) ||
            !expect_status(api.step(engine, job, &progress, &work, &diagnostic), BC_INVALID_HANDLE, "cancelled token is stale"))
            goto cleanup;
        job = 0;
    }

    /* Exercise the full source limit without multiplying the phase tests. */
    uint8_t libraries[15][1024];
    char names[15][8];
    memset(libraries, ' ', sizeof(libraries));
    for (unsigned row = 0; row < 15; ++row) {
        if (!row) {
            memcpy(names[row], "lib", sizeof("lib"));
            memcpy(libraries[row], helper.data, helper.len);
        } else {
            char code[96];
            const int named = snprintf(names[row], sizeof(names[row]), "lib%u", row);
            const int length = snprintf(code, sizeof(code), "module %s;pub fn i32 value(){return 88;}", names[row]);
            if (named <= 0 || (size_t)named >= sizeof(names[row]) ||
                length <= 0 || (size_t)length >= sizeof(code)) goto cleanup;
            memcpy(libraries[row], code, (size_t)length);
        }
        rows[row+1] = (bc_source){{(const uint8_t *)names[row], strlen(names[row])},
                                  {libraries[row], row < 12 ? 768 : 1024}};
    }
    if (!report(api.begin(engine, rows, 16, module, function, &job, &diagnostic), "register final deferred project", &diagnostic))
        goto cleanup;
    memset(main_bytes, 0, sizeof(main_bytes));
    memset(libraries, 0, sizeof(libraries));
    memset(names, 0, sizeof(names));
    memset(rows, 0, sizeof(rows));
    unsigned phase_calls[BC_PROJECT_COMPILE_LOWER] = {0};
    progress.batches = 0;
    for (unsigned i = 0; i < 16384; ++i) {
        const uint64_t previous = progress.batches;
        status = api.step(engine, job, &progress, &work, &diagnostic);
        if (progress.kind == BC_COMPILE_FAILED) job = 0;
        if (!report(status, "step deferred project", &diagnostic) || progress.batches < previous ||
            progress.batches - previous > 1 || work.phase < 1 || work.phase > BC_PROJECT_COMPILE_LOWER ||
            !work.metadata_bound || work.metadata_bound > 4096 || work.read_bytes_bound > 266240 ||
            work.copied_bytes_bound > 256 || work.reserved) goto cleanup;
        ++phase_calls[work.phase-1u];
        if (progress.kind == BC_COMPILE_READY) {candidate = progress.program; job = 0; break;}
        if (progress.kind != BC_COMPILE_PENDING || progress.program) goto cleanup;
    }
    if (!candidate || phase_calls[0] != 16 || phase_calls[1] != 16 || phase_calls[2] != 1 ||
        phase_calls[3] != 16 || phase_calls[4] != 1 || !phase_calls[5] ||
        !report(bc_instance_create(engine, candidate, (bc_slice){&input,1}, run, &instance, &diagnostic),
                "execute staged cross-module rule", &diagnostic) || !drive_rule(instance, BC_DONE, 88)) goto cleanup;
    if (!report(bc_instance_destroy(instance), "destroy candidate invocation", NULL)) goto cleanup;
    instance = 0;
    if (!report(bc_instance_create(engine, active, (bc_slice){0}, old_run, &instance, &diagnostic),
                "run original program after cancellations", &diagnostic) || !drive_rule(instance, BC_DONE, 77)) goto cleanup;
    passed = 1;
cleanup:
    if (job) passed &= report(api.cancel(engine, job), "cancel remaining deferred job", NULL);
    if (legacy_job) passed &= report(v1.cancel(engine, legacy_job), "cancel unexpected v1 job", NULL);
    if (instance) passed &= report(bc_instance_destroy(instance), "destroy deferred invocation", NULL);
    if (candidate) passed &= report(bc_program_release(engine, candidate), "release deferred candidate", NULL);
    if (active) passed &= report(bc_program_release(engine, active), "release original program", NULL);
    if (engine) passed &= report(bc_engine_destroy(engine), "destroy deferred engine", NULL);
    if (passed) puts("PASS deferred project: bounds at 16 files and 16384 bytes, cancellation, snapshot, and v1 error timing");
    return passed;
}

static int same_span(const bc_diagnostic *a, const bc_diagnostic *b) {
    return a->code == b->code && a->source_index == b->source_index &&
        a->byte_start == b->byte_start && a->byte_end == b->byte_end;
}

#ifdef BC_PROJECT_COMPILE_SESSION_REVISION_V3
static int measured_rule(bc_handle instance, int mixed, bc_event *done) {
    const uint32_t sizes[] = {1, 7, 2, 64};
    for (unsigned i = 0; i < 4096; ++i) {
        bc_event event = {.struct_size = sizeof(event)};
        const uint32_t quantum = mixed ? sizes[i % 4] : 1;
        if (!report(bc_step(instance, quantum, &event), "step measured program", NULL)) return 0;
        if (event.kind == BC_YIELD) continue;
        if (event.kind != BC_DONE || event.return_i32 != 88 || event.trap_code || event.payload.len) return 0;
        *done = event;
        return 1;
    }
    return 0;
}

static int measured_deferred(const char *policy_path, const char *run_path) {
    typedef uint32_t (BC_CALL *query_type)(uint32_t, uint32_t, bc_project_compile_session_api_v3 *);
    const query_type query = (query_type)find_session_api("bc_get_project_compile_session_api_v3");
    bc_project_compile_session_api_v3 api = {0};
    if (!query || query(2, sizeof(api), NULL) != BC_ABI_MISMATCH ||
        query(3, sizeof(api)-1, NULL) != BC_ABI_MISMATCH || query(3, sizeof(api), &api) != BC_OK ||
        api.revision != 3 || api.struct_size != sizeof(api) || api.max_source_files != 16 ||
        api.max_source_bytes != 16384 || api.max_file_bytes != 4096 || api.reserved) return 0;
    uint8_t policy_bytes[4096], run_bytes[4096], sources[16][4096];
    char names[16][8];
    bc_source rows[16];
    const bc_slice policy = read_fixture(policy_path, policy_bytes, sizeof(policy_bytes));
    const bc_slice run = read_fixture(run_path, run_bytes, sizeof(run_bytes));
    const bc_slice module = TEXT("app"), function = TEXT("solve");
    static const char body[] = "let i32 a=1+2;let i32 b=a+2;let i32 c=b+3;let i32 d=c+4;"
        "let i32 e=d+5;let i32 f=e+6;let i32 g=f+7;let i32 h=g+8;";
    for (unsigned i = 0; i < 16; ++i) {
        char code[512];
        int named = i ? snprintf(names[i], sizeof(names[i]), "lib%u", i) :
                        snprintf(names[i], sizeof(names[i]), "app");
        int length = i ? snprintf(code, sizeof(code),
            "module %s;pub fn i32 value(){return 88;}", names[i]) :
            snprintf(code, sizeof(code), "module app;import lib1 as rule;"
            "pub fn i32 solve(ref u8[] data){%s if(data[0] as i32>=1){return rule::value();}else{return h-1;}}", body);
        size_t limit = i == 0 ? 4096 : i == 1 ? 822 : 819;
        if (named < 1 || (size_t)named >= sizeof(names[i]) || length < 1 || (size_t)length >= sizeof(code)) return 0;
        memset(sources[i], ' ', limit);
        memcpy(sources[i], code, (size_t)length);
        rows[i] = (bc_source){{(const uint8_t *)names[i], (size_t)named}, {sources[i], limit}};
    }
    const bc_compile_step_work empty_work = {.struct_size = sizeof(bc_compile_step_work)};
    bc_compile_step_work maxima[BC_COMPILE_CLEANUP+1] = {0};
    unsigned reached[BC_COMPILE_CLEANUP+1] = {0};
    unsigned first[BC_COMPILE_CLEANUP+1] = {0};
    bc_compile_progress progress = {.struct_size = sizeof(progress)};
    bc_diagnostic diagnostic = {.struct_size = sizeof(diagnostic)};
    bc_handle engine = 0, candidate = 0, instance = 0;
    uint64_t job = 0;
    int passed = 0;
    const uint8_t input = 1;
    if (!report(bc_engine_create(BC_ABI_REVISION, policy, &engine, &diagnostic), "create measured engine", &diagnostic) ||
        !report(api.begin(engine, rows, 16, module, function, &job, &diagnostic), "register measured project", &diagnostic))
        goto cleanup;
    for (unsigned i = 0; i < 16384; ++i) {
        bc_compile_step_work work = empty_work;
        const uint64_t batches = progress.batches;
        uint32_t status = api.step(engine, job, &progress, &work, &diagnostic);
        if (progress.kind == BC_COMPILE_READY) {candidate = progress.program; job = 0;}
        if (progress.kind == BC_COMPILE_FAILED) job = 0;
        if (!report(status, "measure staged project", &diagnostic) ||
            work.phase < 1 || work.phase >= BC_COMPILE_CLEANUP || work.phase == BC_PROJECT_COMPILE_LOWER ||
            progress.batches < batches || progress.batches-batches > 1 || work.reserved ||
            work.metadata_bound > 4096 || work.preparation_read_bytes_bound > 266240 ||
            work.preparation_copy_bytes_bound > 256 || work.heap_requests > 8 ||
            work.heap_requested_bytes > 2097152 || work.heap_releases > 40 ||
            work.bridge_copied_bytes > 32768 || work.bridge_cleared_bytes > 4096) goto cleanup;
        if (!reached[work.phase]++) first[work.phase] = i;
#define RECORD_MAX(field) if (work.field > maxima[work.phase].field) maxima[work.phase].field = work.field
        RECORD_MAX(heap_requests); RECORD_MAX(heap_requested_bytes); RECORD_MAX(heap_releases);
        RECORD_MAX(bridge_copied_bytes); RECORD_MAX(bridge_cleared_bytes); RECORD_MAX(elapsed_ns);
#undef RECORD_MAX
        if (candidate) break;
        if (progress.kind != BC_COMPILE_PENDING || progress.program) goto cleanup;
    }
    bc_event fixed = {0}, mixed = {0};
    if (!candidate || reached[1] != 16 || reached[2] != 16 || reached[3] != 1 || reached[4] != 16 || reached[5] != 1 ||
        !maxima[BC_COMPILE_INITIALIZE].heap_requests || maxima[BC_COMPILE_INITIALIZE].bridge_cleared_bytes != 4096 ||
        !reached[BC_COMPILE_VERIFY] || !reached[BC_COMPILE_IMAGE] || !reached[BC_COMPILE_BODY] ||
        reached[BC_COMPILE_PUBLISH] != 1 || !maxima[BC_COMPILE_IMAGE].bridge_copied_bytes ||
        !report(bc_instance_create(engine, candidate, (bc_slice){&input,1}, run, &instance, &diagnostic),
                "execute measured program", &diagnostic) || !measured_rule(instance, 0, &fixed) ||
        !report(bc_instance_destroy(instance), "destroy fixed-quantum invocation", NULL)) goto cleanup;
    instance = 0;
    for (unsigned phase = 1; phase < BC_COMPILE_CLEANUP; ++phase) {
        if (!reached[phase]) continue;
        if (!report(api.begin(engine, rows, 16, module, function, &job, &diagnostic), "register cancellation probe", &diagnostic))
            goto cleanup;
        for (unsigned i = 0; i < first[phase]; ++i) {
            bc_compile_step_work work = empty_work;
            if (!report(api.step(engine, job, &progress, &work, &diagnostic), "approach cancellation boundary", &diagnostic) ||
                progress.kind != BC_COMPILE_PENDING) goto cleanup;
        }
        bc_compile_step_work cleanup_work = empty_work;
        if (!report(api.cancel(engine, job, &cleanup_work), "measure cancellation", NULL)) goto cleanup;
        uint64_t stale = job;
        job = 0;
        uint8_t saved_work[sizeof(cleanup_work)];
        memcpy(saved_work, &cleanup_work, sizeof(saved_work));
        if (cleanup_work.phase != BC_COMPILE_CLEANUP || cleanup_work.heap_requests || cleanup_work.heap_releases > 40 ||
            cleanup_work.bridge_copied_bytes || cleanup_work.bridge_cleared_bytes ||
            api.step(engine, stale, &progress, &cleanup_work, &diagnostic) != BC_INVALID_HANDLE ||
            memcmp(saved_work, &cleanup_work, sizeof(saved_work))) goto cleanup;
    }
    if (!report(bc_instance_create(engine, candidate, (bc_slice){&input,1}, run, &instance, &diagnostic),
                "reuse published program after cancellation", &diagnostic) ||
        !measured_rule(instance, 1, &mixed) || fixed.fuel_used != mixed.fuel_used) goto cleanup;
    for (unsigned phase = 1; phase < BC_COMPILE_CLEANUP; ++phase) {
        if (!reached[phase]) continue;
        printf("compile phase %u, calls %u, heap %llu/%llu bytes, releases %llu, copy %llu, clear %llu, max %llu ns\n",
               phase, reached[phase], (unsigned long long)maxima[phase].heap_requests,
               (unsigned long long)maxima[phase].heap_requested_bytes, (unsigned long long)maxima[phase].heap_releases,
               (unsigned long long)maxima[phase].bridge_copied_bytes, (unsigned long long)maxima[phase].bridge_cleared_bytes,
               (unsigned long long)maxima[phase].elapsed_ns);
    }
    passed = 1;
cleanup:
    if (job) {bc_compile_step_work work = empty_work; passed &= report(api.cancel(engine, job, &work), "cancel remaining probe", NULL);}
    if (instance) passed &= report(bc_instance_destroy(instance), "destroy probe invocation", NULL);
    if (candidate) passed &= report(bc_program_release(engine, candidate), "release measured program", NULL);
    if (engine) passed &= report(bc_engine_destroy(engine), "destroy measured engine", NULL);
    if (passed) puts("PASS measured deferred project at 16 files and 16384 bytes, including cancellation boundaries");
    return passed;
}
#endif

static int rule_event(bc_handle engine, bc_handle program, bc_slice run, uint8_t input, bc_event *event) {
    bc_diagnostic diagnostic = {.struct_size = sizeof(diagnostic)};
    bc_handle instance = 0;
    if (!report(bc_instance_create(engine, program, (bc_slice){&input, 1}, run, &instance, &diagnostic),
                "start scalar rule", &diagnostic)) return 0;
    int passed = 0;
    for (unsigned i = 0; i < 4096; ++i) {
        if (!report(bc_step(instance, 1, event), "step scalar rule", NULL)) break;
        if (event->kind != BC_YIELD) {passed = 1; break;}
    }
    return report(bc_instance_destroy(instance), "destroy scalar rule", NULL) && passed;
}

#define SCALAR_RULE_HEADER "module main;pub fn i32 main(ref u8[] data){"
static int staged_scalar_rules(const char *policy_path, const char *run_path) {
    const deferred_compile_query query =
        (deferred_compile_query)find_session_api("bc_get_project_compile_session_api_v2");
    const project_compile_query legacy =
        (project_compile_query)find_session_api("bc_get_project_compile_session_api_v1");
    bc_project_compile_session_api_v2 api = {0};
    bc_project_compile_session_api v1 = {0};
    if (!query || !legacy || query(2, sizeof(api), &api) != BC_OK || legacy(1, sizeof(v1), &v1) != BC_OK)
        return 0;
    uint8_t policy_bytes[4096], run_bytes[4096];
    const bc_slice policy = read_fixture(policy_path, policy_bytes, sizeof(policy_bytes));
    const bc_slice run = read_fixture(run_path, run_bytes, sizeof(run_bytes));
    const bc_slice name = TEXT("main");
    const bc_slice valid = TEXT(SCALAR_RULE_HEADER
        "let i32 raw=data[0] as i32;let i32 a=raw+3;let i32 b=a*2;"
        "let i32 c=60/raw;let i32 d=c-1;let i32 e=-2;let i32 f=1;let i32 g=2;"
        "if(raw>=5){return b+d;}else{return f+e;}}");
    const bc_slice invalid[] = {
        TEXT(SCALAR_RULE_HEADER "let i32 a=missing+1;return another;}"),
        TEXT(SCALAR_RULE_HEADER "let i32 a=2147483648;return missing;}"),
        TEXT(SCALAR_RULE_HEADER "if(1<2){return bad;}else{return missing;}}"),
    };
    const bc_slice out_of_profile[] = {
        TEXT(SCALAR_RULE_HEADER "return 1+2+3;}"),
        TEXT(SCALAR_RULE_HEADER "if(1<2){return 1;}}"),
        TEXT(SCALAR_RULE_HEADER
             "let i32 a=0;let i32 b=0;let i32 c=0;let i32 d=0;let i32 e=0;"
             "let i32 f=0;let i32 g=0;let i32 h=0;let i32 i=0;return 1;}"),
    };
    const uint8_t inputs[] = {0, 2, 5, 7};
    const int32_t returns[] = {0, -1, 27, 27};
    const bc_diagnostic empty = {.struct_size = sizeof(bc_diagnostic)};
    bc_diagnostic diagnostic = empty, synchronous = empty;
    bc_compile_progress progress = {.struct_size = sizeof(progress)};
    bc_project_compile_work work = {.struct_size = sizeof(work)};
    bc_handle engine = 0, baseline = 0, candidate = 0;
    uint64_t job = 0, v1_job = 0;
    int passed = 0;
    bc_source source = {name, valid};
    if (!report(bc_engine_create(BC_ABI_REVISION, policy, &engine, &diagnostic), "create scalar rule Engine", &diagnostic) ||
        !expect_status(v1.begin(engine, &source, 1, name, name, &v1_job, &diagnostic),
                       BC_POLICY_ERROR, "v1 still rejects local declarations") || v1_job ||
        !report(bc_compile(engine, &source, 1, (bc_slice){0}, &baseline, &diagnostic),
                "compile baseline scalar rule", &diagnostic)) goto cleanup;
    const uint32_t total = 1 + sizeof(invalid)/sizeof(invalid[0]) + sizeof(out_of_profile)/sizeof(out_of_profile[0]);
    for (uint32_t rule = 0; rule < total; ++rule) {
        uint32_t expected = BC_OK;
        if (rule && rule <= sizeof(invalid)/sizeof(invalid[0])) {
            source.source_utf8 = invalid[rule-1];
            expected = BC_COMPILE_ERROR;
            if (!expect_status(bc_compile(engine, &source, 1, (bc_slice){0}, &candidate, &synchronous),
                               expected, "compile baseline invalid rule") || candidate) goto cleanup;
        } else if (rule) {
            source.source_utf8 = out_of_profile[rule-1-sizeof(invalid)/sizeof(invalid[0])];
            expected = BC_POLICY_ERROR;
        }
        if (!report(api.begin(engine, &source, 1, name, name, &job, &diagnostic),
                    "register bounded scalar rule", &diagnostic)) goto cleanup;
        progress.batches = 0;
        unsigned lowering = 0;
        for (unsigned step = 0; step < 4096; ++step) {
            const uint64_t before = progress.batches;
            const uint32_t status = api.step(engine, job, &progress, &work, &diagnostic);
            if (progress.kind == BC_COMPILE_FAILED || progress.kind == BC_COMPILE_READY) {
                job = 0;
                candidate = progress.program;
            }
            if (progress.batches < before || progress.batches-before > 1 ||
                work.metadata_bound > 4096 || work.read_bytes_bound > 266240 || work.copied_bytes_bound > 256)
                goto cleanup;
            if (work.phase == BC_PROJECT_COMPILE_LOWER) ++lowering;
            if (!job) {
                if (!expect_status(status, expected, "bounded scalar rule result")) goto cleanup;
                if (expected == BC_COMPILE_ERROR && !same_span(&diagnostic, &synchronous)) {
                    fprintf(stderr, "Rule %" PRIu32 " diagnostic differs: %s at %" PRIu32 ":%" PRIu32 "-%" PRIu32
                            ", synchronous %s at %" PRIu32 ":%" PRIu32 "-%" PRIu32 "\n",
                            rule, diagnostic.message, diagnostic.source_index, diagnostic.byte_start, diagnostic.byte_end,
                            synchronous.message, synchronous.source_index, synchronous.byte_start, synchronous.byte_end);
                    goto cleanup;
                }
                if (expected == BC_POLICY_ERROR && (work.phase != BC_PROJECT_COMPILE_ELIGIBILITY ||
                    diagnostic.source_index != 0 || !diagnostic.byte_start)) goto cleanup;
                break;
            }
            if (!report(status, "step bounded scalar rule", &diagnostic) ||
                progress.kind != BC_COMPILE_PENDING || progress.program) goto cleanup;
        }
        if (job || (expected == BC_OK && (!candidate || lowering < 2)) || (expected != BC_OK && candidate))
            goto cleanup;
        if (candidate) {
            for (size_t i = 0; i < sizeof(inputs); ++i) {
                bc_event normal = {.struct_size = sizeof(normal)}, staged = {.struct_size = sizeof(staged)};
                const uint32_t kind = i ? BC_DONE : BC_TRAP;
                if (!rule_event(engine, baseline, run, inputs[i], &normal) ||
                    !rule_event(engine, candidate, run, inputs[i], &staged) ||
                    normal.kind != kind || staged.kind != normal.kind ||
                    normal.return_i32 != returns[i] || staged.return_i32 != normal.return_i32 ||
                    !normal.fuel_used || staged.fuel_used != normal.fuel_used ||
                    staged.trap_code != normal.trap_code || !same_span(&staged.diagnostic, &normal.diagnostic)) {
                    fprintf(stderr, "Scalar rule mismatch on byte %u (kind %u/%u, result %d/%d, Fuel %" PRIu64 "/%" PRIu64 ")\n",
                            inputs[i], normal.kind, staged.kind, normal.return_i32, staged.return_i32,
                            normal.fuel_used, staged.fuel_used);
                    goto cleanup;
                }
            }
            if (!report(bc_program_release(engine, candidate), "release compiled scalar rule", NULL)) goto cleanup;
            candidate = 0;
        }
    }
    passed = 1;
cleanup:
    if (job) passed &= report(api.cancel(engine, job), "cancel scalar rule", NULL);
    if (v1_job) passed &= report(v1.cancel(engine, v1_job), "cancel unexpected v1 rule", NULL);
    if (candidate) passed &= report(bc_program_release(engine, candidate), "release candidate rule", NULL);
    if (baseline) passed &= report(bc_program_release(engine, baseline), "release baseline rule", NULL);
    if (engine) passed &= report(bc_engine_destroy(engine), "destroy scalar rule Engine", NULL);
    if (passed) puts("PASS staged scalar rules: eight locals, both branches, checked arithmetic, Fuel and first diagnostic spans");
    return passed;
}
#undef SCALAR_RULE_HEADER

int main(int argc, char **argv) {
#ifdef BC_PROJECT_COMPILE_SESSION_REVISION_V3
    if (argc == 4 && !strcmp(argv[1], "staged-measured")) {
        return measured_deferred(argv[2], argv[3]) ? EXIT_SUCCESS : EXIT_FAILURE;
    }
#endif
    const int replace = argc == 4 && !strcmp(argv[1], "replace");
    const int staged = argc == 4 && !strcmp(argv[1], "staged");
    const int project = argc == 4 && !strcmp(argv[1], "staged-project");
    const int deferred = argc == 5 && !strcmp(argv[1], "staged-deferred");
    const int scalar_rules = argc == 4 && !strcmp(argv[1], "staged-scalar-rules");
    if (!replace && !staged && !project && !deferred && !scalar_rules &&
        (argc != 2 || (strcmp(argv[1], "bytes") && strcmp(argv[1], "host")))) {
        fputs("usage: sdk-host bytes|host or sdk-host replace|staged|staged-project POLICY RUN\n"
              "       sdk-host staged-deferred POLICY PROJECT_RUN ORIGINAL_RUN\n"
              "       sdk-host staged-scalar-rules POLICY RUN\n", stderr);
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
    if (project) return staged_project(argv[2], argv[3]) ? EXIT_SUCCESS : EXIT_FAILURE;
    if (deferred) return staged_deferred(argv[2], argv[3], argv[4]) ? EXIT_SUCCESS : EXIT_FAILURE;
    if (scalar_rules) return staged_scalar_rules(argv[2], argv[3]) ? EXIT_SUCCESS : EXIT_FAILURE;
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
