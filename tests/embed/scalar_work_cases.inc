#include "scalar_work_probe.h"
#include <inttypes.h>

enum {WORK_BEGIN = 0, WORK_CANCEL = 15, WORK_PHASES = 16, WORK_STEPS = 12000,
      WORK_FILES = 4, WORK_FILE_BYTES = 4096, WORK_CONTROL = 1048576};

typedef struct work_peak {
    unsigned calls, copying_steps;
    uint64_t bytes, copies, clears, fuel, total_fuel, published_ir;
    uint64_t requests, releases, native_bytes, native_requests, native_releases;
    uint32_t metadata, reads, prep_copies;
} work_peak;

static void record_work(work_peak *peak, const bc_compile_step_work *work,
                        const scalar_work_observation *native) {
    ++peak->calls;
    peak->copying_steps += work->bridge_copied_bytes != 0;
    peak->total_fuel += native->compile_fuel;
    if (native->published_ir) peak->published_ir = native->published_ir;
#define MAXIMUM(member, value) do { if (peak->member < (value)) peak->member = (value); } while (0)
    MAXIMUM(bytes, work->heap_requested_bytes);
    MAXIMUM(copies, work->bridge_copied_bytes + native->snapshot_bridge_bytes + native->entry_name_bytes);
    MAXIMUM(clears, work->bridge_cleared_bytes);
    MAXIMUM(fuel, native->compile_fuel);
    MAXIMUM(requests, work->heap_requests);
    MAXIMUM(releases, work->heap_releases);
    MAXIMUM(native_bytes, native->native_requested_bytes);
    MAXIMUM(native_requests, native->native_requests);
    MAXIMUM(native_releases, native->native_releases);
    MAXIMUM(metadata, work->metadata_bound);
    MAXIMUM(reads, work->preparation_read_bytes_bound);
    MAXIMUM(prep_copies, work->preparation_copy_bytes_bound);
#undef MAXIMUM
}

static void print_work(unsigned revision, unsigned phase, const work_peak *peak) {
    if (!peak->calls) return;
    printf("work v%u phase=%u calls=%u prep=%u/%u/%u fuel=%" PRIu64
           " heap=%" PRIu64 "/%" PRIu64 "/%" PRIu64
           " native=%" PRIu64 "/%" PRIu64 "/%" PRIu64 " bridge=%" PRIu64 "/%" PRIu64 "\n",
           revision, phase, peak->calls, peak->metadata, peak->reads, peak->prep_copies, peak->fuel,
           peak->requests, peak->bytes, peak->releases, peak->native_requests, peak->native_bytes,
           peak->native_releases, peak->copies, peak->clears);
}

static size_t available_control(bc_handle engine) {
    size_t low = 1, high = WORK_CONTROL + 1;
    while (low < high) {
        const size_t bytes = low + (high - low) / 2;
        const uint32_t status = bc_scalar_work_control(engine, bytes, false);
        if (status == BC_OK) {
            assert(bc_scalar_work_control(engine, bytes, true) == BC_OK);
            low = bytes + 1;
        } else {
            assert(status == BC_RESOURCE_LIMIT);
            high = bytes;
        }
    }
    return low - 1;
}

static uint32_t observe_begin(const bc_scalar_project_compile_session_api *api, bc_handle engine,
                              const bc_source *rows, bc_slice scope, bc_slice function,
                              uint64_t *token, bc_diagnostic *diagnostic,
                              bc_compile_step_work *work, scalar_work_observation *native) {
    *work = (bc_compile_step_work){0};
    *native = (scalar_work_observation){0};
    bc_sdk_compile_measure(work);
    bc_scalar_work_observe(native);
    const uint32_t status = api->begin(engine, rows, WORK_FILES, scope, function, token, diagnostic);
    bc_scalar_work_observe(NULL);
    bc_sdk_compile_measure(NULL);
    return status;
}

