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
