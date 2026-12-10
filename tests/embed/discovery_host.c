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
        table_type table = {0}; \
        const uint32_t size = (uint32_t)sizeof(table); \
        if (query(requested, size, &table) != BC_OK || \
            table.struct_size != size || table.revision != (requested) || \
            query(0, size, &table) == BC_OK || \
            query(requested, size - 1, &table) == BC_OK) { \
            fprintf(stderr, "Incompatible SDK feature table: %s\n", #name); \
            return 4; \
        } \
        printf("%s %u\n", #name, (unsigned)(requested)); \
    } \
} while (0)
#include "discovery_queries.inc"
#undef BC_QUERY
    return close_sdk(library);
}
