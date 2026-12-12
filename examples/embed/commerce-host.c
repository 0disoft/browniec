/* Run from the Linux SDK root. All fixtures are local and trusted.
   Only the explicitly granted demo can reach the in-memory file adapter. */
#include "brownie_scalar_entry.h"
#include <errno.h>
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define TEXT(s) ((bc_slice){(const uint8_t *)(s), sizeof(s)-1})
#define COUNT(a) (sizeof(a)/sizeof((a)[0]))

static bc_handle engine;
static bc_scalar_entry_api scalar;
static bc_diagnostic diag = {.struct_size = sizeof(diag)};
static bc_slice scalar_run, packet_run, denied_run, granted_run;

static int ok(uint32_t status, const char *op) {
    if (status == BC_OK) return 1;
    fprintf(stderr, "%s failed (status %" PRIu32 ")\n", op, status);
    return 0;
}

static bc_slice load(const char *path, uint8_t storage[4097]) {
    FILE *f = fopen(path, "rb");
    if (!f) { perror(path); return (bc_slice){0}; }
    size_t n = fread(storage, 1, 4097, f);
    int valid = n && n <= 4096 && feof(f) && !ferror(f);
    if (fclose(f) || !valid) {
        fprintf(stderr, "Invalid fixture %s\n", path);
        return (bc_slice){0};
    }
    return (bc_slice){storage, n};
}

enum rule { SHIPPING, COUPON, HEADER, CHECKSUM, TOTAL, OVERFLOW, LOOP, FILE_READ, RULES };
static bc_handle programs[RULES];
static bc_scalar_run_api runs;
static bc_scalar_eval_api evaluator;
static bc_scalar_batch_api batch;
static bc_scalar_run tokens[RULES]; /* Program release also releases its configuration. */
static const char *const sources[] = {
    "examples/shipping-fee.brc", "examples/coupon-checkout.brc",
    "examples/ledger-header.brc", "examples/ledger-checksum.brc", "examples/ledger-total.brc"
};
static const char catalog[] = "{\"schema\":\"brownie.catalog/1\",\"imports\":["
    "{\"id\":0,\"module\":\"host::file\",\"symbol\":\"read\",\"parameters\":[\"i32\"],"
    "\"result\":\"Result<i32,u32>\",\"effect\":\"read\",\"capability\":\"host.file.read\","
    "\"adapter_revision\":\"v1\"}]}";

static int typed(enum rule r) {
    return r == SHIPPING || r == COUPON || r == OVERFLOW || r == LOOP;
}

static int prepare(enum rule r, bc_slice code) {
    if (!code.len) return 0;
    bc_source src = {TEXT("main"), code};
    bc_slice imports = r == FILE_READ ? TEXT(catalog) : (bc_slice){0};
    uint32_t status = typed(r) ? scalar.compile(engine, code, &programs[r], &diag)
        : bc_compile(engine, &src, 1, imports, &programs[r], &diag);
    if (status == BC_OK && typed(r))
        return ok(runs.prepare(engine, programs[r], scalar_run, &tokens[r], &diag), "prepare run");
    if (status == BC_OK) return 1;
    fprintf(stderr, "Rule %d compile failed (%u) %s\n", r, status, diag.message);
    return 0;
}

/* A request for file ID 41, followed by a fixed i32 reply. No filesystem I/O. */
static int mock_read(bc_handle instance, const bc_event *ev) {
    static const uint8_t request[] = {1,0,3,0,0,0,4,0,0,0,41,0,0,0};
    static const uint8_t reply[] = {3,0,0,0,4,0,0,0,42,0,0,0};
    return ev->import_id == 0 && ev->request_id && ev->payload.len == sizeof request &&
        !memcmp(ev->payload.data, request, sizeof request) &&
        ok(bc_host_reply(instance, ev->request_id, BC_REPLY_OK,
                         (bc_slice){reply, sizeof reply}, &diag), "reply");
}

