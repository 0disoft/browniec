# Engine-owned guest output

The private owning Engine now integrates the separately admitted
[guest-output Program](module-output-execution.md). It compiles exact selected
zero-argument or shared-byte input entries, executes the real VM once, retains
its terminal result and moves immutable successful output to the caller.
Public C handles and additional sinks remain separate work.

## Admission and execution

`compile_output` and `compile_input_output` consume the corresponding owning
Entry. They do not relabel ordinary/input Programs as output-capable code.
`create_output_instance` supplies budget, byte limit and an explicit native grant;
`create_input_output_instance` additionally consumes the exact input Snapshot.
The limit is at most 1 MiB. A denied grant still allows code with no emit; an
empty emit requires the grant. Full immutable policy/run/grant binding remains
open; source metadata cannot enable emission.

`execute_once` borrows the Instance's exact input owner and retained Program,
changes Ready to Running, then records the original terminal value/diagnostic
and actual remaining Fuel. It retains an owning `Execution` for either VM
success or guest failure. Only success plus final seal carries published bytes.
No failed prefix, staging transaction or seal authority escapes. Observe and
cancel preserve the first terminal event; no second invocation reconstructs
Fuel or output. Wrong execution API rejects before consuming Ready.

## Containment before synchronous publication

Synchronous execution, preparation and resume validate the same bound input
association and Snapshot capacity. The Engine detects loss of a retained empty
Snapshot, whose charge is zero. A Ready Instance created without a required
input returns status 1. Once prepared, a missing required input is an
invariant failure.

The synchronous executor checks its reserved Output slot before dispatch.
After execution, it validates the retained bytes against the admitted output
bound and ledger before transferring ownership. An invariant failure returns
status 14 and quarantines the Engine. A failed publication drops the local
output owner and records the Fuel already spent. Earlier terminal events and
published output remain available to the owner.

The Windows verifier injected three faults: a missing empty Snapshot in
synchronous execution, a charge mismatch during resume and invalid
publication accounting after successful execution. The first two attempted
zero SDK allocations. The third reclaimed its newly allocated output and
preserved the consumed Fuel. Both profiles passed with zero live SDK
allocations at exit. Local receipt:
`build/runtime-engine/20261120T223041520821Z/receipt.json`.

All four synchronous execution routes check agreement between the live Instance
ledger and the combined Engine ledger before recording a peak or running the
VM. A retained Instance charge above either ledger balance or its per-Instance
limit is also an invariant failure. An intact ledger with insufficient headroom
still returns the usual quota error.

The Windows development and /O2 verifier perturbed the combined ledger balance
for a scalar Instance, an Instance with owned input, an invocation with borrowed
input, and an output Instance. Each returned status 14 with zero new SDK
allocation attempts and unchanged Fuel. A peer stopped, the prior terminal event
and its published byte remained available, and explicit teardown after restoring
the test ledger left zero live SDK allocations. Local receipt:
`build/runtime-engine/20261127T110057346774Z/receipt.json`.

## Ownership and extraction

`take_output(engine, instance)` first reserves the caller's single result slot.
An allocation failure changes no Engine association, terminal event or bytes.
Ready returns status 11. A record that was never produced, was cancelled or
was already taken returns status 2. The Instance records ownership separately
from its byte charge, so losing even a zero-byte completion is detectable.
Before allocating the result slot, the Engine checks the owner shape, the
ordinary output's actual retained size, and agreement between the live and
combined ledger balances. Host outputs retain their admitted Exchange
reservation. A failed check quarantines the Engine with status 14 before
moving ownership or issuing a refund. Previously terminal events stay stable.
The final transfer validates the same facts, moves the complete `Output`
resource, and commits a prepared refund to both ledgers. It uses preallocated
scratch to restore peer owners and copies no payload. The terminal Instance
remains observable after extraction.

The Windows Engine verifier injected a missing zero-byte completion, a
retained output charge mismatch and a disagreement between the two ledgers.
All three were detected before any allocation or debit in development and
/O2. Prior terminal events and valid outputs remained available, with zero
live SDK allocations at exit. Local receipt:
`build/runtime-engine/20261120T224015701461Z/receipt.json`.

