# Brownie C 3.70.0 rule SDK

See the [3.70 SDK handoff](../engineering/abi5-370-handoff.md) for
versioned consumer archives, linked Worker checks and rollback to 3.60.

## Rust multi-plan ticks in 3.47

Use `brownie_embed::tick` for ordered, independent requests on a single
snapshot. From a Linux SDK directory run the packaged Rust game example.

```sh
LD_LIBRARY_PATH="$PWD/lib" RUSTFLAGS="-L native=$PWD/lib" \
  cargo run --manifest-path bindings/rust-v5/Cargo.toml --locked --offline --example game_tick_v1
```

Supply a trusted Signature and Limits to TickPlan::prepare. The engine
compares the exact rule, output and ordered parameter names and types.
Drop releases the handle. A failed replace retains the current handle.
Neither TickPlan nor TickWorkspace can cross threads. The reference
library requires one owner thread across the entire process.

Create TickWorkspace::new(rows, input_bytes) once with a total input
capacity. The workspace uses extension 12 when advertised. Older
engine v1 libraries with tick support use the allocating path. Inspect
backend() or select TickWorkspace::legacy explicitly. A failed query for
an advertised extension is an error. Libraries without tick symbols
cannot link this API.

Start each tick with begin(). Use push(plan, bytes, cap) for one packet
or a sequence of little-endian 64-bit cells. Each push copies the input
and snapshots a handle without pinning the plan. Propagate push errors.
Dropping or replacing a queued plan causes a host stop at its stale row.
Call run(total_fuel) once. Only TickResult::Committed lends the complete
ordered events. Apply them together after checking the values.
Stopped exposes a zero-based index, Stop cause, confirmed spent Fuel and
an unknown flag for possible extra consumption. Never retry the prefix
automatically. Finish using borrowed data before reusing the workspace.

## Worker range policies in 3.45

Use prepare --ranges with inclusive i32, i64 or u64 constraints for TypedWorker.
Keep exact integer tokens in native policy JSON. Pass the original policy text
to the Worker or decode wide endpoints losslessly to BigInt. Run preflight
against the reviewed directory before loading the snapshot. Worker ranges
exclude bool and bytes. Never remove a range to pass preflight.
The v4 deployment, v4 run document and existing digests remain unchanged.

## Web unsigned cells in 3.44

The optional typed browser SDK now accepts u64 inputs and outputs as BigInt.
ABI tag 6 and the eight-byte little-endian cell are unchanged. Typed Worker
policy generations still require positive safe-integer Numbers.

## Typed Worker batches in 3.43

The optional web SDK accepts a single request for an ordered set of typed
rows. See the web guide for the total deadline and packed input limit.
The Linux ABI, approval documents and per-row Fuel model are unchanged.

## Typed Worker preflight in 3.42

Run `brownie preflight checkout.prepared --target typed-worker --json`.
The read-only check validates source and deployment identities, policy and
run limits, signature, generation and Fuel proof. It never issues a plan.
Exit 0 means platform_check_required. Test the actual browser and authenticate
the policy separately. Exit 3 means draft, stale, incompatible or unproven.
Exit 2 indicates a malformed request or input error. The brownie.preflight/1
report uses JSON paths relative to the deployment, policy and run documents.
Generation diagnostics use decimal strings. Fuel limits denote the minimum
required budget. A draft or unknown proof may accompany another diagnostic.

## Execution targets in 3.41

Read spec/targets.json (brownie.targets/1) for declared interfaces. Parameters
are scalar slots. A nonzero bytes_capacity permits one exclusive bytes input.
Policy lists describe document approval at the named entry point. An empty
list means no document approval there. Required extension IDs apply to the
base path. Reusable tick workspaces additionally require extension 12.
See spec/target-matrix.json for parity eligibility by target and vector ID.
A supported signature alone gives no evidence of execution.

The experimental web companion is built separately on Ubuntu with
`python3 -B tools/web/build.py` after the native SDK. It supports trusted
move_x, typed scalar rules and single bytes inputs up to 65,536 bytes. See docs/engineering/abi5-web.md in the repository for
the static archive, typed Worker approvals, recovery, whole-tick deadlines
and opt-in single-Worker movement.
The Linux ABI and deployment formats are unchanged.
The 3.31 web builder checks the staged engine, reviewed adapter and native
receipt together. Use `python3 -B tools/web/build.py --review` to inspect
source and version changes without publishing a bundle.

The Linux AMD64 SDK includes the native rule compiler and VM in
libbrownie.so.5, a Python command line host, C and Rust interfaces, the
rule grammar, six JSON schemas and examples. The compiler, structural
verifier and interpreter run in Fairy C. Rule compilation never invokes
a system compiler.

## Build and verify in the repository

Use the pinned Linux Fairy C 3.30.0 installation under build/toolchain.

```sh
python3 -B tools/build-abi5.py
/usr/bin/python3 -B tools/verify-abi5.py build/sdk5
./brownie check examples/v3/checkout.brc
```

The repository launcher uses the same SDK command as bin/brownie.
The verifier uses GCC, Cargo, Python jsonschema and referencing. The
legacy fairy.toml still builds the separate 0.73 CLI. Keep the 2.5 SDK
installed under its own prefix for existing deployments.

## Compare input limits and Fuel in 3.32

Run the following from the repository root. In the relocated SDK use
`bin/brownie` and the files under `examples/`.

```sh
./brownie analyze examples/v3/ledger.brc --compare-limits '{}' '{"input_bytes":261}'
./brownie analyze examples/v3/checkout.brc --compare-limits '{"fuel":29}' '{"fuel":28}'
./brownie analyze examples/v3/checkout.brc --compare-limits '{}' '{"ranges":{"subtotal":{"min":0,"max":30000}}}' --explain
```

Each operand is an inline JSON object or a path to one. Both are independent.
Optional fields are input_bytes, fuel, deadline_ms and ranges (the same
inclusive field map as prepare --ranges). Omitted limits use prepare defaults,
including a 1000 ms deadline and the proven Fuel upper bound when available.
Put both input limits inside the objects. Separate --input-bytes and --ranges
are rejected. One compiled rule is analyzed twice. This command never runs
the rule, writes a policy or grants approval.

The brownie.limit-comparison/1 report subtracts before from after.
range_changes lists changed explicit constraints. A missing constraint
is null. The ledger bound drops from 32806 to 2122, but the smaller limit
also rejects packets above 261 bytes before the rule can inspect them.
This is a change in accepted inputs, not a measured speedup.

fits_fuel describes proof coverage only. It does not predict wall time.
For checkout the bound stays at 29 and requesting 28 yields false with
first_limit REQUESTED_FUEL_TOO_LOW. FUEL_LIMIT_EXCEEDED means the proof
exceeds the SDK ceiling. UNPROVEN_RANGE gives null coverage. A missing
numeric bound makes fuel_upper_delta null. location is reported only for
one unresolved range without specialization fallback. Check fallbacks and
use --explain for the full call paths on both sides. Nested costs overlap.
A valid comparison exits 0 even for an insufficient budget. Invalid settings
exit 2 and identify the rejected side.

## Fixed-width arithmetic and Fuel in 3.27

Decimal and hexadecimal literals, wire reads, arithmetic, record sums,
deadline ticks and proof endpoints retain 64 bits independently of index
width. Fairy C uses i64 cells as bit carriers. The private C codec handles
unsigned bit operations and sign extension. Fairy checks divisors, overflow,
saturation, ordering and proof limits. The SDK build adapts the shared
raw decimal scanner and imports only the signed part of legacy arithmetic.
The separate root CLI keeps its original implementation.

Proof subtracts interval endpoints before limiting the iteration count.
An unknown count stays distinct from a finite count above the Fuel budget.
Out-of-range indices cannot alias a valid offset by truncation. Public ABI 5,
Fuel 4 prices, source digests and approval policies are unchanged. Restore
the previous SDK as a unit and compile and approve sources again to roll back.
Both profiles still require Linux AMD64 workspace layouts. Neither profile
verifies wasm32 code generation, stack limits or browser execution.

## Fixed-width instructions in 3.26

The verifier works on logical instructions. During freeze the register
allocator maps live values to physical slots. The private execution image
stores both logical operands and both dispatch operands in separate u32
words. The destination and constant slot share one word with 16 bits
each. Opcode, type, price and fusion hint occupy the remaining four bytes.
Both Linux profiles check the 24-byte size and the alignment of each image
slice at build time. Proof reconstructs the logical instructions without
shifting pointer-sized operands. The VM uses the original logical source
for type information and physical registers for values.

This does not change the rule syntax, public ABI, Fuel prices or deployment
digests. Never store or transmit these private records. Recompile trusted
sources with the corresponding SDK when switching versions.

## Fixed-width events in 3.25

Both Linux profiles use the same private six-word transfer between the
Fairy compiler or VM and the C host. Each word is a u32. Words 0 and 1
carry the low and high bits of the result, followed by Fuel used, source
byte offset, error code and detail (such as the length of a failure name).
The host rejoins the result as unsigned bits. The C and Rust result layouts,
engine offsets, admission rules and Fuel prices have not changed. Internal
words are not a public wire format. Existing SDKs can be restored as a unit.

Engine consumers read the value at offset 16 of a successful return event.
For JavaScript, use a DataView with little-endian access and keep the full
cell in BigInt. Select signed interpretation from the approved output type.

```js
const lo = BigInt(view.getUint32(16, true))
const hi = BigInt(view.getUint32(20, true))
const bits = (hi << 32n) | lo
const value = signed ? BigInt.asIntN(64, bits) : bits
```

The ABI 5 build now owns its cell codec and does not use the ABI 3 codec.
These checks do not establish wasm32 or browser support.

## Scalar reference profile in 3.24

The default Linux AMD64 SDK remains the full native profile. Build the
optional reference library alongside it and check the two together:

```sh
python3 -B tools/build-abi5.py
python3 -B tools/build-abi5.py --reference
python3 -B tools/verify-abi5-reference.py build/sdk5 build/sdk5-reference
```

Use the receipt profile (`native` or `scalar-reference`) to distinguish
the artifacts. Both use ABI 5 and Fuel 4. Keep the libraries in separate
prefixes and select one per process. The reference build exercises the
existing Fairy scalar path with no x86 lane headers, CPU dispatch or pthread
dependency in the adapter. It still uses the Linux AMD64 toolchain,
little-endian 64-bit cells, a 64-bit pointer model and C11 atomics.
This is an Ubuntu portability check, not a Wasm or browser build.

Use one owner on one thread for the entire reference library. Concurrent
use is unsupported. A nested VM execution is denied. Release or revoke
handles between calls. Mid-call cancellation from another thread is not
provided. The Linux reference clock provider supplies 100 ns boot-time
ticks. If it cannot read the clock, engine features are zero, timed
execution queries and new approvals are denied, and an existing plan
fails with BC5_DEADLINE rather than running without a deadline.

Reference extension tables are analysis, execution, named input and
layouts plus the optional tick workspace. Query capabilities before use. Pipeline, streams, routes,
telemetry, strict compatibility and shadow tables are unavailable.
Only automatic and scalar modes (0 and 1) are accepted. Analysis reports
a maximum lane width of one. The engine supports single calls and ticks.
The rest of this guide describes the full native SDK. To return to it,
select build/sdk5 without copying any reference library over it.

## Game ticks in 3.23

Check `BC5_ENGINE_TICK` in `bc5_engine_features()` before using
`bc5_engine_tick(arena, size, requests, count, fuel, events, report)`.
The trusted host supplies 1 to 4096 independent inputs from one state
snapshot, in execution order. Each request occupies 16 bytes at requests
and contains four little-endian u32 fields in order: engine handle, input
offset, input length and per-call Fuel cap. The tick total is a u64.
Use the adapter's proven plans. Each call keeps its own deadline.

