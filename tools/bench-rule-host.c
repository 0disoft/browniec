/* Same Linux driver, linked with one runtime per process. Trusted fixed fixtures only. */
#define _POSIX_C_SOURCE 200809L
#include <errno.h>
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#ifndef BC_TRACE_CALLS
enum { calls = 10000, probes = 1000, warmup = 100 };
#else
enum { calls = BC_TRACE_CALLS, probes = 2, warmup = 1 };
#endif
typedef struct { int32_t input, expected; } row;
static row cases[1000];
static size_t count;
static uint64_t peak, setup, step, destroy;
static void check(int pass, const char *what) {
    if (!pass) { fprintf(stderr, "Failed: %s\n", what); exit(1); }
}
static uint64_t now(void) {
    struct timespec t;
    check(clock_gettime(CLOCK_MONOTONIC, &t) == 0, "clock");
    return (uint64_t)t.tv_sec * 1000000000 + t.tv_nsec;
}
#ifdef BC_RULE_PHASE_PROBE
/* Only the standalone instrumented build resolves this symbol. */
static uint64_t phase_ns[3], phase_start, phase_count[3];
static int tracking;
void bc_rule_mark(uint32_t mark) {
    if (!tracking) return;
    check(mark < 6, "phase index");
    if (!(mark & 1)) phase_start = now();
    else {
        phase_ns[mark / 2] += now() - phase_start;
        ++phase_count[mark / 2];
    }
}
#endif

static size_t load(const char *path, char *buf, size_t cap) {
    FILE *f = fopen(path, "rb");
    check(f != NULL, path);
    size_t n = fread(buf, 1, cap, f);
    check(n && n < cap && !ferror(f) && feof(f) && !fclose(f), path);
    buf[n] = 0;
    return n;
}
static int32_t number(char **p) {
    char *end;
    const char *digit = *p + (**p == '-' || **p == '+');
    check(*digit >= '0' && *digit <= '9', "CSV integer");
    errno = 0;
    intmax_t n = strtoimax(*p, &end, 10);
    check(!errno && *p != end && n >= INT32_MIN && n <= INT32_MAX, "i32");
    *p = end;
    return (int32_t)n;
}
static void read_cases(const char *path) {
    char data[34001], *p = data;
    size_t n = load(path, data, sizeof data);
    check(!memchr(data, 0, n), "CSV");
    while (*p) {
        check(count < 1000, "row count");
        cases[count].input = number(&p);
        check(*p++ == ',', "comma");
        cases[count++].expected = number(&p);
        if (*p == '\r') ++p;
        if (*p) check(*p++ == '\n', "newline");
    }
}
static uint64_t peak_rss(void) {
    /* Per-image high-water mark. Avoid inheriting the Python parent's maxrss. */
    FILE *f = fopen("/proc/self/status", "r");
    check(f != NULL, "procfs");
    char line[256];
    uint64_t kb = 0;
    while (fgets(line, sizeof line, f))
        if (sscanf(line, "VmHWM: %" SCNu64 " kB", &kb) == 1) break;
    check(!fclose(f) && kb, "VmHWM");
    return kb * 1024;
}