static uint64_t work_begin(const bc_scalar_project_compile_session_api *api, bc_handle engine,
                           const bc_source *rows, bc_slice scope, bc_slice function, work_peak *peak) {
    bc_diagnostic diagnostic = {.struct_size = sizeof(diagnostic)};
    bc_compile_step_work work;
    scalar_work_observation native;
    uint64_t token = 0;
    assert(observe_begin(api, engine, rows, scope, function, &token, &diagnostic, &work, &native) == BC_OK && token);
    uint64_t names = 0;
    for (unsigned i = 0; i < WORK_FILES; ++i) names += rows[i].module.len;
    assert(native.checked_rows == WORK_FILES && native.source_rows == WORK_FILES && native.saved_rows == WORK_FILES);
    assert(native.source_bytes == WORK_FILES * WORK_FILE_BYTES && native.source_name_bytes == names);
    assert(native.entry_name_bytes == scope.len + function.len && native.snapshot_bridge_bytes > 0 && native.snapshot_bridge_bytes <= 24 * 1024);
    assert(native.native_requests == 2 && native.native_requested_bytes <= 24 * 1024 && !native.native_releases);
    assert(work.heap_requests == 1 && work.heap_requested_bytes == WORK_FILES * WORK_FILE_BYTES && !work.heap_releases);
    record_work(peak, &work, &native);
    return token;
}

static void work_cancel(const bc_scalar_project_compile_session_api *api, bc_handle engine, uint64_t token,
                        work_peak *peak) {
    bc_compile_step_work work = {0};
    scalar_work_observation native = {0};
    bc_sdk_compile_measure(&work);
    bc_scalar_work_observe(&native);
    const uint32_t status = api->cancel(engine, token);
    bc_scalar_work_observe(NULL);
    bc_sdk_compile_measure(NULL);
    assert(status == BC_OK);
    assert(!work.heap_requests && !work.heap_requested_bytes && work.heap_releases >= 1 && work.heap_releases <= 2);
    assert(!native.native_requests && !native.native_requested_bytes && native.native_releases >= 2 &&
           native.native_releases <= 3);
    assert(!native.checked_rows && !native.source_rows && !native.saved_rows);
    assert(!work.bridge_copied_bytes && !work.bridge_cleared_bytes);
    record_work(peak, &work, &native);
}

static uint32_t work_step(const bc_scalar_project_compile_session_api *api, bc_handle engine, uint64_t token,
                          bc_compile_progress *progress, bc_compile_step_work *work, work_peak *peaks) {
    bc_diagnostic diagnostic = {.struct_size = sizeof(diagnostic)};
    scalar_work_observation native = {0};
    bc_scalar_work_observe(&native);
    const uint32_t status = api->step(engine, token, progress, work, &diagnostic);
    bc_scalar_work_observe(NULL);
    if (status != BC_OK && status != BC_ALLOCATION_ERROR)
        fprintf(stderr, "scalar work v%u phase=%u batch=%" PRIu64 " status=%u at=%u/%u/%u msg=%.*s\n",
                api->revision, work->phase, (uint64_t)progress->batches, status,
                diagnostic.source_index, diagnostic.byte_start, diagnostic.byte_end,
                (int)sizeof(diagnostic.message), diagnostic.message);
    assert(work->phase > WORK_BEGIN && work->phase < WORK_CANCEL);
    assert(progress->kind == BC_COMPILE_READY || !progress->program);
    assert(!native.checked_rows && !native.source_rows && !native.saved_rows);
    assert(work->metadata_bound <= 4096 && work->preparation_read_bytes_bound <= 65 * WORK_FILE_BYTES &&
           work->preparation_copy_bytes_bound <= 256);
    assert(work->heap_requests <= 1 && work->heap_requested_bytes <= 224 * 1024 && work->heap_releases <= 2);
    assert(native.native_requests <= 1 && native.native_requested_bytes <= 32 * 1024 && native.native_releases <= 2);
    const uint64_t fuel_bound = work->phase == BC_COMPILE_VERIFY
        ? (api->revision < 3 ? 38u : 24u) * 4096u : 4096u;
    assert(work->bridge_copied_bytes <= 24 * 1024 && work->bridge_cleared_bytes <= 4096 &&
           native.compile_fuel <= fuel_bound);
    record_work(&peaks[work->phase], work, &native);
    return status;
}

static void assert_stale(const bc_scalar_project_compile_session_api *api, bc_handle engine, uint64_t token) {
    bc_compile_progress progress = {.struct_size = sizeof(progress)};
    bc_compile_step_work work = {.struct_size = sizeof(work)};
    bc_diagnostic diagnostic = {.struct_size = sizeof(diagnostic)};
    assert(api->cancel(engine, token) == BC_INVALID_HANDLE);
    assert(api->step(engine, token, &progress, &work, &diagnostic) == BC_INVALID_HANDLE && !progress.program);
}

