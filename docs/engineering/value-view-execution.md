# Retained Buffer view execution

This slice connects the native Buffer view registry to independently retained
private IR. Views occupy a separate logical lane rather than canonical owning
value slots or scalar registers. This is an executable runtime foundation.
The [source successor](value-view-source.md) connects lexical `bytes::view`
bindings, ranges and nonlocal cleanup. General reference signatures, returned
Buffer views and public capability admission remain separate work.

## Instruction and proof contract

The eight-byte private instruction format adds the following operations. `v`
denotes one of sixteen view bindings in the current activation, `s` an exact
Buffer value slot, and `r` an ordinary scalar register.

| Opcode | Operands | Effect |
| --- | --- | --- |
| 105 VIEW_BEGIN | dst=v, a=s, b=lo-r, byte4=hi-r | Create a checked Buffer window |
| 106 VIEW_RANGE | dst=v, a=parent-v, b=lo-r, byte4=hi-r | Derive a relative child window |
| 107 VIEW_ALIAS | dst=v, a=source-v | Retain a sibling with the same window |
| 108 VIEW_MOVE | dst=v, a=source-v | Transfer the logical binding |
| 109 VIEW_CLOSE | dst=v | Release this binding |
| 110 VIEW_LEN | dst=usize-r, a=v | Read the initialized window length |
| 111 VIEW_READ | dst=u8-r, a=v, b=usize-r | Read one checked byte |

Unused operands and reserved bytes must be zero. Only 105 and 106 use byte4;
existing CASE keeps its separate byte4 contract. Scalar inputs must be defined
with exact types and scalar outputs must be fresh. VIEW_BEGIN requires a live
exact Buffer. View destinations must be Dead, and accesses require Live sources.

`value_view_flow` independently carries sixteen origin entries per instruction
over the canonical CFG. Each entry is either Dead or the exact current-function
Buffer slot plus one. Aliases, ranges and moves preserve that origin. Forward
joins and backedges require identical origin/liveness states, independently of
the existing owning-value and ordinary scalar proofs. The fixed proof table is
4096 bytes plus 256 seen flags; it introduces no input-sized allocation. Programs
without view instructions skip this additional function analysis.

Any surviving alias, including an empty range, pins its origin against write,
push, reserve, append destination, owning MOVE/DROP, wrapper construction and
owning CALL argument transfer. Reading the root, using it as an append source,
and changing unrelated roots remain valid. Normal returns require no live views
in the returning activation. Views cannot enter owning parameter/result slots;
there is no new signature encoding or escaping guest ticket.

Dynamic bounds remain runtime checks. BEGIN checks `lo <= hi <= Buffer.len`;
RANGE uses the parent's actual initialized window and relative endpoints. A
join may select different windows of the same origin; subsequent operations
authenticate the window actually published on that executed path.

## Native lifecycle

The invocation owns one registry alongside its exact frame/root stores. Logical
view binding identity includes the activation index; recursive calls cannot
confuse equal static view IDs in different activations. Actual ticket and owner
serial/generation words stay in trusted coordinator metadata. Native root
mutation and ownership transfers continue through the existing lease gates.

The registry retains its existing 32-row invocation capacity, shared physical
read leases, generation retirement and prepaid cleanup. These are private
implementation limits, not newly advertised source limits. Caller views remain
live across unrelated calls. Terminal cleanup closes views and refunds registry
metadata before frame abort drains roots, including after execution failure or
Fuel exhaustion. No external effects are replayed or rolled back.

Programs without views retain their prior setup costs. View-enabled invocations
account for the registry's 4096 logical metadata bytes and 256 Fuel admission.
Existing opcode prices and public Fuel default 256 / ceiling 16000000 remain.
No native borrowed slice or owning Buffer escapes through a guest descriptor.

Successful VIEW_BEGIN pays 2080 Fuel for exact frame/Buffer authentication,
then 512 for the descriptor and 256 only when acquiring the first root lease.
Further views on the same root share that lease. RANGE/ALIAS pay 512, MOVE/LEN
256, and READ 513. CLOSE and terminal registry shutdown require no new Fuel.
These private costs compose with setup and ordinary instructions; they do not
change existing instruction prices.

