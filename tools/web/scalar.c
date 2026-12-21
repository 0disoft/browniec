// Separate Wasm instance. Reuse the pinned Fairy host's compiler, storage,
// polling callbacks and image layout. The movement entry points stay private.
#include "host.c"

enum { I32 = 1, BOOL = 2, I64 = 9, U64 = 6, BYTES = 7, MAX_PARAMS = 8 };
_Static_assert(sizeof inputs == 65536, "typed input capacity");
static uint32_t count, tags[MAX_PARAMS], output_tag, byte_limit;
static int64_t cells[MAX_PARAMS];

static int scalar_tag(uintptr_t tag) {
    return tag == I32 || tag == BOOL || tag == I64 || tag == U64;
}
// ABI 5 wire signature in the input staging buffer, before cells are written.
static int signature(const uintptr_t *meta, uint32_t size, uint32_t limit) {
    const uint8_t *wire = (const uint8_t *)&inputs;
    if (size < 2 || size > sizeof inputs || meta[2] > MAX_PARAMS ||
        wire[0] != meta[3] || wire[1] != meta[2]) return 0;
    if (limit && (meta[2] != 1 || meta[6] != BYTES)) return 0;
    uint32_t pos = 2;
    for (uint32_t i = 0; i <= meta[2]; ++i) {
        const uintptr_t *field = meta + 3 + 3*i;
        if (!(limit && i == 1) && !scalar_tag(field[0])) return 0;
        if (i && (pos >= size || wire[pos++] != field[0])) return 0;
        uintptr_t start = field[1], end = field[2];
        if (start >= end || end > length || pos >= size ||
            wire[pos++] != end-start || end-start > size-pos ||
            memcmp(source+start, wire+pos, end-start)) return 0;
        pos += end-start;
    }
    return pos == size;
}

// A failed candidate can only write the inactive slot.
enum { RANGE_BYTES = 20 }; // field index and two little-endian 64-bit cells
typedef struct { uint32_t present; int64_t low, high; } InputRange;
static int canonical(uint32_t tag, int64_t value);
static int less(uint32_t tag, int64_t a, int64_t b) {
    return tag == U64 ? (uint64_t)a < (uint64_t)b : a < b;
}
static InputRange guards[2][MAX_PARAMS];

static uint32_t prepare_plan(uint32_t fuel, uint32_t size, uint32_t limit, uint32_t nr) {
    memset(event, 0, sizeof event);
    if (!length || !fuel || fuel > 16000000 || generation == UINT32_MAX) return ARGUMENT;
    static __typeof__(engine_empty()) workspace;
    workspace = engine_empty();
    __auto_type compiled = engine_compile(&workspace, source, length);
    memcpy(event, compiled.data, sizeof event);
    if (event[ERROR]) return COMPILE;
    Plan *p = &slots[(generation+1)&1];
    uintptr_t meta[30] = {0};
    uint8_t digest[64];
    p->constants = engine_describe(&workspace, (fy_mut_usize_slice){meta,30},
                                    (fy_mut_byte_slice){digest,64});
    if (!signature(meta, size, limit)) return ARGUMENT;
    if (nr > meta[2] || nr*RANGE_BYTES > sizeof inputs-size) return ARGUMENT;
    InputRange *next = guards[(generation+1)&1];
    memset(next, 0, sizeof guards[0]);
    int64_t bounds[3*MAX_PARAMS] = {0};
    for (uint32_t j = 0; j < nr; ++j) {
        uint32_t r[5];
        memcpy(r, (const uint8_t *)&inputs+size+j*RANGE_BYTES, sizeof r);
        uint32_t i = r[0];
        if (i >= meta[2] || next[i].present) return ARGUMENT;
        uint32_t tag = meta[6+3*i];
        int64_t low = bc5_cell_from_words(r[1],r[2]);
        int64_t high = bc5_cell_from_words(r[3],r[4]);
        if (tag == BOOL || !canonical(tag,low) || !canonical(tag,high) || less(tag,high,low))
            return ARGUMENT;
        next[i] = (InputRange){1,low,high};
        // Match ABI 5 analyze_image. Unsigned values retain their full bit pattern.
        bounds[3*i] = 1;
        bounds[3*i+1] = tag != U64 && low < 0 ? 0 : low;
        bounds[3*i+2] = tag != U64 && high < 0 ? 0 : high;
    }
    p->count = meta[0];
    p->nf = meta[1];
    if (!p->count || p->count > 4096 || p->constants > p->count ||
        !p->nf || p->nf > 128) return LIMIT;
    memset(p->sizes, 0, sizeof p->sizes);
    if (!engine_freeze(&workspace, (fy_mut_struct_slice){p->code,p->count},
        (fy_mut_i64_slice){p->pool,p->constants}, (fy_mut_usize_slice){p->sites,p->count},
        (fy_mut_struct_slice){p->functions,p->nf}, (fy_mut_usize_slice){p->sizes,4})) return LIMIT;
    if (p->sizes[0] > 4096 || p->sizes[1] > 4096 || p->sizes[2] > 4096 ||
        p->sizes[3] > p->sizes[0] || meta[2] > p->sizes[0]-p->sizes[3]) return LIMIT;
    __auto_type proof = engine_prove(IMAGE(p), limit ? limit : meta[2]*8, (fy_mut_usize_slice){0,0},
                                     (fy_i64_slice){bounds,nr ? 3*meta[2] : 0});
    p->bound = proof.data[0];
    if (!p->bound || p->bound > fuel) return DENIED;
    p->fuel = fuel;
    byte_limit = limit;
    count = meta[2];
    output_tag = meta[3];
    for (uint32_t i = 0; i < count; ++i) tags[i] = meta[6+3*i];
    ++generation;
    return OK;
}