The cap for each call is the minimum of the approved Fuel, the request
cap and remaining tick Fuel. If it cannot cover the proven upper bound,
defer that row and stop. Charge actual Fuel for returns, fails and traps.
Resolve and retain each handle at its turn. A concurrent release cannot
interrupt a pinned call, but a stale handle on a later row stops the tick.
Use one owner for the arena and keep the request-to-rule name mapping.

Reserve separate, non-overlapping output ranges for count times 104 bytes
of events and a 128-byte report. Invalid outer ranges, invalid counts and
allocation failures return a host status and write neither range.
BC5_OK means a report is available. Read these little-endian fields:

| Offset | Type | Meaning |
|---:|---|---|
| 0 | u32 | COMMITTED (0), DEFERRED (1), GUEST (2) or HOST (3) |
| 4 | u32 | Zero-based stopped request, or count on commit |
| 8 | u32 | Host status for HOST, otherwise zero |
| 12 | u32 | 1 if a failed execution did not report its consumption |
| 16 | u64 | Confirmed Fuel consumed, including the failing guest event |
| 24 | 104 bytes | Stopped handle and guest event if available, all zero on commit |

Only COMMITTED writes the event array in request order. Validate returned
handles and values, then replace host state once. On any other state leave
the world unchanged. Log the rule name by index, cause and confirmed Fuel.
Never spend an unknown balance or replay a successful prefix automatically.
The transaction covers the caller's staged state, not external effects.
The original batch API continues to publish completed prefixes. Older
SDKs can use single calls but do not implement this tick contract.

Run the example from the SDK root:

```sh
gcc -std=c11 -O2 -Wall -Wextra -Werror -Iinclude examples/game_tick_v1.c -Llib -l:libbrownie.so.5 -o game_tick_v1
LD_LIBRARY_PATH="$PWD/lib" ./game_tick_v1
```

Movement, damage and cooldown commit together with 15 Fuel. With 14 the
third rule is deferred after 10 Fuel. Overflow in damage consumes four
more units after movement, for nine total. Both stopped ticks preserve
the last committed values (7, 80, 2).

## Optional tick workspace in 3.37

Include `brownie_engine_v1.h`. Query `BC5_EXT_ENGINE_TICK` version 1 once
per library. Check `BC5_ENGINE_TICK_WORKSPACE` (16) before use. On older
SDKs use the existing `bc5_engine_tick` entry point.

```c
bc5_engine_tick_v1 ticks;
size_t bytes;
if (bc5_query_extension(BC5_EXT_ENGINE_TICK, 1, sizeof ticks, &ticks) ||
    ticks.workspace_size(max_rows, &bytes)) return BC5_ARGUMENT;
uint8_t *scratch = malloc(bytes);
if (!scratch) return BC5_LIMIT;
/* Repeat with count <= max_rows. Check status and report on each call. */
uint32_t status = ticks.tick_into(arena, size, requests, count, fuel,
                                  events, report, scratch, bytes);
free(scratch);
return status;
```

Reserve one exclusive writable buffer per concurrent call outside the
entire declared arena. Unaligned storage is valid. The current size is
104 bytes per row (1–4096 rows). A null or overlapping region returns
BC5_ARGUMENT and a short buffer returns BC5_LIMIT before execution.
Scratch contents are private, may include uncommitted results and need
no initialization. Never publish from scratch. The final copy, ordered
handle checks, stop report and actual Fuel accounting follow the existing
tick contract. This extension removes the event allocation only.

## Engine adapter in 3.22

Include `brownie_engine_v1.h` and link libbrownie.so.5. This optional Linux
AMD64 API uses the existing ABI 5 compiler, verifier and proven plans.
The host trusts the supplied rule source and controls approval limits.
No image, plan, C struct or function table crosses the adapter boundary.
Use the original API with SDK 3.21 if rolling back.

1. Check `bc5_engine_version() == 1` and the bits in `bc5_engine_features()`
   (1 proven execution, 2 replacement, 4 byte inputs, 8 game ticks, 16 caller-owned tick workspace).
   Browser execution and asynchronous cancellation are not provided.
2. Pass a live writable arena, its actual size and byte offsets. The caller
   owns this memory throughout the call and must not mutate it concurrently.
   Inputs are consumed before output is written. No alignment is required.
   Use separate arenas for concurrent calls. All lengths and offsets are u32.
3. Call `bc5_engine_prepare` with previous handle zero for a new rule, source
   bytes and an exact signature. The signature starts with output type and
   input count, then a length-prefixed ASCII rule name. Append the type and
   length-prefixed name of each field in order. Types use bc5_type numbers.
   All tags, counts and name lengths are single bytes. For move_x the hex is
   `01 02 06 6d 6f 76 65 5f 78 01 01 78 01 02 64 78`.
   Supply Fuel, deadline in milliseconds and input byte limit (5, 1000, 16
   for move_x). Unproven or over-budget approval fails. Read the new
   nonzero handle only on BC5_OK. To replace a rule, supply its live handle
   and the expected new signature. Failed preparation leaves the old plan
   intact. Keep the handle separately from the output buffer.
4. Call `bc5_engine_execute` with that handle and the input range. Scalars
   use one LE 64-bit cell each, signed inputs sign-extended. A bytes rule
   takes the raw payload. Check the host status before reading the event.
   Commit a validated return only. A guest fail or trap is a completed event.
5. Call `bc5_engine_release` once for each remaining live handle. A successful
   replacement retires the old handle automatically. Calls already holding
   a reference may complete. Check the echoed handle before applying a late
   result. Stale handles and duplicate releases return BC5_DENIED.

The module owns 256 slots. The low eight bits select the slot and the upper
24 bits identify its generation. Exhausted slots retire instead of wrapping.
Handles are local to a loaded module and are not persistent identities or
access credentials. A full registry returns BC5_LIMIT for new allocations.

Reserve 104 bytes at the output offset. Integer fields are little-endian.

| Offset | Size | Meaning |
|---:|---:|---|
| 0 | 4 | New or executing handle |
| 4 | 4 | BC5_RETURN, BC5_FAIL or BC5_TRAP |
| 8 | 4 | Guest error or compiler diagnostic |
| 12 | 4 | Source byte offset |
| 16 | 8 | Result bits, interpreted using the expected output type |
| 24 | 8 | Fuel consumed |
| 32 | 65 | NUL-terminated reason |
| 97 | 7 | Reserved, zero |

Preparation writes only the handle on success or diagnostic code and offset
on BC5_COMPILE, zeroing the rest. Other host errors leave output untouched.
Run the packaged integration test from the SDK root.

```sh
gcc -std=c11 -Wall -Wextra -Werror -Iinclude abi5_engine.c -Llib -l:libbrownie.so.5 -o engine_test
LD_LIBRARY_PATH="$PWD/lib" ./engine_test
```

## Native movement rule in 3.21

Run this single-owner C example from the SDK root on Linux AMD64.
Use the trusted source shipped with the SDK. The sample host approves
the compiled digest locally and is not a deployment approval service.

```sh
gcc -std=c11 -O2 -Wall -Wextra -Werror -Iinclude examples/move_x_v1.c -Llib -l:libbrownie.so.5 -o move_x_v1
LD_LIBRARY_PATH="$PWD/lib" ./move_x_v1 examples/move_x_v1.brc
LD_LIBRARY_PATH="$PWD/lib" ./move_x_v1 examples/move_x_v1.brc --bench
```

The source, host, helper header and JSON test vectors share the
`examples/move_x_v1` stem. The host checks the signature
`move_x(x: i32, dx: i32): i32` and requires a proof within five Fuel.
Preparation compiles and approves once. A replacement takes ownership
only after approval. Retain the image for revocation and close both
handles when finished. The sample changes no ABI tables.

The two output lines describe independent starting states. Only a valid
return commits a new x. Moving 10 by -3 gives 7 using five Fuel.
Adding 1 to INT32_MAX traps with error 6 at byte 49 using four Fuel
and leaves x unchanged. Host rejection exits with an error and has no
guest event. The fixture's two signed LE 64-bit cells are distinct from
the engine's four LE i32 sprite fields (7, 20, 8, 8). A white rectangle
on a black 64 by 64 canvas covers (8, 21) and excludes (6, 21).
Rendering and browser integration belong to the engine.

The benchmark reports monotonic wall time in nanoseconds. Preparation
includes signature checking and proven approval but excludes reading
the source. Execution covers 100,000 alternating -3 and +3 ticks,
including input encoding, VM calls and result checks. The final x is 10.
Timing is informational. To roll back, use the previous SDK without this example.

## Sampled deployment comparison in 3.20

Use the optional BC5_EXT_SHADOW extension (11, version 1,
bc5_shadow_v1) or Rust Route::shadow to evaluate real inputs against
a staged candidate. Normal route calls do no sampling. The host owns
the selection policy, extra time budget and decision to publish.

1. Inspect the route and acquire the expected active and candidate
   generations together. The mutex protects acquisition only. Mismatches
   return BC5_DENIED. Revoked snapshots return BC5_REVOKED. If acquisition
   fails before execution, serve the current active route as usual.
2. Use one session per worker and request or bounded batch. It pins both
   snapshots, including their original approvals, even after publication
   or discard. Reacquire for the next routing decision. Discard prevents
   publication but does not revoke an acquired snapshot.
3. Execute with stable input and a synchronous delivery callback. Send
   the active response from inside that callback. The callback receives
   the active stage events only for its duration. Return zero to skip
   the candidate or a positive time cap in milliseconds. The candidate
   starts after delivery and gets the smaller of this cap and its own
   shortest stage deadline. Its existing Fuel and range limits still apply.
   The call occupies the worker until sampling finishes. No queue or input
   copy is created. Keep the input alive and unchanged through the entire
   call. Do not reenter or close the session from the callback.
4. The execute status describes the active path. An active host error
   prevents delivery and sampling. A guest failure or trap is a completed
   response. Candidate errors only update the report. Never retry the
   active request because a sample failed.
5. Read the cumulative report and close the session. To publish explicitly
   before closing, use the extension's publish or Route::publish_shadow.
   These verify the generation pair and candidate identity under lock.
   No threshold is imposed by the SDK. A stale session cannot publish.

```rust
let mut pair = route.shadow(1, 2)?;
pair.execute(&row, |active| {
    send_response(active);
    if selected { 5 } else { 0 }
})?;
let report = pair.report()?;
if approved_by_host(&report) {
    route.publish_shadow(&pair)?;
}
```

Aggregate only within the same route and generation pair. The SDK retains
no raw inputs or result values. Each valid execute contributes to exactly
one of matched, different, incomparable or skipped. The last category
counts deliberate omissions. Active host errors and candidate deadline or
revocation counts are subsets of incomparable. For completed pairs, the
final outcome, returned value, error and reason follow CLI compare semantics.
The route already checks output types. Fuel, offsets and generations do
not affect equality. failure_stage_changes independently counts different
first failed stages, including failure on only one side. Two identical
failures at different stages can therefore match. candidate_cpu_ns sums
thread CPU time around candidate execution only. clock_errors counts
missing measurements. Enabled plan counters also include sampled executions.

For rollback use the 3.19 SDK with ordinary route acquisition. There is no
persistent report or automatic publication. The CLI compare command remains
the offline alternative for prepared directories.

## Contiguous frames and packed sums in 3.19

Stream v1 and pipeline stream v1 can read a complete frame body directly
from the current feed when the input and output buffers are disjoint and
there is an output slot. The header may have arrived separately. The
reader keeps no input pointer after feed returns. Partial bodies and rows
waiting for output still use the owned buffer. The maximum buffer allocation
is unchanged. Keep input stable during feed. The CLI still reads 64 KiB
chunks, so a packet spanning chunks takes the buffered path.

An i64 sum over an i32le field in an eight-byte packed record now uses
SSE2 or AVX2 for whole lanes, including field offsets 0 through 4.
Scalar mode, trailing records, other field operations, the 256-byte
polling interval and Fuel/4 retain their existing behavior. No new
approval, file format or ABI table is required. Keep 3.18 for rollback.

### Packet measurements

