# Engine compilation memory admission

The owning Engine now uses `module_budgeted_compile` for ordinary, input, output
and input-output Programs. It enforces a separate compilation working ceiling
and the remaining tracked Engine ceiling before allocating its incoming Entry
vector. Existing Index backing stays charged while the compiler owns it. This
extends [persistent retention](runtime-engine-program-memory.md) and the
[bounded compiler](compile-memory.md); Instance/input/output/host accounting and
native stack containment are still incomplete.

## Accounted classes

The reviewed native bridge reports emitted type widths and actual SDK vector
backing bytes. Fairy performs checked arithmetic and all quota decisions.

| Class | Ordinary/output | Input/input-output |
| --- | ---: | ---: |
| Existing Index Vec8 backing | 173,760 | 173,760 |
| Incoming owning Entry Vec8 | 640 | 1,024 |
| Conservative lowering heap, including scratch and old/new growth | 66,630,144 | 66,630,144 |
| Required working allowance | 66,804,544 | 66,804,928 |

Entry is 80 bytes and InputEntry 128 bytes. Index contains one immutable Stored
in an eight-element backing block; Stored is 21,720 bytes. The 48-byte vector
descriptor and inline Snapshot/Table are not added again as separate heap
allocations. The caller constructed Index before transferring Entry: denial
does not undo that earlier external allocation. It consumes/destroys the supplied
Entry without allocating an additional incoming block.