`output_completion`, `output_available` and `output_view` borrow the retained
Output. The view is tied to this exact resource, including its empty case.
Failed execution has a transferable completion but no available output and an
empty view. Successful empty publication is available and distinct from failure.
The caller's Output survives Program release, Instance destruction, Engine move
and Engine destruction; its own owning cleanup ultimately reclaims the bytes.
Untaken output is reclaimed with the Instance or Engine scope.

Output extraction remains bounded owner maintenance after admission epochs are
exhausted; it cannot run guest work or reuse an epoch. Owner-thread, reentry and
closed-state checks precede native incoming/outgoing storage inspection. No
callback is introduced. This is a synchronous private API, not public pointer
validation, in-flight cancellation or restricted-worker output delivery.

## Standard Windows build bridge

The standard Windows build can link the Engine's existing C bridge against
named Fairy functions and types from its own generated header. The Windows
adapter uses the emitted descriptor types, including the generic input vectors,
and shares the same ownership and dispatch code as the private transport probe.

Run `python -B tools/verify-windows-engine-build.py` to build a separate
application in development and release. It loads an explicit policy, run config
and manifest, compiles under the manifest's Windows directory anchor, and runs
the Engine through a prepared Instance. The fixture checks return value 77,
exact sealed output bytes `41 00`, and successful Instance, Program and Engine
teardown. Both profiles passed this fixture after the extraction changes. [Configured `browniec run`](../cli/configuration.md#configured-project-output)
uses the same bridge and publishes the detached bytes after Engine teardown.
The public CLI contract uses the standard Windows binary to exercise both JSON
versions, file and pipe input, authority denial, diagnostics, and output rollback.

## Reserved storage and native evidence

Engine creation now reserves seven vectors: Programs and scratch, Instances,
inputs and scratch, outputs and scratch. The [control successor](runtime-engine-control-memory.md)
now reserves for the admitted counts using the SDK's 8/16/32/64 growth and checks
a fixed-control budget before allocation. Each remains bounded to 64 entries. Successful
empty Engine destruction releases all seven immediately. These are count caps
and reserved descriptor storage, not complete Engine memory/work accounting.
The focused creation seam fails all seven allocations and requires zero leaks.

`python tools/verify-runtime-engine.py` checks the pinned compiler and closure,
locked generation, emitted transport hash and all 17 reviewed C declarations.
The native bridge uses actual emitted Engine, Entry, Snapshot and Output-vector
types and typed field projections. It does not forge an owning descriptor.

[Executed evidence](../evidence/runtime-engine-outputs-windows-20261107.json)
records development/O2 native execution, 195 closure modules, 17 bindings and
default 1 MiB / 4 KiB stacks. Both images execute eight new output groups, eleven
existing input/allocation/OS groups and the unchanged original lifecycle fixture.
Every output group and final scope require zero live SDK heap allocations.

The new groups cover take-once/detached lifetime, denied versus granted/no-emit
execution, exact owning input and moved Engine, middle/front record removal,
failed prefix and cancelled absence, exhausted-admission extraction, outgoing
allocation rollback, and implicit cleanup with live children/untaken results.
Wrong-thread and busy native calls also use deliberately invalid storage pointers
to prove admission precedes projection. Existing disk/pipe and OS guard tests
remain in the same executable.

At this output checkpoint, all 207 executable/source/tool/config inputs matched
the executed identities; the control successor has new current-source evidence.
One additional transport JSON input has an explicit post-run metadata review:
its unused documentary `outputType` was corrected from BoundInput to the actual
emitted Output type. Bridge typedefs, all declarations and generated/native code
are unchanged; the evidence preserves both JSON hashes and the actual declaration.
No native rerun is claimed for that documentary correction.

Full peak accounting, bounded resumable steps, deadlines, in-flight cancellation,
poison containment, public handles/policy, host dispatch, sinks, restricted
workers and embedding remain in [the inventory](../product/04-remaining-work.md).
External effects are not rolled back or replayed by staged-output failure.