On Ubuntu AMD64 with Fairy C 2.95.0, two runs compared prepared SDKs
in one process on CPU 2. OLD and NEW are absolute paths to the
3.18 and 3.19 libbrownie.so.5 files with SHA-256 values
`a5fd18550c7b9ee39b4020a14cf3b64547cfae51f61734589a124055cc5aee3e` and
`41eb35f1e7b67ea4b8c96f316c9e58a76e7aad72796a099ffea27591f1c05d1f`.

```sh
gcc -O2 -Iinclude tools/bench-abi5-packets.c -ldl -o build/packets
taskset -c 2 build/packets "$OLD" "$NEW"
```

Each line gives case-size and old/new thread CPU nanoseconds per call.
After four warm-up pairs, 40 measured pairs alternated order. The table
reports 100 × (1 − median(new/old)) for each run.

| Workload | 64 KiB | 1 MiB |
| --- | ---: | ---: |
| Stream, read first byte | 89.16% / 89.37% | 99.58% / 99.56% |
| Stream, checksum all bytes | 1.80% / 0.79% | 13.97% / 12.57% |
| Direct packed sum, offset 2 | 78.32% / 78.31% | 78.80% / 78.73% |

The stream cases feed one complete frame per call from the same memory.
The packed sum uses direct plan execution to isolate field decoding.
Both sides returned the same values and Fuel. These measurements exclude
file I/O, allocation at open, compilation and approval. Small differences
such as the 64 KiB checksum are inconclusive.

## Pipeline streams in 3.18

```sh
./brownie pipeline chain.json --stream --input rows.bin --batch-size 64
```

Use an existing brownie.pipeline/2 manifest with 2–8 approved stages.
The input is a regular file of frames, each starting with a little-endian
u32 payload length. The payload is the first stage's raw byte input or
its ordered little-endian 64-bit scalar cells. A scalar value of 2 for
one i32 parameter uses the frame `08 00 00 00 02 00 00 00 00 00 00 00`.
The CLI emits one JSON line per completed frame with a zero-based index,
value, failed_stage and stages. A rule fail or trap ends that frame at
the failing stage. Later frames still run. Framing and host errors stop
the stream after the completed prefix. Batch size is 1–4096 (default 1).
Omit --stream for the existing single-input behavior.

C callers query BC5_EXT_PIPELINE_STREAM (10, version 1) for
bc5_pipeline_stream_v1. Open on a pipeline or an acquired route snapshot.
The stream retains the snapshot, so the caller may close its own pipeline
reference immediately. Feed into an array of bc5_pipeline_result. Use
only the matching feed table. A single owner closes the stream once.
In Rust, Pipeline::stream returns Stream<PipelineResult>.

```rust
let mut reader = pipeline.stream()?;
let progress = reader.feed(&frame, true, 0).unwrap();
assert_eq!(progress.consumed, frame.len());
reader.feed(&[], true, 1).unwrap();
let result = &reader.events()[0];
assert_eq!(result.failed_stage(), None);
```

Use the same progress rules as single-plan streams. On NEED_OUTPUT
resume with only the unconsumed suffix and preserve the final flag.
Read the produced prefix even on errors. The minimum stage deadline
starts at open and includes I/O and output pauses. Publication does
not switch generations mid-stream. Revoking any retained stage stops
the stream. Reopen explicitly to pick up a replacement snapshot.
Older SDKs can continue using stream v1 and pipeline v1 independently.
Retain 3.17 for rollback. No manifest or Fuel changes are needed.

## Scalar entry in 3.17

The compiler checks that the entry parameters occupy consecutive registers
when freezing the image. The host loads little-endian cells into that bank
once per row, including unaligned input. Range checks reuse those cells.
The register bank is part of the existing workspace. Neither its public
size contract nor Fuel/4 changes. Invalid length precedes admission Fuel.
A malformed scalar outside the approval checks still reports BC5_ARGUMENT
only after admission succeeds. A violated range still returns BC5_DENIED.
Byte rules continue to read the original payload.

To compare two Linux AMD64 SDKs from the repository root, set OLD and NEW
to their absolute libbrownie.so.5 paths and choose an available CPU.

```sh
gcc -O2 -Iinclude tools/bench-abi5-scalars.c -ldl -o build/scalars
taskset -c 2 build/scalars "$OLD" "$NEW" examples/v3/{shipping,checkout,ratio}.brc
```

Each output line gives rule-ranged-batch and old/new thread CPU nanoseconds
per row. Both switches are 0 or 1. Each block uses 4,096 single calls or
one 4,096-row batch, alternating order for four warm-up and 40 measured
pairs. The benchmark checks all returned events. It excludes compilation,
approval and file I/O. It also generates an eight-argument sum.

### Local measurements

Ubuntu Linux AMD64, CPU 2, Fairy C 2.95.0. Comparing 3.16.0
(library SHA-256 2cfe0752cbda6a853510fb29b25d6806b869d783b8a103d518811c0cc195f02c)
with 3.17.0 (aea0cc92562b19fa8cd5fcead39f4c6a43782bb266425f742fcef72a7053804d),
the table gives percentage reductions in paired median CPU time
(1 minus the median new/old ratio) in two runs. The three-rule column
uses the geometric mean of the shipping, checkout and ratio ratios.

| Mode | Shipping | Checkout | Ratio | Three rules | Eight cells |
| --- | ---: | ---: | ---: | ---: | ---: |
| Single | 6.0 / 5.9 | 8.0 / 8.3 | 3.4 / 3.9 | 5.8 / 6.1 | 27.4 / 27.1 |
| Single with ranges | 6.5 / 7.7 | 8.4 / 7.9 | 5.5 / 5.5 | 6.8 / 7.0 | 22.8 / 25.4 |
| Batch | 6.6 / 7.5 | 6.7 / 8.0 | 5.7 / 4.8 | 6.3 / 6.8 | 29.0 / 27.5 |
| Batch with ranges | 7.1 / 7.4 | 8.4 / 9.8 | 5.9 / 5.3 | 7.1 / 7.5 | 25.4 / 24.2 |

The 8% three-rule target remains open. Timings vary with machine load.
A separate literal-return fusion experiment regressed ratio single calls
and was discarded. For rollback retain the previous SDK and approved sources.

## Compare a corpus in 3.16

```sh
./brownie compare old.prepared new.prepared --corpus orders.jsonl --format jsonl --strict-contract
./brownie compare old.prepared new.prepared --corpus packets.bin --format framed --max-differences 20
```

Both directories need issued policies. Each side is prepared once.
Optional --require-proof applies to both plans. Each row uses the same
limits and comparison semantics as --input. These checks never publish
a route. Use --strict-contract to review the interface separately.

- jsonl reads one UTF-8 object per line (64 KiB excluding the line ending).
  Names and types must agree across deployments. Field order can differ.
  Invalid lines count once and processing resumes on the next line.
- framed reads a four-byte little-endian unsigned length followed by
  that many bytes, including zero. A truncated header or payload or a
  length above 1 MiB counts as one invalid row and stops the reader.
  A valid frame may still exceed a plan's own input budget.

The corpus object (brownie.comparison/1) counts matched, different,
incomparable (host rejection on either side) and invalid rows. Their sum
is rows. fuel_delta sums new minus old Fuel over comparable pairs only,
or null when there are none. Samples contain one-based row numbers and
events or input errors for the first 10 nonmatches. Set --max-differences
to 0 through 1000. Raw inputs are omitted. Results can contain derived data.

Exit 0 means a complete comparison. Check corpus.same_result for equality.
Empty, invalid or incomparable input produces a report with complete false,
same_result null and exit 3. Setup and command errors exit 2. A rule fail
or trap is a completed VM event and can match. Single-input output and
the ABI 5 tables are unchanged. Retain SDK 3.15 for rollback.

## Strict contract review in 3.15

Run `./brownie diff old.prepared new.prepared --strict-contract` or add
the flag to compare. Read contract.compatible and reasons (inputs,
output, layouts). Review policy_changes separately. The flag only
reports differences. The original same_layouts compares declaration order.

BC5_EXT_COMPATIBILITY (9, version 1, bc5_compatibility_v1) compares
images without approval. stage_strict checks the outer signature and
every declared layout by stage and name, including unused declarations.
Layout order is immaterial. Field order, names, offsets, widths, signedness
and byte order must match. Missing stages have empty catalogs. A mismatch
returns BC5_ARGUMENT with contract flags and leaves the generation available.
BC5_CHANGED_POLICY reports changes to stage count, grant or run limits,
proof requirements or ranges. Review before publishing. Generation and
digest changes alone do not set that flag. The existing stage API still
checks only the outer signature. Equal contracts do not imply equal results.

Rust exposes Program::contract_changes and Route::stage_strict. Match
StageDecision::Staged or StageDecision::Incompatible before publishing.
Use the original 3.14 SDK for rollback. Older hosts cannot enforce strict
registration and clients should never silently downgrade it.

## Rule routes and deployment comparison in 3.14

A route owns one active snapshot, at most one staged candidate and one
previous snapshot. A snapshot holds one approved rule or an entire
two-to-eight-stage pipeline with one common generation. The public
pipeline constructor still requires at least two stages. Use the optional
BC5_EXT_ROUTE extension (7, version 1) and bc5_route_v1.

1. Create a route with approved plans and run limits. The route retains
   the plans. Compatibility requires identical outer input names, order
   and scalar IDs, plus the same final output type. Review wire layouts
   and rule semantics separately.
2. Stage a candidate against the expected active generation. Use a fresh
   generation above inspect().latest. A pending candidate must be
   published or explicitly discarded. Discard consumes its generation.
3. Publish with both the expected active and candidate generations.
   Stale updates return BC5_DENIED. An explicitly revoked candidate cannot
   be published. An acquired snapshot stays on its original generation
   until released, even during a publication. Revocation still applies.
4. Acquire once per request or batch. Use the pipeline v1 execute or
   execute_batch entry point and release with pipeline v1 close.
   The route mutex covers snapshot acquisition and transitions. It is
   released before any rule executes. Close the route only after all
   route API calls have finished. Existing snapshots retain the plans.
5. To roll back, provide new approvals for the previous stages in order,
   with their original digests and a shared fresh generation. The host
   reapplies the prior ranges, proof requirement and run limits. If a
   grant cannot cover those limits, rollback fails without publication.
   Rollback never unrevokes or reuses a stale plan. A pending candidate
   must be resolved first.

Inspect reports active, candidate and previous stage digests, generation
and revoked_mask (bit zero is the first stage). Zero count denotes an
empty slot. Route history, approvals and revocations are process-local.
Persist the generation high-water mark, source and approval decisions in
the host. A source change still needs review and approval.

```rust
use brownie_embed::Route;

let route = Route::create(&[(&first, limits)])?;
let in_flight = route.acquire()?;
route.stage(1, &[(&replacement, limits)])?;
route.publish(1, 2)?;
let current = route.acquire()?;
```

### Inspect prepared directories

```sh
./brownie diff old.prepared new.prepared
./brownie compare old.prepared new.prepared --input records.bin
```

Diff recompiles both sources and checks their deployment identities.
It reports changed ordered inputs, result types, layouts, structural
Fuel bounds, grants, run limits, ranges, review state and generations.
When policy.json is absent, diff reads policy.draft.json for inspection
only. The CLI does not verify who reviewed an approval. The trusted host
controls policy.json. A matching interface does not imply matching layouts.

Compare requires an issued policy.json in both directories. It reads one
raw byte payload or one JSON object of named scalar inputs once, then
executes each plan once. A scalar field reorder is encoded for each
descriptor. Different names or types require separate inputs. Pass
--require-proof to enforce proof for both sides. Range policies always
require proof. The report includes both events, the new minus old Fuel
delta and same_result, which compares result type, outcome, value, error
and reason. Offsets, generations and Fuel remain visible separately.
A host rejection returns a status with null equality and delta. The
comparison never stages, publishes or rolls back a route.

### Optional execution counters

