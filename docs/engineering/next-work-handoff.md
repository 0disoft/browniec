# Local handoff for the next thread

Current checkpoint: [private compiler source stages](compiler-source-stages.md).
Twenty-three source kernels now include canonical value catalog inspection,
five-frame type grammar, annotation mapping, complete single-source typed
signatures and canonical result/parameter planning. Legacy signature State
layouts stay unchanged; typed scratch banks are separate. Type/catalog/lexer
originals publish only at complete success. Raw type/annotation/scan/prepare
oracles remain independent; owning adapters drain synchronously. No public
Pending compiler or measured time/peak-stack improvement follows.

Current 8 native groups/profile pass exact raw results/diagnostics,
capacity/rollback, four-wrapper function signatures with 32 controls (33 reject)
and existing value/control execution. Engine development/O2 pass default stacks
and zero exit SDK heap. All 335 inputs match `f3995df`; 328 production
modules retain LF. Transport keeps 36 bindings/51 layouts and equivalent 176
aggregate graphs; Core/Cursor/Machine remain 172400/1184/1792 bytes. See
[value signature evidence](../evidence/runtime-compiler-value-signatures-windows-20261111.json) and preceding literal/record/
signature/foundation evidence. Older unit receipts remain frozen snapshots.

The [local annotation stack repair](native-stack-regressions.md#private-local-annotations)
supersedes the raw-adapter overflow below this historical checkpoint. Both local
annotation and function signature fixtures execute at 32 controls and reject 33
in Windows development and O2 on the default stack. Keep the combined fixtures
when changing recursive body lowering.

The preceding [twenty compiler proof kernels](runtime-authority-metadata-stages.md#compiler-proof-stages)
remain connected to owning input/output and borrowed-return compilation. The
[setup/cache/seal/cleanup and CALL/RET stages](runtime-authority-metadata-stages.md)
remain integrated into owning Pending execution. Preparation exposes Pending
before entry; failure/cancel cleanup consumes no guest Fuel and preserves the
first cause. Repeat cancel or step until terminal; publication/refunds remain
terminal. See the [proof evidence](../evidence/runtime-compiler-proof-windows-20261111.json)
and [lifecycle evidence](../evidence/runtime-lifecycle-windows-20261110.json).

## Required continuation of the authorized lowering slice

1. [Body-derived canonical interning and repeated header admission](compiler-source-stages.md#body-types-and-repeated-headers)
   have private stages. Preserve the combined local-annotation/control-depth
   fixture for subsequent body lowering.
2. [Literal Builder initialization and final publication](compiler-source-stages.md#builder-scratch-and-final-publication)
   have private stages in the synchronous collector. Larger compiler scratch
   construction and synchronous native image allocation/copy remain separate.
3. Continue slice origin inference after the declaration-token and type cursor.
   Preserve all seventeen rounds and error order while bounding the remaining
   expression, CALL and control-flow children.
4. Aggregate parameter/result preparation; then body/statement/expression/control
   lowering with explicit task/continuation requests. A metered call to the
   existing recursive `body` is still atomic and is not a valid completion.
5. Final entry-call restrictions, output normalization and repeated raw context
   validation/state setup outside scoped name lookup.
6. Integrate the full lowering coordinator only after all its semantic children
   resume independently. Compare emitted IR and exact diagnostics, then execute
   complete Engine images on default stacks again.

The user authorized source lowering and small verified local commits. Continue
this same scope without asking for authorization again. The broader completion
goal stays paused; this handoff grants no unrelated work or remote delivery.
Read [AGENTS](../../AGENTS.md) and the [remaining inventory](../product/04-remaining-work.md).

Fixed initial scratch construction, post-proof cache planning, admission
allocations, raw synchronous discovery and the remaining runtime inventory are
not bounded by these kernels. Logical framing is not an instrumented scalar-
field/byte/CPU bound. Public Pending compile, deadlines/STOPPING/poison and full
R02-R05 closure remain unimplemented.

Use `build/toolchain/fairyc.exe`, default stacks and no hidden overrides. Keep
production LF and raw comparison helpers independent. The deep borrowed-return
compile fixture exercises real nested constructor pressure; retain it and keep
the flattened seeds in `output_proof_work::inspect` equivalent to both empty
constructors. Do not restore the full parser Table in every proof State. The
historical stash `39f1c91dcaa8edef5194f8d37b75069d20ce92a0` contains superseded
cache/layout drafts; do not apply it wholesale.

## Larger trusted projects

Trusted local `check` and `run` can select `--project-16k`. This synchronous
CLI profile accepts 16 sources and 16,384 aggregate UTF-8 bytes. The ordinary
and `--project-32` profiles retain their 4 KiB totals, and the
[worker frame](../../src/worker_project_wire.fy) stays on its existing profile.

The [anchored loader](../../src/anchored_source_loader.fy) seals the acquired
bytes into an owning [Snapshot](../../src/source_snapshot.fy). The compiler
borrows the payload from the Index. CLI diagnostics retain the acquired source
while owned input and retained Program copies clone the initialized payload.
The [native retention bridge](../../native/runtime-engine/bridge.inc) admits
only the empty Buffer representation when copying an inline Snapshot in
chunks. The [transport review](../../tools/runtime_engine_transport.py) checks
that field layout before building the bridge. The 32-byte Buffer header raises
the private Engine's eight-slot Index reservation by 256 bytes. The compact
[source context](../../src/source_context.fy) uses 15-bit offsets and separate
alias targets.

Run `python tools/verify-trusted-project-profile.py PATH-TO-BROWNIEC --samples 31`
to check the 4,096/4,097 and 16,384/16,385 boundaries, native file and stdin
input to a 10 KiB three-module program, source hashes, byte locations and
option rejection. Windows AMD64 MSVC and Ubuntu WSL AMD64 Clang 21.1.8 passed
in both development and optimized builds. The 31-process scalar `check` p95
was 161.569 ms and 86.781 ms on Windows, then 15.770 ms and 3.716 ms on Linux.
One Clang development process used 8,020 KiB peak RSS.
Those measurements include startup, I/O, compilation and verification.
Compile-only time, verification-only time and peak compiler working memory
remain unmeasured for this profile.

Linux's uncached optimized build reproduced the pinned Fairy C shared
60-second C toolchain deadline. The diagnostic build with only that deadline
relaxed prepared the Clang object cache. A fresh locked build with the
unchanged pinned compiler used the cache and produced byte-identical output
(`be009c685f496be23366fb57e38b54277de8033f9d8da655671eac031d0609ef`).

### Isolated 16 KiB backing experiment

An isolated Ubuntu WSL checkout of `8ebd427f` tried widening the loader,
Snapshot and compiler context to 16 KiB. It used a 15-bit start plus an
11-bit name length for compact spans and kept the alias target and export
bits at their original offsets. The pinned Fairy C v0.9.0 rejected the
wider mutable arrays during `fairyc check` before producing a Brownie
executable. A standalone minimal program isolated the failure.

```fairyc
module main;

fn i32 main() {
    var u8[4097] data = [0; 4097];
    data[0] = 1;
    return data[0] as i32;
}
```

`fairyc check` accepts this program with 4,096 elements and reports
`E1008` at the assignment with 4,097, 8,192 or 16,384. A separate locked
Linux AMD64 Clang low build passed with a 16,384-byte `std::bytes::Buffer`
using `resize_zeroed` and a mutable view to write the last byte. This is
a storage test that preceded the trusted CLI integration. Several compiler
helpers select synchronous raw parsing above 4,096 source bytes. The larger
profile uses the synchronous CLI and has no per-dispatch Engine contract.

### Public staged compile gate

The existing revision-2 [C entry points](../../include/brownie.h) remain
synchronous. [SDK source admission](../../tools/embed-preview/main.fy)
copies and authenticates the input rows, then builds a module index before
the [private Engine](../../src/runtime_engine.fy) accepts a selected entry.
The native call probe records allocation and bridge memory work by compile
phase. During body lowering it also records saved, loaded, prefix-checked and
appended binding rows. [`expression_source_work`](../../src/expression_source_work.fy)
transfers live rows and commits a captured argument's suffix directly into the
parked CALL. [`complete_captured_operand`](../../src/compiler.fy) can still run raw
reference, slice, record or array argument lowering within one dispatch.
The counters cover the measured work and do not certify a universal bound.

The [native Engine replacement fixture](../../tools/runtime-engine/engine_step_tests.fy)
interleaves an existing Instance with a compile, cancels the first candidate,
and publishes the second. The old Instance returns 77 after its Program handle
is released and a new Instance returns 88. The fixture also checks that
cancellation returns the compile source charge.

Before exposing a ticket API, stage or explicitly exclude these paths for the
first supported profile. Admission must establish eligibility before a job
becomes visible, and cancellation must release partially acquired source and
candidate storage under the same work envelope. The synchronous API remains
the supported [rule replacement path](../embedding/rule-replacement.md).

## Full remaining inventory

The inventory has 48 named IDs. L07 lexical compatibility is implemented;
**47 IDs remain incomplete, including substantial partial implementations**.
This is an inventory count, not 47 untouched features or a completion percentage.

| IDs | Remaining accepted work |
| --- | --- |
| L01-L06 | Public project/module/entry loading; complete inference and grouped/constructor/aggregate/reference composition; public Buffer and wide/nested Option/Result composition; full assignment and must-use contracts. |
| B01-B05 | Complete public returned-reference admission; mutable/non-byte/Buffer-object references and returned-image host lifetimes; full CFG last-use/root conflicts, generations and bounded descriptor reclamation. |
| D01-D05 | Instance-owned/accounted Buffer and registry integration; conditional fresh-root unions, general methods/AllocError/public admission; failure and partial-initialization cleanup; resumable UTF-8/text/equality work across chunks. |
| R01-R05 | Public Engine/Program/Instance lifecycle and policy/run binding; complete preallocation/accounting and stack containment; payload plus metadata work bounds; deadlines, cancellation/STOPPING/poison; bounded cleanup and quantum-independent Fuel/results. |
| I01-I02 | Public binary file/stdin input and binary/JSON/text sinks; immutable policy/grant binding, deadlines/cancellation, total accounting and staged publication without replay on sink failure. |
| H01-H04 | Executable requirements/catalog/grants, actual VM host dispatch and typed destination adoption, HOST_REQUEST/WAITING_HOST/reply checkpoints, bounded commits and complete quota/reservation integration. |
| C01-C05 | Public project/policy/catalog/grant loaders and CLI controls; restricted check/run/worker surfaces; bounded multi-source diagnostics; complete version/result metrics; deliberate full-profile caps and IR/cost reconciliation. |
| W01-W06 | Real Windows restricted process/AppContainer/token/Job setup; authenticated bounded IPC; broker publication barrier; cancellation/deadline/drain races; completion-owned I/O leases/REAPING; aggregate budgets and actual OS denial/race evidence. |
| E01-E04 | Public C lifecycle exports beyond the ABI-info bootstrap; production lazy registries and one-process ownership; handle/pin/output/error lifetimes; clean-machine executable/DLL packaging and separately verified Linux execution. |
| V01-V05 | Full source-to-VM conformance; focused mutation/fuzz/OOM coverage; representative performance and memory measurements; retained build/cache/scratch costs; release/compatibility/rollback/platform evidence and minimal useful CI. |

Open target decisions also remain: source/operand/profile limits, dialect and
IR/cost/ABI compatibility, and how to measure the accepted performance targets.
Targets (unmeasured) include reused setup p95 <=1ms, 10KiB compile+verify p95
<=10ms, empty Instance accounted memory <=32KiB, zero warm scalar-loop
allocations, and 100 retained edit builds <=32MiB excluding reported debug/
toolchain artifacts. The current 4KiB source ceiling cannot execute the 10KiB
compile target; reconcile the profile before claiming it.

## Working discipline

Use `build/toolchain/fairyc.exe`; preserve production LF and the pinned runtime.
Do not modify the fairyc checkout or introduce hidden compiler/stack overrides.
Sol High workers can own disjoint source, test and documentation files; the
parent serializes transport review, native verification and local commits.
The complete goal remains broader than the private engine subset.
