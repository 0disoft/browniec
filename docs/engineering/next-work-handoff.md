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

The proposed 16 KiB profile depends on a verified compile work and memory
budget. The ordinary and `--project-32` profiles still have a 4 KiB total
source limit. Native Windows AMD64 MSVC optimized and Ubuntu WSL AMD64 Clang
low builds of `8ebd427f` checked a three-module cross-module rule and returned
77 at 4,096 bytes. Adding whitespace to reach 4,097, 10,240, or 16,384 bytes
produced `compile_limit` (exit 3) with `--json-v2` for both commands and both
profiles. This exercised admission only for the larger inputs.

- [Snapshot and loader](../../src/source_snapshot.fy) define the fixed-width
  source backing and its bounds. [The CLI](../../src/cli_project.fy) feeds that
  ceiling into the anchored loader before selecting the entry.
- [The compact source context](../../src/source_context.fy) and the scoped
  lexers encode 15-bit start and exclusive end offsets. Alias targets are
  stored separately. Private raw and staged fixtures compare name resolution,
  visibility, BOM and file EOF against buffers extending to 16,384 bytes.
- Compiler lowering borrows the sealed source bytes from the active Index.
  The [retention bridge](../../native/runtime-engine/bridge.inc) still copies
  the inline Snapshot as plain bytes. A heap-backed Snapshot needs explicit
  ownership transfer or deep copying there, with allocation accounting and
  rollback. The whole-body compile allowance remains a prerequisite.
- Keep the [worker frame](../../src/worker_project_wire.fy) on its current
  profile. The first larger profile covers trusted local check and run.
  Exercise real 10 KiB rules, report compile and verification p95 and
  peak working memory, validate the 16/32-source profiles, and preserve
  source identities and byte positions before enabling the option.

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
a storage test. A larger Brownie profile still needs that storage wired
through source acquisition, ownership and compile accounting. Several
compiler helpers select synchronous raw parsing above 4,096 source bytes
and need a bounded path before the larger profile can be measured.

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
