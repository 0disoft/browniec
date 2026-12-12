#ifndef _WIN32
#define _POSIX_C_SOURCE 200809L
#endif
#include <assert.h>
#include <stdio.h>
#include <string.h>
#ifdef _WIN32
#include <windows.h>
#else
#include <time.h>
#endif
#ifdef BC_SCALAR_WORK_PROBE
#define BC_ABI_BOOTSTRAP_INTERNAL
#endif
#include "brownie_scalar_entry.h"

static bc_slice text(const char *value) {
    return (bc_slice){(const uint8_t *)value, strlen(value)};
}

static bc_slice read_policy_file(const char *path, uint8_t *buffer, size_t capacity) {
#ifdef _WIN32
    FILE *input = NULL;
    assert(fopen_s(&input, path, "rb") == 0);
#else
    FILE *input = fopen(path, "rb");
    assert(input);
#endif
    const size_t size = fread(buffer, 1, capacity, input);
    assert(size && size < capacity && feof(input) && !ferror(input));
    assert(fclose(input) == 0);
    return (bc_slice){buffer, size};
}

static bc_slice read_policy(uint8_t *buffer, size_t capacity) {
    return read_policy_file("policy.json", buffer, capacity);
}

static bc_slice config_entry(char *buffer, size_t capacity, const char *module, const char *function,
                            unsigned fuel, unsigned deadline) {
    const int written = snprintf(buffer, capacity,
        "{\"schema\":\"brownie.run/0.3\",\"entry\":{\"module\":\"%s\",\"function\":\"%s\"},"
        "\"requires\":[],\"grants\":[],\"limits\":{\"memory_bytes\":16777216,\"object_bytes\":4194304,"
        "\"call_frames\":32,\"input_bytes\":0,\"output_bytes\":0,\"host_request_bytes\":1,"
        "\"host_response_bytes\":1,\"host_calls\":0,\"owner_entries\":1,\"descriptor_entries\":1,"
        "\"fuel\":%u,\"deadline_ms\":%u}}", module, function, fuel, deadline);
    assert(written > 0 && (size_t)written < capacity);
    return text(buffer);
}

static bc_slice config(char *buffer, size_t capacity, unsigned fuel, unsigned deadline) {
    return config_entry(buffer, capacity, "main", "evaluate", fuel, deadline);
}

static bc_event drive(bc_handle instance) {
    bc_event event = {.struct_size = sizeof(event)};
    uint64_t previous_fuel = 0;
    for (unsigned visit = 0; visit < 256; ++visit) {
        assert(bc_step(instance, 1, &event) == BC_OK);
        assert(event.fuel_used >= previous_fuel && event.fuel_used - previous_fuel <= 2);
        assert(event.payload.data == NULL && event.payload.len == 0 && event.request_id == 0);
        if (event.kind != BC_YIELD) return event;
        previous_fuel = event.fuel_used;
    }
    assert(!"Scalar entry failed to finish");
    return event;
}

#ifdef BC_SCALAR_COMPILE_SESSION_REVISION
static void staged_scalar(bc_slice policy, const bc_scalar_entry_api *entry, bc_slice run) {
    bc_scalar_compile_session_api api = {0};
    assert(bc_get_scalar_compile_session_api_v1(2, sizeof(api), &api) == BC_ABI_MISMATCH);
    assert(bc_get_scalar_compile_session_api_v1(1, sizeof(api)-1, &api) == BC_ABI_MISMATCH);
    assert(bc_get_scalar_compile_session_api_v1(1, sizeof(api), NULL) == BC_BAD_ARGUMENT);
    assert(bc_get_scalar_compile_session_api_v1(1, sizeof(api), &api) == BC_OK);
    assert(api.revision == 1 && api.struct_size == sizeof(api) && api.max_source_bytes == 4096 && !api.reserved);
    bc_diagnostic diagnostic = {.struct_size = sizeof(diagnostic)};
    bc_handle engine = 0, original = 0, next = 0, old_instance = 0;
    assert(bc_engine_create(BC_ABI_REVISION, policy, &engine, &diagnostic) == BC_OK);
    const char *rule = "module main; fn i32 evaluate(i32 x){let i32 a=x+5;"
                       "if(a>=0){return a*2;}else{return a-2;}}";
    assert(entry->compile(engine, text(rule), &original, &diagnostic) == BC_OK);
    assert(entry->instance_create(engine, original, 7, run, &old_instance, &diagnostic) == BC_OK);
    uint8_t source[4097];
    memset(source, ' ', sizeof(source));
    memcpy(source, rule, strlen(rule));
    uint64_t token = 0;
    assert(api.begin(engine, (bc_slice){source, sizeof(source)}, &token, &diagnostic) == BC_RESOURCE_LIMIT && !token);
    assert(api.begin(engine, (bc_slice){source, sizeof(source)-1}, &token, &diagnostic) == BC_OK && token);
    memset(source, 0, sizeof(source));
    uint64_t busy = 0;
    assert(api.begin(engine, text(rule), &busy, &diagnostic) == BC_BUSY && !busy);
    assert(entry->compile(engine, text(rule), &next, &diagnostic) == BC_BUSY && !next);
    bc_compile_session_api legacy = {0};
    assert(bc_get_compile_session_api_v1(1, sizeof(legacy), &legacy) == BC_OK);
    assert(legacy.cancel(engine, token) == BC_INVALID_HANDLE);
    const bc_compile_step_work empty_work = {.struct_size = sizeof(bc_compile_step_work)};
    bc_compile_progress progress = {.struct_size = sizeof(progress)};
    bc_event old_event = {.struct_size = sizeof(old_event)};
    unsigned counts[BC_COMPILE_CLEANUP+1] = {0};
    unsigned first[BC_COMPILE_CLEANUP+1] = {0};
    for (unsigned i = 0; i < 32; ++i) {
        bc_compile_step_work work = empty_work;
        assert(api.step(engine, token, &progress, &work, &diagnostic) == BC_OK);
        assert(work.phase == BC_PROJECT_COMPILE_INDEX || work.phase == BC_COMPILE_BODY ||
               work.phase == BC_COMPILE_VERIFY || work.phase == BC_COMPILE_PUBLISH);
        if (!counts[work.phase]++) first[work.phase] = i;
        assert(progress.batches == i+1);
        if (old_event.kind != BC_DONE) assert(bc_step(old_instance, 1, &old_event) == BC_OK);
        if (progress.kind == BC_COMPILE_READY) {next = progress.program; break;}
        assert(progress.kind == BC_COMPILE_PENDING && !progress.program);
    }
    assert(next && counts[BC_PROJECT_COMPILE_INDEX] == 1 && counts[BC_COMPILE_BODY] >= 3 &&
           counts[BC_COMPILE_VERIFY] == 1 && counts[BC_COMPILE_PUBLISH] == 1);
    assert(api.cancel(engine, token) == BC_INVALID_HANDLE);
    for (unsigned i = 0; old_event.kind != BC_DONE && i < 32; ++i) {
        assert(bc_step(old_instance, 1, &old_event) == BC_OK);
    }
    assert(old_event.kind == BC_DONE && old_event.return_i32 == 24);
    assert(bc_instance_destroy(old_instance) == BC_OK);
    bc_scalar_entry_info info = {.struct_size = sizeof(info)};
    assert(entry->entry_info(engine, next, &info, &diagnostic) == BC_OK && info.parameter_kind == BC_SCALAR_I32);
    const int32_t operands[] = {7, -8, INT32_MAX};
    for (unsigned i = 0; i < sizeof(operands)/sizeof(operands[0]); ++i) {
        bc_handle a = 0, b = 0;
        assert(entry->instance_create(engine, original, operands[i], run, &a, &diagnostic) == BC_OK);
        assert(entry->instance_create(engine, next, operands[i], run, &b, &diagnostic) == BC_OK);
        const bc_event before = drive(a), after = drive(b);
        assert(before.kind == after.kind && before.return_i32 == after.return_i32 && before.fuel_used == after.fuel_used &&
               before.trap_code == after.trap_code && before.diagnostic.byte_start == after.diagnostic.byte_start &&
               before.diagnostic.byte_end == after.diagnostic.byte_end);
        assert(bc_instance_destroy(a) == BC_OK && bc_instance_destroy(b) == BC_OK);
    }
    assert(bc_program_release(engine, next) == BC_OK);
    for (unsigned phase = 1; phase < BC_COMPILE_CLEANUP; ++phase) {
        if (!counts[phase]) continue;
        assert(api.begin(engine, text(rule), &token, &diagnostic) == BC_OK);
        for (unsigned i = 0; i < first[phase]; ++i) {
            bc_compile_step_work work = empty_work;
            assert(api.step(engine, token, &progress, &work, &diagnostic) == BC_OK);
            assert(progress.kind == BC_COMPILE_PENDING && !progress.program);
        }
        assert(api.cancel(engine, token) == BC_OK && api.cancel(engine, token) == BC_INVALID_HANDLE);
    }
    const bc_slice invalid = text("module main; fn i32 evaluate(i32 x){return missing;}");
    bc_diagnostic expected = {.struct_size = sizeof(expected)};
    uint32_t status = entry->compile(engine, invalid, &next, &expected);
    assert(status == BC_COMPILE_ERROR && !next);
    assert(api.begin(engine, invalid, &token, &diagnostic) == BC_OK);
    for (unsigned i = 0; i < 3; ++i) {
        bc_compile_step_work work = empty_work;
        status = api.step(engine, token, &progress, &work, &diagnostic);
        if (status != BC_OK) break;
    }
    assert(status == BC_COMPILE_ERROR && progress.kind == BC_COMPILE_FAILED && !progress.program &&
           diagnostic.source_index == expected.source_index && diagnostic.byte_start == expected.byte_start &&
           diagnostic.byte_end == expected.byte_end && api.cancel(engine, token) == BC_INVALID_HANDLE);
    assert(entry->instance_create(engine, original, 7, run, &old_instance, &diagnostic) == BC_OK);
    const bc_event kept = drive(old_instance);
    assert(kept.kind == BC_DONE && kept.return_i32 == 24);
    assert(bc_instance_destroy(old_instance) == BC_OK);
    assert(bc_program_release(engine, original) == BC_OK && bc_engine_destroy(engine) == BC_OK);
    puts("PASS staged i32 entry: snapshot, statement steps, matching diagnostics and Fuel, cancellation and replacement");
}
#endif

