# Brownie C 1.0.0-dev.2 on Linux AMD64

This is a development SDK for trusted hosts running pure signed scalar rules.
The root CLI and ABI 2 remain on the 0.73 line. The new library exports
only `bc_get_api_v3`. No ABI 2 handles, grants or Fuel budgets carry over.
The [C table](../../include/brownie_v3.h) and
[Rust crate](../../bindings/rust-v3/src/lib.rs) support 32- and 64-bit rules.

## Build

Install the [pinned compiler](../engineering/toolchain-setup.md#linux-amd64).
Keep the Fairy C Git checkout with the pinned runtime revision available.
Use the directory printed by the builder, with `/sdk` appended, for SDK.

```sh
python3 -B tools/build-abi3.py
export SDK=/path/to/printed/directory/sdk
python3 -B tools/verify-abi3.py "$SDK"
RUSTFLAGS="-L native=$SDK" LD_LIBRARY_PATH="$SDK" cargo test --offline --locked --manifest-path bindings/rust-v3/Cargo.toml
```

Verification uses both the built SDK and its sibling object files for a
deterministic stop inside the VM. The Rust crate uses native linking.
The build default is development. Use `--optimized` to request GCC -O2.

## Try the coupon rule

Use a private temporary directory. The Python host reads the same source
snapshot for hashing and compilation. It uses the native library for all
guest work. Only load a trusted library and supply a trusted policy path.
This example approves one specific reviewed coupon file. Review the
returned identity before issuing a new policy for a different file.

```sh
demo=$(mktemp -d)
cp examples/coupon-checkout.brc "$demo/"
python3 -B "$SDK/migrate.py" "$demo/coupon-checkout.brc" --bits 32 > "$demo/project.json"
python3 -B "$SDK/host.py" inspect --library "$SDK/libbrownie.so.3" "$demo/project.json" > "$demo/deployment.json"
cat > "$demo/policy.json" <<'JSON'
{
  "schema": "brownie.policy/1",
  "deployment_digest": "a58fcca08db16bd50ea000a425833cb4864059914a1683f5338cbda5c432fec9",
  "generation": 1,
  "capabilities": [],
  "limits": {"fuel": 256, "deadline_ms": 1000}
}
JSON
cat > "$demo/run.json" <<'JSON'
{
  "schema": "brownie.run/1",
  "deployment_digest": "a58fcca08db16bd50ea000a425833cb4864059914a1683f5338cbda5c432fec9",
  "generation": 1,
  "limits": {"fuel": 256, "deadline_ms": 1000}
}
JSON
python3 -B "$SDK/host.py" eval --library "$SDK/libbrownie.so.3" "$demo/project.json" 30000 \
  --deployment "$demo/deployment.json" --policy "$demo/policy.json" --run "$demo/run.json"
```

Expect value 30000. Exit status 2 indicates admission or host failure.
Status 3 indicates a guest error. Status 0 indicates success.

## Migration and identity

The [version 1 schemas](../../schemas/v1/) cover projects, deployment
descriptors, policies and runs. A single source uses `main::evaluate`.
A pure project/0.3 manifest can be converted using the same migration
command with its JSON path instead of a source. Preserve the original
directory and never overwrite the input. Inspect the candidate before
approving it. The project profile uses the existing staged scalar grammar,
up to 16 source files and 4096 total source bytes. Use distinct module
names and distinct sibling .brc filenames. Paths with directory components,
symlinks, host calls, output and nonempty capability requests are excluded.

The byte format for named projects is defined by the C table. The source
hash is SHA-256 of the exact source or framed snapshot in manifest order.
The program hash covers the profile, entry convention, integer width, pure
authority, Fuel revision and lowercase source hash. For projects the entry
is part of the frame. The deployment hash covers the complete ASCII
descriptor with sorted keys and no whitespace. JSON duplicate keys fail.
Hashes identify content. Only the trusted host can authorize it.

The native API consumes a host approval for the program hash. The file host
first checks the entire deployment hash, policy generation and both limits,
then checks the independently computed program hash against the compiled
image. Keep a durable trusted generation store outside the SDK. Retract old
approvals before recreating a Program or starting a new process. In-memory
revocation covers one Program and all its Plans through the revoked generation.
Independent compilations have independent lifetimes. No authority persists
across processes. Never copy approval values from a guest.

## Synchronous, ordered and resumable evaluation

The same Fairy C execution loop handles all three paths. Each Context
reserves one bounded register and frame store at creation. Use `eval`
for one argument or `batch` for 1 to 64 signed arguments. A batch checks
all widths and result capacity before starting. Each row gets fresh Fuel
and a new absolute deadline. Guest traps are row results. A revocation
before publication rejects the whole staged batch.

Call `begin` once and `step` with a quantum of 1 through 4096 blocks.
`BC3_YIELD` preserves the output buffer, frames, remaining budget and
absolute deadline. The VM never yields mid-block. Finish with a terminal
event or `cancel` before releasing the Plan and Context. A terminal event
consumes the invocation. Rust drops unfinished Pending values by cancelling
them. Rebuild clients from dev.1 against the expanded preview table.

## Execution and rollback

The process has 1024 handle slots. IDs are never reused. Program and Plan
handles may cross threads. Each evaluation requires a thread-local Context.
Release each Context on its creating thread before thread exit. Plans retain
the Program image. Busy handles cannot be released. Revoke and publication
serialize under the metadata guard. A revoked evaluation leaves caller
storage unchanged. The registry never holds its mutex across guest execution.

Fuel 2 reserves a whole basic block at entry. Each scalar instruction costs
one unit. Branch targets, calls, returns and control transfers split blocks.
No block exceeds 16 visits. An underfunded block consumes nothing and reports
error 8 at its entry. A trap inside an admitted block keeps the entire charge.
The VM polls revocation and deadline at each boundary. The host checks again
before publication. Deadline is error 30. Reassess budgets from boundary
fixtures, including arithmetic traps. No fixed conversion factor is valid.

Retain the old host, library, source snapshot and policy together. Roll back
by restarting that host with freshly reviewed authority. Never pass handles
between versions. The ABI 3 development profile has no Buffer, host import,
worker or staged public compilation interface.
Those paths and the root CLI still require migration before a 1.0 release.

## Development evidence (2026-12-12)

Ubuntu 26.04.1 AMD64, GCC 15.2.0, default 8192 KiB stack, Fairy C
v1.9.1. The development library from the commands above had SHA-256
`8a55532f2258ac2fb418de5714182bcb90aff209f36a9b5ee4da54863ee7094f`.
The C host passed all 15 coupon cases, 3000 additional evaluations on
three threads, wrong-thread and stale handle checks, malformed snapshots,
calls, loops, i64 and Fuel boundaries. The separate linker-wrapped probe
paused at the second block and confirmed busy-handle rejection and in-flight
revocation without publication. Both named project widths and the single
file passed migration and denial fixtures. Rust shared execution and its
non-transferable Context compile-fail test passed. The coupon example above
used 23 Fuel.

For a retained ABI 2 `scalar-entry-host --prepared-vectors` transcript run

```sh
python3 -B tools/abi3/compare.py "$SDK/libbrownie.so.3" "$BASELINE"
```

The 0.73 transcript SHA-256 was
`81d8fa6cc733ed8aa10fa6480e0464e10094d80f52ff31a16f7214ceabf1d045`.
The 1512 rows contain 504 distinct rule, argument and budget combinations
across three old step quanta. The new synchronous and batched events matched step quanta of 1, 8 and 64 blocks across all 504 combinations. Of 163 changed
records including charges and locations, two changed error kind. With
two Fuel, `77/0` and `INT32_MAX+1` now reject the block without charging
instead of reaching the arithmetic trap. All other values and trap kinds
matched. This is a semantic comparison, with no timing claims.

The legacy root locked release built after two native lock retries.
`python3 -B tools/check-cli-contract.py --exe build/browniec --test-i32-only`
passed on CLI SHA-256
`ee32a9ee9f82e8d8f12877600bb1c2be5a7ef6461e8ae886f5589c19d5ff25db`.
The optimized ABI 3 build, Windows, full regression and packaging remain
unverified.
