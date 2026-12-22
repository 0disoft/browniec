# Brownie C 3.69.0 experimental browser SDK

This separate Ubuntu build runs trusted `move_x(x: i32, dx: i32): i32`
and typed scalar and byte-input source in a browser. Each module contains the compiler,
verifier, Fuel analysis and VM. There are no Wasm imports. No bytecode loader or guest file,
network or GPU API is provided. The existing Linux ABI 5 SDK is unchanged.
This does not expose arbitrary Linux plans or the entire ABI 5 API in JS.

## Linked Worker steps

In 3.68 the experimental `linked` mode forwards one successful scalar
to a named input of the immediately following step. For a prepared
move_x plan keyed by move, this tick returns 7 and 12.

```js
import {requireWorkerMode} from "./worker-compat.mjs";
import {forecastLinkedFuel} from "./typed-client.mjs";

requireWorkerMode(targets, "linked");
const steps = [
    {key:"move", args:[10,-3]},
    {key:"move", previous:"x", args:[5]}
];
const options = {tickFuel:10n, tickTimeoutMs:1000};
const forecast = forecastLinkedFuel(snapshot, steps, options);
const report = await session.tickLinked(snapshot, steps, options);
if (report.committed) publish(report.events);
```

Omit the named field from args, keeping the other arguments in signature
order. Use a full row for a step with no link. The first step cannot link.
Types must match exactly, including signedness. Bytes cannot receive a
scalar. The linked header contains the slot, cap and one-based field index
as little-endian u32 words. Zero means independent. No placeholder travels.
The Worker checks the entire request and static ranges before execution.
The forecast checks links and Fuel bounds without inspecting argument values.