static void scalar_work_profile(const bc_scalar_project_compile_session_api *api, bc_slice policy,
                                const bc_scalar_entry_api *entry) {
    const bool helpers = api->revision >= 3;
    const bool wide = api->revision == 4;
    const char *type = wide ? "i64" : "i32";
    uint8_t files[WORK_FILES][WORK_FILE_BYTES];
    char names[WORK_FILES][2] = {"a", "b", "c", "d"};
    char scope[] = "a", function[] = "run";
    const bc_slice scope_id = text(scope), function_id = text(function);
    bc_source rows[WORK_FILES];
    for (unsigned i = 0; i < WORK_FILES; ++i) {
        char *file = (char *)files[i];
        const char *name = i ? "work" : "run";
        const int prefix = i + 1 < WORK_FILES
            ? snprintf(file, WORK_FILE_BYTES, "module %s; import %s as m;", names[i], names[i+1])
            : snprintf(file, WORK_FILE_BYTES, "module %s;", names[i]);
        assert(prefix > 0 && prefix < WORK_FILE_BYTES);
        int used = prefix;
        if (helpers) {
            const int size = snprintf(file + used, WORK_FILE_BYTES - (size_t)used,
                "pub fn %s %s(%s x){return local(x);} fn %s local(%s x){", type, name, type, type, type);
            assert(size > 0 && size < WORK_FILE_BYTES - used);
            used += size;
        } else {
            const int size = snprintf(file + used, WORK_FILE_BYTES - (size_t)used,
                "pub fn %s %s(%s x){", type, name, type);
            assert(size > 0 && size < WORK_FILE_BYTES - used);
            used += size;
        }
        const int size = i + 1 < WORK_FILES
            ? snprintf(file + used, WORK_FILE_BYTES - (size_t)used, "return m::work(x);}")
            : snprintf(file + used, WORK_FILE_BYTES - (size_t)used,
                "let %s a=x+1; let %s b=a+1; let %s c=b+1; let %s d=c+1;"
                "let %s e=d+1; let %s f=e+1; let %s g=f+1; let %s h=g+1;"
                "if(x>=0){return h;}else{return x;}}", type,type,type,type,type,type,type,type);
        assert(size > 0 && size < WORK_FILE_BYTES - used);
        used += size;
        memset(file + used, ' ', WORK_FILE_BYTES - (size_t)used);
        rows[i] = (bc_source){text(names[i]), {files[i], sizeof(files[i])}};
    }
    assert(api->max_file_bytes == WORK_FILE_BYTES && api->max_source_bytes == WORK_FILES * WORK_FILE_BYTES &&
           api->max_source_files == WORK_FILES);
    bc_handle engine = 0, program = 0;
    bc_diagnostic diagnostic = {.struct_size = sizeof(diagnostic)};
    bc_compile_progress progress = {.struct_size = sizeof(progress)};
    bc_compile_step_work work = {.struct_size = sizeof(work)};
    assert(bc_engine_create(BC_ABI_REVISION, policy, &engine, &diagnostic) == BC_OK);
    const size_t empty_budget = available_control(engine);
    work_peak peaks[WORK_PHASES] = {0};
    unsigned first[WORK_PHASES] = {0}, last[WORK_PHASES] = {0}, terminal = 0;
    uint64_t total_bridge = 0, guest_fuel;

    uint64_t token = work_begin(api, engine, rows, scope_id, function_id, &peaks[WORK_BEGIN]);
    files[0][0] = 0;
    names[0][0] = scope[0] = function[0] = '?';
    for (unsigned calls = 1; calls <= WORK_STEPS; ++calls) {
        assert(work_step(api, engine, token, &progress, &work, peaks) == BC_OK);
        total_bridge += work.bridge_copied_bytes;
        if (progress.kind == BC_COMPILE_READY) {
            assert(work.phase == BC_COMPILE_PUBLISH && progress.program);
            terminal = calls;
            program = progress.program;
            break;
        }
        assert(progress.kind == BC_COMPILE_PENDING && !progress.program);
        if (!first[work.phase]) first[work.phase] = calls;
        last[work.phase] = calls;
    }
    assert(terminal && peaks[BC_COMPILE_BODY].fuel && peaks[BC_COMPILE_VERIFY].fuel);
    assert(peaks[BC_COMPILE_VERIFY].copying_steps == 1);
    uint64_t total_fuel = 0;
    for (unsigned phase = 1; phase < WORK_CANCEL; ++phase) total_fuel += peaks[phase].total_fuel;
    const uint64_t ir = peaks[BC_COMPILE_PUBLISH].published_ir;
    const uint64_t control = peaks[BC_PROJECT_COMPILE_ENTRY].native_bytes;
    assert(ir && control);
    if (api->revision >= 2)
        assert(peaks[BC_SCALAR_PROJECT_COMPILE_CONTEXT].fuel && peaks[BC_SCALAR_PROJECT_COMPILE_SIGNATURES].fuel);
    files[0][0] = 'm';
    names[0][0] = scope[0] = 'a';
    function[0] = 'r';
    assert_stale(api, engine, token);
    const size_t live_budget = available_control(engine);
    assert(live_budget < empty_budget);

    // Check both ends of each public pending phase, including before any step.
    unsigned checkpoints = 0;
    for (unsigned phase = WORK_BEGIN; phase < WORK_CANCEL; ++phase) {
        if (phase && !first[phase]) continue;
        const unsigned points[] = {first[phase], last[phase]};
        for (unsigned side = 0; side < (points[0] == points[1] ? 1u : 2u); ++side) {
            const uint64_t previous = token;
            token = work_begin(api, engine, rows, scope_id, function_id, &peaks[WORK_BEGIN]);
            assert(previous != token);
            assert_stale(api, engine, previous);
            for (unsigned n = 0; n < points[side]; ++n) {
                assert(work_step(api, engine, token, &progress, &work, peaks) == BC_OK);
                assert(progress.kind == BC_COMPILE_PENDING && !progress.program);
            }
            if (phase) assert(work.phase == phase);
            work_cancel(api, engine, token, &peaks[WORK_CANCEL]);
            assert_stale(api, engine, token);
            assert(available_control(engine) == live_budget);
            ++checkpoints;
        }
    }
    assert(checkpoints >= 10);
    // Exercise the maximum identity and selector sizes while begin still owns the snapshot.
    char long_names[WORK_FILES][128], long_function[64];
    bc_source named[WORK_FILES];
    for (unsigned i = 0; i < WORK_FILES; ++i) {
        memset(long_names[i], 'a' + (int)i, sizeof(long_names[i]));
        named[i] = (bc_source){{(const uint8_t *)long_names[i], sizeof(long_names[i])}, rows[i].source_utf8};
    }
    memset(long_function, 'f', sizeof(long_function));
    token = work_begin(api, engine, named, named[0].module,
                       (bc_slice){(const uint8_t *)long_function, sizeof(long_function)}, &peaks[WORK_BEGIN]);
    work_cancel(api, engine, token, &peaks[WORK_CANCEL]);
    assert_stale(api, engine, token);
    assert(available_control(engine) == live_budget);

    // Fail the next runtime allocation after preparation. The final call
    // must refund the candidate and invalidate the token while the old Program stays live.
    token = work_begin(api, engine, rows, scope_id, function_id, &peaks[WORK_BEGIN]);
    for (unsigned n = 1; n < terminal; ++n) {
        assert(work_step(api, engine, token, &progress, &work, peaks) == BC_OK);
        assert(progress.kind == BC_COMPILE_PENDING && !progress.program);
    }
    bc_scalar_work_fail_allocation();
    assert(work_step(api, engine, token, &progress, &work, peaks) == BC_ALLOCATION_ERROR);
    assert(work.phase == BC_COMPILE_PUBLISH && work.heap_requests && progress.kind == BC_COMPILE_FAILED &&
           !progress.program);
    assert_stale(api, engine, token);
    assert(available_control(engine) == live_budget);

    // A partial begin can reserve its Program wrapper but run out of quota
    // before copying the sources. It still restores the exact reservation.
    assert(live_budget > 1024 && bc_scalar_work_control(engine, live_budget - 1024, false) == BC_OK);
    scalar_work_observation rejected;
    token = UINT64_MAX;
    assert(observe_begin(api, engine, rows, scope_id, function_id, &token, &diagnostic, &work, &rejected) ==
           BC_RESOURCE_LIMIT);
    assert(!token && available_control(engine) == 1024);
    assert(rejected.native_requests == 1 && rejected.native_releases == 1 && !rejected.source_rows &&
           !work.heap_requests && !work.heap_releases);
    assert(bc_scalar_work_control(engine, live_budget - 1024, true) == BC_OK);

    // A rejection midway through the begin snapshot also returns the same budget.
    files[WORK_FILES-1][0] = 0xff;
    token = UINT64_MAX;
    assert(observe_begin(api, engine, rows, scope_id, function_id, &token, &diagnostic, &work, &rejected) ==
           BC_COMPILE_ERROR);
    assert(!token && diagnostic.source_index == WORK_FILES - 1);
    assert(rejected.source_rows == WORK_FILES && !rejected.saved_rows &&
           rejected.native_requests == 2 && rejected.native_releases == 2 &&
           work.heap_requests == 1 && work.heap_releases == 1);
    assert(available_control(engine) == live_budget);

    char config_bytes[1024];
    const bc_slice run = config_entry(config_bytes, sizeof(config_bytes), scope, function, 256, 1000);
    bc_handle instance = 0;
    if (wide) {
        bc_scalar_i64_entry_api i64 = {0};
        assert(bc_get_scalar_i64_entry_api_v1(1, sizeof(i64), &i64) == BC_OK);
        assert(i64.instance_create(engine, program, 69, run, &instance, &diagnostic) == BC_OK);
        bc_scalar_i64_event event = {.struct_size = sizeof(event)};
        for (unsigned n = 0; n < 256; ++n) {
            assert(i64.step(instance, 1, &event) == BC_OK);
            if (event.kind != BC_YIELD) break;
        }
        assert(event.kind == BC_DONE && event.return_i64 == 77);
        guest_fuel = event.fuel_used;
    } else {
        assert(entry->instance_create(engine, program, 69, run, &instance, &diagnostic) == BC_OK);
        const bc_event event = drive(instance);
        assert(event.kind == BC_DONE && event.return_i32 == 77);
        guest_fuel = event.fuel_used;
    }
    assert(bc_instance_destroy(instance) == BC_OK && bc_program_release(engine, program) == BC_OK);
    assert(available_control(engine) == empty_budget && bc_engine_destroy(engine) == BC_OK);
    for (unsigned phase = 0; phase < WORK_PHASES; ++phase) print_work(api->revision, phase, &peaks[phase]);
    printf("summary v%u bridge=%" PRIu64 " control=%" PRIu64 " ir=%016" PRIx64
           " compile_fuel=%" PRIu64 " guest_fuel=%" PRIu64 "\n",
           api->revision, total_bridge, control, ir, total_fuel, guest_fuel);
    printf("PASS scalar work v%u: %u steps, %u cancellation boundaries, begin and publication rollback\n",
           api->revision, terminal, checkpoints + 1);
}

