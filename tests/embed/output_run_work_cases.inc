#include "output_run_probe.h"

enum {OUTPUT_BYTES = 4096, RUN_POLLS = 24000, OWNER_ROWS = 64};
typedef struct output_sample {
    bc_output_work_probe vm;
    bc_compile_step_work heap;
    scalar_work_observation native;
} output_sample;

typedef struct output_peaks {
    size_t dispatches, copied, metadata, cleanup, seal;
    uint64_t allocations, request_bytes, releases;
} output_peaks;

static void begin_output_sample(output_sample *s) {
    *s = (output_sample){0};
    bc_output_work_observe(&s->vm);
    bc_sdk_compile_measure(&s->heap);
    bc_scalar_work_observe(&s->native);
}

static void end_output_sample(void) {
    bc_scalar_work_observe(NULL);
    bc_sdk_compile_measure(NULL);
    bc_output_work_observe(NULL);
}

static void record_output_work(output_peaks *p, const output_sample *s, uint32_t quantum) {
    const bc_output_work_probe *v = &s->vm;
    const uint64_t allocated = s->heap.heap_requests + s->native.native_requests;
    const uint64_t bytes = s->heap.heap_requested_bytes + s->native.native_requested_bytes;
    const uint64_t released = s->heap.heap_releases + s->native.native_releases;
    assert(v->dispatches <= quantum && v->copied <= OUTPUT_BYTES && v->metadata <= 4096);
    assert(v->advances <= 1 && v->cancels <= 1 && v->seals <= 1 && v->expires <= 2);
    assert(v->advances + v->cancels <= 1 && v->owner_swaps <= 1);
    assert(!allocated && !bytes);
    if (v->seals) {
        assert(v->before == 6 && v->dispatches == 1 && v->metadata == 4096 && !v->copied);
        assert(!s->heap.bridge_copied_bytes && !s->heap.bridge_cleared_bytes);
        ++p->seal;
    }
    if (v->before >= 7 || v->cancels) {
        assert(!v->copied && v->dispatches <= 1);
        ++p->cleanup;
    }
#define MAXIMUM(field, n) do { if (p->field < (n)) p->field = (n); } while (0)
    MAXIMUM(dispatches, v->dispatches);
    MAXIMUM(copied, v->copied);
    MAXIMUM(metadata, v->metadata);
    MAXIMUM(allocations, allocated);
    MAXIMUM(request_bytes, bytes);
    MAXIMUM(releases, released);
#undef MAXIMUM
}

static bc_slice output_config(char *buf, size_t capacity, uint64_t fuel, unsigned limit) {
    int n = snprintf(buf, capacity,
        "{\"schema\":\"brownie.run/0.3\",\"entry\":{\"module\":\"main\",\"function\":\"main\"},"
        "\"requires\":[\"brownie.output.emit\"],\"grants\":[\"brownie.output.emit\"],"
        "\"limits\":{\"memory_bytes\":16777216,\"object_bytes\":4194304,\"call_frames\":32,"
        "\"input_bytes\":4096,\"output_bytes\":%u,\"host_request_bytes\":1,\"host_response_bytes\":1,"
        "\"host_calls\":0,\"owner_entries\":32,\"descriptor_entries\":32,\"fuel\":%" PRIu64 ",\"deadline_ms\":1000}}",
        limit, fuel);
    assert(n > 0 && (size_t)n < capacity);
    return (bc_slice){(const uint8_t *)buf, (size_t)n};
}

