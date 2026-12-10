#ifndef BC_LINUX_WORKER_BROKER_H
#define BC_LINUX_WORKER_BROKER_H

#include "restricted_worker_frame.h"

typedef struct bc_linux_worker_broker {
    const uint8_t *request;
    size_t request_length, calls, request_limit, reply_limit;
    uint8_t nonce[BC_WORKER_NONCE_BYTES];
    int32_t (*run_child)(void);
    size_t (*respond)(void *, uint64_t, const uint8_t *, size_t, uint8_t *, size_t, uint64_t *);
    void *context;
    size_t *starts;
} bc_linux_worker_broker;

uint32_t bc_linux_worker_broker_begin(uint8_t *result, size_t capacity, size_t *length,
    const uint8_t *configuration, const bc_linux_worker_broker *broker);

uint32_t bc_linux_scalar_worker_begin(uint8_t *result, size_t capacity, size_t *length,
    const bc_linux_worker_broker *broker);

#endif