#ifdef BC_SCALAR_PROJECT_COMPILE_SESSION_REVISION
static void staged_scalar_project(bc_slice policy, const bc_scalar_entry_api *entry, bc_slice legacy_run, int metered) {
    bc_scalar_project_compile_session_api api = {0};
    assert(bc_get_scalar_project_compile_session_api_v1(2, sizeof(api), &api) == BC_ABI_MISMATCH && !api.revision);
    assert(bc_get_scalar_project_compile_session_api_v1(1, sizeof(api)-1, &api) == BC_ABI_MISMATCH && !api.revision);
    assert(bc_get_scalar_project_compile_session_api_v1(1, sizeof(api), NULL) == BC_BAD_ARGUMENT);
    assert(bc_get_scalar_project_compile_session_api_v1(1, sizeof(api), &api) == BC_OK && api.revision == 1);
    assert(api.struct_size == sizeof(api) && api.max_source_files == 4 &&
           api.max_file_bytes == 4096 && api.max_source_bytes == 16384 && !api.reserved);

    const bc_scalar_project_compile_session_api legacy = api;
#ifdef BC_SCALAR_PROJECT_COMPILE_SESSION_REVISION_V2
    if (metered) {
        assert(bc_get_scalar_project_compile_session_api_v2(1, sizeof(api), &api) == BC_ABI_MISMATCH);
        assert(bc_get_scalar_project_compile_session_api_v2(2, sizeof(api)-1, &api) == BC_ABI_MISMATCH);
        assert(bc_get_scalar_project_compile_session_api_v2(2, sizeof(api), NULL) == BC_BAD_ARGUMENT);
        assert(bc_get_scalar_project_compile_session_api_v2(2, sizeof(api), &api) == BC_OK && api.revision == 2);
        assert(api.struct_size == legacy.struct_size && api.max_source_files == legacy.max_source_files &&
               api.max_file_bytes == legacy.max_file_bytes && api.max_source_bytes == legacy.max_source_bytes);
    }
#endif

    static const char *const names[] = {"bridge", "score", "math", "other"};
    static const char *const rules[] = {
        "module bridge; import math as m; pub fn i32 convert(i32 n){return m::bump(n);}",
        ("module score; import bridge as b; pub fn i32 points(i32 x){"
         "let i32 local=x+0;if(local>=0){return b::convert(local);}else{return local-1;}}"),
        "module math; pub fn i32 bump(i32 n){return n+1;}",
        "module other; pub fn i32 scale(i32 n){return n*2;}",
    };
    uint8_t snapshots[4][4096];
    bc_source rows[4];
    for (unsigned i = 0; i < 4; ++i) {
        memset(snapshots[i], ' ', sizeof(snapshots[i]));
        memcpy(snapshots[i], rules[i], strlen(rules[i]));
        rows[i] = (bc_source){text(names[i]), {snapshots[i], sizeof(snapshots[i])}};
    }
    if (metered) {
        /* Keep the 16 KiB fixture, moving padding into a signature the
           scanner must advance across in bounded chunks. */
        const char *split = strstr(rules[0], "i32 convert");
        assert(split);
        const size_t at = (size_t)(split - rules[0]);
        memset(snapshots[0], ' ', sizeof(snapshots[0]));
        memcpy(snapshots[0], rules[0], at);
        memcpy(snapshots[0] + at, "/*", 2);
        memcpy(snapshots[0] + 3900, "*/", 2);
        memcpy(snapshots[0] + 3902, split, strlen(split));
    }
    char module[] = "score", function[] = "points", run_buffer[1024];
    const bc_slice run = config_entry(run_buffer, sizeof(run_buffer), module, function, 256, 1000);
    bc_diagnostic diagnostic = {.struct_size = sizeof(diagnostic)};
    bc_handle engine = 0, original = 0, instance = 0, program = 0;
    assert(bc_engine_create(BC_ABI_REVISION, policy, &engine, &diagnostic) == BC_OK);
    assert(entry->compile(engine, text("module main; fn i32 evaluate(i32 x){return x;}"), &original, &diagnostic) == BC_OK);
    assert(entry->instance_create(engine, original, 31, legacy_run, &instance, &diagnostic) == BC_OK);
    uint64_t token = 0, busy = 0;
    assert(api.begin(engine, rows, 5, text(module), text(function), &token, &diagnostic) == BC_RESOURCE_LIMIT && !token);
    ++rows[2].source_utf8.len;
    assert(api.begin(engine, rows, 4, text(module), text(function), &token, &diagnostic) == BC_RESOURCE_LIMIT && !token);
    --rows[2].source_utf8.len;
    assert(api.begin(engine, rows, 4, text(module), text(function), &token, &diagnostic) == BC_OK && token);
    assert(api.begin(engine, rows, 4, text(module), text(function), &busy, &diagnostic) == BC_BUSY && !busy);
    memset(snapshots, 0, sizeof(snapshots));
    memset(module, 0, sizeof(module));
    memset(function, 0, sizeof(function));

    bc_compile_session_api byte_api = {0};
    bc_scalar_compile_session_api single = {0};
    assert(bc_get_compile_session_api_v1(1, sizeof(byte_api), &byte_api) == BC_OK);
    assert(bc_get_scalar_compile_session_api_v1(1, sizeof(single), &single) == BC_OK);
    assert(byte_api.cancel(engine, token) == BC_INVALID_HANDLE && single.cancel(engine, token) == BC_INVALID_HANDLE);
    bc_compile_progress progress = {.struct_size = sizeof(progress)};
    const bc_compile_step_work blank = {.struct_size = sizeof(bc_compile_step_work)};
    enum { context_phase = 13, signature_phase = 14, phase_count = 15 };
    unsigned first[phase_count] = {0}, count[phase_count] = {0};
    if (metered) {
        bc_compile_step_work work = blank;
        assert(legacy.step(engine, token, &progress, &work, &diagnostic) == BC_INVALID_HANDLE);
        assert(legacy.cancel(engine, token) == BC_INVALID_HANDLE);
    }
    for (unsigned step = 0; step < (metered ? 4096u : 48u); ++step) {
        bc_compile_step_work work = blank;
        const uint32_t status = api.step(engine, token, &progress, &work, &diagnostic);
        if (status != BC_OK) {
            fprintf(stderr, "scalar project step %u phase %u status %u source %u byte %u %s\n",
                    step, work.phase, status, diagnostic.source_index, diagnostic.byte_start, diagnostic.message);
        }
        assert(status == BC_OK && work.phase > 0 && work.phase < (uint32_t)(metered ? phase_count : BC_COMPILE_CLEANUP));
        if (metered && (work.phase == context_phase || work.phase == signature_phase)) {
            assert(work.metadata_bound == 4096 && work.preparation_read_bytes_bound == 4096 &&
                   work.preparation_copy_bytes_bound == 0);
        }
        assert(work.elapsed_ns < 1000000000 && work.heap_requests < 16 && work.heap_requested_bytes < 4194304);
        if (!count[work.phase]++) first[work.phase] = step;
        assert(progress.batches == step+1);
        if (progress.kind == BC_COMPILE_READY) {program = progress.program; break;}
        assert(progress.kind == BC_COMPILE_PENDING && !progress.program);
        if (step == 0) {
            assert(entry->compile(engine, text(rules[0]), &program, &diagnostic) == BC_BUSY && !program);
            const bc_event event = drive(instance);
            assert(event.kind == BC_DONE && event.return_i32 == 31 && bc_instance_destroy(instance) == BC_OK);
        }
    }
    assert(program && count[BC_PROJECT_COMPILE_ELIGIBILITY] == 4 && count[BC_PROJECT_COMPILE_INDEX] == 4 &&
           count[BC_PROJECT_COMPILE_IMPORTS] == 2 && count[BC_PROJECT_COMPILE_SOURCE_NAMES] == 4 &&
           count[BC_PROJECT_COMPILE_ENTRY] == 1 && count[BC_COMPILE_INITIALIZE] == (metered ? 2u : 1u) &&
           count[BC_COMPILE_BODY] >= 12 &&
           count[BC_COMPILE_VERIFY] == 1 && count[BC_COMPILE_PUBLISH] == 1);
    if (metered) {assert(count[context_phase] > 4 && count[signature_phase] > 200);}
    assert(api.cancel(engine, token) == BC_INVALID_HANDLE);
    bc_scalar_entry_info info = {.struct_size = sizeof(info)};
    assert(entry->entry_info(engine, program, &info, &diagnostic) == BC_OK && info.parameter_kind == BC_SCALAR_I32);
    assert(entry->instance_create(engine, program, 9, legacy_run, &instance, &diagnostic) == BC_POLICY_ERROR && !instance);
    assert(bc_instance_create(engine, program, (bc_slice){0}, run, &instance, &diagnostic) == BC_BAD_ARGUMENT && !instance);
    const int32_t inputs[] = {9, -9, INT32_MAX};
    for (unsigned i = 0; i < 3; ++i) {
        assert(entry->instance_create(engine, program, inputs[i], run, &instance, &diagnostic) == BC_OK);
        const bc_event event = drive(instance);
        if (i < 2) assert(event.kind == BC_DONE && event.return_i32 == (i == 0 ? 10 : -10));
        else assert(event.kind == BC_TRAP && event.trap_code == 6 && event.diagnostic.source_index == 2 &&
                    event.diagnostic.byte_start == (uint32_t)(strchr(rules[2], '+')-rules[2]));
        assert(bc_instance_destroy(instance) == BC_OK);
    }

    for (unsigned i = 0; i < 4; ++i) rows[i].source_utf8 = text(rules[i]);
    for (unsigned phase = 1; phase < phase_count; ++phase) {
        if (!count[phase] || (metered && phase != context_phase && phase != signature_phase)) continue;
        assert(api.begin(engine, rows, 4, text("score"), text("points"), &token, &diagnostic) == BC_OK);
        for (unsigned i = 0; i < first[phase]; ++i) {
            bc_compile_step_work work = blank;
            assert(api.step(engine, token, &progress, &work, &diagnostic) == BC_OK && progress.kind == BC_COMPILE_PENDING);
        }
        assert(api.cancel(engine, token) == BC_OK && api.cancel(engine, token) == BC_INVALID_HANDLE);
    }

    const char *bad = "module math; pub fn i32 bump(i32 n){return missing;}";
    rows[2].source_utf8 = text(bad);
    assert(api.begin(engine, rows, 4, text("score"), text("points"), &token, &diagnostic) == BC_OK);
    uint32_t status = BC_OK;
    for (unsigned i = 0; i < (metered ? 4096u : 48u) && status == BC_OK; ++i) {
        bc_compile_step_work work = blank;
        status = api.step(engine, token, &progress, &work, &diagnostic);
    }
    assert(status == BC_COMPILE_ERROR && progress.kind == BC_COMPILE_FAILED && !progress.program &&
           diagnostic.source_index == 2 && diagnostic.byte_start == (uint32_t)(strstr(bad,"missing")-bad));
    assert(api.cancel(engine, token) == BC_INVALID_HANDLE);
    assert(entry->instance_create(engine, program, 12, run, &instance, &diagnostic) == BC_OK);
    const bc_event kept = drive(instance);
    assert(kept.kind == BC_DONE && kept.return_i32 == 13 && bc_instance_destroy(instance) == BC_OK);
    assert(bc_program_release(engine, program) == BC_OK && bc_program_release(engine, original) == BC_OK &&
           bc_engine_destroy(engine) == BC_OK);
    if (metered) {
        printf("PASS scalar project v2: %u context and %u signature batches, matching execution and diagnostic, cancelled scratch\n",
               count[context_phase], count[signature_phase]);
    } else {
        puts("PASS staged scalar project: four owned sources, selected entry, helper spans, measurements, cancellation and rollback");
    }
}
#endif

