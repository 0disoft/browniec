# Brownie C 3.70.0 architecture and migration order

This map describes the [frozen Ubuntu SDK](abi5-370-baseline.md) at
`b2e7fdd0c3393e1787552c59dcda6bde8f2bd185`. It records current behavior
and a proposed order for later parity checks. No new ABI or language
features are specified. Paths below are relative to the repository root.
Fairy engine filenames without a directory are under `tools/abi5/`.

See the [Fairy C dependency register](abi5-370-fairy-dependencies.md) for replacement conditions and coupled changes.

## What actually ships

```mermaid
flowchart TB
    spec["spec JSON + contracts.py"] --> src["Staged Fairy engine"]
    shared["Six shared src modules"] --> src
    abi["18 tools/abi5 modules"] --> src
    src --> native["Generated C + bindings.h"]
    src --> adapter["Pinned Fairy Wasm adapter"]
    native --> linux["host.c + platform + runtime"]
    linux --> api["ABI 5 and engine handle API"]
    api --> consumers["C / Rust / CLI"]
    adapter --> move["Movement Wasm"]
    adapter --> typed["scalar.c + scalar.wasm"]
    typed --> worker["Typed Worker"]
    spec --> worker
    consumers --> offline["CLI replay and suite"]
    worker --> capture["Optional recording"]
    capture --> offline
    offline --> review["Host replacement review"]
```

The diagram shows production and data flow. The [dependency CSV](abi5-370-dependencies.csv)
uses the opposite perspective for imports. Each row lists what that module
imports, its immediate importers and the count of all distinct upstream
importers, excluding itself. Space-separated names are sets. Empty fields
mean no edges of that kind. Counts measure possible source impact, not
execution frequency, ownership or the size of a required rewrite.

### Build boundaries

1. `tools/build-abi5.py::build` checks generated contracts, checks the
   Linux compiler hash and calls `stage_engine`. The root CLI and its
   manifest are separate. Of six shared inputs from `src/`,
   `arithmetic.fy`, `lexer.fy` and `literal_source.fy` change during
   staging. The other three are `errors.fy`, `catalog_digest.fy` and
   `source_snapshot.fy`. The CSV hashes the actual staged bytes.
2. `tools/abi5/contracts.py::generate` reads `spec/contract.json`,
   `instructions.json` and `targets.json`. Generated sections include
   type tags, opcode prices, proof trace widths, C limits, browser cell
   declarations, Worker policies and mode limits. Other outputs include
   parity vectors and the target matrix. Review schema and consumer changes
   together. Run the generator without `--write` for a read-only check.
3. Linux emission uses `tools/embed_sdk_build.py::preview_bindings`
   and `tools/build-linux-c-sdk.py::runtime_source`. The former follows
   markers in generated C. The latter reads pinned Fairy Git objects.
   `host.c` includes generated C and the binding header in one translation
   unit. `exports.map` limits public symbols. `package.py::package` copies
   headers, schemas, examples, Rust bindings, CLI and replay modules.
4. `tools/web/build.py::build` checks the staged engine and native receipt,
   archives the pinned Fairy revision, applies `patch_adapter` and
   `movement.patch`, and builds movement and typed modules separately.
   The typed host includes the Fairy example host via `tools/web/scalar.c`.
   A native shared object is not loaded by the browser. The native receipt
   establishes build identity.
5. `tools/abi5/bundle.py::describe/verify` checks the three payloads and
   records their inventories, verifier hashes and test evidence.
   `switch` prepares a new directory, runs any preparation hook, then
   replaces the deployment pointer. This pointer is separate from
   `build/sdk5`, `build/sdk5-reference` and `build/web5`.

### Import and foreign-call inventory

A fresh staging matched both the installed engine and the reference build
for all 24 modules. The local graph has 74 distinct directed import edges,
no cycle and nine SDK edges to four modules (bytes, num, text, vec).
There are 19 explicit foreign declarations with 17 distinct names. This
count excludes compiler runtime helpers, indirect native calls and JS.

| Declaring modules | Boundary and provider | Invariant |
|---|---|---|
| cells | Nine cell and arithmetic functions in `cell_codec.h`, plus `bc5_bounded_word` in `host.c` | Keep full 64-bit payloads distinct from target-sized indices. |
| bulk | `bc5_width`, `bc5_lane16`, `bc5_lane32` in `platform.h` or `lanes.h` | Choose only supported widths. The reference profile returns width 1. |
| vm and bulk | `bc5_expired` and `bc5_stopped` in `platform.h` and `host.c` | Native clock checks and image revocation must survive optimizations. |
| main | `bc5_marker`, `bc5_witness` | Generated-code discovery only. They must not become public runtime requirements. |