Query BC5_EXT_TELEMETRY (8, version 1) for bc5_telemetry_v1. Enable a
plan once with enable or a snapshot stage with enable_stage. Read with
read or read_stage. Rust exposes Plan::enable_telemetry, Plan::counters,
Pipeline::enable_stage_telemetry and Pipeline::stage_counters. Repeated
enabling preserves counts. The meter belongs to a plan, so multiple
references to the same plan share counters. New plans start disabled.

Counters cover rows entering the execution path after enablement,
including individual pipeline stages. They separate returns, failures,
traps, deadlines, revocations and other rejected rows. Fuel sums completed
VM events. Errors before row dispatch, such as truncated framing, are
excluded. Reads take a consistent snapshot. Disabled execution checks
one pointer and performs no counter locking. No input or result values
are recorded. Keep the 3.13 SDK for rollback. Older clients can continue
to use the original ABI 5 table, file schemas and extensions.

### Local validation on Ubuntu AMD64

Built with the pinned Fairy C 2.88.1 toolchain. The SDK library SHA-256 was
`69b1499a03a3dd8a47ee2a96cb280d549e6bb3d885d98127a4257eaa37b4570c`.
The shipped abi5_route.c uses a controlled clock to switch routes during
an execution. Run it in the extracted SDK with the following commands.

```sh
gcc -std=c11 -O2 -pthread -Iinclude abi5_route.c -Llib -lbrownie -o route-test
LD_LIBRARY_PATH=lib ./route-test
```

A separate local stress run published 10000 updates while four readers
executed 40000 two-stage snapshots in total. Each row used one generation.
With counters off, median paired thread CPU changes against 3.13 ranged
from -0.67% to +0.45% across shipping, checkout, arrays, ratio, ledger
and checksum. This used two SDK libraries in one process on CPU 2,
three runs of 40 alternating pairs per example, 4096 single calls per
block or 64 for the 64 KiB checksum, with the inputs in the 3.11 section.
These observations cover direct execution only. They do not measure
route acquisition, enabled telemetry or sustained contention.

## Native pipelines and resumable streams in 3.13

The Linux AMD64 host now exposes BC5_EXT_PIPELINE (5) and BC5_EXT_STREAM
(6), both version 1. Both handles retain their approved plans and copy
the run limits. The host may drop its original references after open.
Revocation still applies. Close each handle once after the last call.
The ABI 5 base table, Fuel 4 and pipeline/2 files are unchanged.

### Pipelines

Query bc5_pipeline_v1 and pass an array of two to eight bc5_stage entries
to open. The first stage takes normal encoded input. Each following stage
must accept exactly one scalar matching the previous result type. The
host forwards the native cell directly. No implicit conversions or JSON
serialization occur between stages. The sum of requested stage Fuel
limits must fit 16000000 per row. Every stage keeps its own limit.

execute and execute_batch start one boot-clock deadline per call using
the shortest stage deadline. A batch shares that cutoff across all rows.
A returned row contains the stage events in order. A guest failure or
trap terminates that row at the failing stage and the next row may run.
A host error stops the batch and publishes only the completed rows.
Never replay this prefix automatically. A batch accepts up to 4096 rows.
The pipeline is immutable. Each call has its own VM scratch.

```rust
use brownie_embed::Pipeline;

let chain = Pipeline::open(&[(&first, first_limits), (&second, second_limits)])?;
let result = chain.execute(&input)?;
let failed = result.failed_stage();
let stages = result.stages();
```

Pipeline::execute_batch returns a vector or a PipelineError containing
the completed prefix. PipelineResult::value returns the final scalar
bits on success. Decode according to the last descriptor. The CLI
continues to expose only the final value and the stage event metadata.

### Streams

Query bc5_stream_v1 and open one stream per input sequence. A stream
takes one plan and one set of limits. Opening starts the deadline, which
continues while the host waits for input or output. Use one owner per
stream. The stream owns one payload buffer up to the approved input
ceiling plus VM scratch. It never retains caller input pointers.

feed accepts arbitrary chunks of little-endian u32 length-prefixed rows.
Pass final=1 on the last chunk or send an empty final chunk. Supply
0 to 4096 event slots. Advance by progress.consumed, publish exactly
progress.produced events even on error, then inspect the status and state.
progress.index is the next zero-based row or the row that failed.

| State | Next action |
| --- | --- |
| BC5_NEED_INPUT | Supply more bytes. A split header or payload is retained. |
| BC5_NEED_OUTPUT | Provide output space and only the unconsumed suffix. Preserve the final flag. A complete frame is staged before execution. |
| BC5_COMPLETE | All frames were delivered and EOF was clean. Close the stream. |
| BC5_STOPPED | Inspect the status and detail, then close. No completed row is replayed. |

Truncated headers and payloads return BC5_ARGUMENT with BC5_SHORT_HEADER
or BC5_SHORT_PAYLOAD. Oversized frames return BC5_LIMIT with BC5_OVERSIZED.
Guest failures and traps are ordinary row events. Invalid feed arguments
are rejected before consumption. A terminal error is sticky.

Rust Stream::open(&plan, &limits) returns a stream. Call
stream.feed(chunk, final_chunk, capacity), then read stream.events()
before feeding again. A StreamError includes progress and the host error.
Progress::frame_error distinguishes framing failures. Rust drops handles
automatically.

The CLI pipeline and stream commands use these extensions. Stream reads
64 KiB chunks and --batch-size caps events published per native call.
It still accepts regular files only. Blocking file I/O and output writes
cannot be interrupted by the VM cutoff. Use the matching library and CLI.
For rollback restore the complete previous SDK. There is no serialized
stream checkpoint or automatic restart across processes.

## Record field operations in 3.12

Select a field directly from a packed record span. The record size must
be 1 to 64 bytes. Fields may be i8, u8, i16, u16, i32 or u32. Specify
le or be on every multibyte wire type. Wider layouts and 64-bit fields
remain available through ordinary record iteration.

```text
layout Reading {
    id: u16le
    delta: i32be
    flags: u16le
}
rule total(packet: bytes): i64 {
    return sum(i64, records[Reading](packet).delta)
}
```

| Expression on records[Reading](packet).delta | Result |
| --- | --- |
| sum(i64, ...) | i64, zero if empty |
| min(...) or max(...) | i32 here, matching the selected field, trap 14 if empty |
| count(..., -1) | index, number of matching records |
| find(..., -1) | index, first matching record or record count on a miss |

The search value must match the field type. Subranges such as
`find(records[Reading](packet[8..packet.len]).delta, -1)` return a
zero-based index relative to the selected records. An incomplete final
record traps with error 14 even if the first record matches. Fuel 4
charges one unit per byte in the selected span, including other fields
and bytes after a match. Analysis counts every operation in reductions,
only sums in field_sums, and count/find in compare_masks.

Use `./brownie inspect examples/v3/ledger.brc --layouts` after building
or `bin/brownie inspect examples/ledger.brc --layouts` in the SDK.
The response contains the deployment digest and layouts in declaration
order. Each layout reports its name, byte size and fields with byte
offset, size and wire type. Plain inspect still returns deployment/4.
C hosts query BC5_EXT_LAYOUTS version 1 with sizeof(bc5_layouts_v1).
Pass an image and caller-owned bc5_catalog to describe. The SDK parses
the declaration prefix of the retained source on demand. Field names
and metadata are copied to the catalog. No layout table is retained per
image. Keep the 3.11 SDK and previous rule source for rollback. Rules
using the new projections require a 3.12 compiler.

### Local projection timings

Ubuntu AMD64, Intel Core i5-12450H, Fairy C 2.88.1, libbrownie.so.5
SHA-256 `5c05f10014bd5a8411bb8e18a4d78eca896b7f69ebfa34912ce51cff0ff0edaf`.
The comparison used prepared plans in one process pinned to CPU 2,
alternating two calls per method over 64 KiB per call, four warm-up
pairs and ten measured pairs. The table shows median thread CPU
microseconds per invocation. Both implementations used 3.12 and
produced equal sums. The loop used an i64 accumulator and explicit
i64 conversion. Its per-instruction Fuel differs from the bulk debit.

| Field | Record size | Ordinary loop | Projected sum |
| --- | ---: | ---: | ---: |
| i16be | 2 | 5619.6 | 55.7 |
| i32le | 4 | 2989.2 | 65.2 |
| u32be | 4 | 2812.1 | 64.8 |
| i32le at offset 2 | 8 | 1419.4 | 135.1 |

Dense sums use full SSE2 or AVX2 lanes when available. Packed u16 sums
also retain the two- and four-byte stride paths. Byte searches can use
the byte mask kernels. Other projections and incomplete lanes use
scalar decoding. In a separate 40-pair comparison of the original u16
sums against 3.11 (64 calls per block), median paired CPU time fell by
3.2–3.8% on the tested two- and four-byte layouts. Timings vary with
load and do not include compilation, I/O or approval.

## Reusable execution workspace in 3.11

After verification, registers.fy computes last uses within each function.
Back edges extend the lifetime of values needed across iterations. Active
functions occupy disjoint banks and array elements stay in contiguous
pinned slots. The dispatch record still occupies 24 bytes. Through 3.25 its high
operand halves retained logical operands for analysis. Since 3.26 these
operands have dedicated 32-bit words. The proof pass
materializes a temporary logical instruction array, adding up to 96 KiB
of analysis stack. Source PCs, branch targets, error offsets, approval
identities and Fuel debits are unchanged.

The VM reads initialized values only. View descriptors use base and
length planes, wrappers use presence flags, and calls push return PCs.
Unused planes take no space. Scratch contents are unspecified after a
call. Clear them separately if the host requires erasure.

Query BC5_EXT_EXECUTION version 4. Given an approved plan and a batch,
allocate the returned number of uint64_t words once. Keep the buffer
exclusive and separate from all input and output memory during a call.

```c
bc5_execution_v4 exec;
bc5_workspace_size size;
if (bc5_query_extension(BC5_EXT_EXECUTION, 4, sizeof exec, &exec) ||
    exec.workspace_size(plan, &size)) return BC5_ARGUMENT;
uint64_t *work = malloc(size.words * sizeof *work);
if (!work) return BC5_LIMIT;
size_t completed = 0;
uint32_t status = exec.execute_into(0, plan, &limits, rows, count,
    events, count, &completed, UINT64_MAX, work, size.words);
free(work);
```

Reuse the allocation across batches. Supply an absolute deadline from
exec.base.deadline_after instead of UINT64_MAX to share one time budget.
Insufficient space returns BC5_LIMIT before publishing a row. The v3
prefix and deadline semantics still apply. Older hosts can keep using
the stack-backed entry points. Keep the previous SDK for rollback.

Rust allocates row descriptors, output events and VM scratch at setup.
The returned slice borrows the workspace. After an error read the prefix
through work.completed() before the next call.

```rust
let mut work = plan.batch_workspace(256)?;
let events = plan.execute_batch_into(&limits, &rows, &mut work)?;
```

Plan::execute_batch_into_until also accepts an optional BatchDeadline.
Plan::execute_batch and execute_batch_until retain their Vec interfaces.

### Local workspace measurements

Ubuntu AMD64, Fairy C 2.88.1, libbrownie.so.5 SHA-256
`1647789fd8e19b5758ae2a6da6576bfa681e3a87e4f07406c298820bd0607c53`.
Old bytes are 25 per instruction plus eight per function before alignment.
New bytes are workspace_size.words times eight. These exclude input,
results, retained images, compiler and proof scratch.

| Rule | 3.10 bytes | 3.11 bytes | Paired CPU time reduction |
| --- | ---: | ---: | ---: |
| shipping | 208 | 24 | 3.5% |
| checkout | 808 | 48 | 3.8% |
| arrays | 1149 | 368 | 1.2% |
| ratio | 949 | 112 | 9.6% |
| ledger | 2058 | 80 | 3.4% |
| checksum | 208 | 72 | 1.0% |
| 1300 increments | 97583 | 24 | 5.6% |