#ifdef BC_SCALAR_I64_ENTRY_REVISION
static bc_scalar_i64_event drive_i64(const bc_scalar_i64_entry_api *api, bc_handle instance, uint32_t visits) {
    bc_scalar_i64_event event = {.struct_size = sizeof(event)};
    uint64_t fuel = 0;
    for (unsigned i = 0; i < 256; ++i) {
        assert(api->step(instance, visits, &event) == BC_OK);
        assert(event.fuel_used >= fuel && !event.reserved);
        if (event.kind != BC_YIELD) return event;
        assert(event.return_i64 == 0);
        fuel = event.fuel_used;
    }
    assert(!"Wide scalar did not complete");
    return event;
}

static void scalar_i64(bc_slice policy, const bc_scalar_entry_api *narrow) {
    bc_scalar_i64_entry_api wide = {0};
    assert(bc_get_scalar_i64_entry_api_v1(2, sizeof(wide), &wide) == BC_ABI_MISMATCH && !wide.revision);
    assert(bc_get_scalar_i64_entry_api_v1(1, sizeof(wide)-1, &wide) == BC_ABI_MISMATCH && !wide.revision);
    assert(bc_get_scalar_i64_entry_api_v1(1, sizeof(wide), NULL) == BC_BAD_ARGUMENT);
    assert(bc_get_scalar_i64_entry_api_v1(1, sizeof(wide), &wide) == BC_OK &&
           wide.revision == 1 && wide.struct_size == sizeof(wide) && wide.max_source_bytes == 4096);

    bc_diagnostic diagnostic = {.struct_size = sizeof(diagnostic)};
    bc_scalar_entry_info info = {.struct_size = sizeof(info)};
    bc_handle engine = 0, plain = 0, program = 0, instance = 0, narrow_instance = 0;
    char settings[1024];
    bc_slice run = config(settings, sizeof(settings), 256, 1000);
    assert(bc_engine_create(BC_ABI_REVISION, policy, &engine, &diagnostic) == BC_OK);
    assert(narrow->compile(engine, text("module main; fn i32 evaluate(i32 x){return x;}"), &plain, &diagnostic) == BC_OK);
    assert(wide.compile(engine, text("module main; fn i64 evaluate(i32 x){return 0;}"), &program, &diagnostic) == BC_COMPILE_ERROR);
    assert(!program && diagnostic.source_index == 0 && diagnostic.byte_start > 0);
    assert(wide.compile(engine, text("module main; fn i64 evaluate(i64 x){return x;}"), &program, &diagnostic) == BC_OK);
    assert(wide.entry_info(engine, program, &info, &diagnostic) == BC_OK && info.parameter_kind == BC_SCALAR_I64 &&
           info.result_kind == BC_SCALAR_I64);
    assert(wide.entry_info(engine, plain, &info, &diagnostic) == BC_BAD_ARGUMENT);
    assert(narrow->entry_info(engine, program, &info, &diagnostic) == BC_BAD_ARGUMENT);
    assert(wide.instance_create(engine, plain, 5, run, &instance, &diagnostic) == BC_BAD_ARGUMENT && !instance);
    assert(narrow->instance_create(engine, program, 5, run, &instance, &diagnostic) == BC_BAD_ARGUMENT && !instance);
    assert(narrow->instance_create(engine, plain, 5, run, &narrow_instance, &diagnostic) == BC_OK);
    bc_scalar_i64_event rejected = {.struct_size = sizeof(rejected), .kind = 255};
    assert(wide.step(narrow_instance, 1, &rejected) == BC_BAD_ARGUMENT && rejected.kind == 255);
    assert(drive(narrow_instance).return_i32 == 5 && bc_instance_destroy(narrow_instance) == BC_OK);
    const int64_t inputs[] = {INT64_MIN, -INT64_C(4294967297), INT64_C(4294967296), INT64_MAX};
    for (size_t i = 0; i < sizeof(inputs)/sizeof(inputs[0]); ++i) {
        assert(wide.instance_create(engine, program, inputs[i], run, &instance, &diagnostic) == BC_OK);
        bc_event old = {.struct_size = sizeof(old), .kind = 255};
        assert(bc_step(instance, 1, &old) == BC_BAD_ARGUMENT && old.kind == 255);
        bc_scalar_i64_event event = drive_i64(&wide, instance, i % 2 ? 64 : 1);
        assert(event.kind == BC_DONE && event.return_i64 == inputs[i] && event.fuel_used > 0);
        assert(wide.step(instance, 1, &event) == BC_OK && event.kind == BC_DONE && event.return_i64 == inputs[i]);
        assert(bc_instance_destroy(instance) == BC_OK);
    }
    assert(wide.instance_create(engine, program, INT64_MIN, run, &instance, &diagnostic) == BC_OK);
    assert(bc_cancel(instance) == BC_OK);
    bc_scalar_i64_event event = drive_i64(&wide, instance, 1);
    assert(event.kind == BC_FAILED && event.diagnostic.code == 33 && event.return_i64 == 0);
    assert(bc_instance_destroy(instance) == BC_OK && bc_program_release(engine, program) == BC_OK);
    char const *rule = "module main; fn i64 evaluate(i64 x){let i64 y=x+1;"
                       "if(y>=0){return y;}else{return -9223372036854775808;}}";
    assert(wide.compile(engine, text(rule), &program, &diagnostic) == BC_OK);
    assert(wide.instance_create(engine, program, INT64_MAX, run, &instance, &diagnostic) == BC_OK);
    event = drive_i64(&wide, instance, 64);
    assert(event.kind == BC_TRAP && event.trap_code == 6 && event.diagnostic.source_index == 0 &&
           event.diagnostic.byte_end > event.diagnostic.byte_start && event.return_i64 == 0);
    assert(bc_instance_destroy(instance) == BC_OK);
    assert(wide.instance_create(engine, program, -5, run, &instance, &diagnostic) == BC_OK);
    event = drive_i64(&wide, instance, 1);
    assert(event.kind == BC_DONE && event.return_i64 == INT64_MIN);
    assert(bc_instance_destroy(instance) == BC_OK);
    run = config(settings, sizeof(settings), 1, 1000);
    assert(wide.instance_create(engine, program, 5, run, &instance, &diagnostic) == BC_OK);
    event = drive_i64(&wide, instance, 1);
    assert(event.kind == BC_TRAP && event.trap_code == 8 && event.fuel_used == 1);
    assert(bc_instance_destroy(instance) == BC_OK && bc_program_release(engine, program) == BC_OK &&
           bc_program_release(engine, plain) == BC_OK && bc_engine_destroy(engine) == BC_OK);
    puts("PASS i64 scalar SDK: full signed range, step and Program separation, Fuel, trap spans and cancellation");
}
#endif

#ifdef BC_SCALAR_PROJECT_COMPILE_SESSION_REVISION_V3
static uint32_t project_v3_finish(const bc_scalar_project_compile_session_api_v3 *api, bc_handle engine,
    uint64_t token, bc_compile_progress *progress, bc_diagnostic *diagnostic) {
    bc_compile_step_work work = {.struct_size = sizeof(work)};
    unsigned context = 0, signatures = 0, verify = 0, publication = 0;
    for (unsigned batch = 0; batch < 12000; ++batch) {
        const uint32_t status = api->step(engine, token, progress, &work, diagnostic);
        if (work.phase == BC_SCALAR_PROJECT_COMPILE_CONTEXT || work.phase == BC_SCALAR_PROJECT_COMPILE_SIGNATURES) {
            assert(work.metadata_bound == 4096 && work.preparation_read_bytes_bound == 4096);
            context += work.phase == BC_SCALAR_PROJECT_COMPILE_CONTEXT;
            signatures += work.phase == BC_SCALAR_PROJECT_COMPILE_SIGNATURES;
        }
        verify += work.phase == BC_COMPILE_VERIFY;
        publication += work.phase == BC_COMPILE_PUBLISH;
        if (api->revision >= 3 && work.phase == BC_COMPILE_PUBLISH && progress->kind == BC_COMPILE_PENDING) {
            assert(!work.heap_requests && !progress->program);
        }
        if (progress->kind == BC_COMPILE_READY) {
            assert(status == BC_OK && context && signatures && progress->program);
            if (api->revision >= 3) {
                assert(verify >= 6 && publication >= 4);
            }
            return status;
        }
        if (status != BC_OK) {
            assert(progress->kind == BC_COMPILE_FAILED && !progress->program);
            return status;
        }
        assert(progress->kind == BC_COMPILE_PENDING && !progress->program);
    }
    assert(!"Scalar project v3 failed to finish");
    return BC_INTERNAL_ERROR;
}