The WebAssembly backend supplies its own helpers. In the pinned Fairy
`examples/brownie_engine/host.c`, expiry counts polls and stop tests
generation. Lane helpers trap if called. Real browser deadline enforcement
also depends on `tools/web/deadline.mjs` and host Worker termination.
A browser poll is not a Linux clock reading.

### Private bridge to the host

These are the ten marker bindings from `main.fy`. The names of compiler
blocks and generated functions are build-local. V1, V8 and V9 also affect
C type layout through `__typeof__`. The ten markers are unrelated to
the numbering of public extensions.

| Binding | Fairy target | Native consumer and data |
|---|---|---|
| V1 | ir::empty | workspace type and initialization in compile |
| V2 | compiler::compile | copied source and mutable workspace to compile diagnostic |
| V3 | vm::execute | approved image slices, row, budgets and scratch to event |
| V4 | migration::convert | migrate converts guest source into a bounded buffer |
| V5 | proof::analyze | analyze_image reads frozen instructions, bounds and optional trace storage |
| V6 | bridge::describe | freeze reads descriptor, names, digest and constant count |
| V7 | bridge::freeze | freeze writes code, pool, sites, functions and scratch shape |
| V8 | encoded_instruction | instruction type witness |
| V9 | ir::function | function table type witness |
| V10 | layouts::describe | describe_layouts reads the retained source into a catalog |

## Execution and lifetime contracts

### From source to an authorized plan

- `host.c::compile` copies source into a temporary allocation. V2 enters
  `compiler.fy::parse`. Lexer, syntax, layouts and expressions feed the
  emitter. `verifier::verify` precedes `optimize::pairs`. The latter annotates
  possible pairs and retains both program counters. The program digest
  frames the source digest with the rule, purity and Fuel identities.
- `host.c::freeze` owns allocation of the image. V6 and V7 transfer
  metadata and lower logical instructions through `registers::assign/lower`.
  Entry registers must be contiguous. The 24-byte encoded instruction and
  six-word event have different meanings. The temporary workspace can be
  freed after freeze. The image retains source bytes for locations, reason
  strings and layout inspection.
- `approve` checks the digest, grant limits and generation. It retains
  the image and copies the grant. Its minimum Fuel starts at zero.
  `approve_proven` and `approve_ranges` additionally check the upper bound
  and set minimum Fuel. The latter copies the selected ranges.
  `proof.fy::analyze` reconstructs logical instructions for analysis.
  A successful proof does not itself grant execution.
- `revoke` raises the image's generation floor monotonically. Plans sharing
  the same image observe that floor. `drop_plan` releases the optional
  native meter and its image reference on the last plan release.
  `drop_image` frees the image on its last reference. Host-owned input
  memory and caller-supplied scratch never belong to the plan.

### One row

`bc5_execute_mode → admit → run_row → evaluate_row → V3`.
Admission checks the selected width and run limits. The row checks input
size and revocation, stages unaligned scalar cells, applies range policy
and establishes the effective deadline. A malformed scalar can be flagged
for VM admission after the range checks. Preserve this ordering.

The VM borrows the row and uses separate planes for values, view bases,
view lengths, stack frames and presence flags. It charges admission and
instruction costs, checks stop conditions every 16 ticks starting at the
first instruction, and retains instruction sites for failures. Reduction
paths charge the byte length before dispatch. `bulk.fy` polls at 256-byte
or record-aligned intervals. Pairing may not bypass a poll or a debit.

V3 returns low word, high word, Fuel used, byte offset, error code and
detail. The host checks revocation again before deadline and malformed
input status, then writes a public event. A host status and a guest
return, fail or trap are separate axes. Do not read an event on a host
error unless its API explicitly supplies one.

### Publication is specific to each API