A low cap or remaining budget defers the step. Otherwise a forwarded value
outside policy stops before the next VM with denied, error 4 and unknown
false. Only earlier Fuel is charged. Native offline tick-record reports this
same stop as host error 4 with unknown true. Neither path publishes a prefix.
Use mode `linked` with the same steps and decimal tickFuel in CLI snapshot
preflight. Generated builders still construct complete rows. Construct the
linked rows explicitly. Shared module preparation and packed success replies
remain optional. See [linked recordings](#linked-recordings) for 3.69.

Keep the guard pinned when switching SDKs. Require both the linked-session
feature and matching mode declaration. On rollback disable linked requests.
Ordinary tick rejects dependencies and cannot substitute for tickLinked.

## Two-plan module preparation

The default keeps independent loads. With a verified SDK that advertises
`shared-module` in targets.json web_features, opt in during preparation.

```js
const snapshot = await session.prepare({generation, plans, shareModule: true});
```

A pair of approved rules can share one fetch and inspection of scalar.wasm
within a new Worker. Both plans get separate Wasm instances, linear memories
and execution state. A failed candidate is discarded. No compiled module is
cached across Workers, approvals or SDK directories. The single-plan and
direct scalar APIs still create a fresh instance on each load.
See the [preparation measurements](abi5-367-preparation.md).

## Packed Worker results

In 3.66, opt in with `packedResults: true` on a shared-budget batch
or a plan session. Check for `packed-results` in the selected SDK's
targets.json web_features before requesting this transport. Keep the
client and Worker modules from the same immutable directory.

```js
const options = {tickFuel: 50000n, tickTimeoutMs: 1000, packedResults: true};
const result = await worker.tickMany(plan, rows, {...options, batch: true});
const mixed = await session.tick(snapshot, steps, options);
```

At 256 steps or more a fully successful tick transfers a versioned
ArrayBuffer. A 20-byte little-endian record contains a slot/type word,
Fuel, source offset and the eight-byte scalar value. The envelope binds
the plan generations, session generation where applicable and total spend.
The host validates the reply and returns the existing event objects.
Small requests, independent grants and non-committed replies retain their
existing transport. No partial prefix, retry or new Fuel charge is introduced.
See the [paired measurements](abi5-366-results.md) for the selection decision.

## Single Worker profiling

For a staged 3.64 SDK, run the following command from the repository root
with Playwright and Chrome installed. Keep both SDK directories immutable.

```sh
taskset -c 0,2,4,6 node tools/web/measure-ticks.cjs build/v364-stage4 --profile > ticks.jsonl
```

The local server serves normal assets and a separate in-memory diagnostic
variant. Five paired rounds alternate their order. Each uses fresh approvals,
one first tick, then 100 measured requests. The profile covers fuelBatch and
session with same, alternating (session only), middle trap and 9-byte ledger
inputs at 1, 100, 1000 and 4096 steps. The default benchmark remains separate.

Compare p95 with probes disabled. Phase means cover host packing, Worker
decode, cell staging, Wasm call, event reads, shared budget and result
assembly, synchronous reply posting, and host checks. The signed remainder
includes transport, scheduling and unassigned overhead. Each clock is local.
See [the measured results](abi5-364-profile.md) for limitations.

## Shared Fuel forecast

Use a reviewed fuelBatch, session or linked snapshot with the optional 3.63 flag.

```sh
brownie preflight ./prepared --target typed-worker --snapshot request.json --forecast-fuel --json
```

Read `fuel_forecast` in the response. In JavaScript the same report is
returned synchronously by the following calls for equivalent plans.

```js
import {forecastFuel} from "./typed-client.mjs";

const batch = forecastFuel(plan, 2, {tickFuel:9n, caps:[5,5]});
const mixed = forecastFuel(snapshot, steps, {tickFuel:100n});
```

Pass the current prepared plan and row count, or the session snapshot and
ordered steps. The JS helper examines metadata only. It cannot verify
current approval, argument values or packet sizes. Recompute after changes.
The CLI still checks the full snapshot. Independent row budgets are excluded.

- `tick_fuel`, `required_upper` and `prefix_upper` are unsigned decimal strings.
  The upper sum includes all steps, assuming earlier steps return.
- `first_local_limit` identifies the first cap or run grant below that step's
  proven bound. Increasing the shared budget alone cannot resolve it. An
  insufficient run grant still fails preflight and prevents approval.
- `first_budget_pressure` marks the first prefix whose upper sum exceeds the
  budget. If `certain_if_reached` is true, that step alone exceeds the whole
  budget. Otherwise a shorter earlier branch may leave enough Fuel.
- Each marker is null when absent. Indices start at zero. Single-plan keys
  are null. Markers are independent, even if an earlier stop prevents reaching
  a later step. Neither marker predicts traps, deadlines or actual spend.

For two steps bounded at 5 each with a budget of 9, the upper sum is 10
and pressure starts at index 1. Use the execution report for actual charges.
No forecast changes admission or retries a request.

## Generated inputs

In 3.62 the CLI can generate a JavaScript factory and a TypeScript declaration
from the reviewed plans of a compatible snapshot. Run this in a writable
application directory containing a copy of the web SDK, including
typed-inputs.mjs and typed-client.d.mts. Keep the SDK installation immutable.

```sh
brownie preflight ./prepared --target typed-worker --snapshot request.json --emit-worker calls.mjs --json
```

Both calls.mjs and calls.d.mts must be new files. Incompatible requests
produce no bindings. The generated module contains signatures and digests,
without request values, grants or generation numbers. Approval is still required.
For a session snapshot with keys move and checkout, use the reviewed bundles
from the same prepared directories.

```js
import {bind} from "./calls.mjs";
import {TypedPlanSession} from "./typed-client.mjs";

export async function run(move, checkout, generation, tickFuel) {
    const worker = new TypedPlanSession();
    try {
        const snapshot = await worker.prepare({generation, plans:[
            {key:"move",bundle:move}, {key:"checkout",bundle:checkout}
        ]});
        const step = bind(worker);
        return await worker.tick(snapshot, [
            step("move",10,-3), step("checkout",30000n,true,5000n)
        ], {tickFuel,tickTimeoutMs:1000});
    } finally { worker.close(); }
}
```

For rows, batch and fuelBatch, bind a prepared TypedWorker. The factory
returns an argument tuple for tick or tickMany. For example, with key
ledger, use `bind(worker)("ledger", packet)` with a fixed Uint8Array.
The byte view shares the caller's storage until submitted. Use bigint
for i64 and u64. Integer widths, policy ranges and packet sizes are checked
when constructing inputs. Rebind after approval or recovery and regenerate
after a deployment change. Existing direct calls remain supported.

## 3.61 · Shared typed Worker limits

The CLI reads execution_modes from spec/targets.json. The same declarations
generate immutable JavaScript limits in worker-compat.mjs for the client,
Worker decoder and replay recorder. Scalar width comes from contract.json.
Ship worker-compat.mjs alongside the typed modules, and keep the host's
own guard pinned across switches. A declared mode must match the host's
limits, budget and packet layout. Legacy targets without mode declarations
retain only the rows and batch fallback described below.

| Mode | Plans | Budget | Step header | Additional packet header |
|---|---:|---|---:|---:|
| rows | 1 | row | 0 | 0 |
| batch | 1 | row | 0 | 8 |
| fuelBatch | 1 | tick | 8 | 8 |
| session | 2 | tick | 8 | 4 |
| linked | 2 | tick | 12 | 4 |

Sizes are in bytes. Each scalar occupies eight bytes. Packed requests
include all headers in the 1 MiB limit. All modes accept 1–4096 steps.
Preflight remains advisory. Both endpoints validate packed requests.

## 3.60 · Verify a handoff before changing Worker versions

Keep worker-compat.mjs in the host. After verifying the selected bundle,
load targets.json from the same immutable directory as the client.
Call `requireWorkerMode(targets, mode)` before dispatch. In particular,
3.50 accepts rows and batch but lacks shared Fuel. Older JavaScript
clients can ignore unknown options. Refuse fuelBatch, session or linked before
calling an older client. Do not retry as an ordinary batch. On rollback
prepare compatible rules with a new reviewed generation in a fresh Worker
and discard outstanding requests. Retain prior directories until their
pinned sessions close.

The browser root contains the v5 JSON schemas, sprite_batch_v2.json,
typed-client and typed-replay declarations and worker-example.mjs.
Use [the local bundle procedure](abi5-bundles.md) to test extracted files
and rehearse changes without touching the development links.

## Linked recordings

In 3.69 use a matching host guard and opt into recording a new linked
session tick. The guard checks the linked replay declaration, which 3.68
lacks. Keep the guard with the host if you roll back the SDK.

```js
import {requireWorkerMode} from "./worker-compat.mjs";
import {recordWorkerTick} from "./typed-replay.mjs";

requireWorkerMode(targets, "linked");
const capture = await recordWorkerTick(session, snapshot, [
    {key:"move", input:"origin", args:[10,-3]},
    {key:"move", input:"next", previous:"x", args:[5]}
], {linked:true, tickFuel:10n, tickTimeoutMs:500});
```

The tick stores the input references and the previous field name.
Inputs are omitted by default. If authorized, set `includeInputs:true`
to obtain a separate object `{"origin":{"x":10,"dx":-3},"next":{"dx":5}}`.
Keep only the original arguments in the input store. The replay engine
fills x from the preceding result. The Worker reports successful final
values or a stop without any earlier values. A trace reconstructs earlier
steps offline. Keep interrupted diagnostics separate and never run the
request again to obtain an observation. Use the
[strict replacement profile](../embedding/abi5.md#strict-replacement-profile)
for candidate review.

## 3.59 · Selected Worker recordings

Use the optional typed-replay.mjs module for a **new** request. This
explicit API runs one shared-budget tick, never a second attempt. Use
the current TypedWorker plan for one key or a TypedPlanSession snapshot
for one or two keys. Supply distinct opaque input references. Keep the
exact reviewed plan directories under the corresponding keys.

```js
import {recordWorkerTick} from "./typed-replay.mjs";
const capture = await recordWorkerTick(session, snapshot, [
    {key:"move", input:"r0", args:[10,-3]},
    {key:"damage", input:"r1", args:[80,12]}
], {tickFuel:10n, tickTimeoutMs:500, includeInputs:true});
```

Only complete, fail, trap and deferred produce an observed document.
With observed null, consult unavailable and diagnostics. Never invent
an event or retry a denied, cancelled, expired or interrupted request.
Unsupported steps and invalid arguments reject. Ordinary per-row budgets are unsupported. Dependencies require a session
and the explicit linked option.

Keep tick, bindings, observed and diagnostics separate. Inputs are omitted
by default. Explicit includeInputs produces a separate inputs object with
named scalar fields, decimal strings for wide integers and hex for bytes.
Protect all files. Successful observations can reveal private values.
Use the matching native SDK to [bind and compare the recording](../embedding/abi5.md#359--replay-a-selected-typed-worker-tick).
Only offline executions contribute per-step traces. A host observation
never supplies the hidden successful prefix of a stopped tick.

## 3.58 · Typed diagnostics and exact JSON cells

Use cellFromJSON and cellToJSON from typed-client.mjs or brownie.mjs
for scalar cells. JavaScript i64 and u64 cells are BigInts. Their JSON
values are canonical decimal strings, even for zero. Numbers, signs on
zero, leading zeros, fractions, exponents and out-of-range strings are
rejected. Booleans and i32 remain JSON booleans and numbers. A Worker
generation is a positive safe integer, never a wide cell.

```js
import {cellFromJSON, cellToJSON, tickDiagnostics} from "./typed-client.mjs";
const value = cellFromJSON("i64", "9007199254740993");
const wire = JSON.stringify(cellToJSON("i64", value));
const records = tickDiagnostics(snapshot, report, ["row0", "row1"]);
console.log(JSON.stringify(records));
```

Pass the originating snapshot and settled tick report, or error.report
after interruption. For TypedWorker pass its plan and original tick or
tickMany result. The self-contained scalar.mjs exports the same helpers
for direct plans. The helper never executes a tick or logs on its own.
Use only non-sensitive rule names, plan keys, failure labels and opaque
references. Supply a reference for each desired index or omit references.

Each brownie.tick-diagnostic/1 record contains the rule name as rule_id,
optional plan key, plan and snapshot generations, index, input_ref,
cost_model, stop, raw numeric status, diagnostic code, failure reason,
error byte offset and event fuel_used. The spent string is the total
request charge, repeated on successful rows. A known zero is "0".
An unavailable total is null with unknown true, including a legacy batch
stop after a hidden prefix. Unknown locations remain null. Only the stop
is recorded on failure. Source, buffers, arguments and returned values
are excluded. Use the packaged diagnostics.json or brownie explain CODE.
Offsets refer to the approved UTF-8 source. Never reformat it for lookup.

## 3.57 · Check an ordered request before dispatch

See [the snapshot command and request format](../embedding/abi5.md#read-only-worker-snapshot-check-in-357).
Use the matching native SDK for preflight. Its report is a compatibility
check only. The Worker still validates every supplied bundle and request.
The default single-directory check keeps its preflight/1 contract.

The packaged targets.json and target-matrix.json declare modes separately
from per-vector coverage. Consult the verified bundle's Chrome checks for
executed cases. Typed rows and batch use per-row Fuel. fuelBatch, session and linked
share a tick budget. Session and linked support two plans. The optional step
snapshot must equal the active snapshot generation. The step generation
checks the selected plan. Only linked accepts previous-result dependencies.
Only the dedicated movement session has movement replay for fixed add/sub.

Use typed-client.d.mts with ESM or typed-client.d.ts for the same API.
Serve worker-example.mjs alongside typed-client.mjs. The example accepts
the reviewed bundles from the move and damage examples below.

```js
import {TypedPlanSession} from "./typed-client.mjs";
import {runExample} from "./worker-example.mjs";
const session = new TypedPlanSession();
try {
    const result = await runExample(session, moveBundle, damageBundle);
    if (result.committed) console.log(result.events.map(e=>e.value));
} finally { session.close(); }
```

## 3.56 · sprite_batch_v2 integration contract

Use [the shared fixture](../../tests/fixtures/sprite_batch_v2.json) or
sprite_batch_v2.json beside this web SDK. The test host prepares move_x
once and executes x0, y0, x1, y1 with a shared budget of 20 and a cap of
5 per axis. Both TypedWorker.tickMany and TypedPlanSession.tick must match
the packaged native engine. A separate move, damage, move tick covers
interleaved plans.

On complete success encode the four results as signed little-endian
64-bit ABI cells for the external positions adapter. The expected
coordinates are 7, 20, 34, 11. For the frame itself, retain each sprite's
width and height and write x, y, width, height as little-endian i32.
The two rows occupy 32 bytes. A Frames v2 consumer must produce the same
frameHexLE from either the original deltas or the absolute coordinates,
starting from the initial frame in each case.

Set the second x to 2147483647 and its delta to 1 to exercise overflow.
The trap at index 2 spends 14 including the failing step. Do not submit
any positions. The entire pre-tick frame must remain unchanged.

Run the [bundle checks](abi5-bundles.md) on Ubuntu. The Chrome report
records sprite_batch_v2 in the verified manifest. The Brownie P0 checks
require native and browser agreement, shared budgets, interruption and
recovery, and the existing typed and movement paths. They run without a
Fairy example checkout. An optional external check uses a separately
built Fairy Frames v2 example and its positions.mjs adapter.

```sh
node tools/web/verify-sprite-frames.mjs "$candidate/bundle.json" "$frames" "$fairy_example"
```

This checks CPU frame bytes only. The external example and its toolchain
are separate from the compiler pinned for Brownie.

## 3.55 · Stopping and recovering a multi-plan tick

Only a complete, ordered result from the active request and snapshot can
publish events. The total tick deadline includes staging and publication.
The earliest plan deadline also applies from dispatch through publication.
Preparing another snapshot while a tick is active rejects with busy.
A rejected replacement leaves the previous snapshot usable.

A known stop resolves with committed false, the snapshot generation,
zero-based index, key, status, reason, stopping event, spent (BigInt)
and unknown false. The reason is the rule failure name, numeric engine
error or the stop status. No earlier events are returned.

Cancellation, close and revocation reject with AbortError. A deadline
rejects with TimeoutError. Inspect error.report on these interruptions
or a Worker error. Status is cancelled, closed, revoked, timeout or
worker_error. The report contains no events. The key and index are null.
Before dispatch spent is 0n and unknown is false. After dispatch spent
is null and unknown is true because termination can race execution.
Input, stale handle and busy errors remain ordinary rejections.

After an in-flight interruption, discard that tick and its remaining
budget. Call recover() for a new handle only if the session still has
a trusted approval. Recovery sends only that approval. It never resends
steps or resumes the interrupted tick. Revocation and close discard the
approval. Cancellation before dispatch leaves the live Worker usable.

## 3.54 · Ordered ticks across one or two plans

Create one Worker with a private scalar Wasm instance per approved key.
Prepare the move_x_v1.brc and damage_v1.brc examples with the CLI and
supply their reviewed source, deployment, policy and run bundles.

```js
import {TypedPlanSession} from "./brownie.mjs";
const session = new TypedPlanSession();
try {
    const snapshot = await session.prepare({generation:1, plans:[
        {key:"move", bundle:moveBundle}, {key:"damage", bundle:damageBundle}
    ]});
    const result = await session.tick(snapshot, [
        {key:"move", args:[10,-3]}, {key:"damage", args:[80,12], cap:5},
        {key:"move", args:[30,4], previous:null}
    ], {tickTimeoutMs:500, tickFuel:15n});
    if (result.committed) console.log(result.events.map(e=>e.value)); // [7,68,34]
    else console.log(result.key, result.index, result.event.outcome, result.spent);
} finally { session.close(); }
```

Reuse the frozen snapshot handle across ticks. Its positive safe-integer
generation identifies the entire ordered mapping. Increase it when replacing
the mapping. Each plan retains its own deployment digest and generation.
A step may specify generation to check that plan. Keys are unique ASCII
identifiers up to 64 characters. Steps may repeat keys. Inputs are
independent and previous must be omitted or null. Failed preparation
leaves the current snapshot active. After interruption use recover() to
obtain a new handle for future inputs. Never retry a partially executed tick.

One transferred buffer holds 1–4096 steps in order, at most 1 MiB total.
Each step has an 8-byte slot and cap header followed by 8-byte cells or
one u32 length and a packet of at most 65536 bytes. The shared Fuel rules
below apply. The earliest session plan deadline also caps the request.
Reports carry the snapshot generation. Events carry the plan key and
generation. Only complete success publishes the event array.
Two instances reserve 32 MiB of linear memory. Replacement can overlap
two full snapshots (64 MiB), excluding browser and JS allocations.

## 3.53 · Shared Fuel for one typed Worker plan

With an approved move_x plan, run both rows in order in one request.

```js
const result = await session.tickMany(plan, [[10,-3], [30,4]], {
    batch:true, tickTimeoutMs:500, tickFuel:10n, caps:[5,5]
});
if (result.committed) console.log(result.events.map(e=>e.value)); // [7, 34]
else console.log(result.index, result.event.outcome, result.spent);
```

Supply tickFuel as an unsigned 64-bit BigInt. Optional caps must be an
array of one unsigned 32-bit Number per row. Omitted caps use the run
grant. Each call receives the minimum of grant, cap and remaining Fuel.
A valid row below its proven bound stops as deferred without execution.
Only actual Fuel is charged, including a guest failure or trap. A denied
row costs zero. Reports add spent (BigInt) and unknown (false). Only
complete success publishes events. A stop returns the zero-based index
and stopping event. A rejected in-flight request has no trustworthy
balance. Do not reuse that budget or replay inputs.

Use matching client, Worker and Wasm modules. Both endpoints validate
1–4096 rows before execution. The 1 MiB staging limit includes 8 bytes
per step for offset and cap plus 8 bytes per scalar cell or an 8-byte
packet header and the packet body. Packets above 65536 bytes are invalid.
Policy ranges and approved packet lengths are checked in row order.
Omit both tickFuel and caps for the original row budgets and report shape.

## 3.52 · Per-call Fuel limits in direct Wasm

Use `tickCapped(plan, args, cap)` on a direct scalar session. The cap
must be a JavaScript Number integer from 0 to 4,294,967,295. The
uncapped `tick(plan, args)` continues to use the approved Fuel grant.
Serve scalar.mjs and scalar.wasm from the same build. The loader checks
for both new exports and rejects older modules without them.

```js
import {loadScalar} from "./scalar.mjs";
const vm = await loadScalar();
const source = await (await fetch("./checkout.brc")).text();
const plan = vm.prepare(source, {
    rule: "checkout", output: "i64",
    params: [["subtotal","i64"],["member","bool"],["coupon","i64"]]
}, 1000);
if (plan.status) throw Error("checkout approval failed");
const args = [30000n,false,0n];
const short = vm.tickCapped(plan,args,28); // deferred, zero Fuel spent
const ok = vm.tickCapped(plan,args,29); // returns 30000n, spends 18
```

The adapter validates the active plan and inputs, including approved
integer ranges and byte length. Then it takes the smaller of the cap and
the plan grant. If that amount is below the proven bound, the call returns
`outcome: "deferred"` with fuel_used 0 and null value, error, reason and
offset. This is distinct from a denied input or a guest trap. The plan
remains active. Admitted calls use the effective Fuel limit for this call
only. The synchronous VM keeps its logical polling guard. It does not
convert elapsed time to Fuel or change Worker timeouts.

The raw exports `scalar_tick_capped(generation, count, cap)` and
`bytes_tick_capped(generation, size, cap)` accept u32 arguments. Status 8
means deferred and clears all six event words. This host status is separate
from the guest error field. The original two-argument exports remain
available. Shared Worker budgets require version 3.53 or later.

To count VM entries, pass `--verify-fuel` to tools/web/build.py when
building a fresh candidate. The build runs tools/web/verify-fuel-entry.cjs
against a second, disposable Wasm module. Only the uninstrumented module
is packaged. The normal browser verifier checks capped results against
the original calls and verifies that both probe exports are absent.

## Tick Fuel baseline in 3.51

The typed Worker still applies a fresh grant to each row in both modes
of `tickMany`. The whole-tick timeout limits elapsed time. The movement
session already shares Fuel across its ordered operations.

The browser verifier compares both typed modes against independent
native calls with the same source, signatures, inputs and limits.
It compares the single-Worker movement session against native two-row
ticks. A rejected zero-Fuel approval leaves the previous plan usable.
A zero tick budget on an approved plan defers the first row.

| Rule | Proven bound per call | Measured costs | Minimum total for both rows | Second-row guest stop |
|---|---:|---:|---:|---|
| move_x | 5 | 5 + 5 | 10 | overflow trap, 9 spent |
| checkout | 29 | 18 + 21 | 47 | InvalidSubtotal, 26 spent |

For checkout, a total of 39 admits the first row. It leaves 21 units,
below the proven bound of 29 for row two. With 47 units the tick
commits, spends 39 and leaves 8. These numbers apply to the fixed inputs
in `tools/verify_tick_fuel.py`. A failed host call with unknown cost stops
the tick. Only the confirmed prefix is reported and no output is published.

Run these checks from the source checkout against a matching staged bundle.

```sh
python3 -B tools/verify_tick_fuel.py "$candidate/native"
node tools/web/verify.cjs --sdk "$candidate/native" --web-dir "$candidate/web"
```

The Chrome report contains `tickFuelBaseline`. Bundle verification stores
it in `checks.chrome.tick_fuel_baseline`. The expected row and movement
observations in `tests/embed/abi5_fuel_350.json` came from the 3.50.0
bundle on Ubuntu AMD64 with Chrome 159.0.8154.112. The 3.53 checks separately compare shared Worker
results against the native admission, cap and guest stop cases.

## Inclusive integer range policies

Prepare a rule using `--ranges ranges.json`, review the policy in the
host and run preflight. A policy/5 must constrain at least one named i32,
i64 or u64 parameter. For example, a shipping rule can use this ranges.json file.

```json
{"total":{"min":0,"max":50000}}
```

Pass the reviewed policy JSON text as the policy property of the Worker
bundle to reject duplicate keys and fractional or exponent tokens before
conversion. An already parsed policy object must come from a trusted decoder
that enforces unique keys and exact integers. The Worker cannot reconstruct
discarded source tokens. It validates the fields and endpoints again on
recovery. Plan.ranges records the immutable approved constraints.

Wasm proves the bound before activation and checks the same signed limits
before executing each row. A violation returns denied (4) with null value
and Fuel. A batch returns only the first stopping row. Failed approval
leaves the active plan intact. To relax constraints on the current
deployment, review a new generation. No automatic policy downgrade occurs.
Bytes and bool fields cannot have Worker range constraints. Use input_bytes
for byte limits. Invalid Worker approvals reject with outcome denied and
error 4. A denied row does not consume guest Fuel.

### Wide endpoints

Keep integer tokens in native policy/5 JSON and use the original JSON text
when passing the policy to a Worker. Wide integer tokens outside the safe
Number range require JSON.parse reviver source support. Without it, the Worker
rejects these tokens. A trusted host may supply canonical decimal strings
for wide endpoints in the Worker adapter, for example
`{"x":{"min":"9223372036854775808","max":"18446744073709551615"}}`.
That adapter spelling is specific to the browser. The native JSON schema
still requires integers. Do not round-trip wide integers through Number.
The Worker accepts exact BigInt endpoints in trusted objects, normalizes
i64 and u64 limits to BigInt and compares them numerically on replacement.
Use BigInt for direct scalar bounds and for input cells in both modes.
Update scalar.mjs and scalar.wasm together with the Worker and client.
The private range buffer uses a 32-bit index and two 64-bit cells.
Unconstrained parameters retain their normal types.

## 3.44 · Unsigned 64-bit values

Use BigInt for every u64 argument and return value, from 0n through
18446744073709551615n. Negative values, larger values and Numbers are
rejected before execution. The ABI tag is 6. Direct calls and both Worker
modes keep all 64 bits in a little-endian cell. Checked arithmetic can
still trap. For JSON, encode these values as decimal strings explicitly.

Serve typed-cells.mjs alongside typed-client.mjs and typed-batch.mjs.
The direct scalar module embeds the same codec. The movement interface
still expects i32. Worker policy generations remain safe-integer Numbers.

## 3.43 · Ordered typed batches

Serve typed-batch.mjs with both Worker modules. With an approved checkout
plan, opt in to one Worker request for a tick.

```js
const rows = Array.from({length:1000}, () => [30000n, true, 1000n]);
const report = await session.tickMany(plan, rows, {batch:true, tickTimeoutMs:500});
if (report.committed) publish(report.events);
else handleStop(report.index, report.event);
```

Batch mode requires tickTimeoutMs (1–60000) and rejects per-call timeoutMs.
The total deadline includes packing and publication. The run deadline also
caps the single Worker request. Without tickFuel, Fuel resets on each row. The first failed,
trapped or denied row stops execution and discards all earlier results.
Cancellation or timeout in flight terminates the Worker. Recovery does not
replay inputs. Omit batch to retain the original per-row request behavior.

Use 1–4096 rows. The packed input limit is 1 MiB including metadata.
Scalars occupy 8 little-endian bytes each. Binary rows use one pair of
little-endian u32 values (absolute offset and length) followed by a shared
payload area. Each packet is at most 65536 bytes. The sum is checked
before copying packet data. Oversized requests fail locally. Split them
explicitly only if independent commits are acceptable.

The caller retains the original fixed buffers and may reuse them as soon
as tickMany returns its promise. Only the private staging buffer transfers.
The limit excludes caller storage, result objects, JS bookkeeping and the
existing per-row Wasm input area.

## 3.42 · Static compatibility

Before sending a reviewed snapshot to TypedWorker.prepare, run the Linux
SDK preflight command described in the embedding guide. Only the actual
browser checks module loading, memory and Worker availability. A positive
static check never authenticates the snapshot or grants permission.

## 3.41 · Target declarations

Use targets.json and target-matrix.json from this build. The scalar and
TypedWorker interfaces share type and input limits. Only TypedWorker accepts
policy documents. The single Worker supports fixed add and subtract modes.
The matrix describes signature eligibility. See bundle target_verification
for actual vector coverage. Smoke checks do not establish parity.

## 3.40 · Verified bundle sessions

Resolve the local deployment pointer once per session and serve the web
directory at its immutable release URL. Resolve all modules relative to
that URL. Drain or cancel outstanding ticks and close the old Workers.
After activation or rollback, start fresh sessions and approve plans again.
See docs/engineering/abi5-bundles.md for the local operator commands.

## 3.39 · Selected movement tick replay

Import `movementCase` and `movementSources` from `movement-replay.mjs`.
Call the helper only for selected ticks after settlement. Supply the
original operation modes and budget. It returns two JSON objects for the
Linux CLI and performs no storage or retries.

```js
const {tick,observed} = movementCase(["r0","r1"],modes,budget,report,positions);
```

Use the committed positions only for successful ticks. For a timeout,
pass the caught TimeoutError instead of the report. Confirmed spending
is then zero with unknown additional consumption. For a failed rule
only the stopping error is retained. Keep inputs separately under the
references r0 and r1 as objects with x and dx. Dependent rows take x
from the preceding result. Use the exact add and sub strings exported
by movementSources (including newlines) to prepare reviewed Linux
plans in active/add and active/sub with five Fuel. Record with
`brownie tick-record tick.json active --observed observed.json`.
The approval generation belongs to the supplied Linux snapshot. Worker
instance handles are local and never become offline authorizations.
See the Linux SDK guide for tick-replay and candidate comparisons.

## 3.38 · One Worker request per movement tick

Serve `movement-client.mjs` and `movement-worker.mjs` alongside the movement
runtime. Select this mode explicitly. The direct and two-Worker defaults
remain available.

```js
import {createMovement} from "./brownie.mjs";
const game = await createMovement({worker:true, singleWorker:true});
try {
    const x = new Int32Array([10,20,30]);
    const tick = await game.advance(x,new Int32Array([-3,2,1]),
        new Uint8Array([0,1,2]),15,{tickTimeoutMs:100});
    if (tick.stop === "complete") console.log([...x]); // 7,18,19
} finally { game.close(); }
```

One Worker owns two isolated Wasm instances (32 MiB combined linear memory).
No plan or memory address crosses the instance boundary. One advance sends
one snapshot and one Fuel budget. The report's calls field counts internal
VM dispatches. Independent safe runs use batchInto by default here. Pass
grouped:false for scalar dispatch. Operations 2 and 3 read the preceding
staged result. A rule error or Fuel stop returns a report without positions.
Only a complete response before the deadline updates caller positions.
The caller retains the buffers and must reserve positions until settlement.

timeoutMs limits the single execution request (default 1000 ms).
tickTimeoutMs also covers staging. Both accept integers from 1 to 60000.
AbortSignal cancellation during execution, timeout or Worker loss requires
closing and recreating the game. No failed tick is replayed.

## 3.36 · Typed Workers and whole-tick deadlines

Serve the typed runtime with `typed-client.mjs`, `typed-worker.mjs` and
`deadline.mjs` on HTTPS or localhost. Include the deadline helper with
movement too. `brownie.mjs` re-exports TypedWorker and needs typed-client.mjs.
The trusted host supplies reviewed deployment, policy and run documents
from the CLI, plus the exact source string (preserve its UTF-8 bytes).

```js
import {TypedWorker} from "./typed-client.mjs";
const session = new TypedWorker();
try {
    const plan = await session.prepare({source, deployment, policy, run});
    const report = await session.tickMany(plan, [
        [30000n, true, 1000n], [29999n, false, 0n]
    ], {tickTimeoutMs: 50});
    if (report.committed) publish(report.events);
} finally { session.close(); }
```

Use deployment/4, policy/4 or policy/5, and run/4. The host authenticates policy origin.
The Worker checks CLI program and deployment digests, exact signature, empty
capabilities, matching positive safe-integer generation, limits and Fuel proof.
Drafts and unsupported range types are rejected. Prepare bytes
projects with an explicit web limit at most 65,536. Each call uses the run
Fuel and deadline. Approval and recovery default to a 5 s timeout.
Only one operation may be pending. A failed candidate leaves the live
approval intact. A replacement temporarily needs a second Wasm instance.

Use `tick(plan,args,options)` for a single event or `tickMany` for 1–4096
rows. Use [uint8View] per bytes row. Inputs are copied before dispatch.
A guest failure or host denial returns the stopping index and event without
publishing prior rows. The optional tickTimeoutMs (1–60000) covers all rows
including staging. Per-call timeoutMs may shorten the run deadline.
Movement advance accepts the same total option with grouped or individual
calls. Direct synchronous Wasm can check elapsed time before publishing
but cannot be forcibly interrupted.

Cancellation via cancel() or AbortSignal, timeout or Worker loss during
execution rejects the operation. When the plan is lost, recover() reapproves
only the saved bundle and returns a new handle. It never replays a tick.
revoke() discards recovery data and bars that deployment through its approved
generation in this session. close() permanently ends the session.

## 3.35 · Bytes and records

The direct typed session also accepts **one** bytes parameter with an explicit
positive byte limit. The returned scalar can be i32, i64, u64 or bool. Serve
`ledger.brc` alongside the typed module for this example.

```js
import {loadScalar} from "./scalar.mjs";
const vm = await loadScalar();
const source = await (await fetch("./ledger.brc")).text();
const plan = vm.prepare(source, {
    rule: "ledger", params: [["packet","bytes"]], output: "i64"
}, 100000, 261);
if (plan.status) throw Error("ledger approval failed");
const packet = Uint8Array.of(0x46,0x42,1,0,137);
const event = vm.tick(plan,[packet]); // returns 0n for zero records
```

The web limit is `vm.bytesCapacity` (65,536 bytes), independent of the Linux
1 MiB maximum. Each instance reuses the existing 4,096 × 16-byte staging
area within fixed 16 MiB memory with a 4 MiB stack. The verifier exercises
all 65,536 bytes with a sum of 0xff bytes and checks rejection at 65,537.
Approval still requires a Fuel proof for the requested maximum. The VM uses
scalar reductions. A call accepts a fixed, non-shared Uint8Array including
a subarray or an empty view. It copies only the view for synchronous use,
retains no caller buffer and can overwrite staging on the next call.

With a 261-byte ledger grant, 262 bytes produce `outcome: "denied"` and host
code 4 before execution. Offset, reason, value and Fuel are null. With a
512-byte grant the same extra byte after 64 records reaches the rule and
fails with InvalidLength. An empty ledger input reaches Truncated. Guest
failures and traps include the source byte offset and actual Fuel.

## 3.34 · Typed scalar rules

Serve `scalar.mjs`, `scalar.wasm` and the example `checkout.brc` together.
The experimental direct scalar session runs trusted source synchronously.
It has its own fixed 16 MiB memory and 4 MiB stack. Worker recovery and
movement batches still belong to the original movement module.

```js
import {loadScalar} from "./scalar.mjs";
const vm = await loadScalar();
const text = await (await fetch("./checkout.brc")).text();
const plan = vm.prepare(text, {
    rule: "checkout", output: "i64",
    params: [["subtotal","i64"], ["member","bool"], ["coupon","i64"]]
}, 1000);
if (plan.status) throw Error("approval failed: " + plan.status);
const event = vm.tick(plan, [30000n, true, 1000n]);
if (event.outcome === "return") console.log(event.value); // 32000n
```

Use up to eight ordered parameters and one return type. Pass i32 as a signed
32-bit integer Number, i64 and u64 as BigInt, and bool as a boolean.
Each input occupies one little-endian 64-bit cell. No implicit conversions.
The host checks the compiled descriptor and requires a proven bound within
1–16,000,000 Fuel. Source is limited to 65,536 UTF-8 bytes.
Invalid JS arguments throw. Nonzero approval status (1 argument/signature,
2 limit, 3 compile, 4 denied) leaves the prior plan active. Successful
replacement invalidates it. Pass the actual plan object to its own session.
A tick returns outcome, output type, typed value (null on fail/trap), error,
reason, byte offset, fuel_used and generation. Serialize BigInt explicitly.
Run the reference verifier with `--web` to compare events against Linux.

## 3.28 · Build and compare

Use the Brownie repository with the adjacent Fairy C Git repository at
the path in toolchain.json. Its object database must contain the Linux
v3.30.0 release commit 2359bd86574a09bbcdf7eb06ede4ccc4f3b08fbf.
Use the normal native SDK prerequisites, Git, tar, Python 3.11+, GNU patch, Go 1.27.1, emcc and
emar 3.1.69, Node.js 26, Chrome and Playwright (resolvable by Node).
Run from the Brownie root.

```sh
python3 -B tools/build-abi5.py
/usr/bin/python3 -B tools/verify-abi5.py build/sdk5
python3 -B tools/web/build.py --review
python3 -B tools/web/verify-build.py
python3 -B tools/web/build.py
node tools/web/verify.cjs
node tools/web/verify.cjs --bench
```

## 3.31 · Review the build inputs

Run `python3 -B tools/web/build.py --review` before rebuilding. This
read-only command stages the current engine using the native builder and
prints two SHA-256 digests. It needs neither a built SDK nor Emscripten.
The full digest covers fairy.toml and the ordered src/*.fy files, including
adapted shared modules. The second digest normalizes only the canonical
package version. Review the following results against tools/web/target.json.

- `matched` means both digests match. The build also checks the Linux
  receipt, library and staged native snapshot against the current inputs.
- `version-only` requires reviewing the manifest delta and updating the
  full engineSHA256 pin. The compiler adapter patch stays unchanged.
- `engine-source-or-manifest-changed` requires reviewing the actual source
  or manifest changes and updating both pins after approval.

The builder never rewrites the pins. It extracts the exact Fairy commit,
checks the combined main.go and profile.go digest, applies
tools/web/<revision>.patch without fuzz and checks the patched digest.
The isolated Go adapter receives the reviewed engine hash and its version
label through Go linker flags. It independently hashes the input before
compilation. The builder checks the emitted engine profile, SDK instance,
compile and link flags, exports and all four C input hashes. Fairy C
3.29 supplies the whole-tick deadline for movement. The local movement
patch adds single-Worker routing and shared input validation. When changing
Fairy revisions, review the adapter and its patch together. The private
adapter uses language 21 and SDK 2.0.0. Its wasm32 specialization removes
an unused native vector import and the unreachable LP64 usize guard.
Normal Fairy browser CLI admission is unchanged.

Brownie owns the compile flags, link flags, exports and memory settings in
tools/web/target.json. The upstream build.mjs is neither modified nor run.
The pinned loader inspects the linked module before native comparison.

The adapter emits engine.c and abi5_runtime.c. Emscripten compiles host.c
(including engine.c), abi5_runtime.c and stage0_text_view.c into
libbrownie_move.a. The matching brownie_move.h describes its functions.
Link the archive once per instance with the args recorded in build.json.
Keep the stack check and fixed memory limits. This private standalone
profile owns its memory and initialization. Do not merge it into another
host's linear memory without reviewing the startup and memory layout.

A successful Node/native comparison switches build/web5 to a new bundle.
Serve the movement runtime files with deadline.mjs and typed-client.mjs together on the same origin with JavaScript
and application/wasm MIME types. Keep notices with the distribution.
Roll back the complete directory and recreate Workers. Old handles expire.

- brownie.mjs, fairyc.mjs, fairyc.wasm, client.mjs, worker.mjs, movement.mjs
- move_x_v1.mjs is a one-shot integration example. Import moveSprite()
  to get a 16-byte LE sprite record (7,20,8,8). The two input cells have
  the same byte length but are signed i64 carriers of canonical i32s.
  The browser test checks the resulting rectangle at (8,21) and (6,21).
- For direct calls use `const vm = await load()`, `vm.prepare(rule,5)`
  and `vm.tick(plan.generation,10,-3)`. Use tickCells for 16-byte input.
  Keep numeric generations scoped to their own instance. Use BigInt for
  64-bit values. Discard the instance on a Wasm runtime trap.

## 3.29 · Worker ownership and recovery

```js
import {EngineWorker, rule} from "./brownie.mjs";
const engine = new EngineWorker();
try {
    await engine.start();
    const plan = await engine.prepare(rule, 5);
    if (plan.status) throw Error("approval failed");
    const result = await engine.tick(plan, 10, -3, {timeoutMs: 1000});
    if (result.outcome === "return") console.log(result.x);
} finally {
    engine.close();
}
```

Keep a Worker for repeated ticks. Use the current plan object. Every
request has a sequence number, a Worker identity and a parent deadline.
There is one in-flight request. Timeout or in-flight cancellation terminates
the Worker. Calling recover() explicitly reapproves the last accepted source
and Fuel in a new Worker. Use its new plan for future ticks only. Never
replay the failed tick. reset() revokes the session and forgets approval.
Rejected preparation keeps the previous plan. Brownie failure and overflow
preserve x. Timeout is per dispatch, subject to browser scheduling. The
16 MiB fixed linear memory includes a 4 MiB stack and excludes JS memory.

## 3.30 · Ordered movement

```js
import {createMovement} from "./brownie.mjs";
const game = await createMovement({worker:true});
try {
    const x = new Int32Array([10,20,30]);
    const result = await game.advance(x, new Int32Array([-3,2,1]),
        new Uint8Array([0,0,3]), 15, {grouped:true, timeoutMs:1000});
    if (result.stop === "complete") console.log([...x]); // 7,22,21
} finally {
    game.close();
}
```

Modes 0 and 1 add and subtract. Modes 2 and 3 use the preceding staged
result. Only consecutive independent rows of one plan with safe results
and sufficient worst-case Fuel are grouped. Otherwise execution is scalar.
The two instances reserve 32 MiB in total. Keep positions exclusively
owned until the promise settles. Only a complete tick commits. Close
and recreate the game after Worker loss. For individual plans batchInto
takes 1–4096 pairs in a BigInt64Array and a separate Uint32Array with
six words per row (low, high, Fuel, offset, error, detail). It returns
a completed prefix including a failing row. Never publish that prefix as
a complete tick.

## Ubuntu measurements (3.30.0 baseline)

Chrome 159.0.8154.112 headless, Core i5-12450H. Median of three run-level
p50 / p95 values, microseconds per set of rows. Each run alternated four
warmup pairs and 36 measured pairs using block averages. Preparation was
measured separately after loading, ten approvals per sample. Direct
preparation was 70 / 220 µs and Worker preparation 80 / 110 µs.
The runtime files total 832,813 bytes uncompressed, including 811,970
bytes of Wasm. The highest sampled Chrome process RSS sum was 1,099,228
KiB at 250 ms intervals. This includes browser overhead and counts shared
pages more than once. It is not an isolated VM allocation measurement.

| Movement | Rows | Plans | Sequential | Grouping enabled |
|---|---:|---|---:|---:|
| Direct | 1 | add | 0.465 / 0.55 | 0.465 / 0.54 |
| Direct | 100 | add | 13 / 13.5 | 7 / 7.5 |
| Direct | 100 | alternating | 13 / 14 | 13.5 / 14.5 |
| Direct | 1000 | add | 125 / 130 | 65 / 70 |
| Direct | 1000 | alternating | 130 / 135 | 130 / 135 |
| Worker | 1 | add | 14.6 / 25.6 | 14.6 / 20.6 |
| Worker | 100 | add | 1440 / 2130 | 30 / 50 |
| Worker | 100 | alternating | 1520 / 2180 | 1440 / 2280 |
| Worker | 1000 | add | 13800 / 19200 | 100 / 300 |
| Worker | 1000 | alternating | 15700 / 26300 | 15700 / 29700 |

The separate single-plan API benchmark includes JS staging and, for
Workers, message round trips. The movement measurements above also
include state publication and mode dispatch.

| API | Rows | tick loop | batchInto |
|---|---:|---:|---:|
| Direct | 1 | 0.13 / 0.21 | 0.15 / 0.195 |
| Direct | 100 | 12.5 / 20.5 | 6 / 6.5 |
| Direct | 1000 | 120 / 220 | 60 / 65 |
| Worker | 1 | 15.1 / 32.4 | 19.1 / 28.2 |
| Worker | 100 | 1400 / 1900 | 30 / 40 |
| Worker | 1000 | 14100 / 23500 | 100 / 200 |

Keep grouping opt-in. Same-plan movement at 1000 rows beat the 15%
target in every run. The Worker gain includes replacing 1000 messages
with one. One direct single-row run exceeded the 5% regression threshold
(+8.3%) despite identical scalar dispatch. Alternating plans did not
consistently benefit. No claim is made for other browsers or mobile.