static void scalar_project_v3(bc_slice policy, const bc_scalar_entry_api *entry) {
    bc_scalar_project_compile_session_api_v3 api = {0};
    bc_scalar_project_compile_session_api_v2 v2 = {0};
    assert(bc_get_scalar_project_compile_session_api_v3(2, sizeof(api), &api) == BC_ABI_MISMATCH && !api.revision);
    assert(bc_get_scalar_project_compile_session_api_v3(3, sizeof(api)-1, &api) == BC_ABI_MISMATCH && !api.revision);
    assert(bc_get_scalar_project_compile_session_api_v3(3, sizeof(api), NULL) == BC_BAD_ARGUMENT);
    assert(bc_get_scalar_project_compile_session_api_v3(3, sizeof(api), &api) == BC_OK && api.revision == 3);
    assert(api.max_source_files == 4 && api.max_file_bytes == 4096 && api.max_source_bytes == 16384);
    assert(bc_get_scalar_project_compile_session_api_v2(2, sizeof(v2), &v2) == BC_OK);
    const bc_source rows[] = {
        {text("a"), text("module a; import b as m; pub fn i32 run(i32 x){return local(x);}"
                         "fn i32 local(i32 x){return m::work(x);}")},
        {text("b"), text("module b; import c as m; pub fn i32 work(i32 x){return local(x);}"
                         "fn i32 local(i32 x){return m::work(x);}")},
        {text("c"), text("module c; import d as m; pub fn i32 work(i32 x){return local(x);}"
                         "fn i32 local(i32 x){return m::work(x);}")},
        {text("d"), text("module d; pub fn i32 work(i32 x){return local(x);}"
                         "fn i32 local(i32 x){if(x>=0){return x+1;}else{return x+2;}}")},
    };
    bc_handle engine = 0, original = 0, instance = 0;
    bc_diagnostic diagnostic = {.struct_size = sizeof(diagnostic)};
    bc_compile_progress progress = {.struct_size = sizeof(progress)};
    bc_compile_step_work work = {.struct_size = sizeof(work)};
    uint64_t token = 0;
    const bc_slice scope = text("a"), name = text("run");
    assert(bc_engine_create(BC_ABI_REVISION, policy, &engine, &diagnostic) == BC_OK);
    assert(v2.begin(engine, rows, 4, scope, name, &token, &diagnostic) == BC_OK);
    assert(project_v3_finish(&v2, engine, token, &progress, &diagnostic) == BC_POLICY_ERROR);
    assert(!progress.program && diagnostic.source_index == 0);
    assert(api.begin(engine, rows, 4, scope, name, &token, &diagnostic) == BC_OK);
    assert(v2.cancel(engine, token) == BC_INVALID_HANDLE);
    assert(v2.step(engine, token, &progress, &work, &diagnostic) == BC_INVALID_HANDLE);
    assert(api.step(engine, token, &progress, &work, &diagnostic) == BC_OK && progress.kind == BC_COMPILE_PENDING);
    assert(api.cancel(engine, token) == BC_OK && api.cancel(engine, token) == BC_INVALID_HANDLE);
    uint8_t maximum_sources[4][4096];
    bc_source maximum[4];
    for (size_t row = 0; row < 4; ++row) {
        memset(maximum_sources[row], ' ', sizeof(maximum_sources[row]));
        memcpy(maximum_sources[row], rows[row].source_utf8.data, rows[row].source_utf8.len);
        maximum[row] = (bc_source){rows[row].module, {maximum_sources[row], sizeof(maximum_sources[row])}};
    }
    assert(api.begin(engine, maximum, 4, scope, name, &token, &diagnostic) == BC_OK);
    assert(project_v3_finish(&api, engine, token, &progress, &diagnostic) == BC_OK);
    original = progress.program;

    char buffer[1024];
    bc_slice run = config_entry(buffer, sizeof(buffer), "a", "run", 256, 1000);
    assert(entry->instance_create(engine, original, 76, run, &instance, &diagnostic) == BC_OK);
    const bc_event fine = drive(instance);
    assert(fine.kind == BC_DONE && fine.return_i32 == 77 && fine.fuel_used > 8);
    assert(bc_instance_destroy(instance) == BC_OK);

    assert(entry->instance_create(engine, original, -10, run, &instance, &diagnostic) == BC_OK);
    const bc_event alternate = drive(instance);
    assert(alternate.kind == BC_DONE && alternate.return_i32 == -8);
    assert(bc_instance_destroy(instance) == BC_OK);

    /* Exercise cancellation after verification and storage preparation have
       exposed pending states, with a live Program from the previous compile. */
    const uint32_t cancel_phases[] = {BC_COMPILE_VERIFY, BC_COMPILE_PUBLISH};
    for (size_t i = 0; i < sizeof(cancel_phases)/sizeof(cancel_phases[0]); ++i) {
        assert(api.begin(engine, rows, 4, scope, name, &token, &diagnostic) == BC_OK);
        unsigned seen = 0;
        for (unsigned step = 0; step < 12000 && seen < 2; ++step) {
            assert(api.step(engine, token, &progress, &work, &diagnostic) == BC_OK);
            assert(progress.kind == BC_COMPILE_PENDING && !progress.program);
            seen += work.phase == cancel_phases[i];
        }
        assert(seen == 2 && api.cancel(engine, token) == BC_OK);
        assert(api.step(engine, token, &progress, &work, &diagnostic) == BC_INVALID_HANDLE);
    }

    const bc_source invalid[] = {
        {scope, text("module a; pub fn i32 run(i32 x){return run(x);}")},
        {scope, text("module a; pub fn i32 run(i32 x){return local(x);}fn i32 local(i32 x){return run(x);}")},
        {scope, text("module a; pub fn i32 run(i32 x){return x;}fn i32 p(i32 x){return x;}fn i32 q(i32 x){return x;}")},
        {scope, text("module a; pub fn i32 run(i32 x){return x;}pub fn i32 local(i32 x){return x;}")},
    };
    for (size_t i = 0; i < sizeof(invalid)/sizeof(invalid[0]); ++i) {
        assert(api.begin(engine, &invalid[i], 1, scope, name, &token, &diagnostic) == BC_OK);
        const uint32_t expected = i < 2 ? BC_COMPILE_ERROR : BC_POLICY_ERROR;
        assert(project_v3_finish(&api, engine, token, &progress, &diagnostic) == expected);
        assert(diagnostic.source_index == 0 && diagnostic.byte_start > 0 && diagnostic.byte_end > diagnostic.byte_start);
    }
    assert(api.begin(engine, rows, 4, scope, text("local"), &token, &diagnostic) == BC_OK);
    assert(project_v3_finish(&api, engine, token, &progress, &diagnostic) == BC_COMPILE_ERROR);
    const bc_source hidden[] = {
        {scope, text("module a; import b as m; pub fn i32 run(i32 x){return m::local(x);}")},
        rows[1], rows[2], rows[3],
    };
    assert(api.begin(engine, hidden, 4, scope, name, &token, &diagnostic) == BC_OK);
    assert(project_v3_finish(&api, engine, token, &progress, &diagnostic) == BC_COMPILE_ERROR);
    assert(diagnostic.source_index == 0 && diagnostic.byte_start > 0);
    assert(entry->instance_create(engine, original, INT32_MAX, run, &instance, &diagnostic) == BC_OK);
    const bc_event trap = drive(instance);
    assert(trap.kind == BC_TRAP && trap.trap_code == 6 && trap.diagnostic.source_index == 3);
    assert(bc_instance_destroy(instance) == BC_OK && bc_program_release(engine, original) == BC_OK &&
           bc_engine_destroy(engine) == BC_OK);
    puts("PASS scalar project v3: eight frames, private helpers, visibility, cycles, diagnostic and cancellation");
}
static void scalar_project_v4(bc_slice policy, const bc_scalar_entry_api *narrow) {
    bc_scalar_project_compile_session_api_v4 api = {0};
    bc_scalar_project_compile_session_api_v3 v3 = {0};
    bc_scalar_i64_entry_api wide = {0};
    assert(bc_get_scalar_project_compile_session_api_v4(3, sizeof(api), &api) == BC_ABI_MISMATCH);
    assert(bc_get_scalar_project_compile_session_api_v4(4, sizeof(api)-1, &api) == BC_ABI_MISMATCH);
    assert(bc_get_scalar_project_compile_session_api_v4(4, sizeof(api), NULL) == BC_BAD_ARGUMENT);
    assert(bc_get_scalar_project_compile_session_api_v4(4, sizeof(api), &api) == BC_OK);
    assert(api.revision == 4 && api.struct_size == sizeof(api) && !api.reserved);
    assert(api.max_source_files == 4 && api.max_file_bytes == 4096 && api.max_source_bytes == 16384);
    assert(bc_get_scalar_project_compile_session_api_v3(3, sizeof(v3), &v3) == BC_OK);
    assert(bc_get_scalar_i64_entry_api_v1(1, sizeof(wide), &wide) == BC_OK);
    const bc_source rows[] = {
        {text("a"), text("module a; import b as m; pub fn i64 run(i64 x){return local(x);}"
                         "fn i64 local(i64 x){return m::work(x);}")},
        {text("b"), text("module b; import c as m; pub fn i64 work(i64 x){return local(x);}"
                         "fn i64 local(i64 x){return m::work(x);}")},
        {text("c"), text("module c; import d as m; pub fn i64 work(i64 x){return local(x);}"
                         "fn i64 local(i64 x){return m::work(x);}")},
        {text("d"), text("module d; pub fn i64 work(i64 x){return local(x);}"
                         "fn i64 local(i64 x){if(x<=0){return x;}else{return x+1;}}")},
    };
    const bc_slice scope = text("a"), name = text("run");
    uint8_t maximum_sources[4][4096];
    bc_source maximum[4];
    for (size_t row = 0; row < 4; ++row) {
        memset(maximum_sources[row], ' ', sizeof(maximum_sources[row]));
        memcpy(maximum_sources[row], rows[row].source_utf8.data, rows[row].source_utf8.len);
        maximum[row] = (bc_source){rows[row].module, {maximum_sources[row], sizeof(maximum_sources[row])}};
    }
    bc_handle engine = 0, program = 0, narrow_program = 0, instance = 0;
    bc_diagnostic diagnostic = {.struct_size = sizeof(diagnostic)};
    bc_compile_progress progress = {.struct_size = sizeof(progress)};
    bc_compile_step_work work = {.struct_size = sizeof(work)};
    uint64_t token = 0;
    assert(bc_engine_create(BC_ABI_REVISION, policy, &engine, &diagnostic) == BC_OK);
    assert(v3.begin(engine, rows, 4, scope, name, &token, &diagnostic) == BC_OK);
    assert(project_v3_finish(&v3, engine, token, &progress, &diagnostic) == BC_POLICY_ERROR);
    assert(diagnostic.source_index == 0 && !progress.program);

    assert(api.begin(engine, maximum, 4, scope, name, &token, &diagnostic) == BC_OK);
    assert(v3.step(engine, token, &progress, &work, &diagnostic) == BC_INVALID_HANDLE);
    assert(v3.cancel(engine, token) == BC_INVALID_HANDLE);
    assert(project_v3_finish(&api, engine, token, &progress, &diagnostic) == BC_OK);
    program = progress.program;
    bc_scalar_entry_info info = {.struct_size = sizeof(info)};
    assert(wide.entry_info(engine, program, &info, &diagnostic) == BC_OK);
    assert(info.parameter_kind == BC_SCALAR_I64 && info.result_kind == BC_SCALAR_I64);
    assert(narrow->entry_info(engine, program, &info, &diagnostic) == BC_BAD_ARGUMENT);

    char run_text[1024];
    bc_slice run = config_entry(run_text, sizeof(run_text), "a", "run", 256, 1000);
    assert(narrow->instance_create(engine, program, 1, run, &instance, &diagnostic) == BC_BAD_ARGUMENT && !instance);
    assert(narrow->compile(engine, text("module main; fn i32 evaluate(i32 x){return x;}"), &narrow_program, &diagnostic) == BC_OK);
    assert(wide.entry_info(engine, narrow_program, &info, &diagnostic) == BC_BAD_ARGUMENT);
    assert(bc_program_release(engine, narrow_program) == BC_OK);

    const int64_t arguments[] = {INT64_MIN, INT64_C(9007199254740993), INT64_MAX-1, INT64_MAX};
    for (size_t i = 0; i < sizeof(arguments)/sizeof(arguments[0]); ++i) {
        assert(wide.instance_create(engine, program, arguments[i], run, &instance, &diagnostic) == BC_OK);
        bc_event legacy = {.struct_size = sizeof(legacy)};
        assert(bc_step(instance, 1, &legacy) == BC_BAD_ARGUMENT);
        const bc_scalar_i64_event event = drive_i64(&wide, instance, 1);
        if (arguments[i] == INT64_MAX) {
            assert(event.kind == BC_TRAP && event.trap_code == 6 && event.diagnostic.source_index == 3);
            assert(event.diagnostic.byte_start < event.diagnostic.byte_end);
        } else {
            assert(event.kind == BC_DONE && event.return_i64 == arguments[i] + (arguments[i] > 0));
        }
        assert(event.fuel_used > 8 && bc_instance_destroy(instance) == BC_OK);
    }

    const bc_source literal[] = {
        {scope, text("module a; import b as m; pub fn i64 run(i64 x){return local(-9223372036854775808);}"
                     "fn i64 local(i64 x){return m::work(x);}")},
        rows[1], rows[2], rows[3],
    };
    assert(api.begin(engine, literal, 4, scope, name, &token, &diagnostic) == BC_OK);
    assert(project_v3_finish(&api, engine, token, &progress, &diagnostic) == BC_OK);
    assert(wide.instance_create(engine, progress.program, 0, run, &instance, &diagnostic) == BC_OK);
    const bc_scalar_i64_event event = drive_i64(&wide, instance, 64);
    assert(event.kind == BC_DONE && event.return_i64 == INT64_MIN);
    assert(bc_instance_destroy(instance) == BC_OK && bc_program_release(engine, progress.program) == BC_OK);

    const bc_source invalid[] = {
        {scope, text("module a; pub fn i64 run(i64 x){return local(x);}fn i32 local(i32 x){return x;}")},
        {scope, text("module a; pub fn i64 run(i64 x){return local(x);}fn i64 local(i64 x){return run(x);}")},
    };
    for (size_t i = 0; i < sizeof(invalid)/sizeof(invalid[0]); ++i) {
        assert(api.begin(engine, &invalid[i], 1, scope, name, &token, &diagnostic) == BC_OK);
        const uint32_t expected = i == 0 ? BC_POLICY_ERROR : BC_COMPILE_ERROR;
        assert(project_v3_finish(&api, engine, token, &progress, &diagnostic) == expected);
        assert(diagnostic.source_index == 0 && diagnostic.byte_start < diagnostic.byte_end && !progress.program);
    }
    assert(api.begin(engine, rows, 4, scope, name, &token, &diagnostic) == BC_OK);
    for (unsigned step = 0; step < 12000; ++step) {
        assert(api.step(engine, token, &progress, &work, &diagnostic) == BC_OK);
        assert(progress.kind == BC_COMPILE_PENDING && !progress.program);
        if (work.phase == BC_COMPILE_PUBLISH) { break; }
    }
    assert(work.phase == BC_COMPILE_PUBLISH && api.cancel(engine, token) == BC_OK);
    assert(api.step(engine, token, &progress, &work, &diagnostic) == BC_INVALID_HANDLE);
    assert(wide.entry_info(engine, program, &info, &diagnostic) == BC_OK);
    assert(bc_program_release(engine, program) == BC_OK && bc_engine_destroy(engine) == BC_OK);
    puts("PASS scalar project v4: signed i64 project, eight frames, mixed types, located overflow and cancellation");
}

