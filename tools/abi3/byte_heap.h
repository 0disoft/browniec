/* Only the ABI 3 runtime translation unit includes this allocator seam.
   The byte VM owns no escaping allocation. All row resources drop before
   returning to the caller, which rewinds the lane for the next row. */
#include <stdlib.h>
#include "transport.h"

static void *byte_allocate(size_t size){
    bc3_workspace *w=bc3_current_workspace;
    if(!w || !w->arena)return measured_malloc(size);
    const size_t at=(w->used+15u)&~(size_t)15u;
    if(at>w->capacity || size>w->capacity-at)return NULL;
    w->used=at+size;
    return w->arena+at;
}

static void byte_deallocate(void *ptr){
    bc3_workspace *w=bc3_current_workspace;
    if(w && w->arena && (uintptr_t)ptr-(uintptr_t)w->arena<w->capacity)return;
    measured_free(ptr);
}
#define FY_STD_SYSTEM_HEAP_MALLOC_V0(size) byte_allocate(size)
#define FY_STD_SYSTEM_HEAP_FREE_V0(ptr) byte_deallocate(ptr)
