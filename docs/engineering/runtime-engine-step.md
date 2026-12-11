# Engine-owned instruction stepping

Implementation: `e49bb76` (2026-11-08). This extends
[Engine preparation](runtime-engine-prepared.md) with actual caller-returning
execution, terminal publication and canonical cancellation. This is the private
Fairy Engine facade, not the public C ABI or the accepted bounded-work step API.

## Execution and publication

`step_instance(engine, instance, quantum)` authenticates the existing Engine
owner/guard/epoch and accepts a prepared output or input-output Instance. It
reacquires the exact pinned Program and owned input, then advances the saved
Machine through the canonical dispatcher. It never re-verifies, recreates entry
or drains Pending in a hidden loop. Quantum is 1..4096 dispatch visits. The
[output-copy successor](runtime-output-chunks.md) now includes prepaid copy
continuations in those visits and shares a 4096-byte allowance across emits.
The [array initialization/fill successor](runtime-array-fill-chunks.md) shares
that same byte allowance across CREATE/FILL and emits, including alignment
padding. Array continuations also consume visits without new dispatch Fuel;
the dispatcher freezes the current PC until the entire value is initialized.
The [array-copy successor](runtime-array-copy-chunks.md) extends that allowance
to COPY34, ASSIGN38 and actual selected STORE85, including bool validation reads.
COPY publishes only on completion; selected assignments keep their snapshot,
ticket and price while writing the existing target incrementally.
The [element-list successor](runtime-array-list-chunks.md) gathers register cells,
encodes and commits 80/81 and selected 87 mode 1 through that same allowance, using
existing scratch. Destination writes follow complete codec validation.
The [record successor](runtime-record-chunks.md) also admits complete canonical
staging through this allowance and resumes root/child commits. Identity rewrites
normalized padding; same-owner source ranges are snapshotted before any write.

Pending returns Event kind 4 with current Fuel and keeps its owning state intact.
At VM success, sealing transfers the staged backing directly into the Published
Vec reserved during preparation. No temporary output vector is allocated on
resume. The completion records the scalar value, exact Fuel, output length and
emit count. Failure preserves the original Program-mapped diagnostic and never
publishes a staged prefix, including when the final seal exhausts Fuel.