#endif

#ifdef BC_SCALAR_WORK_PROBE
#include "scalar_work_cases.inc"
#endif

#ifdef BC_PROJECT_OUTPUT_COMPILE_SESSION_REVISION
static uint64_t check_output_instance(bc_handle engine, bc_handle program, bc_slice run) {
    bc_diagnostic diagnostic = {.struct_size = sizeof(diagnostic)};
    bc_entry_info entry = {.struct_size = sizeof(entry)};
    assert(bc_program_entry_info(engine, program, text("main"), text("main"), &entry, &diagnostic) == BC_OK);
    const bc_slice capability = text("[\"brownie.output.emit\"]");
    assert(entry.input_kind == BC_INPUT_BYTES && entry.required_capabilities_json.len == capability.len);
    assert(memcmp(entry.required_capabilities_json.data, capability.data, capability.len) == 0);

    const uint8_t input[] = {65, 0, 90};
    bc_handle instance = 0;
    const uint32_t status = bc_instance_create(engine, program, (bc_slice){input, sizeof(input)}, run, &instance, &diagnostic);
    if (status != BC_OK) fprintf(stderr, "output instance status %u: %s\n", status, diagnostic.message);
    assert(status == BC_OK);
    bc_event event = {.struct_size = sizeof(event)};
    for (unsigned i = 0; i < 4096; ++i) {
        assert(bc_step(instance, 1, &event) == BC_OK);
        if (event.kind != BC_YIELD) break;
    }
    if (event.kind != BC_DONE) fprintf(stderr, "output event %u / trap %u / fuel %llu: %s\n",
        event.kind, event.trap_code, (unsigned long long)event.fuel_used, event.diagnostic.message);
    assert(event.kind == BC_DONE && event.return_i32 == 77 && event.fuel_used);
    assert(event.payload.len == 2 && memcmp(event.payload.data, input, 2) == 0);
    const uint64_t fuel = event.fuel_used;
    assert(bc_instance_destroy(instance) == BC_OK);
    assert(bc_instance_create(engine, program, (bc_slice){input, 1}, run, &instance, &diagnostic) == BC_OK);
    for (unsigned i = 0; i < 4096; ++i) {
        assert(bc_step(instance, 1, &event) == BC_OK);
        if (event.kind != BC_YIELD) break;
    }
    assert(event.kind == BC_TRAP && event.diagnostic.source_index == 1 && !event.payload.len);
    assert(bc_instance_destroy(instance) == BC_OK);
    return fuel;
}

static void staged_output_project(bc_slice pure) {
    bc_project_output_compile_session_api api = {.revision = 99};
    assert(bc_get_project_output_compile_session_api_v1(2, sizeof(api), &api) == BC_ABI_MISMATCH);
    assert(bc_get_project_output_compile_session_api_v1(1, sizeof(api)-1, &api) == BC_ABI_MISMATCH);
    assert(api.revision == 99);
    assert(bc_get_project_output_compile_session_api_v1(1, sizeof(api), NULL) == BC_BAD_ARGUMENT);
    assert(bc_get_project_output_compile_session_api_v1(1, sizeof(api), &api) == BC_OK);
    assert(api.struct_size == sizeof(api) && api.revision == 1 && api.max_source_files == 4);
    assert(api.max_source_bytes == 16384 && api.max_file_bytes == 4096 && api.max_output_bytes == 4096);
    bc_project_compile_session_api_v3 legacy = {0};
    assert(bc_get_project_compile_session_api_v3(3, sizeof(legacy), &legacy) == BC_OK);

    const bc_slice module = text("main"), function = text("main");
    const char *valid = "module main; import helper as h; pub fn i32 main(ref u8[] data){"
                        "output::emit(ref data[0..2]); return h::answer();}";
    char mutable_source[192];
    const bc_source helper = {text("helper"), text("module helper; pub fn i32 answer(){return 77;}")};
    bc_source rows[] = {helper, {module, text(valid)}};
    bc_diagnostic diagnostic = {.struct_size = sizeof(diagnostic)};
    bc_handle engine = 0, baseline = 0, staged = 0;
    uint64_t token = 0;
    assert(bc_engine_create(BC_ABI_REVISION, pure, &engine, &diagnostic) == BC_OK);
    assert(api.begin(engine, rows, 2, module, function, 2, &token, &diagnostic) == BC_POLICY_ERROR && !token);
    assert(bc_engine_destroy(engine) == BC_OK);
    uint8_t buffer[4096];
    const bc_slice policy = read_policy_file("policy-output.json", buffer, sizeof(buffer));
    const bc_slice run = text(
        "{\"schema\":\"brownie.run/0.3\",\"entry\":{\"module\":\"main\",\"function\":\"main\"},"
        "\"requires\":[\"brownie.output.emit\"],\"grants\":[\"brownie.output.emit\"],"
        "\"limits\":{\"memory_bytes\":16777216,\"object_bytes\":4194304,\"call_frames\":32,"
        "\"input_bytes\":32,\"output_bytes\":2,\"host_request_bytes\":1048576,\"host_response_bytes\":1048576,"
        "\"host_calls\":0,\"owner_entries\":16384,\"descriptor_entries\":16384,\"fuel\":10000000,\"deadline_ms\":1000}}");
    assert(bc_engine_create(BC_ABI_REVISION, policy, &engine, &diagnostic) == BC_OK);
    assert(bc_compile(engine, rows, 2, (bc_slice){0}, &baseline, &diagnostic) == BC_OK);
#ifdef BC_SCALAR_WORK_PROBE
    const size_t budget_with_baseline = available_control(engine);
#endif
    assert(api.begin(engine, rows, 2, module, function, 0, &token, &diagnostic) == BC_BAD_ARGUMENT && !token);
    assert(api.begin(engine, rows, 2, module, function, 4097, &token, &diagnostic) == BC_RESOURCE_LIMIT && !token);

    /* Cancel before preparation, during lowering and during the proof. A final
       new session must still publish while the original Program remains live. */
    const uint32_t cancel_after[] = {0, BC_COMPILE_BODY, BC_COMPILE_VERIFY, BC_COMPILE_IMAGE, UINT32_MAX};
    for (size_t trial = 0; trial < sizeof(cancel_after)/sizeof(cancel_after[0]); ++trial) {
        memcpy(mutable_source, valid, strlen(valid) + 1);
        rows[1].source_utf8 = text(mutable_source);
        assert(api.begin(engine, rows, 2, module, function, 2, &token, &diagnostic) == BC_OK && token);
        memset(mutable_source, '?', rows[1].source_utf8.len);
        bc_compile_progress progress = {.struct_size = sizeof(progress)};
        bc_compile_step_work work = {.struct_size = sizeof(work)};
        uint64_t busy = 0;
        assert(api.begin(engine, rows, 2, module, function, 2, &busy, &diagnostic) == BC_BUSY && !busy);
        assert(legacy.step(engine, token, &progress, &work, &diagnostic) == BC_INVALID_HANDLE);
        assert(legacy.cancel(engine, token, &work) == BC_INVALID_HANDLE);
        uint32_t phases = 0;
        for (unsigned visit = 0; cancel_after[trial] != work.phase && visit < 16000; ++visit) {
            assert(api.step(engine, token, &progress, &work, &diagnostic) == BC_OK);
            assert(work.phase >= BC_PROJECT_COMPILE_ELIGIBILITY && work.phase <= BC_COMPILE_PUBLISH);
            phases |= 1u << work.phase;
            if (progress.kind == BC_COMPILE_READY) break;
            assert(progress.kind == BC_COMPILE_PENDING && !progress.program);
        }
        if (cancel_after[trial] == UINT32_MAX) {
            assert(progress.kind == BC_COMPILE_READY && progress.program);
            assert(phases & (1u << BC_PROJECT_COMPILE_ELIGIBILITY));
            assert(phases & (1u << BC_COMPILE_BODY));
            assert(phases & (1u << BC_COMPILE_VERIFY));
            assert(phases & (1u << BC_COMPILE_IMAGE));
            assert(phases & (1u << BC_COMPILE_PUBLISH));
            staged = progress.program;
        } else {
            assert(work.phase == cancel_after[trial] && !progress.program);
            assert(api.cancel(engine, token, &work) == BC_OK && work.phase == BC_COMPILE_CLEANUP);
#ifdef BC_SCALAR_WORK_PROBE
            assert(available_control(engine) == budget_with_baseline);
#endif
        }
        assert(api.step(engine, token, &progress, &work, &diagnostic) == BC_INVALID_HANDLE);
        assert(api.cancel(engine, token, &work) == BC_INVALID_HANDLE);
    }
    assert(check_output_instance(engine, staged, run) == check_output_instance(engine, baseline, run));
#ifdef BC_SCALAR_WORK_PROBE
    assert(bc_output_project_same_ir(engine, baseline, staged));
#endif
    assert(bc_program_release(engine, staged) == BC_OK);

    rows[1].source_utf8 = text(valid);
    bc_compile_progress progress = {.struct_size = sizeof(progress)};
    bc_compile_step_work work = {.struct_size = sizeof(work)};
    assert(legacy.begin(engine, rows, 2, module, function, &token, &diagnostic) == BC_OK);
    assert(api.step(engine, token, &progress, &work, &diagnostic) == BC_INVALID_HANDLE);
    assert(api.cancel(engine, token, &work) == BC_INVALID_HANDLE);
    uint32_t status = BC_OK;
    for (unsigned visit = 0; visit < 16000 && status == BC_OK; ++visit) {
        status = legacy.step(engine, token, &progress, &work, &diagnostic);
        assert(!progress.program);
    }
    assert(status == BC_POLICY_ERROR && progress.kind == BC_COMPILE_FAILED && diagnostic.source_index == 1);

    assert(api.begin(engine, rows, 2, module, function, 1, &token, &diagnostic) == BC_OK);
    status = BC_OK;
    for (unsigned visit = 0; visit < 16000 && status == BC_OK; ++visit) {
        status = api.step(engine, token, &progress, &work, &diagnostic);
        assert(!progress.program);
    }
    assert(status == BC_RESOURCE_LIMIT && progress.kind == BC_COMPILE_FAILED && diagnostic.source_index == 1);
    assert(diagnostic.byte_start == (uint32_t)(strstr(valid, "..2") + 2 - valid));
    assert(api.cancel(engine, token, &work) == BC_INVALID_HANDLE);

    const char *invalid = "module main; import helper as h; pub fn i32 main(ref u8[] data){"
                          "output::emit(ref data[0..2]); return unknown;}";
    rows[1].source_utf8 = text(invalid);
    bc_diagnostic sync = {.struct_size = sizeof(sync)};
    bc_handle failed = 0;
    const uint32_t expected = bc_compile(engine, rows, 2, (bc_slice){0}, &failed, &sync);
    assert(expected == BC_COMPILE_ERROR && !failed && sync.source_index == 1);
    assert(api.begin(engine, rows, 2, module, function, 2, &token, &diagnostic) == BC_OK);
    status = BC_OK;
    for (unsigned visit = 0; visit < 16000 && status == BC_OK; ++visit) {
        status = api.step(engine, token, &progress, &work, &diagnostic);
        assert(!progress.program);
    }
    assert(status == expected && progress.kind == BC_COMPILE_FAILED);
    assert(diagnostic.code == sync.code && diagnostic.source_index == sync.source_index);
    assert(diagnostic.byte_start == sync.byte_start && diagnostic.byte_end == sync.byte_end);
    const char *shadowed = "module main; import helper as output; pub fn i32 main(ref u8[] data){"
                           "output::emit(ref data[0..2]); return 0;}";
    rows[1].source_utf8 = text(shadowed);
    assert(api.begin(engine, rows, 2, module, function, 2, &token, &diagnostic) == BC_OK);
    status = BC_OK;
    for (unsigned visit = 0; visit < 1024 && status == BC_OK; ++visit) {
        status = api.step(engine, token, &progress, &work, &diagnostic);
        assert(!progress.program);
    }
    assert(status == BC_POLICY_ERROR && progress.kind == BC_COMPILE_FAILED && diagnostic.source_index == 1);
    assert(diagnostic.byte_start == (uint32_t)(strstr(shadowed, "as output") + 3 - shadowed));
    assert(api.cancel(engine, token, &work) == BC_INVALID_HANDLE);
#ifdef BC_SCALAR_WORK_PROBE
    assert(available_control(engine) == budget_with_baseline);
#endif
    assert(check_output_instance(engine, baseline, run));
    assert(bc_program_release(engine, baseline) == BC_OK && bc_engine_destroy(engine) == BC_OK);
    puts("PASS staged byte output: snapshot, cancellation, proof, binary output, cap and diagnostic parity");
}
#endif