Local comparison against 3.10.0 used two libraries in one process on
CPU 2, alternating order, CLOCK_THREAD_CPUTIME_ID and the median of
paired percentage reductions. Two runs of 40 measured pairs followed
four warm-up pairs each. Blocks used 4096 single executions, or 64 for
the 64 KiB checksum and the 3903-instruction increment fixture (one run).
Scalar rows used the required prefix of [41000, 1, 50]. Ledger used
46 42 01 00 89 in hex. Checksum used that prefix followed by zeroes.
Results vary with load. Small timing differences are inconclusive.
The 15–30% scalar CPU target remains open. The Rust allocation test
counts Rust allocations only, after workspace setup.

## Call contexts and scalar ranges in 3.10

The analyzer snapshots the arguments at each helper call. For example,
a guard on n before walk(n) can bound the loop in walk. A guard after
the call cannot. Each helper caches its last argument intervals during
one analysis. After 256 specializations or 32768 specialized instructions,
new contexts use the conservative, argument-independent helper summary.
The result can remain unknown. Mutable variables and return values of
calls do not receive inferred argument bounds.

Run `./brownie analyze rule.brc --explain` for source lines, call paths,
direct input dependencies, specialization and fallback counts. Each
node retains a maximum local cost and one representative context.
`cost_path` follows the largest bounded local nodes through helper calls.
It is a diagnostic, not a prediction of one execution. Unknown range
nodes and suggestions are separate from the total Fuel recommendation.

To constrain a scalar entry parameter named n, save the following as
`ranges.json`. Both endpoints are inclusive and must fit the declared
type. Use JSON booleans for bool and use --input-bytes for bytes.

```json
{"n":{"min":1,"max":7}}
```

```sh
./brownie analyze rule.brc --ranges ranges.json --explain
./brownie prepare rule.brc --ranges ranges.json --require-proof
```

The second command creates a draft containing an optional policy/5
document. Review its ranges and limits before issuing the policy.
Deployment, project and run files remain v4. The source digest excludes
policy. Use a new approval generation when changing the permitted domain.
A policy/5 grant always requires a proven bound, even without the flag.
All execution paths check each row before dispatch. Out-of-range rows
return BC5_DENIED. Batches publish only their completed prefix.
Old hosts reject policy/5. To roll back, restore the old SDK and its
reviewed v4 grant. Never strip the ranges from a constrained grant.

Query BC5_EXT_ANALYSIS version 3 with sizeof(bc5_analysis_v3).
analyze_ranges accepts a nullable context buffer or descriptor.instructions
entries. Pass NULL and zero ranges for unrestricted inputs. approve_ranges
copies the endpoints into the plan. In Rust use Program::explain_ranges
and Program::approve_ranges with ScalarRange. Input fields use zero-based
indices and canonical 64-bit cells. Context::parameter returns an optional
zero-based index. Context::call_path returns byte offsets from the entry.
Analysis v1 and v2 and the base ABI remain available.

## Contract discovery in 3.9

Run `./brownie limits` for a summary or `./brownie limits --json` for
`brownie.limits/1`. No rule, approval or project file is required.
The `language` object reports compiler capacities. The `execution` values
are SDK ceilings, never an approval. A scalar input takes exactly eight
bytes per field, including bool. A sole bytes parameter needs a positive
approved byte ceiling even when the actual payload is empty. The logical
type widths in `types` are independent of the input cell width.

The SDK ships `spec/contract.json`, `spec/instructions.json` and a readable
`spec/instructions.md`. The instruction list describes internal IR only.
In the repository edit the two JSON sources under `tools/abi5/spec`, run
`python3 -B tools/abi5/contracts.py --write` and review generated changes.
The build checks these files without rewriting them. Execution semantics
and control-flow verification remain separate Fairy C code. ABI 5,
Fuel 4, v4 files and pipeline/2 remain unchanged. Keep the prior SDK
alongside the new one for rollback.

## Shared deadlines and batched streams in 3.8

The CLI accepts `stream --batch-size N` for 1 to 4096 rows. The default
of 1 retains immediate per-row output. Through 3.12 larger values used execution v3,
grouping up to N frames or 1 MiB of input payload, whichever came first.
See the 3.13 section for the incremental reader.
From an approved project directory with a framed input file, run

```sh
brownie stream project.json --deployment deployment.json --policy policy.json \
  --run run.json --input frames --batch-size 256
```

The stream opens with one boot-clock deadline before the CLI opens the input file.
Reading, decoding and earlier batches consume time available for subsequent
VM work. The deadline applies to VM execution, including a running row.
The CLI flushes completed events together in order, with zero-based indexes.
A bad frame first flushes any pending valid rows within the same budget.
A host error stops at the first uncompleted row. Guest failures and traps
remain events. Output encoding and blocking writes can extend elapsed
time beyond the cutoff. Use smaller batches for lower first-event latency.

C hosts query BC5_EXT_EXECUTION version 3 with sizeof(bc5_execution_v3).
The embedded base table retains execute_mode and execute_batch. Call
deadline_after once with a millisecond budget and pass its result as
the last argument to execute_until across calls. Zero indicates an expired
or unavailable deadline. This absolute value uses CLOCK_BOOTTIME ticks
of 100 ns and must never be persisted across boots. Rust hosts create
`let end = BatchDeadline::after_ms(1000)?;` once and pass it to
`plan.execute_batch_until(&limits, &rows, end)` for each chunk.
Both paths enforce the earlier of the row deadline and shared cutoff.
Fuel stays per row. BC5_DEADLINE (6) preserves the completed prefix.
Old binaries can still use execution v2 without an aggregate limit.
A request for v3 fails on older libraries without silently dropping the limit.

On Ubuntu Linux AMD64 with Fairy C 2.88.1, a CLI comparison used
20000 shipping frames alternating signed 64-bit cells 29999 and 30000,
--require-proof and a 10000 ms deadline. The host captured stdout
through a pipe. All outputs matched byte for byte. After one warmup
pair, eight pairs alternated execution order. Median elapsed time
including startup and JSON output was 1054.6 ms for individual rows
and 572.2 ms for batches of 256. The median paired reduction was 41.7%.
Host load varied considerably. This measures CLI overhead and VM work
together and does not establish an interpreter speedup.

## Ordered batches in 3.7

Use execution extension v2 to run up to 4096 rows against one approved
plan on the calling thread. The host validates the shared limits once
and reuses one stack workspace. It isolates the register state of each row and
checks revocation before and after each execution. Each row has its own
Fuel, input ceiling and deadline. Execution v2 has no aggregate time budget.
Choose smaller batches when the caller needs to regain control sooner.

Given a live plan, valid limits and two eight-byte scalar cells on Linux
AMD64, a host can submit both rows together.

```c
bc5_execution_v2 exec;
uint32_t status = bc5_query_extension(BC5_EXT_EXECUTION, 2, sizeof exec, &exec);
if (status != BC5_OK) return status;
int64_t cells[] = {29999, 30000};
bc5_row rows[] = {
    {(const uint8_t *)&cells[0], 8},
    {(const uint8_t *)&cells[1], 8}
};
bc5_result events[2];
size_t completed;
status = exec.execute_batch(0, plan, &limits, rows, 2, events, 2, &completed);
```

Mode 0 selects automatic dispatch. The other modes match execute_mode.
Rows borrow the same wire format as execute, including variable-length
binary payloads. Keep buffers live and disjoint from output and completed.
Zero rows permit null arrays. A short result buffer or excessive count
returns BC5_LIMIT before processing. Guest failures and traps are events
and do not stop the batch. On host error only events before completed
are valid. The failed row and suffix remain untouched. Never replay
the completed prefix implicitly. Older libraries can reject version 2.
Query it before submitting work and use individual calls if unavailable.

Rust Plan::execute_batch(&limits, &rows) accepts borrowed byte slices.
It allocates row descriptors and an event vector per batch. On host error
BatchError carries the error and completed events. The stack workspace
is never shared between calls. The base ABI 5 table, execution v1, Fuel
revision 4 and approval identities are unchanged.

Run the comparison from the SDK root. Columns are individual and batched
nanoseconds per row for the same mix of returns, named failures and
overflow traps. Each pair alternates order and uses 4096 rows per method.

```sh
gcc -std=c11 -O2 -Wall -Wextra -Werror -Iinclude abi5_batch.c -Llib -l:libbrownie.so.5 -o batch
LD_LIBRARY_PATH=lib ./batch --bench
```

On Ubuntu Linux AMD64 with Fairy C 2.88.1, pinned to CPU 2 with taskset,
the median of 20 paired reductions in elapsed time per row was 10.6%
after two warmup pairs. Batching was faster in 18 pairs. Absolute times
varied with load. This compares the two C paths within 3.7 on this
specific scalar workload. It excludes compilation, approval, Rust buffer
allocation and any benefit from parallelism.

## Compact images in 3.6

The compiler keeps its fixed workspace only until verification and
publication finish. The C host owns a single immutable allocation per
compiled image with a descriptor, instructions, function records,
an immediate pool, source offsets and the source snapshot used for
named failures. Plans retain this allocation through the existing image
reference count. The workspace is discarded on success and failure.
Execution and analysis consume slices directly. Neither path rebuilds
the compiler workspace. This changes retained memory, not the 4096
instruction limit, per-call register count or proof scratch space.

The compiler uses syntax.fy for tokens and bindings, scalar.fy for types,
compiler.fy for lowering and verifier.fy for structural validation.
ir.fy defines the workspace, operand categories, immediate-bearing
instructions and prices. bridge.fy exports descriptor metadata and copies
verified spans. The host no longer indexes generated structure fields.
vm.fy and numeric.fy execute the image. proof.fy analyzes the same
instructions and constants. The build still relies on the pinned
compiler's slice ABI and private binding markers. Images stay in memory.
Keep the previous SDK and original approval files for rollback.

### Retained memory on Ubuntu AMD64

From the SDK root use the same host against each library.

```sh
gcc -std=c11 -O2 -Wall -Wextra -Werror -Iinclude abi5_images.c -Llib -l:libbrownie.so.5 -o images
for rule in shipping checkout ledger; do
    LD_LIBRARY_PATH=lib ./images examples/$rule.brc 1000
done
LD_LIBRARY_PATH=lib ./images examples/shipping.brc 10000
```

The probe warms up once and appends a different ten-byte comment to
each source. It measures glibc mallinfo2 allocated plus mapped bytes
while all images are live, excluding the host pointer array. Each process
uses one rule shape. This measures retained allocation, not peak compiler
memory. The 3.5 and 3.6 builds used Fairy C 2.88.1.

| Fixture at 1000 images | Instructions | 3.5 bytes/image | 3.6 bytes/image |
| --- | ---: | ---: | ---: |
| shipping | 8 | 170400 | 1216 |
| checkout | 32 | 170720 | 2336 |
| ledger | 82 | 171328 | 4656 |

For 10000 shipping images the allocation delta fell from 1704000000
to 12160000 bytes. Linux resident memory grew by 1704062976 and
12394496 bytes respectively. The host also checks that two approved
plans remain usable after releasing the image and overwriting the input.
The CLI reports from check, inspect and analyze --explain matched 3.5
for all seven examples. All 260 ledger comparisons matched, including
rejections, offsets and Fuel.

### Dispatch timing

Run abi5_dispatch.c with --bench against both libraries on the same CPU.
Each sample checks 100000 executions per case. The following wall times
are medians in ns per execution over 20 alternating pairs after one
warmup pair. The two runs had very different host loads.

| Case | Busy 3.5 | Busy 3.6 | Repeat 3.5 | Repeat 3.6 |
| --- | ---: | ---: | ---: | ---: |
| Fee below threshold | 700.95 | 674.75 | 264.5 | 260.45 |
| Fee at threshold | 658.5 | 664.4 | 265.8 | 268.35 |
| Helper call | 661.3 | 759.3 | 300.5 | 274.95 |
| Loop | 4145.45 | 4227.7 | 1446.5 | 1227.5 |

