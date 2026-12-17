#ifndef BC3_PLAN_POLL_H
#define BC3_PLAN_POLL_H
#include <stdint.h>
#include <stdatomic.h>

/* The registry pins both objects for the duration of guest execution.
   Only the revocation watermark can change during a poll. */
typedef struct {
    void *image;
    char digest[64];
    uint32_t bits, refs, max_length;
    _Atomic uint64_t revoked;
} program;
typedef struct {
    uint64_t generation, fuel, ms;
} plan_terms;
typedef struct {
    uint64_t id;
    plan_terms terms;
    uint64_t owner;
    program *p;
    void *state;
    uint64_t pending, until;
    uint64_t current, epoch;
    unsigned kind, busy, strict, retired;
} slot;

extern _Thread_local const slot *bc3_active;

#ifdef BC_ABI4
int bc4_cancel_requested(void);
#endif
static inline int generation_revoked(const program *p,uint64_t generation){
#ifdef BC_ABI4
    if(bc4_cancel_requested())return 1;
#endif
    return generation<=atomic_load(&p->revoked);
}
static inline int plan_revoked(const slot *s){
    return generation_revoked(s->p,s->terms.generation);
}
static inline int active_revoked(void){
    const slot *s=bc3_active;
    return !s || plan_revoked(s);
}
#endif