#ifdef BC_SCALAR_WORK_PROBE
#include "output_run_work_cases.inc"
#endif

/* The no-CALL register bank must survive a yield and an unrelated run.
   Compare terminal Fuel and accounting across two different step quanta. */
static void scalar_leaf_resume(const bc_scalar_entry_api *api, bc_handle engine) {
    bc_diagnostic diagnostic = {.struct_size = sizeof(diagnostic)};
    char buffer[1024];
    const bc_slice run = config(buffer, sizeof(buffer), 1024, 1000);
    const bc_slice source = text("module main; fn i32 evaluate(i32 x){"
        "var i32 n=0;var i32 total=x;while(n<12){total=total+n;n=n+1;}return total;}");
    bc_handle program = 0, a = 0, b = 0, other = 0;
    assert(api->compile(engine, source, &program, &diagnostic) == BC_OK);
    assert(api->instance_create(engine, program, -5, run, &a, &diagnostic) == BC_OK);
    assert(api->instance_create(engine, program, -5, run, &b, &diagnostic) == BC_OK);
    assert(api->instance_create(engine, program, 7, run, &other, &diagnostic) == BC_OK);
    bc_event resumed = {.struct_size = sizeof(resumed)};
    assert(bc_step(a, 5, &resumed) == BC_OK && resumed.kind == BC_YIELD);
    const bc_event different = drive(other);
    assert(different.kind == BC_DONE && different.return_i32 == 73);
    bc_event direct = {.struct_size = sizeof(direct)};
    assert(bc_step(b, 1024, &direct) == BC_OK && direct.kind == BC_DONE && direct.return_i32 == 61);
    for (unsigned i = 0; i < 256 && resumed.kind == BC_YIELD; ++i)
        assert(bc_step(a, 1, &resumed) == BC_OK);
    assert(resumed.kind == BC_DONE && resumed.return_i32 == direct.return_i32);
    assert(resumed.fuel_used == direct.fuel_used && resumed.peak_accounted_bytes == direct.peak_accounted_bytes);
    assert(bc_instance_destroy(a) == BC_OK && bc_instance_destroy(b) == BC_OK);
    assert(bc_instance_destroy(other) == BC_OK);

    /* A short bank still charges the return instruction. A failed run must
       leave the exact same Program usable at the successful Fuel boundary. */
    assert(direct.fuel_used > 1 && direct.fuel_used <= 1024);
    for (unsigned missing = 1; ; --missing) {
        const unsigned budget = (unsigned)direct.fuel_used - missing;
        const bc_slice limited = config(buffer, sizeof(buffer), budget, 1000);
        bc_handle retry = 0;
        assert(api->instance_create(engine, program, -5, limited, &retry, &diagnostic) == BC_OK);
        bc_event event = {.struct_size = sizeof(event)};
        assert(bc_step(retry, 1024, &event) == BC_OK && event.fuel_used == budget);
        if (missing) {
            assert(event.kind == BC_TRAP && event.trap_code == 8 && event.diagnostic.source_index == 0);
            assert(event.diagnostic.byte_end > event.diagnostic.byte_start);
        } else {
            assert(event.kind == BC_DONE && event.return_i32 == direct.return_i32);
        }
        assert(bc_instance_destroy(retry) == BC_OK);
        if (!missing) break;
    }
    assert(bc_program_release(engine, program) == BC_OK);
}