The busy helper case also rose from 639.05 to 731.9 ns in thread CPU
time. A separate same-process probe alternating 2000-call blocks
stayed within 5% on median wall time for all four cases, as did the
repeat above. The 5% regression target remains unconfirmed under load.

## Path-sensitive Fuel analysis in 3.5

```sh
bin/brownie analyze examples/ledger.brc --explain
bin/brownie prepare examples/ledger.brc --output review --require-proof --input-bytes 261
```

The analyzer tracks unsigned and index intervals for literals, immutable
bindings, input length, repeated fields of the same record, checked
addition, subtraction and multiplication, min/max and unsigned conversions.
Only dominating direct comparisons followed by an unconditional fail or
simple return narrow later expressions. Guards inside bypassable blocks
do not constrain the enclosing path. Mutable registers retain conservative
domains. Arithmetic facts saturate at the analysis domain boundary.
The runtime still traps on overflow and charges the original Fuel 4 costs.

The analyzer takes the maximum of alternative control-flow paths and
summarizes nested loops and earlier callees. It bounds partial spans and
record counts using their endpoints. A bounded while includes one extra
condition check and may include the whole final body in its upper bound.
Unbounded range stops stay unknown. Before 3.10 helper summaries were independent of
call arguments. The analysis may overestimate work.

For ledger.brc the one MiB ceiling previously yielded 8945731 Fuel.
The count guard allows at most 64 four-byte items, so the checksum covers
at most 260 bytes and the full valid packet fits in 261 bytes. The
continuation bound is 2122 including admission. Longer rows can reach
the rejecting prefix with up to 32769 admission units and 37 more units.
The maximum of those bounds is 32806. These are input-dependent limits,
not elapsed times. A local Ubuntu AMD64 comparison with 3.4 found identical
events including offsets and debits for 260 rows, covering zero through
64 items, truncated bodies, bad checksums and padding to one MiB.

The explanation reports the full admission ceiling, the surviving byte
ceiling, the continuation and early bounds, and the recommended Fuel.
A null early bound with no split means no separate prefix was needed.
For each loop, reduction or helper call, nodes report a byte offset,
one-based line, count and local upper cost. Counts are iterations,
while checks, bytes or calls respectively. The loop's cost includes its
nested work. Do not sum nodes. Analysis v2 includes uncalled helpers. V3 reports visited contexts.
UNPROVEN_RANGE and FUEL_LIMIT_EXCEEDED distinguish an unknown estimate
from an estimate above the maximum grant. Neither yields a recommendation.

Use --require-proof on prepare to reject unproven or insufficient draft
budgets. Use it separately on run, stream or pipeline to enforce proof
at approval time for each stage. This flag is an invocation option and
is not persisted in policy/4. Only the trusted host can require it.
The strict plan keeps the approved input ceiling's Fuel bound as its
minimum, including when the caller later lowers its input limit. This
guarantee covers Fuel only. Deadlines, invalid data, revocation and
guest errors remain possible.

The unchanged analysis v1 table returns the refined bound. Query
BC5_EXT_ANALYSIS version 2 with sizeof(bc5_analysis_v2) for explain and
approve_proven. Supply space for descriptor.instructions cost nodes
and read node_count entries. Use BC5_UNKNOWN_BOUND and BC5_OVER_BUDGET
for nonnumeric bounds. Rust exposes Program::explain and
Program::approve_proven. The ordinary approval API remains available.
Previous deployment digests and the original ABI 5 table are unchanged.
When rolling back, restore the previous SDK and recheck budgets for its
more conservative analyzer. Hosts requiring proof must require v2.

## Project setup and review in 3.4

From a writable directory, set cli to the absolute path of bin/brownie.

```sh
"$cli" init checkout
"$cli" prepare checkout/project.json --output review --generation 1
"$cli" analyze review/project.json
```

The directory name must be a rule identifier. The names shipping,
checkout and ledger select bundled rules. Other names create an identity
rule unless --template shipping, checkout or ledger is specified. A
template keeps its original rule name. Neither command overwrites an
existing directory. Prepare also accepts a .brc file and defaults to a
sibling directory with suffix .prepared.

Review the source snapshot, deployment.json, run.json and policy.draft.json
in review/. Check the deployment digest, generation and resource limits.
The policy wrapper cannot authorize execution. Only after approval, the
trusted reviewer may export its policy member as policy.json. For example,
for the reviewed checkout example only, run the following in review/.

```sh
python3 - <<'PY'
import json
with open("policy.draft.json") as src, open("policy.json", "x") as out:
    json.dump(json.load(src)["policy"], out, indent=2)
PY
echo '{"subtotal":31000,"member":true,"coupon":2000}' > row.json
"$cli" run project.json --deployment deployment.json --policy policy.json --run run.json --input row.json
```

The example returns 32000. The draft uses generation 1, a 1000 ms
deadline and the analysis bound by default. Choose --generation and
--deadline-ms for your deployment. Use --input-bytes to limit binary
inputs. The default is 1 MiB. Scalar rows require exactly eight bytes
per parameter. Unknown and over-budget analyses require an explicit
--fuel value within the Fuel 4 limit. A manually chosen budget may trap.
Prepare does not issue approvals, persist generations or change live plans.

## Optional ABI 5 extensions

The original table and the direct bc5_analyze and bc5_execute_mode symbols
remain available. Extension queries require SDK 3.4 or later. For the original extensions use
bc5_query_extension with version 1 and the capacity of the corresponding
table. The header reports version, size and a mask of supported features
using BC5_FEATURE(id). IDs 1, 2 and 3 select analysis, execution mode and
named scalar input respectively. ID 4 adds layout inspection in 3.12. Unknown versions and IDs return
BC5_ARGUMENT. A short buffer returns BC5_LIMIT. No failure writes output.

For the checkout rule, given a live image called image, the following
produces the 24-byte row accepted by the original execute function.

```c
bc5_input_v1 input;
bc5_named_cell cells[] = {
    {{"coupon", BC5_I64}, 2000},
    {{"subtotal", BC5_I64}, 31000},
    {{"member", BC5_BOOL}, 1}
};
uint8_t row[24];
uint32_t status = bc5_query_extension(BC5_EXT_INPUT, 1, sizeof input, &input);
if (!status) status = input.encode(image, cells, 3, row, sizeof row);
```

Check status before consuming the row. Each name and exact type must
occur once. Negative signed values convert directly to uint64_t. The
encoder rejects noncanonical cells. Byte inputs use the existing raw
execution API. See abi5_extensions.c for a complete executable example.

In Rust, given a compiled checkout program and its approved plan,

```rust
let proof = program.analyze(24)?;
let row = program.input()
    .i64("subtotal", 31000)?
    .boolean("member", true)?
    .i64("coupon", 2000)?;
let result = plan.evaluate(&row)?;
```

Proof::bound distinguishes Bounded, Unknown and OverBudget. The builder
borrows its program. Evaluation checks program identity and uses the
approved limits. Existing Plan::execute accepts raw rows and narrower
limits as before. For rollback retain the 3.3 library with its matching
bindings and CLI. Version 4 deployment files need no conversion.

## Run the shipping example

From an extracted SDK, start in a writable directory. Use the absolute
path of bin/brownie for cli and copy examples/shipping.brc and
examples/shipping.json into the working directory.

```sh
"$cli" check shipping.json
"$cli" inspect shipping.json >deployment.json
```

The trusted reviewer checks the source, deployment and limits. For local
testing only, the following example creates a fresh approval after review.
Set DIGEST to the deployment_digest shown by check.

```sh
export DIGEST
python3 - <<'PY'
import json, os
from pathlib import Path
for kind in ('policy', 'run'):
    doc = dict(schema='brownie.'+kind+'/4', deployment_digest=os.environ['DIGEST'],
               generation=1, limits=dict(fuel=100, deadline_ms=500, input_bytes=8))
    if kind == 'policy':
        doc['capabilities'] = []
    Path(kind+'.json').write_text(json.dumps(doc))
PY
printf '%s\n' '{"total":29999}' >row.json
"$cli" run shipping.json --deployment deployment.json --policy policy.json --run run.json --input row.json
```

The expected return value is 3000. The CLI accepts exact JSON objects for
scalars and raw binary files for a sole bytes argument. For a zero-argument
rule supply an empty object. A guest return, explicit fail and execution trap
have different outcome fields. On fail the reason is the name written in
the rule. No value is published on fail or trap. Check outcome as well as
the process exit code. Host errors have nonzero exit status.

## Language and execution

The grammar is in grammar.ebnf. Write zero or more helper functions followed
by one named rule. A helper can call earlier helpers. Recursion and forward
references are rejected. Parameters and results carry explicit types. Names
are ASCII identifiers up to 64 bytes. New bindings are immutable unless
declared with var. There is no local shadowing. Write one statement per line.
Parentheses and brackets allow multiline expressions. A closing brace may
end the last statement. All paths must return or fail.

- Signed and unsigned integers have 8, 16, 32 and 64-bit widths. index is
  unsigned 64-bit. Arithmetic is checked. Use wrap.add or sat.add to change
  addition overflow semantics. An untyped integer literal defaults to i32
  when there is no integer context. Use explicit widening and narrow[T].
- Helpers can use maybe[T] and result[T,E] with scalar payloads. Match arms
  occur in some/none or ok/err order. try propagates the failure variant
  to a helper with the same error type. Entry results are scalars.
- Local arrays require explicit elements. Helper slice[T] and edit[T]
  arguments borrow arrays for one call. Mutable access requires edit at
  the call site. A mutable borrow excludes other view arguments on the
  same binding, even disjoint subranges. Subrange bounds are integer
  constants. Views cannot be returned. Bytes are read-only.
- Use for over an input byte sequence or a half-open index range.
  A while loop requires an integer limit. A true condition past the limit
  traps with error 41. Invalid indexing traps with error 14.
- The compiler accepts at most 65536 source bytes, 128 functions, eight
  arguments per function, 512 local bindings per function, 1024 elements
  per array and 4096 instructions. The compiler reserves fixed instruction capacity.
  The VM sizes its registers from the compiled slot allocation. There is no external
  bytecode loader.

Fuel 4 charges one admission unit plus one per scalar field or started
32-byte input span. Calls cost eight units, division and remainder four,
byte indexing and each binary scalar load two, and other executed instructions one. An insufficient
budget traps before the next debit. The maximum is 16000000 units.
The VM checks the deadline and image revocation every 16 instructions.
The deadline limit is 60000 ms. A bytes argument is limited to 1 MiB.

## Packed binary input in 3.1

Declare up to 64 nonempty layouts before helpers and the rule. Across the
unit at most 512 fields are allowed. Fields follow declaration order without
padding. Use i8 or u8 for a single byte. Wider fields require le or be
after the integer type. Signed fields use two's complement. Hex literals
start with 0x and contain one to sixteen digits. Both decimal and hex
literals use the same type inference.

```text
layout Item {
    quantity: u8
    price: u16le
}

rule subtotal(data: bytes): i64 {
    var total: i64 = 0
    for item in records[Item](data) {
        total += i64(item.quantity) * i64(item.price)
    }
    return total
}
```

Here size[Item] is a compile-time index equal to three. Use index offsets
for read.u16le(data, 1) and for an immutable binding such as
`first := read[Item](data, 0)`. The latter checks the entire layout
immediately, even if no fields are used. Access fields with first.price.
Records are local views. They cannot be passed, returned or mutated.
Use distinct names for the read, records and size operations and local
bindings. An existing local takes precedence over an operation.

records[Item](data[lo..hi]) evaluates the half-open bounds once. Reversed
bounds, out-of-range reads and partial records trap with error 14. The
entire range is validated before entering the body, even when the first
iteration returns. Empty ranges execute zero iterations. The VM keeps
offsets into the original input and decodes only accessed fields. The
span check and each record binding cost one Fuel unit each in addition
to the compiled loop instructions. No ABI or policy schema change is
required. Issue new approvals for changed sources.

