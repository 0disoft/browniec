# Typed i32 entry for C hosts

The Windows and Linux AMD64 SDKs expose the optional revision-1
`bc_get_scalar_entry_api_v1` query in
[brownie_scalar_entry.h](../../include/brownie_scalar_entry.h). Resolve the
symbol dynamically when supporting earlier SDKs. On Windows the extension is
available when the elected process owner supplies it.

1. Create an ABI 2 Engine with the usual JSON policy.
2. Call the extension's `compile` with one UTF-8 source of up to 4,096 bytes,
   within the Engine's policy. The source declares `module main;` and
   `fn i32 evaluate(i32 input)`, as in
   [shipping-fee.brc](../../examples/shipping-fee.brc). The compiled Program
   owns its verified code and the caller can reuse source storage.
3. Set the exact `struct_size` and call the extension's `entry_info`. Both
   type fields report `BC_SCALAR_I32`.
4. Pass the integer by value to the extension's `instance_create` with the
   usual run configuration. It must select `main::evaluate` with empty
   `requires` and `grants`. Each Instance owns its own argument and VM state.
5. Drive it with `bc_step`. Read `return_i32` from a `BC_DONE` event.
   Fuel, deadline and cancellation use the usual event and diagnostic fields.
   Use `bc_cancel`, `bc_instance_destroy`, `bc_program_release`, and
   `bc_engine_destroy` for the usual ABI 2 lifecycle.

The existing `bc_compile`, `bc_program_entry_info`, and `bc_instance_create`
continue to serve zero-argument and byte-input Programs. Use the extension's
entry functions for typed Programs. Both paths keep the same Engine ownership,
thread affinity and run limits.

## Prepared scalar runs

For repeated inputs with one configuration, v0.69.0 adds the optional ABI 2
query `bc_get_scalar_run_api_v1`. The [commerce host](../../examples/embed/commerce-host.c)
binds each scalar Program once. Hosts targeting earlier SDKs can resolve
the query dynamically and fall back to the existing JSON-per-call API.

1. Query revision `BC_SCALAR_RUN_REVISION` with `sizeof(bc_scalar_run_api)`.
   Call `runs.prepare(engine, program, json, &token, &diag)` with an unused
   `bc_scalar_run` output. Initialize the diagnostic size as for compilation.
   The Program must be scalar, the entry must match and requires and grants
   must be empty. The 65,536-byte configuration limit still applies.
2. After success, reuse or discard the JSON buffer. The Engine accounts for
   the retained configuration. Keep the token intact on the owner thread.
   A second prepare returns `BC_BUSY` and clears its output, so keep the
   active token in separate storage.
3. Call `runs.instance_i32(engine, token, x, &instance, &diag)` or
   `runs.instance_i64` for the matching type. Live quotas still apply.
   Each Instance gets independent Fuel, deadline, cancellation and VM state.
   Step and destroy it through the usual APIs for its width.
4. Call `runs.release(engine, token)` before binding different settings,
   or let Program release discard the configuration. All copies of the old
   token expire. Existing Instances can finish after either release.

## Synchronous scalar evaluation

The optional v0.72.0 query `bc_get_scalar_eval_api_v1` evaluates an existing
`bc_scalar_run` on the Engine's owner thread. It returns a terminal event in
one call. There is no public Instance to destroy. The [commerce example](../../examples/embed/commerce-host.c)
uses it for shipping, coupons and the overflow and Fuel checks.

```c
bc_scalar_eval_api evaluator = {0};
uint32_t status = bc_get_scalar_eval_api_v1(BC_SCALAR_EVAL_REVISION,
                                            sizeof evaluator, &evaluator);
if (status == BC_OK) {
    bc_event result = {.struct_size = sizeof result};
    status = evaluator.eval_i32(engine, token, subtotal, &result);
    if (status == BC_OK && result.kind == BC_DONE) {
        /* Use result.return_i32. */
    }
}
```

For a wide rule use `eval_i64` with `bc_scalar_i64_event`. A rejected call
returns a status such as `BC_INVALID_HANDLE` or `BC_RESOURCE_LIMIT` and leaves
the supplied event untouched. After `BC_OK`, check for `BC_DONE`, `BC_TRAP`
or `BC_FAILED` before using the value. Each evaluation starts a fresh Fuel
budget and deadline. The call blocks until completion. Use the prepared
Instance API for scheduling, cancellation or intermediate yields. Hosts that
load older SDKs should look up the new query dynamically and select their
execution path before starting a rule.

Verified scalar leaves with at most 128 registers, 256 instructions and no
aggregate or list scratch can use stack registers. Other scalar programs,
including helper calls, execute through the resumable VM internally. The
same configured memory limit applies to both paths.

## Ordered scalar batches

The optional v0.73.0 query `bc_get_scalar_batch_api_v1` accepts one prepared
token and 1–64 signed inputs of its declared width. Use it on the owner
thread when several independent requests are already available. The
[commerce host](../../examples/embed/commerce-host.c) splits CSV inputs
into groups and checks each result against the corresponding expected value.

```c
bc_scalar_batch_api batch = {0};
int32_t totals[] = {29999, 30000, 33333};
bc_scalar_batch_result rows[3];
uint32_t status = bc_get_scalar_batch_api_v1(BC_SCALAR_BATCH_REVISION,
                                             sizeof batch, &batch);
if (status == BC_OK && batch.result_size == sizeof rows[0]) {
    status = batch.eval_i32(engine, token, totals, 3, rows, 3);
    if (status == BC_OK) {
        for (unsigned i = 0; i < 3; ++i) {
            /* Read rows[i].value only for BC_DONE. Inspect kind for every row. */
        }
    }
}
```

- The last argument is output capacity in rows. Null buffers, zero inputs
  or insufficient capacity return `BC_BAD_ARGUMENT`. An oversized group with
  sufficient output space returns `BC_RESOURCE_LIMIT`. Any non-OK status
  leaves the output buffer unchanged.
- `BC_OK` publishes exactly one result per input, in order. `eval_i64` takes
  signed 64-bit inputs and uses the same result type. Successful i32 values
  are sign-extended. Each result includes Fuel used, peak accounted bytes,
  trap and diagnostic codes and source coordinates. A trap or expired
  deadline does not skip later inputs.
- The call is synchronous and runs rows serially. Each row receives its own
  Fuel and deadline, so the group can occupy the thread for multiple deadline
  periods. Use smaller groups to limit blocking. Use the Instance API for
  cancellation and scheduling. Resolve the symbol dynamically when older
  SDKs must be supported and select the API before evaluation.