static bc_handle compile_output_max(bc_handle engine) {
    bc_project_output_compile_session_api api = {0};
    assert(bc_get_project_output_compile_session_api_v1(1, sizeof(api), &api) == BC_OK);
    const bc_source rows[] = {
        {text("helper"), text("module helper; pub fn i32 answer(){return 77;}")},
        {text("main"), text("module main; import helper as h; pub fn i32 main(ref u8[] data){"
                            "output::emit(ref data[0..4096]); return h::answer();}")}
    };
    bc_diagnostic diagnostic = {.struct_size = sizeof(diagnostic)};
    bc_compile_progress progress = {.struct_size = sizeof(progress)};
    bc_compile_step_work work = {.struct_size = sizeof(work)};
    uint64_t token = 0;
    assert(api.begin(engine, rows, 2, text("main"), text("main"), OUTPUT_BYTES, &token, &diagnostic) == BC_OK);
    for (size_t i = 0; i < RUN_POLLS; ++i) {
        assert(api.step(engine, token, &progress, &work, &diagnostic) == BC_OK);
        if (progress.kind == BC_COMPILE_READY) break;
        assert(progress.kind == BC_COMPILE_PENDING && !progress.program);
    }
    assert(progress.kind == BC_COMPILE_READY && progress.program);
    return progress.program;
}

static void add_heap_delta(int64_t *live, const output_sample *s) {
    *live += (int64_t)(s->heap.heap_requests + s->native.native_requests);
    *live -= (int64_t)(s->heap.heap_releases + s->native.native_releases);
}

enum output_end {OUTPUT_DONE, OUTPUT_FUEL, OUTPUT_CANCEL, OUTPUT_QUOTA};
static uint64_t output_run_case(bc_handle engine, bc_handle program, bc_slice input,
                               uint32_t quantum, uint64_t fuel, enum output_end end, output_peaks *peaks) {
    uint64_t copied = 0, prior_fuel = 0;
    bool interrupted_cleanup = false;
    size_t seals = 0, stopped_calls = 0;
    int64_t live = 0;
    output_sample sample;
    bc_event event = {.struct_size = sizeof(event)};
    bc_handle instance = 0;
    bc_diagnostic diagnostic = {.struct_size = sizeof(diagnostic)};
    char config[768];
    bc_slice run = output_config(config, sizeof(config), fuel, end == OUTPUT_QUOTA ? OUTPUT_BYTES - 1 : OUTPUT_BYTES);
    const size_t free_control = available_control(engine);

    begin_output_sample(&sample);
    const uint32_t status = bc_instance_create(engine, program, input, run, &instance, &diagnostic);
    end_output_sample();
    assert(status == BC_OK && instance && !sample.vm.dispatches && !sample.vm.seals);
    add_heap_delta(&live, &sample);
    for (size_t i = 0; i < RUN_POLLS; ++i) {
        const uint32_t work = interrupted_cleanup ? 1u : quantum;
        begin_output_sample(&sample);
        assert(bc_step(instance, work, &event) == BC_OK);
        end_output_sample();
        record_output_work(peaks, &sample, work);
        add_heap_delta(&live, &sample);
        copied += sample.vm.copied;
        seals += sample.vm.seals;
        stopped_calls += sample.vm.before >= 7;
        assert(event.fuel_used >= prior_fuel && event.fuel_used <= fuel);
        if (sample.vm.before >= 7 || interrupted_cleanup) assert(event.fuel_used == prior_fuel);
        prior_fuel = event.fuel_used;
        if (event.kind != BC_YIELD) break;
        assert(!event.payload.data && !event.payload.len);
        const bool before_seal = end == OUTPUT_CANCEL && sample.vm.after == 6;
        const bool failed_seal = end == OUTPUT_FUEL && sample.vm.seals == 1;
        if (!interrupted_cleanup && (before_seal || failed_seal)) {
            assert(copied == OUTPUT_BYTES && seals == (failed_seal ? 1u : 0u));
            for (unsigned retry = 0; retry < 2; ++retry) {
                begin_output_sample(&sample);
                assert(bc_cancel(instance) == BC_OK);
                end_output_sample();
                record_output_work(peaks, &sample, 1);
                add_heap_delta(&live, &sample);
                assert(sample.vm.after >= 7 && sample.vm.cancels == 1);
                assert(!sample.vm.seals && !sample.vm.copied);
                if (!retry && before_seal) assert(sample.vm.before == 6);
                else assert(sample.vm.before >= 7);
            }
            interrupted_cleanup = true;
        }
    }

    if (end == OUTPUT_DONE) {
        assert(event.kind == BC_DONE && event.return_i32 == 77 && copied == OUTPUT_BYTES && seals == 1);
        assert(event.payload.len == input.len && memcmp(event.payload.data, input.data, input.len) == 0);
    } else {
        assert(event.return_i32 == 0 && !event.payload.data && !event.payload.len && stopped_calls > 1);
        if (end == OUTPUT_FUEL) {
            assert(interrupted_cleanup && event.kind == BC_TRAP && event.trap_code == 8 && copied == OUTPUT_BYTES && seals == 1);
        } else {
            assert(event.kind == BC_FAILED && !seals);
            if (end == OUTPUT_CANCEL) assert(interrupted_cleanup && copied == OUTPUT_BYTES && event.diagnostic.code == 33);
            else assert(copied == 0 && event.diagnostic.code == 20);
        }
    }

    const bc_event frozen = event;
    begin_output_sample(&sample);
    assert(bc_cancel(instance) == BC_OK);
    assert(bc_step(instance, 1, &event) == BC_OK);
    end_output_sample();
    assert(!sample.vm.advances && !sample.vm.cancels && !sample.vm.seals && !sample.vm.expires);
    assert(event.kind == frozen.kind && event.payload.data == frozen.payload.data &&
           event.payload.len == frozen.payload.len && event.fuel_used == frozen.fuel_used &&
           event.elapsed_us == frozen.elapsed_us && event.diagnostic.code == frozen.diagnostic.code);

    begin_output_sample(&sample);
    assert(bc_instance_destroy(instance) == BC_OK);
    end_output_sample();
    add_heap_delta(&live, &sample);
    assert(!live && !sample.vm.dispatches && !sample.vm.owner_swaps);
    assert(!sample.heap.heap_requests && !sample.native.native_requests);
    assert(available_control(engine) == free_control);
    assert(bc_step(instance, 1, &event) == BC_INVALID_HANDLE);
    return frozen.fuel_used;
}

