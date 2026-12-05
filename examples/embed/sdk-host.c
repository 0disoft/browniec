/* Two ABI revision 2 examples. Build inside the extracted embed directory. */
#include "brownie.h"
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

int main(int argc, char **argv) {
    if (argc != 2 || (strcmp(argv[1], "bytes") && strcmp(argv[1], "host"))) {
        fputs("usage: sdk-host bytes|host\n", stderr);
        return EXIT_FAILURE;
    }
    const int host = !strcmp(argv[1], "host");
    bc_abi_info abi = {0};
    if (!report(bc_get_abi_info_v2(BC_ABI_REVISION, sizeof(abi), &abi), "bc_get_abi_info_v2", NULL) ||
        abi.struct_size != sizeof(abi) || abi.abi_revision != BC_ABI_REVISION || abi.pointer_bits != 64 ||
        abi.slice_size != sizeof(bc_slice) || abi.source_size != sizeof(bc_source) ||
        abi.diagnostic_size != sizeof(bc_diagnostic) || abi.event_size != sizeof(bc_event) ||
        abi.entry_info_size != sizeof(bc_entry_info)) return EXIT_FAILURE;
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
