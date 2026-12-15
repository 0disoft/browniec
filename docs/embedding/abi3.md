# Brownie C 1.59.0 on Linux AMD64

This is a development SDK for trusted hosts running pure integer and read-only byte rules.
The root CLI and ABI 2 remain on the 0.73 line. The new library exports
only `bc_get_api_v3`. No ABI 2 handles, grants or Fuel budgets carry over.
The [C table](../../include/brownie_v3.h) and
[Rust crate](../../bindings/rust-v3/src/lib.rs) support 32- and 64-bit integers and [binary inputs](#read-only-byte-rules-in-113).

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

## Relocatable SDK

Copy the entire `sdk/` tree with relative symlinks preserved. The launcher
uses Ubuntu's system Python 3 and resolves its library relative to the
installed executable. Use a trusted SDK directory. The receipt detects
accidental mismatches and is not a signature.

```sh
export PATH="$SDK/bin:$PATH"
browniec-sdk doctor
demo=$(mktemp -d)
browniec-sdk init coupon "$demo/coupon"
browniec-sdk inspect "$demo/coupon/project.json"
browniec-sdk analyze "$demo/coupon/project.json"
browniec-sdk diff "$demo/coupon/project.json" "$demo/coupon/project.json"
```

`init coupon` and `init shipping` create a **new** directory, defaulting
to the template name. Each contains source, project.json and inputs.json
without a grant. Use `browniec-sdk migrate path/to/rule.brc --bits 32`
to print a candidate manifest for an existing source. The original
`migrate.py`, `host.py --help`, explicit `--library` and root library
links remain available. Scalar schemas remain in `schemas/`. Byte schemas live in `schemas/v2/`.

CMake consumers can set `-DCMAKE_PREFIX_PATH="$SDK"`, call
`find_package(Brownie CONFIG REQUIRED)` and link with
`target_link_libraries(my_host PRIVATE Brownie::brownie)`. For pkg-config
and the bundled Rust crate use an absolute SDK path.

```sh
export PKG_CONFIG_PATH="$SDK/lib/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
cc my_host.c $(pkg-config --cflags --libs brownie) -o my_host
LD_LIBRARY_PATH="$SDK/lib" ./my_host
RUSTFLAGS="-L native=$SDK/lib" LD_LIBRARY_PATH="$SDK/lib" cargo test --offline --locked --manifest-path "$SDK/bindings/rust-v3/Cargo.toml"
```

The four hash domains come from `tools/abi3/domains.py`. Its stdout
regenerates the prefix block in `tools/abi3/main.fy::seal`. The builder
rejects drift before compilation. Changing a domain changes program
identity and requires an explicit migration.

## Try the coupon rule

Use a private temporary directory. The Python host reads the same source
snapshot for hashing and compilation. It uses the native library for all
guest work. Only load a trusted library and supply a trusted policy path.
This example approves one specific reviewed coupon file. Review the
returned identity before issuing a new policy for a different file.

```sh
demo=$(mktemp -d)/coupon
"$SDK/bin/browniec-sdk" init coupon "$demo"
"$SDK/bin/browniec-sdk" inspect "$demo/project.json" > "$demo/deployment.json"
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
"$SDK/bin/browniec-sdk" eval "$demo/project.json" 30000 \
  --deployment "$demo/deployment.json" --policy "$demo/policy.json" --run "$demo/run.json"
```

Expect value 30000. For the template inputs expect 32999, 30000 and 30001.

```sh
"$SDK/bin/browniec-sdk" bulk "$demo/project.json" "$demo/inputs.json" \
  --deployment "$demo/deployment.json" --policy "$demo/policy.json" --run "$demo/run.json" \
  --total-fuel 768 --deadline-ms 1000
```

Exit status 2 indicates admission or host failure.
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

All paths use the same verified Fuel 2 schedule. Each Context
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
serialize under the metadata guard. Revocation leaves uncommitted rows unchanged. The registry never holds its mutex across guest execution.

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

## Cost checks and deployment changes in 1.1

Use the project from the coupon example or a deployment descriptor kept
beside its original source files. The file host recompiles each snapshot
to obtain the bound. It rejects changed members of an existing descriptor
and never takes a proof from a file.

```sh
python3 -B "$SDK/host.py" analyze --library "$SDK/libbrownie.so.3" "$demo/deployment.json" --fuel 25
python3 -B "$SDK/host.py" diff --library "$SDK/libbrownie.so.3" "$demo/deployment.json" "$demo/project.json" --fuel 25
```

For the coupon, the upper bound is 25 Fuel, one frame including the entry,
zero host calls. Input 30000 costs 23. The second command compares the
same deployment, so no new approval is required. Use a candidate project
in its own directory for a change. Read the JSON status in automation.
A completed analysis exits 0 even if the budget is insufficient.

* `proven` means the conservative bound fits the requested Fuel.
* `exceeds` means the bound is larger. Some inputs may still fit.
* `unknown` means no bound was established. The file report uses null
  bounds and the C table uses zeros.

The verifier schedule has up to 256 leaders. The compiler solves terminal
blocks first and propagates bounds through branches using the larger
successor cost. A call adds the callee and continuation costs. Frame depth
uses their maximum with one extra frame for the callee. Each productive
pass resolves at least one leader. After at most 256 passes, unresolved
cycles give no proof, even for some terminating loops. Depth above 32 or
a charge above 2^60 also prevents proof. There is no bound on wall time
or guarantee of arithmetic success. Dynamic guards stay active.

Add `"require_proof": true` to the trusted policy to deny both unknown
and excessive costs before evaluation. The default is false. The run's
actual Fuel is checked, including any reduction from the policy ceiling.
The diff includes entry, width, source identity, cost and frame deltas,
proof loss and reapproval. Any deployment identity change needs approval.
Unknown and excessive candidates always need review. Host permissions
and host calls are fixed at zero in this profile. Unsupported capability
requests fail admission. The report never authorizes a change itself.

## Explanations and review in 1.11

`browniec-sdk analyze project.json --explain` adds an explanation to the
existing cost report. Block PCs index instructions. Each leader reports
its source byte offset, file position, function ID, block Fuel and visits
on one conservative maximum-Fuel path. The first successor wins ties.
`critical_path` lists first visits in call-before-continuation order.
Repeated calls share a node. Sum `fuel * visits` across leaders, or sum
`function_fuel`, to recover the upper bound even when it exceeds the
requested budget. The frame bound may come from a different branch.
This describes the proof, not an observed evaluation. A reachable cycle
or proof ceiling produces `cycle` or `proof_limit`, an unresolved PC and
no critical path. Unvisited blocks have no reported execution contribution.

C consumers request `bc3_api_111` via `bc_get_api_v3(3, sizeof table,
&table.previous.previous.base)` and check the returned size before
calling `explain` or `describe`. Earlier table sizes remain supported.
The Program retains a 12,312-byte fixed trace on Linux AMD64. Rust exposes
`Program::explain` and `Event::describe`. For native positions supply the
original bytes in manifest order without framing. Zero line means no
position. CLI `--diagnostics` maps byte positions back to individual files
with one-based lines and byte columns. Compilation diagnostics go to
stderr, scalar and bulk guest diagnostics appear beside the old numeric
fields. Legacy offsets cannot distinguish every absent location, so
project compilation offset zero has no CLI position.

### Comparing actual results

Plain `diff` only analyzes metadata. For evaluation, an operator supplies
a separate [review policy](../../schemas/v1/review.schema.json) binding
the ordered deployment digests. It cannot authorize eval, publication
or a Route change. Review the digests before using this example with
the unmodified bundled templates.

```sh
work=$(mktemp -d)
cli="$SDK/bin/browniec-sdk"
"$cli" init shipping "$work/old"
"$cli" init coupon "$work/new"
"$cli" analyze "$work/new/project.json" --explain
"$cli" diff "$work/old/project.json" "$work/new/project.json"
cat > "$work/review.json" <<'JSON'
{
  "schema": "brownie.review/1",
  "previous": "489c8abe34b7253d227bd0f639f00de1d378bd4a295a7a6c2602f9e0eaacff0e",
  "candidate": "a58fcca08db16bd50ea000a425833cb4864059914a1683f5338cbda5c432fec9",
  "fuel": 256,
  "deadline_ms": 1000
}
JSON
printf '29999,32999\n30000,30000\n33334,30001\n' > "$work/cases.csv"
"$cli" diff "$work/old/project.json" "$work/new/project.json" \
  --cases "$work/cases.csv" --review-policy "$work/review.json"
```

Expect three value changes and zero candidate mismatches. The headerless
CSV contains signed decimal `input` or `input,expected` rows. The optional
expected output applies to the candidate. The limit is 1,024 cases and
64 KiB. Each side uses a fresh pure Plan, one worker, one window and its
own deadline. Row count times policy Fuel must fit 16 million per side.
`--fuel` controls static analysis separately. A timeout or incomplete
evaluation fails the comparison. Exit 0 reports a completed review even
when cases differ. Inspect `cases.changes` for one-based rows, old/new
events, error transitions, Fuel deltas and expectation mismatches.

## Live replacement

C hosts keep the original ABI 3 table or request `bc3_api_11` with
`bc_get_api_v3(3, sizeof table, &table.base)`. Verify the returned size
before using extension fields. The [native example](../../tests/embed/abi3_deployment.c)
and [Rust bindings](../../bindings/rust-v3/src/lib.rs) exercise these operations.

1. Compile and approve a Plan. Create a Route with that Plan and a fixed
   proof requirement. Epoch 1 identifies the initial installation.
2. Use the Route as the Plan argument to eval, batch or begin. A batch
   takes one snapshot. A yielded invocation remains pinned to its snapshot.
3. Compile, analyze and approve a candidate off the request path. Call
   replace with the expected epoch and the candidate Plan. Save the new
   epoch only on success. Serialize approval decisions in the host.
4. Drain keeps admitted work on its previous snapshot. Revoke-old also
   revokes the previous Program through its installed generation, across
   all routes sharing that Program. This includes live direct Plans. A
   candidate on that same Program must have a higher generation. Revoke
   the Route itself for an emergency stop without a replacement.
5. To roll back, recheck the old Plan against current trusted policy and
   install it at the current epoch. Revoked generations stay invalid.
   Keep a previous Plan only as long as rollback is needed.

A stale epoch, mismatched integer width, exhausted registry, rejected
proof or revoked candidate leaves the previous installation intact.
A Route uses two registry slots plus a snapshot for each draining version
with outstanding work. Replacement reserves a new slot before switching.
Snapshots retain shared program images. Releasing the original Plan does
not affect a Route. Releasing a Route lets already admitted work drain.
Epochs order changes per Route. Authorization generations belong to one
Program and must be managed durably by the trusted host.

## Parallel bulk evaluation

The [C host test](../../tests/embed/abi3_bulk.c) requests `bc3_api_12`
through `bc_get_api_v3(3, sizeof table, &table.previous.base)`. Check that
the returned size matches before using `table.bulk`. Old clients still
receive their original table by size. Rust exposes `Context::bulk`,
`BulkLimits`, `Progress` and `BulkError`.

With the private coupon example above, supply a JSON array of signed
integers. These three rows reserve 75 Fuel in total.

```sh
printf '[29999,30000,33333]\n' > "$demo/inputs.json"
python3 -B "$SDK/host.py" bulk --library "$SDK/libbrownie.so.3" "$demo/project.json" "$demo/inputs.json" \
  --deployment "$demo/deployment.json" --policy "$demo/policy.json" --run "$demo/run.json" \
  --workers 2 --chunk-rows 2 --total-fuel 75 --deadline-ms 5000
```

Expect 32999, 30000 and 30000 in order. The file host accepts up to 16384
rows in 512 KiB of JSON. Native calls accept 1 through 1048576 rows, in
windows of 1 through 16384. All input and output arrays are caller-owned,
valid and disjoint until return. Never mutate inputs during evaluation.

* The host supplies the aggregate limits. Each row still has its own Plan
  budget and deadline. Before any guest work, validate the entire input
  width, output storage, workspace and worst-case fuel reservation. Reserve
  the proven maximum per row when it fits. Otherwise reserve the row's full
  runtime cap. `BC3_REQUIRE_PROOF` rejects that fallback. Unused reservation
  is available to the host after return. Debit actual `fuel_used`, including
  charges incurred in an unpublished final window.
* A call pins one Plan or Route snapshot. Each window uses contiguous ranges,
  the calling Context and up to 15 additional Linux threads with independent
  VM storage. Workers are limited by requested parallelism, window length,
  process CPU affinity and workspace. One worker skips thread creation.
  The requested workspace charges the staging window, VM stores including
  the existing Context, lane and thread tables, and default stack and guard
  reservations for additional workers. This accounting excludes the calling
  stack, shared program, host buffers, allocator overhead and libc internals.
  Output bytes bound the native event array. These are per-call accounting
  limits, not an operating system RSS quota.
* Synchronous evaluation, batch and bulk can use a prepared fast path
  for verified call-free scalar programs with a finite depth-one proof
  inside the budget. It uses prepared and fallback instructions, charges the
  visited blocks, and checks time and revocation at each leader. Bulk flag
  `BC3_REFERENCE` forces the full VM. A guest trap is a completed row.
* Publication commits one ordered window under the same lock as revocation.
  Read only the first `completed` events on failure. Earlier windows survive
  deadline, revocation and resource failure. The pending window is discarded.
  Deadlines are cooperative. Thread startup, joining and cleanup can add
  latency. Drain replacement takes effect for the next call. To reject
  uncommitted work use revoke-old. The file host returns 2 on rejection
  without rows, 3 for completed batches with guest errors and 4 for partial
  results. The native API provides the precise status and progress.

## Prepared execution and tuning in 1.12

Compilation prepares common instructions only for verified, call-free
scalar Programs with a finite bound. Synchronous calls require a Plan
budget covering the proof. Comparisons and their conditional branches
can share dispatch only within one charged block. Checked arithmetic
still uses the Fairy C arithmetic guards. Other instructions fall back
to the scalar interpreter. Stepping and `BC3_REFERENCE` bulk calls
retain the original instruction path. The full VM clears all frames
reachable under the depth proof plus the control state on every begin.
Without a finite proof, it clears the entire store. State size and
workspace accounting are unchanged.

### Choosing bulk settings

Use the approved [coupon example](#try-the-coupon-rule) above. Tuning
runs the actual pure rule repeatedly, so provide the same trusted
deployment, policy and run request as for bulk evaluation. The input
file contains 1 to 16,384 signed integers. The tuner cycles through that
array to reach the requested native row count (1 to 1,048,576).

```sh
"$SDK/bin/browniec-sdk" tune "$demo/project.json" "$demo/inputs.json" \
  --deployment "$demo/deployment.json" --policy "$demo/policy.json" --run "$demo/run.json" \
  --rows 100000 --max-workers 4 --samples 3 --total-fuel 2500000 --deadline-ms 5000
```

The native workspace (default 64 MiB), output quota (default 32 MiB),
total Fuel and deadline apply **per bulk call**, including warmups.
The sample count can be 3, 5 or 7. The tuner tries 1, 2, 4, 8 and the
worker cap, bounded by affinity, row count and the caller's maximum.
It tests 1024, 4096 and 16384 rows per window, clipped to the row count.
Warmups discover actual worker counts after workspace reductions.
Timed rounds alternate order and include startup, joins and publication.
Input preparation and verification are outside the clock. Every full
event buffer must match the warmup, including traps, Fuel and offsets.

The report includes the static cost, measured workspace, sample times
and median for each effective configuration. Apply `recommended.workers`
and `recommended.chunk_rows` manually if the workload is representative.
Changing the window affects the committed prefix on interruption.
No policy, project, Plan or default bulk setting is updated. A file-host
`bulk` request retains its 16,384-row cap even when tuning a larger
native workload.

On Linux AMD64 the new decoded instruction table adds 1,792 bytes per
Program. Small leaf functions use 32 registers and larger leaves use 128.
See the [two measured runs](../engineering/03-performance-budget.md#abi-3-prepared-scalar-execution-on-ubuntu).

## 1.2 development evidence (2026-12-12)

Ubuntu 26.04.1 AMD64, GCC 15.2, Fairy C v1.9.1, default stacks.
The optimized SDK built with `python3 -B tools/build-abi3.py --optimized`
had library SHA-256
`cf39097bec777bbd1d863c18625358ac50268ab96b595b818ad66d912155e6b1`.
The commands above passed, including 100000 ordered rows with arithmetic
traps compared byte for byte against one reference lane, exact and short
budgets, memory and output rejection, an invalid last argument, and
fallback for an unproven loop. A linker-wrapped fixture forced revocation,
expiry and a drain swap at the third row of a six-row call with two-row
windows. The first two preserved only the committed prefix. Drain preserved
all six results from the prior rule. The 504-case comparison below passed.
The Rust suite passed three tests and one compile-fail check. C clients
built with the 1.0.0-dev.2 and 1.1.0-dev.1 tables ran against this SDK.
See [Ubuntu measurements](../engineering/03-performance-budget.md#abi-3-bulk-evaluation-on-ubuntu).
No Windows, full regression, packaging or isolated-worker performance
claim is included.

## 1.1 development evidence (2026-12-12)

Ubuntu 26.04.1 AMD64, GCC 15.2, Fairy C v1.9.1, default stack.
The development build above produced library SHA-256
`89a2cb265214e7b1b730485d38f1e32cade0c6f6e208bf84e921461775450351`.
The SDK verification command passed the coupon and both project widths,
strict policy denial, descriptor tampering, proof loss, increased cost,
cross-thread replacement during a yielded call, rollback, failed swaps
and revocation before publication. Both Rust tests and the compile-fail
test passed. The differential command below checked the same 504 cases.
Six fixtures had finite bounds and the loop was unknown. No measured
charge exceeded its bound or exhausted a proven budget.

The C host compiled with the header and fixture from ad186fd9 passed
against both 1.0.0-dev.2 and this library. The earlier dev.1 host needs
rebuilding, as it did for dev.2. The root CLI and SDK 2 are unchanged.
No optimized build, Windows, full regression, or performance claim.

## 1.0.0-dev.2 evidence (2026-12-12)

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

## Read-only byte rules in 1.13

Use a single source of up to 4096 bytes declaring `module main;` and
`pub fn i32 evaluate(ref u8[] packet)`. The [commerce host](../../examples/embed/abi3-commerce.c)
checks shipping and coupon boundaries, then validates packet totals, truncation,
checksum failure and empty data on the same Context. It also checks a Fuel
trap and rejection of a file import. Its local approvals are for trusted
fixtures only.

```sh
demo=$(mktemp -d)
(cd "$SDK" && cc -std=c11 -Iinclude examples/abi3-commerce.c -Llib -lbrownie -o "$demo/commerce" &&
 LD_LIBRARY_PATH="$SDK/lib" "$demo/commerce")
"$SDK/bin/browniec-sdk" init packet "$demo/packet"
"$SDK/bin/browniec-sdk" inspect "$demo/packet/project.json" > "$demo/deployment.json"
```

The template adapts [packet-ledger](../../examples/packet-ledger.brc) to
the public entry name. It contains a nine-byte sample with total 42 and
allows up to 261 bytes. Review the deployment and use its canonical digest
printed on stderr. Keep the policy under operator control. An example
policy for this sample, with the placeholder replaced after review, is

```json
{
  "schema": "brownie.policy/2",
  "deployment_digest": "<reviewed digest>",
  "generation": 1,
  "limits": {"fuel": 2000000, "deadline_ms": 1000, "input_bytes": 261},
  "capabilities": []
}
```

For the request use `brownie.run/2` with the same digest and generation,
omit `capabilities` and choose limits at or below the policy. The input
ceiling must be positive and cannot exceed the project's `input.max_length`.
After supplying both files, run

```sh
"$SDK/bin/browniec-sdk" eval-bytes "$demo/packet/project.json" "$demo/packet/packet.bin" \
  --deployment "$demo/deployment.json" --policy "$demo/policy.json" --run "$demo/run.json"
```

A negative guest value such as -2 for a truncated record is a successful
evaluation. An over-limit file fails admission (exit 2). Guest traps
return a null value and exit 3. The byte meter charges one Fuel per input
byte before VM preparation and execution. The sample consumed 1,427,890
Fuel on Ubuntu. Analyze reports unknown and a required proof prevents
execution. For batches use [bulk-bytes](#ordered-byte-batches-in-114).
Scalar diff, explanations, tuning and resumable calls remain unavailable for byte inputs.

Request `sizeof(bc3_api_113)` and check the returned size before accessing
`compile_bytes` or `eval_bytes`. The Rust equivalents are
`Program::compile_bytes` and `Context::eval_bytes`. Compile with an input
ceiling in 1..1,048,576. Plan approval binds this ceiling. Native callers
enforce any stricter per-request limit before calling. Keep the borrowed
buffer immutable through return. Empty input is allowed. The VM checks
revocation and deadline between 16-step quanta. Results are discarded on
revocation. Route replacement requires the same profile and ceiling.
The program digest is SHA-256 over the ASCII prefix
`brownie.deployment/2|bytes/1|main::evaluate|i32|pure|byte-fuel/1|`,
the four-byte little-endian ceiling and the lowercase hexadecimal SHA-256
of the exact source. The deployment digest additionally binds the manifest.
Rollback to an earlier SDK requires withdrawing byte deployments first.

## Ordered byte batches in 1.14

The packet template now also creates `packets.bin`. Use the reviewed
deployment, policy and run files from the [single-record example](#read-only-byte-rules-in-113).
With 2,000,000 Fuel per row the four records reserve 8,000,000 Fuel.
The expected values in input order are 42, -2, -3 and -1.

```sh
"$SDK/bin/browniec-sdk" bulk-bytes "$demo/packet/project.json" "$demo/packet/packets.bin" \
  --deployment "$demo/deployment.json" --policy "$demo/policy.json" --run "$demo/run.json" \
  --total-input-bytes 26 --total-fuel 8000000 --deadline-ms 3000 --workers 2 --chunk-rows 3
```

Each CLI record begins with a four-byte unsigned little-endian length,
followed by exactly that many bytes. A zero length denotes an empty record.
Incomplete framing rejects the whole request. A correctly framed short
packet reaches the rule. The file host accepts 1–16,384 records and checks
each length against the run limit. The aggregate input budget covers
payload only, up to 64 MiB. Framing, file decoding and JSON serialization
are outside native workspace and deadline accounting.

C callers request `sizeof(bc3_api_114)` and check the returned size.
Pass a contiguous payload and an array of count + 1 unsigned 32-bit
offsets to `bulk_bytes`. The example offsets are `[0,9,17,26,26]`.
Rust exposes `Context::bulk_bytes` with borrowed payload and offset slices.
Keep both buffers immutable until return. The native limit is 1,048,576
records and 64 MiB of payload. Enforce tighter operator limits in the
host. Existing byte deployments retain their digests and Fuel charges.

Before dispatch the library checks all offsets against the pinned Plan
and payload. Compilation retains the input verifier result and storage
requirements. Each worker uses independent scratch space. Workspace
accounts for scratch per lane, event staging, scheduling metadata and
extra thread stacks. The caller owns the payload, offsets and result array.
The scalar fast path is unavailable. A proof requirement rejects this call.

Successful chunks publish in order. On revocation or deadline, read only
the first `completed` events. Fuel includes discarded work. A row trap is
an event and permits subsequent rows. The CLI reports
`browniec.byte-bulk-result/1` with exit 0 on success, 2 on rejection without
a published prefix, 3 on completed batches containing traps and 4 on
partial completion. To roll back, keep the same deployment and use
`eval_bytes` for individual records after negotiating the 1.13 table.

### Ubuntu measurement

A local C host on Ubuntu 26.04.1 AMD64, i5-12450H, GCC 15.2 -O2 and
Fairy C 1.14.1 compiled the packet template once per version. Each timed
run processed 10,000 nine-byte records with quantity 2 and prices cycling
from 1 to 80. The host checked each total and 1,427,890 Fuel per row
outside the timed interval. Bulk calls used 512-row chunks and a 64 MiB
workspace. Times include native scheduling and exclude compilation and I/O.

| Mode | Median of three runs (ms) | Range (ms) |
| --- | ---: | ---: |
| 1.13 individual calls | 4116 | 3091–4508 |
| 1.14 individual calls | 2685 | 2517–3014 |
| 1.14 bulk, one worker | 5482 | 2865–5755 |
| 1.14 bulk, four workers | 1700 | 1366–4241 |

The one-worker batch was slower than individual calls in this sample.
Variation was substantial. Measure with the target host's CPU allocation
and record sizes before choosing a worker count.

## Prepared byte calls and benchmarking in 1.15

The byte compiler retains an immutable call capture plan alongside the
verifier proof for the same body. Preparation observes the compile deadline.
The VM uses the stored entry cost and capture recipes on each invocation
and resume. Input windows, live loans, registers and cursors remain private
to each execution. ABI 3, byte deployment identities, Fuel charges and
the 16-step polling interval are unchanged.

Run the bundled [benchmark](../../tools/abi3/bench_bytes.py) with Python 3
and GCC on Linux AMD64. It compiles a temporary C driver for the installed
library, without recompiling the SDK. Use a trusted SDK. The driver checks
the selected program digest before issuing its local fixture approval.

```sh
python3 -B "$SDK/examples/bench_bytes.py" "$SDK" --rows 10000 --pairs 6 --chunk-rows 512
python3 -B "$SDK/examples/bench_bytes.py" "$SDK" --case truncated --rows 1000
```

Choose `valid`, `truncated`, `checksum`, `fuel`, `empty` or `constant`.
The `fuel` case expects a Fuel trap on every row. The `empty` case passes
zero bytes to the packet program. The `constant` case uses a separate
pinned rule returning 42 with nine input bytes. The driver pins the process to the first allowed
CPU unless given `--cpu N`. It measures preparation once, warms both paths,
then alternates single/bulk and bulk/single pairs with one worker. Each
pair must match on every event field and total Fuel. Result checks and
input generation are outside the timed region. The JSON includes raw pairs,
median and nearest-rank p95 for entire runs, median throughput and the
median of paired bulk/single time ratios. A ratio below one favors bulk.
With six pairs the p95 is the slowest observation.

For the original build tree add `--probe` to link a separate driver with
the sibling transport, registry and runtime objects. This second run
measures time within `bc3_eval_bytes` and wraps direct malloc, calloc and
free calls. Heap counts use glibc usable sizes and exclude stack storage,
the driver's static buffers and allocations internal to shared libraries.
Retained bytes include the program, context and plan after preparation.
Peak execution bytes are relative to that baseline. Probe timings include
instrumentation and are separate from the shared-library measurements.

### Ubuntu evidence for 1.15.0

On Ubuntu AMD64 with Fairy C 1.14.1 and GCC -O2, the optimized library
SHA-256 was `3eb1ff5d198adb39e1286d1bf37e80713bb48d13fe131efb2ee4d4c3177e4c66`.
The ABI suite, offline Rust tests, Python type check and comparisons against
1.14 passed. The comparisons covered 504 scalar cases and 1,560 byte
events across eight Fuel limits and packet counts from 0 to 64.

The CPU 2 probe with 10,000 valid rows retained 234,880 bytes, up from
227,648 in 1.14. The preparation heap peak remained 513,224 bytes.
Single calls made 10,000 allocations and one-worker bulk made 10,001.
The shared-library paired bulk/single ratio was 1.042 with six pairs.
Other verification overlapped this run. A separate alternating comparison
used 1,000 rows, two timed pairs per process and six processes per version
in ABBA order. Median paired 1.15/1.14 time ratios were 0.941 for single
and 0.940 for bulk. Host variation was large. These observations do not
establish a sustained speedup.

## Input metadata in 1.16

The byte VM now writes bounded start and length fields directly into its
existing [input metadata](../engineering/input-reference-views.md#bounded-metadata-writes-in-sdk-116).
Closing a site and clearing a frame zero contiguous cell ranges. Frame
cleanup preserves the live count of other frames and clears arguments even
when no ordinary sites are active. No extra bitmap or heap storage is needed.
The public ABI, program digests, input ceiling and Fuel prices are unchanged.

Ubuntu AMD64 verification used Fairy C 1.14.1 and the optimized library
`d47b673ca11203ebd8b8ee69f48257d4b65505ff3072a2eda120931f7701a690`.
Against 1.15, all 1,560 byte events and 504 scalar comparisons matched.
The input view tests exercised all 256 low-byte values, 1 MiB endpoints,
grant-only frames, repeated cleanup and descriptor accounting.

After the builds finished, the bundled C driver ran 1,000 valid rows on
CPU 2 with a 512-row chunk, one warm-up pair and two timed pairs per
process. Versions alternated in ABBA order five times. For each process
we took the median per mode, paired adjacent versions and took the median
of their 1.16/1.15 time ratios. Individual calls used 0.713 times the
previous elapsed time and one-worker bulk used 0.705 times. Both modes
improved in all ten comparisons. This measures one packet workload.

In a separate run of the unpacked 1.16 SDK with 10,000 rows and six pairs,
the median paired bulk/single time ratio was 1.130. The shared VM change
does not guarantee a one-worker batching advantage.

## Byte workspaces in 1.17

The existing C and Rust byte bulk APIs now reserve one shared allocation
with disjoint, aligned scratch regions for the admitted workers. Each worker
keeps its region across chunks. The VM constructs fresh row resources in
that region, including input descriptors and any array, list and place
buffers. Resource cleanup runs on return, including guest traps. The next
row rewinds its private allocation cursor. No borrowed input pointer is
stored in the Context. The scheduler releases the allocation after joining
the team. Failure to allocate either the result window or worker storage
returns `BC3_LIMIT` before publishing any output.

The calling thread uses the Context's register bank. Additional workers
receive their own banks. In the general VM, verified call depth bounds register clearing,
including reserved frame zero. Unknown depth clears the entire bank.
Standalone `eval_bytes` still allocates fresh heap scratch on each call.
The byte program identity, Fuel accounting and chunk publication contract
are unchanged.

Byte workspace accounting includes the active worker descriptors, scratch
rounded to 16 bytes, staging and extra workers' register banks, stacks and
guards. Tight budgets sized for 1.16 can admit fewer workers or return
`BC3_LIMIT`. Read the returned progress for the actual worker count and
workspace charge. For an independent comparison, pass `BC3_REFERENCE`
in C or set Rust `BulkLimits.reference` to true. This selects fresh heap
allocations and full register clearing for every byte row while keeping
the same ordering and limits.

### Ubuntu evidence for 1.17.0

The optimized Ubuntu AMD64 library built with Fairy C 1.14.1 had SHA-256
`0d496d7743199664e6e63cbba8ee18937204f866c68db1087ab99b5c2adc5812`.
The ABI suite exercised nested calls, mixed valid rows and array traps,
one to four requested workers, scratch allocation failure, revocation
and a subsequent standalone evaluation. All 1,560 byte events and 504
scalar comparisons matched 1.16. Rust and Python checks passed.

For 10,000 valid packets, one worker and 512-row chunks, the separate
heap probe counted 10,001 direct allocations in 1.16 and two in 1.17.
The extra heap peak was 34,832 bytes in both versions. The two allocations
are the result window and the worker storage block. Standalone calls
still made 10,000 allocations.

On CPU 2, the 1,000-row ABBA comparison described in the 1.16 section
gave median paired 1.17/1.16 elapsed time ratios of 0.979 for individual
calls and 0.953 for bulk. Both comparisons included slower runs.
The separate 10,000-row six-pair 1.17 benchmark gave a median paired
bulk/single ratio of 0.981. Timing variation limits the conclusions.

## Compact byte execution in 1.18

After the ordinary input verifier succeeds, the compiler checks the entire
program for the [compact interpreter](../../tools/abi3/byte_fast.fy).
It accepts a bounded call graph where every function takes the original
read-only byte slice first and returns a scalar. Additional scalar parameters,
checked arithmetic, indexing, length, branches and loops are supported.
The compiler predecodes operands and straight-line runs of at most 16
instructions. A call can only forward the same input. Aliases, cropped
views, owned arrays, records, recursive calls and unsupported instructions
select the general VM before dispatch. A trap never retries the row.

The program digest and logical Fuel schedule stay unchanged. The compact
VM charges the same entry, metadata, frame and return costs even though
it avoids the corresponding heap buffers. Version 1.18 polled deadline and revocation
at run boundaries. Timing-dependent stops can occur at different points.
A compact path does not prove a finite Fuel bound.

Use `browniec-sdk analyze packet/project.json` to check `execution_path`
(`compact` or `general`). Native hosts can negotiate `bc3_api_118` and
call `byte_path` on a Program. Check the returned table size before using
the new pointer. Rust exposes `Program::byte_path()`. Older ABI 3 tables
remain valid. Byte bulk reports the actual path in `fast`, including
through Rust's `Progress::used_fast_path()`.

Add `--reference` to the [packet batch command](#ordered-byte-batches-in-114)
to force the general VM with fresh row scratch and full register clearing.
C and Rust callers use `BC3_REFERENCE` and `BulkLimits.reference`.
Allow enough workspace for the general path when comparing. Existing
deployments can also run on the 1.17 SDK after reopening handles.

### Ubuntu evidence for 1.18.0

On Ubuntu AMD64 with Fairy C 1.14.1 and GCC -O2 the library SHA-256 was
`8b8fadf240a1fbf8ac18c5aa4f6020da9902806d7f62a8d1e2935b0989011152`.
The ABI suite compared automatic and reference paths at Fuel boundaries,
arithmetic and bounds traps, and checked fallback for arrays, subviews
and recursion. The 1.17 comparison matched 1,560 byte events and 504
scalar cases. Rust tests, Python type checks and the relocated packet
example passed.

The same CPU 2 comparison as 1.16 used 1,000 valid packets per run,
512-row chunks, two timed pairs per process after warm-up, and five
ABBA cycles. The median paired 1.18/1.17 time ratios were 0.0499 for
individual calls and 0.0505 for one-worker batches. Both modes improved
in all ten comparisons. This is specific to the nine-byte packet fixture.

In a separate six-pair 10,000-row run the median times were 54.89 ms
for individual calls and 55.00 ms for one-worker bulk. The paired
bulk/single ratio was 1.014. The probe counted zero direct allocations
for individual calls and one for the bulk result window. Retained heap
was 245,184 bytes, up from 234,880 in 1.17. Preparation still peaked
at 513,224 bytes.

## Adaptive byte batches in 1.19

With the packet template and matching operator-approved deployment, policy
and run files, compare a single automatic run with a local tuning sweep.

```sh
browniec-sdk bulk-bytes packet/project.json packet/packets.bin --auto \
  --deployment dep.json --policy policy.json --run run.json \
  --workers 4 --chunk-rows 4096 --total-input-bytes 26 \
  --total-fuel 8000000 --deadline-ms 3000
browniec-sdk tune-bytes packet/project.json packet/packets.bin \
  --deployment dep.json --policy policy.json --run run.json \
  --rows 4096 --max-workers 4 --samples 3 --total-input-bytes 26624 \
  --total-fuel 8192000000 --deadline-ms 5000
```

Manual defaults remain one worker and 4096 rows. With `--auto`, workers
(default 16) and chunk rows (default 4096) are ceilings. The optional
`bc3_api_119.bulk_bytes_auto` table entry and Rust `Context::bulk_bytes_auto`
return the chosen window alongside progress. Check the negotiated table size
before accessing the new entry. Earlier table sizes still work.

The scheduler targets 4096 rows for compact programs or 1024 for general
execution, reducing the window to fit workspace and roughly 256 KiB of
average payload. It budgets 256 rows per compact lane or 32 per general
lane, quartering these thresholds for mean lengths at least 1024 bytes.
CPU affinity, window size and worker memory further constrain concurrency.
This estimate does not account for input-dependent branches or host load.
A smaller window can change the completed prefix at cancellation. Only
consume the first `completed` events. Single-worker scalar and byte calls
skip team setup and partitioning while retaining staged publication,
revocation checks and Fuel accounting.

`tune-bytes` uses the same framed file (1–16384 records). By default it
uses all rows once per call. Optional `--rows` truncates or cycles the
sample up to 1048576 rows. Both the file payload and expanded payload
must fit the input budget (up to 64 MiB, excluding length headers).
Each warmup and timed call gets its own Fuel, deadline, output and workspace
limits. Total tuning work can therefore exceed one call's limits many times.
The sweep compares ordered event digests against an automatic run, discards
windows that cannot fit during warmup, and rejects incomplete or divergent
timed runs and row deadlines. Use `--reference` to force the general VM.
The `browniec.byte-tuning/1` report includes the automatic choice, native
call samples and a lowest-median recommendation. Apply it explicitly with
`--workers` and `--chunk-rows` in manual mode. No settings or approvals
are written.

### Ubuntu evidence for 1.19.0

Optimized Linux AMD64 library SHA-256
`9ba7d03ba1482c403ef8e2e3eb0a26c4aede61a45056088a4cb90af0a13e15a8`.
Against 1.18, 504 scalar comparisons and 1560 byte events matched.
For 1000 valid packets pinned to one CPU, five ABBA cycles gave a median
paired bulk time ratio of 0.998 (1.19/1.18), within run variation.
In a separate sweep of 4096 identical nine-byte valid packets, the best
three-sample medians for one, two and four workers were 13.19, 8.72 and
4.90 ms. Both automatic and measured choices used four workers and a
4096-row window. All three modes (manual default, automatic, recommended)
returned identical rows and used 5848637440 Fuel. These timings exclude
CLI startup and parsing and depend on the machine and packet mix.

## Unsigned cells in 1.20

The Linux AMD64 ABI 3 builder installs `tools/abi3/cells.fy` in the
temporary engine workspace. Its private scalar codec in `cell_codec.h`
preserves all 64 bits between unsigned values and signed VM registers.
Unsigned arithmetic and ordering use these conversions without rebuilding
the operands one bit at a time. Arithmetic guards, dispatch and Fuel
accounting remain in Fairy C. The root CLI and ABI 2 keep `src/cells.fy`.

For verified whole-input byte programs the compact interpreter checks the
unsigned index directly against input length. A negative register represents
an index in the upper half of the unsigned range and fails this check.
Metadata is charged before a failed access. The general VM keeps its
span-aware read path. Public tables, packet format and approval rules
are unchanged.

### Ubuntu measurements

Optimized SDK 1.20.0 library SHA-256
`d9604b865a29053bd8837f812287b56119230d907113bb0dbae7c983f8e99e1e`.
Both SDKs used Fairy C v1.19.2, GCC 15.2 with `-O2`, and CPU 2 on an
Intel Core i5-12450H running Ubuntu 26.04.1 AMD64. The shared-library
driver `tools/abi3/bench_bytes.c` ran 2048 rows with one worker and a
2048-row window. Each run discarded a warmup pair and took the median of
three timed pairs. Five ABBA cycles compared 1.19 and 1.20. Times are
medians across runs. Speedups are medians of paired old/new ratios.

| Packet case | 1.19 bulk ns/row | 1.20 bulk ns/row | Bulk speedup | Single-call speedup |
|---|---:|---:|---:|---:|
| Valid | 3824 | 1962 | 1.96× | 1.94× |
| Truncated | 1073 | 670 | 1.63× | 1.60× |
| Checksum mismatch | 3335 | 1766 | 1.89× | 1.89× |
| Fuel exhausted | 4503 | 2332 | 1.93× | 1.95× |

These measurements exclude compilation and CLI parsing. They describe
the bundled packet workload. Single calls and one-worker batches both
benefit from the same codec.

## Byte VM polling in 1.21

The compact interpreter checks revocation and the absolute row deadline
at entry and before executing each new group of 16 guest instructions.
Short branches, calls and returns carry the remaining instruction count
forward. A straight-line run crossing the boundary is split. Both byte
interpreters use the same VM stop check. The general interpreter keeps
its original polling points. The registry checks time again on exit
unless the VM already reported a deadline. Revocation and batch deadlines
are still checked before publishing a window.

The maximum interval stays at 16 instructions in the compact VM.
A timing-dependent interruption can stop at a different instruction
and consume a different amount of Fuel. Instruction charges, error
locations for deterministic failures and the public ABI remain unchanged.

### Ubuntu results for 1.21.0

The optimized Linux AMD64 library SHA-256 was
`615b64b8cc6220bb81c4bd33a3345dfa3d0bb3c6670c52277abf5bd7232158d7`.
The shared-library comparison repeated the 1.20 protocol above on CPU 2
with Fairy C v1.19.2. Each speedup is the median paired throughput ratio
for 1.21 versus 1.20. Separate linker probes counted clock reads and
revocation checks inside `bc3_eval_bytes`. Each had the counts below.

| Packet case | Checks per row, old → new | 1.20 bulk ns/row | 1.21 bulk ns/row | Bulk speedup |
|---|---:|---:|---:|---:|
| Valid | 38 → 16 | 1451 | 1093 | 1.316× |
| Truncated | 10 → 4 | 486 | 377 | 1.291× |
| Checksum mismatch | 30 → 12 | 1263 | 916 | 1.375× |
| Fuel exhausted | 36 → 15 | 1421 | 1111 | 1.308× |

A separate direct comparison against 1.19 on valid packets measured
2.571× throughput with one worker. Compare paired runs within a session
since absolute times vary. The SDK suite verified the 16-instruction
interval with a controlled clock and in-flight revocation with a barrier.
All 504 scalar comparisons and 1560 byte events matched 1.20.

## Typed byte instructions in 1.22

For verified compact byte rules, preparation selects signed or unsigned
arithmetic and ordering. Arithmetic, bitwise operations and shifts retain
the destination type in the plan. Ordering uses the left operand type
because its destination is boolean. The compact interpreter reads operands
from the current frame and calls the existing checked arithmetic, bitwise
and shift functions directly. It no longer decodes the original scalar
instruction a second time. The general VM remains available via
`--reference`. Public bytecode, ABI tables, Fuel charges and deployment
identities are unchanged.

### Ubuntu measurements for 1.22.0

Optimized Linux AMD64 library SHA-256
`0ca31af2a5251fb9483ddeff3d4a7d1e952dfada93ce279040c02b11f9a07fb7`.
The 1.20 protocol above was repeated on CPU 2 with Fairy C v1.19.2.
Each speedup is the median of paired old/new time ratios. Absolute
times are per-version medians from the same comparison.

| Packet case | 1.21 bulk ns/row | 1.22 bulk ns/row | One-worker speedup |
|---|---:|---:|---:|
| Valid | 1098 | 974 | 1.144× |
| Truncated | 358 | 327 | 1.095× |
| Checksum mismatch | 901 | 798 | 1.140× |
| Fuel exhausted | 1722 | 1498 | 1.166× |

A direct comparison with 1.19 measured 2.96× throughput on valid packets.
A separate local byte rule initialized an i32 from one input byte and
repeated `v = (v * 3 + i) % 251` for i from 0 through 31. Five ABBA cycles
of 2048 rows with a single worker gave 1.24× throughput relative to 1.21.
Each row matched a C calculation and aggregate Fuel agreed.

Across ten ABBA cycles the packet preparation medians were 2.69 ms
and 2.62 ms respectively. The heap probe measured 245184 and 247232
retained bytes, with the same 513224-byte preparation peak. Individual
calls still allocated nothing directly and bulk used one staged window.
The ABI suite compared compact and general events including overflow
locations, shifts, unary operations and low Fuel. All 504 scalar and
1560 byte comparisons against 1.21 matched.

## Compact byte Fuel in 1.23

The compact plan stores the success cost from each instruction through
the end of its straight-line run. These local sums include byte metadata,
call arguments, frame transitions and return costs. They stop at control
transfers and do not predict the total cost of a loop or callee.

The VM debits a funded run once, excluding any instructions beyond the
next 16-instruction poll. With a smaller budget it advances one instruction
at a time so an earlier fault still takes precedence over exhaustion.
An arithmetic fault retains its dispatch cost. An invalid byte index
requires enough budget to attempt the read but consumes only dispatch
and metadata. The VM restores any unused part of the debit before returning
the error. Calls and returns keep their original partial charges.

The general VM remains the reference for complete events, including Fuel
and error offsets. Public tables, program digests, approval limits and
batch reservations are unchanged. This optimization provides no new
whole-program Fuel proof.

### Ubuntu results for 1.23.0

Optimized Linux AMD64 library SHA-256
`1c3b6e1b42533520823db03fedf35df67e8aecd02ef6291712cb192cd90acf77`.
The 1.20 packet protocol on CPU 2 with Fairy C v1.19.2 used 15 ABBA
cycles this time. Throughput ratios are medians of paired old/new times.
Small differences are sensitive to host load.

| Packet case | 1.22 bulk ns/row | 1.23 bulk ns/row | One-worker speedup |
|---|---:|---:|---:|
| Valid | 1559 | 1502 | 1.021× |
| Truncated | 562 | 542 | 1.044× |
| Checksum mismatch | 1231 | 1210 | 1.036× |
| Fuel exhausted | 1638 | 1605 | 1.020× |

The separate comparison against 1.19 measured 2.977× on valid packets.
The 1.22 arithmetic fixture measured 1.025× relative to 1.22. Preparation
medians over ten ABBA cycles were 2.62 and 2.65 ms. The packet heap probe
reported 247232 and 263616 retained bytes, an increase of 16 KiB, with the
same 513224-byte preparation peak.

The ABI suite includes call and return charge boundaries and fault
precedence across polls. A local sweep of the nested read fixture in
`tests/embed/abi3_compact.c` compared every budget from 1 through 727938
for empty input, a zero byte and a byte of value two. The 2183814 complete
events hashed identically to 1.22. The 504 scalar and 1560 packet
comparisons also matched.

## Compact instruction pairs in 1.24

The compact byte interpreter recognizes five adjacent pairs during
preparation. A byte load can widen its result, a constant can initialize
a local, and a register copy can load the next constant. Loop conditions
can combine a comparison with its branch and an assignment can take the
loop back edge. These pairs use spare fields in the existing instruction
layout. In 1.24 both writes remain visible and every original instruction
can still be entered independently.

The interpreter executes a pair together only if both instructions fit
the same funded run and polling interval. A jump to the second instruction
executes it normally. Byte bounds, original error locations and all Fuel
charges remain in force. The general VM, ABI and deployment format are
unchanged.

### Ubuntu results for 1.24.0

Optimized Linux AMD64 library SHA-256
`90c3c79d2a49e5a04756361c3fcd9649f0ddbbe022fadc61fab11a468e1a9552`.
Separate instrumented builds counted 242 interpreter dispatches per valid
packet before fusion and 188 after. The arithmetic fixture from 1.22 went
from 558 to 404. Timings below use uninstrumented libraries on CPU 2,
Fairy C v1.19.2, GCC 15.2 and the 1.23 protocol with 15 ABBA cycles.
Ratios are medians of paired old/new times.

| Packet case | 1.23 bulk ns/row | 1.24 bulk ns/row | One-worker throughput ratio |
|---|---:|---:|---:|
| Valid | 1246 | 1188 | 1.061× |
| Truncated | 404 | 404 | 0.978× |
| Checksum mismatch | 980 | 935 | 1.031× |
| Fuel exhausted | 1361 | 1302 | 1.046× |

A second truncated-input run with 10000 rows, five pairs per run and 20
ABBA cycles measured 0.999×. Short inputs showed no consistent gain.
A separate local driver used valid packets with 8, 32 and 64 records
(37, 133 and 261 bytes), 512 rows and five ABBA cycles. Throughput ratios
were 1.066×, 1.056× and 1.097×. Arithmetic measured 1.043×. A direct
comparison with 1.19 on the original valid packet measured 3.14×.

Packet preparation medians were 2.57 and 2.55 ms. Both heap probes showed
263616 retained bytes and a 513224-byte preparation peak. Tests compared
1024 successive loop budgets against the general VM. The 1.23 nested
read sweep matched across 2183814 events, along with 504 scalar and 1560
byte comparisons. The extracted SDK accepted the previous packet approval
and returned identical batch JSON.

## Optimized Linux calls in 1.25

On Linux AMD64, `tools/build-abi3.py --optimized` adds GCC
`-mtls-dialect=gnu2` and `-fno-plt` to the VM transport and handle registry.
These use TLS descriptors for thread-local state and indirect calls through
the global offset table for external functions. The embedded runtime and
unoptimized builds keep their existing flags. The SDK still exports only
`bc_get_api_v3` and keeps the same SONAME, dependencies and polling interval.

`tests/embed/abi3_dlopen.c` loads the SDK after starting two threads, adds
another thread and evaluates a shared byte plan with independent contexts.
The host has no link-time Brownie dependency. Each worker also checks
rejection of the main thread's context.

### Ubuntu results for 1.25.0

Ubuntu 26.04.1 AMD64, GCC 15.2, Fairy C v1.19.2, optimized library SHA-256
`8e57352dbc3f10e11020c10f6662565245826746ecf99e6b2f4bf4facb5f8733`.
The unpacked SDK and 1.24 libraries ran in the same process on CPU 2 of
an Intel Core i5-12450H. Timings cover prepared one-worker bulk calls.
Each ABBA cycle averaged two calls per version. After two warmup cycles,
20 cycles gave the following medians and paired throughput ratios.
Each batch used 2048 rows except 133 and 261 bytes, which used 512.
All complete output events matched.

| Case | 1.24 ns/row | 1.25 ns/row | Throughput ratio |
|---|---:|---:|---:|
| Valid 9 bytes | 897 | 850 | 1.058× |
| Valid 37 bytes | 3037 | 2826 | 1.076× |
| Valid 133 bytes | 10266 | 9550 | 1.072× |
| Valid 261 bytes | 19878 | 18498 | 1.073× |
| Truncated | 377 | 370 | 1.018× |
| Checksum mismatch | 931 | 880 | 1.059× |
| Fuel exhausted | 1138 | 1081 | 1.058× |
| Arithmetic loop | 2636 | 2492 | 1.063× |

For the 9-byte packet, separate builds with just GNU2 TLS or just
`-fno-plt` measured 1.038× and 1.009× respectively. The heap probe
reported 263616 retained bytes and 513224 peak bytes for both SDKs.
The separate 15-cycle comparison with 1.19 measured 3.368× on valid
9-byte packets. The nested read sweep matched 1.24 across 2183814
events, as did 504 scalar and 1560 byte comparisons. These results
cover the tested Ubuntu host only.

## Compact register reuse in 1.26

The Linux AMD64 byte transport skips register clearing only for a verified
compact plan. The verifier intersects defined registers at forward joins
and checks the invariant on each loop back edge. The entry input is a
separate slice. The compact interpreter writes scalar call arguments,
return values and both destinations of fused pairs before their uses.
New compact instructions must preserve these properties. The general VM
retains depth-based clearing and reference mode resets all 4096 cells.

This change saves writes. It does not shrink the bank or guarantee erasure
of prior data. A linker probe counted 4096 bytes cleared per valid packet
in 1.25 and zero in 1.26. Both versions performed 16 clock reads and 16
revocation checks inside the VM. The packet heap probe still reported
263616 retained bytes and a 513224-byte preparation peak.

### Ubuntu results for 1.26.0

Optimized library SHA-256
`10073ae7ec2ddd067e4aa8e07cdfa81c6ba4b7edcf6d489cde1c34d9c419acbe`.
The 1.25 protocol was run twice on CPU 2, reversing library load and
execution order in the second run. Each column gives the median paired
1.26/1.25 throughput ratio over 20 cycles. Short inputs benefited most.
The longer valid packets showed small slowdowns.

| Case | ABBA | BAAB |
|---|---:|---:|
| Valid 9 bytes | 1.027× | 0.998× |
| Valid 37 bytes | 0.976× | 0.997× |
| Valid 133 bytes | 0.984× | 0.990× |
| Valid 261 bytes | 0.992× | 0.989× |
| Truncated | 1.084× | 1.093× |
| Checksum mismatch | 1.027× | 1.031× |
| Fuel exhausted | 1.023× | 1.033× |
| Arithmetic loop | 1.002× | 0.997× |

The direct 9-byte comparison with 1.24 measured 1.089×. The ABI suite
reran the compact fixtures with alternating nonzero bank patterns and
checked the reset behavior of each path. Deadline recovery, multi-worker
records and the 2183814-event nested read sweep passed. All 504 scalar
and 1560 byte comparisons matched 1.25.

## Single-use temporaries in 1.27

Compact preparation counts uses of each verified temporary, including
call arguments, and marks branch targets. A load can forward its source
slot to a single consumer in the same straight-line run. Forwarding stops
at an intervening store, call or jump target. The original load still
counts toward Fuel and the polling interval.

Fused byte reads, constants and comparisons omit their intermediate
write only if the paired instruction is the sole reader and cannot be
entered by a jump. If a poll or short budget splits the pair, the first
instruction writes its normal result. Multiple readers keep the original
instructions. This analysis is local to verified compact rules and its
scratch arrays are discarded after preparation.

### Ubuntu results for 1.27.0

Optimized Linux AMD64 library SHA-256
`f5bfced466e9243fa26cb2fbd89473a2dfb8a1b1bef6e8b9a08417fb95612149`.
Separate instrumented builds counted writes to the compact VM register
slice, excluding the call return stack. The valid packet went from 202
to 122 writes per row and the arithmetic loop from 490 to 327. These
counts describe VM writes, not hardware memory transactions.

The uninstrumented 1.26 protocol on CPU 2 measured the following paired
throughput ratios relative to 1.26, with 20 cycles in each order.

| Case | ABBA | BAAB |
|---|---:|---:|
| Valid 9 bytes | 1.030× | 1.033× |
| Valid 37 bytes | 1.018× | 1.023× |
| Valid 133 bytes | 1.032× | 1.030× |
| Valid 261 bytes | 1.044× | 1.034× |
| Truncated | 0.982× | 0.988× |
| Checksum mismatch | 1.023× | 1.025× |
| Fuel exhausted | 1.039× | 1.028× |
| Arithmetic loop | 1.014× | 1.006× |

The truncated case slowed down in both orders. Packet preparation took
1.1% longer in a separate ten-cycle paired run. The heap probe remained
at 263616 retained and 513224 peak bytes. Direct valid packet comparisons
measured 1.109× against 1.24 and 3.585× against 1.19.

The compact fixtures exercise values reused at joins, across loop back
edges and in helper arguments, including nonzero register banks. All 504
scalar comparisons, 1560 byte events and the 2183814-event nested read
sweep matched 1.26. The extracted SDK accepted the 1.26 packet approvals
and produced identical batch JSON.

## Counted reductions in 1.28

The compact byte VM recognizes three unit-stride loops with a strict upper
bound and an i32 accumulator. They add a whole-input byte, add the signed
loop index, or compute `(acc * factor + index) % modulus` with a constant
factor and positive constant modulus. The last form checks both intermediate
i32 results. The byte loop requires a bound within the input and room for
any byte in the sum. Branching record validation remains on normal dispatch.

During preparation, `byte_fast.reduction` matches operand flow and
`shorten` checks temporary use counts and jump targets. The forwarded
header load carries a private marker, with no new plan allocation or
change to the bytecode, ABI, approval digest or Fuel schedule. The first
iteration uses ordinary dispatch. A paired store and backward jump can
then enter `reduce`. Each iteration requires its entire Fuel debit.
A guard failure resumes at the original header. A stop inside the
iteration charges the exact prefix up to the 16-instruction boundary.

### Ubuntu results for 1.28.0

Built with `python3 -B tools/build-abi3.py --optimized` on Linux AMD64
using Fairy C 1.19.2. Library SHA-256
`a684e41aaf93edec7f6f68c7c1ea41f86c922c5fa47745a4da378cc206414084`.
The extracted SDK passed doctor, reused the 1.27 packet approvals and
produced identical batch JSON. The heap probe retained 263616 bytes
and peaked at 513224 bytes in both versions.

Median paired throughput relative to 1.27 on CPU 2 with one worker,
20 cycles in each order, comparing full events. Batches held 2048 rows
or 512 for the two largest packets. Both arithmetic cases start at the
first byte and use indices 0 through 31.

| Case | ABBA | BAAB |
|---|---:|---:|
| Valid 9 bytes | 1.215× | 1.214× |
| Valid 37 bytes | 1.407× | 1.408× |
| Valid 133 bytes | 1.466× | 1.467× |
| Valid 261 bytes | 1.478× | 1.480× |
| Truncated | 1.007× | 0.994× |
| Checksum mismatch | 1.297× | 1.276× |
| Fuel exhausted | 1.229× | 1.247× |
| Add index | 2.041× | 2.042× |
| Multiply by 3, add index, mod 251 | 2.113× | 2.098× |

Truncated rows exit before the checksum and showed no consistent gain.
Direct comparisons with 1.24 measured 1.348×, 1.540× and 1.617× for
9, 37 and 261 bytes respectively. These are prepared bulk measurements
on this host and exclude compilation and plan creation.

`python3 -B tools/verify-abi3.py <sdk>` passed, including the 19
deterministic deadline charges recorded with 1.27, short Fuel sweeps
and checked arithmetic traps. The 504 scalar comparisons, 1560 byte
events and 2183814-event nested read sweep matched 1.27. No worker
protocol or other platform was changed or qualified.

## Range specialization in 1.29

The compact byte VM computes the number of complete iterations covered
by the current Fuel budget. It keeps the counter, accumulator and budget
local until the end of this range. An incomplete iteration still runs at
the original instruction boundaries. Stops charge the completed iterations
and the precise prefix up to the original 16-instruction poll.

For a byte sum, the VM checks the funded interval against the input and
reserves room for 255 per byte before reading. A conservative failure
resumes ordinary execution, where the actual byte may still fit. For an
i32 index sum over nonnegative indices, the VM evaluates the arithmetic
series in i64 and checks the final value because every addition is
nonnegative. It still polls throughout the range. Modular reductions
retain the product and addition checks on each iteration.

For byte reads at a computed offset, the prepared plan can combine a
usize addition with its sole reader and optional widening. A jump into
the read or a split poll or debit keeps the separate instructions. The
direct addition requires two nonnegative cells and a sum in signed
64-bit range. High-bit unsigned ordering and additions outside this
range retain the unsigned codec. The ABI and approval format are unchanged.

### Ubuntu results for 1.29.0

Built with `python3 -B tools/build-abi3.py --optimized` on Linux AMD64
using Fairy C 1.19.2. Library SHA-256
`d1759b4d3a96c7e34e1ad64d37fc205b26e0cad3e01998746bb1553b0643e79a`.
The extracted SDK passed doctor and reproduced the 1.28 deployment and
batch JSON with the previous approvals. The heap probe retained 263616
bytes and peaked at 513224 bytes for both libraries.

Median paired throughput relative to 1.28 on CPU 2 with one worker and
20 cycles per order, following the 1.28 protocol. The standalone sum
reads all 261 bytes without parsing records. Both index sums start with
the input byte and add consecutive indices starting at zero.

| Case | ABBA | BAAB |
|---|---:|---:|
| Valid 9 bytes | 0.992× | 0.936× |
| Valid 37 bytes | 1.004× | 0.994× |
| Valid 133 bytes | 1.010× | 1.005× |
| Valid 261 bytes | 1.014× | 1.007× |
| Truncated | 0.949× | 0.864× |
| Checksum mismatch | 0.989× | 0.928× |
| Fuel exhausted | 0.991× | 0.964× |
| Multiply by 3, add index, mod 251 | 1.048× | 1.007× |
| Standalone byte sum | 1.062× | 1.074× |
| Add 32 indices | 1.029× | 1.032× |
| Add 256 indices | 1.061× | 1.083× |

The gains concentrate in long reductions. Short and rejected packets
regressed in both orders, especially truncated rows which exit before
the reduction. The measurements do not isolate the cause of that
slowdown. Direct 1.24 comparisons measured 1.332×, 1.558× and 1.639×
for valid 9, 37 and 261 byte packets. All timings exclude preparation.

`python3 -B tools/verify-abi3.py <sdk>` passed, including stops during
closed-form accumulation, short budgets, high-bit offsets and indexed
reads with multiple consumers. The 504 scalar comparisons, 1560 byte
events and 2183814-event nested read sweep matched 1.28. Rust tests
and Python type checks passed. No other platform was qualified.

## Compact entry in 1.30

`byte_rules.evaluate` checks input and entry Fuel before dispatching.
`evaluate_general` owns the saved VM's state, transaction, scratch buffers
and cleanup. Explicit reference calls always use this path. Verified
compact calls go directly to `byte_fast.run`. This keeps the original
instruction costs, 16-instruction polls and public ABI.

### Ubuntu results for 1.30.0

Built on Linux AMD64 with Fairy C 1.19.2 using
`python3 -B tools/build-abi3.py --optimized`. Library SHA-256
`5a7fc13e9a5c59b4b9d8369e2b529eccdf19c59373ceba6affa7d635005294ae`.
The optimized build now emits GCC's `transport.su` beside `transport.o`.
In this build GCC inlined the compact loop into the 736-byte evaluation
frame. The 170480-byte general frame is separate. Inspection with
`nm -S` and `objdump -dr` confirmed the absence of the large page-probing
loop at compact entry. No compiler inlining overrides were used.

The deterministic deadline fixture samples the stack at the registry
clock read and the first VM poll. The distance was 164816 bytes in 1.28,
172096 in 1.29 and 1088 in 1.30. This measures entry depth only. The
optimized fixture requires a delta below 16 KiB to catch a shared frame
returning. The heap probe stayed at 263616 retained and 513224 peak bytes.

Median paired throughput on CPU 2 with one worker and 20 cycles per order.
The 133 and 261 byte cases used 512 rows and the others used 2048.
The comparisons exclude preparation and check complete event equality.

| Case | vs 1.29 ABBA | vs 1.29 BAAB | vs 1.28 ABBA | vs 1.28 BAAB |
|---|---:|---:|---:|---:|
| Valid 9 bytes | 1.056× | 1.132× | 1.075× | 1.048× |
| Valid 37 bytes | 1.034× | 1.048× | 1.049× | 1.038× |
| Valid 133 bytes | 1.014× | 1.019× | 1.034× | 1.029× |
| Valid 261 bytes | 1.007× | 1.012× | 1.034× | 1.028× |
| Truncated | 1.187× | 1.388× | 1.203× | 1.112× |
| Checksum mismatch | 1.095× | 1.213× | 1.124× | 1.082× |
| Fuel exhausted | 1.065× | 1.150× | 1.090× | 1.057× |
| Modular arithmetic | 1.071× | 1.118× | 1.131× | 1.111× |
| Empty packet | 1.666× | 1.835× | 1.545× | 1.557× |
| Constant return | 2.153× | 2.210× | 2.009× | 2.045× |

The short-input regression recovered in both orders. The 261-byte result
was close to parity with 1.29. Results depend on the host and compiler.
`python3 -B tools/verify-abi3.py <sdk>` exercised the benchmark fixtures,
reference fallback, deadlines and Fuel. The 504 scalar comparisons, 1560
byte events and 2183814-event nested read sweep matched 1.29. The
extracted SDK reused 1.29 approvals and reproduced its batch JSON.
No other platform was qualified.

## Serial compact windows in 1.31

For verified compact byte batches scheduled on one worker, the caller
binds the pinned plan and thread-local workspace once per publication
window. The host keeps the image, row Fuel limit and deadline duration
for the window. The transport uses the scheduler's compact eligibility
decision to skip the reset query and arena rewind. Single calls, general
rules, explicit reference execution and multi-worker batches keep the
existing reset path. The workspace layout still fits the original
Linux AMD64 allocation.

The VM still runs in Fairy C. Every row gets its own deadline bounded
by the batch deadline, including empty rows. The host checks revocation
before each row and restores the previous thread-local bindings before
publishing or rejecting the window. Publication remains under the
registry lock. The deterministic clock fixture checks row expiry, a
successful next row, expiry midway through a window, unchanged rejected
output, exact Fuel and restoration of an existing workspace.

### Ubuntu results for 1.31.0

Built on Linux AMD64 with Fairy C 1.19.2 using
`python3 -B tools/build-abi3.py --optimized`. Library SHA-256
`00d4aa1f23bd54be3825baa48c320d29edf04d81c1a941df7c920350eb7bdd04`.

Median paired throughput relative to 1.30 on CPU 2, one worker and 20
cycles per order. The two longest packets used 512 rows and all other
cases used 2048. One window covered each batch. Timings exclude preparation
and compare complete events.

| Case | ABBA | BAAB |
|---|---:|---:|
| Valid 9 bytes | 0.997× | 1.009× |
| Valid 37 bytes | 1.012× | 1.000× |
| Valid 133 bytes | 1.011× | 1.007× |
| Valid 261 bytes | 1.017× | 1.014× |
| Truncated | 1.027× | 1.036× |
| Checksum mismatch | 1.031× | 1.031× |
| Fuel exhausted | 1.003× | 1.012× |
| Modular arithmetic | 1.018× | 1.006× |
| Empty packet | 1.065× | 1.050× |
| Constant return | 1.081× | 1.060× |

A separate linker probe measured bulk elapsed time minus time inside
`bc3_eval_bytes`, divided by 2048 rows. Ten ABBA cycles with six measured
pairs per invocation gave median estimates of 78.60 to 64.62 ns per valid
9-byte row and 78.40 to 65.33 ns per truncated row. These estimates
include instrumentation and window overhead. The 9-byte end-to-end
throughput showed no consistent change. Gains depend on window size
and the fraction of time spent inside the VM.

`python3 -B tools/verify-abi3.py <sdk>` passed. The heap probe remained
at 263616 retained and 513224 peak bytes. The 504 scalar comparisons,
1560 byte events and 2183814-event nested read sweep matched 1.30.
The extracted SDK reproduced the previous deployment and batch JSON.
No other platform was qualified.

## Compact Fuel accounting in 1.32

During preparation the compact byte VM stores the original instruction
count (1 through 16) in the low five bits of each run descriptor and the
full Fuel debit in the remaining bits. An oversized debit would decline
compact execution. The operand array no longer needs a separate length
byte per instruction. Normal dispatch reads one descriptor. A poll inside
a run still excludes the suffix beyond the original boundary.

When the available Fuel covers only a prefix, the VM finds its end from
the prepared suffix costs, stopping at the first unaffordable instruction.
It executes that prefix together and preserves the original partial
debit for the next instruction. A trap earlier in the prefix still wins.
In particular, an indexed read needs the full operation budget to start
even when a bounds failure consumes only dispatch and metadata.

The stop helper has internal linkage in the Linux transport translation
unit. This lets GCC inline the helper without changing how the entire
runtime is compiled. The order of revocation and clock checks, deadline
units, 16-instruction poll interval and publication checks are unchanged.
A broader compiler option that also inlined the clock conversion slowed
the modular arithmetic case in paired runs and was excluded.

### Ubuntu results for 1.32.0

Built on Linux AMD64 with Fairy C 1.19.2 using
`python3 -B tools/build-abi3.py --optimized`. Library SHA-256
`498fff2670380f3c7c61c923780462a97164a7faa5a6f7efddff5c57283620ff`.
Disassembly of the optimized transport showed direct revocation and
monotonic clock calls in the compact loop. A linker probe counting
BOOTTIME reads matched 1.31 for all six bundled cases, including 36868
reads for 2048 valid packets and 12292 for 2048 truncated packets.
The heap probe measured 261568 retained bytes, down from 263616,
with the same 513224-byte peak.

Median paired throughput relative to 1.31, CPU 2, one worker, 20 cycles
per order, following the 1.31 batch sizes and checking complete events.
Preparation and the separate clock probe are outside these timings.

| Case | ABBA | BAAB |
|---|---:|---:|
| Valid 9 bytes | 1.050× | 1.072× |
| Valid 37 bytes | 1.034× | 1.032× |
| Valid 133 bytes | 1.044× | 1.035× |
| Valid 261 bytes | 1.064× | 1.045× |
| Truncated | 1.048× | 1.043× |
| Checksum mismatch | 1.036× | 1.038× |
| Fuel exhausted | 1.060× | 1.066× |
| Modular arithmetic | 1.043× | 1.043× |
| Empty packet | 1.014× | 1.019× |
| Constant return | 0.993× | 0.988× |

The constant-return case slowed slightly in both orders. A separate
four-byte sum on nine-byte rows measured 1.122× and 1.130× with a
180700 Fuel budget. At 180400, 181200 and 200000 Fuel the same rule
stayed within 0.5% of 1.31. The gain depends on where Fuel runs out.

`python3 -B tools/verify-abi3.py <sdk>` passed, including the new read
admission boundary sweep and a clock failure at an interior poll.
The 504 scalar comparisons, 1560 byte events and 2183814-event nested
read sweep matched 1.31. The extracted SDK reproduced its deployment
and batch JSON. No other platform was qualified.

## Byte predicates in 1.33

The compact plan matches constant-index byte reads followed by equality
or inequality against a literal, unsigned strict comparisons with a
nonnegative literal, and equality or inequality against a usize expression
of the form `base + scale * count`. The latter uses direct arithmetic only
when all three operands are in 0..2147483647. Other values retain the
original checked operations and overflow locations.

The planner excludes interior jump targets and checks all uses of each
temporary it removes. When a comparison feeds both a short-circuit slot
and its branch, the VM writes the slot and branches on the same value.
A split poll or short Fuel budget preserves the intermediate values needed
by later instructions. A failed byte read reports its original offset.
No instruction crosses the funded window and no skipped input is read.

### Ubuntu results for 1.33.0

Built on Linux AMD64 with Fairy C 1.19.2 using
`python3 -B tools/build-abi3.py --optimized`. Library SHA-256
`af9e5dee63eb813dc0f167a19a3b10a20eecbc0e26a8600d50ba95bbd1ee4c2e`.

Median paired throughput relative to 1.32 on CPU 2, one worker, 20 cycles
per order, following the 1.31 batch sizes. Each malformed header case
sets one byte of a valid nine-byte packet to 255. All event bytes were
compared outside the timed region. Preparation is excluded.

| Case | ABBA | BAAB |
|---|---:|---:|
| Valid 9 bytes | 1.057× | 1.046× |
| Valid 37 bytes | 1.013× | 1.011× |
| Valid 133 bytes | 0.999× | 1.003× |
| Valid 261 bytes | 1.000× | 1.008× |
| Truncated | 1.151× | 1.142× |
| Invalid first magic byte | 1.050× | 1.048× |
| Invalid second magic byte | 1.076× | 1.083× |
| Invalid version | 1.081× | 1.098× |
| Invalid record count | 1.102× | 1.107× |
| Checksum mismatch | 1.064× | 1.056× |
| Fuel exhausted | 1.051× | 1.036× |
| Modular arithmetic | 0.988× | 0.993× |
| Empty packet | 1.030× | 1.011× |
| Constant return | 1.006× | 0.996× |

Header rejection saw the largest gains. Long packets stayed close to
parity and the modular loop slowed slightly in both orders. Retained and
peak heap measurements stayed at 261568 and 513224 bytes.

`python3 -B tools/verify-abi3.py <sdk>` passed, including short-circuit
reads, shared values, overflow, short budgets and five deterministic
deadline charges recorded with 1.32. Six bundled cases matched clock
counts and Fuel. An additional comparison varied the number of leading
additions from zero to fifteen across 16 budgets and 15 inputs, matching
3840 events and 16 digests. The 504 scalar comparisons, 1560 byte events
and 2183814-event nested read sweep also matched 1.32. The extracted SDK
reproduced the previous deployment and batch JSON. No other platform
was qualified.

## Prepared blocks in 1.34

After checking incoming branches and uses, the compact planner lowers
eligible instruction sequences to block descriptors. Each original PC
indexes a restartable suffix, bounded by a transfer or 16 instructions.
A descriptor carries the original span and debit. For a fused conditional
exit it also records the taken PC and optional short-circuit slot. The
other successor is the start PC plus the span. A partial debit or poll
before the exit materializes the boolean for the remaining instructions.

A forwarded usize slot load followed by a constant addition can feed a
store, a byte read or a widening byte read. The descriptor records the
action and destination. The fast path requires the entire sequence in
the funded window, nonnegative operands up to 2147483647 and a valid
index for reads. A missed guard leaves the original operation sequence
in charge of overflow, bounds and partial Fuel. The planner declines
compact execution if the debit exceeds the 27 bits available in the
descriptor. The public bytecode, approval and Fuel contracts are unchanged.

Verified i32 addition, subtraction and multiplication use i64 intermediates
and check the guest range at each original PC. The largest product in
magnitude is 2^62. Wider signed operations keep the full checked arithmetic
path. No JIT or generated native rule code is involved.

### Ubuntu results for 1.34.0

Built on Linux AMD64 with Fairy C 1.19.2 using
`python3 -B tools/build-abi3.py --optimized`. Library SHA-256
`c37a2e4d125ee00e94e4485fce21a7878e412c7e61840504de580604ada4e3ac`.
The final build shares one conditional exit path for simple and fused
comparisons. It retains the five-byte instruction layout. The heap probe
measured 261568 retained and 513224 peak bytes, unchanged from 1.33.
The compact entry stack delta was 992 bytes.

Median paired throughput on CPU 2, one worker, 20 cycles per order
against each baseline directly. The two longest packet cases used
512 rows and the others used 2048. The measurements exclude preparation
and compare all event bytes. The malformed inputs follow the 1.33 protocol.

| Case | vs 1.33 ABBA | vs 1.33 BAAB | vs 1.29 ABBA | vs 1.29 BAAB |
|---|---:|---:|---:|---:|
| Valid 9 bytes | 1.072× | 1.041× | 1.330× | 1.306× |
| Valid 37 bytes | 1.063× | 1.059× | 1.182× | 1.174× |
| Valid 133 bytes | 1.101× | 1.054× | 1.120× | 1.113× |
| Valid 261 bytes | 1.059× | 1.057× | 1.125× | 1.121× |
| Truncated | 1.044× | 1.052× | 1.811× | 1.722× |
| Checksum mismatch | 1.079× | 1.036× | 1.434× | 1.378× |
| Fuel exhausted | 1.050× | 1.046× | 1.358× | 1.332× |
| Modular arithmetic | 1.013× | 1.013× | 1.190× | 1.165× |
| Empty packet | 1.064× | 1.064× | 2.153× | 1.986× |
| Constant return | 1.022× | 1.028× | 2.364× | 2.002× |
| Invalid first magic byte | 1.046× | 1.047× | 1.948× | 1.730× |
| Invalid second magic byte | 1.053× | 1.049× | 1.973× | 1.802× |
| Invalid version | 1.039× | 1.031× | 1.855× | 1.753× |
| Invalid record count | 1.036× | 1.042× | 1.843× | 1.705× |

A separate stride-two rule checked a key byte and accumulated its adjacent
value while advancing a mutable offset. Throughput relative to 1.33 was
1.085× and 1.084× on 37 bytes, and 1.088× and 1.099× on 261 bytes.
The first measurement order showed substantial timing variation for
some packet cases. These results describe this workload and host.

`python3 -B tools/verify-abi3.py <sdk>` passed, including offset block
splits, out-of-bounds reads, upper-half usize values and intermediate
i32 overflow. The 504 scalar comparisons, 1560 byte events and 2183814
nested read events matched 1.33. Two additional sweeps varied alignment,
budgets and input for predicates and offset loops, matching 7680 events
and 32 digests. The six bundled cases retained the same clock counts
and Fuel. The extracted SDK reproduced the previous deployment and
batch JSON. No other platform was qualified.

## Fixed-stride fields in 1.35

The compact planner finds usize slots incremented by a positive constant
inside a backedge. This selects candidate byte reads followed by a literal
comparison and branch. The VM checks the actual current slot on every
entry, including after other assignments. It preserves the field register
for later readers and follows the original branch before accessing any
subsequent field.

The planner also recognizes an i32 little-endian expression assembled
from adjacent bytes at the same base, with a high-byte multiplier of 256.
One index conversion and one bounds check cover both bytes. A match
requires the original data flow, single-use intermediates and no interior
jump targets. The plan uses the high bytes of existing load descriptors
for span and destination. It handles a direct base and constant
displacements, including unaligned fields.

At a matching block entry the VM checks the complete debit and range
before executing the group. A split at a 16-instruction poll charges
only the completed prefix on cancellation. The longest group has 13
original instructions. A missing byte, short budget or large offset uses
the original checked path, preserving the location and order of faults.
The public ABI, approval digest and Fuel schedule are unchanged. This
optimization covers individual fields and adjacent pairs. It does not
preload a whole record or replace its loop.

### Ubuntu results for 1.35.0

Built on Linux AMD64 with Fairy C 1.19.2 and
`python3 -B tools/build-abi3.py --optimized`. The SHA-256 of the
packaged `libbrownie.so.3` was
`3deb90bbe5f1cf8a81d5412b50a2a028687736fb311d0ca77b894b5dd5e8bd94`.

A local harness timed prepared public bulk calls with one worker pinned
to CPU 2. A was 1.34.0 and B was 1.35.0. Each column reports the median
of 20 paired throughput changes after two warmup cycles. Each cycle
averaged the two times per build before dividing A time by B time.
Batches held 512 rows for 133–261 bytes and 2,048 for smaller inputs.
The harness compared all output events outside the timed calls.

| Workload | ABBA | BAAB |
| --- | ---: | ---: |
| Valid packet, 9 bytes | +1.2% | +1.1% |
| Valid packet, 37 bytes | +11.4% | +11.0% |
| Valid packet, 133 bytes | +14.3% | +13.7% |
| Valid packet, 261 bytes | +13.2% | +15.6% |
| Guard and sum, stride 2, 37 bytes | +5.7% | +5.7% |
| Guard and sum, stride 2, 261 bytes | +5.9% | +4.4% |
| LE16 sum, 256 bytes, stride 2 | +25.6% | +34.9% |
| LE16 sum, 256 bytes, stride 4 | +30.5% | +33.6% |
| LE16 sum, 256 bytes, stride 8 | +32.1% | +35.7% |
| Missing checksum, one record | −4.5% | −0.3% |
| Wrong checksum, one record | −2.8% | −5.4% |
| Arithmetic control | −3.2% | −2.0% |

The guard reads the key at offset 1, exits above 250 and adds the byte
at offset 2. LE16 sums use bytes 0 through 255 with starting offset 0
for stride 2 and 2 for strides 4 and 8. The large packet exceeded the
4–8% target. The guard alone fell short of 8–15%. Short failure paths
and the arithmetic control lost throughput. Host load varied between
runs, so these paired results are local observations. The packet heap
probe reported the same 261,568 retained and 513,224 peak bytes in both
builds.

## Record accumulation in 1.36

After a guard succeeds, the compact VM can execute an entire loop tail
such as `sum = sum + (x[pos + 2] as i32); pos = pos + 2;` and the jump
back to the loop header in one dispatch. Direct indexing and constant
displacements use the same path. The planner checks for an i32 accumulator,
a positive constant usize step, the same cursor for the read and increment,
single-use temporaries and no interior jump targets. It reuses the existing
block descriptor. The earlier guard still runs before any read of the value.

The packet example also uses a 14-instruction tail. It adds an i32
product to a running sum, saves a field and advances two independent
usize slots before the backedge. Both the product and the sum must fit
i32. The matcher checks the register dependencies so the field save
cannot change either increment.

The VM requires a fully funded block and bounded increments. The byte
sum also requires a valid index and room to add 255. A failed check
resumes the original instructions at the accumulator load. The original
block debit and suffix costs preserve Fuel at polls inside the 11-, 13-
and 14-instruction tails. The loop condition and guard still run on
each iteration. No public ABI or Fuel schedule changes are required.

Existing multi-iteration reductions take priority. They enter through the
store and jump at the end of the first iteration. Replacing that jump with
the new single-iteration tail bypassed the checksum reduction in an early
candidate. With a wrong checksum on a 261-byte packet, that candidate lost
41% throughput in both execution orders. The final planner leaves those
backedges intact.

### Ubuntu results for 1.36.0

Built with `python3 -B tools/build-abi3.py --optimized` on Linux AMD64
using Fairy C 1.19.2. The packaged library SHA-256 was
`70658ff2ab96640e9a7acbc771e6bd6466843dac643b063432536f209e670d26`.

The same local one-worker protocol as in 1.35 compared A (1.35.0) with
B (1.36.0) on CPU 2. Each column shows the median paired throughput
change across 20 cycles after two warmups. The harness checked complete
events outside the timed calls. The 261-byte wrong-checksum case isolates
the checksum loop by returning before record processing.

| Workload | ABBA | BAAB |
| --- | ---: | ---: |
| Valid packet, 9 bytes | +3.1% | +0.7% |
| Valid packet, 37 bytes | +8.3% | +7.7% |
| Valid packet, 133 bytes | +11.7% | +15.5% |
| Valid packet, 261 bytes | +13.8% | +12.6% |
| Guard and sum, stride 2, 37 bytes | +29.7% | +30.0% |
| Guard and sum, stride 2, 261 bytes | +28.3% | +29.8% |
| Wrong checksum, 261 bytes | −0.8% | 0.0% |
| Wrong checksum, one record | −1.2% | −0.6% |
| Missing checksum, one record | −2.7% | −2.3% |
| LE16 sum, stride 2 | −2.2% | −0.9% |
| LE16 sum, stride 4 | −1.6% | −1.0% |
| LE16 sum, stride 8 | −2.0% | −1.8% |
| Fuel exhaustion | +3.5% | +3.4% |
| Arithmetic control | +0.1% | +1.2% |

The short failure paths and standalone LE16 sums remain below baseline.
Host load varied, so small differences warrant caution. The packet heap
probe remained at 261,568 retained and 513,224 peak bytes. Clock call
counts and Fuel totals agreed across six 2,048-row scenarios. The C
deadline fixture checks 58 additional stop points against 1.35.0.

## Counted sums in 1.37

For loops that add an already computed i32 field, the compact planner
recognizes a 12-instruction tail with two independent usize increments
and a backedge. This includes little-endian words at fixed strides. The
same matcher handles the 14-instruction weighted case from 1.36. Both
paths check the actual accumulator and indices before committing stores.
An unfunded tail or an out-of-range result resumes at the original load.

The byte checksum reduction uses one cursor over fully funded iterations.
Its 14- and 15-instruction iterations need at most one clock check each,
including when the previous iteration ended with zero polling credit.
On success the VM debits the complete range once. On cancellation it uses
the cursor distance and the original block costs to debit only completed
iterations and the executed prefix. A partial iteration still runs in the
ordinary VM. The ABI, Fuel prices and 16-instruction polling interval are
unchanged.

### Ubuntu results for 1.37.0

Built on Linux AMD64 with Fairy C 1.19.2 using
`python3 -B tools/build-abi3.py --optimized`. Packaged library SHA-256
`f151820be9f3bfbd4fdd5350c844bd724bc31940c9533ebd908ac5d7e179a30d`.

The 1.35 single-worker protocol compared 1.36.0 (A) with 1.37.0 (B)
on CPU 2. Each column reports the median paired throughput change over
20 cycles after two warmups. All output events were compared outside the
timed region. The LE16 cases sum fields in 256-byte inputs.

| Workload | ABBA | BAAB |
| --- | ---: | ---: |
| LE16 sum, stride 2 | +27.6% | +27.6% |
| LE16 sum, stride 4 | +23.8% | +21.6% |
| LE16 sum, stride 8 | +22.5% | +22.6% |
| Valid packet, 9 bytes | +2.6% | +2.1% |
| Valid packet, 37 bytes | +1.0% | +1.8% |
| Valid packet, 133 bytes | +0.8% | +0.9% |
| Valid packet, 261 bytes | +1.5% | +1.1% |
| Wrong checksum, 261 bytes | +3.3% | +2.8% |
| Wrong checksum, one record | +1.7% | +1.5% |
| Missing checksum, one record | +2.8% | +2.6% |
| Guard and sum, stride 2, 37 bytes | +0.2% | +0.2% |
| Guard and sum, stride 2, 261 bytes | +0.2% | +0.3% |
| Empty input | −0.3% | +0.2% |

Most of the gain is specific to counted word sums. The example packet
uses the existing weighted tail. Small differences in ordinary guard and
sum rules and empty inputs are within local measurement noise. The heap
probe reported 261,568 retained and 513,224 peak bytes in both builds.

`python3 -B tools/verify-abi3.py <sdk>`, Python type checks and offline
Rust tests passed. The deadline fixture matched 28 additional stop points
from 1.36.0. Six 2,048-row scenarios matched clock counts and Fuel. Local
differential runs matched 504 scalar cases, 1,560 packet events and seven
sets of 3,840 byte events. Windows was not evaluated.

## Record loop guards in 1.38

The compact planner recognizes three unsigned loop tests. A cursor can
be compared with a register, a literal or the input length. The length
test can also include a nonnegative constant offset. The matcher checks
the original operands, the exit destination, single-use intermediates
and the absence of interior jump targets. Existing multi-iteration
reductions retain their own headers.

For stepped byte reads the VM also recognizes a comparison against the
previous key stored in a mutable slot. It reloads that key on every
iteration and keeps the new byte available after branching. A duplicate
or decreasing key can still return before a missing value is accessed.

The original instruction stream remains available for partial Fuel and
large unsigned operands. The VM charges only the completed prefix when
a poll interrupts a header. The public ABI, Fuel schedule and polling
interval are unchanged.

### Ubuntu results for 1.38.0

Built on Linux AMD64 with Fairy C 1.19.2 using
`python3 -B tools/build-abi3.py --optimized`. Packaged library SHA-256
`cb6dbdd6e23265fae788e0c2254805d6b94296850e4c129be8704c1f9b3abee7`.

The one-worker protocol from 1.35 compared 1.37.0 (A) with 1.38.0 (B)
on CPU 2. Each column reports median paired throughput changes over 20
cycles after two warmups. All events were compared outside timed calls.
The ordered case checks strictly increasing byte keys and adds the value
byte of each two-byte record. Batches held 2,048 rows for 32-byte inputs
and 512 rows for 256-byte inputs.

| Workload | ABBA | BAAB |
| --- | ---: | ---: |
| Valid packet, 9 bytes | +2.6% | +3.0% |
| Valid packet, 37 bytes | +4.2% | +4.0% |
| Valid packet, 133 bytes | +4.3% | +4.5% |
| Valid packet, 261 bytes | +4.1% | +3.9% |
| Guard and sum, stride 2, 37 bytes | +16.6% | +16.8% |
| Guard and sum, stride 2, 261 bytes | +17.4% | +17.2% |
| Ordered keys and sum, 32 bytes | +17.3% | +18.1% |
| Ordered keys and sum, 256 bytes | +20.5% | +19.6% |
| LE16 sum, stride 2 | +13.2% | +13.1% |
| LE16 sum, stride 4 | +14.8% | +15.1% |
| LE16 sum, stride 8 | +11.9% | +15.1% |
| Wrong checksum, 261 bytes | −0.2% | −0.2% |
| Missing checksum, one record | −1.2% | −1.5% |
| Wrong first magic byte | −3.5% | −2.0% |
| Invalid count | −3.0% | −3.4% |
| Empty input | −0.6% | −0.8% |

A separate direct comparison against 1.34.0 in both orders measured
+33.9% to +34.9% on valid 261-byte packets, +57.9% to +58.3% on the
261-byte guard and sum, and +79.6% to +83.5% across the LE16 strides.
The missing checksum case lost 3.6% to 4.5% and invalid counts lost
5.0% to 5.4% against 1.34.0. Short rejection paths remain a limitation.
Host load varied across runs. The packet heap probe reported 261,568
retained and 513,224 peak bytes on both 1.37.0 and 1.38.0.

`python3 -B tools/verify-abi3.py <sdk>`, Python type checks and offline
Rust tests passed. The deadline fixture matched 24 additional stop points
from 1.37.0. Six 2,048-row scenarios matched clock counts and Fuel. Local
differential runs matched 504 scalar cases, 1,560 packet events and eight
sets of 3,840 byte events. Windows was not evaluated.

## Compact dispatch in 1.39

The ordinary VM loop debits the current polling window directly when
funded. Only a short budget enters `fund_prefix`, which finds the funded
prefix and retains the original failed-call and failed-return charges.
`run_fields` executes adjacent prepared spans in the same frame, including
backedges. It returns the first ordinary PC or the exact PC of a failed
guard, together with the remaining polling credit.

The IR holds at most 256 instructions. During preparation each call
stores its original PC in its spare instruction tag after a checked
conversion. The 32-entry return stack therefore occupies 32 bytes
instead of 256 on AMD64. The guest frame layout and the reserved zero
bank are unchanged. Calls still consume their original frame, argument
and return costs. The ABI and 16-instruction poll interval are unchanged.

### Dispatch probe

Use the original local build directory printed by
`python3 -B tools/build-abi3.py --optimized`. The probe needs its engine
sources and sibling objects. It runs outside the timed SDK.

```sh
python3 -B tools/probe-abi3-dispatch.py "$build_dir" --output dispatch.json
```

The probe copies the staged engine into a temporary workspace and adds
counters at checked source locations. It compares single and bulk events
for the six benchmark fixtures. Counts cover one bulk row. Dispatches
count ordinary interpreter iterations, including interior no-ops.
Field entries count transfers into the specialized loop. Span attempts
include failed guards. Shortfalls count prefix searches. The text size
comes from the original shared library, including the compiler frontend.

### Ubuntu results for 1.39.0

Built on Linux AMD64 with Fairy C 1.29.2 using
`python3 -B tools/build-abi3.py --optimized`. Packaged library SHA-256
`c84bbc6b428379c019971bc15bfbad85f29550ea37dc853e5a4848b860f3c062`.
The baseline was the 1.38.0 rebuild with the same compiler, SHA-256
`06cea4365d6347a481f7c78eb5cc756cd9948d6318490173945bbe355b2a4dc0`.

The stack distance between the registry and first compact poll dropped
from 976 to 800 bytes. The heap probe reported unchanged retained and
peak memory of 261,568 and 513,224 bytes. GCC inlined the specialized
loop. The native function containing the compact evaluator grew from
16,938 to 17,383 bytes. Library text grew by 896 bytes. The source split
does not establish a smaller instruction cache footprint. Hardware
performance counters were unavailable on this host.

A candidate skipping leading no-op dispatches through a descriptor bit
lost 2.2–3.8% throughput on truncated packets and was discarded.

The final build used the 1.35 one-worker protocol on CPU 2. A is the
1.38 rebuild, B is 1.39. Each order reports the median paired throughput
change over 20 cycles after two warmups. Host contention varied widely.
The last two columns repeat the experiment with thread CPU time in place
of elapsed time. CPU ratios exclude time descheduled and do not measure
end-to-end latency.

| Workload | ABBA | BAAB | CPU ABBA | CPU BAAB |
| --- | ---: | ---: | ---: | ---: |
| Missing checksum, one record | +4.7% | +2.8% | +4.8% | +5.3% |
| Empty input | +5.2% | +8.4% | +8.1% | +8.5% |
| Wrong first magic byte | +4.8% | +5.5% | +7.4% | +8.4% |
| Wrong second magic byte | +4.8% | +6.0% | +4.3% | +6.0% |
| Invalid version | +2.8% | +6.2% | +3.4% | +5.0% |
| Invalid count | +4.5% | +8.1% | +6.8% | +8.1% |
| Constant | +11.5% | +12.0% | +12.9% | +12.6% |
| Arithmetic | +1.8% | −1.0% | +1.0% | +1.0% |
| Valid packet, 9 bytes | +7.6% | +1.4% | −3.8% | −0.5% |
| Valid packet, 261 bytes | +2.4% | +2.2% | +2.1% | +2.3% |
| Guard and sum, 261 bytes | +8.2% | +8.0% | +8.4% | +8.4% |
| Ordered keys and sum, 256 bytes | −3.6% | −0.1% | −0.1% | 0.0% |

The arithmetic improvement missed the 2–5% target. The 4–8% short
rejection target was not consistent across all cases. The probe recorded
12 ordinary blocks and 29 dispatches for a truncated row, with no field
entries or shortfalls. A valid 9-byte row executed 23 ordinary blocks
and 64 dispatches, entering the specialized loop once for five spans.

The ABI 3 verifier, Python type checks, Rust tests and SDK relocation
passed. Cross-version comparisons covered 504 scalar cases, 1,560
packet events, eight additional sets of 3,840 byte events and six clock
and Fuel scenarios. The C fixture includes a late call above PC 127,
a guard exit in a callee and partial Fuel around a missing read.
Windows was not evaluated.

A further elapsed-time check in both orders measured +5.2% to +5.6%
for truncated rows, +9.0% to +9.7% for the first magic byte, +8.5% to
+8.6% for invalid counts and +1.6% to +2.0% for 261-byte packets.
Arithmetic was +0.7% to +1.0%. Valid 9-byte rows were +0.3% to +1.6%
and ordered 256-byte rows were −0.7% to 0.0%. Neither of the last two
workloads shows a reliable gain across runs.

## Prepared guards in 1.40

The compact planner recognizes complete blocks ending in a conditional
jump. Supported shapes include a length comparison with a nonnegative
constant, a constant-index byte compared with a literal, a widened count
compared with a limit and a size compared with a constant plus a scaled
count. The existing checked range for the size calculation applies.
The planner checks the original operands and reader counts before
eliding intermediate writes. It keeps the length and widened count
available for subsequent blocks.

The guard loop follows the original successors and preserves the boolean
slots used by short-circuit joins. Each block checks its own funding and
bounds. A mismatch can therefore return before a subsequent missing byte
is accessed. A missing byte, an unsupported arithmetic range or a partial
budget resumes ordinary evaluation at that block. The original suffix
costs determine the exact debit on cancellation. Neither the ABI nor the
16-instruction polling interval changes.

Guard descriptors reuse the high word of an ordinary block. Bit 55
identifies a guard when the top byte is zero. The record loop still uses
the top byte alone. The dispatch probe separately counts guard entries
and attempted guard blocks.

Counted loop descriptors now retain the cursor slot, bound source and
exit PC. Register bounds, literal bounds, input lengths and displaced
length tests have separate tags. The matching loop tail also stores the
cursor, accumulator and backedge location in the existing block
descriptor. The plan size is unchanged.
After a successful tail, the record loop can enter the prepared header
directly, preserving the separate header debit and poll. The probe
counts these entries in `direct_headers` separately from `span_attempts`.

### Ubuntu results for 1.40.0

Built on Linux AMD64 with Fairy C 1.29.2 using
`python3 -B tools/build-abi3.py --optimized`. Packaged library SHA-256
`b4f371a54df577721c9075824b63eedfa284c7cc0867aa1ec3948df6d0c3b918`.

The 1.35 one-worker protocol compared A (1.39.0) and B (1.40.0) on
CPU 2 with 20 paired cycles per order after two warmups. These are
median paired elapsed-time throughput changes. Complete output events
were compared outside timed calls.

| Workload | ABBA | BAAB |
| --- | ---: | ---: |
| Empty input | +4.3% | +4.4% |
| Missing checksum, one record | +10.0% | +10.1% |
| Wrong first magic byte | +3.3% | +2.7% |
| Wrong second magic byte | +6.0% | +5.0% |
| Invalid version | +6.9% | +7.1% |
| Invalid count | +5.7% | +6.5% |
| Wrong checksum, one record | +6.7% | +7.4% |
| Valid packet, 9 bytes | +6.2% | +4.4% |
| Valid packet, 37 bytes | +1.0% | +0.4% |
| Valid packet, 133 bytes | 0.0% | −0.3% |
| Valid packet, 261 bytes | −0.8% | −0.5% |
| Guard and sum, 261 bytes | +0.5% | +0.8% |
| Ordered keys and sum, 256 bytes | −5.0% | −5.0% |
| LE16 sum, stride 2 | −2.2% | −1.5% |
| LE16 sum, stride 4 | −2.8% | −2.1% |
| LE16 sum, stride 8 | −3.3% | −1.8% |

The truncated case reached the lower end of its 10–18% target. The
magic and count checks fell short of their targets. Large valid packets
showed little change. Ordered keys and standalone word sums lost
throughput in both orders. Host load varied during the separate thread
CPU measurements. The heap probe remained at 261,568 retained and
513,224 peak bytes. Stack distance between the registry and first
compact poll increased from 800 to 832 bytes.

The ABI 3 verifier, type checks, Rust suite and relocated SDK passed.
The deadline fixture compared 12 additional stops with 1.39.0. Six clock
and Fuel scenarios matched. Cross-version checks covered 504 scalar
cases, 1,560 packet events and nine sets of 3,840 byte events including
both short-circuit directions. Windows was not evaluated.


The separate dispatch probe counted 8 ordinary dispatches for a
truncated row, down from 29 in 1.39.0. A valid 9-byte row went from
64 to 43. Each used one guard entry and seven guard block attempts.
These counts exclude the work performed inside the guards.

## Compact returns in 1.41

The compact plan distinguishes constant leaves and forwarding wrappers
from ordinary entries. A wrapper must open its input view, call a
function with that view as its only argument, close the view and return
the call result unchanged. The evaluator retains both guest frames and
their original register banks. It can derive the return address from
the entry PC. When both exit instructions are funded, it applies the
original poll before or after closing the view if the interval expires.
An underfunded exit resumes at the close. Nested calls retain their
return stack.

The planner also recognizes a literal followed by an optional safe
i32 negation, view close and return. An internal return tag records
the number of original instructions. If the window ends inside that
sequence, the evaluator writes the literal and resumes at the next
original PC. A fully funded constant leaf exits after its initial poll
and debit. Original opcodes determine partial charges. The ABI, source
digest, error offsets and 16-instruction polling interval are unchanged.

### Ubuntu results for 1.41.0

Built on Linux AMD64 with Fairy C 1.29.2 using
`python3 -B tools/build-abi3.py --optimized`. Packaged library SHA-256
`edb98611fb49c2a3462dff431b652b2af3a94ff58148215679c9e5a23ee999f9`.

The 1.35 protocol compared A (1.40.0) with B (1.41.0) on CPU 2.
Each order used one worker, two warmup cycles and 20 paired cycles
with prepared plans. The table shows median paired elapsed-time
throughput changes. Complete events matched outside the timed calls.
The additional forwarding fixture calls a helper returning −27 for
lengths below nine and 19 otherwise.

| Workload | ABBA | BAAB |
| --- | ---: | ---: |
| Constant leaf | +5.3% | +6.3% |
| Empty input | +8.3% | +10.5% |
| Missing checksum, one record | +1.5% | +0.9% |
| Wrong first magic byte | +7.8% | +5.7% |
| Wrong second magic byte | +7.1% | +5.6% |
| Invalid version | +1.3% | +0.8% |
| Invalid count | +4.7% | +4.7% |
| Wrong checksum, one record | +0.1% | +1.7% |
| Valid packet, 9 bytes | −1.1% | −1.3% |
| Valid packet, 37 bytes | −0.3% | −0.3% |
| Valid packet, 133 bytes | +0.8% | −0.1% |
| Valid packet, 261 bytes | −0.1% | −0.6% |
| Insufficient Fuel | −1.3% | −1.1% |
| Arithmetic | +0.3% | −0.1% |
| Forwarded length check, 8 bytes | +16.7% | +10.9% |
| Forwarded length check, 9 bytes | +10.6% | +6.6% |
| Guard and sum, 261 bytes | 0.0% | +0.2% |
| Ordered keys and sum, 256 bytes | −1.5% | −0.9% |
| LE16 sum, stride 2 | −0.4% | −0.3% |
| LE16 sum, stride 4 | −0.4% | −0.2% |
| LE16 sum, stride 8 | −0.1% | −0.1% |

Host load varied. A second elapsed-time run measured +8.9% in both
orders for the constant, +15.5% and +15.9% for empty input, +2.9%
and +0.3% for the missing checksum and −0.9% and −2.0% for the valid
9-byte packet. The insufficient Fuel case lost 4.4% and 1.3%.
The separate thread CPU comparison measured +5.9% and +5.7% for
the constant, −1.5% and −1.1% for the valid 9-byte packet and −1.8%
and −0.8% for ordered keys. The constant met its 5–12% target.
Only some early errors reached 5%. The valid packet missed its
4–8% target. No general speedup is established for record loops.

The isolated dispatch probe counted 4 → 0 ordinary dispatches for
the constant, 8 → 1 for empty input, 8 → 4 for a missing checksum
and 43 → 39 for the valid 9-byte packet. The counters exclude guard
and field work. The heap probe stayed at 261,568 retained and 513,224
peak bytes. Stack distance to the first compact poll rose from 832
to 848 bytes.

The ABI 3 verifier, relocated SDK, type checks and Rust suite passed.
Six clock and Fuel cases matched, along with six wrapper deadline
stops recorded on 1.40.0. Cross-version checks covered 504 scalar
cases, 1,560 packet events and nine sets of 3,840 byte events.
Windows was not evaluated.

## Funded reductions in 1.42

The compact planner records the cost of a complete loop iteration
in bits 32–47 of the header block and its original instruction count
in bits 48–54. The existing reduction proof excludes other entries
into the body. Preparation requires unit costs for arithmetic loops.
Byte sums retain the original per-PC suffix costs for length and read
charges. No additional per-PC table or per-row allocation is needed.

A bounded, fully funded range can skip the division that determines
the number of affordable iterations. Partial iterations still resume
at the original header. A closed-form sum advances directly between
polls. A checked multiply-add recurrence retains its 16-PC countdown
and derives the exact debit from completed iterations and the current
prefix. An arithmetic fallback leaves the failing iteration unpaid.

The Linux transport reads the pinned thread-local plan directly and
checks the atomic generation watermark before each clock read. It
never caches a revocation decision across polls. The compact path
compares BOOTTIME nanoseconds with the deadline scaled from 100 ns
ticks. Large values use the original tick comparison to avoid
overflow. Clock failure still stops evaluation. Row and batch exit
checks retain their original clocks and publication rules.

The deterministic revocation test pauses at the second compact clock
read. It verifies that the next poll detects revocation before another
clock read and that the caller's output is untouched. The deadline
fixture checks both time scales at expiry and one nanosecond earlier,
plus 36 stops in a 17-PC recurrence against 1.41.0.

### Ubuntu results for 1.42.0

Built on Linux AMD64 with Fairy C 1.29.2 using
`python3 -B tools/build-abi3.py --optimized`. Packaged library SHA-256
`231f23c30eebb9c7817847d96e833f4936665a10f5a8eea65c3fb81789a65212`.

Isolated experiments on the 1.41 VM measured +5.1% and +5.4% for
the inline revocation check on a 261-byte packet. Comparing in
nanoseconds alone measured +3.9% and +4.0% at ordinary uptime.
The shipped comparison includes a large-uptime fallback. These
experiments are separate and their gains cannot be added. An
experimental cumulative poll counter slowed the multiply-add loop
by about 3% in the Fuel-only build and was discarded.

The 1.35 protocol compared A (1.41.0) with B (1.42.0) on CPU 2.
One worker ran prepared plans for two warmups and 20 paired cycles
per order. The table reports median paired elapsed-time throughput
changes. Complete events were checked outside the timed calls.

| Workload | ABBA | BAAB |
| --- | ---: | ---: |
| Constant leaf | +3.4% | +2.7% |
| Empty input | +2.2% | +1.9% |
| Missing checksum, one record | +4.5% | +3.7% |
| Wrong first magic byte | +3.3% | +3.6% |
| Wrong second magic byte | +2.9% | +3.0% |
| Invalid version | +3.7% | +3.5% |
| Invalid count | +3.8% | +4.1% |
| Wrong checksum, one record | +3.0% | +3.5% |
| Valid packet, 9 bytes | +4.0% | +3.7% |
| Valid packet, 37 bytes | +3.7% | +2.6% |
| Valid packet, 133 bytes | +4.6% | +4.5% |
| Valid packet, 261 bytes | +4.5% | +4.4% |
| Insufficient Fuel | +2.8% | +3.2% |
| Arithmetic | +1.7% | +2.0% |
| Forwarded length check, 8 bytes | +2.1% | +2.1% |
| Forwarded length check, 9 bytes | +1.2% | +1.1% |
| Guard and sum, 261 bytes | +4.0% | +4.3% |
| Ordered keys and sum, 256 bytes | +1.7% | +1.9% |
| LE16 sum, stride 2 | +4.3% | +4.1% |
| LE16 sum, stride 4 | +5.3% | +3.9% |
| LE16 sum, stride 8 | +3.6% | +3.5% |
| Wrong checksum, 261 bytes | +5.6% | +5.7% |
| Sum of integers 7 through 70 | +6.0% | +5.8% |

The valid 261-byte packet fell short of the 5–12% target. The
checksum rejection met it. Guarded accumulation reached the lower
end of the 4–10% record target. Ordered keys did not. The 32-step
multiply-add loop missed its 3–8% target. Thread CPU measurements
also showed gains of 4.5% and 4.9% for the valid 261-byte packet
and 1.4% and 1.5% for the multiply-add loop.

The heap probe remained at 261,568 retained and 513,224 peak bytes.
Stack distance to the first compact poll decreased from 848 to 816
bytes. The ABI 3 verifier, type checks, Rust suite and relocated SDK
passed. Clock counts and Fuel matched in six scenarios. Cross-version
checks covered 504 scalar cases, 1,560 packet events and nine sets of
3,840 byte events. Windows was not evaluated.

## Prepared serial rows in 1.43

The registry binds the immutable byte program, compact plan, context
register bank and row Fuel once per single-worker compact request.
The stack descriptor borrows the pinned objects across all windows
in that request. Only input, length and deadline vary per row. The
serial transport bypasses the per-row workspace TLS lookup and the
general reset and reference selection branches. The public ABI and
single-row and parallel entry points are unchanged.

The planner stores the fixed entry debit and minimum admission cost.
Both compact entry points share the same evaluator. Input length is
still charged before checking the minimum. A rejected admission
therefore keeps the original partial Fuel count. Each row retains
its own deadline checks. Staging, cancellation, TLS restoration and
publication remain under the registry's existing rules.

### Ubuntu results for 1.43.0

Built on Linux AMD64 with Fairy C 1.29.2 using
`python3 -B tools/build-abi3.py --optimized`. Packaged library SHA-256
`1b0532488f2fba1f0d15c4f4804bb1e67bbc1ffbfa9283108c1dc93e427ca32f`.

The 1.35 protocol compared A (1.42.0) with B (1.43.0) on CPU 2.
A single worker ran prepared plans for two warmups and 20 paired
cycles per order. The table reports median paired throughput changes
by elapsed time. Complete events were checked outside the timed calls.

| Workload | ABBA | BAAB |
| --- | ---: | ---: |
| Constant leaf | +3.5% | +4.2% |
| Empty input | +1.1% | +2.9% |
| Missing checksum, one record | −0.2% | +0.7% |
| Wrong first magic byte | +0.1% | +1.0% |
| Wrong second magic byte | +0.3% | +0.9% |
| Invalid version | −0.3% | +1.2% |
| Invalid count | −0.6% | +0.6% |
| Wrong checksum, one record | +0.4% | +0.6% |
| Valid packet, 9 bytes | +1.7% | +1.7% |
| Valid packet, 37 bytes | +0.8% | +0.6% |
| Valid packet, 133 bytes | +0.6% | +1.3% |
| Valid packet, 261 bytes | +0.4% | +0.2% |
| Insufficient Fuel | +1.4% | +1.9% |
| Arithmetic | +0.7% | +0.8% |
| Forwarded length check, 8 bytes | +3.0% | +2.9% |
| Forwarded length check, 9 bytes | +1.7% | +2.2% |
| Guard and sum, 261 bytes | −0.3% | +0.2% |
| Ordered keys and sum, 256 bytes | +0.9% | +0.7% |
| LE16 sum, stride 2 | −0.2% | −0.2% |
| LE16 sum, stride 4 | −0.4% | −0.7% |
| LE16 sum, stride 8 | +0.6% | 0.0% |

The 9-byte case missed the 5–12% target. Thread CPU measurements
showed +1.4% in both orders. The 261-byte case missed its 2–5%
target and remained close to measurement noise. LE16 sums at
strides 2 and 4 lost less than 1% in both elapsed-time orders.
Retained heap increased by 128 bytes to 261,696 in the packet probe.
Peak heap remained 513,224 bytes. The first compact poll's stack
distance in the single-row test fell from 816 to 784 bytes.

For a repeatable check from the repository, run
`python3 -B tools/abi3/bench_serial.py BASELINE_SDK CANDIDATE_SDK --cpu 2`
with two trusted optimized Linux SDK directories. The five groups
cover short rejections, small and large valid packets, ordered
records, and arithmetic and constant controls. The tool checks
complete events and Fuel, then exits with status 1 if any case
loses more than 2% in both orders. This is a local regression
threshold, not a statistical confidence bound. All seven cases
passed. In this separate run the 261-byte ratios ranged from
−0.6% to +0.7%, and truncated packets lost 0.7–0.9%.

The ABI 3 verifier, relocated SDK, type checks and Rust suite passed.
The deadline test observed one binding across two windows and a
fresh binding on the next request. Dirty-bank and revocation probes
cover the serial entry. Clock counts and Fuel matched in six cases.
Cross-version checks covered 504 scalar cases, 1,560 packet events
and nine sets of 3,840 byte events. Windows was not evaluated.

## Deadline policies in 1.44

The optional C table `bc3_api_144` adds `bulk_bytes_policy`. Existing
entry points, automatic scheduling, the CLI and Rust bindings keep
Strict behavior. The policy belongs to the call and never changes a
Plan, Route, approval, digest or subsequent request. Check the returned
table size before using the new function on an older library.

```c
bc3_api_144 table;
bc3_api *base = &table.previous.previous.previous.previous.previous.previous.previous.base;
uint32_t status = bc_get_api_v3(BC3_REVISION, sizeof table, base);
if (status == BC3_OK && base->size == sizeof table) {
    status = table.bulk_bytes_policy(ctx, plan, payload, length, offsets, count,
                                     &limits, BC3_DEADLINE_BALANCED,
                                     out, capacity, &progress);
}
```

| Policy | Clock interval in original instructions | Extra instructions between checks vs Strict |
| --- | ---: | ---: |
| `BC3_DEADLINE_STRICT` | 16 | 0 |
| `BC3_DEADLINE_BALANCED` | 64 | 48 |
| `BC3_DEADLINE_THROUGHPUT` | 256 | 240 |

Strict delegates to `bulk_bytes`. The two opt-in policies require a
compact byte plan, manual scheduling with `workers=1` and no
`BC3_REFERENCE`. Unknown modes, incompatible worker counts and
reference requests return `BC3_ARGUMENT`. An otherwise admissible
general byte plan returns `BC3_DENIED`. There is no automatic downgrade.

Choose a longer interval only when the application accepts later
deadline detection. Use Throughput for bounded work whose worst-case
delay is acceptable to the host. The interval is an instruction count.
Scheduling and individual instruction costs preclude a wall-time
guarantee. Later detection can change Fuel charged on expiry and which
rows reach the publication check. Keep Strict for deadline-sensitive
rules. Every policy preserves Fuel checks, the original 16-instruction
revocation checks and the row exit and batch publication checks.

The transport creates a stack-local poll state for each invocation.
The Fairy VM carries an opaque token only during that synchronous call.
Each probe reads the pinned program's atomic revocation watermark.
The first VM poll always reads BOOTTIME. Subsequent clock reads occur
every first, fourth or sixteenth poll. No VM clock is needed for a row
that fails admission before entering the interpreter.

### Ubuntu results for 1.44.0

Built on Linux AMD64 with Fairy C 1.29.2 using
`python3 -B tools/build-abi3.py --optimized`. Packaged library SHA-256
`768a1a5ce116a487c296cd9e79e0ffcd9885cfd70bab9af18f59e110fc3a9bdc`.

Run `python3 -B tools/abi3/bench_serial.py OLD NEW --cpu 2` to compare
the unchanged entry points. For the opt-in comparisons use the same
1.44 SDK for both paths and add `--candidate-policy 64` or
`--candidate-policy 256`. Only B opts in. The following are median
paired throughput changes on a single worker after two warmups, in
ABBA / BAAB order. Each comparison checks full events and Fuel.
The first column compares 1.44 with 1.43 over 20 cycles. The last two
compare with 1.44 Strict over 30 cycles using `--cycles 30`.

| Case | Strict vs 1.43 | Balanced vs Strict | Throughput vs Strict |
| --- | ---: | ---: | ---: |
| empty | +0.2% / +1.0% | +0.4% / +0.7% | +0.1% / 0.0% |
| truncated | +0.3% / +0.1% | +40.2% / +40.7% | +39.7% / +39.4% |
| 9B | +1.9% / +2.1% | +50.0% / +50.1% | +59.4% / +60.0% |
| 261B | +3.2% / +3.2% | +110.7% / +110.7% | +171.9% / +173.5% |
| ordered | +2.2% / +1.3% | +29.6% / +29.2% | +36.4% / +36.0% |
| arithmetic | +1.2% / +1.2% | +74.7% / +76.1% | +108.5% / +109.9% |
| constant | −0.7% / −0.1% | +0.8% / +0.4% | +0.5% / +0.7% |

In the initial 20-cycle run, the 261-byte Balanced gain varied from
84.9% to 108.6%. The repeat reached 110.7% in both orders. These
numbers reflect different deadline sampling contracts. Strict alone
gained 3.2% for 261 bytes and about 2% for 9 bytes. The constant case
showed a small loss in the Strict run. None of the seven cases crossed
the 2% regression threshold in both orders.

`tools/probe-abi3-dispatch.py` instruments a separate build. For the
9-byte packet the VM read the clock 16, 4 and 1 times respectively.
For 261 bytes the counts were 405, 102 and 26 with 405 revocation
checks in all three modes. These counts exclude scheduler reads.
The heap probe stayed at 261,696 retained and 513,224 peak bytes.
Single-row stack distance to the first poll increased from 784 to
816 bytes.

The relocated SDK, ABI 3 verifier, Rust tests and type checks passed.
Tests cover rejection, route use, exact interrupted prefixes, in-flight
revocation on a skipped clock boundary and compact/reference event
parity across short Fuel budgets. Six legacy clock and Fuel scenarios
matched 1.43. Cross-version comparisons covered 504 scalar cases,
1,560 packet events and nine sets of 3,840 byte events. Windows was
not evaluated.

## Byte sum cycles in 1.45

The compact evaluator now advances a proven byte sum by poll intervals.
A register bound produces a 14-instruction iteration. A literal or
input length bound produces a 15-instruction iteration. The existing
planner has already proved the counter step, destination and backedge.
Before entering the loop, the evaluator limits the range to funded
iterations and checks the last index and the worst-case i32 sum.

Any complete byte covered by the incoming credit is consumed first.
Each subsequent successful poll covers one byte and carries one or two
instructions forward. A second byte is consumed only when the credit
covers its entire iteration and the funded range still contains it.
The evaluator never reads ahead of the next revocation check. This
limits a single interval to two complete iterations, even under the
longer clock policies. A four- or eight-byte unchecked load would cross
an original polling boundary.

On a stop, the completed byte count and original suffix charges recover
the exact prefix debit, including a partially funded header or read.
An unsafe range, overflow risk or unfunded final iteration still follows
the ordinary VM. There is no change to the ABI, policy intervals or
preparation data.

For a like-for-like comparison, run
`python3 -B tools/abi3/bench_serial.py OLD NEW --cpu 2 --baseline-policy 64 --candidate-policy 64`.
Use 16 or 256 on both sides to measure Strict or Throughput.
Omitting either flag uses the existing manual serial entry on that side.
The three added cases cover a 261-byte packet with an incorrect
checksum and two sums over complete 261-byte inputs. The benchmark
checks the rejection code and the sums against independent expectations.

### Ubuntu results for 1.45.0

Built on Linux AMD64 with Fairy C 1.29.2 using
`python3 -B tools/build-abi3.py --optimized`. Packaged library SHA-256
`fbb91f996c3d2ab1ddbda73415cf8f210edea7b9143524a176ae760a6e691f12`.

Grouping consecutive polls with an extra inner loop reduced Balanced
checksum throughput by about 5% in a preliminary run. Inlining the
poll across the whole VM also reduced ordered ID throughput under
the optional policies. The selected build inlines the shared probe
only in the byte reduction. The ordinary VM still calls its wrapper.
Both use the same atomic check, clock phase and BOOTTIME conversion.

The table compares 1.44.0 with 1.45.0 at the same deadline interval
on CPU 2 with a single worker, two warmups and 20 measured cycles per
order. Each cell shows the median paired throughput change for ABBA
and BAAB. The baseline always uses the same policy as the candidate.

| Workload | Strict | Balanced | Throughput |
| --- | ---: | ---: | ---: |
| Empty input | +1.0% / +0.1% | +0.1% / −0.4% | −0.4% / +0.3% |
| Truncated packet | −0.6% / +0.1% | −1.7% / −1.0% | −0.9% / −0.7% |
| Valid 9 bytes | 0.0% / +0.1% | +0.4% / −0.5% | +2.5% / +2.2% |
| Valid 261 bytes | +1.5% / +1.4% | +2.1% / +1.9% | +7.1% / +7.5% |
| Bad checksum, 261 bytes | +2.8% / +3.0% | +5.3% / +4.3% | +31.1% / +30.3% |
| Byte sum, input length | +3.1% / +3.2% | +5.0% / +5.8% | +34.9% / +36.0% |
| Byte sum, register bound | +3.1% / +3.3% | +5.6% / +5.8% | +38.3% / +39.4% |
| Ordered IDs | +0.4% / −0.2% | +0.8% / +0.9% | +0.9% / +1.2% |
| Arithmetic | +0.2% / −0.2% | +1.3% / +0.4% | +1.4% / +0.7% |
| Constant | −0.5% / −0.7% | −0.2% / −0.6% | −0.2% / −0.5% |

Throughput had the largest improvement because most of its polls
only check revocation. Balanced missed its 10–25% checksum target.
Strict was close to the 3% lower bound. Only Throughput reached the
3–10% target for a complete 261-byte packet. The truncated Balanced
case lost up to 1.7%. No case lost more than 2% in both orders in
the final comparison. Host load varied. A preliminary 12-cycle Strict
run flagged empty, ordered and constant cases. Those losses did not
repeat over 30 cycles, when the bad checksum improved by 7.0–7.4%.

The isolated probe observed 226 byte-sum polls on a valid 261-byte
packet. Of these, 33 covered two bytes. The first byte was handled
before entering the reduction. Across the entire packet the three
policies still performed 405 revocation checks and 405, 102 and 26
VM clock reads respectively. All seven fixtures retained their 1.44
poll counts. Retained and peak heap stayed at 261,696 and 513,224
bytes. The single-row stack distance to the first poll rose from
816 to 832 bytes. Library text grew by 384 bytes.

The ABI 3 verifier, relocated SDK, Rust tests and type checks passed.
Cross-version checks included 504 scalar cases, 1,560 packet events,
nine sets of 3,840 byte events and 36,096 additional byte sum events.
The deadline fixture compared 132 stops with the saved VM across both
loop shapes. Revocation at the 256-instruction clock boundary stopped
all modes at the next 16-instruction check. Windows was not evaluated.

## Ordered record loops in 1.46

The compact planner can combine an ordered byte key check with a
fixed-stride sum, a byte multiplied by an invariant i32 factor, or
a nonzero quantity multiplied by a little-endian 16-bit price.
It accepts both increasing and nondecreasing key checks. The plan
matches the verified operands, use counts, branches and stores.
Field displacements, strides, register numbers and failure arms come
from the program. A different shape keeps its existing execution path.

Header tags 68–70 select the three forms. Spare bits of the key read
descriptor hold the successful instruction count and Fuel debit,
excluding the skipped failure arms. The original instructions and
suffix costs remain addressable. No extra plan array is allocated.

On entry, the evaluator limits the run to complete funded iterations
and proves the maximum byte index for that range. It keeps the cursor,
counter, previous key and sum in local variables. A failed ordering or
quantity check, possible i32 overflow, missing byte or partial budget
returns to the existing VM at the first uncommitted header. Only
completed iterations update guest state. On interruption, the prefix
charge includes each read whose original PC has completed. The ABI,
deadline policies, revocation checks and publication rules are unchanged.

### Ubuntu results for 1.46.0

Built on Linux AMD64 with Fairy C 1.29.2 using
`python3 -B tools/build-abi3.py --optimized`. Packaged library SHA-256
`064dea052b72c84e52a3b7dcbc578169c500b80d88b6dfb36a7c38a9f80d2dc3`.

Run `python3 -B tools/abi3/bench_serial.py OLD NEW --cpu 2 --baseline-policy 16 --candidate-policy 16`
with trusted 1.45 and 1.46 SDKs. Repeat with 64 and 256 on both sides.
The benchmark compares complete events and Fuel outside timed calls.
The ordered and weighted cases each process 128 two-byte records.
The bad-ID packets have valid checksums and a zero ID at index 0, 31
or 63. The table reports median paired throughput changes for ABBA
and BAAB after two warmups and 20 cycles per order on one worker.

| Workload | Strict | Balanced | Throughput |
| --- | ---: | ---: | ---: |
| Empty input | −0.2% / −0.6% | −0.5% / −0.7% | −0.4% / −0.2% |
| Truncated packet | 0.0% / −0.2% | +1.1% / +1.0% | +1.0% / +1.5% |
| Valid 9 bytes | −0.2% / −0.4% | −0.4% / −0.7% | −1.9% / −1.1% |
| Valid 261 bytes | +22.2% / +22.5% | +44.5% / +44.3% | +80.6% / +79.4% |
| Bad checksum, 261 bytes | −0.3% / +0.3% | +0.5% / +0.2% | +0.7% / −0.1% |
| Byte sum, input length | 0.0% / 0.0% | +0.2% / 0.0% | +1.5% / +1.7% |
| Byte sum, register bound | −0.2% / −0.1% | +0.2% / −0.8% | +0.9% / +0.1% |
| Ordered IDs | +115.9% / +118.5% | +287.6% / +279.3% | +401.5% / +398.7% |
| Weighted sum | +146.4% / +147.2% | +382.9% / +377.2% | +512.3% / +508.3% |
| Bad ID, first | +0.1% / +0.1% | −0.7% / −0.3% | +1.2% / +0.4% |
| Bad ID, middle | +10.2% / +13.3% | +26.1% / +26.3% | +47.4% / +46.1% |
| Bad ID, last | +21.5% / +21.1% | +43.7% / +44.1% | +78.7% / +77.5% |
| Arithmetic | −0.4% / 0.0% | +0.4% / +0.3% | +0.8% / +0.2% |
| Constant | +0.5% / −0.9% | −0.7% / −1.0% | +0.4% / −0.5% |

On the Intel Core i5-12450H, the 261-byte packet processed its first
record through the existing field path and the remaining 63 in one
prepared run. Instrumented field span attempts fell from 256 to 4.
The 9-byte packet reached the same header with no records left to
amortize entry overhead. Its throughput fell by 0.2–1.9%. The checksum
failure exits before the record loop. These results depend on the
workload and host.

The dispatch probe reported identical VM poll counts across versions.
Library text grew by 6,848 bytes. The measured compact entry stack
delta stayed at 832 bytes. Cross-version checks compared 89,976 byte
events, including padded strides, malformed records and partial Fuel.
The compact and deadline fixtures also check the saved VM against
the prepared path at Fuel boundaries and interior stop points.

## First record dispatch in 1.47

In 1.46, a straight-line block could include both the loop setup and
the first comparison. Its fallthrough bypassed the prepared header,
so a one-record input reached that header only after the work was done.

For the three record shapes recognized by `lower_record`, preparation
now ends an ordinary setup block at the loop header. Every affected
suffix retains its own length and Fuel debit. A view marker followed
only by fused literal stores can initialize the frame in the same
dispatch as the header (internal tag 71). A poll inside setup charges
only its completed prefix on interruption. A short setup budget
falls back to the original instructions.
The header checks the bound before entering `run_records`, including
when the input declares zero records. A short budget after a completed
record leaves the next header to the normal partial-debit path.

This changes the internal execution plan only. ABI 3, program digests,
the Fuel schedule and the three deadline policies are unchanged.

### Ubuntu results for 1.47.0

On Linux AMD64 (Intel Core i5-12450H), build with Fairy C 1.29.2 and
`python3 -B tools/build-abi3.py --optimized`. The packaged library
SHA-256 is `b73c2b29f2824f62b7848d59455aad33f98b1f1ab601f1e4657f77ae4974b9d6`.

Run `python3 -B tools/abi3/bench_serial.py OLD NEW --cpu 2 --baseline-policy 16 --candidate-policy 16 --cycles 20`
with the 1.46 and 1.47 SDK directories. Repeat with both intervals
set to 64 and then 256. Each cell shows median paired throughput
change for ABBA and BAAB after two warmups per order, on one worker.
The 5-, 9- and 13-byte packets contain zero, one and two records.
The one-pair rule evaluates an ordered key and value without a packet
header or checksum. The benchmark checks results and Fuel outside
the timed calls.

| Workload | Strict | Balanced | Throughput |
| --- | ---: | ---: | ---: |
| Empty input | −0.2% / +0.8% | +0.1% / −0.7% | +0.1% / +0.2% |
| Truncated packet | −0.9% / −1.2% | +0.7% / −0.4% | −1.1% / −0.2% |
| Valid 5 bytes | −0.4% / −1.3% | −1.2% / −0.4% | +1.8% / +1.2% |
| Valid 9 bytes | +3.0% / +2.8% | +4.3% / +4.0% | +6.7% / +5.4% |
| Valid 13 bytes | +7.2% / +4.0% | +8.0% / +7.2% | +10.9% / +11.0% |
| One ordered pair | +13.4% / +13.1% | +20.0% / +20.4% | +20.8% / +20.4% |
| Valid 261 bytes | +0.1% / +1.0% | +1.0% / +1.1% | +7.0% / +7.7% |
| Bad checksum, 261 bytes | +0.4% / +0.4% | 0.0% / −0.2% | 0.0% / −1.4% |
| Byte sum, input length | +2.5% / −0.2% | −0.8% / −1.0% | −0.5% / +0.9% |
| Byte sum, register bound | −0.1% / −2.0% | −0.5% / −0.1% | −1.4% / +0.7% |
| Ordered IDs | +1.8% / −0.2% | +3.1% / +3.2% | +5.1% / +4.8% |
| Weighted sum | +1.1% / +0.8% | +2.6% / +3.0% | +9.7% / +10.4% |
| Bad ID, first | −0.7% / −0.8% | −1.0% / −0.5% | +0.7% / +1.1% |
| Bad ID, middle | +0.3% / −0.1% | +1.6% / +1.3% | +6.8% / +6.3% |
| Bad ID, last | +0.3% / +0.3% | +1.2% / +1.2% | +6.5% / +6.4% |
| Arithmetic | −0.6% / −0.3% | −1.0% / −0.3% | −1.3% / −1.2% |
| Constant | +0.1% / +0.3% | 0.0% / −0.3% | +0.2% / +0.4% |

On 9-byte packets the dispatch probe counted 32 ordinary dispatches
instead of 39. Prepared iterations rose from 0 to 1, from 1 to 2 on
13-byte packets and from 63 to 64 on 261-byte packets. The 5-byte
packet bypassed the record body entirely. It showed no consistent
gain across policies. Changes near zero, including Strict on large
packets, should be treated as noise. Timings are host-specific and
other processes were active during the measurements.

VM poll counts matched for all nine probe inputs under all three
policies. Library text grew by 1,344 bytes. The compact entry stack
delta remained 832 bytes. Cross-version checks compared 89,976 byte
events and 504 scalar cases. The compact and deadline tests cover
setup faults, a zero bound, short records, partial Fuel and a stop
five instructions into the nine-instruction initializer.

## Guard exits in 1.48

The compact byte VM now records the comparison predicate during
`lower_guard`. Each guard kind already fixes its operand positions.
The prepared byte equality check reuses the constant index in the
first instruction. This avoids decoding a separate comparison on
every row without allocating another plan table.

When a guard chain leads to a constant return, the root function or
its sole forwarding wrapper can finish in one step. The return and
optional wrapper exit cover at most six original instructions. A poll
inside that span charges only the completed prefix, including a view
close when appropriate. A partial budget, computed return or live
caller still uses the ordinary VM path. The optimization does not
change ABI 3, the Fuel schedule or the deadline policies.

The row poll token holds the program pointer and approved generation
from the pinned plan. Both stay fixed until the registry releases the
row. Every VM poll still loads the live atomic revocation watermark,
even when a sampled policy skips a clock read. A per-row countdown
starts at zero and skips 0, 3 or 15 subsequent clock reads after each
sample for Strict, Balanced or Throughput. The deadline fixture
revokes the plan during the first VM clock read and checks that the
next 16-PC boundary stops execution without publishing the row.

### Ubuntu results for 1.48.0

Build the optimized Linux AMD64 SDK with Fairy C 1.29.2 using
`python3 -B tools/build-abi3.py --optimized`. The packaged library
SHA-256 is `0e5161553725f96dfaa106eaaa6d83b3d1059640b40f7828a93296d4f1ffe9bd`.

Run `python3 -B tools/abi3/bench_serial.py OLD NEW --cpu 2 --baseline-policy 16 --candidate-policy 16 --cycles 20`
with 1.47 and 1.48 SDK directories. Repeat with 64 then 256 on
both sides. Results show median paired throughput changes for ABBA
and BAAB on one worker after two warmups per order. The four new
malformed headers have recomputed checksums and independent expected
return values. The harness compares full events and Fuel outside
the timed calls.

| Workload | Strict | Balanced | Throughput |
| --- | ---: | ---: | ---: |
| Empty input | +1.3% / +0.3% | +1.6% / +1.6% | +1.2% / +1.6% |
| Truncated packet | +7.9% / +7.1% | +6.5% / +6.4% | +6.1% / +6.3% |
| Bad magic, first | +0.3% / +1.4% | +1.1% / +1.3% | +0.7% / +1.6% |
| Bad magic, second | +2.8% / +3.6% | +1.5% / +1.3% | +0.9% / +1.9% |
| Bad version | +8.5% / +9.8% | +9.6% / +8.8% | +8.6% / +8.2% |
| Excess count | +3.8% / +3.7% | +0.8% / +1.8% | +1.7% / +1.3% |
| Valid 5 bytes | +1.7% / +1.5% | −0.4% / −0.4% | −2.5% / −1.8% |
| Valid 9 bytes | +0.7% / +1.3% | +0.9% / +1.7% | +2.9% / +2.8% |
| Valid 13 bytes | +1.4% / +2.3% | +1.9% / +1.3% | +2.5% / +2.0% |
| One ordered pair | +0.2% / +0.8% | +0.1% / +0.4% | +0.5% / +1.5% |
| Valid 261 bytes | 0.0% / 0.0% | +2.3% / +2.2% | +6.4% / +6.1% |
| Bad checksum, 261 bytes | +0.9% / +0.4% | +1.1% / +0.9% | +3.0% / +3.1% |
| Byte sum, input length | +0.4% / +0.7% | +2.0% / +2.1% | +4.8% / +6.0% |
| Byte sum, register bound | +1.1% / +0.7% | +1.9% / +2.0% | +2.8% / +3.5% |
| Ordered IDs | 0.0% / +0.1% | +1.9% / +1.9% | +5.6% / +4.7% |
| Weighted sum | +0.1% / +0.1% | +2.5% / +2.6% | +4.8% / +4.4% |
| Bad ID, first | +0.7% / +0.9% | +1.5% / +1.0% | +4.1% / +4.0% |
| Bad ID, middle | +0.2% / +0.2% | +2.0% / +2.2% | +4.9% / +4.9% |
| Bad ID, last | 0.0% / +0.2% | +2.0% / +2.4% | +6.0% / +6.3% |
| Arithmetic | +0.2% / −0.1% | −1.0% / −0.3% | −1.2% / −1.2% |
| Constant | +0.2% / −0.1% | +0.1% / −1.2% | −0.3% / −0.3% |

These timings are specific to the Intel Core i5-12450H host with other
processes active. The truncated packet went from four ordinary VM
dispatches to zero and empty input from one to zero. Strict showed
no measurable throughput change for the valid 261-byte packet. The
5-byte packet with no records lost 1.8–2.5% under Throughput. No
case lost more than 2% in both orders for the same policy.

The dispatch probe reported identical revocation checks and clock
reads across all nine inputs and all three policies. Library text
grew by 1,152 bytes. The compact entry stack delta rose from 832 to
880 bytes. Cross-version checks compared 96,024 byte events and 504
scalar cases, including 6,048 guard events across 32 programs.

For a cumulative comparison from 1.43 to 1.48, repeat the command
with both policy options omitted to use the original default API.
Under this separate comparison, throughput increased by 15.5% / 15.8%
for truncated packets, 5.5% / 5.6% for valid 9-byte packets and
27.7% / 27.2% for valid 261-byte packets. Ordered IDs improved by
126.6% / 126.1% and weighted sums by 153.2% / 152.8%.

## Sampled VM polls in 1.49

The compact VM still checks the live revocation watermark at each
16-PC boundary. The first poll reads BOOTTIME. Later polls test
the remaining skip count first, and only reload it for sampled
policies when a clock read is due. Strict keeps its zero counter.
No input length or rule shape selects a different policy.

The general VM calls a separate deadline helper so a skipped sample
does not need the clock's stack frame. The tight byte sum keeps the
same clock comparison inline. Both paths share the deadline arithmetic
and stop on a failed read. The deadline fixture compares the complete
event and charged Fuel for a failed second VM read with expiry at
the corresponding original PC under each policy.

### Single-worker benchmark

The single-worker comparison adds fixed 9-byte packets, a mix of
5-, 9- and 13-byte packets and standalone register-bound sums at every
length from 3 through 16 bytes. The short sums use the same prepared
rule as the large register-bound sum. Each case checks complete
events and total Fuel outside the timed calls.

Run `python3 -B tools/abi3/bench_serial.py OLD NEW --cpu 2 --cycles 20 --baseline-policy 16 --candidate-policy 16`
with trusted optimized SDK directories. Repeat with both intervals
set to 64 and then 256. Run each command again with `--reverse-load`
in a separate process to load the candidate first. A always denotes
the baseline and B the candidate, regardless of library load order.

For each ABBA and BAAB cycle the harness times two batches per SDK.
After two warmups, `ns_per_row` reports the median per-row time for
each side. The throughput ratio is the median of paired A/B times,
which can differ from the ratio of the two medians. A loss over 1%
in both orders sets `warning`. The existing failure threshold remains
a loss over 2% in both orders.

### Ubuntu results for 1.49.0

Built with Fairy C 1.29.2 and `python3 -B tools/build-abi3.py --optimized`
on Linux AMD64. Packaged library SHA-256
`173cf076647bcffc9da407f70cece9a904b52988483b565e5579455a118a85b5`.

On the Intel Core i5-12450H, the measured compact entry stack delta
fell from 880 to 848 bytes. The general VM poll function shrank from
248 to 67 bytes with a separate 160-byte clock helper. The benchmark
compares 1.48 and 1.49 on CPU 2. Each cell below is the median of
four paired throughput changes (ABBA and BAAB for each library load
order). Regression checks are evaluated separately for each load order.

| Workload | Strict | Balanced | Throughput |
| --- | ---: | ---: | ---: |
| empty | −0.3% | −0.1% | −0.1% |
| truncated | −0.8% | +0.2% | +0.4% |
| magic-0 | −0.8% | +0.3% | −0.2% |
| magic-1 | −0.2% | +0.4% | +0.3% |
| version | −0.2% | +0.7% | −0.1% |
| count | +0.0% | +0.2% | +0.8% |
| 5B | +1.4% | +2.5% | +1.9% |
| 9B | +0.5% | +0.1% | −0.2% |
| 13B | +0.2% | +0.8% | +0.4% |
| fixed-9B | +0.4% | +0.0% | −0.5% |
| mixed | +0.3% | +0.7% | +1.0% |
| one-pair | +0.5% | +0.3% | +0.4% |
| 261B | +0.0% | +0.1% | +4.0% |
| checksum-error | −0.1% | −1.1% | +0.9% |
| sum-length | −0.2% | −1.0% | +0.4% |
| sum-register | −0.2% | −0.8% | +0.9% |
| sum-3B | +0.2% | +1.1% | +0.3% |
| sum-4B | −0.2% | +2.4% | +2.7% |
| sum-5B | +0.4% | +0.9% | +2.7% |
| sum-6B | 0.0% | +0.0% | +0.5% |
| sum-7B | −0.2% | 0.0% | −0.1% |
| sum-8B | −0.4% | +0.8% | +0.6% |
| sum-9B | −0.2% | +0.6% | +0.7% |
| sum-10B | −0.3% | +0.3% | +0.3% |
| sum-11B | +0.3% | −0.2% | +0.0% |
| sum-12B | +0.5% | +0.2% | +2.4% |
| sum-13B | +0.1% | +0.9% | +1.9% |
| sum-14B | 0.0% | +0.1% | +1.0% |
| sum-15B | −0.3% | −0.1% | −0.2% |
| sum-16B | −0.3% | −0.3% | −0.3% |
| ordered | −2.0% | +1.6% | +5.3% |
| weighted | −0.2% | +2.9% | +6.7% |
| bad-id-0 | −0.2% | −0.7% | −0.2% |
| bad-id-31 | −0.2% | −0.2% | +3.3% |
| bad-id-63 | −0.1% | 0.0% | +3.5% |
| arithmetic | −0.3% | 0.0% | +0.9% |
| constant | +0.1% | −0.5% | −0.2% |

The 37-case runs did not cross the 2% failure threshold in both
orders, but Strict ordered IDs and Balanced checksum errors triggered
the 1% warning in both library load orders. Strict magic-0 warned
with reversed loading only. A focused 50-cycle follow-up on CPUs 2
and 3 confirmed a **2.03–2.25% loss on Strict ordered IDs** relative
to 1.48. This exceeds the performance target. Inlining the record
poll increased that loss and slowed several standalone sums, so the
general poll remains in use there. The Balanced checksum loss was
0.75–0.86% in the same follow-up.

Throughput gained 2.79–3.44% on 5-byte packets, 3.25–5.15% on
4-byte sums and 3.89–4.80% on 261-byte packets in that follow-up.
With 1.47 as baseline, the 5-byte and 4-byte cases gained 1.18–1.50%
and 0.21–2.64% respectively. The 9-byte gain over 1.48 was not
consistent. Other processes were active, so small differences and
absolute times are host-specific.

The nine dispatch probe cases retained identical poll counts, clock
reads and dispatch counts. Cross-version checks covered 96,024 byte
events and 504 scalar cases. The optimized Linux SDK passed relocated
package checks, native deadline and compact tests, and Rust tests.
Windows and the full repository suite were not run.

## Empty record calls in 1.50

The compact byte planner recognizes calls to a counted record helper
whose entry initializes slots from literals, whose counter starts at
zero and whose loop bound comes directly from a scalar parameter.
The exit must load an initialized slot, close the view and return it.
The setup, comparison, result load and view close must fit in 16
original instructions. The setup descriptor records the bound slot,
the result literal and the exit PC.
No additional plan array or per-row allocation is needed.

For a zero bound with sufficient Fuel the record handler writes the
literal directly to the return register. It skips the initializer
stores and loop test, charging the original instruction costs. A stop
charges only the completed prefix. The normal call, depth check and
return path are unchanged.
Nonzero bounds, partial budgets and other helper shapes keep their usual path.
No packet size, checksum or initial accumulator value is assumed.

The new zero-call benchmark uses a seed of seven and adds three in
the caller. Mixed-call alternates empty and single-record inputs.
The native deadline test varies call alignment over 16 positions and
compares the interrupted event with the reference VM.

### Ubuntu results for 1.50.0

Linux AMD64, Fairy C 1.29.2, optimized SDK built with
`python3 -B tools/build-abi3.py --optimized`. Library SHA-256
`55753a82c4ed65a63e2c8e1553c1b2d2a52afaefa97621dd613e1374f2fb9cf0`.
On the Intel Core i5-12450H, use the [1.49 protocol](#single-worker-benchmark)
with 1.49 and 1.50 SDKs. Each cell is the median of four throughput
changes across ABBA and BAAB with both library load orders, CPU 2,
20 cycles per order. These are the repeat results for all 39 cases.

| Workload | Strict | Balanced | Throughput |
| --- | ---: | ---: | ---: |
| empty | +0.3% | −0.4% | −0.5% |
| truncated | +0.1% | −0.1% | +0.4% |
| magic-0 | 0.0% | −0.1% | +0.1% |
| magic-1 | −0.2% | +0.3% | +0.4% |
| version | 0.0% | +0.2% | +0.2% |
| count | −0.2% | −0.1% | −0.2% |
| 5B | +0.8% | +1.1% | +1.3% |
| 9B | −0.4% | +0.7% | −0.5% |
| 13B | +0.3% | +0.9% | +1.3% |
| fixed-9B | −0.3% | +0.8% | −0.2% |
| mixed | +0.4% | +1.8% | +1.6% |
| zero-call | +3.2% | +6.7% | +6.6% |
| mixed-call | +1.0% | +2.7% | +3.2% |
| one-pair | +2.0% | +2.3% | +1.9% |
| 261B | +0.2% | −0.3% | +0.2% |
| checksum-error | +0.2% | −0.3% | −1.0% |
| sum-length | 0.0% | +0.2% | −0.4% |
| sum-register | +0.0% | −0.2% | −0.7% |
| sum-3B | −0.3% | −1.4% | −0.7% |
| sum-4B | 0.0% | −0.3% | −1.2% |
| sum-5B | +0.0% | −0.8% | −0.9% |
| sum-6B | −0.3% | −0.6% | −1.4% |
| sum-7B | +0.2% | −1.1% | −1.3% |
| sum-8B | +0.5% | +0.1% | −0.7% |
| sum-9B | −0.2% | +0.2% | −0.8% |
| sum-10B | +0.1% | +0.1% | −1.0% |
| sum-11B | −0.1% | +0.1% | −0.2% |
| sum-12B | +0.0% | 0.0% | −1.0% |
| sum-13B | +0.1% | −0.4% | −1.1% |
| sum-14B | +0.2% | −0.1% | −0.5% |
| sum-15B | −0.1% | −0.3% | −0.7% |
| sum-16B | 0.0% | −0.2% | −0.6% |
| ordered | +0.4% | −0.1% | +0.3% |
| weighted | +0.0% | +0.7% | +2.4% |
| bad-id-0 | +0.1% | −0.1% | +0.4% |
| bad-id-31 | +0.1% | −0.5% | −0.3% |
| bad-id-63 | +0.1% | −0.4% | +0.4% |
| arithmetic | +0.1% | +0.0% | +0.1% |
| constant | +0.2% | +0.2% | −0.1% |

The first run flagged mixed packets in Balanced with reversed library
loading. Other builds were active. The full repeat had no 2% failures.
A separate 50-cycle check on CPUs 2 and 3 measured a 1.07–2.24% gain
on that case. Balanced 3-byte sums and Throughput 6-byte sums triggered
the 1% warning under both load orders in the repeat. Strict ordered
records gained 0.35–0.43% over 1.49 in the focused check but remained
1.83–1.89% below 1.48.

The 5-byte packet and isolated empty call missed their 8–15% and
15–30% targets. Skipping the entire call was faster on empty helpers
but slowed nonempty packets and byte sums. The selected implementation
keeps the general dispatcher unchanged. The 5-byte packet retains
checksum and call costs. It executes no record initializer stores and
uses 31 ordinary dispatches instead of 33. All nine probe cases retained
identical VM clock reads and revocation checks. Library text grew by
1,728 bytes and the compact entry stack delta remained 848 bytes.

Checks included 113,008 cross-version event comparisons, partial Fuel
and interruption tests, 100,000 ordered rows, Rust tests and relocated
SDK checks. Windows and the full repository suite were not run.

## Byte sum entry in 1.51

The compact byte VM now enters a recognized byte sum at the first
loop test. Previously the first byte went through the ordinary VM
before the backedge could start the reduction. The planner reuses
the record loop's setup split and literal initialization. It marks
the sum header in the existing block descriptor, preserving every
original instruction as a possible restart point.

The handler accepts a register, input length or literal bound. It
checks the funded range and the worst-case i32 sum before reading.
A partial budget can cover a prefix of whole iterations. The VM
resumes at the original test for the rest. Unproven ranges and sums
use ordinary checked execution so an earlier overflow still takes
precedence over a later invalid read. A funded final comparison
charges its original debit and transfers directly to the loop exit.
The native deadline fixture checks all four poll positions inside
the final input-length test against the reference VM.

The diagnostic probe reports shared setup activity as `loop_setups`
and `loop_initializers` in place of `record_setups` and
`record_initializers`. It also counts `byte_sum_entries` and
`byte_sum_exits`. The SDK ABI and execution policies are unchanged.

### Ubuntu results for 1.51.0

Linux AMD64, Fairy C 1.29.2, optimized SDK built with
`python3 -B tools/build-abi3.py --optimized`. Library SHA-256
`4696a2e40ccd773c4abdd8fe504f01d0ca2863e4cc8fc5c5fd6df7fc3d46a7d0`.
The [single-worker protocol](#single-worker-benchmark) compares 1.51
with 1.50 on CPU 2 of an Intel Core i5-12450H. Each percentage is the
median of four throughput changes from ABBA and BAAB measurements in
both library load orders, with 20 cycles per order.

| Workload | Strict | Balanced | Throughput |
| --- | ---: | ---: | ---: |
| empty | +0.6% | +0.6% | +0.2% |
| truncated | +0.9% | +0.2% | +0.5% |
| magic-0 | +0.8% | +0.3% | +0.2% |
| magic-1 | −0.4% | −0.2% | −0.6% |
| version | −0.2% | +0.1% | +0.3% |
| count | +0.3% | −0.1% | −0.2% |
| 5B | +11.8% | +21.0% | +25.0% |
| 9B | +5.7% | +11.9% | +18.1% |
| 13B | +6.6% | +10.2% | +15.2% |
| fixed-9B | +5.4% | +12.7% | +18.6% |
| mixed | +8.7% | +11.9% | +19.8% |
| zero-call | 0.0% | −0.7% | −0.6% |
| mixed-call | −1.6% | −1.4% | −0.6% |
| one-pair | −0.9% | −1.8% | −2.0% |
| 261B | +0.2% | −0.1% | −1.0% |
| checksum-error | +0.3% | −0.4% | −0.1% |
| sum-length | +0.3% | +0.3% | −0.8% |
| sum-register | +0.9% | −0.6% | −2.4% |
| sum-3B | +17.3% | +34.3% | +28.4% |
| sum-4B | +19.0% | +33.0% | +32.0% |
| sum-5B | +14.1% | +28.0% | +28.0% |
| sum-6B | +15.3% | +29.2% | +27.6% |
| sum-7B | +14.0% | +28.6% | +27.2% |
| sum-8B | +12.6% | +27.1% | +26.3% |
| sum-9B | +13.2% | +23.3% | +25.6% |
| sum-10B | +12.8% | +23.1% | +24.5% |
| sum-11B | +10.2% | +22.5% | +23.1% |
| sum-12B | +10.1% | +26.7% | +26.1% |
| sum-13B | +11.2% | +20.2% | +23.5% |
| sum-14B | +8.9% | +22.7% | +23.3% |
| sum-15B | +9.8% | +19.1% | +22.1% |
| sum-16B | +8.6% | +18.8% | +21.3% |
| ordered | −0.1% | +0.2% | +0.2% |
| weighted | +0.5% | −0.2% | +4.3% |
| bad-id-0 | +0.1% | −1.5% | +0.8% |
| bad-id-31 | −0.3% | −0.7% | −1.4% |
| bad-id-63 | +0.7% | −0.4% | −1.6% |
| arithmetic | −0.3% | −0.3% | −1.7% |
| constant | −0.3% | +0.3% | +0.4% |

The isolated 4–8 byte sums and the 5- and 9-byte packets reached
their Strict throughput targets. The 261-byte packet missed the
1–4% target. Shared host load varied during measurement. Use the
paired changes as local observations, especially for small differences.

The separate probe saw ordinary dispatches drop from 31 to 14 for
5 bytes, 32 to 16 for 9 bytes and 33 to 16 for 261 bytes. The large
packet still runs 227 polls in the byte sum alone. All nine cases
preserved VM clock reads and revocation checks. Library text grew by
1,728 bytes. The compact entry stack delta went from 848 to 832 bytes.

In one load order the 2% regression threshold was crossed for Balanced
bad-id-0 and Throughput one-pair, sum-register and arithmetic. The
opposite order did not flag these cases in the 20-cycle run.
A focused 50-cycle repeat on CPU 2 gave medians of −1.25%, −1.40%,
−1.71% and −0.44%, respectively. Throughput sum-register still lost
2.86–3.50% in one load order and 0.18–0.57% in the other. Strict
4- and 8-byte sums gained 18.6% and 12.5%, 5- and 9-byte packets
gained 10.9% and 6.6%, and the 261-byte packet changed by −0.02%.

Checks included 113,008 cross-version event comparisons, native Fuel
and deadline tests, 100,000 ordered rows, Rust tests and relocated SDK
checks. Windows and the full repository suite were not run.

## Checksum returns in 1.52

The compact byte planner resolves the scalar argument slot of a call
with one input view and one scalar. It also recognizes two caller
continuations. A helper can forward its result through a view close
and return, or feed a single-use Boolean result to a negation and
conditional jump. Both continuations require two funded instructions
in the current poll window. A split resumes at the original caller PC.

A narrower plan handles the entire validation call. It requires a
literal i32 seed, a zero-based byte sum over the immutable scalar bound,
a positive literal modulus, equality with the widened input byte at
that same bound, and the Boolean continuation above. The planner
checks the operand chain and exact function extent. It accepts other
seeds and moduli, including the test rule with seed 7 and modulus 17.

The VM charges the call and checks depth before entering this path.
It proves the byte interval, worst-case sum and remaining Fuel before
skipping the frame transfers. A failed proof enters the normal callee
without charging the call again. The five setup PCs, fourteen PCs per
byte, final comparison, return and caller branch all retain their
original poll boundaries and partial debits. Standalone byte sums
keep the 1.51 loop. No public ABI, policy or packet format changed.

### Ubuntu results for 1.52.0

Linux AMD64, Fairy C 1.29.2, optimized SDK built with
`python3 -B tools/build-abi3.py --optimized`. Library SHA-256
`3a264718cbe6855677fe819a0cfcc89a6e4fdac77fbe78090b952d5ebe2617e5`.
The [single-worker protocol](#single-worker-benchmark) compares 1.52
with 1.51 on CPU 2 of an Intel Core i5-12450H. Each cell reports the
median of four throughput changes from ABBA and BAAB across both
library load orders, with 20 cycles per order. The new
`checksum-error-9B` fixture flips one checksum bit and requires −3
for every row. The existing `checksum-error` case uses 261 bytes.

| Workload | Strict | Balanced | Throughput |
| --- | ---: | ---: | ---: |
| empty | −0.6% | −0.7% | 0.0% |
| truncated | +0.2% | −1.3% | −1.5% |
| magic-0 | −0.5% | −1.4% | −1.2% |
| magic-1 | −0.1% | −1.2% | −0.8% |
| version | −0.6% | −1.9% | −0.6% |
| count | +0.5% | −0.7% | −0.1% |
| 5B | +10.9% | +17.1% | +24.6% |
| 9B | +7.9% | +17.1% | +25.4% |
| 13B | +6.1% | +14.3% | +21.8% |
| checksum-error-9B | +8.4% | +17.2% | +26.1% |
| fixed-9B | +7.9% | +17.2% | +26.0% |
| mixed | +8.6% | +19.1% | +25.2% |
| zero-call | −0.6% | −0.7% | −0.5% |
| mixed-call | −0.6% | −1.3% | −2.0% |
| one-pair | 0.0% | −0.2% | −0.3% |
| 261B | +0.1% | +4.1% | +7.6% |
| checksum-error | +0.1% | +6.8% | +12.3% |
| sum-length | +0.1% | 0.0% | +0.1% |
| sum-register | 0.0% | −0.1% | +0.4% |
| sum-3B | +0.0% | −0.7% | −1.1% |
| sum-4B | +0.0% | −0.3% | −0.7% |
| sum-5B | −0.3% | −0.3% | −0.3% |
| sum-6B | −0.2% | −0.4% | 0.0% |
| sum-7B | −0.1% | 0.0% | −0.5% |
| sum-8B | −0.3% | −0.1% | −0.3% |
| sum-9B | 0.0% | −0.3% | −1.1% |
| sum-10B | −0.1% | −0.1% | −0.2% |
| sum-11B | −0.2% | +0.1% | −0.4% |
| sum-12B | +0.1% | −0.3% | −0.3% |
| sum-13B | −0.1% | −0.4% | −0.7% |
| sum-14B | +0.1% | +0.0% | +0.0% |
| sum-15B | +0.1% | +0.2% | −0.1% |
| sum-16B | +0.0% | +0.0% | −0.6% |
| ordered | −0.1% | +0.2% | +0.4% |
| weighted | −0.1% | +0.4% | +0.8% |
| bad-id-0 | +0.1% | +6.9% | +13.0% |
| bad-id-31 | +0.1% | +5.4% | +10.8% |
| bad-id-63 | +0.2% | +4.3% | +8.5% |
| arithmetic | −1.7% | −0.8% | 0.0% |
| constant | −0.2% | −0.1% | +0.0% |

No case crossed the benchmark's 2% regression threshold in both
timing sequences of a single run. The 1% warnings repeated in both
load orders for Strict arithmetic, Balanced version rejection and
Throughput mixed-call. Strict reached the 5-byte target. Its 9-byte
gain fell just below 8%, short checksum rejection fell below 10% and
261-byte throughput was nearly unchanged. The same VM polling schedule
still dominates longer Strict scans.

The separate probe recorded 5 ordinary dispatches instead of 14 for
a valid 5-byte packet, 7 instead of 16 for valid 9- and 261-byte packets
and 4 instead of 11 for a 9-byte checksum rejection. VM clock reads
and revocation checks matched 1.51 across nine probe cases and three
policies. Library text grew by 5,568 bytes and the compact entry stack
delta rose from 832 to 864 bytes.

A focused 50-cycle repeat in both load orders measured Strict gains
of 12.8% for 5 bytes, 8.1% for 9 bytes, 8.5% for 9-byte checksum
rejection and 0.2% for 261 bytes. The same three warning cases
measured −1.77%, −1.64% and −1.96%, respectively.

Checks included 157,808 cross-version event comparisons, including
44,800 checksum cases with alternate bounds, moduli, truncation and
partial Fuel. The native tests compare interrupted events across 16
call alignments with the reference VM. Other checks included 100,000
ordered rows, Rust tests and relocated SDK checks. Windows and the
full repository suite were not run.

## Serial byte entry in 1.53

The single-worker compact lane binds the pinned program and approval
generation together with the execution plan, register bank and clock
policy for the request. Each row gets its own deadline, input slice,
Fuel and clock sampling counter. Polls still read the atomic revocation
watermark. The exit clock check updates the staged event in place.
Publication still checks revocation and the batch deadline under the
registry lock before copying any event to the host.

The Fairy C planner resolves literal results and their exact debits
for a constant return or a single length or byte test with two constant
exits. It can also prove a forwarded helper's short-input return after
upper and lower length checks. This path includes both returns and must
fit the initial 16-instruction poll window. No packet length or result
code is fixed in the planner.

Serial entry checks the required budget and index before the first
poll. A failed proof leaves all charging, polling and fault handling
to the original VM. A successful proof still performs the entry poll
before any input byte read. A stop at that poll pays only the original
input and entry costs. Single evaluation, reference execution and
multi-worker batches retain their original execution paths.

### Ubuntu results for 1.53.0

Linux AMD64, Fairy C 1.29.2, optimized SDK built with
`python3 -B tools/build-abi3.py --optimized`. Library SHA-256
`0bfeaaa26748aa6250f52e30db5076e040e52499e3aa0e4986c239f72820fe4b`.
The [single-worker protocol](#single-worker-benchmark) compares 1.53
with 1.52 on CPU 2 of an Intel Core i5-12450H. Each cell is the median
of four throughput changes from ABBA and BAAB in both library load
orders, with 20 cycles per order. The length-leaf and byte-leaf cases
alternate both outcomes and check the expected signed result per row.

| Workload | Strict | Balanced | Throughput |
| --- | ---: | ---: | ---: |
| empty | +29.5% | +29.0% | +29.5% |
| truncated | −0.6% | +0.0% | −0.1% |
| magic-0 | +0.5% | −0.2% | +0.2% |
| magic-1 | +0.2% | +0.4% | +0.9% |
| version | −0.4% | +0.2% | +0.3% |
| count | −0.4% | +0.5% | +0.4% |
| 5B | −0.2% | −0.2% | +0.4% |
| 9B | −0.3% | −0.6% | +0.2% |
| 13B | −0.2% | −0.6% | −0.1% |
| checksum-error-9B | −0.1% | +0.4% | +0.7% |
| fixed-9B | −0.3% | −0.9% | +0.2% |
| mixed | −0.4% | −0.8% | +0.3% |
| zero-call | −0.2% | −0.2% | +0.3% |
| mixed-call | −0.3% | +1.0% | +1.1% |
| one-pair | −0.9% | −0.6% | +0.2% |
| 261B | +0.0% | +0.1% | −0.7% |
| checksum-error | +0.2% | −0.2% | −1.0% |
| sum-length | +0.0% | −0.2% | −0.8% |
| sum-register | 0.0% | +0.0% | −0.7% |
| sum-3B | −0.3% | −0.1% | +0.9% |
| sum-4B | +0.0% | −0.2% | +0.7% |
| sum-5B | −0.3% | +0.1% | +0.4% |
| sum-6B | −0.1% | −0.2% | +0.2% |
| sum-7B | −0.4% | −0.3% | +0.2% |
| sum-8B | −0.1% | +0.0% | +0.1% |
| sum-9B | −0.4% | −0.2% | +0.2% |
| sum-10B | −0.2% | −0.2% | −0.1% |
| sum-11B | −0.1% | −0.3% | +0.5% |
| sum-12B | 0.0% | −0.2% | −0.1% |
| sum-13B | −0.2% | +0.1% | +0.2% |
| sum-14B | +0.0% | −0.1% | +0.2% |
| sum-15B | 0.0% | 0.0% | +0.2% |
| sum-16B | −0.1% | −0.1% | +0.6% |
| ordered | +0.1% | −0.1% | −0.6% |
| weighted | 0.0% | −0.1% | +0.3% |
| bad-id-0 | +0.0% | +0.3% | −0.5% |
| bad-id-31 | −0.1% | 0.0% | −0.6% |
| bad-id-63 | +0.1% | −0.2% | −0.3% |
| arithmetic | +0.3% | −0.3% | −0.4% |
| constant | +5.3% | +5.6% | +5.6% |
| length-leaf | +18.9% | +19.0% | +19.0% |
| byte-leaf | +21.5% | +21.6% | +21.7% |

The empty-input and constant cases reached their targets. The truncated
packet passes the initial length guards and still needs the header
and count checks. Valid packets also retain the checksum and record
work. Truncated and valid packets missed their targets across the
three policies. No case crossed the 2% regression threshold. The 1%
warning appeared in just one load order for Balanced sum-7B and
Throughput sum-length.

An earlier version added a general dispatch wrapper and increased the
compact entry stack delta from 864 to 1,072 bytes. It slowed short sums
and was discarded. The final build restored the 864-byte delta.
Library text grew by 3,008 bytes. The heap probe reported 448 additional
retained bytes and the same 513,224-byte peak. The diagnostic probe
now counts direct serial returns as `serial_leaves` in place of
`constant_leaves`. The empty and constant cases each used one direct
return. VM clock reads and revocation checks matched 1.52 in all nine
probe cases under all three policies.

Checks covered 175,792 cross-version events. The 17,984 guarded-return
cases were also repeated as three-row batches spanning two windows and
compared with single evaluation. Additional checks included native
deadline, revocation and register tests, 100,000 ordered rows, Rust
tests and relocated SDK checks. Windows and the full repository suite
were not run.

## Prepared header checks in 1.54

The compact planner recognizes a forwarded helper with upper and lower
length checks, three short-circuited byte mismatches, a byte count
limit and a length comparison of the form `base + stride * count`.
Both failure arms must return literals. The planner checks the original
branch targets, shared Boolean slots, count and length operands. It
derives the offsets and constants from the rule. Every byte offset must
be below the proven minimum length. A different guard shape or an
unproven range keeps the existing VM path.

The two wrapper instructions leave 14 PCs in the first poll interval.
The length tests and first byte comparison consume those 14 PCs.
On a matching prefix, the next two comparisons and count index reach
the second boundary. The count byte is read after that poll. Each
mismatch resumes at its own literal return with the original remaining
poll credit. Excess counts skip the length calculation. A successful
check restores length, count and join slots before continuing at the
original success PC. An underfunded header falls back before consuming
any part of the combined guard. The 1.53 short-input return still
handles the empty packet.

### Ubuntu results for 1.54.0

Linux AMD64, Fairy C 1.29.2, optimized SDK built with
`python3 -B tools/build-abi3.py --optimized`. Library SHA-256
`6f46160358026f9c6a232cc518ca37087fafd0cc9a6e8ea24d957faee76b2882`.
The [single-worker protocol](#single-worker-benchmark) compares 1.54
with 1.53 on CPU 2 of an Intel Core i5-12450H. Each cell is the median
of four throughput changes from ABBA and BAAB with both library load
orders and 20 cycles per order. The truncated case removes the final
byte of a nine-byte packet. The five-byte valid case declares zero
records.

| Workload | Strict | Balanced | Throughput |
| --- | ---: | ---: | ---: |
| empty | +0.1% | +0.3% | +0.3% |
| truncated | +31.7% | +43.4% | +43.7% |
| magic-0 | +26.5% | +30.1% | +31.5% |
| magic-1 | +27.6% | +31.4% | +31.3% |
| version | +23.6% | +31.3% | +31.4% |
| count | +36.8% | +44.1% | +44.8% |
| 5B | +16.8% | +18.3% | +20.0% |
| 9B | +10.3% | +13.6% | +11.8% |
| 13B | +8.5% | +10.2% | +10.0% |
| checksum-error-9B | +15.0% | +19.2% | +21.3% |
| fixed-9B | +10.0% | +13.5% | +12.0% |
| mixed | +10.7% | +13.6% | +12.6% |
| zero-call | +0.2% | +0.6% | +0.3% |
| mixed-call | +0.5% | −0.5% | +0.2% |
| one-pair | +1.8% | +0.7% | +0.4% |
| 261B | +1.4% | −1.3% | −0.5% |
| checksum-error | +2.3% | −2.2% | +2.4% |
| sum-length | −0.6% | +0.2% | +0.9% |
| sum-register | −0.3% | +0.0% | −0.7% |
| sum-3B | 0.0% | +0.3% | +0.4% |
| sum-4B | +0.0% | −0.4% | +0.7% |
| sum-5B | +0.0% | 0.0% | +0.0% |
| sum-6B | +0.1% | +0.2% | +0.3% |
| sum-7B | +0.2% | +0.0% | +0.3% |
| sum-8B | 0.0% | −0.6% | +0.2% |
| sum-9B | 0.0% | +0.3% | +0.1% |
| sum-10B | 0.0% | +0.4% | +0.1% |
| sum-11B | −0.4% | +0.0% | +0.7% |
| sum-12B | 0.0% | +0.0% | +0.8% |
| sum-13B | +0.0% | 0.0% | +0.2% |
| sum-14B | −0.1% | −0.1% | +0.3% |
| sum-15B | 0.0% | −0.3% | +0.1% |
| sum-16B | +0.0% | 0.0% | +0.1% |
| ordered | −0.2% | +0.0% | −0.5% |
| weighted | −0.1% | −0.5% | −2.2% |
| bad-id-0 | +2.5% | −2.2% | −0.3% |
| bad-id-31 | +1.8% | −1.3% | −0.8% |
| bad-id-63 | +1.3% | −1.5% | +0.1% |
| arithmetic | +0.1% | 0.0% | +0.1% |
| constant | +0.2% | +0.6% | +0.2% |
| length-leaf | −0.2% | −0.1% | −0.1% |
| byte-leaf | −0.2% | −0.1% | −0.1% |

The packet probe recorded one prepared header and zero ordinary guard
attempts in place of seven attempts for the truncated and valid cases.
The empty case kept its existing direct return. All nine probe cases
retained the same VM clock reads and revocation checks across all three
policies. Library text grew by 5,504 bytes. The compact entry stack
delta increased from 864 to 960 bytes and the heap probe reported
896 more retained bytes with the same 513,224-byte peak.

An earlier build lost 10.4% on Throughput 261-byte checksum rejection.
Separating the header handler alone did not recover that loss. The final
checksum loop consumes the available poll credit first, then adds a
second byte only when the original 14-PC iteration fits. It keeps the
same interruption prefixes. The table uses a sequential rerun after
two benchmark processes initially overlapped on the same CPU.

The 50-cycle focused repeat measured Strict gains of 31.8% for
truncation, 16.7% for 5 bytes and 10.2% for 9 bytes. Large-packet gains
were mixed. Balanced checksum rejection and first-record ID failure
crossed the 2% regression threshold in the reverse load order, with
repeat medians across both orders of −2.09% and −2.12%. Throughput
weighted records also lost 2.88% in the focused repeat.

Checks included 175,792 cross-version events and 115,152 additional
header scenarios across 24 rule variants, including near matches,
multiple invalid fields and partial budgets. The native fixtures
compared expiry at the header and checksum polls with reference events.
The 100,000-row ordered check, Rust tests and relocated SDK checks
passed. Windows and the full repository suite were not run.

## Linked byte calls in 1.55

The compact planner links the successful header path to a checksum
over length minus one, a literal rejection and a forwarded record
call using the validated count. The header pays the two argument PCs
and resumes at the checksum call with a poll due. The checksum and
its rejection still run before any record is consumed.

The record target must have a nine-PC view and literal setup, a
counted ordered loop with a quantity and little-endian 16-bit price,
and a forwarded accumulator return. The existing zero-count path
returns the seed. For count one the VM checks the input range, ID,
quantity, arithmetic and Fuel before committing the result. It keeps
the original poll positions and partial charges. A missed guard
resumes ordinary record processing. Longer runs keep the existing
record loop. No public ABI or clock policy changed.

### Ubuntu results for 1.55.0

Linux AMD64, Fairy C 1.29.2, optimized SDK built with
`python3 -B tools/build-abi3.py --optimized`. Library SHA-256
`77bd9bbb4ebad1b37e3a2a38c8d8295f44f5140b91ed7d18272be7cad920c2c0`.
The [single-worker protocol](#single-worker-benchmark) compares 1.55
with 1.54 on CPU 2 of an Intel Core i5-12450H. Each cell shows the
median throughput change across ABBA and BAAB in both library load
orders, 20 cycles per order. Positive values mean faster execution.

| Workload | Strict | Balanced | Throughput |
| --- | ---: | ---: | ---: |
| empty | −0.1% | +0.1% | −0.3% |
| truncated | −0.1% | +0.3% | −0.2% |
| magic-0 | −0.2% | −0.3% | −0.7% |
| magic-1 | +0.4% | −1.4% | −0.3% |
| version | −0.4% | 0.0% | +0.8% |
| count | 0.0% | −1.2% | +0.4% |
| 5B | +1.0% | +4.4% | +6.8% |
| 9B | +7.8% | +18.8% | +27.9% |
| 13B | +0.9% | +4.4% | +7.4% |
| checksum-error-9B | +1.6% | +5.7% | +9.4% |
| fixed-9B | +7.7% | +19.1% | +28.2% |
| mixed | +3.8% | +8.3% | +12.9% |
| zero-call | −0.6% | −1.2% | −0.9% |
| mixed-call | −0.5% | +0.1% | +0.5% |
| one-pair | −0.8% | −0.7% | −0.6% |
| 261B | 0.0% | +0.1% | +0.7% |
| checksum-error | +0.1% | +0.7% | +1.9% |
| sum-length | −0.1% | +1.5% | +3.4% |
| sum-register | +0.2% | +1.3% | +3.4% |
| sum-3B | −0.3% | −0.8% | −0.3% |
| sum-4B | −0.7% | −0.4% | −0.6% |
| sum-5B | −0.6% | −0.3% | −0.7% |
| sum-6B | −0.6% | −0.1% | −0.1% |
| sum-7B | −0.6% | −0.2% | −0.5% |
| sum-8B | −0.6% | −0.2% | +0.1% |
| sum-9B | −0.6% | −0.4% | −0.2% |
| sum-10B | −0.6% | +0.2% | −0.4% |
| sum-11B | −0.5% | −0.2% | −0.7% |
| sum-12B | −0.3% | +0.0% | 0.0% |
| sum-13B | +0.0% | +0.2% | +0.7% |
| sum-14B | −0.4% | 0.0% | +0.1% |
| sum-15B | −0.3% | +0.2% | +0.4% |
| sum-16B | −0.4% | +0.1% | +1.3% |
| ordered | +0.3% | +0.1% | −1.1% |
| weighted | +0.1% | −0.5% | +0.4% |
| bad-id-0 | +0.1% | +0.8% | +3.3% |
| bad-id-31 | +0.0% | −0.2% | +1.5% |
| bad-id-63 | −0.1% | −0.1% | +0.9% |
| arithmetic | 0.0% | +0.3% | +0.2% |
| constant | −0.3% | −0.4% | −0.2% |
| length-leaf | +0.3% | −0.7% | 0.0% |
| byte-leaf | +0.2% | +0.7% | +0.2% |

The instrumented build counted 3 ordinary dispatches instead of 7
for a valid nine-byte packet, 3 instead of 5 for five bytes and 5
instead of 7 for 13 and 261 bytes. Checksum rejection fell from 4
to 2. The probe reported identical VM poll counts. Library text grew
by 4,288 bytes. The heap probe reported 640 more retained bytes and
an unchanged peak of 513,224 bytes. The compact entry stack delta
remained 960 bytes.

None of the six comparisons crossed the 2% regression threshold.
A 50-cycle focused repeat in Throughput mode measured gains of 7.0%,
27.9%, 7.2% and 12.6% for 5, 9, 13 bytes and mixed rows respectively.
Five bytes missed the 10% target. The zero-record path already skipped
the loop in 1.54. Truncation exits before the link and changed by
−0.3%. The four-byte sum changed by −0.4% and 261 bytes by +1.1%.

Validation included 175,792 cross-version events, 115,152 header
scenarios and 43,488 linked scenarios across 12 linked rule variants.
Native checks covered partial Fuel, interrupted calls, revocation and
100,000 ordered rows. The relocated SDK checks and Rust tests passed.
Windows and the full repository suite were not run.

## Checksum cycles in 1.56

The first recognized checksum helper caches its seed, modulus,
overflow bound and setup, loop and exit costs. Other helpers use
the same decoder at entry. An eight-byte cycle covers 112 original
PCs. Seven consecutive row polls preserve the atomic generation
reads and policy clock schedule. Only immutable reads and proven
non-trapping additions move past the probes. The first stopped
poll determines the completed iterations and charged PC prefix.
A short tail uses the individual polls.

The compact test compares 7 through 33 bytes against the reference,
including a bad checksum and a one-unit Fuel shortfall. Deadline
tests cross the seven-poll cycles at each policy. The ABI 3 suite,
Rust tests and relocated SDK checks passed on Ubuntu.

When all seven polls fall before the next clock read, the shim
commits the skip count once. An earlier loop that updated it on
every poll lost 4.7% on 261 bytes in a focused Throughput repeat.
The final six comparisons did not flag regressions. The five-byte
Throughput case still lost 1.7%. Standalone sums use their old loop.

Linux AMD64, Fairy C 1.29.2, optimized SDK. Library SHA-256
`27cdcd8edfb7e61e91a68d3b48622984e72e6adaf64b35bea096690d6e306686`.
The [single-worker protocol](#single-worker-benchmark) compares 1.56
against 1.55 on CPU 2. Each cell shows the median throughput
change across ABBA and BAAB in both library load orders, 20 cycles per
order. The compact entry stack delta was 1056 bytes. Results are
local measurements on a shared machine. Positive values mean faster.

| Workload | Strict | Balanced | Throughput |
| --- | ---: | ---: | ---: |
| empty | −0.2% | 0.0% | −0.1% |
| truncated | +0.2% | −0.2% | −0.3% |
| magic-0 | +0.4% | +0.6% | +0.4% |
| magic-1 | +0.8% | +0.5% | +0.9% |
| version | +0.3% | +0.6% | +0.6% |
| count | +0.3% | +0.3% | +0.0% |
| 5B | +3.0% | +6.4% | −1.7% |
| 9B | +2.2% | +5.4% | +8.5% |
| 13B | +1.2% | +5.1% | +4.7% |
| checksum-error-9B | +2.9% | +8.4% | +8.9% |
| fixed-9B | +2.0% | +5.7% | +8.4% |
| mixed | +1.5% | +5.4% | +4.6% |
| zero-call | +0.1% | −0.5% | +0.4% |
| mixed-call | −0.1% | +0.3% | −0.3% |
| one-pair | +0.1% | 0.0% | +0.4% |
| 261B | +0.7% | +6.7% | +8.8% |
| checksum-error | +1.3% | +13.3% | +19.6% |
| sum-length | +0.1% | 0.0% | +0.3% |
| sum-register | 0.0% | −0.2% | +0.0% |
| sum-3B | +0.0% | −0.2% | +0.8% |
| sum-4B | +0.3% | +0.1% | +0.0% |
| sum-5B | −0.2% | +0.3% | +0.0% |
| sum-6B | +0.0% | −0.1% | +0.1% |
| sum-7B | +0.2% | +0.5% | +1.0% |
| sum-8B | −0.1% | −0.4% | −0.3% |
| sum-9B | +0.1% | −0.1% | −0.1% |
| sum-10B | +0.1% | −0.1% | +0.2% |
| sum-11B | +0.0% | 0.0% | +0.0% |
| sum-12B | +0.1% | +0.1% | +0.4% |
| sum-13B | −0.1% | −0.6% | −0.2% |
| sum-14B | +0.0% | −0.1% | +0.5% |
| sum-15B | +0.1% | −0.4% | 0.0% |
| sum-16B | 0.0% | +0.1% | −0.1% |
| ordered | −0.1% | 0.0% | +0.2% |
| weighted | −0.2% | +0.2% | −1.2% |
| bad-id-0 | +1.4% | +10.9% | +18.4% |
| bad-id-31 | +1.2% | +9.1% | +14.2% |
| bad-id-63 | +0.8% | +6.2% | +9.4% |
| arithmetic | +0.4% | −0.4% | −0.3% |
| constant | 0.0% | +0.3% | 0.0% |
| length-leaf | +0.0% | +0.2% | −0.1% |
| byte-leaf | +0.1% | +0.1% | +0.0% |

## Prepared record loops in 1.57

One RecordPlan per compact program holds the first matched loop's
slot indices, stride, field displacements, width, ordering predicate,
PC count and debit. Subsequent loops use the same decoder with their
own header PC. The reduction poll path handles repeated checks in
the shared loop. Range, order, quantity and overflow guards still
commit only the successful prefix. The original header handles the
first failed record.

The two-loop fixture runs pair and triple layouts in one program.
It checks the sum, short Fuel, truncated field and out-of-order ID
against the reference. Cross-version checks include 17,760 record
events, 44,800 checksum events and 43,488 linked scenarios.

Using the reduction poll for every record entry also slowed arithmetic
in the first candidate. The final build uses it within records and
recurrences, leaving entry polls alone. Throughput improved for ordered
and weighted records, but both load orders flagged long standalone sums
in Balanced and Throughput and early rejection in Strict. The next
integration comparison must include those cases.

Linux AMD64, Fairy C 1.29.2, optimized SDK. Library SHA-256
`a4b7a5818f4469df9af95fa21b95ea4478ea21409cccdc4b7bc88b5188983e0a`.
The [single-worker protocol](#single-worker-benchmark) compares 1.57
against 1.56 on CPU 2. Each cell shows the median throughput
change across ABBA and BAAB in both library load orders, 20 cycles per
order. The compact entry stack delta was 944 bytes. Results are
local measurements on a shared machine. Positive values mean faster.

| Workload | Strict | Balanced | Throughput |
| --- | ---: | ---: | ---: |
| empty | +0.1% | +0.1% | 0.0% |
| truncated | −0.3% | −0.5% | −0.4% |
| magic-0 | +0.3% | −0.3% | −0.1% |
| magic-1 | +0.0% | −0.5% | −0.5% |
| version | −0.3% | −0.1% | −0.2% |
| count | −0.1% | +0.1% | −0.1% |
| 5B | −1.2% | −1.4% | +1.9% |
| 9B | −1.6% | −1.4% | −1.9% |
| 13B | +0.2% | −0.6% | −1.5% |
| checksum-error-9B | −1.8% | −1.8% | −1.9% |
| fixed-9B | −1.4% | −1.7% | −1.6% |
| mixed | −0.8% | −1.5% | −1.1% |
| zero-call | +0.6% | −0.3% | −0.6% |
| mixed-call | +1.7% | +2.2% | +1.3% |
| one-pair | +2.0% | +1.6% | +1.6% |
| 261B | −0.2% | +5.7% | +6.8% |
| checksum-error | −2.7% | +0.1% | +5.7% |
| sum-length | −0.1% | −3.5% | −4.7% |
| sum-register | +0.0% | −2.9% | −4.2% |
| sum-3B | +0.3% | +0.2% | +0.2% |
| sum-4B | +0.4% | +0.2% | +0.2% |
| sum-5B | +0.2% | +0.5% | −0.7% |
| sum-6B | +0.5% | +0.2% | −0.1% |
| sum-7B | +0.3% | −0.3% | −0.3% |
| sum-8B | +0.1% | −0.6% | −0.6% |
| sum-9B | +0.2% | −0.4% | −0.9% |
| sum-10B | +0.2% | −0.9% | 0.0% |
| sum-11B | +0.1% | −0.6% | −0.7% |
| sum-12B | +0.2% | −0.6% | −1.1% |
| sum-13B | +0.3% | −1.0% | −1.8% |
| sum-14B | +0.0% | −0.6% | −0.8% |
| sum-15B | +0.2% | −0.8% | −1.5% |
| sum-16B | +0.3% | −1.1% | −1.9% |
| ordered | +1.2% | +2.8% | +5.6% |
| weighted | +1.7% | +6.3% | +10.7% |
| bad-id-0 | −2.6% | +0.6% | +6.3% |
| bad-id-31 | −1.1% | +4.4% | +5.6% |
| bad-id-63 | +0.0% | +6.0% | +6.9% |
| arithmetic | +2.6% | +1.5% | −0.6% |
| constant | +0.1% | +0.2% | +0.2% |
| length-leaf | +0.1% | +0.2% | +0.1% |
| byte-leaf | 0.0% | −0.2% | −0.1% |

## Compact row staging in 1.58

The private serial evaluator writes directly into a staged event
slot. The C window still owns TLS restoration, per-row deadlines
and publication under the registry lock. Keeping that boundary avoids
introducing a second owner of cancellation and publication state.
No public API changed. Up to 16 compact single-worker events reuse
512 bytes of local staging. Larger windows keep a single heap buffer.
The admission charge still includes all staged events.

Use `bench_serial.py --row-limit N` to cap each fixture independently
of the publication window. Allocation probes check zero bulk allocations
for an eight-row compact window and one at 17, including the original
single-evaluation allocation checks.

At row limits of 1, 8, 16, 17 and 64 the median Throughput gains
across the 42 cases and both orders were 0.79%, 2.16%, 3.25%,
3.02% and 4.97% (80 cycles). Single-row batches missed the 5%
goal. None of the six standard runs flagged regressions. The
Fairy C whole-window alternative was not benchmarked.

Linux AMD64, Fairy C 1.29.2, optimized SDK. Library SHA-256
`4d4530c0310b451d9ac40de59b68ecfc12007e551827fd48ce621b23ea2ed17a`.
The [single-worker protocol](#single-worker-benchmark) compares 1.58
against 1.57 on CPU 2. Each cell shows the median throughput
change across ABBA and BAAB in both library load orders, 20 cycles per
order. The compact entry stack delta was 944 bytes. Results are
local measurements on a shared machine. Positive values mean faster.

| Workload | Strict | Balanced | Throughput |
| --- | ---: | ---: | ---: |
| empty | +11.4% | +11.8% | +11.2% |
| truncated | +5.3% | +8.8% | +8.3% |
| magic-0 | +7.5% | +9.7% | +8.8% |
| magic-1 | +7.4% | +9.9% | +8.8% |
| version | +6.1% | +9.3% | +8.3% |
| count | +5.9% | +9.1% | +8.1% |
| 5B | +2.9% | +4.8% | +4.9% |
| 9B | +2.0% | +4.3% | +5.4% |
| 13B | +1.3% | +2.9% | +3.2% |
| checksum-error-9B | +2.2% | +5.5% | +6.6% |
| fixed-9B | +1.9% | +4.2% | +5.4% |
| mixed | +1.8% | +3.6% | +4.2% |
| zero-call | +6.5% | +7.2% | +6.7% |
| mixed-call | +4.1% | +6.3% | +5.7% |
| one-pair | +5.1% | +6.8% | +6.7% |
| 261B | +0.1% | +0.2% | +0.7% |
| checksum-error | +0.1% | +0.5% | +2.1% |
| sum-length | +0.0% | +0.5% | +1.0% |
| sum-register | +0.2% | +0.2% | +0.9% |
| sum-3B | +4.8% | +8.2% | +7.2% |
| sum-4B | +4.1% | +6.6% | +7.1% |
| sum-5B | +3.9% | +6.2% | +6.6% |
| sum-6B | +3.8% | +6.4% | +6.5% |
| sum-7B | +3.6% | +6.3% | +6.5% |
| sum-8B | +3.0% | +6.2% | +6.5% |
| sum-9B | +2.7% | +5.1% | +6.5% |
| sum-10B | +2.7% | +4.9% | +6.4% |
| sum-11B | +2.4% | +5.0% | +5.9% |
| sum-12B | +2.4% | +4.6% | +6.3% |
| sum-13B | +2.1% | +4.7% | +5.6% |
| sum-14B | +2.3% | +4.7% | +5.8% |
| sum-15B | +2.1% | +4.6% | +5.9% |
| sum-16B | +2.0% | +4.2% | +5.6% |
| ordered | +0.1% | +0.2% | +0.8% |
| weighted | +0.3% | +0.7% | +0.7% |
| bad-id-0 | +0.2% | +0.5% | +0.1% |
| bad-id-31 | +0.1% | +0.8% | +1.2% |
| bad-id-63 | +0.1% | +0.3% | +0.9% |
| arithmetic | +0.9% | +1.6% | +1.5% |
| constant | +11.3% | +11.7% | +11.1% |
| length-leaf | +10.8% | +11.0% | +10.6% |
| byte-leaf | +10.8% | +11.4% | +10.4% |

## Compact planning and grouped sums in 1.59

`tools/abi3/byte_plan.fy` owns the instruction and descriptor layout,
slot forwarding, lowering, prepared calls and debit decoding.
`tools/abi3/byte_fast.fy` runs the prepared program and reconstructs
interrupted prefixes. Both the SDK builder and isolated dispatch
probe use the same modules.

Standalone byte sums now share the seven-poll cycle and immutable
seven-byte addition with checksums. A register-bound loop consumes
14 PCs per byte and a length-bound loop consumes 15. Both enter
the group only with at least eight proven, funded bytes. The original
header and body debits determine partial charges. Scalar tails keep
their original poll order. Deadline fixtures compare both forms
through poll 56 under all three policies.

The first grouped candidate kept a separate sum call. That lost
12.1% for four bytes in Throughput mode. Keeping the sum in the field
dispatcher shares the decoded run and removes this call. The final
four-byte result was −0.1% and the long register sum gained 32.3%.

Linux AMD64, Fairy C 1.29.2, optimized SDK. Library SHA-256
`98721dd61978895b8e70a9fb4c5f5919e7c111cd3a56a877793eb59a46ae7164`.
The [single-worker protocol](#single-worker-benchmark) compares 1.59
against 1.58 on CPU 2. Each cell shows the median throughput
change across ABBA and BAAB in both library load orders, 20 cycles per
order. The compact entry stack delta was 1072 bytes. Results are
local measurements on a shared machine. Positive values mean faster.

| Workload | Strict | Balanced | Throughput |
| --- | ---: | ---: | ---: |
| empty | 0.0% | 0.0% | 0.0% |
| truncated | −0.6% | +0.3% | +0.1% |
| magic-0 | −0.3% | −0.1% | +0.2% |
| magic-1 | −0.3% | +0.1% | +0.1% |
| version | 0.0% | +0.2% | +0.4% |
| count | 0.0% | −0.1% | −0.1% |
| 5B | +0.1% | +1.1% | +2.3% |
| 9B | +0.9% | +0.5% | +0.8% |
| 13B | +0.8% | +4.8% | +8.0% |
| checksum-error-9B | +2.0% | +1.8% | +1.7% |
| fixed-9B | +0.9% | +0.6% | +0.6% |
| mixed | +0.8% | +2.7% | +3.7% |
| zero-call | +0.1% | +1.2% | +1.2% |
| mixed-call | +0.1% | +0.0% | +1.5% |
| one-pair | +0.5% | +1.4% | +1.3% |
| 261B | +1.7% | +0.2% | +1.6% |
| checksum-error | +3.0% | +0.8% | +4.2% |
| sum-length | −0.4% | +15.8% | +29.4% |
| sum-register | +0.8% | +15.9% | +32.3% |
| sum-3B | +0.3% | −0.2% | −0.8% |
| sum-4B | +0.5% | +0.5% | −0.1% |
| sum-5B | +0.0% | +0.7% | +0.0% |
| sum-6B | +0.4% | +1.0% | −0.1% |
| sum-7B | +0.5% | +0.6% | −0.3% |
| sum-8B | +0.3% | +2.6% | +6.0% |
| sum-9B | +0.8% | +3.0% | +7.6% |
| sum-10B | +0.6% | +2.7% | +6.6% |
| sum-11B | +1.0% | +2.3% | +6.8% |
| sum-12B | +0.8% | +3.3% | +6.7% |
| sum-13B | +0.4% | +2.6% | +6.6% |
| sum-14B | +0.5% | +2.7% | +6.9% |
| sum-15B | +0.7% | +2.4% | +6.3% |
| sum-16B | +0.9% | +5.3% | +14.3% |
| ordered | +0.4% | +0.6% | −0.9% |
| weighted | +0.7% | −0.9% | +0.3% |
| bad-id-0 | +2.7% | +0.9% | +5.5% |
| bad-id-31 | +2.1% | +0.7% | +2.1% |
| bad-id-63 | +1.7% | +0.1% | +2.1% |
| arithmetic | +0.2% | −0.1% | −0.1% |
| constant | −0.2% | +0.0% | −0.1% |
| length-leaf | +0.0% | +0.2% | 0.0% |
| byte-leaf | +0.1% | +0.1% | −0.1% |

### Cumulative results against 1.53.0

These are direct measurements against the optimized 1.53 SDK with
the same protocol. No run against either 1.53 or 1.58 crossed the
regression threshold (both orders within a run losing over 2%).
The 261-byte Throughput gain narrowly missed the 21% lower target.
Strict still checks the clock on every VM poll. A length-bound
standalone sum lost 0.4% in Strict.

| Workload | Strict | Balanced | Throughput |
| --- | ---: | ---: | ---: |
| empty | +11.1% | +11.3% | +11.5% |
| truncated | +38.9% | +50.7% | +55.7% |
| magic-0 | +34.9% | +42.2% | +42.9% |
| magic-1 | +37.6% | +42.6% | +42.9% |
| version | +31.3% | +43.5% | +43.7% |
| count | +45.9% | +56.3% | +57.0% |
| 5B | +23.7% | +37.2% | +38.4% |
| 9B | +22.8% | +47.7% | +62.3% |
| 13B | +13.1% | +29.8% | +36.0% |
| checksum-error-9B | +22.9% | +44.1% | +54.3% |
| fixed-9B | +22.8% | +47.7% | +62.2% |
| mixed | +18.8% | +35.6% | +41.5% |
| zero-call | +5.9% | +6.9% | +7.1% |
| mixed-call | +6.4% | +7.7% | +9.3% |
| one-pair | +7.1% | +9.0% | +8.9% |
| 261B | +4.0% | +12.1% | +20.9% |
| checksum-error | +4.2% | +14.2% | +38.4% |
| sum-length | −0.4% | +14.6% | +29.5% |
| sum-register | +1.1% | +14.7% | +31.1% |
| sum-3B | +5.3% | +7.5% | +8.1% |
| sum-4B | +5.0% | +6.1% | +7.1% |
| sum-5B | +4.2% | +6.7% | +6.1% |
| sum-6B | +4.1% | +6.9% | +5.9% |
| sum-7B | +4.3% | +6.0% | +5.6% |
| sum-8B | +3.8% | +6.1% | +12.7% |
| sum-9B | +3.6% | +7.4% | +13.5% |
| sum-10B | +3.2% | +7.0% | +14.2% |
| sum-11B | +3.2% | +7.2% | +13.4% |
| sum-12B | +3.0% | +7.3% | +13.7% |
| sum-13B | +2.8% | +6.2% | +12.4% |
| sum-14B | +2.7% | +6.4% | +12.4% |
| sum-15B | +2.8% | +6.6% | +12.3% |
| sum-16B | +2.7% | +9.3% | +19.9% |
| ordered | +1.6% | +3.6% | +2.7% |
| weighted | +2.6% | +5.1% | +7.4% |
| bad-id-0 | +4.2% | +14.1% | +35.8% |
| bad-id-31 | +4.1% | +13.5% | +26.1% |
| bad-id-63 | +3.7% | +12.4% | +20.6% |
| arithmetic | +4.0% | +2.7% | +1.0% |
| constant | +11.3% | +11.3% | +11.4% |
| length-leaf | +10.8% | +10.9% | +11.2% |
| byte-leaf | +10.6% | +10.9% | +11.1% |

The isolated probe matched 1.53 VM poll and clock counts across all
nine fixtures and three policies. Ordinary dispatches fell from 7 to
3 on a nine-byte packet and 7 to 5 at 261 bytes. Library text grew by
15,456 bytes. Retained heap in the packet probe rose from 262,144 to
264,768 bytes, with the same 513,224-byte peak. The compact entry
stack delta rose from 864 to 1,072 bytes.

Validation against 1.58 covered 175,792 event comparisons, 115,152
header scenarios and 43,488 linked scenarios. The ABI 3 verifier,
100,000-row ordered check, native deadline and revocation fixtures,
Rust tests, Python type checks and relocated SDK checks passed on
Ubuntu AMD64. Windows and the full repository suite were not run.