static bc_event finish_large_output(bc_handle instance) {
    bc_event event = {.struct_size = sizeof(event)};
    for (size_t i = 0; i < RUN_POLLS; ++i) {
        assert(bc_step(instance, 64, &event) == BC_OK);
        if (event.kind != BC_YIELD) break;
    }
    assert(event.kind == BC_DONE && event.payload.len == OUTPUT_BYTES);
    return event;
}

static void output_saturated_cleanup(bc_handle engine, bc_handle first, bc_slice input) {
    bc_diagnostic diagnostic = {.struct_size = sizeof(diagnostic)};
    bc_handle programs[OWNER_ROWS] = {first};
    bc_handle instances[OWNER_ROWS] = {0};
    const bc_source row = {text("main"), text("module main; pub fn i32 main(){return 0;}")};
    for (size_t i = 1; i + 1 < OWNER_ROWS; ++i)
        assert(bc_compile(engine, &row, 1, (bc_slice){0}, &programs[i], &diagnostic) == BC_OK);
    const bc_handle other = programs[OWNER_ROWS-1] = compile_output_max(engine);
    char json[768];
    bc_slice config_json = output_config(json, sizeof(json), 10000000, OUTPUT_BYTES);
    for (size_t i = 0; i < OWNER_ROWS; ++i) {
        assert(bc_instance_create(engine, i ? other : first, input, config_json, &instances[i], &diagnostic) == BC_OK);
    }
    const bc_handle neighbor = instances[OWNER_ROWS-1];
    const bc_event retained = finish_large_output(neighbor);
    (void)finish_large_output(instances[0]);
    assert(bc_program_release(engine, first) == BC_OK);

    output_sample sample;
    begin_output_sample(&sample);
    assert(bc_instance_destroy(instances[0]) == BC_OK);
    end_output_sample();
    const size_t moved = sample.vm.moved_bytes;
    assert(!sample.vm.dispatches && sample.vm.owner_swaps == 3 && moved == sample.heap.bridge_copied_bytes);
    assert(!sample.heap.heap_requests && !sample.native.native_requests);

    /* Oldest remaining pending output after removing the first row. */
    begin_output_sample(&sample);
    assert(bc_cancel(instances[1]) == BC_OK);
    end_output_sample();
    assert(sample.vm.owner_swaps == 1 && sample.vm.moved_bytes == sample.heap.bridge_copied_bytes);
    const size_t cancelled_moved = sample.vm.moved_bytes;
    bc_event event = {.struct_size = sizeof(event)};
    assert(bc_step(instances[1], 1, &event) == BC_OK && event.kind == BC_FAILED && event.diagnostic.code == 33);
    assert(bc_step(neighbor, 1, &event) == BC_OK && event.kind == BC_DONE && event.payload.data == retained.payload.data);
    assert(memcmp(event.payload.data, input.data, input.len) == 0);

    for (size_t i = 1; i < OWNER_ROWS; ++i) {
        assert(bc_instance_destroy(instances[i]) == BC_OK);
        assert(bc_program_release(engine, programs[i]) == BC_OK);
    }
    printf("PASS full tables: destroy swapped three rows (%zu bridge bytes), cancel swapped one (%zu bytes)\n",
           moved, cancelled_moved);
}

