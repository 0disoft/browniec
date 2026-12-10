/* Built against the candidate headers, with no link-time Brownie dependency. */
#include "brownie_scalar_entry.h"
#include <stdio.h>
#include <string.h>

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
typedef HMODULE sdk_library;
typedef FARPROC sdk_symbol;
static sdk_library open_sdk(const char *path) { return LoadLibraryA(path); }
static sdk_symbol find_sdk(sdk_library library, const char *name) { return GetProcAddress(library, name); }
static int close_sdk(sdk_library library) { return FreeLibrary(library) ? 0 : 1; }
#else
#include <dlfcn.h>
typedef void *sdk_library;
typedef void *sdk_symbol;
static sdk_library open_sdk(const char *path) { return dlopen(path, RTLD_NOW | RTLD_LOCAL); }
static sdk_symbol find_sdk(sdk_library library, const char *name) { return dlsym(library, name); }
static int close_sdk(sdk_library library) { return dlclose(library); }
#endif

enum { guard_byte = 0xa5 };

static int untouched(const void *storage, size_t size) {
    const unsigned char *bytes = storage;
    for (size_t i = 0; i < size; ++i)
        if (bytes[i] != guard_byte) return 0;
    return 1;
}

int main(int argc, char **argv) {
    if (argc != 2) return 2;
    sdk_library library = open_sdk(argv[1]);
    if (!library) return 3;

    /* The verifier generates this inventory from the installed candidate headers. */
#define BC_QUERY(name, requested, table_type) do { \
    sdk_symbol symbol = find_sdk(library, #name); \
    if (symbol) { \
        uint32_t (BC_CALL *query)(uint32_t, uint32_t, table_type *); \
        _Static_assert(sizeof(query) == sizeof(symbol), "Unexpected ABI pointer layout"); \
        memcpy(&query, &symbol, sizeof(query)); \
        struct { unsigned char before[16]; table_type table; unsigned char after[16]; } output; \
        const uint32_t size = (uint32_t)sizeof(output.table); \
        memset(&output, guard_byte, sizeof(output)); \
        if (query(0, size, &output.table) != BC_ABI_MISMATCH || !untouched(&output, sizeof(output)) || \
            query(requested, size - 1, &output.table) != BC_ABI_MISMATCH || !untouched(&output, sizeof(output)) || \
            query(requested, size, NULL) != BC_BAD_ARGUMENT || \
            query(0, size, NULL) != BC_ABI_MISMATCH || \
            query(requested, size - 1, NULL) != BC_ABI_MISMATCH) { \
            fprintf(stderr, "Invalid SDK feature query changed status or output: %s\n", #name); \
            return 4; \
        } \
        const uint32_t capacities[] = {size, size + (uint32_t)sizeof(output.after)}; \
        for (size_t i = 0; i < sizeof(capacities) / sizeof(capacities[0]); ++i) { \
            memset(&output, guard_byte, sizeof(output)); \
            if (query(requested, capacities[i], &output.table) != BC_OK || \
                output.table.struct_size != size || output.table.revision != (requested) || \
                !untouched(output.before, sizeof(output.before)) || !untouched(output.after, sizeof(output.after))) { \
                fprintf(stderr, "Incompatible SDK feature table or write outside its bounds: %s\n", #name); \
                return 4; \
            } \
        } \
        printf("%s %u\n", #name, (unsigned)(requested)); \
    } \
} while (0)
#include "discovery_queries.inc"
#undef BC_QUERY
    return close_sdk(library);
}