/* A step quantum bounds one call. The run configuration bounds total Fuel.
   Copy only terminal scalar data. No event slice survives destruction. */
struct result { int32_t value; uint32_t trap; uint64_t fuel; };
static int terminal(bc_event ev, int allow_read, struct result *out) {
    if (ev.kind == BC_DONE && !ev.payload.len) {
        *out = (struct result){.value = ev.return_i32, .fuel = ev.fuel_used};
        return 1;
    }
    if (ev.kind == BC_TRAP && ev.trap_code && !allow_read) {
        *out = (struct result){.trap = ev.trap_code, .fuel = ev.fuel_used};
        return 1;
    }
    fprintf(stderr, "Unexpected event %u %s\n", ev.kind, ev.diagnostic.message);
    return 0;
}

static int drive(bc_handle instance, int allow_read, struct result *out) {
    int replied = 0;
    for (unsigned i = 0; i < 4096; ++i) {
        bc_event ev = {.struct_size = sizeof(ev)};
        if (!ok(bc_step(instance, 64, &ev), "step")) return 0;
        if (ev.kind == BC_YIELD) continue;
        if (ev.kind == BC_HOST_REQUEST && allow_read && !replied) {
            if (!mock_read(instance, &ev)) return 0;
            replied = 1;
            continue;
        }
        return replied == allow_read && terminal(ev, allow_read, out);
    }
    return 0;
}

static int run(enum rule r, int32_t arg, bc_slice bytes, struct result *out) {
    if (typed(r)) {
        bc_event ev = {.struct_size = sizeof(ev)};
        return ok(evaluator.eval_i32(engine, tokens[r], arg, &ev), "eval_i32") && terminal(ev, 0, out);
    }
    bc_handle instance = 0;
    uint32_t status = bc_instance_create(engine, programs[r], bytes, r == FILE_READ ? granted_run : packet_run,
                                         &instance, &diag);
    if (!ok(status, "instance_create")) return 0;
    int passed = drive(instance, r == FILE_READ, out);
    return ok(bc_instance_destroy(instance), "instance_destroy") && passed;
}

static int number(char **cursor, int32_t *value) {
    char *end;
    errno = 0;
    intmax_t n = strtoimax(*cursor, &end, 10);
    if (errno || end == *cursor || n < INT32_MIN || n > INT32_MAX) return 0;
    *value = (int32_t)n;
    *cursor = end;
    return 1;
}

static int check_csv(enum rule r, const char *path) {
    uint8_t data[4097];
    bc_slice csv = load(path, data);
    if (!csv.len || memchr(data, 0, csv.len)) return 0;
    data[csv.len] = 0;
    char *p = (char *)data;
    int32_t inputs[BC_SCALAR_BATCH_MAX], expected[BC_SCALAR_BATCH_MAX];
    bc_scalar_batch_result results[BC_SCALAR_BATCH_MAX];
    while (*p) {
        uint32_t n = 0;
        while (*p && n < BC_SCALAR_BATCH_MAX) {
            if (!number(&p, &inputs[n]) || *p++ != ',' || !number(&p, &expected[n])) return 0;
            if (*p == '\r') ++p;
            if (*p && *p++ != '\n') return 0;
            ++n;
        }
        if (!ok(batch.eval_i32(engine, tokens[r], inputs, n, results, BC_SCALAR_BATCH_MAX), "batch eval")) return 0;
        for (uint32_t i = 0; i < n; ++i) {
            if (results[i].kind != BC_DONE || results[i].value != expected[i]) return 0;
            printf("%s input=%" PRId32 " BC_DONE value=%" PRId64 "\n",
                   r == COUPON ? "coupon" : "shipping", inputs[i], results[i].value);
        }
    }
    return 1;
}