uint32_t scalar_prepare(uint32_t fuel, uint32_t size) {
    return prepare_plan(fuel, size, 0, 0);
}

uint32_t ranges_prepare(uint32_t fuel, uint32_t size, uint32_t nr) {
    if (!nr) return ARGUMENT;
    return prepare_plan(fuel, size, 0, nr);
}

uint32_t bytes_capacity(void) { return sizeof inputs; }

uint32_t bytes_prepare(uint32_t fuel, uint32_t size, uint32_t limit) {
    if (!limit || limit > sizeof inputs) return ARGUMENT;
    return prepare_plan(fuel, size, limit, 0);
}

static int canonical(uint32_t tag, int64_t value) {
    if (tag == BOOL) return value == 0 || value == 1;
    if (tag == I32) return value >= INT32_MIN && value <= INT32_MAX;
    return tag == I64 || tag == U64;
}

// Separate from host errors and the movement adapter's RULE_STOP.
enum { FUEL_DEFERRED = 8 };

#ifdef BC5_VERIFY_FUEL
static uint32_t entries, last_fuel;
uint32_t probe_entries(void) { return entries; }
uint32_t probe_fuel(void) { return last_fuel; }
#endif

static uint32_t execute_plan(const Plan *p, const uint8_t *data, uint32_t size, uint32_t cap) {
    const uint32_t fuel = cap < p->fuel ? cap : p->fuel;
    if (fuel < p->bound) return FUEL_DEFERRED;
#ifdef BC5_VERIFY_FUEL
    ++entries;
    last_fuel = fuel;
#endif
    polls = 0;
    __auto_type result = engine_execute(IMAGE(p), data, size,
        fuel, (int64_t)fuel+1, 1, 0,
        (fy_mut_i64_slice){values,p->sizes[0]}, (fy_mut_usize_slice){bases,p->sizes[1]},
        (fy_mut_usize_slice){lengths,p->sizes[1]}, (fy_mut_byte_slice){flags,p->sizes[2]},
        (fy_mut_usize_slice){frames,p->nf-1});
    memcpy(event, result.data, sizeof event);
    if (event[USED] > p->bound || (!event[ERROR] &&
        !canonical(output_tag, bc5_cell_from_words(event[LOW], event[HIGH])))) return DENIED;
    return event[ERROR] == 30 ? DEADLINE : OK;
}

uint32_t scalar_tick_capped(uint32_t expected, uint32_t n, uint32_t cap) {
    memset(event, 0, sizeof event);
    if (!generation || expected != generation) return REVOKED;
    if (byte_limit || n != count) return ARGUMENT;
    const Plan *p = &slots[generation&1];
    memcpy(cells, &inputs, count*8);
    for (uint32_t i = 0; i < count; ++i) {
        if (!canonical(tags[i], cells[i])) return ARGUMENT;
        const InputRange r = guards[generation&1][i];
        if (r.present && (less(tags[i],cells[i],r.low) || less(tags[i],r.high,cells[i]))) {
            event[ERROR] = DENIED;
            return DENIED;
        }
        values[p->sizes[3]+i] = cells[i];
    }
    return execute_plan(p, (const uint8_t*)cells, count*8, cap);
}

uint32_t bytes_tick_capped(uint32_t expected, uint32_t size, uint32_t cap) {
    memset(event, 0, sizeof event);
    if (!generation || expected != generation) return REVOKED;
    if (!byte_limit) return ARGUMENT;
    if (size > byte_limit) return DENIED;
    return execute_plan(&slots[generation&1], (const uint8_t*)&inputs, size, cap);
}

uint32_t scalar_tick(uint32_t expected, uint32_t n) {
    return scalar_tick_capped(expected, n, UINT32_MAX);
}

uint32_t bytes_tick(uint32_t expected, uint32_t size) {
    return bytes_tick_capped(expected, size, UINT32_MAX);
}
