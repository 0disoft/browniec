# Brownie C SDK 2.5.0 on Linux AMD64

This development SDK targets trusted hosts evaluating pure integer and read-only
byte rules. Install it under its own prefix. The root CLI stays at 0.73 and
the [ABI 3 SDK](abi3.md) stays at 1.59.0.

## Build and verify

Follow [toolchain setup](../engineering/toolchain-setup.md#linux-amd64)
for Fairy C 2.102.0. Both builds print the build directory first.
The verifier uses GCC, Rust, Python jsonschema and referencing.

```sh
mkdir -p build
python3 -B tools/build-abi3.py --abi 3 --optimized >build/old.log
python3 -B tools/build-abi3.py --abi 4 --optimized >build/new.log
old="$(head -1 build/old.log)/sdk"
sdk="$(head -1 build/new.log)/sdk"
python3 -B tools/verify-abi3.py "$old"
/usr/bin/python3 -B tools/verify-abi4.py "$sdk" --previous "$old"
```

Check receipt.json for the target, version, ABI, compiler revision, Fairy
source digest and library SHA-256. Link with `-I"$sdk/include" -L"$sdk/lib"
-l:libbrownie.so.4` and make that library visible to the loader. The sole
function export is bc_get_api_v4. Pass revision 4 and sizeof(bc4_api), check
the status, returned size and feature bits. See the [C API](../../include/brownie_v4.h),
[host example and assertions](../../tests/embed/abi4.c) and
[Rust crate](../../bindings/rust-v4/src/lib.rs). The build shares private
Fairy compiler and VM code with ABI 3. The loader needs no ABI 3 library.

## Rule pipelines in 2.5

Connect two to eight approved plans in order. Open captures all routes
under one lock and retains those generations for the pipeline lifetime.
The plans must share a domain. The first rule accepts any existing input
type. Each later input must match the preceding signed integer result
exactly. A record or byte rule can therefore feed a scalar rule. There
are no implicit width conversions, branches or joins between stages.

Each stage keeps its own approval, proof requirement and per-row Fuel
limit. Allocate at most 16,000,000 units in total across the stage run
limits. The earliest stage deadline applies to the entire pipeline from
open, including pauses. Each stage owns one workspace. The host is
responsible for approving the composition and ordering of rules as well
as the individual deployments.

### Native API

Request bc4_api_25 with sizeof(table) and &table.previous.previous.base.
Check the size and BC4_PIPELINE feature. Pass parallel arrays of plans
or routes and limits to pipeline_open. Use one driver per handle.

- pipeline_execute runs one typed row. pipeline_feed uses the 2.4 frame
  format and consumed count. Drain any pending frame before direct use.
  BC4_NEED_OUTPUT preserves a framed row. Retry a direct call with its input.
- On BC4_OK, report.count includes all executed stages, up to and including
  the first guest trap. report.events holds stage metadata in order.
  report.fuel_used sums their actual costs. The output buffer receives
  only the final value and remains unchanged on any trap or host failure.
  An ordinary negative integer is a value. A trap stops that row and the
  pipeline can accept the next one.
- Use stream_finish at EOF. The existing cancel and release functions
  accept pipelines. Cancellation, expiry and revocation stop publication.
  A drained route keeps its original plan. Reopen to use a newer route.
- Rust Pipeline::open accepts plan references and limits. Use execute,
  execute_record or feed, then finish. PipelineRow exposes value, events
  and fuel_used. Dropping the pipeline releases the retained stages.

### Checkout example

The [pipeline file](../../examples/checkout-pipeline.json) uses the
[pipeline schema](../../schemas/v3/pipeline.schema.json). Each entry names
a project, deployment, policy and run file in the manifest directory.
Treat this manifest as trusted host configuration. Use the CLI with a
writable copy of the SDK examples. Inspect and analyze both stages first.

```sh
cli="$sdk/bin/browniec-sdk"
cp -r "$sdk/examples" checkout
cd checkout
"$cli" inspect record-checkout.json >discount-deployment.json
"$cli" inspect checkout-total.json >total-deployment.json
"$cli" analyze record-checkout.json
"$cli" analyze checkout-total.json
```

Issue discount-policy.json and discount-run.json for the record stage
and total-policy.json and total-run.json for the signed i64 stage.
Follow the approval procedure below with each stage's own digest,
workspace and proven Fuel bound. Use input_bytes 20 and 8 respectively.
The SDK includes no preapproved policies.

```sh
printf '%s\n' '{"subtotal":31000,"member":1,"coupon":2000}' >cart.json
"$cli" pipeline checkout-pipeline.json --input cart.json
```

The coupon reduces 31000 to 29000 and the fixed delivery fee adds 3000.
The CLI reports 32000, per-stage metadata, total Fuel and a null
failed_stage. A trap reports the zero-based failing stage and a null
value. For ordered JSON lines, add --framed and supply a length-prefixed
binary file containing packed records. Earlier completed rows remain
published if a later frame is truncated.

## Framed streams in 2.4

Use a stream when a host receives rows in chunks or needs to publish
one result at a time. A frame contains a little-endian unsigned 32-bit
payload length followed by the exact ABI input bytes. The four header
bytes do not count toward input_bytes. Scalars use signed little-endian
encoding, records use the approved packed field order, and byte rules
accept lengths from zero through input_bytes.

The SDK pins one generation at open and allocates one payload buffer and
one VM workspace. Input chunks can end anywhere, including inside a length.
The stream deadline is absolute from open and includes pauses between calls.
Fuel resets per complete row. The VM evaluates a complete payload at a time.
A single byte payload remains limited to 1 MiB. The stream can carry more
than 64 frames. Hosts control their own I/O timeouts.

### C and Rust

Request bc4_api_24 with sizeof(table) and &table.previous.base. Check the
returned size and BC4_STREAM. The original and 2.1 tables retain their sizes.
Open a plan or route with stream_open. Use a single driver per stream.
Another thread can request cancellation with the base cancel function.

| Feed status | Driver action |
| --- | --- |
| BC4_NEED_INPUT | Advance by consumed and supply more bytes. No result is ready. |
| BC4_NEED_OUTPUT | Advance by consumed. The complete row is retained without charging Fuel. Retry with enough output space and optionally NULL,0 input. |
| BC4_OK | Advance by consumed and handle exactly one result. A guest error leaves the value buffer untouched. Continue with any unconsumed bytes. |
| BC4_DENIED or BC4_BAD_FRAME | Stop. The frame exceeded the allowed length or violated the fixed input width. |
| BC4_CANCELLED, BC4_REVOKED or BC4_DEADLINE | Stop. The current result was discarded. |

At EOF call stream_finish. An empty stream finishes successfully.
BC4_NEED_OUTPUT requires draining the pending row before finishing again.
BC4_TRUNCATED indicates a partial header or payload. Completed rows stay
published. Release the handle after use, including after errors. Rust
Plan::stream returns a Stream with feed, finish and cancel. StreamStep
reports consumed and an optional row containing an optional value and event.

### CLI example

Use the approved byte-sum project and its deployment, policy and run files
from the byte proof example below. The CLI reads regular files in 64 KiB
chunks and writes one JSON object per completed row, starting at index 0.

```sh
python3 - <<'PY'
from pathlib import Path
rows = [bytes([1, 2, 3]), b'', bytes([255])]
Path('frames.bin').write_bytes(b''.join(len(r).to_bytes(4, 'little') + r for r in rows))
PY
"$sdk/bin/browniec-sdk" stream "$sdk/examples/byte-sum.json" \
  --deployment deployment.json --policy policy.json --run run.json --input frames.bin
```

Expected values are 6, 0 and 255. Check the exit code even after receiving
results. A truncated final frame produces a nonzero exit and preserves the
preceding JSON lines. Use batch when a window must publish atomically.

## Single-worker execution in 2.3

A synchronous batch reuses one private invocation and one VM workspace
across its 1–64 rows. Each row starts with a fresh deadline, Fuel budget
and input. Guest traps leave that row's output unchanged. The host stages
all results until the final revocation check under the publication lock.
A route switch cannot mix generations within a batch.

Synchronous call-free record rules with a funded finite proof use the
decoded scalar instructions. A scalar leaf needs no separate VM bank.
For compact byte rules with a funded proof, a batch binds the verified
plan and register bank once. BC4_REFERENCE uses the reference VM.
Unfunded and unknown cases retain the ordinary metered execution paths.
Submit and resume retain their independent snapshots and polling schedule.
The public ABI, Fuel prices, workspace ceilings and digests are unchanged.

### Ubuntu AMD64 measurements

Median nanoseconds per row in 64-row batches on an Intel i5-12450H,
CPU 2, Fairy C 2.88.0, optimized builds. Each clock used seven runs per
version with alternating order. Preparation and warmup are excluded.

| Rule | 2.2 elapsed | 2.3 elapsed | 2.2 thread CPU | 2.3 thread CPU |
| --- | ---: | ---: | ---: | ---: |
| Signed scalar branch | 554 | 356 | 420 | 305 |
| Mixed-width record | 896 | 522 | 704 | 456 |
| Byte index | 467 | 298 | 388 | 248 |
| Byte sum | 2120 | 2002 | 1842 | 1694 |
| General VM with local array | 46823 | 47967 | 39150 | 38361 |

The host had other work running. Elapsed and CPU results diverged for
the general VM, so its performance change is inconclusive. The byte
fixtures mix empty, truncated and valid inputs through 65 bytes. The
results describe these workloads only. Library SHA-256 prefixes were
`f9940103a54c` (2.2) and `e9e2cb9b7c76` (2.3).

To reproduce, set sdk to the unpacked 2.3 SDK and run the same executable
against each library directory. Set BC4_BENCH_CLOCK to CLOCK_THREAD_CPUTIME_ID
at compile time for the separate thread CPU series. Each timed run has
2000 batches after 100 warmups, or 64 after 3 for the general VM.

```sh
gcc -O2 -std=gnu11 -Wall -Wextra -Werror -pthread -DBC4_BENCH \
  -I"$sdk/include" "$sdk/tests/embed/abi4.c" -L"$sdk/lib" -l:libbrownie.so.4 -o bench
LD_LIBRARY_PATH="$sdk/lib" taskset -c 2 ./bench
```

## Byte rule proofs in 2.2

Compile a read-only byte rule once to get a Fuel 3 upper bound for all
lengths through its declared max_length. The bound covers dispatch,
input preparation, admission by started 32-byte spans, accesses, calls
and returns. The entry node includes the setup charge. A shorter policy
limit keeps the same conservative bound. Change the declared maximum
and reapprove the new digest to specialize it.

The [byte sum](../../examples/byte-sum.brc) has a [65-byte limit](../../examples/byte-sum.json).
After building the SDK, try the following commands.

```sh
cli="$sdk/bin/browniec-sdk"
project="$sdk/examples/byte-sum.json"
"$cli" analyze "$project" --trace
"$cli" analyze "$project" --fuel 399073
"$cli" inspect "$project" >deployment.json
```

The example has 23 nodes, a worst case of 399074 units and a single
frame. The second query returns exceeds. Use input_bytes 65 and fuel
399074 for a strict run, with require_proof true in the policy. Pass a
binary file to --input. The sum of bytes 0 through 64 is 2080.

- Check BC4_BYTE_PROOF in the existing ABI 4 table. C analyze and Rust
  Program::analyze return the cached witness. CLI --trace also reports
  maximum_frames, reason and any unresolved node. A finite byte trace
  uses original instruction IDs. Sum cost times visits across nodes to
  recover the bound. Successors describe the cost witness. For a counted
  loop, visits include the final failed comparison and the exit path.
- Compact acyclic rules use the more expensive branch and include every
  call, even when two calls share a callee. A single recognized byte sum
  over input.len also has a finite bound. General VM rules, arbitrary
  loops and composite packet parsers can return unknown. A finite cost
  above the requested budget returns exceeds.
- Strict approval rejects unknown and over-budget plans. Strict runs
  also reject a reduced budget below the bound before execution.
  Proof covers Fuel only. An invalid index can still trap, and deadlines,
  revocation and cancellation still apply. Execution prices, program
  identities and the ABI table sizes are unchanged from 2.1.

## Named record inputs in 2.1

Use one source file with a private main::evaluate function. Declare one to
eight named i32 or i64 arguments and return one signed i32 or i64. The
compiler records each parameter name (up to 32 bytes), type and position.
The verifier checks the entry registers before any host values are loaded.
Record rules use the scalar block interpreter, proof and Fuel 3 schedule.
A record is one invocation. Nested fields, record outputs, optional fields
and multi-module record entry points are outside this profile.

The [checkout example](../../examples/record-checkout.brc) applies a coupon
to member purchases of at least 30000. Its [project](../../examples/record-checkout.json)
lists the ordered signature as `["subtotal:i64","member:i32","coupon:i64"]`.
Run these commands after the build above in a fresh working directory with
the absolute SDK path in `sdk`.

```sh
cli="$sdk/bin/browniec-sdk"
project="$sdk/examples/record-checkout.json"
"$cli" inspect "$project" >deployment.json
"$cli" analyze "$project"
printf '%s\n' '{"member":1,"coupon":3000,"subtotal":30000}' >row.json
# Issue policy.json and run.json as described below, with input_bytes 20.
"$cli" run "$project" --deployment deployment.json --policy policy.json --run run.json --input row.json
```

The expected value is 27000. JSON key order is immaterial. Supply exactly
one signed integer per field. The CLI rejects booleans, duplicates,
unknown keys, missing keys, overflow and mismatched declarations. A
source change requires a new approval. The record artifact hashes the
ASCII prefix `brownie.record/1|packed-le|main::evaluate|pure|fuel/3|`
followed by the lowercase source SHA-256 hex before applying the ABI 4
program digest domain. A route also compares field names, order and types.

C hosts request `bc4_api_21` with `bc_get_api_v4(4, sizeof table, &table.base)`.
Check status, returned size and BC4_RECORD_INPUT before calling layout.
The 2.0 base table retains its size. Compile with BC4_RECORD, the result
type, exact packed byte width and BC4_SOURCE. Check the layout against
the host schema before binding inputs. The first zero type ends the field
list if fewer than eight slots are in use. Pack signed little-endian
fields consecutively without native struct padding. The example uses
offsets 0, 8 and 12. The C host owns the meaning of these bytes.
Submit snapshots them into registers before returning. Execute and batch
accept the same layout. Rust exposes Signature::record, Program::layout
and Plan methods execute_record, submit_record and batch_records.
Use the matching 2.1 library for the new binding. Retain the 2.0 SDK and
its original approved rules for rollback.

## Migrate and roll back

Keep the previous executable, original sources, project, deployment, policy
and run file together. From a directory with an existing pure project/1 or
project/2 and its relative source files, use a fresh name for each output.

```sh
cli="$sdk/bin/browniec-sdk"
"$cli" migrate old.json >candidate.json
"$cli" inspect candidate.json >deployment.json
"$cli" analyze candidate.json
"$cli" review candidate.json revised.json >review.json
```

Review compares two project/3 source snapshots. Inspect each candidate to
check compilation. Migration creates only a project. Recompute the budget,
review the new identity and issue a fresh policy and run request using the
[version 3 schemas](../../schemas/v3). For example, a policy for a proven
i32 rule can use the following shape. Replace the digest and workspace
with analyze output. Choose an approved generation, deadline and fuel bound.

```json
{
  "schema": "brownie.policy/3",
  "deployment_digest": "<64 lowercase hex characters>",
  "generation": 1,
  "capabilities": [],
  "require_proof": true,
  "limits": {"fuel": 1000, "deadline_ms": 500, "input_bytes": 4, "workspace_bytes": 65536}
}
```

For run.json use brownie.run/3, the same deployment_digest and generation,
and limits containing only fuel, deadline_ms and input_bytes, each within
policy. Pass a decimal integer or the path to a binary input file.

```sh
"$cli" run candidate.json --deployment deployment.json --policy policy.json --run run.json --input 29999
```

The native digest is the program_digest. It hashes the ASCII domain
`brownie.deployment/3|typed/1|pure|fuel/3|` followed by the prior framed
program digest in lowercase hex. File approvals separately bind the full
deployment using SHA-256 of sorted compact JSON. Only the trusted host can
issue approvals. The CLI creates a fresh domain per run. Persist revocations
in the host and restore them before admitting plans in a new domain.
For rollback, drain or cancel new invocations and direct traffic back to
the retained ABI 3 host after checking that its approval remains valid.
Never reuse policy files, handle values or fuel measurements across ABIs.

## Execution and limits

- Accept i32 to i32 and i64 to i64, including framed scalar projects
  (same member encoding as bc3_api.compile_project), named record inputs, and one read-only
  byte slice up to 1 MiB to i32. Single-source entry is main::evaluate.
  Supply signed little-endian integer buffers and zero reserved fields.
- Compile once, describe the signature and workspace, then analyze with
  NULL and zero capacity before allocating nodes. Follow node IDs, not
  array positions. BC4_NO_NODE is the missing edge. Reasons 0 through 3
  mean finite, cycle, proof limit and unsupported. See [byte proof limits](#byte-rule-proofs-in-22).
  Strict approval requires a proven bound covered by the actual run.
- Fuel 3 charges one per scalar block plus operations (call 8, division
  and remainder 4, other operations 1 each). Blocks have at most 16
  instructions. Byte admission charges one per started 32 bytes plus two
  entry units in addition to the verified VM work. Byte operation prices
  retain the existing model. Fuel is capped at 16 million per row.
- The domain retains a revocation watermark per program digest even after
  recompilation. Routes start at epoch 1. Replacement checks epoch, domain,
  signature, proof requirements and increasing generation for the same
  program. Choose drain or revoke-old. Invocations pin the accepted plan.
- Execute borrows input until return. Submit snapshots input. Resume on
  any thread with one active driver. A yield or short buffer preserves the
  original deadline (up to 60 seconds). Byte execution schedules one whole
  row with internal stop checks. Cancel requests a stop. Resume to observe
  it or release the invocation after all active calls return.
- Batch accepts 1–64 rows with the same per-row limits. Host failure
  publishes no batch results. Guest traps publish metadata and leave
  the corresponding value buffer untouched. Release each owned handle once.
- The public proof buffer is variable length. The private compiler still
  has a 4096-byte source limit and 256 instruction slots. Workspace covers
  the invocation, VM bank, planned scratch and input copy. It excludes
  compiler storage, process memory, allocator overhead and host buffers.
  ABI 3 bulk scheduling and tuning remain available through the old SDK.
  No throughput improvement is assumed.
