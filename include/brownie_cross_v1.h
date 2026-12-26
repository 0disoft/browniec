#ifndef BROWNIE_CROSS_V1_H
#define BROWNIE_CROSS_V1_H
#include "brownie_v6.h"
#ifdef __cplusplus
extern "C" {
#endif
enum { BX_NATIVE=1, BX_REFERENCE=2, BX_WORKER=3, BX_PACKET_ACCESS=1 };
typedef struct {
    char digest[64];
    uint64_t target,features,fuel,memory;
} bx_proof;
typedef struct {
    bx_proof proof;
    uint64_t generation,deadline_ms;
} bx_grant;
typedef struct {
    uint64_t generation,status,tag,reason,winner,spent,consumed,completed,produced,
             error,field,offset,first_tag,first_fuel,second_tag,second_fuel;
} bx_event;
typedef struct bx_plan bx_plan;
/* One owner serializes each plan. An event is publishable only if produced
   is one. target and resource limits belong to this implementation. */
typedef struct {
    uint32_t version,size;
    uint32_t (*inspect)(uint64_t features,bx_proof *);
    uint32_t (*approve)(const bx_grant *,bx_plan **);
    uint32_t (*run)(bx_plan *,uint64_t generation,const uint8_t *,size_t,
                    uint32_t suspended,uint32_t cancelled,bx_event *);
    uint32_t (*revoke)(bx_plan *);
    void (*drop)(bx_plan *);
} bx_api;
uint32_t bc_get_cross_v1(uint32_t,size_t,bx_api *);
#ifdef __cplusplus
}
#endif
#endif