#if defined(BC_ABI3)
#include "brownie_v3.h"
static bc3_api_12 table;
static bc3_api api;
static uint64_t context, plan;
static void options(char **args){(void)args;}
static void init(void){
    size_t size=sizeof(api);
#ifdef BC_LANES
    size=sizeof(table);
#endif
    check(!bc_get_api_v3(3,size,&table.previous.base),"ABI 3");
    api=table.previous.base;
    check(api.size==size && !api.context(&context),"context");
}
static void prepare(const char *code,size_t n){
    bc3_program program;
    bc3_event diag;
    check(!api.compile((const uint8_t *)code,n,32,&program,&diag),"compile");
    bc3_approval a={.generation=1,.fuel_ceiling=256,.deadline_ceiling_ms=1000};
    memcpy(a.digest,program.digest,64);
    check(!api.plan(program.id,&a,256,1000,&plan) && !api.release(program.id),"plan");
}
#ifdef BC_BATCH
static void group(size_t start,uint32_t n){
    static int64_t input[BC_BATCH];
    static bc3_event out[BC_BATCH];
    for(unsigned j=0;j<n;j++)input[j]=cases[(start+j)%count].input;
#ifdef BC_LANES
    bc3_limits limits={.total_fuel=256*n,.deadline_ms=10000,.workspace_bytes=128u<<20,
                       .output_bytes=sizeof out,.workers=BC_LANES,.chunk_rows=BC3_CHUNK_MAX,
                       .flags=BC3_REQUIRE_PROOF};
    bc3_progress progress;
    check(!table.bulk(context,plan,input,n,&limits,out,n,&progress) &&
          progress.completed==n && progress.fast && progress.workers==(n<BC_LANES?n:BC_LANES),"bulk");
#else
    check(!api.batch(context,plan,input,n,out,n),"batch");
#endif
    for(unsigned j=0;j<n;j++)
        check(!out[j].error && out[j].value==cases[(start+j)%count].expected,"ABI 3 mismatch");
}
#else
static int32_t evaluate(const row *r,int profile){
    (void)profile;
    bc3_event out;
    check(!api.eval(context,plan,r->input,&out) && !out.error,"eval");
    return (int32_t)out.value;
}
#endif
static void finish(void){
    check(!api.release(plan) && !api.release(context),"release");
}
#elif defined(BROWNIE)
#include "brownie_scalar_entry.h"
static bc_scalar_entry_api api;
#ifdef BC_PREPARED
static bc_scalar_run_api runs;
static bc_scalar_run token;
#ifdef BC_BATCH
static bc_scalar_batch_api batch_api;
#elif defined(BC_SYNC)
static bc_scalar_eval_api sync_api;
#endif
#endif
static bc_handle engine, program;
static bc_diagnostic diag = {.struct_size = sizeof(diag)};
static bc_slice policy, config;
static void options(char **args) {
    static char p[4097], c[4097];
    policy = (bc_slice){(uint8_t *)p, load(args[3], p, sizeof p)};
    config = (bc_slice){(uint8_t *)c, load(args[4], c, sizeof c)};
}
static void init(void) {
    check(bc_get_scalar_entry_api_v1(1, sizeof api, &api) == BC_OK, "scalar API");
#ifdef BC_PREPARED
    check(bc_get_scalar_run_api_v1(1, sizeof runs, &runs) == BC_OK, "run API");
#endif
#ifdef BC_BATCH
    check(bc_get_scalar_batch_api_v1(1, sizeof batch_api, &batch_api) == BC_OK, "batch API");
    check(BC_BATCH <= batch_api.max_rows && sizeof(bc_scalar_batch_result) == batch_api.result_size, "batch shape");
#elif defined(BC_SYNC)
    check(bc_get_scalar_eval_api_v1(1, sizeof sync_api, &sync_api) == BC_OK, "eval API");
#endif
    check(bc_engine_create(BC_ABI_REVISION, policy, &engine, &diag) == BC_OK, diag.message);
}
static void prepare(const char *code, size_t n) {
    check(api.compile(engine, (bc_slice){(const uint8_t *)code,n}, &program, &diag) == BC_OK, diag.message);
#ifdef BC_PREPARED
    check(runs.prepare(engine, program, config, &token, &diag) == BC_OK, diag.message);
#endif
}
#ifdef BC_BATCH
static void group(size_t offset, uint32_t size) {
    int32_t inputs[BC_BATCH];
    bc_scalar_batch_result results[BC_BATCH];
    for (uint32_t j = 0; j < size; ++j) inputs[j] = cases[(offset+j) % count].input;
    check(batch_api.eval_i32(engine, token, inputs, size, results, BC_BATCH) == BC_OK, "batch eval_i32");
    for (uint32_t j = 0; j < size; ++j) {
        const bc_scalar_batch_result *r = &results[j];
        check(r->kind == BC_DONE && r->fuel_used <= 256, "terminal event");
        check(r->value == cases[(offset+j) % count].expected, "CSV result mismatch");
        if (r->peak_accounted_bytes > peak) peak = r->peak_accounted_bytes;
    }
}
#else
static int32_t evaluate(const row *r, int profile) {
#ifdef BC_SYNC
    (void)profile;
    bc_event ev = {.struct_size = sizeof(ev)};
    check(sync_api.eval_i32(engine, token, r->input, &ev) == BC_OK, "eval_i32");
#else
    bc_handle instance = 0;
    uint64_t a = profile ? now() : 0;
#ifdef BC_PREPARED
    check(runs.instance_i32(engine, token, r->input, &instance, &diag) == BC_OK, diag.message);
#else
    check(api.instance_create(engine, program, r->input, config, &instance, &diag) == BC_OK, diag.message);
#endif
    uint64_t b = profile ? now() : 0;
    bc_event ev = {.struct_size = sizeof(ev)};
    do {
        check(bc_step(instance, 64, &ev) == BC_OK, "step");
    } while (ev.kind == BC_YIELD);
#endif
    check(ev.kind == BC_DONE && !ev.payload.len && ev.fuel_used <= 256, "terminal event");
    if (ev.peak_accounted_bytes > peak) peak = ev.peak_accounted_bytes;
#ifndef BC_SYNC
    uint64_t c = profile ? now() : 0;
    check(bc_instance_destroy(instance) == BC_OK, "destroy");
    if (profile) { setup += b-a; step += c-b; destroy += now()-c; }
#endif
    return ev.return_i32;
}
#endif
static void finish(void) {
#ifdef BC_PREPARED
    check(runs.release(engine, token) == BC_OK, "release run");
#endif
    check(bc_program_release(engine, program) == BC_OK && bc_engine_destroy(engine) == BC_OK, "release");
}
#elif defined(LUA)
#include <lua.h>
#include <lauxlib.h>
#if LUA_VERSION_NUM != 504
#error Lua 5.4 required
#endif
static lua_State *L;
static size_t live;
static void *alloc(void *ud, void *ptr, size_t old, size_t n) {
    (void)ud;
    if (!ptr) old = 0;
    if (!n) { free(ptr); live -= old; return NULL; }
    void *next = realloc(ptr, n);
    if (next) {
        live = live - old + n;
        if (live > peak) peak = live;
    }
    return next;
}
static void limit(lua_State *state, lua_Debug *ar) {
    (void)ar;
    luaL_error(state, "instruction limit");
}
static void options(char **args) { (void)args; }
static void init(void) {
    L = lua_newstate(alloc, NULL);
    check(L && lua_version(L) == 504, "Lua 5.4");
    /* No standard libraries. Reset the instruction counter on every call. */
    lua_sethook(L, limit, LUA_MASKCOUNT, 256);
}
static void prepare(const char *code, size_t n) {
    check(luaL_loadbufferx(L, code, n, "checkout", "t") == LUA_OK &&
          lua_pcall(L, 0, 1, 0) == LUA_OK && lua_isfunction(L, 1), "Lua load");
}
static int32_t evaluate(const row *r, int profile) {
    (void)profile;
    lua_sethook(L, limit, LUA_MASKCOUNT, 256);
    lua_pushvalue(L, 1);
    lua_pushinteger(L, r->input);
    check(lua_pcall(L, 1, 1, 0) == LUA_OK && lua_isinteger(L, -1), "Lua call");
    lua_Integer n = lua_tointeger(L, -1);
    check(n >= INT32_MIN && n <= INT32_MAX, "Lua result range");
    lua_pop(L, 1);
    return (int32_t)n;
}
static void finish(void) {
    /* Controls run after sampling. No actual file is opened. */
    check(lua_getglobal(L, "io") == LUA_TNIL && lua_getglobal(L, "os") == LUA_TNIL &&
          lua_getglobal(L, "require") == LUA_TNIL, "library exposure");
    lua_settop(L, 0);
    check(luaL_loadstring(L, "while true do end") == LUA_OK, "loop load");
    lua_sethook(L, limit, LUA_MASKCOUNT, 256);
    check(lua_pcall(L, 0, 0, 0) == LUA_ERRRUN && lua_isstring(L, -1) &&
          strstr(lua_tostring(L, -1), "instruction limit"), "loop hook");
    lua_close(L);
    check(!live, "Lua allocator");
}
#else
/* Size baseline with the same CSV parser, timing and result checks. */
static void options(char **args) { (void)args; }
static void init(void) {}
static void prepare(const char *code, size_t n) { (void)code; (void)n; }
static int32_t evaluate(const row *r, int profile) { (void)profile; return r->expected; }
static void finish(void) {}
#endif