The lowering reservation includes three staged evaluation scratch vector kinds;
the [bound proof](compile-memory.md#working-bound) and emitted-width checks own
its assumptions. All four modes still fit the 67,108,864-byte policy.
This is a conservative reservation, not observed physical heap consumption.

`create_with_compilation(count_limits, control_limit, retained_limits,
working_limit)` accepts a positive working limit up to 268,435,456 bytes. Existing
creation functions use that maximum, matching the accepted compile-policy ceiling.
This is private configuration; immutable public policy binding remains separate.

Let C be fixed control, P existing retained Programs, H Index plus incoming
backing, W the lowering bound and R the next persistent Program reservation:

```text
working check: H + W <= working_limit
tracked check: C + P + H + max(W, R) <= engine_limit
```

The separate per-Program and Program-set limits still apply to R. Input/output
payloads and live Instance execution costs are not yet part of C or P. These
equations cover the named classes, not every Engine allocation or process RSS.

## Preparation and commit

The early native guard authenticates owner/reentry, then calls Fairy B21 with
zero facts to reject closed, exhausted, count-limited or impossible fixed
retention states before observing the supplied source owner. It then observes
actual backing/type-width facts and calls B21 again under the same OS guard.
Admitted preflight records historical reservations but spends no epoch or ID.
Working/combined rejection and incoming reserve OOM therefore allocate no
incoming block or consume an admission epoch.

The wrapper invokes no guest or host callback before ordinary operation admission.
SDK reserve cannot reenter the Engine. Another Engine may still cause Busy at
that later guard acquisition; preparation does not promise later admission.
Actual compile independently rechecks current budgets, measures incoming backing
and uses a new phase-0 Plan. The selected compiler's exact pre-freeze check is
narrowed to the remaining combined budget. Lowering scratch and persistent storage
are exclusive, while Index and incoming backing remain conservatively charged.

An admitted image/Stored/outer-handle OOM preserves the reservation peak, destroys
all unpublished owners and publishes no Program/ID. Source failure preserves
original diagnostics. Private quota maps to status 8 and SDK OOM to status 6.
Only successful owning publication advances the object ID. Once ordinary
admission has begun, source/compile failure still consumes its operation epoch.

## Observations and typed transport

`program_memory` adds `working_limit` and `working_peak`. `program_peak` remains
the Program-only reservation high-water mark. `tracked_bytes` is current fixed
control plus actually retained Program backing; no scoped compile is observable
during synchronous nonreentrant preparation. `tracked_peak` is the historical
maximum combined reservation, including compilation. It is no longer the sum of
independent control and Program peaks. Destroy/owner moves preserve historical
peaks; released pins remain charged until actual final-owner reclamation.

Typed source compilation records the largest admitted heap reservation from
lowering, including snapshot growth overlap, diagnostic copies and loop origin
work. The Engine records the peak after the temporary owners have been released,
including when lowering returns an error. The combined peak adds the live
control, Program and external backing at that point. Check-only admission
applies the same ceilings and leaves the Engine's counters untouched.

The current transport pins 36 typed bindings and compares all 51 reviewed layouts
against actual emitted declarations. Entry/InputEntry and a new Instance witness
fix the concrete types used for backing facts and sizeof. Instance is 120 bytes;
using an old numerical generated type ID can otherwise select an unrelated
struct after metadata changes. Current inline Engine is 736 bytes; control heap
is 7,872 bytes for one slot and 62,976 at all-64 counts.

## Typed verifier equivalence Fuel

Typed verification and retention prepay each catalog stage before advancing.
The fixed record initialization costs 641 units. Record rows and layouts
cost 17 each, dependency batches cost 16, and type rows and catalog setup
and finish cost one each. An empty catalog costs 1,267 units, and adding one
single-field record adds 33 units. Verification charges structural work as it
advances: one unit per header, slot, function, parameter, entry and final check,
and nine per CALL row (arity and eight arguments). A complete structural pass
costs 451 units. Retention charges one unit before each of the 16 frame slot
visits, then one before aligning each function. This uses 17 units for one
function and 32 at the maximum of 16. The publication charge is admitted only
after those visits finish, before allocating the snapshot.

Canonical type equivalence separately charges one compile
Fuel unit for each type row and one for each comparison, before accessing
the candidate nodes. Matching duplicate types stop at the first equivalent
row. The 64-node catalog allows at most 2,080 additional units (64 rows and
2,016 comparisons). Retention uses the same classification routine to build
the immutable codec layout and charges its own visits against the remaining
compile Fuel. Both passes check the absolute deadline before each debit. Layout
admission must finish before allocation of the retained Program snapshot.

## Configured compile deadlines

The private Engine takes the duration from its owned Policy and samples
Windows interrupt time. The same absolute deadline crosses project collection,
entry selection and executable compilation. Retained host compilation carries
it across lowering, verification and retention. Expiry at a checked boundary
returns a deadline diagnostic with no source location. The publication check
precedes adding the Program to the Engine or advancing its ID.

Configured Windows project collection samples the same deadline before
root reinspection, before opening each declared member, before final
revalidation and before publishing the native snapshot. An expired collection
closes its member and root handles, produces no Snapshot, and returns the
source-less deadline diagnostic before compiling or assigning a Program ID.
The collector uses synchronous OS I/O. A file operation already in progress
returns to the next checkpoint before expiry is delivered.

The Windows Engine verifier set an exact deadline between the first source
read and a missing second member. Without expiry the same project reported
acquisition failure. With expiry it reported a deadline, left the process
handle count and SDK heap unchanged, and preserved the next Program ID.
Both profiles also passed the separate final publication control. Local
Engine receipt: `build/runtime-engine/20261120T231632275851Z/receipt.json`.
The native collector tested expired and future deadlines using the real OS
clock in both profiles: `build/anchored-sources/20261120T231507642754Z/receipt.json`.

All four module compile modes sample the same absolute deadline before each
source-context advance. An advance admits one file boundary, packs a metadata
row, checks a sealed name of up to 64 bytes, or moves to the next phase.
Lowering borrows the initialized bytes from the selected Index. Expiry
discards the incomplete context before signature or body lowering. The
ordinary and output-only syntax classifier uses the staged source-context and
token scanners with a deadline check before each advance and before observing a
complete token.
Literal collection samples before every bounded advance and before assigning the
finished candidate to the image Builder. An expired collection leaves the
Builder untouched and returns the source-less deadline diagnostic. Indexed
signature scans sample before each advance and before returning the complete
Table. This covers the initial scan in all four modes and the reference
signature rescan for retained ordinary and output-only compilation. Advisory
returned-slice origin inference samples before and after each function-body
walk within its fixed point. This covers preparation of returned-reference
bodies and post-body reference binding in both retained ordinary and output-only
compilation. Scoped record preparation checks before each
declaration, field resolution or layout validation advance and again before
returning the completed table. The compiler also checks before body
preparation, before each function, and before
each control advance or pending semantic child. A child already running returns
to the next checkpoint before expiry is delivered. The compiler samples again
after lowering and before freezing the literal image or entering ordinary
admission. Ordinary verification samples the same deadline between proof
phases and before each instruction in canonical CFG, recipe flow and origin,
executable CALL, and returned-reference lifetime scans. The legacy route
carries the deadline through both its scalar verifier and its subsequent
reference admission. Timed ordinary verification uses the staged literal
image proof and samples before each catalog or payload stage and before
accepting the complete image. Each UTF-8 stage validates at most 259 bytes.
Reference recipe definition scans sample before each instruction and each
formal-coverage register. Timed ordinary verification also reuses staged
reference root preparation, which samples before each site or round
transition and before returning the complete plan. A site can scan up to
256 call or return instructions. The ordinary selected-place proof checks
before and after its presence scan and before each graph instruction. This
includes the structural checks for unreachable instructions. Timed ordinary
record metadata preparation reuses the staged layout and binding traversal,
sampling before each advance and before returning the prepared metadata.
Timed ordinary array-list metadata checks before each span visit, every
batch of at most 256 padding entries, and before returning the result.
Copy metadata checks before each instruction and before returning, including
unreachable instructions. Individual copy validation is synchronous. Timed
slice parameter metadata checks each function partition, site, formal
register, and origin-coverage row. Reborrow metadata checks before each
instruction and each parent-site validation. Both check again before returning
their result. Array and record signature metadata check before each parameter
register or function result row and before returning the completed plan.
The staged input
and output proof drivers
sample once before each bounded proof advance. Input-only compilation uses its
separate proof with the output gate closed and checks again before returning
the completed proof. Expiry ends the compile with
the source-less deadline diagnostic and releases the image and any active
reservation. After a complete output proof, the compiler checks the same
deadline before list, place, CALL cost, execution heap and capture planning,
and again before allocating the retained Program. Both place-requirement
scans sample before each instruction and before returning a plan, including
the scans inside execution heap accounting in all four compile modes.
Array-list scratch planning checks before scanning, before each instruction,
and before returning a complete plan. The final Engine publication check
precedes registration.

The Windows verifier advanced the clock to the exact deadline in the first
source copy for both output entry modes. Each compile copied exactly 64 bytes
and entered zero proof stages. The tracked Program ledger and SDK heap returned
to baseline, and the next successful compile still received Program ID 1.
Development and /O2 both passed with zero live SDK allocations on exit.
Local receipt: `build/runtime-engine/20261120T234128105707Z/receipt.json`.

The Windows verifier advanced the clock to the exact deadline inside the
canonical proof for both profiles that admit output. Each compile stopped
before the next Program storage allocation, left the retained ledger and SDK
heap at baseline, and preserved the next Program ID. One tick before expiry
the same configured compiler admitted the Program. Development and /O2 both
passed with zero live SDK allocations at exit. Local receipt:
`build/runtime-engine/20261120T233149911244Z/receipt.json`.

The Windows Engine verifier expired the compile while its first body request
was pending in each output entry mode. The driver entered zero semantic
children and zero proof stages. Program retention and the SDK heap returned to
baseline, and the subsequent successful compile received Program ID 1. Windows
development and /O2 passed with zero live SDK allocations at exit.
Local receipt: `build/runtime-engine/20261120T235052748018Z/receipt.json`.

The standalone body-lowering comparison passed 30 development groups. Its
30-group release invocation hit the Fairy C 60-second MSVC command limit.
A single /O2 image passed four selected comparison and default-stack depth
groups. Local receipts: `build/body-lowering-deadline-regression/development/receipt.json` and
`build/body-lowering-single-image/receipt.json`.

The Windows verifier expired collection after its first staged literal in both
output entry modes. No further collection advance or proof stage ran. A direct
collector case also preserved a prepopulated Builder. The Engine kept its next
Program ID and returned the SDK heap and retained Program charge to baseline.
Windows development and /O2 passed with zero live SDK allocations at exit.
Local receipt: `build/runtime-engine/20261121T000534935666Z/receipt.json`.

The Windows verifier expired each indexed signature scan after accepting the
first of two function signatures. It covered the initial scan in both output
modes and the post-body reference signature rescan in output-only mode. No
further scan advance or proof stage ran. The SDK heap and retained Program
charge returned to baseline, and the next successful compile received Program
ID 1. Windows development and /O2 passed with zero live SDK allocations at
exit. Local receipt: `build/runtime-engine/20261121T001507901261Z/receipt.json`.

The Windows verifier expired the deadline after the first successful origin
body walk. It covered body preparation in both output modes and the output-only
post-body reference binding pass. Each rejection reported a source-less deadline
before another walk or a proof advance, restored the Engine ledger and SDK heap,
and preserved the next Program ID. Development and /O2 passed with zero live
SDK allocations at exit. Local receipt:
`build/runtime-engine/20261121T002541558630Z/receipt.json`.

The Windows verifier expired both output modes after resolving the first
record's fields. Each compile avoided further record advances and proof work,
preserved the next Program ID and restored the retained Program charge and
SDK heap. A direct scanner case accepted the layout one tick before the
deadline and rejected it at the deadline after the final layout check.
Development and /O2 passed with zero live SDK allocations at exit. Local
receipt: `build/runtime-engine/20261121T003403167586Z/receipt.json`.

The Windows verifier advanced the clock to the exact deadline during the
first batch of an unfinished block comment in the output-only syntax
classifier. No subsequent lexer advance, literal collection or proof ran.
Program retention and SDK heap returned to baseline and the next
successful compile still used Program ID 1. Windows development and /O2
passed with zero live SDK allocations at exit. Local receipt:
`build/runtime-engine/20261121T004315648470Z/receipt.json`.

The Windows verifier expired input-only compilation independently during
source-context collection, literal collection, signature scanning, origin
inference, record scanning, body lowering and canonical proof. At proof
expiry only one proof advance ran and no subsequent retention allocation
was attempted. Each rejection restored the SDK heap and Program charge.
The same input-only source compiled one tick before expiry with Program ID 1.
Windows development and /O2 passed with zero live SDK allocations at exit.
Local receipt: `build/runtime-engine/20261121T005147394912Z/receipt.json`.

The Windows verifier expired ordinary module compilation during source-context
collection, syntax classification, literal collection, signature scanning,
both origin inference passes, record scanning and body lowering. The
rejections restored the SDK heap and Program ledger. Both ordinary source
profiles were retained one tick before expiry. Windows development and /O2
passed with zero live SDK allocations at exit. Local receipt:
`build/runtime-engine/20261121T010442458057Z/receipt.json`.

The Windows verifier advanced to the exact deadline inside the first CFG,
recipe-flow or reference-lifetime instruction of each ordinary profile. Six
cases stopped before a second proof instruction or retention allocation,
restored the SDK heap and Program charge, and preserved the next Program ID.
Both Windows profiles passed with zero live SDK allocations at exit. Local
receipt: `build/runtime-engine/20261121T011508635459Z/receipt.json`.

The Windows verifier expired each of six post-proof checkpoints in both
output-capable compile modes. Each rejection skipped the next preparation
stage and made zero further SDK allocation attempts. The SDK heap and Program
charge returned to baseline, and the next successful compile used Program ID 1.
Windows development and /O2 passed with zero live SDK allocations at exit.
Local receipt: `build/runtime-engine/20261121T012309774139Z/receipt.json`.

The Windows verifier advanced to the exact deadline during each available
place scan across the four compile modes. In all 12 cases, compilation stopped
before a second instruction in the target scan or another SDK allocation.
The SDK heap and Program charge returned to baseline, and the next successful
compile used Program ID 1. Windows development and /O2 passed with zero live
SDK allocations at exit. Local receipt:
`build/runtime-engine/20261121T013738359375Z/receipt.json`.

The Windows verifier advanced to the exact deadline during array-list scratch
planning in ordinary, input-only, output-only, and input-output compilation.
The six cases include both planning passes in each output-capable mode. No
later instruction or SDK allocation was attempted, and the heap and Program
charge returned to baseline without consuming a Program ID. Both Windows
profiles passed with zero live SDK allocations at exit. Local receipt:
`build/runtime-engine/20261121T014545022819Z/receipt.json`.

The Windows verifier advanced to the exact deadline after validating the
first 258 bytes of a text literal whose three-byte scalar crossed the
256-byte cut. The next image chunk and further proof did not run. The Program
ledger and heap returned to baseline without consuming a Program ID. The same
source compiled one tick before expiry. Windows development and /O2 passed
with zero live SDK allocations at exit. Local receipt:
`build/runtime-engine/20261121T015538551853Z/receipt.json`.

The Windows verifier advanced to the exact deadline on the first recipe
definition instruction or the first root-round transition in both ordinary
source profiles. All four cases stopped before a second probe or a new SDK
allocation and restored the ledger and heap without consuming a Program ID.
Windows development and /O2 passed with zero live SDK allocations at exit.
Local receipt: `build/runtime-engine/20261121T020446164516Z/receipt.json`.

The Windows verifier advanced to the exact deadline on the first graph
instruction for a source with selected-place assignment in each ordinary
profile. Both cases stopped before another graph instruction or SDK allocation
and restored the ledger and heap without consuming a Program ID. Windows
development and /O2 passed with zero live SDK allocations at exit.
Local receipt: `build/runtime-engine/20261121T021252854530Z/receipt.json`.

The Windows verifier advanced to the exact deadline during layout and binding
traversal for nested records in both ordinary profiles. All four cases stopped
before another metadata stage or SDK allocation. The ledger and heap returned
to baseline without consuming a Program ID. Windows development and /O2
passed with zero live SDK allocations at exit. Local receipt:
`build/runtime-engine/20261121T022614858583Z/receipt.json`.

The Windows verifier advanced to the exact deadline after the first list
padding batch or the first copy in both ordinary source profiles. All four
cases stopped before the next verification phase or another SDK allocation.
The ledger and heap returned to baseline without consuming a Program ID.
Windows development and /O2 passed with zero live SDK allocations at exit.
Local receipt: `build/runtime-engine/20261121T023418260264Z/receipt.json`.

The Windows verifier advanced to the exact deadline during the slice formal
register scan, reborrow instruction scan, or reborrow site traversal. All six
cases, using mutable parent and child slices in both ordinary source profiles,
stopped without an SDK allocation after expiry or a Program ID advance.
The ledger and heap returned to baseline. Windows development and /O2 passed
with zero live SDK allocations at exit. Local receipt:
`build/runtime-engine/20261121T024344600629Z/receipt.json`.

The Windows verifier advanced to the exact deadline on an array or record
parameter or return row, using both ordinary profiles with calls that pass
and return both aggregates. All eight cases stopped before further proof or
SDK allocation. The ledger and heap returned to baseline without consuming a
Program ID. Windows development and /O2 passed with zero live SDK allocations
at exit. Local receipt: `build/runtime-engine/20261121T025153342542Z/receipt.json`.

Source lowering, work between checkpoints, and cleanup remain synchronous.
Public Pending compilation, in-flight cancellation, and a latency bound for
the complete compiler remain open.

Windows development and /O2 verify rejection at the exact publication deadline
on all four module profiles and after anchored project collection. Publication
one tick before the deadline succeeds. Rejections retain no Program or SDK
allocation and leave the next Program ID available. Local receipt:
`build/runtime-engine/20261120T113808949152Z/receipt.json`.

## Compile source charges

Ordinary Engine compilation now holds a separate charge for the selected
Index and its incoming vector while the synchronous compiler owns the
selection. Source ownership counts against the working and combined limits.
It also reduces the combined headroom for retained Programs and Instance
payloads. The ordinary compile refunds the source charge when the compiler
returns, before publication. Working and combined peaks remain historical.
The Windows x64 inline Engine layout grows from 792 to 800 bytes.

Windows development and /O2 verified exact admission, one-byte-short
rejection, refusal of mismatched and duplicate refunds, and preservation of
other owners' charges. The native tests ended with zero live SDK allocations.
The locked /O2 CLI returned 77. Local receipt:
`build/runtime-engine/20261121T033444048057Z/receipt.json`.

The Engine-owned ordinary compile described below uses the same ledger
across caller returns.

## Engine-owned ordinary compile

The private Engine can start one ordinary compile, step it, observe its
status, cancel it and detach its terminal status. The Engine owns the selected
Index and the source preparation cursor. Each Preparing step advances one
source batch. Prepared returns before IR lowering. The following step lowers
and independently admits the Program, with the existing deadline checks.
Program IDs are assigned only on publication. A terminal status remains
observable until detached, including after a repeated step or cancel.

At each step or cancel the Engine compares the original absolute deadline.
Cancellation before the deadline and expiry at the deadline both release the
selected Index. Program publication and failed admission also release that
source charge. The Engine's fixed work and Entry vectors are charged at
creation and freed at destruction. Destruction refuses a live compile so the
owner can cancel it first. The public CLI continues to use synchronous
compilation.

Windows development and /O2 verified one batch per Preparing call, distinct
Prepared observation, execution of the resulting Program, stale ID rejection,
and stable cancellation and expiry causes with exact source refunds. Both
profiles ended with zero live SDK allocations at default stack settings. The
fixed vectors charge 42,944 bytes and the inline Engine grows by 96 bytes.
An earlier inline cursor caused Windows development exit `0xC00000FD`.
Moving the cursor to the charged fixed vector resolved that failure. Local
receipt: `build/runtime-engine/20261121T035836301837Z/receipt.json`.
The locked /O2 CLI build returned 77 and passed its contract checks.

Lowering and verification within the Prepared step still run synchronously.
The remaining compile profiles, bounded steps through those phases and
in-flight cancellation remain open.

## Engine-owned lowering handoff

An ordinary compile now returns Lowered after IR lowering. The Engine owns
that candidate and its literal builder until a later step independently
verifies and admits the Program. Source data and the candidate backing are
both charged while Lowered is observable. Admission checks combined headroom
with the candidate still live. Program IDs are assigned only after proof
and publication. Cancellation, expiry, candidate allocation failure, and
failed Program admission release the unpublished backing.

The candidate vector allocates on the Prepared step and returns its backing
on the terminal transition. Its descriptor adds 48 bytes to the inline
Engine. Lowering and proof each still drain synchronously within a step.
The remaining compile profiles and in-flight cancellation remain open.

Windows development and /O2 verified that Lowered has no Program ID, its
charge matches live SDK bytes, and successful admission produces an executable
Program. The same checks covered cancellation and exact-deadline expiry from
Lowered, allocation failure before lowering, and literal-image quota rejection
during admission. Both profiles ended with zero live SDK allocations. Local
receipt: `build/runtime-engine/20261121T041047288327Z/receipt.json`.
The locked /O2 CLI build returned 77 in the quick start.

## Resumable ordinary literal collection

The Engine advances one literal collection batch per step while the ordinary
compile reports Prepared. The existing 4,096-unit metadata allowance applies
to each advance. The source and builder stay pinned across calls. A fresh,
private builder needs no copy from an existing image. The next stage consumes
the completed literal index and its matching builder.

The fixed compile-work vector adds 43,328 bytes (42,304 to 85,632 bytes).
The candidate backing is allocated and charged once. Cancellation during the
literal pass returns its full charge and the source charge. Program publication
still follows independent admission. Indexed signatures, body lowering,
reference-signature binding, and proof still drain within their respective
steps.

Windows development and /O2 verified the incremental batch counts, cancellation
during collection, candidate OOM, image quota failure, and execution returning
77 after successful admission. Both profiles ended with zero live SDK
allocations. Local receipt:
`build/runtime-engine/20261121T043355613653Z/receipt.json`.
The locked /O2 CLI returned 77 and passed its contract suite, including the
Windows process adapter.

## Resumable ordinary indexed signatures

Once source preparation and any required literal collection complete, each
Engine call advances the indexed signature cursor under the existing
4,096-unit metadata allowance. Compile remains Prepared until body lowering
finishes. The exact selected Entry and source context stay pinned. The
signature cursor lives in the charged candidate backing and adds no fixed
Engine control charge. Cancellation or expiry discards the unpublished
candidate and source; there is no Program ID before final admission.

Body lowering consumes the completed signature table. The pending reference
route binds parameters, results and inferred origins from that same pass.
The synchronous routes keep their existing deadline and admission sequence.
Body lowering, origin inference and independent verification still drain
inside their respective steps.

Windows development and /O2 verified monotonic per-call batch counts on scalar
and literal-bearing source, exact-deadline expiry before signature completion,
candidate and source refunds, and execution returning 77 after admission.
Both profiles ended with zero live SDK allocations. Local receipt:
`build/runtime-engine/20261121T045048395849Z/receipt.json`.
The locked /O2 CLI returned 77 in the quick start.

## Resumable ordinary body control

The private Engine reports Lowering after signatures finish. It preserves the
current function, lexer, lexical bindings, loop state, body control cursor and
partial IR across calls. Each call advances one control batch, completes one
requested semantic child, or handles a setup or finalization stage. Control
batches use the existing 4,096-unit allowance. Lowered becomes visible after
all bodies and reference metadata are complete. Independent Program admission
follows.

The candidate uses one SDK allocation of 39,920 bytes. The default eight
slots would require 319,360 bytes. Together with the 173,760-byte adopted Index
and conservative scratch reservation, that would exceed the 64 MiB compile
policy by 14,400 bytes. The Engine charges the exact backing before allocation
and returns the charge together with the Index on a terminal transition.

Windows development and /O2 verified multiple body control batches, expiry
at the exact deadline while Lowering, stable terminal diagnostics, and full
source and candidate refunds. Both profiles ended with zero live SDK
allocations. Local receipt:
`build/runtime-engine/20261121T051002326671Z/receipt.json`.
The locked /O2 CLI returned 77 in the quick start.

### Resumable function parameter binding

Function setup checks capacity for the full parameter list before recording
the instruction and register starts. Each subsequent binding step installs
one formal in declaration order and uses the lexical binding count to resume.
The setup Fuel charge covers these steps. The synchronous compiler shares
the same capacity check and binding handlers.

Windows development and /O2 verified one array and seven scalar formals
over eight steps, with no additional compile Fuel or SDK allocation attempts
during binding. Cancellation after the first formal and deadline expiry
after the second left the Program ID and registered bytes at zero and
restored the idle SDK heap. The completed call returned 77. Both processes
exited 0 with zero live SDK allocations. Local receipt:
`build/runtime-engine/20261129T100158884117Z/receipt.json`.

### Resumable first body token

After setting up the function scope and formal bindings, the compiler uses
the existing lexer cursor for the first body token and its qualified-name
lookahead. Each ordinary scan batch advances at most 16 transitions.
Literals continue through the lexer's staged literal scanner. The original
setup step pays compile Fuel once, and the body cursor holds the scan state
until it can hand the complete token to the statement parser.

Windows development and /O2 exercised a comment within the lookahead after
the first identifier. The compiler yielded across multiple lexer batches
without further compile Fuel or SDK allocation attempts. Cancellation and
policy deadline expiry registered no Program and restored the idle heap.
The successful compile returned 77. Both native processes exited 0 with
zero live SDK allocations. Local receipt:
`build/runtime-engine/20261129T093506060647Z/receipt.json`.

### Resumable loop jump patching

The body cursor patches pending while-loop breaks and for-loop continues
and breaks in batches of at most 16 instruction slots. The loop depth and
jump target stay fixed until the scan finishes. A for-loop resumes its
post clause only after resolving continues. The original control step
pays compile Fuel once for each scan, and the synchronous compiler shares
the range patcher.

Windows development and /O2 verified scans yielding at slots 16 and 32,
with no extra compile Fuel or SDK allocations on resume. Cancellation
during while-loop break patching and deadline expiry during for-loop
continue patching registered no Program and restored the idle SDK heap.
The completed nested loops returned 77 and both processes exited 0 with
zero live SDK allocations. Local receipt: `build/runtime-engine/20261129T101223857591Z/receipt.json`.

### Bounded for-loop post-clause rewind

The compiler type-checks a for-loop's post clause before lowering its body.
The Engine retains the saved code, register, and constant counts and the
validated binding in the unpublished candidate. Each rewind step clears at
most eight register rows and eight instruction slots (64 code bytes).
The compiler resumes body lowering only after the rewind restores all
three counts. The existing compile Fuel charge covers the entire rewind.
The synchronous compiler uses the same clearing routine.

Windows development and /O2 verified an eight-instruction rewind step
with no additional compile Fuel or SDK allocation attempts. Cancellation
and deadline expiry at that boundary left Program ID and registered bytes
at zero and restored the idle SDK heap. The completed loop returned 77.
Both native processes exited 0 with zero live SDK allocations.
Local receipt: `build/runtime-engine/20261129T095121931170Z/receipt.json`.

### Resumable for-loop post-clause replay token

After resolving continues, the compiler uses the existing body lexer cursor
to scan the first token of the for-loop's post clause. Each ordinary scan
batch advances at most 16 transitions, including qualified-name lookahead.
The original replay setup pays the compile Fuel charge once. Once the token
is ready, statement lowering uses a separate lexer state and preserves the
surrounding body's position.

Windows development and /O2 verified a comment spanning multiple lookahead
batches, with no additional compile Fuel or SDK allocations during the scan.
Cancellation and deadline expiry registered no Program and restored the idle
SDK heap. The completed loop returned 77 and both native processes exited 0
with zero live SDK allocations. Local receipt:
`build/runtime-engine/20261129T102157627302Z/receipt.json`.

### Resumable for-loop post-clause scalar assignment

Replay of an assignment to a named scalar slot retains the operator, old
value for compound assignments, lexer, and Pratt cursor in the unpublished
compile candidate. It scans the assignment operator, operand start, and
closing delimiter in separate batches. The existing expression driver
advances once per dispatch and spends one compile Fuel per advance, with
its existing charges for nested work. The store is emitted after the
whole operand and delimiter have been checked.

The Windows candidate grows from 62,752 to 99,216 bytes. The existing
candidate reservation charges all 36,464 additional bytes up front.
Grouped assignment targets, legacy operand children, and the synchronous
compiler lower synchronously.

Windows development and /O2 verified one replay operand advance with zero
SDK allocation attempts and one unit of Fuel on the finite-budget path.
Cancellation and deadline expiry at the same operand boundary returned
all compile storage without registering a Program. The completed loop
returned 77. Both processes exited 0 with zero live SDK allocations.
Local receipt: `build/runtime-engine/20261129T111256357138Z/receipt.json`.

### Resumable for-loop post-clause validation

With a deadline or finite compile Fuel, the Engine uses the same scalar
assignment cursor to check the post clause before entering the loop body.
The candidate records the original CALL count alongside its existing IR
watermarks. The completed check rejects CALLs even when the body cannot
reach the post clause, charges the existing rewind cost once, and then
clears the temporary IR in batches. Body lowering starts after the rewind.
The cursor and expression bank are reused for replay. The Windows compile
candidate adds eight accounted bytes for the CALL watermark.

Windows development and /O2 verified a single operand advance without SDK
allocation attempts and with one Fuel unit charged under a finite budget.
Cancellation and deadline expiry during validation registered no Program and
returned the compile storage. A CALL in an unreachable post was rejected.
The valid loop returned 77, and both processes exited 0 with zero live SDK
allocations. Local receipt: `build/runtime-engine/20261129T112347927976Z/receipt.json`.

### Resumable grouped scalar targets in for-loop post clauses

With a deadline or finite compile Fuel, the Engine scans the opening
parentheses, scalar name, closing parentheses and assignment operator
with the existing token continuation. Each dispatch advances the token
scan once, including across comments. The target retains the original
name offset and accepts up to 32 groups. Once the operator is known, the
existing scalar assignment cursor checks the operand and delimiter in
both pre-body validation and replay. The compile candidate grows from
99,224 to 99,240 accounted bytes. Selector targets and other statement
forms still use synchronous lowering.

Windows development and /O2 verified one Fuel unit per operand advance
under a finite budget, a loop result of 77, and CALL rejection when the
loop body cannot reach the post clause. Cancellation and deadline expiry
during validation and replay both registered no Program and returned the
compile storage. Both processes exited 0 with zero live SDK allocations.
Local receipt: `build/runtime-engine/20261129T113631574416Z/receipt.json`.

### Resumable control expressions

With a deadline or finite compile Fuel, the Engine advances the conditions
of `if`, `while`, and `for` and the subject of `switch` through the same
expression cursor used for post-clause assignments. The cursor and expression
bank are shared, so the compile candidate stays at 99,240 bytes. Each
expression advance keeps the existing one-unit Fuel charge. The control
frame resumes with the completed value, then performs its existing type and
delimiter checks. Legacy semantic children can still complete synchronously.

Windows development and /O2 verified all four paths. Cancelling or expiring
during the expression registered no Program and returned the compile
storage. An operand advance made zero SDK allocation attempts and charged
one unit under finite Fuel. Each completed Program returned 77. Both native
processes exited 0 with zero live SDK allocations.
Local receipt: `build/runtime-engine/20261129T115402188831Z/receipt.json`.

### Resumable scalar and explicit void returns

With a deadline or finite compile Fuel, the Engine uses the existing
return cursor to advance expression evaluation, terminator scanning,
reverse-order cleanup, and RETURN emission across calls. Cleanup visits
one pending place or local row per advance. Control expressions and
post-clause assignments reuse the expression state inside the return
cursor. The compile candidate grows from 99,240 to 99,960 accounted bytes.
Specialized reference and aggregate return lowering still runs synchronously.

Windows development and /O2 verified cancellation and expiry during
scalar expression evaluation and explicit void cleanup. Both stops
registered no Program and restored the idle heap. A finite-budget step
charged one Fuel unit and made zero SDK allocation attempts at each
tested boundary. Both completed Programs returned 77, and both native
processes exited 0 with zero live SDK allocations.
Local receipt: `build/runtime-engine/20261129T121540156358Z/receipt.json`.

### Resumable annotated local declarations

With a deadline or finite compile Fuel, annotated local declarations in
function bodies and `for` initializers use the shared statement cursor.
The cursor retains the type and initializer across steps and installs the
binding only after it checks the value and terminator. It reuses the
99,960-byte compile candidate and charges the existing one Fuel unit per
advance. Declaration names and their equals sign are prepared by the
existing synchronous header helper. Inferred and aggregate declarations
still use their existing synchronous lowering.

Windows development and /O2 verified cancellation and expiry during an
annotated initializer in both locations. Those stops registered no
Program and restored the idle heap. A finite-budget advance spent one
Fuel unit with zero SDK allocation attempts. Each completed Program
returned 77. Both processes exited 0 with zero live SDK allocations.
Local receipt: `build/runtime-engine/20261129T122939221018Z/receipt.json`.

### Resumable inferred scalar initializers

With a deadline or finite compile Fuel, the Engine advances ordinary inferred
initializers through the same expression cursor used by annotated
declarations. It shares the existing declaration classifier and binding
checks, derives the type from the completed value, and installs the binding
after consuming the terminator. The compile candidate stays at 99,960 bytes.
Declaration headers and initializer classification still run synchronously,
as does specialized lowering for conditional, aggregate and reference values.

Windows development and /O2 verified cancellation and expiry during
inferred initializers in a function body and a `for` header. Neither stop
registered a Program, and both restored the idle heap. Each tested advance
spent one unit of finite Fuel with zero SDK allocation attempts. Both
completed Programs returned 77. Both processes exited 0 with zero live SDK
allocations.
Local receipt: `build/runtime-engine/20261129T124110967122Z/receipt.json`.

### Resumable local declaration headers

The timed and finite-Fuel Engine paths retain the declaration header cursor
for annotated and inferred locals. Each dispatch checks one name-table row,
compares at most 64 spelling bytes, or advances the token scanner, which
handles ordinary input in batches of at most 16 scan transitions. Inferred
headers reuse the equals token read during classification. Neither header
installs a binding. The compile candidate grows from 99,960 to 100,312 bytes.
Specialized initializer classification and lowering still run synchronously.

Windows development and /O2 verified cancellation and expiry while scanning
comments before the equals sign in an annotated local and an inferred
`for` initializer. One tested advance consumed 16 scan transitions and one
unit of finite Fuel with zero SDK allocation attempts. Stopped compiles
registered no Program and restored the idle heap. Both completed Programs
returned 77, and both native processes exited 0 with zero live SDK
allocations. Local receipt: `build/runtime-engine/20261129T125612231420Z/receipt.json`.

### Resumable conditional and record initializer classification

Inferred declarations use the existing conditional and record probes
across Engine steps. Both probes keep the original initializer token and
inspect source and IR before any initializer code is emitted. They reuse
the expression bank and keep the compile candidate at 100,312 bytes.
Reference and array classification and specialized initializer lowering
still run synchronously.

Windows development and /O2 verified cancellation and expiry during both
probes. One dispatch advanced 16 token scan transitions for one unit of
finite Fuel without an SDK allocation attempt. Stopped compiles registered
no Program and restored the idle heap. Both completed Programs returned
77, and both processes exited 0 with zero live SDK allocations.
Local receipt: `build/runtime-engine/20261129T131325022649Z/receipt.json`.

### Resumable array initializer probes

Inferred declarations advance the grouped-array probe, the literal
projection probe and the list-versus-repeat probe across Engine steps.
They preserve the original initializer token and classification order, then
dispatch to existing lowering code. The probes share the expression bank,
so the compile candidate stays at 100,312 bytes. Reference and named
aggregate classification and specialized lowering still run synchronously.

Windows development and /O2 verified cancellation and expiry during all
three probes. One tested dispatch advanced 16 token scan transitions for
one unit of finite Fuel without an SDK allocation attempt. Stopped compiles
registered no Program and restored the idle heap. The three completed
Programs each returned 77, and both processes exited 0 with zero live SDK
allocations. Local receipt: `build/runtime-engine/20261129T132529777061Z/receipt.json`.

### Resumable named aggregate initializer classification

Engine steps classify named array and record initializers using the existing
aggregate probe state. Name comparisons process at most 64 bytes per stage,
and the call scan advances at most 16 token scan transitions per stage. The
original lexer remains pinned until the existing initializer lowering starts.
The compile candidate stays at 100,312 accounted bytes. Reference
classification and specialized initializer lowering still run synchronously.

The Windows development and /O2 tests paused inside the argument scan of an
array-returning call. One dispatch advanced 16 transitions for one unit of
finite compile Fuel without an SDK allocation attempt. Cancellation and
expiry registered no Program and restored the idle heap. The completed
Program copied the array into a second local and returned 77. Both processes
exited 0 with zero live SDK allocations. Local receipt:
`build/runtime-engine/20261129T134939571272Z/receipt.json`.

### Resumable reference initializer classification

Reference classification now retains private token, name lookup and grouping
state across Engine steps. A token stage advances up to 16 scan transitions
and a name comparison stage reads up to 64 bytes. Range lookahead continues
from the outer two dots to the closing bracket. The original initializer
token stays pinned until existing reference lowering starts. The compile
candidate grows from 100,312 to 101,264 accounted bytes.

Windows development and /O2 paused inside both a grouped byte-view range
and a reference-returning call's argument scan. One dispatch advanced 16
transitions for one unit of finite compile Fuel without an SDK allocation
attempt. Cancellation and expiry registered no Program and restored the idle
heap. Both completed Programs returned 77. Each test process exited 0 with
zero live SDK allocations. Local receipt:
`build/runtime-engine/20261129T140701652574Z/receipt.json`.

### Resumable inferred array literal lowering

Engine declarations reuse the array operand cursor for bare and grouped
list and repeated literals. The cursor evaluates list cells in source order
and a repeated filler once. List validation and copying advance one register
per stage. The lexical binding is installed after the terminator is consumed.
Array calls and copies keep the existing lowering paths. The compile
candidate grows from 101,264 to 101,536 accounted bytes.

Windows development and /O2 paused during list operand copying for both
a mutable bare literal and a grouped literal. One step copied one register
for one unit of finite compile Fuel without an SDK allocation attempt.
Cancellation and deadline expiry registered no Program and restored the idle
heap. Both completed Programs returned 77. Each test process exited 0 with
zero live SDK allocations. Local receipt:
`build/runtime-engine/20261129T142451391936Z/receipt.json`.

### Resumable inferred array copies

For bare and grouped array locals, Engine declaration lowering consumes the
terminator using the lexer snapshot from classification. It advances the
existing clone cursor to reserve the destination and emit the array copy in
separate steps. The new local is bound after both steps. The compile
candidate grows from 101,536 to 101,672 accounted bytes.

Windows development and /O2 verified cancellation and deadline expiry
before binding, with no Program registered and the idle heap restored.
The copy emission step consumed one unit of finite compile Fuel without an
SDK allocation attempt. Both completed Programs returned 77 after changes
to the source array. Both processes exited 0 with zero live SDK allocations.
Local receipt: `build/runtime-engine/20261129T143953521245Z/receipt.json`.

### Resumable inferred array-returning calls

For bare and grouped array-returning calls in inferred declarations, the
Engine reuses the opening-parenthesis token captured during classification.
The existing CALL bank holds the destination, argument progress and captures
until emission and cleanup finish. The declaration consumes all group
closers and its terminator before adding the local binding. Specialized
aggregate argument parsers still run as explicit synchronous children.
The compile candidate stays at 101,672 accounted bytes.

Windows development and /O2 stopped inside the argument token scan for
both a bare scalar-argument call and a grouped array-argument call.
One step advanced 16 scan transitions for one unit of finite compile Fuel
without an SDK allocation attempt. Cancellation and expiry registered no
Program and restored the idle heap. Both completed Programs returned 77,
and both test processes exited 0 with zero live SDK allocations.
Local receipt: `build/runtime-engine/20261129T145234593349Z/receipt.json`.

### Resumable inferred whole-record copies

Bare and grouped record locals reuse the validated layout from Engine
body preparation. The declaration checks the existing 128-byte limit,
consumes the terminator, and advances the shared clone cursor through
destination reservation and copy emission. A later step adds the lexical
binding. The compile candidate needs no additional retained storage.
Projected subrecords, constructors, and record-returning calls keep their
existing lowering paths.

Windows development and /O2 verified cancellation and deadline expiry
after copy emission and before binding, with no Program registered and
the idle heap restored. One copy emission step consumed one unit of
finite compile Fuel without an SDK allocation attempt. Both completed
Programs returned 77 after changes to the original record. Both native
processes exited 0 with zero live SDK allocations. Local receipt:
`build/runtime-engine/20261129T150505809045Z/receipt.json`.

### Resumable inferred record constructors

The Engine advances field lookup, scalar expressions, staged stores and
destination initialization separately for bare and grouped constructors.
Inline nested constructors share the member cursor. The lexical binding is
added after initialization and the statement terminator. Owner-valued fields
still use the existing child protocol. The charged heap candidate grows
from 101,672 to 107,208 bytes. The shared expression bank retains its width.

Windows development and /O2 verified cancellation and deadline expiry
after the first field was staged, with zero Program bytes and an exact
refund to the idle heap. The next field transition consumed one unit of
finite compile Fuel without an SDK allocation attempt. Both completed
Programs returned 77, and both test processes exited 0 with zero live SDK
allocations. Local receipt:
`build/runtime-engine/20261129T153237796800Z/receipt.json`.

### Resumable inferred record-returning calls

Bare and grouped record-returning calls use the existing captured CALL
cursor with a nominal record destination. The declaration uses the layout
already validated during body preparation to enforce the 128-byte limit.
The result stays private through argument evaluation, emission, cleanup,
and closing punctuation. The compile candidate stays at 107,208 bytes.
Projected results and specialized aggregate argument parsers retain their
existing child paths.

Windows development and /O2 verified cancellation and deadline expiry
during the first argument token scan for a bare scalar-argument call and
a grouped record-argument call. One step advanced 16 scan transitions
for one unit of finite compile Fuel, with no SDK allocation attempt.
Both stops registered no Program and restored the idle heap. Both completed
Programs returned 77. Both test processes exited 0 with zero live SDK
allocations. Local receipt:
`build/runtime-engine/20261129T154352023045Z/receipt.json`.

### Resumable inferred subrecord copies

Inferred copies from a local record reuse the nominal type and leaf ordinal
resolved by the bounded field path probe. The compiler walks the subrecord
layout once, emits one scalar read at a time, then reserves and initializes
the independent destination before adding its lexical binding. Independent
proof still checks each read against its source owner. The heap candidate
grows by 16 bytes to 107,224 bytes.

Windows development and /O2 stopped after the first projected read for a
plain path and a grouped, nested path. Cancellation and deadline expiry
registered no Program and restored the idle heap. The next transition used
one unit of finite compile Fuel and made no SDK allocation attempt.
Both completed Programs returned 77 after mutation of the original.
Both native processes exited 0 with zero live SDK allocations.
Local receipt: `build/runtime-engine/20261129T160316811913Z/receipt.json`.

### Resumable projections from returned records

The compiler pins the classified call boundary and subrecord range before
argument lowering reuses the probe scratch. After the call and argument
cleanup, it checks the returned owner and suffix position, then resumes the
existing subrecord copy. The copy emits the temporary owner drop after the
last read, before initializing and binding the independent destination. The
heap candidate grows by 16 bytes to 107,240 bytes.

Windows development and /O2 verified cancellation and deadline expiry
during an argument scan and after the first read from a grouped call's
returned record. Neither stop registered a Program or retained compile
backing. Both completed Programs returned 77, and both test processes
exited 0 with zero live SDK allocations. Local receipt:
`build/runtime-engine/20261129T161704656489Z/receipt.json`.

### Resumable named aggregate argument captures

The captured CALL cursor resolves bare and grouped record or array locals
with bounded token and name scans. Immutable values can keep their existing
owner. For mutable values, destination reservation and copy emission run in
separate advances. The hidden binding is added before the next argument
starts, preserving the caller's snapshot even if a later argument mutates
the original. Capture storage is separate from any pending result
projection. The expression bank grows by 136 bytes to 32,136 bytes.

Windows development and /O2 verified cancellation and deadline expiry
during mutable array and record capture with no Program registered and
the idle heap restored. Each measured copy transition used one unit of
finite compile Fuel and made no SDK allocation attempt. Both completed
Programs returned 77 after a later argument changed the original value.
Both test processes exited 0 with zero live SDK allocations.
Local receipt: `build/runtime-engine/20261129T162808452450Z/receipt.json`.

### Resumable array literal arguments

Captured CALLs now lower bare and grouped scalar array literals through the
array cursor. Element expressions advance left to right as child work. For
lists, the cursor checks and copies one register ID per advance. For repeated
literals, it evaluates the filler once and separates owner reservation from
initialization. The formal element type and length are checked before capture.
Only a complete owner enters the CALL's lexical suffix for reverse-order
cleanup. The pinned expression bank grows by 272 bytes to 32,408 bytes.

Windows development and /O2 passed a nested array-list argument and a grouped
repeated argument. Both completed Programs returned 77. Cancellation and
deadline expiry during materialization registered no Program and restored
the idle heap. Each observed materialization advance used one unit of finite
compile Fuel and made zero SDK allocation attempts. Both native processes
exited 0 with zero live SDK allocations.
Local receipt: `build/runtime-engine/20261129T164017479313Z/receipt.json`.

### Resumable record constructor arguments

The captured CALL driver advances bare and grouped whole-record constructors
through the same field cursor as inferred declarations. A scalar field can
start another CALL with its own constructor. The parent keeps its field
positions and staging slots in the pinned compile scratch until the child
returns. Completed slots produce one register load per advance. The
temporary owner enters the CALL's cleanup scope only after initialization.
Owner-valued field operands that need a separate acquisition still use the
existing synchronous path.

CALL frames share the expression token cursor because a CALL finishes its
scan before requesting a child. This resolves a development stack overflow
seen when the new constructor state was added to the existing scratch. The
final expression bank is 30,888 bytes, down 1,520 bytes.

Windows development and /O2 passed the grouped nested CALL and inline nested
record fixtures on the default stack. Both completed Programs returned 77.
Cancellation and deadline expiry during field staging or materialization
registered no Program and restored the idle heap. The observed advances used
one unit of finite compile Fuel and attempted no SDK allocation. Both test
processes exited 0 with zero live SDK allocations.
Local receipt: `build/runtime-engine/20261129T171622843834Z/receipt.json`.

### Resumable named slice arguments

Captured CALLs can resolve named arrays and slices through the bounded
capture cursor. Range endpoints advance as scalar children in source order.
If an endpoint calls a function with its own slice argument, the enclosing
range retains its root, parent and completed lower endpoint. The new slice
enters the CALL's cleanup scope after both endpoints and the opening
instruction complete. Literal and returned view arguments still use the
existing operand paths.

Windows development and /O2 verified a nested shared range argument and an
exclusive reborrow of a named parent. Both completed Programs returned 77.
Cancellation after an endpoint and expiry during acquisition left no Program
and restored the idle heap. Both observed advances used one unit of finite
compile Fuel and made zero SDK allocation attempts. Both test processes
exited 0 with zero live SDK allocations.
Local receipt: `build/runtime-engine/20261129T172823642198Z/receipt.json`.

### Resumable array literal slice arguments

List and repeated array literals use the existing array cursor to build a
temporary owner for a shared or exclusive slice argument. The owner enters
the CALL's cleanup scope before endpoint evaluation. The slice enters that
scope after acquisition, so reverse cleanup releases the slice before its
backing array. The expression bank grows by 272 bytes to 33,648 bytes.
Function-returned arrays and views still use the existing operand paths.

Windows development and /O2 verified a list with a nested temporary slice
in its lower endpoint and an exclusive repeated literal whose filler ran
once. Both Programs returned 77. Stopping during list materialization,
repeat initialization or endpoint evaluation left no registered Program
and restored the idle heap. Both test processes exited 0 with zero live
SDK allocations.
Local receipt: `build/runtime-engine/20261129T173819733692Z/receipt.json`.

### Bounded implicit void returns

The Engine finalizes a void function that reaches its closing brace by
releasing outstanding places first, then visiting at most eight local rows
per step in reverse order. It emits the implicit return and seals the body
after the last batch. The existing finish step pays the compile Fuel once,
and continuation steps reuse the candidate's finalization cursor.

Windows development and /O2 verified 17 rows across three batches.
Cancellation after eight visits and deadline expiry after sixteen both left
Program ID and registered bytes at zero and restored the idle SDK heap.
The second batch made no SDK allocation attempts and spent no additional
compile Fuel. The completed Program returned 77, and both native processes
exited 0 with zero live SDK allocations. Local receipt:
`build/runtime-engine/20261129T092423758730Z/receipt.json`.

### Resumable borrowed return lowering

Output compilation scans for borrowed returns in batches of at most 16
instruction headers. For each return it searches backward in batches of at
most 16 for the nearest eligible definition in the same function. It rewrites
the definition and return together on the private candidate. The first
finalization step pays the existing compile Fuel, and continuations consume
fresh work allowances. Independent Program admission follows complete lowering.

Windows development and /O2 checked a 38-instruction search across three
advances, including preservation of an earlier matching definition.
Cancellation and deadline expiry after a real source return was rewritten
registered no Program and restored the idle heap. The completed Program
returned 77, and both native processes exited 0 with zero live SDK
allocations. Local receipt:
`build/runtime-engine/20261129T052106373867Z/receipt.json`.

### Resumable borrowed-return statements

The origin pass now retains the lexer, lexical bindings and reachability
between top-level statements. It advances at most one statement or body
boundary per Engine step. The original body-span Fuel charge is paid once
per fixed-point visit, and the summary is installed only after the closing
brace.

Windows development and /O2 verified cancellation and expiry after the
first statement of a two-statement body, before advancing the function
cursor. Both stops preserved the next Program ID and restored the compile
ledger and SDK heap. Normal execution returned 77, and both processes
exited 0 with zero live SDK allocations. Local receipt:
`build/runtime-engine/20261129T065301392812Z/receipt.json`.

### Resumable top-level return expressions

The origin pass retains the current value and range state while advancing
a top-level return expression. Each continuation handles one initial
operand, operator, or range component. The synchronous expression parser
uses the same transitions. Nested operands and lexical blocks still run
synchronously. The existing body-span Fuel charge covers the continuations.

Windows development and /O2 verified cancellation and expiry inside a
borrowed byte range before the return statement completed. The stopped jobs
used no additional SDK allocations in the range, retained the next Program ID
and refunded the candidate. Continuing the same source completed proof and
ran the scalar entry, returning 77. Both profiles exited with zero live SDK
allocations. Local receipt:
`build/runtime-engine/20261129T070820390825Z/receipt.json`.

### Resumable borrowed-return lexical blocks

The origin pass can enter and leave a leading lexical block in a statement or
return expression across Engine steps. Its 32-frame cursor preserves the
enclosing statement and restores the visible binding count when a block
closes. The original depth limit and body-span Fuel charge apply. Conditional
and switch arms, and blocks inside other nested operands, still use the
synchronous walker.

Windows development and /O2 cancelled and expired compilation after one
statement in the inner of two nested blocks. Each stop left the next Program
ID available and returned the compile ledger and SDK heap to their idle
values. No extra SDK allocation or Fuel charge occurred in that step. Normal
completion ran the scalar entry and returned 77. Both processes exited 0
with zero live SDK allocations. Local receipt:
`build/runtime-engine/20261129T073041999713Z/receipt.json`.

### Resumable borrowed-return branch analysis

A leading `if` or `switch` in a statement or return expression now advances its
test, arm blocks and joins across Engine steps. Each switch pattern advances
one token at a time. The cursor preserves the incoming origins for each arm,
merges origins from arms that can continue, and drops case payload bindings
before the next arm. The two origin tables add 4,096 bytes to the charged
compile candidate and reuse its lifetime. The body-span Fuel charge still
covers these transitions. Control expressions reached through other nested
operands use the synchronous walker.

Windows development and /O2 verified cancellation and expiry between switch
arms inside an if block. Both stops preserved the next Program ID and returned
the compile ledger and SDK heap to idle. Starting the next case advanced one
batch without allocating or charging more Fuel. Completing compilation and
calling the borrowed-result function from the scalar entry returned 77. Both
native runs exited 0 with zero live SDK allocations. Local receipt:
`build/runtime-engine/20261129T075136544389Z/receipt.json`.

### Resumable borrowed-return declaration and assignment analysis

The origin pass retains the destination while it advances a declaration
header, initializer or assignment value. After any explicit reference type
prefix, the declaration header advances one token at a time. A declaration
enters the binding table after its value completes, and an assignment updates
its destination origin at the same boundary. A nested lexical block or
branch restores the enclosing destination when it finishes. The synchronous
walker shares the statement setup and completion rules.

Windows development and /O2 verified cancellation while a declaration's
initializer was inside a range and deadline expiry while an assignment was
inside a range. The new declaration was still absent during its initializer,
and both stops preserved the next Program ID and restored the idle heap
and compile ledger. Resuming the assignment and executing the Program
returned 77. Both profiles exited 0 with zero live SDK allocations.
Local receipt: `build/runtime-engine/20261129T080255263033Z/receipt.json`.

### Resumable borrowed-return nested operands

The origin pass now retains leading parenthesized expressions, explicit
borrow operands and function call arguments in the compile candidate. The
cursor preserves argument order, explicit reference syntax, liveness and
the selected formal origin. Each completed argument advances to the next
argument or closes the call. The original nesting limit and body-span Fuel
charge still apply. Operands entered by the synchronous branch-test,
infix and range walkers remain on that path.

Windows development and /O2 verified cancellation inside a parenthesized
first argument and deadline expiry after that argument completed, before
the second argument ran. Both stops preserved the next Program ID and
restored the idle heap and compile ledger. Completing both arguments and
executing the resulting Program returned 77. Both native runs exited 0
with zero live SDK allocations.
Local receipt: `build/runtime-engine/20261129T081327266933Z/receipt.json`.

### Resumable borrowed-return conditions and operator operands

Conditions, infix right operands and slice indices now use the same operand
cursor as call arguments. The cursor saves the enclosing expression before
entering a child, then combines reachability with the child's result. It
retains the original slice origin for range syntax and discards the origin
for a scalar index or infix result. Branch joins still use only the origins
of live arms. Synchronous fallback remains for recursive atoms such as
array literals and scalar prefixes.

Windows development and /O2 verified cancellation inside the right
operand of a condition and deadline expiry between arguments of a call
that computes a range bound. Both stops preserved the next Program ID
and restored the idle heap and compile ledger. Normal execution returned
77, and both profiles exited 0 with zero live SDK allocations.
Local receipt: `build/runtime-engine/20261129T083504385756Z/receipt.json`.

### Resumable borrowed-return array and unary operands

Array literals now advance one element expression or delimiter at a time.
The same cursor handles list elements and the repeat count after a semicolon.
Scalar prefixes retain their child until it finishes, carry forward its
reachability, and produce a scalar origin. A constructor dot passes through
the child's origin. These paths complete the migration from recursive atom
walking to the existing bounded operand frames. The fixed-point Fuel charge
and the independent verifier still apply.

Windows development and /O2 verified cancellation between arguments of a
call inside a unary array element, and deadline expiry after the array
separator, before evaluating the repeat count. Both stops preserved the
next Program ID and restored the compile ledger and SDK heap to idle.
Normal execution used both a repeated array and an element list and returned
77. Both native runs exited 0 with zero live SDK allocations.
Local receipt: `build/runtime-engine/20261129T085048018679Z/receipt.json`.

### Bounded final checks and reference metadata

After borrowed return lowering, an aggregate Program checks for calls to its
entry in batches of at most 16 instruction headers. The check preserves the
first offending source offset. Reference Programs then write one function's
result and at most eight parameter bindings per batch. Finalization still
pays its original compile Fuel once, and the Engine only reports Lowered when
the metadata is complete.

Windows development and /O2 verified cancellation after the first entry-call
scan and deadline expiry after the first reference metadata row. Both stops
left the Program ID at zero and restored the idle heap. The completed
borrowed-return fixture returned 77, and both processes exited 0 with zero
live SDK allocations. Local receipt:
`build/runtime-engine/20261129T053041192778Z/receipt.json`.

### Resumable borrowed-return origin inference

The staged compiler advances the source origin fixed point by at most one
borrowed-return function body or one round transition per step. It preserves
declaration order, the 17-round bound, and independent IR verification before
registration. Reference preparation still charges 4,096 compile Fuel once.
Continuations renew only their work allowance.

Windows development and /O2 checked the Fuel balance, cancellation and expiry
after the first body walk, and successful execution returning 77. Stopped jobs
published no Program, preserved Program ID 1, and refunded the compile backing.
Both processes exited 0 with zero live SDK allocations. Local receipt:
`build/runtime-engine/20261129T055209711001Z/receipt.json`.

### Resumable record declaration and layout preparation

The Engine now retains the scoped record scanner across Lowering steps. Array
signature setup precedes the scan. Function-name conflict checks and record
signature setup follow layout validation. The scanner admits at most one
batch per step, including at most
64 bytes for a name scan or 16 catalog slots for a layout inspection. It
uses the preparation Fuel charge already paid when entering Lowering.

An initial development run overflowed the default Windows stack with the
larger cursor embedded in the by-value lowering candidate. The Engine now
seeds the candidate fields directly in its already charged SDK heap slot
and marks the slot initialized only after seeding finishes.

Windows development and /O2 verified cancellation between two record field
declarations, expiry before proof, no extra allocation during the scan,
unchanged next Program ID on cancellation, and the return of compile and
Program charges to baseline. Both processes exited 0 with zero live SDK
allocations. Local receipt:
`build/runtime-engine/20261129T061745153910Z/receipt.json`.

### Resumable aggregate signature setup

Each Engine advance processes at most one function in the array-parameter,
array-result, record-name conflict, and record-result passes. The record
parameter pass processes at most one formal. The synchronous compiler shares
the same handlers and pass order, preserving site numbering and error
precedence. The existing preparation Fuel charge covers all passes.

Windows development and /O2 verified expiry after the first array-parameter
row and cancellation after the first record field declaration and first record
formal. Each stop registered no Program, preserved the next Program ID, and
restored the compile ledger and SDK heap. No extra SDK allocation occurred
between Lowering entry and those checkpoints. Both profiles exited 0 with zero
live SDK allocations. Local receipt:
`build/runtime-engine/20261129T062833511864Z/receipt.json`.

### Resumable record name checks and leaf validation

The scoped name lookup resumes with the scope check already completed by the
record scanner. Each spelling comparison processes at most 64 bytes.
Record formals and returns advance their original depth-first validation by
one visit before reserving a site. Site numbering, error order and the
original preparation Fuel charge are preserved.

Windows development and /O2 verified cancellation during a name comparison
and expiry after one record leaf walk visit. Both stops preserved the next
Program ID and restored the compile ledger and SDK heap. The scan performed
no additional SDK allocations. Both processes exited 0 with zero live SDK
allocations. Local receipt:
`build/runtime-engine/20261129T063854086518Z/receipt.json`.

## Resumable ordinary canonical proof

The staged canonical verifier now accepts the ordinary zero-argument entry
contract and rejects EMIT. Input-only mode still requires one shared-byte
argument, and output modes retain their separate gate. The same 4,096-unit
allowance bounds each staged advance. The resulting proof remains analysis
data. The owning Engine still admits Programs through the synchronous path.

The Windows Engine harness executes the canonical proof fixtures with the
runtime clock and native companions linked. The ordinary fixture compares
the staged and synchronous proofs for a source-derived shared-byte return,
then checks that both reject EMIT. All five canonical proof groups and the
existing Engine suite passed in development and /O2 with zero live SDK
allocations. Local receipt:
`build/runtime-engine/20261121T052244123543Z/receipt.json`.

## Engine canonical proof

The private ordinary compile job now enters Proving after lowering. It retains
the exact candidate IR and frozen literal image and advances the canonical
proof under the 4,096-unit metadata allowance. Each step contributes at most
one proof batch. A Program ID is issued only after proof completion and
publication. Scalar admission still runs the legacy verifier when opening
the proof. Image construction and final Program retention remain synchronous.

The proof cursor has one SDK-owned heap slot allocated at proof open.
Embedding it in the lowering candidate overflowed the default 1 MiB stack
during candidate construction in the Windows development build. The Engine
preflights the proof slot, image descriptor backing and literal payload before
allocation. Cancellation, expiry, and allocation failure drop unpublished
owners and refund the working charge. On success the literal payload moves
to the retained Program and is counted once across the transfer.

Windows development and /O2 validated proof progression, cancellation and exact
deadline while Proving, failure at both proof owner allocations, and ordinary
and literal-bearing Programs returning 77. The Engine ended with zero live
SDK allocations. The locked /O2 CLI quick start returned 77. Local receipt:
`build/runtime-engine/20261121T055327896002Z/receipt.json`.

## Engine-owned input source preparation

The private Engine accepts an owning InputEntry into the single compile job.
It steps the shared source-context cursor under the 4,096-unit allowance
without ordinary syntax classification. The Prepared state pins the exact
input Index so the next call can lower it without collecting source again.
That call still drains literals, signatures, bodies, and proof before
publishing an input Program. The owning InputEntry is cleared on failure,
cancellation, and completion. A compiler deadline applies across both steps.

The input slot reserves eight 128-byte records and adds a 48-byte Engine
descriptor. This raises fixed control from 944 to 992 bytes for the owner
and from 640 to 1,664 bytes for both entry vectors together. The compile-work
vector remains 85,632 bytes. The adopted Index is tracked separately as
compile-source bytes and is released before Program publication.

Windows development and /O2 verified cancellation during preparation, stale
job rejection, the exact source charge, Program reuse through an input Instance
returning 77, and zero live SDK allocations on teardown. The locked /O2 CLI
quick start and contract checks passed. Local receipt:
`build/runtime-engine/20261121T062132846379Z/receipt.json`.

## Resumable input-only lowering

The owning input job now advances the ordinary compile candidate through
literal collection, indexed signatures, and body lowering. It selects
reference-aware lowering for the input ABI and keeps the exact InputEntry
and its Index for diagnostic mapping. Caller returns expose Prepared,
Lowering, and Lowered with no Program ID. After Lowered, one call runs
independent input proof and Program publication.

The Engine charges the same single candidate slot used by ordinary compile
before allocation. Candidate and source storage are released together after
cancellation, failure, or admission. The retained image is built from the
candidate's literal builder, and the retained Program uses the candidate IR
directly after verification.

Windows development and /O2 verified cancellation during literal collection,
expiry while Lowering, and an input Program that combines a literal byte with
guest input to return 77. Both profiles ended with zero live SDK allocations.
The locked /O2 CLI quick start also returned 77. Local receipt:
`build/runtime-engine/20261121T063323552300Z/receipt.json`.

## Resumable input-only canonical proof

After lowering, the input job freezes its literal image and opens the same
heap-backed canonical coordinator used by ordinary compilation. Its proof mode
accepts one read-only byte input and retains the input-only output gate.
Caller steps advance at most one 4,096-unit proof batch; the Program ID stays
zero until a separate step transfers the proved image into an input Program.
Literal freezing, final retention, and execution-scratch planning are
synchronous.

The Engine checks both retained and working limits before opening proof.
It accounts for the proof cursor, image descriptor backing and payload until
publication or cleanup. The input job tag stays attached through terminal state
and detach, so native dispatch does not infer a job's route from the remaining
Entry owners. The extra tag adds 64 bytes to the eight-slot compile-work vector.

Windows development and /O2 passed cancellation and expiry during proof,
exact in-flight SDK byte accounting, stale job rejection, and input execution
returning 77. Both native artifacts exited with zero live SDK allocations.
The native profiles in local receipt
`build/runtime-engine/20261121T065804242427Z/receipt.json` passed. Its final
worktree hash check detected edits for the subsequent CI repair, so all 400
receipt inputs were checked against this change's staged snapshot.

## Shared output body lowering

The deadline-aware output and input-output compiler routes drain the same
body cursor as input-only compilation. They keep output enabled in the
prepared signatures and retain the source index for diagnostics. Output-only
compilation now scans indexed signatures and infers returned-view origins once
each instead of twice. The synchronous adapters still return only after
candidate verification and retention.

Windows development and /O2 passed both output modes, deadline injection at
body and proof boundaries, and the single-pass signature and origin checks.
Both profiles ended with zero live SDK allocations. The locked /O2 CLI build
returned 77 and passed all 15 CLI contract checks. Local receipt:
`build/runtime-engine/20261121T072706702610Z/receipt.json`.

## Engine-owned output-only lowering

A private Engine job can retain an ordinary Entry for output compilation
and resume source preparation, literals, signatures, and body control.
The output mode enables emit lowering while preserving output-specific
admission and storage. A Lowered candidate has no Program ID. The final
step still runs output proof and publication synchronously.

Windows development and /O2 passed cancellation during lowering with
exact SDK byte accounting, successful publication followed by execution
returning 77 and emitting two bytes, and zero live SDK allocations at
teardown. The locked /O2 CLI quick start returned 77. Local receipt:
`build/runtime-engine/20261121T073632686896Z/receipt.json`.

## Engine-owned output-only proof

Output-only compilation now freezes the literal image and charges the frozen
payload, image vector and a single heap slot for the proof and normalized scratch.
The Engine drives the existing output proof coordinator one stage per step under
a fresh 4096-unit allowance. The Program ID becomes visible only after proof,
execution preparation, retention and publication.

The Windows native development and /O2 suite checked cancellation in lowering
and partial proof, expiry before publication, stale job rejection, and exact
refunds against the SDK heap. Successful execution returned 77 and emitted
`ok`. Both process exits were 0 with zero live SDK allocations. Local receipt:
`build/runtime-engine/20261121T075807085872Z/receipt.json`.

## Engine-owned input-output compile

The private Engine accepts an InputEntry for resumable input-output compilation.
The job enables both input-reference and output lowering and uses the output proof
coordinator with input enabled. It transfers the verified image to retained
output Program storage and binds configured entry metadata at publication.
Final execution preparation and publication are synchronous steps.

The Windows development and /O2 suite verified that partial proof leaves the
Program ID at zero, expiry releases the exact charged bytes, and successful
execution returns 77 and emits the supplied byte. Both native processes exited
with zero live SDK allocations. The locked /O2 CLI quick start returned 77.
Local receipt: `build/runtime-engine/20261121T081316707472Z/receipt.json`.

### Resumable output literal image construction

Output and input-output jobs validate the catalog before advancing through
one literal header or one UTF-8 window per call. A text window includes at
most 259 bytes so a scalar can straddle the 256-byte boundary. After validation,
the job reserves the exact payload capacity and appends at most 256 bytes per
call. The independent Program verifier starts after the full image is ready.
The existing compile Fuel price covers the catalog, literal headers, text bytes
and payload copy.

Windows development and /O2 verified a 258-byte UTF-8 window across a
three-byte scalar and a 256-byte first payload copy. Cancellation after the
text window and expiry after the first copy left Program ID and registered
bytes at zero and restored the idle SDK heap. The completed fixture returned
77 and emitted all 600 expected bytes. Both profiles exited with zero live
SDK allocations. The freeze cursor added 192 bytes to the eight-slot
compile-work backing. Local receipt:
`build/runtime-engine/20261129T030331932154Z/receipt.json`.

### Resumable ordinary and input-only literal image construction

Ordinary and input-only jobs use the same freeze cursor before advancing the
independent proof. Proof setup reserves only the proof state. The allocation
phase admits and charges the exact image vector backing and payload capacity
together. The existing image-size gate still rejects an undersized budget at
proof setup, and the legacy profile still uses the empty image metadata limit.
The legacy verifier remains synchronous. The ordinary Program retention
section below describes the later change to final retention.

Windows development and /O2 verified both additional routes at the 258-byte
UTF-8 window and 256-byte payload boundary. Cancellation after the window
and expiry after the copy left Program ID and registered bytes at zero and
restored the idle SDK heap. Ordinary compilation also recovered from injected
allocation failures at proof setup, payload reservation, and image vector
reservation. Both routes returned 77 on completion, and both native processes
exited with zero live SDK allocations. Local receipt:
`build/runtime-engine/20261129T033309750769Z/receipt.json`.

### Resumable array-list scratch planning

Output and input-output jobs now calculate the array-list scratch requirement
after proof and configured image admission. Each advance visits at most 16
instruction headers and the original scan Fuel is charged once. The cursor
adds 40 bytes per compile slot. Final retention consumes the completed
requirement without scanning the image again. Other execution planning and
retention still run synchronously.

Windows development and /O2 verified a yield after the first scan batch with
no SDK allocation attempts and Program ID 0. Cancellation restored the idle
heap and a fresh compile returned 77 and emitted `ok`. The shared scanner
also passed the existing deadline checks. Both processes exited with zero
live SDK allocations. Local receipt:
`build/runtime-engine/20261129T014230483498Z/receipt.json`.

### Resumable assignment-place scratch planning

After array-list planning, output compile jobs advance the place scratch
requirement by at most 16 instruction headers per call. The legacy scan
runs only if the aggregate scan finds no aggregate placement. Each pass
charges its original compile Fuel once. The cursor adds 64 bytes per
compile slot. Final retention consumes the completed requirement.

Windows development and /O2 verified deadline expiry between place batches
with Program ID 0 and restoration of the idle heap. A separate fixture
compiled and executed an indexed array assignment, returned 77 and emitted
`ok`. Both profiles exited with zero live SDK allocations. Local receipt:
`build/runtime-engine/20261129T015845997279Z/receipt.json`.

### Resumable output reachability

After execution scratch and CALL capture planning, an output compile job
retains the queue and visited set for the verified IR. Each call visits at
most 16 instructions and charges one compile Fuel per visit. Conditional
branches still visit both successors, and calls still enqueue the callee.
The result is sealed before final Program retention.

Windows development and /O2 verified a yield after the first reachability
batch with Program ID 0 and no SDK allocation attempts. Cancellation and
policy deadline expiry both restored the idle heap and left Program bytes
at zero. The successful fixture returned 77 and emitted `ok`. Both profiles
exited with zero live SDK allocations. Fixed compile-work backing increased
from 87,040 to 119,680 bytes. Local receipt:
`build/runtime-engine/20261129T021611282210Z/receipt.json`.

### Resumable CALL capture planning

Output compile jobs now keep their CALL capture plan and scanner in the
compile slot. Each advance performs at most 16 transitions, including visits
to instruction headers, formals, BIND searches, END markers and creator
searches. The original visit order and compile Fuel charges are preserved.
The sealed plan is retained with the Program after output reachability.

Windows development and /O2 verified the 15-link capture fixture against the
existing recipe oracle. It consumed exactly 337 compile Fuel. With 336, it
failed at instruction 33. Both profiles also verified cancellation and policy
deadline expiry after a planning batch, Program ID 0, exact idle heap
restoration and zero live SDK allocations at process exit. Fixed compile-work
backing grew by 1,600 bytes to 121,280 bytes. Local receipt:
`build/runtime-engine/20261129T022720361357Z/receipt.json`.

### Staged output Program registration

The retention step builds an owning Program in a private Engine slot. The
compile ledger holds the two new vector backings and the transferred literal
image until the next step. Registration checks the deadline and consumes that
same owner, with no new SDK allocation. Cancellation, expiry and poison
settlement release the private owner with the rest of the compile job.

Windows development and /O2 checked that staged storage increased observed SDK
heap bytes by exactly the two vector backings while Program ID and registered
bytes stayed zero. Cancellation and deadline expiry restored the idle heap.
Configured project registration allocated nothing and transferred the charge
out of compile storage. Both profiles exited with zero live SDK allocations.
Local receipt: `build/runtime-engine/20261129T023959956063Z/receipt.json`.

### Resumable output Program retention

Output jobs reserve the unpublished Program backing before copying its source
snapshot and verified IR. Each advance copies at most 1,024 bytes into one
inline field. The Stored vector remains logically empty until both copies
finish and a separate step moves the literal image and seals the element.
Registration still requires its own step. The synchronous path and the
stepped path share the existing compile Fuel charge.

The Windows development and /O2 suite measured each copy advance and checked
that the cursor reached the exact combined field widths. After the first
1,024 bytes, cancellation and deadline expiry both left Program ID and
registered bytes at zero and returned the heap to its idle baseline. Copying,
sealing and registration made no SDK allocation attempts after reservation.
Both profiles exited with zero live SDK allocations. The cursor increased
the eight-slot compile-work backing by 64 bytes. Local receipt:
`build/runtime-engine/20261129T025058024564Z/receipt.json`.

### Stop checks during synchronous output Program retention

Synchronous output compilation uses the same 1,024-byte copy kernel for the
inline source snapshot and verified IR. It checks the compile deadline and
any installed cancellation probe after each copy. The same retention Fuel
charge is paid before reserving the Stored vector. The vector remains empty
until both fields are complete and the existing literal image is moved into
the retained Program. Failure before sealing drops the separate image and
empty vector. Failure after sealing drops the complete private Program.

Windows development and /O2 expired the job after the first source chunk and
after the first IR chunk, and latched cancellation after the first IR chunk.
All three cases left the Program table and its memory charge empty, preserved
the next Program ID, and restored the idle heap. A successful run returned 77
and emitted both bytes of `ok`. Both processes exited with zero live SDK
allocations. Local receipt: `build/runtime-engine/20261129T032112660858Z/receipt.json`.

### Resumable input-only Program retention

After independent proof, the candidate reserves the two retained vector
backings against the compile ledger. The same 1,024-byte copy kernel advances
over the source snapshot and verified IR. The Stored element remains private
until both fields are complete and a separate step moves the literal image.
The following step transfers the retained owner to the Program table.
The next section covers the subsequent change to execution scratch planning.

Windows development and /O2 passed both reserve failures, cancellation after
the first 1,024 bytes and expiry after sealing. Each stopped case left Program
ID and registered bytes at zero and restored the idle heap. Both profiles
verified the full copy width, zero allocation attempts after reservation
through registration, and execution result 77. Both processes exited with
zero live SDK allocations. Local receipt:
`build/runtime-engine/20261129T034522845893Z/receipt.json`.

### Resumable ordinary and input-only scratch planning

Ordinary and input-only jobs reuse the array-list and assignment-place cursors
before retention. Each scan visits at most 16 instruction headers per step.
Registration uses the completed requirements to size execution scratch without
rescanning instructions. Synchronous compilation still drains the same
requirement scans in one call.

Windows development and /O2 verified both routes with array lists and compound
assignment. Cancellation during list planning and expiry during place
planning published no Program and restored the idle heap. Both routes matched
the synchronous scratch byte count and returned 77. Planning made no SDK
allocation attempts, and both processes exited with zero live SDK allocations.
Local receipt: `build/runtime-engine/20261129T040244248653Z/receipt.json`.

### Resumable ordinary Program retention

Ordinary jobs share the input-only retention sequence after scratch planning.
The compile candidate owns both retained vector backings until publication.
Each copy step writes at most 1,024 bytes of either the inline source snapshot
or verified IR. Sealing moves the already-charged literal image and records the
execution profile. A separate step registers the Program and transfers its
charge out of compile storage.

Windows development and /O2 passed both reservation failures, cancellation
after the first copy and deadline expiry after sealing. The stopped jobs
registered no Program and restored the idle heap. Both profiles verified the
full copy width and zero SDK allocation attempts between reservation and
registration. The retained-reference and legacy cases both returned 77.
Both processes exited with zero live SDK allocations. Local receipt:
`build/runtime-engine/20261129T041259297097Z/receipt.json`.

### Resumable legacy CALL verification

Ordinary legacy jobs run their CALL verifier after freezing the empty literal
image. They advance the same bounded metadata, CFG, placement lifetime and
executable CALL stages with an empty Static catalog. Once that pass succeeds,
the job reuses its proof slot for canonical image admission. Each dispatch
executes at most one stage under the 4,096-unit metadata allowance. The
compile path initializes the reserved heap slot field by field to keep the
complete proof state off the native stack. Legacy and canonical admission both
finish before the job can retain and register a Program.

Windows development and /O2 each yielded during the legacy CFG phase with no
SDK allocation attempts. Cancellation and policy deadline expiry kept the
Program ID at zero, refunded the compile charge and restored the idle heap.
The successful scalar CALL returned 77. Both native processes exited 0 with
zero live SDK allocations. Local receipt:
`build/runtime-engine/20261129T043650714176Z/receipt.json`.

### Resumable reborrow metadata verification

The staged canonical and legacy verifiers collect reborrow definitions in
batches of at most 16 instruction headers. Each subsequent advance validates
one site's parent chain and computes its creation order against at most 16
sites. The synchronous verifier shares these checks and keeps its existing
deadlines and visitation order. CFG verification uses the forest only after
both passes finish.

A pass over N instructions uses ceil(N/16) scan advances and 16 site
advances. Metered proof charges the original 4,096 compile Fuel when the
pass starts. The Engine and synchronous output compiler share this charge
rule. Each continuation still uses a fresh work allowance, and the next
proof phase requires its own Fuel.

Windows development and /O2 advanced the scan from instruction 16 and the
site cursor from site 1 without SDK allocations. The cancellation and expiry
cases registered no Program and restored the idle heap. The completed
reborrow fixture returned 77, and both processes exited with zero live SDK
allocations. Local receipt:
`build/runtime-engine/20261129T045249781625Z/receipt.json`.

Windows development and /O2 verified the metered Engine path at the
reborrow boundary. With 4,096 compile Fuel remaining, the full pass finished
with zero remaining. With 4,095, the first advance failed before visiting
any instruction. The exact-budget job stopped at the following proof phase,
and both rejected jobs refunded their working memory without registering a
Program. Both processes exited 0 with zero live SDK allocations. Local
receipt: `build/runtime-engine/20261129T050339607999Z/receipt.json`.

## Engine-owned project compile

The private Engine starts ordinary and input-only project jobs from the
selected immutable project source. Requirement and attached-job checks precede
file collection. Acquisition and entry selection are synchronous, and the
same absolute deadline covers acquisition, lowering, proof, and publication.
The job uses the same retained Program and Instance paths as selected sources.

Windows development and /O2 verified rejection before file collection,
multi-module compilation, no Program before publication, and execution through
two Instances. Rewriting a member after the ordinary job started left its
result at 77, while a fresh compilation returned 42. Input Instances returned
77 and 42 from different snapshots. Both native processes exited with zero
live SDK allocations. Local receipt:
`build/runtime-engine/20261121T082229339823Z/receipt.json`.

## Engine-owned project output compile

Configured rooted and anchored projects now reuse the private input-output job.
The Engine keeps the checked manifest output mode through publication. It
rejects reachable emit without a matching declaration and preserves an explicit
declaration even when the selected entry does not emit. A busy job is rejected
before consuming an anchor. File acquisition and entry selection are synchronous.

Rooted and anchored jobs use the configured project binder and keep its
remaining compile Fuel. Each source, literal, signature, body and proof
advance prepays the existing 4096-unit allowance. Metered body children,
literal freezing, final preparation and retention draw from that same
balance under the original deadline.

At 5000 compile Fuel, the two-profile native test completed one source batch.
The next step returned `compile_limit` before advancing, left the Program ID at
zero and released the exact source charge. Both profiles also passed the
configured execution, deadline and cancellation fixtures and terminated with
zero live SDK allocations. Local receipt:
`build/runtime-engine/20261122T070532767757Z/receipt.json`.

### Configured project image quotas

After independent proof, the resumable job applies the Engine's instruction
and function limits and per-function register limit to the lowered image. It
checks distinct image types using the proof's static view kinds and the same
remaining compile Fuel and deadline. The indexed function and record
declaration ceilings are checked earlier, and the working ledger admits the
source, candidate, literal payload and proof backing before each is held.
An image quota failure releases the candidate and source before returning a
terminal compile status.

Windows development and /O2 independently set the instruction, register and
type ceilings to 1 for the output project fixture. Each job finished proof,
failed image admission with quota status and Program ID 0, and restored its
source and Program ledgers and idle heap. Both processes exited 0 with zero
live SDK allocations. Local receipt:
`build/runtime-engine/20261122T071705815356Z/receipt.json`.

The configured project job now advances type admission across caller returns
while retaining the same verified image, compile Fuel and deadline. Each
advance visits at most 32 type entries. Instruction and register widths are
checked before type admission, and Program publication takes a separate step.
The cursor adds 56 bytes per compile slot and 448 bytes to the reserved
compile-work vector.

Windows development and /O2 verified cancellation and deadline expiry after
the first type batch. Each failure returned Program ID 0 and restored the
compile ledger and idle heap. A fresh job completed admission and published
Program 1 on its next step. Both profiles finished with zero live SDK
allocations. Local receipt:
`build/runtime-engine/20261129T013000548301Z/receipt.json`.

### Project working allowance before source collection

Rooted and anchored resumable jobs now preview the lowering reservation before
collecting project members or allocating an Index. The preview uses the
reviewed native widths of the Index backing and lowering candidate, plus the
existing compiler scratch bound. It changes no live charge or high-water mark.
The normal source, candidate and proof reservations still admit each owner at
its allocation boundary.

Windows development and /O2 measured the working peak of a successful job.
A limit one byte below that peak rejected each entry path without starting an
SDK allocation or changing the Engine ledger. The exact limit admitted the
same anchor after the rejection, completed proof and released the Program.
Both processes exited 0 with zero live SDK allocations, and all 404 inputs
matched the receipt. The locked Windows release build returned 77 for the
answer example. Local receipt:
`build/runtime-engine/20261122T072956526277Z/receipt.json`.

The development suite reproduced Windows exit `0xC00000FD` at output proof
initialization. Initializing the proof and normalized scratch fields directly
in the reserved heap slot removes the whole-value stack construction and Vec
push. The original regression now passes with the default stacks in development
and /O2. Both profiles also verify authority before acquisition, rejected emit
without publication, two independently bound Instances and zero live SDK
allocations at teardown. The locked /O2 CLI quick start returned 77. Local
receipt: `build/runtime-engine/20261121T084904682045Z/receipt.json`.

### Bounded array and view type quotas

A project image quota advance visits at most four array declarations or
shape comparisons while counting array types. The cursor preserves the
comparison index and charges the declaration once. View counting visits at
most eight slice or static view sites per advance, in the same order as the
synchronous check. The eight compile slots account for 128 additional bytes
of fixed backing.

Windows development and /O2 counted 18 types across 16 array sites with one
duplicate shape and repeated read-only byte views. Both paths accepted a
limit of 18, rejected 17 and spent exactly 168 compile Fuel for either
result. The configured project fixture cancelled after eight view visits
and expired after sixteen. Both stops registered no Program and restored
the idle heap without new SDK allocations during type counting. Both native
runs exited 0 with zero live SDK allocations.
Local receipt: `build/runtime-engine/20261129T090205882951Z/receipt.json`.

## Host literal finalization

Single-source and anchored project host lowering drain the same finalization
cursor. It clears the 2,946-byte binding scratch in batches of at most 64
bytes, scans at most 64 instruction headers per advance and uses the existing
staged literal decoder. A literal's offset and length are installed only
after its last payload chunk of at most 64 bytes has been copied. Configured
compilation samples its deadline between advances. The caller owns the entire
unpublished candidate until independent host admission and retention succeed.

Windows development and /O2 verified 129 bytes transferred in three advances,
an empty literal at the next offset, and deferral when a work batch has
already been spent. The Engine dropped an expired candidate during a real
1,202-byte literal and published no Program. The successful repeat sent the
exact payload from two Instances and both native processes exited with zero
live SDK allocations. Local receipt:
`build/runtime-engine/20261121T090122400297Z/receipt.json`.
The owning adapters still drain the cursor synchronously. Caller-visible host
compile steps, earlier lowering stages and final admission remain open.

## Reclaiming active compilation after Engine poison

The Engine fails an active compile before returning from the operation that
poisons it. Ticket completion and guarded maintenance after epoch exhaustion
both use the existing compile termination paths. They release the charged
source and proof backing, record Failed with status 14, preserve the batch
count and publish no Program. A compile status query can read the result
immediately. Repeated step and cancellation calls retain it until detach.

Windows development and /O2 exercised an ordinary compile in proof during
an Instance step and a shared-byte input/output compile in proof during
Instance cancellation after epoch exhaustion. The tests reconciled the
exact compile and Instance refunds against the Engine ledger and SDK heap,
preserved prior Instance outcomes and measured zero SDK allocation attempts
during fault handling. Both processes exited 0 with zero live SDK allocations
under default compiler settings. Verification used
`python -B tools/verify-runtime-engine.py`. Local receipt
`build/runtime-engine/20261122T165443845216Z/receipt.json`.

## Cooperative compilation and the C ABI

The private Engine drives compilation with `begin_compile`, `step_compile`,
`observe_compile`, `cancel_compile` and `detach_compile`. The
`equivalent_compile_schedules` native fixture compares polling after one or
eight advances of the same reference-returning source. Polling leaves the
batch count and Fuel unchanged. Both schedules publish one Program at
completion, return 77, spend the same compile and guest Fuel and refund the
working allocation. The existing retention tests bound each copying advance
to 1,024 bytes and cover cancellation and expiry with no Program published.

### Private dispatch costs

`compiler.fy::advance_module_scalar_condition` resumes `if` and `switch`
operands through the shared conditional cursor, both in the enclosing body and
in captured calls. The Pratt frame, bindings, source position and
candidate IR stay pinned until the join is complete. `complete_module_operand`
parks the expression and `expression_source_work.fy::resume_scalar_conditional`
returns the result to the same Pratt tail. Existing conditional and token
advances share the dispatch's 4,096-unit metadata allowance. The parked scalar
operand uses the candidate's existing scratch bank.

The Windows development and optimized regression includes captured calls with
array and record results and intervening mutations in `switch` arms. Both
still return 77. The Engine probe observed 657 advances inside the new
continuation with zero SDK allocation bytes. Across all body fixtures the
greatest observed single-dispatch allocation request total fell from 1,792,640
to 334,592 bytes at that checkpoint. The captured operand receipt is
`build/runtime-engine/20261205T220823245737Z/receipt.json`.

`advance_module_bodies` also uses the staged declaration, return, assignment,
and control expression paths for untimed, unlimited-Fuel jobs.
`begin_post_assignment` uses the same continuation for scalar `for` posts.
The synchronous source adapter retains its existing entry point and behavior.
The native probe checks that the captured condition and untimed control operands
admit at most one metadata stage in a call. The development and optimized
fixtures each exercised 855 untimed control advances with zero SDK allocation
bytes. The optimized receipt is `build/runtime-engine/20261205T222108422334Z/receipt.json`.

`advance_conditional_control_statement` stages local declarations and direct
scalar assignments inside a conditional arm's control statement. It retains the
loop's scope and place across expression advances and resumes the enclosing body
cursor after the statement's terminator. Other nested statements still enter
`complete_body_child_metered`.

The regression covers 1,434 scalar condition advances, 855 untimed control
advances, and 355 nested statement advances per profile. These continuations
request no SDK allocation and allow one metadata stage at most per call. The
body fixture's highest allocation request total is 74,184 bytes across two
requests, the first conditional level and its 32-slot directory. Each profile
exercised 555,444 body calls. The combined receipt is
`build/runtime-engine/20261205T222910786789Z/receipt.json`.

`advance_scalar_condition_groups` retains the opening and closing delimiter
counts and advances the same lexer cursor across calls. The grouped captured
CALL regression includes a comment between opening parentheses and still
returns 77 with the first argument captured before the arm mutates its array.
The four cursor fields add 32 bytes to the conditional level. The current
development and optimized fixtures each observed a maximum of 74,216 SDK
allocation bytes per body call across 558,051 calls, including the conditional
directory. Each profile advanced scalar conditions 1,748 times with zero SDK
allocation. The two results are in
`build/runtime-engine/20261205T224238626012Z/receipt.json`. Its final live-source
guard flagged work on the following change. The staged files matched all 437
input hashes in the receipt, and the emitted transport and isolated lock
also matched.

`advance_scalar_condition_array` keeps the joined owner live while the lexer
and a separate Pratt cursor advance its index or `.len` suffix. It emits the
projection and drops the owner once before returning the scalar to the parked
parent. The suffix retains its existing compile Fuel treatment. Across
560,895 body calls per Windows profile, each native run observed 49 array
projection advances with zero SDK allocation and at most one metadata stage
per advance. The body maximum was 74,216 requested bytes in two allocations.
The run passed in development and optimized profiles and is recorded in
`build/runtime-engine/20261205T225542842785Z/receipt.json`.

`advance_scalar_condition_record` uses the existing record path cursor for a
joined record. Field lookup, ordinal accumulation, and selector tokens advance
separately. The owner stays live through the leaf read and is dropped once.
The regression includes a two-field path with a comment before the second
selector. It checks cancellation and expiry while the field cursor is active,
then checks the normal result and heap cleanup. Both Windows profiles recorded
168 record projection advances with zero SDK allocation and at most one
metadata stage per advance. Each exercised 568,420 body dispatches, with a
maximum 74,216 SDK bytes across two allocation requests per dispatch. The
combined receipt is `build/runtime-engine/20261205T230800065969Z/receipt.json`.

Nested scalar conditions inside a conditional child park their parent Pratt
state and reserve one level in the existing conditional directory. The child
advances in that slot until the joined scalar can be returned to its parent.
The native regression reaches two nested slots, checks cancellation and
expiry before publication, and executes the completed Program. Each Windows
profile exercised 575,137 body dispatches. The largest request total was
74,240 bytes across two allocations, with zero eight-bank requests. The
development and release receipts are in
`build/runtime-engine/20261206T100051683307Z` and
`build/runtime-engine/20261206T100635063889Z`.

`compiler.fy::advance_body_effect` advances explicit discards and resolved
void calls with the owning expression cursor. Conditional blocks use the
declaration, assignment and return cursors for supported semantic children.
`advance_conditional_post` validates a scalar loop post into unpublished IR,
rewinds at most eight register rows and eight instructions per call, and
replays the post from the original source position. Native probes pause
inside these operands and check cancellation, expiry, completion and cleanup.
The Windows development run exercised 582,762 body calls. The largest
per-call request total was 74,344 bytes across two allocations, with no
eight-bank request. The same-binary rerun is recorded in
`build/runtime-engine/20261206T102439133905Z/rerun-result.json`.

Conditional control blocks and post replay share the grouped scalar target
cursor. It retains the resolved binding through RHS evaluation and emission.
Named mutable-slice writes and grouped indexed slice writes in value arms
reuse the conditional place cursor. The slice remains selected across RHS
evaluation and the IR ends the place at the original operator offset.
The Windows development probe measured 587,166 body calls, with at most
two SDK requests totaling 74,344 bytes in one call. The 1,095 nested
statement advances requested no SDK bytes. Nested-level reservations
remain included in the body-wide measurement.

The Windows development fixture reproduced exit `0xC00000FD` on the
default stack at `0b69a348` and `2dc083d0` when the configured output
function changed from `output::emit(ref data);` to
`output::emit(ref data[(0+0+0+0+0+0)..]);`. The fixture now retains that
range for both the synchronous project API and the compile ticket.
The synchronous `static_range_endpoint` borrows one expression bank for
the metered Pratt driver. It avoids the SDK vector push's large Bank
return slot while preserving the unmetered expression path and Fuel
schedule. `module_output_program::compile_candidate` returns its IR
initialization temporaries before lowering starts.
`advance_output_effect` keeps the named image view,
range lookahead, and both endpoints in the ticket scratch.
A native probe pauses inside endpoint evaluation and checks that one step
consumes the allowance without allocating. It also exercises cancellation
and expiry at that point, and verifies the output bytes after resuming.
The Windows development probe for the initial change measured 593,484 body
calls on the default stack, with the same per-call SDK allocation maxima.

Named native arrays and loans, grouped byte images, text conversions
and borrowed-view calls use the same output continuation. The named native
path reuses slice capture and range endpoint work. Static output uses the
existing image-view parser and releases one temporary lexical row at a
time. The native probes cover both bound operands, borrowed results and a
sliced native view with cancellation and deadline expiry.

Statement and for-header dispatches that have no valid child now retain
one token of direct-CALL lookahead in the body cursor before reporting the
original diagnostic. Invalid grouped post clauses use the bounded grouped
syntax scanner. Accepted scalar post clauses replay through the scalar
store cursor after the body has closed. The synchronous adapter retains its
own replay route.
On Windows development with the default stack, the native probe measured
597,667 body calls. At most two SDK requests totaling 74,344 bytes occurred
in one call. No eight-bank allocation was requested.

Temporary native output owners use the same array and slice continuation as
captured CALL arguments. The effect publishes only its lexical suffix to the
output cleanup, after the literal or returned array and its bounds complete.
The synchronous output API retains its own driver. On Windows development,
the native suite including the new cancel, deadline, and output cases counted
599,097 body calls with at most two SDK requests totaling 74,344 bytes per
dispatch and no eight-bank allocation.

The Engine's classified aggregate tails use their array, record-constructor,
or record-projection cursor. Over-depth aggregate tails advance only enough
grouping tokens to locate the original limit error. They no longer invoke a
second synchronous body parser.

The Engine expression driver stages native array and slice projections,
tagged constructor payloads, and scalar reads of named static byte views.
For static ranges it saves the endpoint state before a child expression
starts, publishes any live parent into its lexical suffix, and releases the
owners one at a time after the range or read completes.

Grouped static byte operands and direct byte-literal indexing now use the
expression driver. A direct literal keeps its existing OPEN order after
evaluation of a scalar index. Temporary array CALL results retain their owner
while the index is lowered. Scalar record projections stage CALL or constructor
evaluation before selecting a field. Capture lowering stages grouped image
arguments and record subobject arguments before advancing to the next argument.
`text::bytes` and `text::equal` also use the byte-view cursor. Equality keeps
an owned left view live during the right operand, then releases right and left
in the original order after emitting the comparison.

The Windows development run with the default stack measured 679,342 body
calls. Its largest dispatch attempted two SDK allocations totaling 74,352
bytes, with no eight-bank request. The new fixtures stop partway through the
projection or capture, check cancellation and deadline cleanup, and then
complete a separate run that returns 77.

`text::valid_utf8` uses the Engine expression cursor for array literals,
array and slice names, returned owners, and grouped array joins. A bounded
probe distinguishes immediate and named bounds from computed endpoints. The
three array IR forms remain distinct. While a computed endpoint runs, the
temporary array is present in its lexical cleanup environment. Returned
native slice dependencies are published into that environment and released
in reverse order, one row at a time.

The Windows development and release suites each reached 695,128 body
dispatches on the default stack. The new predicate probes stop at an endpoint
or before the final IR instruction. The next dispatch admits one batch
without an SDK allocation.
They cover cancellation, deadline expiry, normal completion and lexical
cleanup on an early return. Across the suite a body dispatch attempted at
most two SDK allocations totaling 74,624 bytes.

`compiler.fy::advance_conditional_record_value` now resumes captured calls,
projected literals and record-valued nested conditions within conditional-arm
assignments. The selected destination is kept until the RHS and terminator are
checked. Literal replacements load the staged values one leaf per advance.
`advance_module_bodies` handles each body request before it can reach the
synchronous `complete_body_child_metered` compatibility driver.

The Windows development suite covered the new CALL, literal copy and nested
join checkpoints. A dispatch at each checkpoint admitted one batch and made
zero allocation attempts. The suite covered 718,978 body dispatches, with
at most two SDK allocations totaling 74,920 bytes in one body dispatch.

The conditional-arm and top-level replacement cursors classify the RHS head,
evaluate it, and then check the suffix. The top-level Engine cursor keeps
the destination selected over the RHS and validates the RHS type before the
semicolon. It no longer replays a malformed RHS through
`record_assignment_rhs`. Native fixtures exercise bad arguments, fields,
groups, nominal types and terminators. A Windows AMD64 development run on the
pinned Fairy C v0.9.0 toolchain covered 727,442 body dispatches and a maximum
of two SDK allocations requesting a total of 74,920 bytes in one dispatch.

On top-level replacements, the SELECT stage retains its immutable nominal
layout plan. A local or returned record reuses that plan and validates the two
copy ranges in separate continuations before STORE. A literal reuses the
selected target proof after its staged leaf copy. The independent Program
verifier checks the resulting IR.

The native probe checks admission of at most one batch per body dispatch and
measures SDK allocation requests. Conditional-arm record writes use
`destination_place_work` and `destination_record_work` to resume selection and
copy proofs without draining catalog validation. Named reference acquisition
in the stepped Engine also uses its incremental lookup to reject invalid local
operands. Synchronous body work remains in `complete_expression_operand`,
including fallback calls to `array_argument`, `record_argument` and reference
acquisition when source classification cannot select a continuation. These
fallbacks leave the body-wide bound open.

`verify-runtime-engine.py --profile all` measures the native bridge used by
the Engine fixtures. `compile-call-bounds.json` records the highest SDK
allocation requests, attempted bytes, frees, and explicit C zero and copy
bytes in one invocation of each reached phase. The test enforces finite
limits for the ordinary, input, output and configured project fixtures,
including body lowering. The limits use the pinned layouts and exercised
source paths. The checks cover status, success, cancellation, deadline expiry
and injected allocation failures.

| Boundary | Source limits and operation |
| --- | --- |
| Select and begin | `runtime_engine.fy::begin_selected_compile` and `begin_selected_input_compile` move one preselected entry through a temporary vector into an already reserved entry slot. The native begin reads the entry's owned allocation size and reserves it in the ledger without copying source bytes. Only the native begin is counted by the probe. Project begin calls the source loader and index synchronously before the ticket exists. |
| Observe and step entry | `observe_compile` checks ownership and reads one job and one status. A live step dispatches one phase. A terminal step returns the recorded status. |
| Source preparation and lowering | Phases 0, 1 and 6 use `metadata_budget.fy::admit` for metadata stages. Phase 1 reserves a single candidate backing, clears at most 4,096 bytes per step, then seeds the typed fields on a separate step. Literal or signature collection starts after initialization. `runtime_engine.fy::reserve_compile_conditional` reserves one level plus its 32-slot directory on first insertion. New and reused levels clear at most 4,096 bytes per step before seeding. Both kinds of initialization advance the batch counter independently of compiler Fuel. Some specialized operand paths still run a synchronous parser. |
| Proof and literal image | Phase 2 allocates one ordinary or output proof and initializes its typed fields. Phase 7 can allocate one image vector and at most 4,096 payload bytes. Literal copy advances use at most 256 payload bytes in `static_image.fy::advance_freeze`. |
| Policy quotas and execution preparation | `check_pending_project_image` first checks at most 16 IR functions. Type advances in `compile_type_budget.fy` visit up to 16 register or function rows, four record declaration or field rows, four array declarations or comparisons, or eight view sites. Later phases walk list/place requirements, at most two scans of eight entry formals, call captures and reachability. |
| Retention and publication | A retention allocation requests two vector backings at most. Phase 16 copies at most 1,024 bytes. Phase 17 seals fixed fields and can assign the full output preparation record. Phase 18 moves one Program into its reserved slot and releases compile scratch. The Program is visible only at successful completion. |
| Cancel, expire and detach | The cleanup paths can release up to 40 SDK blocks. This includes one proof, two image blocks, two unpublished retention blocks, the conditional directory and up to 32 levels, one candidate, and one selected Index. Detach resets one fixed-size compile record. Neither operation requests SDK allocations. |

The v0.47.0 probe checks that clearing a conditional level consumes no
compiler Fuel, performs no copy, and can be cancelled mid-clear without
retaining a Program or its scratch. The type-image fixture checks a
16-field declaration with exact Fuel and with Fuel exhausted at the last
field. Fixed and mixed schedules compare batch counts and compiler and guest
Fuel. The C SDK measures the configured 16-file byte-input profile and checks
that a published Program survives cancellation of a later compile. Remaining
synchronous semantic fallbacks limit the scope of the body-wide claim.

On Windows AMD64 with MSVC `/O2`, the v0.47.0 private run measured a maximum
explicit body clear of 4,096 bytes for an 82,200-byte conditional level. It
completed 20 level clears and cancelled one partial clear. The maximum copy
in a body call was 15,008 bytes when installing the cursor and join. Image
retention copied at most 1,024 bytes in a call. Cancellation released at
most seven blocks in the observed fixtures, and the probe finished with no
live heap allocations. The public C work report's elapsed samples depend on
the host and run conditions. The byte and visit limits give no elapsed-time
guarantee.

On the same Windows toolchain, the full unoptimized private Engine harness
and the standalone raw nested-call comparison hit the default stack limit
on both v0.46.0 and v0.47.0. The focused 32/33 control-boundary comparison and
the public CLI's 32/33 nested-call regression passed with the default stack
in both v0.47.0 profiles.

Before body children could yield, the baseline fixture observed
`complete_body_child_metered` draining an expression in a single phase 6
dispatch. `expression_scratch` gives its `Vec` one initialized bank and the
pinned SDK requests space for eight banks. The recursive scratch bound in
`module_budgeted_compile.fy::working_bound` describes simultaneously live
backing. Unconverted synchronous operands can still accumulate sequential
temporary requests within one call.

The baseline native fixture, before the captured scalar continuation, reported
the following maxima across calls on Windows AMD64. Each column is measured
independently. Allocation attempts include injected failures.

| Dispatch | SDK attempts | Requested bytes | Explicit C clears | Explicit C copies |
| --- | ---: | ---: | ---: | ---: |
| Candidate and metadata (1) | 1 | 199,072 | 199,072 | 0 |
| Proof start (2) | 1 | 52,320 | 52,320 | 0 |
| Body (6) | 11 | 1,792,640 | 72,648 | 15,008 |
| Plain/input retention allocation (12) | 2 | 176,512 | 0 | 0 |
| Output retention allocation (15) | 2 | 194,496 | 0 | 0 |
| Retention copy (16) | 0 | 0 | 0 | 1,024 |

The body maximum includes calls with requests of 288,576 bytes, the reviewed
eight-bank backing size. The fixture observed up to five requests of that
size in one body call. The first conditional level and its directory alone
request at most 74,184 bytes. The measured body totals are workload evidence.
The per-profile receipt is `build/runtime-engine/20261205T214119820330Z/receipt.json`.

The Windows AMD64 comparison for the v0.12 work uses the same fixture and
pinned Fairy C v0.9.0. The candidate allocation is 209,032 bytes before and
after splitting initialization in the development run. After the change,
the development and optimized profiles reported identical maxima below.
The maximum explicit clear on phase 1 dropped from 209,032 to 4,096 bytes.
The phase 2 allocation maximum is 52,320 bytes. Its explicit clear dropped
to zero because the typed seed writes every proof field. Phase 16 still
copies at most 1,024 bytes. The phase 17 typed C assignment of `Preparation`
has a fixed 2,248-byte size in the reviewed layout and is outside the explicit
copy counter. The native probe observed two successful
cancellations with a partially initialized candidate. The lifecycle fixtures
check the charged and live heap bytes after cancellation, timeout and publication.
Local receipt: `build/runtime-engine/20261207T224650691270Z/receipt.json`.

The 4,096 allowance prices metadata stages. It does not cap allocation,
copying, or execution time for the entire dispatch. The receipt covers
explicit bridge copies and clears, including failure and teardown paths.
Generated Fairy aggregate assignments, synchronous helper visits, and allocator
and filesystem latency are outside these counters. A uniform caller budget
requires resumable lowering for the remaining semantic children and separately
budgeted source admission for project and host-backed compilation.

The synchronous C ABI admits at most 16 named source rows, up to 4,096 total
payload bytes and 4,096 identity bytes, subject to the Engine's lower policy
limits for row count and payload. In
[the C embedding bridge](../../tools/embed-preview/main.fy),
`source_snapshot` copies admitted bytes into its owned builder and calls
`source_snapshot::freeze` before the compile function reaches the Engine.
The source and identity ceilings describe input, separate from the inline
Snapshot assignment and scratch used while validating and freezing it. The plain entry path then calls
`module_index::build`, `module_index::match_source_names`, and
`entries::select_i32` synchronously. The configured entry path delegates to
`runtime_engine::compile_preview_output`, which also builds its index before
selecting an entry. The private `begin_compile` entry point receives an
already selected entry. Its current probe cannot establish the cost of
beginning a compile from C source rows. Any admission deferred across calls
must own the bytes it reads, and cancellation must release the partial
snapshot and index. Cancellation while candidate initialization is incomplete
frees the backing and refunds the charge without invoking typed cleanup for
an unpublished candidate.

A public proposal can then add an owner-thread compile ticket with
begin/advance/observe/cancel/release operations. Advance accepts a caller
budget in verified work units. Observe consumes none. Cancellation,
expiry and failure expose a stable terminal status with no Program.
Successful completion transfers a Program once. Keep synchronous
`bc_compile`, runtime `bc_step`, and the revision-2 structs and export
table available. Assign the new entry points to a separately negotiated
extension once the per-call bound and ticket ownership are verified.

## Executed verification and remaining work

[Windows evidence](../evidence/runtime-engine-compile-memory-windows-20261107.json)
records native development/O2 success, seven new Engine groups, nine scalar
budget groups and all retained control/input/output/OS/retention fixtures. Tests
cover four-mode exact/one-less working and combined limits, zero incoming
allocation and unchanged epoch/ID on early rejection, real allocation-ordinal
failure sweeps, source rollback, peer pins, moves, closed/exhausted observations,
and Engine compilation/execution at captured-call depth 32 with rejection at 33.
SDK live allocations/bytes return to zero; default stacks are 1MiB/4KiB without
compiler overrides. The original standalone combined 32/33 fixture is unchanged.

The later [evaluation checkpoint](../evidence/compiler-evaluation-source-windows-20261113.json)
records the expanded lowering reservation, 28 standalone memory groups per
profile and final Engine integration. Test-only constructor scopes and admission
callbacks separate named retention faults from the global compile allocation
sweep. Combined runtime boundaries use real simultaneous owners whose bytes
exceed the preserved compilation high-water mark, within the existing 64-owner
limit; exact/one-less denial, pins, rollback and physical cleanup remain checked.

Per-Instance frames/input/owners/loans/descriptors/output, simultaneous Instance
peaks, pending host state, native stacks and the remaining combined Engine quota
are open. Bounded compilation, cancellation/poison and public delivery remain
in [the accepted inventory](../product/04-remaining-work.md). Public gates, VM
capacities, opcode prices and Fuel defaults/ceiling are unchanged.