static void scalar_work_cases(bc_slice policy, const bc_scalar_entry_api *entry) {
    // The maximum padded eight-function shape exercises more than 10M
    // compiler Fuel. Leave the ordinary fixture and its run limits intact.
    char compile_policy[4096];
    assert(policy.len < sizeof(compile_policy));
    memcpy(compile_policy, policy.data, policy.len);
    compile_policy[policy.len] = '\0';
    const char field[] = "\"fuel\": 10000000";
    char *fuel = strstr(compile_policy, field);
    const char *engine = strstr(compile_policy, "\"engine\"");
    assert(fuel && engine && fuel < engine);
    fuel[sizeof("\"fuel\": ") - 1] = '2';
    policy = text(compile_policy);
    typedef uint32_t (BC_CALL *query)(uint32_t, uint32_t, bc_scalar_project_compile_session_api *);
    const query queries[] = {bc_get_scalar_project_compile_session_api_v1, bc_get_scalar_project_compile_session_api_v2,
        bc_get_scalar_project_compile_session_api_v3, bc_get_scalar_project_compile_session_api_v4};
    for (uint32_t i = 0; i < sizeof(queries) / sizeof(*queries); ++i) {
        bc_scalar_project_compile_session_api api = {0};
        assert(queries[i](i + 1, sizeof(api), &api) == BC_OK && api.revision == i + 1);
        scalar_work_profile(&api, policy, entry);
    }
}
