#include <assert.h>
#include <pthread.h>
#include <stdio.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>
#include "brownie.h"

#define TEXT(s) ((bc_slice){(const uint8_t *)(s), sizeof(s) - 1})

static bc_slice fixture(const char *path, uint8_t *buffer, size_t capacity) {
    FILE *file = fopen(path, "rb");
    assert(file);
    const size_t length = fread(buffer, 1, capacity, file);
    assert(length > 0 && length < capacity && feof(file) && !ferror(file));
    assert(fclose(file) == 0);
    return (bc_slice){buffer, length};
}

static bc_event next_event(bc_handle instance) {
    bc_event event = {.struct_size = sizeof(event)};
    for (unsigned i = 0; i < 4096; ++i) {
        assert(bc_step(instance, 64, &event) == BC_OK);
        if (event.kind != BC_YIELD) return event;
    }
    assert(0 && "Guest failed to reach an event");
    return event;
}

static void *foreign_thread(void *argument) {
    const bc_handle instance = *(bc_handle *)argument;
    bc_event event = {.struct_size = sizeof(event)};
    assert(bc_step(instance, 1, &event) == BC_WRONG_THREAD);
    assert(bc_cancel(instance) == BC_WRONG_THREAD);
    return NULL;
}

int main(void) {
    static const char source_text[] = "module main;import host::example as api;"
        "pub fn i32 main(){return api::check(41)+35;}";
    static const char catalog[] = "{\"schema\":\"brownie.catalog/1\",\"imports\":["
        "{\"id\":0,\"module\":\"host::example\",\"symbol\":\"check\",\"parameters\":[\"i32\"],"
        "\"result\":\"Result<i32,u32>\",\"effect\":\"read\",\"capability\":\"host.example.check\","
        "\"adapter_revision\":\"v1\"}]}";
    static const uint8_t reply[] = {3, 0, 0, 0, 4, 0, 0, 0, 42, 0, 0, 0};
    const bc_source source = {TEXT("main"), TEXT(source_text)};
    const bc_slice empty = {0};
    bc_abi_info abi = {0};
    assert(bc_get_abi_info_v2(1, sizeof(abi), &abi) == BC_ABI_MISMATCH);
    uint8_t policy_buffer[4096], run_buffer[4096], denied_buffer[4096];
    const bc_slice policy = fixture("examples/policy-host.json", policy_buffer, sizeof(policy_buffer));
    const bc_slice run = fixture("examples/run-host.json", run_buffer, sizeof(run_buffer));
    const bc_slice denied = fixture("run.json", denied_buffer, sizeof(denied_buffer));
    bc_handle engine = 0, program = 0, first = 0, second = 0;
    bc_diagnostic diagnostic = {.struct_size = sizeof(diagnostic)};
    assert(bc_engine_create(2, policy, &engine, &diagnostic) == BC_OK);
    assert(bc_compile(engine, &source, 1, TEXT("{}"), &program, &diagnostic) == BC_POLICY_ERROR && !program);
    assert(bc_compile(engine, &source, 1, TEXT(catalog), &program, &diagnostic) == BC_OK);
    assert(bc_instance_create(engine, program, empty, denied, &first, &diagnostic) == BC_POLICY_ERROR && !first);
    assert(bc_instance_create(engine, program, empty, run, &first, &diagnostic) == BC_OK);
    assert(bc_instance_create(engine, program, empty, run, &second, &diagnostic) == BC_OK);
    const bc_event request = next_event(first);
    const bc_event other = next_event(second);
    assert(request.kind == BC_HOST_REQUEST && other.kind == BC_HOST_REQUEST);
    assert(request.request_id && other.request_id && request.request_id != other.request_id);
    /* The calling thread's TLS is copied by fork. Inherited handles must
       still fail before the child can consume a pending host request. */
    const pid_t child = fork();
    assert(child >= 0);
    if (!child) {
        foreign_thread(&first);
        _exit(0);
    }
    int status;
    assert(waitpid(child, &status, 0) == child && WIFEXITED(status) && WEXITSTATUS(status) == 0);
    pthread_t thread;
    assert(pthread_create(&thread, NULL, foreign_thread, &first) == 0);
    assert(pthread_join(thread, NULL) == 0);
    const bc_slice response = {reply, sizeof(reply)};
    assert(bc_host_reply(first, other.request_id, BC_REPLY_OK, response, &diagnostic) == BC_BAD_ARGUMENT);
    assert(bc_host_reply(first, request.request_id, BC_REPLY_OK, (bc_slice){reply, 1}, &diagnostic) == BC_BAD_ARGUMENT);
    const bc_event waiting = next_event(first);
    assert(waiting.kind == BC_WAIT && waiting.fuel_used == request.fuel_used);
    assert(bc_host_reply(first, request.request_id, BC_REPLY_OK, response, &diagnostic) == BC_OK);
    const bc_event done = next_event(first);
    assert(done.kind == BC_DONE && done.return_i32 == 77);
    assert(bc_cancel(second) == BC_OK);
    assert(bc_host_reply(second, other.request_id, BC_REPLY_OK, response, &diagnostic) == BC_RUN_TERMINATED);
    assert(next_event(second).kind == BC_FAILED);
    assert(bc_instance_destroy(first) == BC_OK && bc_instance_destroy(second) == BC_OK);
    assert(bc_cancel(second) == BC_INVALID_HANDLE);
    assert(bc_program_release(engine, program) == BC_OK && bc_engine_destroy(engine) == BC_OK);
    puts("PASS Linux C ABI: policy, typed replies, stale, forked and foreign handles, cancellation and teardown");
    return 0;
}