static int check_packets(void) {
    static const struct { const char *name; int32_t expected; size_t size; uint8_t bytes[262]; } cases[] = {
#include "ledger-cases.h"
    };
    const enum rule stages[] = {HEADER, CHECKSUM, TOTAL};
    for (size_t i = 0; i < COUNT(cases); ++i) {
        bc_slice packet = {cases[i].bytes, cases[i].size};
        struct result result;
        for (size_t j = 0; j < COUNT(stages); ++j) {
            if (!run(stages[j], 0, packet, &result) || result.trap) return 0;
            if (result.value != 0) break;
        }
        printf("packet %s BC_DONE value=%" PRId32 "\n", cases[i].name, result.value);
        if (result.value != cases[i].expected) return 0;
    }
    return 1;
}

static int check_limits(void) {
    struct result r;
    bc_slice empty = {0};
    if (!run(OVERFLOW, INT32_MAX, empty, &r) || r.trap != 6) return 0;
    puts("overflow BC_TRAP code=6");
    if (!run(LOOP, 1, empty, &r) || r.trap != 8 || r.fuel != 256) return 0;
    printf("loop BC_TRAP code=8 fuel=%" PRIu64 "\n", r.fuel);

    bc_handle refused = 0;
    uint32_t status = bc_instance_create(engine, programs[FILE_READ], empty, denied_run, &refused, &diag);
    if (refused) { bc_instance_destroy(refused); return 0; }
    if (status != BC_POLICY_ERROR) return 0;
    puts("host.file.read ungranted BC_POLICY_ERROR requests=0");
    if (!run(FILE_READ, 0, empty, &r) || r.trap || r.value != 42) return 0;
    puts("host.file.read granted BC_DONE mock=42 requests=1");
    return 1;
}

int main(void) {
    uint8_t config[5][4097], source[4097];
    bc_slice policy = load("examples/policy-commerce.json", config[0]);
    scalar_run = load("examples/run-scalar.json", config[1]);
    packet_run = load("examples/run-staged.json", config[2]);
    denied_run = load("examples/run-denied.json", config[3]);
    granted_run = load("examples/run-granted.json", config[4]);
    if (!policy.len || !scalar_run.len || !packet_run.len || !denied_run.len || !granted_run.len ||
        !ok(bc_get_scalar_batch_api_v1(BC_SCALAR_BATCH_REVISION, sizeof batch, &batch), "batch API") ||
        !ok(bc_get_scalar_eval_api_v1(BC_SCALAR_EVAL_REVISION, sizeof evaluator, &evaluator), "eval API") ||
        !ok(bc_get_scalar_run_api_v1(BC_SCALAR_RUN_REVISION, sizeof runs, &runs), "run API") ||
        !ok(bc_get_scalar_entry_api_v1(BC_SCALAR_ENTRY_REVISION, sizeof scalar, &scalar), "scalar API") ||
        !ok(bc_engine_create(BC_ABI_REVISION, policy, &engine, &diag), "engine_create")) return 1;

    int passed = 1;
    for (size_t i = 0; i < COUNT(sources) && passed; ++i)
        passed = prepare((enum rule)i, load(sources[i], source));
    passed = passed &&
        prepare(OVERFLOW, TEXT("module main;fn i32 evaluate(i32 x){return x+1;}")) &&
        prepare(LOOP, TEXT("module main;fn i32 evaluate(i32 x){while(x>0){}return x;}")) &&
        prepare(FILE_READ, TEXT("module main;import host::file as api;pub fn i32 main(){return api::read(41);}")) &&
        check_csv(SHIPPING, "examples/shipping-fee.csv") &&
        check_csv(COUPON, "examples/coupon-checkout.csv") && check_packets() && check_limits();

    for (int i = 0; i < RULES; ++i)
        if (programs[i] && !ok(bc_program_release(engine, programs[i]), "program_release")) passed = 0;
    if (!ok(bc_engine_destroy(engine), "engine_destroy")) passed = 0;
    puts(passed ? "PASS commerce-host" : "FAIL commerce-host");
    return passed ? 0 : 1;
}