The examples/ledger.brc rule checks a big-endian magic number, a version,
an item count, a series of four-byte items and a checksum. The hex input
`46 42 01 02 01 02 2c 01 02 03 0a 00 ca` returns 630.
For rollback retain the 3.0 SDK with its original rules and approvals.
The 3.0 compiler cannot compile the new syntax.

## Structural costs and byte operations in 3.2

Run `bin/brownie analyze examples/checksum.brc --input-bytes 65536`
from an extracted SDK. The ceiling defaults to 1 MiB for bytes and to
the exact encoded width for scalar inputs. Analysis never runs a rule
or grants approval. The optional C function bc5_analyze accepts the
image and ceiling. The ABI 5 table and deployment schema are unchanged.

For bounded programs fuel_upper includes admission, setup, per-iteration
work and exit. A backward edge preserves loop kind and stride or limit.
The analyzer folds inner regions before outer ones and includes earlier
helper costs at each call site. See the 3.5 section for branch, range and
record refinements. An unknown start uses zero as the lower bound.
An unproved stop produces unknown. An upper estimate above 16 million
produces over_budget. Both return a null JSON bound and distinct C
sentinels. Neither status predicts failure on a particular row.
Loop and operation counts include all helpers, even unused ones.

Use a bytes parameter or its half-open subrange as a span. Both bounds
must be index expressions. The compiler emits typed instructions directly
for the following operations. Existing scalar loops remain scalar.

| Expression | Result |
| --- | --- |
| `sum(i32, data)` or `sum(i64, data)` | Byte sum, zero for empty input |
| `min(data)`, `max(data)` | u8, trap 14 for empty input |
| `count(data, 7)` | index number of matching bytes |
| `find(data, 7)` | First relative index or span length if absent |
| `all_equal(data, 7)` | bool, true for empty input |
| `equal(data[0..4], data[4..8])` | bool, false for differing lengths |
| `sum(i64, records[Item](data).price)` | Originally u16le or u16be in two- or four-byte records, extended in 3.12 |

A partial record or invalid range traps with error 14. Existing helper
names take precedence. Each reduction costs one instruction plus an
atomic debit of one unit per byte of the first span, even on early
matches. Span construction and bound expressions cost their own
instructions. The 1 MiB input cap keeps byte sums within i32 and the
supported field sums within i64. Bulk operations poll cancellation and
deadline every 256 bytes in addition to the VM instruction checks.

The Fairy VM selects scalar below 16 bytes, SSE2 from 16 bytes and AVX2
from 32 bytes on capable CPUs. A fixed-width C codec uses GCC intrinsics.
Only full lanes are loaded. Tails execute in Fairy C. bc5_execute_mode
can constrain the lane width for comparisons. It enforces the same plan,
deadline and fuel checks as normal execution. The Rust binding continues
to use automatic selection. The new symbols are optional for older clients.

The SDK includes abi5_bulk.c. Compile it at the SDK root with
`gcc -O2 -std=c11 -Iinclude abi5_bulk.c -Llib -l:libbrownie.so.5 -o bulk`
and run `LD_LIBRARY_PATH=lib ./bulk --bench`. The timing covers 100 calls
on one prepared plan per mode, with a 64 KiB byte sum. On Ubuntu AMD64,
Intel Core i5-12450H, the median of five per-call averages was 210.8 us
scalar, 42.5 us SSE2, 30.4 us AVX2 and 30.0 us automatic. All used
67590 Fuel. This comparison covers one operation within SDK 3.2.0.
Scheduling and load were uncontrolled. It excludes compilation and CLI I/O.

The ledger example now uses a span sum for its checksum. Reissue its
approval after reviewing the new source digest. For rollback keep the
3.1 source, deployment and SDK together.

## Execution and authoring tools in 3.3

On Linux AMD64 the dispatch record now occupies 24 bytes including a
precomputed price and a verified pair hint. In 3.3 source offsets and constants
had separate PC-indexed arrays. The original 40-byte instruction included
both. Through 3.5 the compiled image still reserved 4096 slots.
From 3.6 through 3.10 each invocation used
25 bytes per instruction plus eight per function for register and return
arrays, before alignment. This includes unused helpers. No shared mutable
scratch state or per-call heap allocator is required.

Comparison plus conditional branch and scalar copy plus return can share
a dispatch. Both PCs remain addressable. If the second debit cannot fit
or a poll falls between the instructions the VM runs them separately.
ABI 5, source identities and Fuel 4 are unchanged. A pipeline now passes
the previous result's native 64-bit value cell directly to the next stage
after the existing type check. Each stage still has its own approval,
budget and outcome.

### Prepared execution measurement

Compile the bundled comparison host in an extracted 3.3 SDK.

```sh
gcc -O2 -std=c11 -Wall -Wextra -Werror -Iinclude abi5_dispatch.c -Llib -l:libbrownie.so.5 -o dispatch
LD_LIBRARY_PATH=lib ./dispatch --bench
```

Repeat with LD_LIBRARY_PATH pointing to the 3.2 SDK lib directory. The
host checks the archived 3.2 Fuel and source offset traces at every budget
from one unit to the last insufficient debit before timing. On Ubuntu
AMD64, Core i5-12450H, these are medians of five alternating runs of
100000 calls per case. The same executable used each SDK's normal ABI
table. Compilation, approval and CLI startup are outside the timed region.

| Prepared case | 3.2.0 ns/call | 3.3.0 ns/call |
| --- | ---: | ---: |
| Shipping total 29999 | 1844.4 | 99.4 |
| Shipping total 30000 | 1815.3 | 87.9 |
| Helper with local result | 1828.6 | 96.9 |
| Nine additions in a range loop | 2214.5 | 472.2 |

These short rules previously initialized full-capacity arrays. The result
does not estimate throughput on large packets. CPU frequency and scheduling
were uncontrolled.

### Source tools

The spec directory includes language.md, grammar.ebnf, five JSON catalogs
and complete examples. Run these commands from the SDK root.

```sh
bin/brownie check examples/checkout.brc --json
bin/brownie explain E1204
bin/brownie fmt examples/checkout.brc
bin/brownie fix examples/checkout.brc
```

Check with --json adds an empty diagnostics list on success. For a compile
error it reports the first diagnostic on stdout and exits 2. Lines and
UTF-8 byte columns start at one. Byte offsets and half-open edit ranges
start at zero. Host input errors use E9000. A fix is offered only if
the edited unit compiles. Supported repairs cover a reversed simple
parameter declaration and a single redundant statement terminator.
Arithmetic policies, type choices and ambiguous edits require review.

Both fmt and fix emit source on stdout and leave files alone. Use a
different output path to avoid shell truncation. The formatter adjusts
indentation, binding and delimiter spacing and preserves line comments.
It passes sources containing a block-comment opener through unchanged.
Formatting can change the deployment digest. Recheck and approve the
reviewed source or retain the previous source and approval for rollback.

### Offline generation benchmark

```sh
python3 -B benchmark.py . --export prompts.jsonl
python3 -B benchmark.py . --reference
python3 -B benchmark.py . --answers answers
```

Each exported JSON line specifies a task ID, prompt and required .brc
filenames. Submit complete source files in the answers directory. The
200 independently scored tasks use 25 combinations per category across
arithmetic, control flow, functions, arrays, records, packets, errors and
two-stage pipelines. Pipeline answers use two files and both intermediate
and final outputs are checked. The runner uses the SDK API and a test-only
local approval with a 100000-unit budget per stage. Use a trusted SDK.

The runner checks signatures, compilation and example-based output or
named rejection against Python oracles. It does not enforce particular
implementation techniques. Cases share templates and are not a hidden
test set. The reference run validates the harness and built-in answers.
It makes no model calls and gives no model accuracy estimate.

## Embedding and file contracts

Include brownie_v5.h and link with -l:libbrownie.so.5. Request revision
5 and sizeof(bc5_api). The descriptor gives the ordered names, types,
rule name and digest. Native scalar input uses one little-endian 64-bit
cell per field with sign extension for signed inputs. Native result bits
use the same representation. Only the trusted host issues approvals.
Revocation covers all plans of the same compiled image through a generation.
Persist revocations in the host across recompilation and process restarts.

The program digest hashes the ASCII prefix
`brownie.program/4|rule/3|pure|fuel/4|` followed by the lowercase hex
SHA-256 of the exact source. The deployment digest hashes the complete
deployment as compact, key-sorted JSON. Project, deployment, policy and
run use revision 4. Only empty capabilities and requires are supported.

The CLI stream command accepts the same flags as run and a regular file
of LE u32 length-prefixed payloads in the native encoding. It publishes
one JSON line per complete row under one deadline. A truncated last row
leaves prior lines intact. Pipeline accepts a trusted brownie.pipeline/2
manifest and --input. Each stage references sibling project, deployment,
policy and run JSON files. Two to eight stages run with exact type matches,
a combined Fuel ceiling and the shortest stage deadline. Fail or trap
stops the chain. SDK 3.13 adds native pipeline and stream handles.
SDK 3.14 adds optional in-process rule routes.

## Migration and rollback

```sh
"$cli" migrate old.brc >candidate.brc
"$cli" check candidate.brc
```

Use a new output path. Migration accepts a limited legacy subset with
module main and one integer or boolean evaluate function. It tokenizes
the old source, rewrites declarations and emits a newly compiled candidate.
Comments are discarded. Input and output are each limited to 4096 bytes.
Review semantics and compare representative rows before issuing new
permissions. Byte rules, multi-file projects and more complex syntax
require manual conversion. Old approvals, Fuel values and handle layouts
are incompatible. For rollback use the original source, approved policy
and matching older binary. No deployment is modified by migration.

### Cross-platform result verification

Run `python3 -B tools/verify-abi5-reference.py build/sdk5 build/sdk5-reference --web`
after building both SDKs and the web companion on Ubuntu. Omit `--web` for
the two Linux libraries. The generated `spec/parity.json` defines ordered
single-request ticks and the field sets. The JSON report compares each target
with native, numbering rows from one, including unsupported rows in that numbering.
Business comparison checks output type, outcome, value, error and reason.
Strict comparison adds Fuel, source byte offset, completed count, commit decision
and generation transition. Local handle numbers can differ. Each replacement must
invalidate the old plan. Unsupported profiles are listed separately.
The verifier fails on strict differences. CLI compare and shadow decisions are unchanged.

## Verified local bundles in 3.40

Use tools/abi5-bundle.py in the source repository to build and verify
a candidate before local activation. See docs/engineering/abi5-bundles.md.
Resolve the current link once per session. Never reuse plans across
activation or rollback. The development SDK links remain independent.

## Offline tick replay in 3.39

Use the Linux CLI on trusted local cases. A plan key identifies a prepared
subdirectory of each root, with reviewed policy.json and a proven bound.
Never pass a draft as approval. Select a case explicitly. Nothing in the
live engine, telemetry or shadow comparison records or promotes candidates.

```json
{"schema":"brownie.tick/1","fuel":"10","steps":[
  {"plan":"add","input":"a","cap":5,"previous":null},
  {"plan":"sub","input":"b","cap":5,"previous":"x"}
]}
```

Here both rules take x and dx. The separate inputs.json can contain
`{"a":{"x":10,"dx":3},"b":{"dx":2}}`. A non-null previous field takes
the preceding staged return value. For a bytes argument use an object
such as `{"hex":"4642010089"}`. Use exact JSON integers for scalar inputs.
Input keys are opaque references. Each case supports 1–4096 steps and
up to 256 plans. Case and input documents are limited to 8 MiB each.

```sh
brownie tick-record tick.json active --observed observed.json > case.json
brownie tick-replay case.json active candidate --inputs inputs.json
```

The first command binds a trusted host report to the supplied active
plans without running the tick. Supply the exact plan snapshots used by
the host. For a new offline baseline, replace --observed observed.json
with --inputs inputs.json to execute once and bind the selected input digest.
Store stdout privately. It includes approval metadata, reference names,
output values on commit and diagnostics. Outputs can disclose input data.
No input payload is included. Use fresh output paths.

Example observed report for a budget stop after one successful row:

