#ifndef BROWNIE_MOVE_H
#define BROWNIE_MOVE_H
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
uint32_t fairy_begin(void);
uint32_t fairy_push(uint32_t byte);
uint32_t fairy_prepare(uint32_t fuel);
uint32_t fairy_generation(void);
uint32_t fairy_bound(void);
uint32_t fairy_event(uint32_t index);
uint32_t fairy_tick(uint32_t generation, int32_t x, int32_t dx);
int64_t fairy_roundtrip(int64_t value);
uintptr_t fairy_inputs(void);
uintptr_t fairy_outputs(void);
uint32_t fairy_capacity(void);
uint32_t fairy_batch(uint32_t generation, uint32_t count, uint32_t budget);
#ifdef __cplusplus
}
#endif
#endif