static void one(size_t i, int profile) {
#ifdef BC_BATCH
    (void)profile;
    group(i, 1);
#else
    const row *r = &cases[i % count];
    check(evaluate(r, profile) == r->expected, "CSV result mismatch");
#endif
}
static int compare(const void *a, const void *b) {
    uint64_t x = *(const uint64_t *)a, y = *(const uint64_t *)b;
    return (x > y) - (x < y);
}
int main(int argc, char **argv) {
    check(argc == 5, "CSV SOURCE POLICY CONFIG");
    read_cases(argv[1]);
    char code[4097];
    size_t n = load(argv[2], code, sizeof code);
    options(argv);
    uint64_t a = now();
    init();
    uint64_t b = now();
    prepare(code, n);
    uint64_t c = now();
    one(0, 0);
    uint64_t d = now();
    for (size_t i = 0; i < warmup; ++i) one(i, 0);
#ifdef BC_RULE_PHASE_PROBE
    tracking = 1;
#endif
    uint64_t start = now();
#ifdef BC_BATCH
    unsigned batch_calls = 0;
    for (size_t i = 0; i < calls; i += BC_BATCH) {
        group(i, calls-i < BC_BATCH ? (uint32_t)(calls-i) : BC_BATCH);
        ++batch_calls;
    }
#else
    for (size_t i = 0; i < calls; ++i) one(i, 0);
#endif
    uint64_t elapsed = now()-start;
#ifdef BC_RULE_PHASE_PROBE
    tracking = 0;
    for (unsigned i = 0; i < 3; ++i) check(phase_count[i] == calls, "one phase per coupon");
#endif
    uint64_t rss = peak_rss(), internal = peak;
    uint64_t times[probes];
    for (size_t i = 0; i < probes; ++i) {
        start = now();
        one(i, 0);
        times[i] = now()-start;
    }
#if defined(BROWNIE) && !defined(BC_SYNC) && !defined(BC_BATCH)
    for (size_t i = 0; i < probes; ++i) one(i, 1);
#endif
    finish();
    qsort(times, probes, sizeof(*times), compare);
    printf("{\"rows\":%zu,\"calls\":%d,\"warmup\":%d,\"probes\":%d,"
           "\"initNs\":%" PRIu64 ",\"prepareNs\":%" PRIu64 ",\"firstNs\":%" PRIu64 ","
           "\"totalNs\":%" PRIu64 ",\"p50Ns\":%" PRIu64 ",\"p95Ns\":%" PRIu64 ","
           "\"peakRssBytes\":%" PRIu64 ",\"internalPeakBytes\":%" PRIu64,
           count,calls,warmup,probes,b-a,c-b,d-c,elapsed,times[probes/2-1],times[probes*95/100-1],rss,internal);
#ifdef BC_BATCH
    printf(",\"batchSize\":%u,\"batchCalls\":%u", (unsigned)BC_BATCH, batch_calls);
#endif
    if (setup) printf(",\"createNs\":%" PRIu64 ",\"stepNs\":%" PRIu64 ",\"destroyNs\":%" PRIu64,
                      setup/probes,step/probes,destroy/probes);
#ifdef BC_RULE_PHASE_PROBE
    printf(",\"parseRunNs\":%" PRIu64 ",\"prepareOwnerNs\":%" PRIu64 ",\"dispatchNs\":%" PRIu64,
           phase_ns[0]/calls, phase_ns[1]/calls, phase_ns[2]/calls);
#endif
    puts("}");
}