## UTF-8 validation

Private opcode 127 (VIEW_UTF8) validates a live readonly Buffer view and
defines one fresh bool register. It prepays 256 Fuel plus four per byte of
the selected window. Empty windows produce true. Invalid or truncated UTF-8
produces false even when adjacent backing bytes complete the sequence. The
VM publishes the bool only after the scanner reaches a terminal status.
The operation adds no payload storage and uses the existing read lease.

The synchronous retained-value VM drains the cursor in advances of up to
256 bytes. [Guest source lowering](value-view-source.md#utf-8-predicate)
uses this instruction. Engine step scheduling and input-backed scans remain open.

Windows development and /O2 passed four selected checks in one native image
each, including valid, truncated and empty windows, the exact Fuel boundary,
malformed operands and normal/terminal lease cleanup. Local receipt:
`build/value-bottom-smoke/20261127T150937Z-hgo8vm7p/receipt.json`.

## Byte equality

Private opcode 128 (VIEW_EQUAL) reads two live readonly Buffer views and
defines one fresh bool register. Both view IDs receive independent liveness
checks. The operation compares exact windows as bytes, including NUL and
invalid UTF-8. It shares the [leased comparison cursor](value-buffer-views.md#resumable-byte-equality)
and publishes the bool on completion. The synchronous VM drains the bounded
cursor. [Source lowering](value-view-source.md#byte-equality) uses this
instruction. Engine scheduling and mixed backing kinds remain open.

Windows development and /O2 each passed four selected checks in one native
image. The checks cover exact two-window Fuel, bounded progress, rejection
after one lease closes, same-root and separate-root windows, invalid UTF-8 and
NUL bytes, empty and unequal ranges, malformed IR and the UTF-8 regression.
Local receipt: `build/value-bottom-smoke/20261127T153145Z-fb52xvis/receipt.json`.

### Predicate continuation

Opcodes 127 and 128 share an invocation-local start/advance interface. Start
authenticates the frame and prepays the existing full scan price. Each advance
checks the frame generation and the lease and consumes at most 256 bytes or
byte pairs, subject to the caller's allowance. Pending advances leave the bool
register untouched. The terminal advance writes it once. Abandoning a pending
scan leaves the existing leases with the invocation, where the normal driver
cleanup releases them at zero remaining Fuel.

The retained-value VM uses the same dispatcher for synchronous runs and
caller-controlled batches. Each predicate advance counts as one dispatch visit.
A pause retains the same PC, frame, Fuel balance and leased window cursor.
Native callers keep the register banks, frames and owners alive across batches.
The synchronous facade advances as many batches as needed. Engine Instances
still need to own this retained-value invocation for Engine step and cancel.

Windows development and /O2 each passed four focused checks in one native
image. The continuation check covers exact and insufficient Fuel, zero and
mixed allowances, stale frame generation, a single bool write, and driver
cleanup with a scan in progress. Local receipt:
`build/value-bottom-smoke/20261127T160140Z-_z1x9ieh/receipt.json`.

The batch dispatcher passed four selected checks in each Windows profile.
The equality fixture produces the same result and remaining Fuel with one
visit and one byte pair per advance or with 64 visits and 256 pairs per
advance. It also abandons the scan after its first Pending return and checks
that the register stays unpublished and the existing invocation cleanup frees
the leases. Local receipt:
`build/value-bottom-smoke/20261127T161608Z-lgznl_r0/receipt.json`.

The native VM can borrow a single independently verified Program snapshot for
multiple invocations. The dispatcher borrows that snapshot directly and each
run creates fresh mutable backing and Fuel. Windows development and /O2 each
passed four selected checks, including success after an insufficient-Fuel run
of the same Program, repeated bounded dispatch and legacy admission checks.
Local receipt: `build/value-bottom-smoke/20261127T162639Z-hty36jfi/receipt.json`.

### Owning invocation

The private Windows [invocation](../../src/value_invocation.fy) owns the VM
banks, scratch, frames, roots, leases and cursor between calls. Multiple
invocations borrow the same pinned Program snapshot. An advance using a
different snapshot is rejected before dispatch. Cancellation drains private
place, view and ordinary authority metadata before returning a terminal
outcome. The caller drops the terminal invocation to release its other SDK
backing. The [Windows projector](../../native/windows-value-invocation.c)
only supplies separate field addresses to Fairy C.

`python -B tools/verify-value-bottom-smoke.py --selection invocation` exercises
the projector using the private fixture manifest. Windows development and /O2
passed the single inspection and execution fixture. One invocation correctly
finished with 42 while another paused inside equality. Cancelling the paused
instance after a second scan advance prevented any result or further resume.
The fixture verifies exact Fuel across visit sizes and rejection of a different
snapshot. Local receipt:
`build/value-bottom-smoke/20261127T163433Z-sf77d_v6/receipt.json`.

### Fuel after guest failure

Each admitted debit remains in the invocation cursor when a scalar instruction
or a metered typed helper fails. A resumed predicate preserves its existing
precharge. A rejected preflight preserves the balance before that preflight.

The invocation smoke checks division by zero (one Fuel at the failing
instruction) and an out-of-bounds view read (256 Fuel for the descriptor
read). Each case reaches the same terminal balance with one and 64 visits
per step. Development and /O2 each passed both invocation smoke checks.
Local receipt: `build/value-bottom-smoke/20261127T165704Z-uy9gwjld/receipt.json`.

### Engine Program ownership

The private Engine accepts single-module typed source directly.
`check_values` proves an `i32 main()` entry and reports its instruction count.
`compile_values` proves the same entry and retains its immutable Program in the
Engine registry. The byte-input counterparts require `i32 main(ref u8[] data)`.
Both entry modes share source-size admission and independent verification.
Both check-only paths recheck the deadline after proof returns, before reporting
the instruction count.

`compile_values_until` accepts an absolute monotonic deadline for either entry
shape. The compiler checks it around signature and origin analysis, between
body-lowering steps, during canonical verification and before retaining the
Program in the registry. Expiry drops the candidate without charging retained
Program memory. For an Engine created with a policy, both entry modes use
`compile.deadline_ms` for checking and compiling. An explicit earlier
deadline narrows that ceiling. The Engine checks source size, lexical token count,
body delimiter depth, and emitted instruction, function and register counts
against the policy. The source scan shares the compile Fuel and deadline.
It excludes comments, whitespace and EOF from the token count and excludes the
outer function brace from the depth count. It reports the first excess token
or opening delimiter before lowering. It skips the scan when the source byte
count bounds both counts. Typed lowering also enforces the policy depth on the
existing semantic expression and control/scope depths, including recursive
operands introduced by operator precedence without any delimiters. It reports
the source byte where lowering would exceed the limit. The compiler's built-in
semantic ceiling remains 32. Function return and parameter types and explicit
local annotations also use the policy depth. Scalar and nominal names are
leaves of depth one. Each Option, Result, array or shared byte slice adds one
layer over its deepest child. Rejection points to the first layer that would
exceed the limit. The built-in ceiling of four Option/Result wrappers still
applies. The same policy also narrows the record layout compiler's ceiling
of 16. A scalar-only record has depth one. Each nominal field adds one layer
over its child layout. The existing layout walk checks each declaration,
including unused records, and reports a policy denial at the name of the
record whose layout exceeds the limit. The image check also
counts distinct types before verification and retention. It merges the interned
typed catalog with ordinary instruction metadata, counts shared byte views once,
and includes their u8 element type. The scan uses the same deadline and fixed
scratch storage, and skips policies that already cover the image's upper bound.
Both entry modes debit one compile Fuel unit per source byte, then share the
remaining policy balance across the token scan, type scan and independent proof.
The proof prepays its fixed header preparation, uses the canonical verifier's
existing charges and debits each instruction visit in the typed ownership and
byte-view proofs. The typed visits also check the compile deadline. Exhaustion
during proof leaves the Program registry and retained memory untouched.
Signature scanning, typed function-plan preparation and the top-level lowering
walk share the compile deadline. The initial binding proof and enabling
`Result` tracking also use this budget. At function entry, binding authentication,
the 16-slot view scan and the view-table reset also check and debit the same
budget before switching the active function.
Scalar formals charge their binding write. Borrowed formals use the same
budget for view authentication, free-slot selection and descriptor
publication. Owning formals check the budget when marking the slot live.
At function exit the view scan and the write of the instruction and register
end indices also use that budget. A stop before the write leaves both indices
untouched. Explicit, implicit void and propagated error returns each spend one
unit and check the deadline after cleanup, before emitting the return instruction.
The three top-level stages each prepay their existing 4,096-unit batch. Returned
view origin inference checks the deadline between function walks and prepays
one Fuel unit per byte of each visited body, including the closing brace.
The origin walk checks the deadline within token and type parsing batches,
including trivia. A fixed-point revisit charges the body again. The staged lowering drivers for
nested scopes, expressions, cast lookahead, arguments, constructors, Buffer
calls and view indexing also prepay each existing batch and check the deadline.
Explicit owning local type annotations use that balance for their parser and
catalog work, in 4,096-unit batches checked against the deadline. Fuel exhaustion
or expiry discards the candidate catalog without publishing the parser cursor.
Local declaration lookahead, the binding name, the initializer separator,
the statement terminator and explicit shared-byte view annotations charge the
metered lexer, including work spent scanning trivia. A view annotation publishes
its cursor only after all four tokens have been accepted. Assignment lookahead,
operators and terminators use the same metered lexer for scalar, owning and
view destinations, including assignments in loop headers. Return, discard and
expression statements also meter their consumed keywords and punctuation,
including trivia following the statement terminator. Classic for-header
lookahead charges each lexer visit across the initializer, condition and
post-expression. The first pass over a classic for post-expression uses scratch
IR. Its rewind checks the deadline and prepays one unit per discarded register,
constant and instruction before clearing the tail. While and for lowering use the same balance for header and
body delimiters, including validation of a body reached only for diagnostics.
The same balance covers the break and continue keywords and their terminators.
Loop lowering charges the synthesized condition, guard, backedge and forward
exit instructions, and each patch to a continue or exit edge. The final exit
jumps share one deadline check and reserve the full patch cost before writing
any of their destinations.
Standalone blocks also charge the opening and closing braces, including
lexer work for trivia after either brace.
If and switch lowering also meter the tokens they consume for branch delimiters,
case patterns and payload bindings, including arms checked for diagnostics.
Short-circuit Boolean lowering checks the deadline and prepays its slot and
guard, the continuing operand's store and jump, the guard patch and skipped-edge
jump, and the final slot read. A terminal operand shares the join and spends no
Fuel for the store and jump that it omits.
Continuing branch joins check the deadline and charge each jump patch and
the extra jump used to normalize different ownership states. Two jumps that
share a destination are validated and charged together before either is patched.
Switch lowering charges the CASE patches and the unmatched-case instruction.
It also meters activation of a synthetic diagnostic subject and cleanup of a
subject restored for unreachable-tail diagnosis.
The lookahead that detects blocks in conditions or statement operands charges
the same lexer visits. It leaves lexical errors to actual lowering and stops
immediately on Fuel exhaustion or deadline expiry.
Postfix receiver and value-arm tail lookahead also meter each lexer batch,
including trivia and scans of sources larger than 4,096 bytes. They preserve
lexical diagnostics and keep the original parser cursor unchanged.
Advisory scans that decide whether to save entry bindings for a subscript,
method, later argument, slice endpoint or binary operand share the same
budget. They defer lexical errors to the real parser and propagate a stop
before saving the candidate bindings.
Byte-view indexing and slicing share one metered range probe, including
trivia between the two dots. Raw lowering and terminal-operand diagnostics
also debit their consumed delimiters. The staged index driver charges its
existing lexer batches.
When a call operand terminates, diagnostic lowering of the remaining
arguments meters commas, shared-view argument prefixes and the closing
parenthesis on the same compile balance.
Text predicates meter their call tokens, and Buffer diagnostics meter
argument prefixes, separators and terminal method closing parentheses.
Binary suffix diagnostics meter the operator advance and its following
trivia before checking the right operand.
Primary operands meter literal, name and namespace token advances. Name
lowering reuses its lexer snapshot to consume a successfully scanned token
without rescanning the intervening trivia.
Local and function name resolution also debit the compile balance at each
lookup stage, including chunks of up to 64 spelling bytes. This covers local
reads and writes, duplicate bindings, and call target resolution.
Byte-view length and Option/Result predicates debit lexer visits for the
dot, property name and following trivia. Byte-view length also prepays its
existing ownership and IR stages using the same compile balance.
Diagnostic forks share the live balance with their parent, including when
they discard the temporary IR and bindings. A terminal operand's Program and
loop-state copies each prepay a 4,096-unit batch. Their temporary vectors are
handed to the diagnostic only after both copies and a final deadline check.
The diagnostic also checks the deadline and charges 81 units before copying
the current bindings or saving them before return or loop-transfer cleanup.
Explicit release of temporary operand and propagation snapshots checks the
deadline and prepays 81 units per removed row before changing the pool.
Propagation checks the deadline and spends one unit each for its forward
jump and successful CASE patch, two for the mismatch instruction and its CASE
patch together, and one for patching the jump to the continuation.
Propagation also releases its scratch rows when the candidate is rejected,
preserving the error that stopped compilation.
Synchronous operations inside each admitted batch still run to their next boundary.

After verification, compilation prepays a 4,096-unit layout batch, one
allocation, one unit per 64-byte block of the native snapshot, and one Engine
registry row. The native bridge reads the initialized snapshot vector's element
width before it allocates backing storage. The deadline is checked around
layout preparation, snapshot allocation and copy, and again at Engine admission.
Fuel exhaustion at this boundary leaves the snapshot unallocated.

The private Engine can adopt an independently verified typed Program. Its
registry charges the SDK snapshot vector's allocated bytes once at admission.
The Engine's preallocated registry accounts for the inline owner. Instances pin
the same immutable snapshot. Program release prevents new pins, and the last
Instance destruction drops the snapshot and refunds its backing.

The standard Windows Engine fixture exercises two pins, release-before-destroy,
exact and one-byte-short retained limits, and a zero retained balance after
destruction.

### Engine-owned invocation

A policy-owned Engine can prepare either typed entry shape with
`prepare_policy_value_instance`. It rechecks the run settings against the
Engine's policy and requires `main::main` with empty requires and grants.
The run's memory limit includes eager native backing and the remaining heap
allowance. The run sets Fuel, Buffer object size, input length and the monotonic
deadline used during preparation and stepping. The fixed frame, owner and
descriptor pools require ceilings of at least 32, 32 and 48 respectively.

Preparation copies the input and checks the deadline before publishing the
Instance, its Program pin and its current memory charge. The Windows Engine
fixture verifies that an expired preparation leaves all three absent. It also
verifies two independent inputs to a shared Program, terminal memory refunds
and Program release while both Instances still hold pins.

A trusted unconfigured Engine can prepare a typed Instance with an explicit
typed heap ceiling. The Engine reserves the native vector backing and a
conservative ceiling for dynamic frame and Buffer storage before preparation.
The native projector lends the sole saved invocation to Fairy C. Each
`step_instance` or cancellation reacquires the pinned Program and
authenticates the snapshot before dispatch.

Pending, returned, trapped and cancelled events carry the remaining Fuel.
Terminal execution discards the owner and refunds its reservation. Destruction
reclaims a paused owner before releasing its Program pin. The Windows Engine
fixture interleaves two Instances after releasing their shared Program, then
checks a return of 42, independent cancellation, and a zero Instance reservation.

The private timed preparation accepts an absolute OS monotonic deadline.
An expired preparation returns before it publishes an invocation. Steps
check the deadline before dispatch and before exposing a pending or returned
event. Expiration discards the invocation with its remaining Fuel and
refunds the reservation. Repeated cancellation preserves the terminal
cause already stored on the Instance.

Timed batches also check the clock before each instruction visit and each
resumed predicate chunk. Expiry runs the same typed cleanup and preserves Fuel
charged by completed work. The focused Windows Engine fixture expires the
clock after one visit in a 4096-visit step and compares that balance with a
one-visit control sharing the same Program.

Each batch also shares one scan allowance among UTF-8 and equality instructions.
The Engine supplies 4,096 work units per step. An advance reserves up to 256
bytes or byte pairs from that allowance, limited by the remaining window.
Unequal-length equality reads no payload and consumes no scan units. Invalid
UTF-8 and an early byte mismatch consume the offered span. Exhaustion defers
the next scan advance with its PC and cursor intact. Ordinary instruction
visits retain their separate limit. Guest Fuel still follows the full
instruction price charged at scan start.

The private Engine check accepts an in-memory source with exactly
`fn i32 main(ref u8[] data)`. Lowering and the independent verifier both
check the entry shape and prove its body. Check opens no guest input file,
retains no Program, creates no Instance, and dispatches no guest instruction.

A trusted unconfigured Engine can also retain a verified byte-input Program.
Each prepared Instance copies up to 1 MiB once into its own charged readonly
root. The entry receives a view of that root. Ranges and scans use the
existing view registry, and cancellation or destruction releases the backing.
Preparation is synchronous. With a deadline, the input copy checks the clock
before each chunk of up to 4 KiB and the Engine checks again before publishing
the Instance. The copy reserves its backing once. Expiry between chunks drops
the unpublished prefix without attaching a root, descriptor or Instance
reservation. Expiry after the input view is bound closes the view and drains its
root before returning. If rollback reports an invariant failure, the Engine
preserves the original preparation diagnostic and quarantines live children.
Published terminal events remain observable. The Windows Engine fixture injects
cleanup failure during both partial-copy and post-binding deadline rollback
and checks that no new reservation or Program pin is published. Interruption
within other single-visit bulk operations remains open.

## Verification and follow-up

The focused runner is `python -B tools/verify-value-view-execution.py`, with
`--discover` and `--profile development|release|all` selectors. Verification
results are recorded in [Windows evidence](../evidence/value-view-execution-windows-20261107.json)
and the [input manifest](../evidence/value-view-execution-inputs-windows-20261107.json).
Implementation commit: `10db833`.

Both Windows profiles passed 24 native groups: eight new view execution/proof
groups, fourteen native Buffer/value/registry regressions, and two focused source
regressions. Actual byte reads cover nested ranges, aliases after parent close,
logical moves, empty windows and mutation after last close. The independent
proof rejects pinned owner changes/transfers, stale/moved bindings, malformed
operands, undefined scalar inputs and incompatible origin joins/backedges.
Caller and callee simultaneously use logical view0 over distinct roots.

The actual driver cleanup boundary is called after a zero-Fuel read failure
with two live aliases. It releases the physical read lease and registry metadata
before draining all native root/frame backing; the original error is preserved.
Other fixtures exercise range/read bounds, exact Fuel boundaries and terminal
failure with live views. Existing no-view exact Fuel/quota tests still pass.
The admitted 32/rejected 33 conditional-depth fixture is byte-identical and
executes in both profiles without native stack overrides.

All 221 inputs match checkout and Git raw bytes; all 210 production modules are
LF. Both profiles use fresh locked byte-identical mirrors without historical
result reuse. Full language/public CLI/native Fuel matrices, Linux, allocator/OOM
injection, general stack/performance and clean-machine delivery were not run.

The [source successor](value-view-source.md) now connects the whole-view
signature `bytes::view(ref Buffer) -> ref u8[]`, ranges, lexical bindings and
nonlocal cleanup. Its own evidence owns source behavior; this receipt retains
its original 24-group scope. Next: copy-from-view and general reference
parameter/result composition. Public
AllocError, text/I/O, full Engine/Instance/host behavior, isolation and delivery
remain part of the broader implementation objective.

Successor: [Buffer view copying](value-view-copy.md) now copies a selected readonly
window into an independent owning Result. Its new112/kernel/source evidence is
recorded separately; the verification counts above retain their historical scope.