static void output_run_work_cases(void) {
    uint8_t policy_storage[4096], bytes[OUTPUT_BYTES];
    const bc_slice policy = read_policy_file("policy-output.json", policy_storage, sizeof(policy_storage));
    for (size_t i = 0; i < sizeof(bytes); ++i) bytes[i] = (uint8_t)(i * 73 + 9);
    const bc_slice input = {bytes, sizeof(bytes)};
    bc_handle engine = 0;
    bc_diagnostic diagnostic = {.struct_size = sizeof(diagnostic)};
    assert(bc_engine_create(BC_ABI_REVISION, policy, &engine, &diagnostic) == BC_OK);
    const size_t full_control = available_control(engine);
    const bc_handle program = compile_output_max(engine);

    output_peaks peaks = {0};
    const uint64_t exact = output_run_case(engine, program, input, 1, 10000000, OUTPUT_DONE, &peaks);
    assert(exact > 512 && exact < 10000000);
    assert(output_run_case(engine, program, input, 64, exact, OUTPUT_DONE, &peaks) == exact);
    assert(output_run_case(engine, program, input, 4096, exact, OUTPUT_DONE, &peaks) == exact);
    assert(output_run_case(engine, program, input, 4096, exact - 1, OUTPUT_FUEL, &peaks) == exact - 512);
    (void)output_run_case(engine, program, input, 64, exact, OUTPUT_CANCEL, &peaks);
    (void)output_run_case(engine, program, input, 64, exact, OUTPUT_QUOTA, &peaks);
    assert(peaks.copied == OUTPUT_BYTES && peaks.metadata == 4096 && peaks.seal == 4 && peaks.cleanup > 3);
    printf("PASS output runtime: fuel=%" PRIu64 ", dispatch=%zu, copy=%zu, metadata=%zu, "
           "step/cancel heap requests=%" PRIu64 " (%" PRIu64 " bytes), releases=%" PRIu64 ", cleanup calls=%zu\n",
           exact, peaks.dispatches, peaks.copied, peaks.metadata, peaks.allocations, peaks.request_bytes, peaks.releases, peaks.cleanup);

    output_saturated_cleanup(engine, program, input);
    assert(available_control(engine) == full_control && bc_engine_destroy(engine) == BC_OK);
}