| API | Ownership and budget | Publication or stop |
|---|---|---|
| `host.c::execute_into` | Caller supplies rows, output and aligned scratch. `execute_until` supplies stack scratch for its callers. Each row uses the run limits. | Completed count advances on host success, including guest stops. A later host error leaves a completed prefix. |
| `composition.inc::pipeline_row` | Pipeline retains plans. Each later stage takes one field matching the prior output. Stage limits and an outer deadline apply. | A guest stop ends the stage chain and is part of the row result. A host error skips publication of that row. |
| `composition.inc::feed_frames` | Stream retains a plan or pipeline, scratch, partial bytes and an absolute deadline across feeds. | Reports consumed and produced counts. Partial input, final truncation, output pressure and oversized input are distinct. Earlier output can be visible. |
| `engine.inc::engine_tick_run` | Independent requests use slot handles, per-step caps, proven minima and a shared Fuel budget. Event staging is allocated or supplied separately from the arena. | Only a complete tick copies the staged event array. A stop reports its index and known spend. A host failure within execution can leave work unknown. |
| `typed-batch.mjs::executeSteps/runShared` | One snapshot, up to two plans. Session and linked modes share Fuel. Linked substitutes one previous successful scalar of the same type. | Validate the packed request first. Linked mode checks static ranges and the forwarded value before the receiving VM. Never expose a successful prefix on a stopped tick. |

`feed_frames` can borrow a complete body only during the current call,
when input and output are disjoint, output space is available and no body
prefix was buffered. Other cases copy into owned storage. `stream_close`
releases the retained owner. Do not apply the native tick's all-or-nothing
event rule to streams or ordinary C batches.

### Handles, replacement and concurrency

- `engine.inc::bc5_engine_prepare` compiles, checks the signature and
  obtains proven approval before replacing a slot. Slot generations differ
  from the grant generation on a fresh image. `engine_acquire` retains a
  plan under the registry guard. The row executes outside that guard.
  `bc5_engine_release` releases the slot's ownership. The reference library
  requires one owner and rejects reentry while reading the clock or running.
- `route.inc` owns active, candidate and previous pipeline references.
  Publication is serialized per route. `route_acquire` retains a snapshot.
  `route_rollback` builds a newly approved revision. `shadow.inc` pins both
  sides, delivers the active result first and uses the callback's budget
  for the candidate. `shadow_close` drops both references. The optional
  plan meter in `telemetry.inc` has a separate mutex.
- `bindings/rust-v5/src/lib.rs` wraps the Linux API. `composition.rs`
  exposes the composition layer. In `tick.rs`, TickPlan drops its handle,
  Tick::push copies input into the workspace and captures a handle, and
  Tick::run borrows output from the workspace. A replacement must not
  silently redirect queued work.

## Browser, offline evidence and deployment

1. **Compatibility and approval.** The host calls
   `tools/web/worker-compat.mjs::requireWorkerMode` against the selected
   target before dispatch. `cli.py::preflight` and
   `worker_snapshot.py::inspect_snapshot` provide advisory compatibility
   checks. `typed-client.mjs::TypedWorker.prepare` clones the supplied
   approval and creates a candidate Worker. `typed-worker.mjs::validateApproval`
   validates the source, signature, policy and run grant. `approveSession`
   prepares up to two plans. Optional module sharing still creates separate
   mutable instances. Only a successful generation and range check replaces
   the old live Worker.
2. **Execution.** `typed-client.mjs` sends a request with an operation ID
   and transfers the staging buffer for packed calls. `typed-batch.mjs`
   handles rows and mixed-plan steps. `typed-cells.mjs` preserves wide
   integers. `scalar-session.js` stages invocation data. In `scalar.c`,
   `prepare_plan` compiles, validates the signature, freezes and proves
   an instance-local plan. `scalar_tick_capped` and `bytes_tick_capped`
   feed `execute_plan`. Web byte inputs are limited to 65,536 bytes,
   separate from the 1 MiB packed request limit and native input limit.
3. **Publication and interruption.** The client validates the response,
   generation, live snapshot, operation and remaining deadline. A
   transferred request may leave spend unknown after interruption.
   `recover` uses retained approval data to prepare a new handle. It
   never resends the tick. `revoke` clears trusted state and terminates
   live work. A handle with identical metadata is still a different object.
4. **Evidence.** `typed-replay.mjs::recordWorkerTick` records one selected
   execution. Original input rows are opt-in. Linked input references
   exclude the substituted field. `cli.py::replay_runtime` resolves
   approved plans. `tick_replay.py::process_case` verifies inputs and
   reproduces the active observation before comparing a candidate.
   `compare_steps` reconstructs traces offline. `tick_suite.py::decision`
   checks step differences and Fuel deltas even when the final outcome
   matches. The strict suite requires input and candidate result digests.
   A result digest does not identify the installed library.
