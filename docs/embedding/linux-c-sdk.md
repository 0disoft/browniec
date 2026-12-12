# Brownie C SDK for Linux AMD64

For the separate 1.0 development SDK, see [ABI 3 and Fuel 2](abi3.md).

The Linux SDK provides the named revision 2 functions in `include/brownie.h`
through `libbrownie.so.2`. It uses the System V AMD64 calling convention, with
the same structure sizes and public status codes as the Windows SDK. Use the
existing [revision 2 lifecycle and buffer rules](windows-c-sdk.md#lifecycle-and-buffers).
For a persistent service, see [rule replacement](rule-replacement.md).
See [staged compilation](staged-compile.md) for optional bounded compile
sessions discovered separately from ABI revision 2.

## Build and run

Install the pinned Linux Fairy C compiler and SDK the same way as for the
[Linux CLI](../engineering/linux-native-cli.md). The builder checks the compiler
hash, the generated Engine declarations, and the revision 2 registry transport.
It reads the runtime inputs from the pinned revision in the Fairy C Git checkout.
The verified environment uses GNU libc on Linux AMD64 with 4 KiB pages.
The released v0.4.0 library also ran both prebuilt samples in a
[separate Ubuntu 24.04.5 LTS guest](../engineering/linux-native-cli.md#v040-independent-linux-guest).

```sh
python3 -B tools/build-linux-c-sdk.py --fairyc-repository ../fairyc
cd build/linux-c-sdk-<build>/sdk   # use the directory printed by the builder
cc -std=c11 -Wall -Wextra -Werror -Iinclude examples/sdk-host.c -L. -lbrownie \
  -Wl,-rpath,'$ORIGIN' -o sdk-host
./sdk-host bytes
./sdk-host host
./sdk-host staged examples/policy-staged.json examples/run-staged.json
```

The bytes and host examples return 77. The first returns two output bytes
(`41 00`) and the second services a typed `i32` request. The staged sample
cancels one candidate and publishes another while a request is active.
`--profile development` builds at `-O0`.
The builder runs an ABI query and lifecycle check and tests typed replies,
grant denial, token correlation, cancellation and wrong-thread rejection. It
records the compiler, header and library SHA-256 in `sdk/receipt.json`.

## Commerce host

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

[commerce-host.c](../../examples/embed/commerce-host.c) compiles each rule
once. The scalar table handles `evaluate(i32)`. ABI 2 handles `main` with
byte input or imports. Each run creates a fresh Instance. The shared driver
uses a 64-unit step quantum and copies terminal scalars before teardown.
The scalar run has a total budget of 256 Fuel. Traps carry no checkout value.

The CLI's multi-function `packet-ledger.brc` is outside this synchronous SDK
example's accepted profile. The host instead runs three small byte programs
on the same immutable input. It checks the envelope and length, then the
checksum, then the ordered IDs, quantities and little-endian prices.
A failed stage stops that packet. The host publishes only the final value
or the rejection. Each stage has its own run budget. The total rule assumes
both earlier checks passed.

The SDK builder copies the CLI scalar CSVs and generates `ledger-cases.h`
from [the CLI ledger oracle](../../tools/packet_ledger.py), adding a record
missing just its final byte. Build the SDK first to generate these inputs.

## Host process rules

This SDK runs guest code inside the trusted host process. Use `bc_cancel` and
the existing run deadlines, Fuel and memory budgets for cooperative bounds. The
[Linux CLI isolation profile](../engineering/linux-native-cli.md) provides a
separate process boundary for its supported byte-entry route.

Keep each handle on its Engine's creating OS thread. Pass handles between
components using the same loaded SDK image in the default loader namespace.
The ELF image stays loaded for process lifetime, so registry generations and
request IDs persist across calls to `dlclose` in that namespace. Create the
SDK in the process that will use it. In a child created with `fork` from a
multithreaded process, `exec` before using the SDK.

The Linux ELF export table contains the public revision 2 functions and the
optional compile session query. The
Windows SDK also offers Windows-specific preview functions in `brownie_preview.h`.

SDK v0.20.0 adds the optional [typed i32 entry](scalar-entry.md) in
`include/brownie_scalar_entry.h`.