static void prepared_runs(const bc_scalar_entry_api *api, bc_handle engine, bc_handle other) {
    bc_scalar_run_api runs = {0};
    bc_scalar_eval_api eval = {0};
    assert(bc_get_scalar_eval_api_v1(2, sizeof(eval), &eval) == BC_ABI_MISMATCH && !eval.revision);
    assert(bc_get_scalar_eval_api_v1(1, sizeof(eval)-1, &eval) == BC_ABI_MISMATCH);
    assert(bc_get_scalar_eval_api_v1(1, sizeof(eval), NULL) == BC_BAD_ARGUMENT);
    assert(bc_get_scalar_eval_api_v1(1, sizeof(eval), &eval) == BC_OK && eval.revision == 1);
    bc_scalar_batch_api batch = {0};
    assert(bc_get_scalar_batch_api_v1(2, sizeof(batch), &batch) == BC_ABI_MISMATCH && !batch.revision);
    assert(bc_get_scalar_batch_api_v1(1, sizeof(batch)-1, &batch) == BC_ABI_MISMATCH);
    assert(bc_get_scalar_batch_api_v1(1, sizeof(batch), NULL) == BC_BAD_ARGUMENT);
    assert(bc_get_scalar_batch_api_v1(1, sizeof(batch), &batch) == BC_OK);
    assert(batch.max_rows == 64 && batch.result_size == sizeof(bc_scalar_batch_result));
    bc_scalar_run token = {0}, second = {0};
    bc_handle program = 0, instance = 0;
    bc_diagnostic diag = {.struct_size = sizeof(diag)};
    char buffer[1024];
    assert(bc_get_scalar_run_api_v1(2, sizeof(runs), &runs) == BC_ABI_MISMATCH && !runs.revision);
    assert(bc_get_scalar_run_api_v1(1, sizeof(runs)-1, &runs) == BC_ABI_MISMATCH);
    assert(bc_get_scalar_run_api_v1(1, sizeof(runs), NULL) == BC_BAD_ARGUMENT);
    assert(bc_get_scalar_run_api_v1(1, sizeof(runs), &runs) == BC_OK && runs.revision == 1);
    assert(api->compile(engine, text("module main; fn i32 evaluate(i32 x){return x+1;}"), &program, &diag) == BC_OK);
    assert(runs.prepare(engine, program, text("{"), &token, &diag) != BC_OK && !token.program);
    bc_slice run = config_entry(buffer, sizeof(buffer), "main", "wrong", 256, 1000);
    assert(runs.prepare(engine, program, run, &token, &diag) == BC_POLICY_ERROR);
    run = config(buffer, sizeof(buffer), 256, 1000);
    assert(runs.prepare(other, program, run, &token, &diag) == BC_INVALID_HANDLE);
    assert(runs.prepare(engine, program, run, &token, &diag) == BC_OK);
    assert(runs.prepare(engine, program, run, &second, &diag) == BC_BUSY && !second.program);
    memset(buffer, 0, sizeof(buffer));
    assert(runs.instance_i32(other, token, 1, &instance, &diag) == BC_INVALID_HANDLE && !instance);
    assert(runs.instance_i64(engine, token, 1, &instance, &diag) == BC_BAD_ARGUMENT && !instance);
    assert(runs.release(other, token) == BC_INVALID_HANDLE);
    bc_event event = {.kind = 99};
    bc_scalar_i64_event wide_event = {.struct_size = sizeof(wide_event), .kind = 99};
    assert(eval.eval_i32(engine, token, 1, &event) == BC_BAD_ARGUMENT && event.kind == 99);
    event.struct_size = sizeof(event);
    assert(eval.eval_i32(other, token, 1, &event) == BC_INVALID_HANDLE && event.kind == 99);
    assert(eval.eval_i64(engine, token, 1, &wide_event) == BC_BAD_ARGUMENT && wide_event.kind == 99);
    assert(eval.eval_i32(engine, token, INT32_MAX, &event) == BC_OK && event.kind == BC_TRAP && event.trap_code == 6);
    assert(eval.eval_i32(engine, token, 6, &event) == BC_OK && event.kind == BC_DONE && event.return_i32 == 7);
    assert(!event.payload.len && !event.payload.data && !event.trap_code);
    int32_t inputs[65] = {0, INT32_MAX, -1};
    const int64_t wide_inputs[] = {INT64_MIN, INT64_MAX, -1};
    bc_scalar_batch_result rows[65] = {0};
    rows[0].kind = rows[64].kind = 99;
    assert(batch.eval_i32(engine, token, inputs, 0, rows, 65) == BC_BAD_ARGUMENT);
    assert(batch.eval_i32(engine, token, NULL, 1, rows, 65) == BC_BAD_ARGUMENT);
    assert(batch.eval_i32(engine, token, inputs, 65, rows, 65) == BC_RESOURCE_LIMIT);
    assert(batch.eval_i32(engine, token, inputs, 3, rows, 2) == BC_BAD_ARGUMENT);
    assert(batch.eval_i32(other, token, inputs, 3, rows, 65) == BC_INVALID_HANDLE);
    assert(batch.eval_i64(engine, token, wide_inputs, 3, rows, 65) == BC_BAD_ARGUMENT);
    assert(rows[0].kind == 99 && rows[64].kind == 99);
    assert(batch.eval_i32(engine, token, inputs, 64, rows, 65) == BC_OK);
    assert(rows[0].kind == BC_DONE && rows[0].value == 1);
    assert(rows[1].kind == BC_TRAP && rows[1].trap_code == 6 && !rows[1].value);
    assert(rows[2].kind == BC_DONE && !rows[2].value && rows[63].value == 1 && rows[64].kind == 99);
    /* Four 16 MiB live reservations fill the pure Engine budget. */
    bc_handle live[4] = {0};
    for (int i = 0; i < 4; ++i) assert(runs.instance_i32(engine, token, i, &live[i], &diag) == BC_OK);
    rows[0].kind = 99;
    assert(batch.eval_i32(engine, token, inputs, 3, rows, 3) == BC_RESOURCE_LIMIT && rows[0].kind == 99);
    assert(eval.eval_i32(engine, token, 0, &event) == BC_RESOURCE_LIMIT && event.return_i32 == 7);
    for (int i = 0; i < 4; ++i) assert(bc_instance_destroy(live[i]) == BC_OK);
    assert(eval.eval_i32(engine, token, 2, &event) == BC_OK && event.return_i32 == 3);
    assert(runs.instance_i32(engine, token, 1, &instance, &diag) == BC_OK);
    assert(bc_cancel(instance) == BC_OK);
    assert(drive(instance).diagnostic.code == 33 && bc_instance_destroy(instance) == BC_OK);
    /* Reuse after cancellation must clear the terminal event. A second live
       Instance has independent storage, even across a failed create. */
    const bc_handle cancelled = instance;
    assert(runs.instance_i32(engine, token, 6, &instance, &diag) == BC_OK);
    assert(instance != cancelled && bc_cancel(cancelled) == BC_INVALID_HANDLE);
    bc_handle overlap = 0;
    assert(runs.instance_i32(engine, token, INT32_MAX, &overlap, &diag) == BC_OK);
    assert(drive(overlap).trap_code == 6 && bc_instance_destroy(overlap) == BC_OK);
    bc_handle refused = 1;
    assert(api->instance_create(engine, program, 0, text("{"), &refused, &diag) != BC_OK && !refused);
    assert(bc_instance_destroy(overlap) == BC_INVALID_HANDLE);
    assert(runs.instance_i32(engine, token, -3, &overlap, &diag) == BC_OK);
    assert(drive(overlap).return_i32 == -2 && bc_instance_destroy(overlap) == BC_OK);
    assert(runs.release(engine, token) == BC_OK && runs.release(engine, token) == BC_INVALID_HANDLE);
    assert(drive(instance).return_i32 == 7 && bc_instance_destroy(instance) == BC_OK);
    run = config(buffer, sizeof(buffer), 1, 1000);
    assert(runs.prepare(engine, program, run, &second, &diag) == BC_OK);
    assert(runs.instance_i32(engine, token, 6, &instance, &diag) == BC_INVALID_HANDLE && !instance);
    assert(runs.release(engine, token) == BC_INVALID_HANDLE);
    assert(batch.eval_i32(engine, token, inputs, 3, rows, 3) == BC_INVALID_HANDLE && rows[0].kind == 99);
    assert(eval.eval_i32(engine, token, 0, &event) == BC_INVALID_HANDLE && event.return_i32 == 3);
    assert(eval.eval_i32(engine, second, 0, &event) == BC_OK && event.kind == BC_TRAP &&
           event.trap_code == 8 && event.fuel_used == 1);
    for (int i = 0; i < 2; ++i) {
        assert(runs.instance_i32(engine, second, 6, &instance, &diag) == BC_OK);
        bc_event event = drive(instance);
        assert(event.kind == BC_TRAP && event.fuel_used == 1);
        assert(bc_instance_destroy(instance) == BC_OK);
    }
    assert(bc_program_release(engine, program) == BC_OK);
    assert(runs.release(engine, second) == BC_INVALID_HANDLE);
    assert(api->compile(engine, text("module main; fn i32 evaluate(i32 x){while(x>0){}return x;}"), &program, &diag) == BC_OK);
    run = config(buffer, sizeof(buffer), 8192, 1000);
    assert(runs.prepare(engine, program, run, &token, &diag) == BC_OK);
    assert(eval.eval_i32(engine, token, 1, &event) == BC_OK && event.kind == BC_TRAP &&
           event.trap_code == 8 && event.fuel_used == 8192);
    assert(eval.eval_i32(engine, token, -1, &event) == BC_OK && event.kind == BC_DONE && event.return_i32 == -1);
    assert(runs.release(engine, token) == BC_OK);
    run = config(buffer, sizeof(buffer), 10000000, 10);
    assert(runs.prepare(engine, program, run, &token, &diag) == BC_OK);
    assert(batch.eval_i32(engine, token, inputs, 3, rows, 3) == BC_OK);
    assert(rows[0].kind == BC_DONE && rows[1].kind == BC_FAILED && rows[1].diagnostic_code == 30);
    assert(rows[2].kind == BC_DONE && rows[2].value == -1);
    assert(eval.eval_i32(engine, token, 1, &event) == BC_OK && event.kind == BC_FAILED &&
           event.diagnostic.code == 30 && event.fuel_used < 10000000);
    assert(eval.eval_i32(engine, token, 0, &event) == BC_OK && event.kind == BC_DONE && !event.return_i32);
    assert(bc_program_release(engine, program) == BC_OK);
    bc_scalar_i64_entry_api wide = {0};
    assert(bc_get_scalar_i64_entry_api_v1(1, sizeof(wide), &wide) == BC_OK);
    assert(wide.compile(engine, text("module main; fn i64 evaluate(i64 x){return x;}"), &program, &diag) == BC_OK);
    run = config(buffer, sizeof(buffer), 256, 1000);
    assert(runs.prepare(engine, program, run, &token, &diag) == BC_OK);
    assert(batch.eval_i64(engine, token, wide_inputs, 3, rows, 3) == BC_OK);
    for (int i = 0; i < 3; ++i) assert(rows[i].kind == BC_DONE && rows[i].value == wide_inputs[i]);
    assert(eval.eval_i64(engine, token, INT64_MIN, &wide_event) == BC_OK && wide_event.kind == BC_DONE &&
           wide_event.return_i64 == INT64_MIN && wide_event.fuel_used);
    assert(runs.instance_i64(engine, token, INT64_MIN, &instance, &diag) == BC_OK);
    assert(bc_program_release(engine, program) == BC_OK);
    assert(eval.eval_i64(engine, token, 1, &wide_event) == BC_INVALID_HANDLE && wide_event.return_i64 == INT64_MIN);
    assert(drive_i64(&wide, instance, 1).return_i64 == INT64_MIN);
    assert(bc_instance_destroy(instance) == BC_OK);
}

/* Optional differential fixture. Compare stdout across two SDK revisions.
   Exclude wall clocks and allocator addresses from the comparison. */
static void leaf_vectors(const bc_scalar_entry_api *api, bc_handle engine, int prepared) {
    bc_scalar_run_api runs = {0};
    bc_scalar_eval_api eval = {0};
    bc_scalar_batch_api batch = {0};
    if (prepared) assert(bc_get_scalar_batch_api_v1(1, sizeof(batch), &batch) == BC_OK);
    if (prepared) assert(bc_get_scalar_eval_api_v1(1, sizeof(eval), &eval) == BC_OK);
    if (prepared) assert(bc_get_scalar_run_api_v1(1, sizeof(runs), &runs) == BC_OK);
    static const char *const rules[] = {
        "module main;fn i32 evaluate(i32 x){return x;}",
        "module main;fn i32 evaluate(i32 x){return 77/x;}",
        "module main;fn i32 evaluate(i32 x){return x+1;}",
        "module main;fn i32 evaluate(i32 x){return (x ^ 77) >> 1;}",
        "module main;fn i32 evaluate(i32 x){let Option<i32> v=.some(x);"
        "return switch(v){case .some(y):{y}case .none:{0}};}",
        "module main;fn i32 evaluate(i32 x){if(x<0 || x>10){return 0;}"
        "var i32 y=0;while(y<x){y=y+1;}return y;}",
        "module main;fn i32 f(i32 x){return x*3;}fn i32 evaluate(i32 x){return f(x)+1;}"
    };
    static const int32_t inputs[] = {INT32_MIN, -7, -1, 0, 1, 5, 9, INT32_MAX};
    bc_diagnostic diag = {.struct_size = sizeof(diag)};
    char buffer[1024];
    for (size_t i = 0; i < sizeof(rules)/sizeof(*rules); ++i) {
        bc_handle program = 0;
        assert(api->compile(engine, text(rules[i]), &program, &diag) == BC_OK);
        for (size_t j = 0; j < sizeof(inputs)/sizeof(*inputs); ++j) {
            for (unsigned fuel = 1; fuel <= 256; fuel *= 2) {
                const bc_slice run = config(buffer, sizeof(buffer), fuel, 1000);
                bc_scalar_run token = {0};
                if (prepared) assert(runs.prepare(engine, program, run, &token, &diag) == BC_OK);
                bc_scalar_batch_result rows[8];
                if (prepared) assert(batch.eval_i32(engine, token, inputs, 8, rows, 8) == BC_OK);
                for (unsigned q = 1; q <= 64; q *= 8) {
                    bc_handle instance = 0;
                    if (prepared) {
                        assert(runs.instance_i32(engine, token, inputs[j], &instance, &diag) == BC_OK);
                    } else assert(api->instance_create(engine, program, inputs[j], run, &instance, &diag) == BC_OK);
                    bc_event event = {.struct_size = sizeof(event)};
                    for (unsigned step = 0; step <= fuel; ++step) {
                        assert(bc_step(instance, q, &event) == BC_OK);
                        if (event.kind != BC_YIELD) break;
                    }
                    assert(event.kind == BC_DONE || event.kind == BC_TRAP);
                    if (prepared) {
                        bc_event direct = {.struct_size = sizeof(direct)};
                        assert(eval.eval_i32(engine, token, inputs[j], &direct) == BC_OK);
                        assert(rows[j].kind == direct.kind && rows[j].value == direct.return_i32 &&
                               rows[j].trap_code == direct.trap_code && rows[j].fuel_used == direct.fuel_used &&
                               rows[j].peak_accounted_bytes == direct.peak_accounted_bytes &&
                               rows[j].diagnostic_code == direct.diagnostic.code &&
                               rows[j].source_index == direct.diagnostic.source_index &&
                               rows[j].byte_start == direct.diagnostic.byte_start &&
                               rows[j].byte_end == direct.diagnostic.byte_end);
                        assert(direct.kind == event.kind && direct.return_i32 == event.return_i32 &&
                               direct.trap_code == event.trap_code && direct.fuel_used == event.fuel_used &&
                               direct.peak_accounted_bytes == event.peak_accounted_bytes &&
                               direct.diagnostic.code == event.diagnostic.code &&
                               direct.diagnostic.source_index == event.diagnostic.source_index &&
                               direct.diagnostic.byte_start == event.diagnostic.byte_start &&
                               direct.diagnostic.byte_end == event.diagnostic.byte_end);
                    }
                    printf("%zu %zu %u %u %u %d %u %llu %u %u %u\n", i, j, fuel, q,
                           event.kind, event.return_i32, event.trap_code, (unsigned long long)event.fuel_used,
                           event.diagnostic.source_index, event.diagnostic.byte_start, event.diagnostic.byte_end);
                    assert(bc_instance_destroy(instance) == BC_OK);
                }
                if (prepared) assert(runs.release(engine, token) == BC_OK);
            }
        }
        assert(bc_program_release(engine, program) == BC_OK);
    }
}