5. **Deployment.** `session.py::evidence` checks the approved SDK report
   and suite. `Host.change` guards current state and prepares the pending
   session through `bundle.switch`. A live route, a Worker snapshot, a
   native registry slot and a deployment pointer each have their own
   identity. None of their generation numbers grants authority in another
   domain.

## Change impact and future verification order

This order is for validating the existing behavior after the compiler is
approved. It is not an instruction to migrate or change a public contract.
Recheck the entire dependency closure if an earlier checkpoint changes.

| Order | Change and dependent surfaces | Evidence required before advancing |
|---|---|---|
| 0 | Freeze source, SDK lock, target pins, patch inputs and profile support. Check the staged graph against the CSV. | [Baseline recovery](abi5-370-baseline.md), `tools/abi5/contracts.py`, `tools/web/verify-build.py`. No unreviewed generated drift. |
| 1 | Errors, source snapshot, arithmetic, cells, scalar tags and IR. Errors has 20 transitive importers, cells 17, IR 13 and scalar 10. Include C canonicalization, Rust setters and JS wide-cell transport. | `tests/embed/abi5_cells.c`, `abi5_cells.mjs`, `abi5_encoding.c`. Compare boundary bits, signs, status codes and offsets. |
| 2 | Literal scanner, lexer, syntax, emitter, layouts, expressions, verifier, optimizer, compiler and guest conversion. Preserve the independent digest input. | `tools/verify-abi5.py`, `tests/embed/abi5.c`. Compare accepted and rejected source, descriptor, digest and diagnostics. |
| 3 | Register assignment, frozen representation, proof and private bindings. Price and opcode changes affect both analysis and execution. Resolve all marker targets before linking. | `tests/embed/abi5_proof.c`, `abi5_images.c`, `abi5_stack.c`. Compare proof bounds, scratch sizes, traces and entry registers. |
| 4 | Numeric and bulk operations, VM and platform callbacks. Check both scalar and accelerated paths. | `tests/embed/abi5_bulk.c`, `abi5_dispatch.c`, `abi5_deadline.c`, `abi5_revoke.c`. Compare tails, first errors, Fuel and polling. |
| 5 | Native host, registry, composition, routes, shadow execution and Rust consumers. Keep optional extensions target-specific. | `tests/embed/abi5_batch.c`, `abi5_engine.c`, `abi5_tick.c`, `abi5_tick_interrupt.c`, `abi5_composition.c`, `abi5_route.c` and Rust tests. Compare ownership, prefix rules, stale handles and rollback. |
| 6 | Wasm adapter, JS wrappers, snapshot codec, Worker lifecycle, CLI preflight and replay. | `tools/web/verify.cjs`, `verify-linked.cjs`, `verify-typed-replay.cjs`, `tools/verify_tick_replay.py`. Preserve differences between observed and reconstructed states. |
| 7 | Package, compare supported targets and rehearse installation from independent archives. | `tools/verify-abi5-reference.py`, `tools/verify-abi5-consumers.py`, `tools/verify-abi5-bundle.py` and [handoff evidence](abi5-370-handoff.md). Keep the previous deployment available until all pinned sessions close. |

A change in a module with few importers can still cross the C or browser
boundary. In particular, VM and proof each have only one local importer,
but their numeric contracts affect every execution target. A matching
import graph alone is insufficient evidence of behavioral equivalence.

## How to audit this snapshot

Use the restored 3.70 tree and Python 3.11 or later. Stage into a temporary
directory using `tools/build-abi5.py::stage_engine`. Read the module and
import declarations from each staged .fy file, split SDK names at the
`std::` prefix, and record explicit extern C names. For each module count
the union of immediate importers and their importers recursively. Verify
that every local import resolves and a topological ordering covers all
24 names. Compare each staged file hash against the CSV, then compare
the entire set with the two preserved .build engine trees. The CSV
does not claim to cover SDK-internal imports or runtime call frequency.

For Linux, repeat `preview_bindings` over each preserved generated.c and
compare the result with bindings.h. Compare the dynamic function exports
of both shared objects against `exports.map`. Verify the web manifest
against the same engine hash. Use the platform-specific checks above
for changes to a transitive importer or a hand-maintained ABI boundary.