```json
{"stop":"deferred","index":1,"spent":5,"unknown":false,"committed":false,
 "error":0,"reason":null,"offset":null,"values":[]}
```

Index is zero-based, or the step count for complete. Use decimal strings
for total Fuel, recorded generation and integer outputs. Boolean outputs
stay boolean. Steps use unsigned 32-bit caps. A fail or trap preserves the
guest code and byte offset. A host failure records status and whether
additional Fuel is unknown. A deadline can have a null index. It is an
observation only. The verifier never attempts to reproduce wall time.

Replay checks active metadata and observation before running the candidate.
Missing inputs, changed inputs and incomparable cases are distinct from
an equal result. Compare the first stopping stage, output values, failure,
source location and confirmed Fuel. Execution is sequential and in memory.
It does not recreate concurrent host state, external effects or Worker timing.

### First differing step in 3.48

```sh
brownie tick-replay case.json active candidate --inputs inputs.json --trace
```

The optional brownie.tick-trace/1 report compares the same two offline
executions used for classification. It performs no extra run. The v1
record and unflagged output stay unchanged. The observed field is the
recorded summary. Version 1 does not establish how it was captured.
Only the active and candidate executions supply step data.

Check trace.first_difference (zero-based index and plan key) even when
classification is equal. Different intermediate returns can lead to the
same failure. Changes list all differing fields per step, including Fuel,
error code, failure reason and source byte offset. The previous field names
the argument fed by the preceding return. Summary_changes also identifies
a moved stop and total Fuel changes. Each side stops independently.
The half-open comparable interval includes only guest events from both
sides. A deferred or host stop can be the first difference at its end.
A null interval means comparison was unavailable. No candidate runs
when the active observation cannot be reproduced.

Trace mode omits input payloads and returned values by default. Add
`--show-values` only to disclose changed values and committed outputs.
Integer results are decimal strings. Protect the output and original
case files, which can contain plan metadata and diagnostics.

### Offline candidate approval

Run the packaged CLI against immutable prepared directories and trusted ABI 5
SDKs. The first command compares rules in one engine. The second compares
two engines in separate processes with identical rules and a common driver.

```sh
brownie tick-replay --suite suite.json active candidate
brownie tick-replay --suite suite.json active active --active-sdk old --candidate-sdk new
```

```json
{
  "schema": "brownie.tick-suite/1",
  "required_targets": ["native"],
  "cases": [
    {"id":"move","case":"case.json","inputs":"inputs.json","required":true,
     "expected":[],"max_fuel_delta":0}
  ]
}
```

Use unique IDs and sibling JSON files. Include at least one required case.
An SDK path selects a prefix or a bundle containing native and reference
prefixes. The default is the invoking prefix. Require both targets with
`["native","reference"]` and a bundle. Other targets, including web, count
as unavailable. Suite approval does not certify browser behavior.

Expected changes must exactly match the set of changed fields. For example,
`["0.value","1.value"]` permits a changed return at each of the first two
steps. Step fields are outcome, value, error, reason and offset. Summary
fields are stop, index, error, reason, offset, unknown and committed. The
absolute Fuel allowance applies to each shared step and the total separately.
Field allowances permit any new value for that field. To require specific
results, review the candidate independently with tick-replay --trace and
pin the optional candidate_digest from the report. It covers the candidate
summary and its entire event sequence, including values and Fuel.

The brownie.tick-suite-report/1 denominator counts every case on every
required target. Exit 0 requires all mandatory rows to match. Exit 3 includes
the first blocker. Unreproduced observations, input gaps, deferred work,
deadlines and unavailable targets cannot satisfy mandatory rows. Optional
cases still contribute to counts. Invalid suite requests exit 2. Plans are
shared within each evaluator by source and prepared documents, including
approval generation, ranges and limits.

The report binds the suite, allowances, loaded case and input files, rules,
driver and checked engine receipts. Its sha256 covers the object without
that field using Python json.dumps with sorted keys, ASCII escaping and
compact separators, encoded as UTF-8. Protect the report like its inputs.
Hashes identify evidence and do not authenticate it. No live route, shadow
or SDK pointer changes during replay.

## Read-only Worker snapshot check in 3.57

Run `brownie preflight prepared --target typed-worker --snapshot request.json --json`.
Each key names a direct prepared subdirectory with a reviewed policy.json.
Supply the exact generation and deployment_digest from its reviewed run.
For example, replace the digest below with the one for prepared/move.

```json
{
  "schema":"brownie.worker-snapshot/1", "generation":1, "mode":"session",
  "plans":[{"key":"move","generation":5,"deployment_digest":"REPLACE_WITH_REVIEWED_DIGEST"}],
  "steps":[{"key":"move","snapshot":1,"generation":5,"args":[10,-3],"cap":5}],
  "tickFuel":"5", "tickTimeoutMs":500
}
```

Use JSON numbers for i32, booleans for bool, canonical decimal strings
for i64, u64 and tickFuel, and a single argument such as {"hex":"0041"}
for bytes. Convert wide strings to BigInt and hex to Uint8Array before
Worker execution. Snapshot and plan generations are positive safe integers.
Optional step snapshot and generation must match. Outside linked mode, omit previous or use null.

Modes rows and batch take one plan and per-row grants. Omit tickFuel and
cap. Modes fuelBatch, session and linked require tickFuel and allow u32 step caps.
Session and linked accept two plans. All modes except rows require tickTimeoutMs.
See spec/targets.json and the _modes entry in spec/target-matrix.json for
limits and replay support. Payload sizes exclude the message envelope.
Rows has no combined transfer buffer. Typed replay requires fuelBatch, session or linked and a representable observation.
Movement add/sub replay is a separate interface.

The preflight/2 response includes plan metadata, limits and the first
violation in input order. An invalid snapshot or unused plan has no step
index. Exit 3 indicates incompatibility and 2 indicates a document or
command error. The check never authorizes or executes a rule. A compatible
request can still defer for insufficient Fuel, fail a rule or time out.
Without --snapshot the original single-directory preflight/1 is unchanged.
Pair examples/worker-example.mjs with the matching web SDK typed-client.mjs.

## 3.58 · Worker diagnostics and wide integers

The preflight/2 plan summary now represents i64 and u64 range endpoints
as canonical decimal strings, including small endpoints. Unsafe plan
generations remain incompatible and are shown as strings without rounding.
Native preparation and policy formats are unchanged.

Use `brownie explain E9102` for a Worker trap. Codes E9101 through E9108
are listed in spec/diagnostics.json. Runtime codes are separate from raw
engine error numbers and compiler diagnostics. Offsets are byte positions
in the exact approved source. Format during authoring only. Reprepare
and review after any source edit.

## 3.59 · Replay a selected typed Worker tick

Use recordWorkerTick from the matching web SDK for a new, explicitly
selected request. Store tick, observed, bindings and optional inputs
in separate private files. The active and candidate roots contain
reviewed prepared directories named by plan key. Keep the exact active
sources, policies and run grants. Run the following commands on fresh
output paths.

```sh
brownie tick-record tick.json active --observed observed.json --bindings bindings.json --inputs inputs.json > case.json
brownie tick-replay case.json active candidate --inputs inputs.json --trace
```

With --observed, --inputs now binds the selected input digest without
executing guest code. Omitting --inputs keeps the legacy null digest and
cannot detect a change that leaves the observed result intact. --bindings
checks the recorded generation, deployment digest, run limits, proof bound
and ranges against each referenced active plan. A mismatch requires review.
No additional fields belong in brownie.tick/1 or its observation.

For i64 and u64 fields only, the CLI accepts canonical decimal strings as
well as existing exact integers. Digest checks cover the original JSON
representation. Keep bytes in a single hex field. A missing input or
changed digest prevents replay. Check reproduced before interpreting
trace.first_difference and trace.changes. Only --trace --show-values
includes values in the trace. A deferred step has no guest event, and
a terminated Worker has no deterministic replay. Preserve its diagnostics
separately. Never rerun a live tick to obtain a recording.

## Strict replacement profile

In 3.69 use [linked recordings](../engineering/abi5-web.md#linked-recordings)
with the same tick-record command and original input file described above.
Independent records continue to work. The replay format remains
`brownie.tick-replay/1`. Only the first step must always have null previous.

For a replacement review, set `"profile":"strict"` at the top of the
`brownie.tick-suite/1` suite. Each case must include two lowercase 64-digit
hex strings alongside its normal fields.

- Pin `input_digest` from the reviewed case recorded with `--inputs`.
  Both the case and the supplied referenced rows must match this pin.
- Pin `candidate_digest` from an independently reviewed comparison of
  the intended candidate summary and event sequence. Do not copy a failing
  run's digest into the approval policy automatically.

Run `brownie tick-replay --suite suite.json active candidate`. Missing pins
invalidate the request (exit 2). A required mismatch blocks eligibility
(exit 3). Mark replacement checks required. Leave expected empty and
max_fuel_delta zero to require identical behavior. An equal final stop can
still conceal a changed intermediate return. Inspect first_difference,
changes and max_fuel_delta on the result row. The trace_source field
identifies offline reconstruction. The Worker did not publish hidden values.
No required deadline or deferred tick qualifies. Omitting profile retains
the original suite rules for prior consumers.

## 3.68 · Experimental linked Worker steps

Use `preflight --target typed-worker --snapshot request.json` with mode
`linked` to check the static inputs and adjacent output types. The
[linked session example](../engineering/abi5-web.md#linked-worker-steps)
uses one budget and publishes results only after the whole tick succeeds.
The native C ABI and the independent session mode remain unchanged.

## 3.67 · Two-plan Worker preparation

See the [two-plan preparation study](../engineering/abi5-367-preparation.md)
for the module lifecycle, isolation checks and paired measurements.
Plan approval, mutable state and linear memory remain separate.

## 3.66 · Packed Worker results

The [browser SDK](../engineering/abi5-web.md#packed-worker-results) supports
transferring large successful shared-budget replies as a single buffer.
The host reconstructs the ordinary public events. ABI 5, the Fuel model
and partial-failure rules are unchanged.

## 3.65 · Fixed-width Worker staging

See the [paired benchmark](../engineering/abi5-365-staging.md) for the
tested fixed-width input path and adoption decision. The Worker packet
layout, approval model and Fuel accounting remain unchanged.

## 3.64 · Single Worker profiling

Run the [diagnostic benchmark](../engineering/abi5-web.md#single-worker-profiling)
against a staged native and web SDK. The timing probes are served in memory
by the local benchmark only. SDK calls, approval and Fuel are unchanged.

## 3.63 · Shared Fuel forecast

Add `--forecast-fuel` to a typed Worker snapshot preflight for fuelBatch,
session or linked. The [forecast](../engineering/abi5-web.md#shared-fuel-forecast)
uses proven bounds without executing any rule. It never grants approval,
changes a budget or predicts the amount actually charged.

## 3.62 · Typed Worker input builders

Add `--emit-worker calls.mjs` to a successful typed Worker snapshot preflight
to create calls.mjs and calls.d.mts. Place both beside the web SDK modules
in your application. Existing files are preserved. See the
[Worker example](../engineering/abi5-web.md#generated-inputs) for binding
the generated factory to the current approval.

## 3.61 · Worker request limits

The [typed Worker contract](../engineering/abi5-web.md#361--shared-typed-worker-limits)
now drives preflight, packing, decoding and recording. Regenerate with
`python3 -B tools/abi5/contracts.py --write` after editing the source
contracts. The ABI, Fuel model and packet layouts are unchanged.

## 3.60 · SDK handoff

The native and reference SDKs include the shared sprite_batch_v2.json in
examples, Worker types and the snapshot, binding and diagnostic schemas
in schemas/v5. The matching browser archive includes the same schemas
at its root. These schemas describe document shape. Preflight and the
runtime enforce the reviewed signature, limits, reference identity and
exact integer bounds. For an older SDK require explicit support for the
selected budget mode before issuing any request. Rollback requires fresh
approval and must never resume or downgrade an interrupted shared tick.
