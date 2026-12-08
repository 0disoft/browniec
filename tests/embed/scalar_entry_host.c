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
#include "brownie_scalar_entry.h"

static bc_slice text(const char *value) {
    return (bc_slice){(const uint8_t *)value, strlen(value)};
}

static bc_slice read_policy(uint8_t *buffer, size_t capacity) {
#ifdef _WIN32
    FILE *input = NULL;
    assert(fopen_s(&input, "policy.json", "rb") == 0);
#else
    FILE *input = fopen("policy.json", "rb");
    assert(input);
#endif
    const size_t size = fread(buffer, 1, capacity, input);
    assert(size && size < capacity && feof(input) && !ferror(input));
    assert(fclose(input) == 0);
    return (bc_slice){buffer, size};
}

static bc_slice config(char *buffer, size_t capacity, unsigned fuel, unsigned deadline) {
    const int written = snprintf(buffer, capacity,
        "{\"schema\":\"brownie.run/0.3\",\"entry\":{\"module\":\"main\",\"function\":\"evaluate\"},"
        "\"requires\":[],\"grants\":[],\"limits\":{\"memory_bytes\":16777216,\"object_bytes\":4194304,"
        "\"call_frames\":32,\"input_bytes\":0,\"output_bytes\":0,\"host_request_bytes\":1,"
        "\"host_response_bytes\":1,\"host_calls\":0,\"owner_entries\":1,\"descriptor_entries\":1,"
        "\"fuel\":%u,\"deadline_ms\":%u}}", fuel, deadline);
    assert(written > 0 && (size_t)written < capacity);
    return text(buffer);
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

int main(void) {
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
    assert(bc_engine_create(BC_ABI_REVISION, ceiling, &unrelated, &diagnostic) == BC_OK);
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

    assert(bc_program_release(engine, program) == BC_OK);
    assert(bc_engine_destroy(engine) == BC_OK && bc_engine_destroy(unrelated) == BC_OK);
    puts("PASS scalar entry query, isolated instances, i32 limits, Fuel, trap spans, cancel and deadline");
    return 0;
}