int main(int argc, char **argv) {
    bc_scalar_entry_api api = {0};
    assert(bc_get_scalar_entry_api_v1(2, sizeof(api), &api) == BC_ABI_MISMATCH && !api.revision);
    assert(bc_get_scalar_entry_api_v1(1, sizeof(api) - 1, &api) == BC_ABI_MISMATCH && !api.revision);
    assert(bc_get_scalar_entry_api_v1(1, sizeof(api), NULL) == BC_BAD_ARGUMENT);
    assert(bc_get_scalar_entry_api_v1(1, sizeof(api), &api) == BC_OK);
    assert(api.struct_size == sizeof(api) && api.revision == BC_SCALAR_ENTRY_REVISION && api.max_source_bytes == 4096);

    uint8_t policy[4096];
    const bc_slice ceiling = read_policy(policy, sizeof(policy));
    bc_diagnostic diagnostic = {.struct_size = sizeof(diagnostic)};
    bc_handle engine = 0, unrelated = 0, program = 0, low = 0, high = 0, other = 0;
    assert(bc_engine_create(BC_ABI_REVISION, ceiling, &engine, &diagnostic) == BC_OK);
    if (argc == 2 && (strcmp(argv[1], "--leaf-vectors") == 0 || strcmp(argv[1], "--prepared-vectors") == 0)) {
        leaf_vectors(&api, engine, strcmp(argv[1], "--prepared-vectors") == 0);
        assert(bc_engine_destroy(engine) == BC_OK);
        return 0;
    }
    assert(bc_engine_create(BC_ABI_REVISION, ceiling, &unrelated, &diagnostic) == BC_OK);
    prepared_runs(&api, engine, unrelated);
    scalar_leaf_resume(&api, engine);
    char source[] = "module main; fn i32 identity(i32 x){return x;} fn i32 evaluate(i32 x){return identity(x);}";
    const bc_slice invalid = text("module main; fn i32 evaluate(bool x){return 0;}");
    assert(api.compile(engine, invalid, &program, &diagnostic) == BC_COMPILE_ERROR);
    assert(program == 0 && diagnostic.source_index == 0 && diagnostic.byte_start > 0);
    assert(api.compile(engine, text(source), &program, &diagnostic) == BC_OK);
    memset(source, 0, sizeof(source));

    bc_scalar_entry_info entry = {.struct_size = sizeof(entry)};
    assert(api.entry_info(unrelated, program, &entry, &diagnostic) == BC_INVALID_HANDLE);
    assert(api.entry_info(engine, program, &entry, &diagnostic) == BC_OK);
    assert(entry.parameter_kind == BC_SCALAR_I32 && entry.result_kind == BC_SCALAR_I32);
    bc_entry_info old_entry = {.struct_size = sizeof(old_entry)};
    assert(bc_program_entry_info(engine, program, text("main"), text("evaluate"), &old_entry, &diagnostic) == BC_BAD_ARGUMENT);
    const bc_source legacy = {text("main"), text("module main; pub fn i32 main(){return 7;}")};
    const bc_slice empty = {0};
    assert(bc_compile(engine, &legacy, 1, empty, &other, &diagnostic) == BC_OK);
    assert(api.entry_info(engine, other, &entry, &diagnostic) == BC_BAD_ARGUMENT);
    assert(bc_program_entry_info(engine, other, legacy.module, legacy.module, &old_entry, &diagnostic) == BC_OK);
    assert(old_entry.input_kind == BC_INPUT_NONE);

    char run_buffer[1024];
    const bc_slice run = config(run_buffer, sizeof(run_buffer), 256, 1000);
    assert(bc_instance_create(engine, program, empty, run, &low, &diagnostic) == BC_BAD_ARGUMENT && !low);
    assert(api.instance_create(engine, other, 0, run, &low, &diagnostic) == BC_BAD_ARGUMENT && !low);
    assert(api.instance_create(unrelated, program, 0, run, &low, &diagnostic) == BC_INVALID_HANDLE && !low);
    assert(api.instance_create(engine, program, INT32_MIN, run, &low, &diagnostic) == BC_OK);
    assert(api.instance_create(engine, program, INT32_MAX, run, &high, &diagnostic) == BC_OK);
    assert(bc_program_release(engine, other) == BC_OK);
    assert(bc_program_release(engine, program) == BC_OK);
    assert(bc_engine_destroy(engine) == BC_BUSY);
    bc_event event = {.struct_size = sizeof(event)};
    assert(bc_step(low, 1, &event) == BC_OK && event.kind == BC_YIELD && event.fuel_used > 0);
    event = drive(high);
    assert(event.kind == BC_DONE && event.return_i32 == INT32_MAX);
    assert(bc_step(high, 1, &event) == BC_OK && event.kind == BC_DONE && event.return_i32 == INT32_MAX);
    /* The first instance has already spent fuel. Check the result after resume. */
    for (unsigned visit = 0; visit < 256; ++visit) {
        assert(bc_step(low, 1, &event) == BC_OK);
        if (event.kind != BC_YIELD) break;
    }
    assert(event.kind == BC_DONE && event.return_i32 == INT32_MIN);
    assert(bc_instance_destroy(low) == BC_OK && bc_instance_destroy(high) == BC_OK);

    assert(api.compile(engine, text("module main; fn i32 evaluate(i32 x){return x + 1;}"),
        &program, &diagnostic) == BC_OK);
    assert(api.instance_create(engine, program, INT32_MAX, run, &high, &diagnostic) == BC_OK);
    event = drive(high);
    assert(event.kind == BC_TRAP && event.trap_code == 6 && event.diagnostic.source_index == 0);
    assert(event.diagnostic.byte_start > 0 && event.diagnostic.byte_end > event.diagnostic.byte_start);
    assert(bc_instance_destroy(high) == BC_OK);

    bc_slice limited = config(run_buffer, sizeof(run_buffer), 1, 1000);
    assert(api.instance_create(engine, program, 12, limited, &low, &diagnostic) == BC_OK);
    event = drive(low);
    assert(event.kind == BC_TRAP && event.trap_code == 8 && event.fuel_used == 1);
    assert(bc_instance_destroy(low) == BC_OK);

    limited = config(run_buffer, sizeof(run_buffer), 256, 1000);
    assert(api.instance_create(engine, program, 12, limited, &low, &diagnostic) == BC_OK);
    assert(bc_cancel(low) == BC_OK && bc_cancel(low) == BC_OK);
    event = drive(low);
    assert(event.kind == BC_FAILED && event.diagnostic.code == 33 && event.fuel_used == 0);
    assert(bc_instance_destroy(low) == BC_OK);

    limited = config(run_buffer, sizeof(run_buffer), 256, 100);
    bc_scalar_run_api runs = {0};
    bc_scalar_run bound = {0};
    assert(bc_get_scalar_run_api_v1(1, sizeof(runs), &runs) == BC_OK);
    assert(runs.prepare(engine, program, limited, &bound, &diagnostic) == BC_OK);
    assert(api.instance_create(engine, program, 12, limited, &low, &diagnostic) == BC_OK);
#ifdef _WIN32
    Sleep(150);
#else
    const struct timespec pause = {0, 150000000};
    assert(nanosleep(&pause, NULL) == 0);
#endif
    event = drive(low);
    assert(event.kind == BC_FAILED && event.diagnostic.code == 30);
    assert(bc_instance_destroy(low) == BC_OK);
    /* Binding predates the sleep. Each new Instance gets its own clock. */
    assert(runs.instance_i32(engine, bound, 12, &low, &diagnostic) == BC_OK);
    assert(drive(low).kind == BC_DONE && bc_instance_destroy(low) == BC_OK);

    assert(bc_program_release(engine, program) == BC_OK);
    assert(bc_engine_destroy(engine) == BC_OK && bc_engine_destroy(unrelated) == BC_OK);
#ifdef BC_SCALAR_COMPILE_SESSION_REVISION
    staged_scalar(ceiling, &api, config(run_buffer, sizeof(run_buffer), 256, 1000));
#endif
#ifdef BC_SCALAR_PROJECT_COMPILE_SESSION_REVISION
    staged_scalar_project(ceiling, &api, config(run_buffer, sizeof(run_buffer), 256, 1000), 0);
#ifdef BC_SCALAR_PROJECT_COMPILE_SESSION_REVISION_V2
    staged_scalar_project(ceiling, &api, config(run_buffer, sizeof(run_buffer), 256, 1000), 1);
#endif
#endif
#ifdef BC_SCALAR_I64_ENTRY_REVISION
    scalar_i64(ceiling, &api);
#endif
#ifdef BC_SCALAR_PROJECT_COMPILE_SESSION_REVISION_V3
    scalar_project_v3(ceiling, &api);
    scalar_project_v4(ceiling, &api);
#endif
#ifdef BC_SCALAR_WORK_PROBE
    scalar_work_cases(ceiling, &api);
    output_run_work_cases();
#endif
#ifdef BC_PROJECT_OUTPUT_COMPILE_SESSION_REVISION
    staged_output_project(ceiling);
#endif
    puts("PASS scalar entry query, isolated instances, i32 limits, Fuel, trap spans, cancel and deadline");
    return 0;
}
