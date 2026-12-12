# Brownie C SDK for Linux AMD64

The SDK exposes C ABI revision 2 on Linux AMD64 with glibc. Use a tar extractor
that preserves `libbrownie.so -> libbrownie.so.2`. Keep `libbrownie.so.2` next to
the compiled example or in a directory available to the system library loader.

From the extracted SDK directory, compile the example as a C11 client and run
its binary-output, typed-host-reply, and staged replacement cases.

```sh
cc -std=c11 -Wall -Wextra -Werror -Iinclude examples/sdk-host.c -L. -lbrownie \
  -Wl,-rpath,'$ORIGIN' -o sdk-host
./sdk-host bytes
./sdk-host host
./sdk-host staged examples/policy-staged.json examples/run-staged.json
```

The `bytes` and `host` cases return 77. The `bytes` case also returns the
two output bytes `41 00`. Staged replacement preserves the old request's
result (77) and serves the new request with the replacement (88).
## Commerce host

The v0.73.0 example prepares scalar rules with `bc_get_scalar_run_api_v1`,
evaluates the shipping and coupon CSVs in [ordered batches](scalar-entry.md#ordered-scalar-batches)
and uses single synchronous evaluations for the overflow and Fuel checks.
Program release frees each configuration. Packet and host calls use Instances.
Use the example shipped with your SDK version.

From the root of a built or extracted Linux SDK (v0.66.0 or later), run

```sh
cc -std=c11 -Wall -Wextra -Werror -Iinclude examples/commerce-host.c -L. -lbrownie \
  -Wl,-rpath,'$ORIGIN' -o commerce-host
./commerce-host
```

The example checks its own results and exits 0 after printing
`PASS commerce-host`. Run it from the SDK root so that `examples/` resolves
to the packaged rules, CSVs, generated ledger fixtures and configurations.

| Observation | Interpretation |
| --- | --- |
| Shipping 29999 and 30000 | Fees of 3000 and 0 |
| Coupon -1 | `BC_DONE` with the rule's rejection value -1 |
| Single record and maximum ledger | Totals of 6 and 1069531200 |
| Missing final byte or wrong checksum | `BC_DONE` with -2 or -3 |
| Signed overflow or loop | `BC_TRAP` with code 6 or 8 |
| File read without a grant | `BC_POLICY_ERROR` before an Instance exists |
| Same read with a grant | One typed mock request, then `BC_DONE` with 42 |

The Engine policy permits `host.file.read`. Both run files declare it in
`requires`. Only `run-granted.json` grants it. The host checks the import
and file ID before replying from memory. The guest never opens an OS file.
This is a capability check inside a trusted process. OS isolation is separate.

The SDK runs inside the host process. Keep each handle on the Engine's creating
OS thread and use the run limits to bound guest execution. Since v0.70.0,
the Linux coordinator obtains the kernel thread ID on first admission and
pairs it with a unique thread lifetime. These checks apply to both the
per-call JSON and prepared scalar APIs.

Handles belong to one process. After a single-threaded `fork()`, the child
cannot resume the parent's Instances. In a multithreaded host, exec or exit
in the child before using the SDK. The coordinator does not reconstruct locks
held at fork. Raw process creation that bypasses `pthread_atfork` and SDK calls
from signal or fork handlers are unsupported.

`receipt.json` identifies the source revision, build profile, and Fairy C pin.
`SHA256SUMS.txt` covers regular files. Check the separate archive digest before
extraction. See `LICENSE` and `THIRD_PARTY_NOTICES.md` for licensing.

SDK v0.20.0 adds the optional typed i32 entry in
`include/brownie_scalar_entry.h`.