Terminal steps drop Core, Machine, input windows and execution scratch, then
release the empty Machine Vec backing. Since v0.58.0, preparation reserves
one 72-byte Published slot for this path. A successful Execution keeps the
slot and its reserved payload. Failure and cancellation release the empty
slot after the Machine is removed. A yield keeps the slot for later sealing.
The [Ubuntu measurements](03-performance-budget.md#pending-publication-slot-on-ubuntu)
cover the stepped C SDK path. The Instance input remains
charged until teardown. All instance, aggregate and combined ledgers shrink to
the actual remaining ownership without a new allocation or quota request.

Cancel and explicit destruction of a running Instance invoke canonical abort
before dropping private VM ownership. Cancellation discards staged output and
refunds pending storage once while preserving spent Fuel and the first terminal
cause. Ordinary Engine destruction also reclaims a genuinely running Machine.
External effects are not replayed or rolled back.

Ready steps reject with status 3; terminal or cancelled steps reject with 11.
Invalid quantum returns 1 without changing VM/Fuel/heap state. Unknown IDs return
2. Existing synchronous execution, output extraction and detached-output lifetime
remain available. Released Program pins and Engine moves remain valid across
successive steps; each invocation uses the normal owner admission epoch.

## Verification

Six [native Engine groups](../../tools/runtime-engine/engine_step_tests.fy) cover:

- Fixed quanta 1, 2, 3, 7, 64, 4096 and mixed batches, in lockstep with the saved
  VM carrier, followed by comparison with synchronous output/value/Fuel.
- Ready, running and terminal states, invalid quanta and frozen first causes.
- Three interleaved Instances, two Engine moves, released Program pins,
  middle-owner extraction/destruction and detached binary output.
- Cancellation after a staged emit, precise refunds and unexposed prefixes.
- Original trap offsets/spans, exact Fuel, one-less final-seal Fuel, dispatch
  Fuel exhaustion and output limits.
- Empty output and automatic destruction of an actually running Engine.

Every resume, including terminal publication, runs with the next SDK allocation
forced to fail; the allocation attempt counter must remain unchanged. Pending
steps retain exactly the previous heap, terminal steps match the reduced plan,
and every fixture returns to its original heap. Native guard tests reject step
from the wrong thread and during active admission. Existing prepared/pending VM,
synchronous Engine and OS regressions share the image.

The [Windows evidence](../evidence/runtime-engine-step-windows-20261108.json)
records development/O2 success, default stacks, zero SDK heap at exit and exact
checkout/Git identities. The transport now reviews 33 typed bindings and 24
layouts, including Output's Execution/completion/publication/Machine fields.

The [owned CALL continuation](runtime-call-entry-chunks.md) now connects the
copy kernel to actual saved dispatch, Fuel, captures and final frame publication.
CALL validation/copy shares the same byte allowance; the appended cursor is
included in native size-based admission. Frame/loan metadata still remains atomic.

## Policy-checked input and output (2026-11-18)

The private `prepare_granted_output` entry selects the exact module and function
from the run configuration and compiles it into an owning Program. It checks
the run against the trusted Engine owner's supplied Policy. The selected
verified Program is walked from its entry through branches and calls to derive
whether it requires `brownie.output.emit`. At most 256 instruction positions are
queued once. A reachable emit requires both declaration and grant, including
when it would emit zero bytes. An uncalled function confers no requirement.

Admission checks input length, the requested Fuel, output capacity and the
retained input plus pending-execution bytes. A successful call returns a
prepared Instance for the existing step/cancel and output transfer paths. The
prepared Instance pins its Program after admission releases the Program ID.
Rejection after compilation releases that Program, including when preparation
must destroy a partially admitted Instance. Staged output is available on
successful completion under the existing publication and transfer rules.

The Windows development Engine harness verifies declaration denial, input
length rejection, multiple resumes, binary output and owner reclamation with
zero live SDK allocations. It used Fairy C preview.2, default 1 MiB reserve /
4 KiB commit and 360 source inputs. The reviewed transport retains 36 typed
bindings and 51 layout roles. The seven runtime inputs match the bytes from
the previous transport pin. The separate selected-entry authority group
passes under the same compiler in development. Root locked check verifies
375 source files and 4113 MIR functions.

This was the initial single-run admission. The successors below describe the
current Engine policy and Program ownership.

## Engine-owned policy

`create_with_policy` consumes a validated Policy and keeps it for the lifetime
of the Engine. Configured run admission rechecks declarations, grants and run
limits against that owned Policy. Legacy Instance constructors cannot supply
authority to a configured Engine. The supported Engine count, Fuel, compile
working memory and Instance memory ceilings narrow the existing limits.
Policy vector and capability backing are charged as control storage and
released on successful Engine destruction.

Windows development verification passed with Fairy C preview.2, default
native stacks, 37 reviewed bindings and 53 layouts. The run exercised
declaration denial, the input limit and successful step/output/teardown,
with zero live SDK allocations. Root locked verification passed 375
sources and 4115 MIR functions.

## Reusable configured Programs

`compile_granted_output` verifies and retains one input/output Program. The
Program stores the exact canonical module and function selected by the
compiler and the reachable emit requirement. That reachability walk runs once
at publication. `prepare_granted_instance` checks the Engine-owned policy, exact
entry, grant and input/output/Fuel limits for each run. Each Instance binds its
own input snapshot, continuation and staged output. The convenience entry
`prepare_granted_output` still prepares one run and releases the Program ID.

Releasing the Program ID prevents further Instance creation. Existing pins
preserve the executable until the last Instance is destroyed. The native
control ledger includes the inline entry binding. On Windows x64 it adds
216 bytes per reserved Program row in the primary and scratch tables.

Windows development verification used Fairy C preview.2, 360 source inputs
and the default native stacks. The verifier counter remained at one through
two interleaved Instances with different inputs, Fuel and output limits.
The test also covers a stricter Engine policy, mismatched entry, missing
declaration, oversize input, raw authority denial, release with two live
pins and reclamation on the last destroy. Both outputs match their inputs
and the process exits with zero live SDK allocations. Release verification,
deadlines, typed host request/reply and public C ABI delivery remain open.

## Configured input/output deadlines

`prepare_granted_instance` binds a deadline to the new Instance using its
admitted run duration and Windows interrupt time. Each configured step checks
that deadline before guest work and before handing a result to the Engine.
The cancellation path checks the same deadline before selecting a cause.
Expiry during cleanup preserves a previously selected guest failure or
cancellation. An already committed success and its output remain available.

When expiry wins, it latches a no-source deadline diagnostic. The continuation
uses its existing cleanup stages, retaining the original Fuel balance until
terminal cleanup. If the output was sealed in the current step but the deadline
elapsed before Engine publication, the private sealed owner is dropped.
Expired runs expose no guest output.

The Instance adds one deadline word (8 bytes on Windows x64), included in
the existing control ledger. The native tests check one tick before the
deadline, expiry at the exact tick, cancellation chosen before expiry,
preserved success, staged output discard and an actual OS-clock expiry.
Windows development and /O2 both pass with zero live SDK allocations.
Local receipt: `build/runtime-engine/20261120T112523906857Z/receipt.json`.

## Zero-Fuel slice cleanup

The pending output machine validates one slice descriptor per cleanup step.
It authenticates the whole unpublished pool before retiring any ticket.
Retirement reuses that proof, checks the selected ticket generation and
ends a shared owner session only when its last ticket closes. Stale leases
and malformed descriptors leave live metadata untouched. The machine keeps
its latched cause and remaining Fuel until final cleanup.

With all 16 tickets live, descriptor validation visits 16 pool slots across
16 steps. Previously the preflight and 16 retirements each validated all
16 slots, for 272 descriptor visits. This count excludes the retained
per-descriptor owner and peer checks. Live metadata is published only after
the entire cleanup plan succeeds.

Windows development and /O2 each passed five focused cleanup groups and the
owning Engine suite, with zero live SDK allocations at Engine exit. The focused
groups compare staged cleanup with raw abort and cover full pools, stale lease
generations and malformed descriptors. Local Engine receipt:
`build/runtime-engine/20261120T180111816482Z/receipt.json`.

The ordinary output continuation first proves the owner table. During the
16-slot ticket preflight it checks each live ticket's root identity, lease
generation and range against that proof, without rewalking the owner table.
It records the first ticket per root, rejects duplicate exclusive tickets
and verifies every open session has a ticket before retiring anything.
Reverse retirement updates one slot in the private plan and releases the
owner session only at the recorded final ticket. Session release rechecks
the individual lease and preserves the allocation-chain proof.

## Zero-Fuel root cleanup

The pending output machine checks the arena header, then validates one
allocation-order row per step. A bit mask rejects duplicate slots and records
membership in the allocation chain. A second pass checks one slot per step
and records any open session. After ticket proof and retirement, root cleanup
reuses the validated allocation chain and invalidates one slot per step.
An already-dead extent keeps its advanced generation. A live slot at the
maximum generation retires to zero, so no stale token can become valid again.

The arena prefix is retained until the last private slot clears. A failed proof
leaves the original metadata untouched. A full owner table takes 33 proof calls: one for the header,
16 for allocation extents and 16 for slot membership.

The header step stages only the arena and depth. Allocation order is read
from the pinned original. The membership and ticket steps stage one owner
or ticket row per call after validation. This removes the initial 32-row
snapshot and its dedicated step. After the private plan succeeds, each of the
31 authority cleanup calls clears one authority row in place and, for the
first 16 calls, commits one owner and one ticket row. The arena header is
cleared on the last call. Full-table cleanup still takes 113 work calls.
Throughout that commit the Instance stays Stopping with the original cause
and Fuel balance. Final event publication copies no ownership table.

Seven focused groups and the owning Engine passed in Windows development and
/O2. The groups compare against raw abort, check one-slot progress and cover
generation exhaustion, dead extents and late orphaned leases. The Engine
exited with zero live SDK allocations in both profiles. Local Engine receipt:
`build/runtime-engine/20261120T181523209013Z/receipt.json`.

## Instance lifecycle observation

The owner-thread `instance_status` query exposes Ready, Running, WaitingHost,
Stopping and Terminal. Polling reads the current state without stepping the VM
or sampling the clock. During output-machine cleanup, Stopping carries the
first latched cancellation, deadline or guest error and its Fuel balance.
For a guest failure the query maps the error through the same retained
Program source map as terminal publication. The Instance keeps its backing
and rejects output extraction until cleanup finishes.

Terminal reads return the stored event, including after output has been
detached. Existing `step_instance`, `cancel_ready` and `observe` callers can
continue driving all pending work using their event contract.

Windows development and /O2 tests compare Stopping with the final event for
cancellation, deadlines, guest traps and Fuel failures. They check output
denial during cleanup, stable terminal observations and zero live SDK
allocations at Engine exit. Local Engine receipt:
`build/runtime-engine/20261120T183146980285Z/receipt.json`.

## Typed view cleanup

An owning typed invocation enters Stopping before releasing its native
state. With a view pool, the Engine checks one header row per call and
preserves all descriptors and leases until all 32 rows pass. This check
records the last descriptor for each root serial. Before retirement, another
16 calls authenticate the root table and build an owner-slot index. Each
retirement rechecks the indexed root's identity, lease and native extent.
It releases the shared read lease on the last alias and advances at most
one descriptor per call. After releasing the pool metadata, root cleanup
reuses that proof. It checks one remaining extent and lease per call for roots
whose final view was absent. Without a view pool, it authenticates one owner
slot and one root row per call. No Buffer is retired until all root extents
and the ledger agree. Each following call rechecks the retiring slot, extent and
ledger. It invalidates that generation, drops the last Buffer, and then
refunds its charge. Frame teardown checks scratch and the live frame
backings against the pinned layout, one per call. It verifies the exact
ledger before retiring one frame per call in reverse order and releasing
scratch last. Place cleanup then clears up
to 256 words per call and preserves the format prefix. Legacy loan cleanup
checks the arena header and authenticates one allocation extent or owner
membership row per call before checking the 16 ticket slots. It rejects
duplicate exclusive tickets and sessions without a ticket before retiring
any slot. It records the first ticket for each root, then retires tickets in
reverse order. The recorded final ticket releases the owner session by
rechecking one lease against the existing proof. With 16 roots and 16 live
tickets, this removes up to 32 full owner-table walks, replacing them with
one 33-call proof. Cleanup clears one frame's binding and receipt maps per
call. These steps use no guest
Fuel. The Instance reservation is refunded on final publication. The Program
stays pinned until Instance destruction.

While stopping, step, cancel and observe report Pending. The owner-thread
status query exposes the latched cancellation or error and remaining Fuel.
Successful returns stay private until cleanup and the final deadline check
pass. During cleanup of a private return, each step checks the deadline and
a cancellation request first checks whether the deadline has already elapsed.
The first observed stop replaces the unpublished return and keeps the cleanup
cursor and remaining Fuel. Later cancellation and expiry preserve the latched
cause.

## Containment after a cleanup invariant failure

If staged cleanup rejects private metadata, the Engine discards that plan
and records the original terminal event for the affected Instance. The
Engine then refuses new compilation, Instance admission, execution and
host dispatch. Already terminal children keep their events and detached or
retained output. Children still stopping keep their first latched reason
and Fuel. Other nonterminal children get an Engine-poisoned terminal event.

The Engine snapshots its bounded Instance table without running guest code.
Quarantined payloads remain charged until their owner's destruction.
Observation, release, destruction and extraction of previously published
output remain available. Guest errors such as ordinary traps, Fuel and
output quota continue through their own terminal paths.

The Windows development and /O2 Engine suite injected a malformed pending
descriptor through both step and cancel. Both runs preserved the triggering
cancellation, another stopping child's cause and a previously published
result. Admission was refused and Engine exit had zero live SDK allocations.
The host round-trip fixture isolates its ordinary compiler rejection so the
source compiler result does not occupy the host compilation stack frame.
Local Engine receipt: `build/runtime-engine/20261120T190344260709Z/receipt.json`.

### Containment after a host execution invariant failure

A live host Instance must have exactly one owning scalar exchange. If its
owner is missing, has the wrong storage shape, or reports an internal state
or binding failure, the Engine poisons all subsequent guest execution and
host dispatch. Step, cancel, reply receipt and dispatch claim share this
containment path. A rejected reply, duplicate claim or allocation failure
continues to return its ordinary operation status.

Already terminal Instances retain their events and output. A pending output
Instance with a latched stop keeps that cause. Other live children receive
an Engine-poisoned event with their last recorded Fuel. The quarantined
owners and their accounting remain available to observation and destruction.

The Windows Engine verifier injected an invalid scalar exchange classification
once in each of the four entry paths. Development and /O2 both confirmed
Engine poisoning, rejection of new instances, preservation of a prior
cancellation and Fuel, zero SDK allocation attempts during the fault, and
zero live SDK allocations at exit. The locked /O2 CLI passed a real adapter
round trip. Local Engine receipt:
`build/runtime-engine/20261120T213215101631Z/receipt.json`.

At host termination, the Engine validates the retained charge and both payload
ledgers before sealing output, removing the Exchange or issuing a refund. If
settlement fails after the Exchange has committed a failure, the Instance keeps
that event and the detached host observation, including the original timestamp,
remaining Fuel and external-effect state. Quarantine keeps the private owner and
its charge until destruction. A successful guest return still requires successful
settlement before its output is available.

The Windows development and /O2 Engine suite gave the live and combined ledgers
different balances during cancellation, expiry and a fatal host reply. All three
operations returned status 14 with zero SDK allocation attempts. The Instance
kept its first cause, timestamp and remaining Fuel across later cancellations;
no output was available. After restoring the test ledger, teardown refunded the
retained reservation and both profiles ended with zero live SDK allocations.
Local receipt: `build/runtime-engine/20261127T114204630026Z/receipt.json`.

### Containment before output publication

Pending input/output execution checks the retained Program, bound input,
owning Machine and reserved output at the Engine boundary. An internal
step or cancellation failure enters the same Engine quarantine as a host
execution fault. A successful terminal event requires the sealed owner in
the reserved publication slot. If sealing cannot complete and the Machine
has no latched guest failure, the Engine quarantines the private output.
An ordinary seal Fuel failure continues through the staged cleanup path.

The quarantine preserves previously published output and latched stop
causes. Affected private backing stays charged until Instance destruction.

The Windows Engine verifier injected a deferred seal and a private
cancellation refusal in separate executions. Both development and /O2
preserved the sibling's latched stop and previously published bytes. The
affected Instance published no output. Fault handling required zero SDK
allocation attempts, and destruction returned live allocation and memory
counts to zero. Local receipt:
`build/runtime-engine/20261120T214220161873Z/receipt.json`.

Prepared output Instances check agreement between the live and combined ledgers
before step or cancellation touches the Machine. The retained input and output
charges must also fit both the live balance and the per-Instance limit. A mismatch
quarantines the Engine before dispatch, cleanup advancement, sealing or refund.
The first latched stop and earlier published output remain observable. The private
Machine and its reservation stay with the Instance until destruction.

Windows development and /O2 exercised the ledger mismatch through both step and
cancel with a Machine already stopping. Both returned status 14, preserved the
original cancellation and Fuel, and retained the prior published output. The
checks observed no new SDK allocation attempts or changes to live ownership.
After restoring the test ledger, teardown refunded the retained charges and left
zero live SDK allocations. Local receipt:
`build/runtime-engine/20261127T115445387238Z/receipt.json`.

## Remaining accepted work

Dispatch visits do not bound all bytes, metadata visits or native time. Output
copy, scalar array initialization/fill, copy/assignment and element-list gather/
encode/commit plus record staging/commit share one 4096-byte step allowance,
including bool scans. Catalog planning, nominal walks and owner-table checks,
setup/proof, bulk copy/tag/store/transfer, CALL metadata/RET, seal and
cleanup still have atomic substeps. Bound those substeps and preserve
quantum-independent Fuel/results before
claiming the accepted work-bounded Engine step contract. General compile/run
deadlines, full STOPPING/poison containment, public lifecycle/ABI/CLI integration
and the full accepted inventory remain open. R03-R05 are incomplete.

Existing VM capacities, guest prices, Fuel default 256 and ceiling 16000000 are
unchanged. This work makes no public availability or external-effect replay claim.
