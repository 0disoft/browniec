- Latest CALL66 capture-cache checkpoint (2026-11-08): [Immutable CALL66 cache](docs/engineering/runtime-call-capture-cache.md)
  kernel `ced4289` and owning integration `5f9bfc3` retain independently proved
  immutable recipes after the returned-view bridge. Selected origins stay in
  Preparation field 7; Plan is field 8. Owning synchronous execution and every
  pending resume use zero binding/chain/creator helper entries; raw execution
  independently re-proves and retains scans. Five kernel and six actual returned-
  view groups plus Engine/kernel regressions pass Windows development/O2 with
  default stacks, zero resume SDK allocation attempts and zero exit SDK heap.
  One additional focused live-Held rejection/restoration group passes both profiles.
  Plan is 900 bytes; Preparation 1344 -> 2248 and Stored 23360 -> 24264, including
  padding. Reserved Vec8 backing adds 7232 charged bytes per retained Program.
  Fixed/mixed quanta preserve exact Fuel/output/diagnostics, moves, released pins,
  cancellation/refunds and malformed-source/recipe rejection. No timing or peak-
  stack improvement measured. Public admission, other metadata/setup/proof/seal/
  cleanup bounds, deadlines/STOPPING/poison and R02-R05/full inventory remain open.
  The user resumed only this cache slice; the broader goal stays paused. Local
  only, no push/release/deployment. See linked evidence for exact source inputs.

- Predecessor registry-prerequisite checkpoint (2026-11-07): [Fairy handles](docs/engineering/abi-handles.md)
  (`fef9fd3`) passed ten native groups per development/release profile; unchanged
  kernel/test/compiler evidence was retained after the root 227-source/2487-MIR
  composition check. [Windows guard/TLS](docs/engineering/abi-thread-identity.md) (`5618726`)
  passed real development/optimized OS hosts, including live-TLS release checks: eight concurrent threads, 1024
  guarded updates, 32 sequential lifetimes and nonwrapping ticket exhaustion.
  These separate components are not yet one lazy process registry or public
  Engine/Program/Instance APIs. Full E02/E01, host exchange and inventory remain
  open. Host TLV codec `6560805` separately passed ten groups in both profiles.
  No public gates, existing Fuel prices/defaults/caps or delivery changes.

- Predecessor host-wire checkpoint (2026-11-07): [Typed TLV codecs](docs/engineering/host-wire.md)
  validate/encode exact request and success/error/fatal payloads with whole-message
  preflight and header-inclusive 1MiB limits. Implementation `6560805` passed ten
  native groups per Windows development/release profile (six new, four scalar
  regressions), with 227 checkout/Git-raw matching inputs and 218 LF modules.
  Catalog binding/digest, actual host dispatch/adoption, process-wide handles,
  Engine/Instance/VM ABI and the full inventory remain open. Public host/embed
  availability, existing limits and Fuel prices/defaults/caps are unchanged.

- Predecessor ABI-bootstrap checkpoint (2026-11-07): [Windows DLL query](docs/engineering/abi-bootstrap.md)
  now exports only `bc_get_abi_info_v2`; Fairy owns admission/metadata and a small
  native shim marshals the exact 32-byte result. `ad86fc9` passed 53 real DLL calls
  in each development/optimized profile, C/C++ layouts, guard pages, singleton
  exports and four fail-closed controls. Unicode output and empty tool PATH pass.
  Build uses included ABI references; the original ZIP is optional provenance.
  All 228 root/feature inputs match checkout/Git raw bytes; all 217 production
  modules retain LF. Native bootstrap freezes nine feature inputs; it does not
  execute the VM. See [evidence](docs/evidence/abi-bootstrap-windows-20261107.json).
  E01/full embedding, Engine/Instance/handles and all other accepted inventory
  work remain open. CLI availability/Fuel/gates are unchanged. Local only.

- Predecessor terminal-operands checkpoint (2026-11-07): [Final Buffer/view operands](docs/engineering/value-terminal-operands.md)
  now propagate terminal control after real receiver/index work without the
  enclosing byte operation or duplicate cleanup. `093475d` passed five new
  development groups across two scoped snapshots, seven integrated development
  regressions and all twelve final release groups. The four retained group bodies
  and helpers are byte-identical; only an ambiguous .none fixture was annotated.
  All 227 union inputs match checkout/Git raw bytes; all 216 production modules
  retain LF. See [evidence](docs/evidence/value-terminal-operands-windows-20261107.json).
  The combined 32/33 fixture and existing opcodes/prices/public/Fuel gates remain.
  Nonfinal/unreachable contexts, fresh loop owners, general references and the
  full runtime/host/isolation/embed/platform/delivery inventory remain open. Local only.

- Predecessor void-bottom checkpoint (2026-11-07): [Terminal void-return operands](docs/engineering/value-void-bottom.md)
  now compose private `return <bottom>;` without an extra return/capture/cleanup.
  `37c3994` passed five new development groups on byte-identical worker inputs,
  four integrated development regressions and all nine integrated release groups.
  All 226 union inputs match checkout/Git raw bytes, all 216 production modules
  are LF, and all 220 worker inputs match integration. See [evidence](docs/evidence/value-void-bottom-windows-20261107.json).
  The combined 32/33 depth fixture is unchanged. Bare return and non-bottom
  rejection remain; VM/opcodes/prices/public gates/Fuel defaults/caps are unchanged.
  Fresh loop owners, other bottom/general references, methods/AllocError and
  runtime/host/platform/delivery remain open. Full completion remains open. Local only.

- Predecessor safe-cast checkpoint (2026-11-07): [Private retained-value strict widening](docs/engineering/value-safe-casts.md)
  now passed 15 groups in each Windows native profile on `4b0601b`, using locked
  disjoint mirrors and default stacks. All 227 inputs match checkout/Git raw bytes;
  all 216 production modules are LF. See [evidence](docs/evidence/value-safe-casts-windows-20261107.json).
  Unary/postfix precedes explicit `as`, then binary operators; chains associate
  left to right. The existing matrix admits 7 of 36 scalar pairs without implicit
  conversion. Effects evaluate once; bottom validates scalar target syntax without
  reading/emitting/interning a cast. The combined 32/33 depth fixture is unchanged.
  No VM, opcode, pricing or public admission changes. Fresh loop-carried owners,
  remaining bottom/general references, methods/AllocError and runtime/host/platform
  work remain open. Full completion remains open. Local only.

- Predecessor header-owner checkpoint (2026-11-07): [Deferred anonymous loop-header owners](docs/engineering/value-loop-header-owners.md)
  now preserve pre-existing retained seeds when their last view is rebound on a
  repeating edge. Compiler protection survives snapshots/trims/nested loops;
  reached exits release only their mask and terminal cleanup releases all after
  preflight. Real owners stay charged; no dummy owner, payload copy or source replay.
  `03c758a` passed 15 groups per Windows native profile with locked disjoint
  mirrors and default stacks. All 228 inputs match checkout/Git raw bytes;
  all 216 production modules are LF. See [evidence](docs/evidence/value-loop-header-owners-windows-20261107.json).
  The combined depth fixture is byte-identical. No runtime field/opcode, existing
  price, public gate or Fuel default/cap change. Next: fresh loop-carried owners,
  private safe casts, remaining bottom/general references, methods/AllocError and
  runtime/host/platform work. Full completion remains open. Local only.

## Composed Windows native checkpoint

The [integration contract](docs/engineering/parallel-integration.md) separates
feature receipts from the final composed root check. Reproduce the bounded
integration with:

```text
python tools/verify-parallel-integration.py --profile release --cli-smoke
```

[Final evidence](docs/evidence/parallel-integration-windows-20261107.json) records
four native groups and three tool-free public CLI cases on 233 exact root inputs.
Feature-specific Windows evidence remains separate: [IR inspection](docs/evidence/inspect-ir-windows-20261107.json),
[catalog](docs/evidence/host-catalog-windows-20261107.json),
[fresh loop owners](docs/evidence/value-fresh-loop-owners-windows-20261107.json),
and the [actual internal registry C host](docs/evidence/abi-registry-windows-20261107.json).
This is not full-profile, public Buffer/host/embed or platform/release completion.

## Actual Windows DLL ABI bootstrap: verified subset

`python tools/build-abi-bootstrap.py` builds only the real query DLL and C host,
using included canonical references rather than requiring the original ZIP.
On `ad86fc9`, development and optimized hosts each passed 53 actual DLL calls,
with exact layout, untouched failure outputs, canaries and guard pages. C++17
layout compilation and dumpbin singleton-export/host-import checks also passed.
A Unicode output directory and a cleared runtime environment with empty tool
PATH pass. Four builder rejection controls create no native objects or DLLs.
All four PE files retain default stacks; no compiler/linker environment override
is accepted. Root `fairyc check --locked` passes 225 sources / 2450 MIR functions.
The [contract](docs/engineering/abi-bootstrap.md) and
[evidence](docs/evidence/abi-bootstrap-windows-20261107.json) bind nine frozen
native-feature inputs and all 228 root/feature Git-raw matching inputs.
This proves bootstrap only: Engine/Instance/VM exports, full E01, public embedding,
other platforms and clean-machine/package validation remain open.

## Private terminal Buffer/view operands: Windows verified

On `093475d`, five new development groups passed across two worker snapshots;
only a concrete Option annotation in one fixture changed. The four retained
passing group bodies and helpers, and every production/config input, match final
bytes. Integration ran seven development regressions and all twelve final release
groups. Each successful guest independently verifies before native VM execution.
The [contract](docs/engineering/value-terminal-operands.md) and
[evidence](docs/evidence/value-terminal-operands-windows-20261107.json) preserve
both original reports and the unchanged-body proof. All 227 union inputs match
checkout/Git raw bytes; 216 production modules retain LF. The unchanged combined
32/33 depth fixture ran in both root profiles with default stacks.

```text
python tools/verify-value-terminal-operands.py --profile development --regressions-only
python tools/verify-value-terminal-operands.py --profile release
```

There was no second all-five development invocation on the final complete module.
Public CLI, other platforms and full runtime/lifecycle validation remain open.

## Private void-return terminal operands: Windows verified

On `37c3994`, five new development groups passed in two independent selections
on 220 byte-identical final inputs. Integration reused those current results,
then ran four development regressions and all nine release groups in parallel:

```text
python tools/verify-value-void-bottom.py --profile development --regressions-only
python tools/verify-value-void-bottom.py --profile release
```

The [contract](docs/engineering/value-void-bottom.md) and
[evidence](docs/evidence/value-void-bottom-windows-20261107.json) distinguish each
batch. All 226 union inputs match checkout/Git raw bytes; 216 modules retain LF.
The unchanged combined admitted32/rejected33 fixture ran in both root profiles.
No enlarged stack or compiler override was used. Public CLI, other platforms,
allocation-failure sweeps and full lifecycle accounting remain unverified here.

## Private retained-value safe casts: Windows verified

`python tools/verify-value-safe-casts.py` passed 15 isolated groups per native
profile on `4b0601b`: five new cast groups and ten ownership/join/bottom/depth
regressions. The [contract](docs/engineering/value-safe-casts.md) and
[evidence](docs/evidence/value-safe-casts-windows-20261107.json) record all 227
checkout/Git-raw matching inputs, default stacks and the unchanged 32/33 fixture.
The new suite covers 36 scalar pairs (7 admitted, 29 rejected), 47 successful
fixtures, 21 additional type rejections and eight invalid bottom targets.
Public CLI and cross-platform/failure-sweep validation were not run for this
private source increment. Predecessor receipts below retain their original
inputs and scopes.

## Optional bottom smoke

`python tools/verify-value-bottom-smoke.py` runs development/release concurrently,
each as one native image calling 23 selected checks. The Windows fixture links
the production clock and builds under its own verified lock. The smoke check
shares a process and timeout across the checks and adds a call frame. Keep the
isolated depth, process, I/O and leak checks.
[Usage and results](docs/engineering/value-bottom-smoke.md).

- Predecessor native view-call checkpoint (2026-11-07): [Shared Buffer view CALL/RETURN](docs/engineering/value-view-calls.md) now
  publishes up to eight argument aliases atomically and returns only a window
  contained in the selected caller origin across authenticated adjacent frames.
  `4c8c84d` passed 12 native groups per Windows profile (six new); all 223 inputs
  match checkout/Git raw bytes and 214 production modules are LF. See [evidence](docs/evidence/value-view-calls-windows-20261107.json).
  This is the native prerequisite; guest reference signatures/IR/source remain
  next, followed by view-valued joins and the remaining full-profile work.
  Public admission/prices remain unchanged. Local commits only; no push/release.

- Buffer view copying, 2026-11-07: Private [Buffer view copying](docs/engineering/value-view-copy.md) now accepts
  `bytes::copy(ref view)` and qualified/range/temporary inputs, returning an
  independent exact `Result<Buffer,u8>`. APPEND_VIEW112 independently proves live
  views, a live distinct unpinned Buffer and a fresh Result; runtime prepays
  publication and copies only authenticated initialized bytes without payload
  staging. The anonymous capture closes before Result wrapping; named views stay
  pinned. Kernel `3d158ba` and integrated source/VM `223260f` are local commits.
  Windows development/release each passed 21 groups (nine new) in three
  disjoint batches. All 224 union inputs match checkout/Git raw bytes; all 213
  production modules are LF. The unchanged admitted32/rejected33 depth fixture
  executes in both profiles. See [evidence](docs/evidence/value-view-copy-windows-20261107.json).
  Next: general reference parameters/results, reference-valued joins, methods,
  public AllocError/admission, text/I/O, full Engine/Instance/host/cancellation,
  isolation and platform/delivery. Existing prices, no-view setup costs and public
  Fuel default256/ceiling16000000 stay unchanged. The full objective remains open.
  Local only; no push/release/deployment.
  Full language/public CLI/native Fuel matrices, Linux, actual allocator/OOM,
  general stack/performance and clean-machine delivery were not rerun.

- Source Buffer views, 2026-11-07: Private [Buffer view source](docs/engineering/value-view-source.md) now lowers
  `bytes::view(ref Buffer) -> ref u8[]`, readonly aliases/ranges, index/length and
  mutable reference bindings with capture-before-endpoint evaluation. Lexical,
  return/propagation and loop exits close views before owners, including nonlocal
  `break`/`continue` inside endpoints. Source sentinel65 never enters executable
  types or signatures; general reference parameters/results remain gated.
  Windows development/release each passed 23 native groups (eight new) on
  `954cb96`; all 222 inputs match checkout/Git raw bytes and all 212 production
  modules are LF. The unchanged admitted32/rejected33 depth fixture executes in
  both profiles. See [evidence](docs/evidence/value-view-source-windows-20261107.json).
  Next: copy-from-view, reference-valued joins and general reference composition,
  public AllocError/admission, text/I/O, full Engine/Instance/host/cancellation,
  isolation and platform/delivery. Existing prices, no-view setup costs and public
  Fuel default256/ceiling16000000 stay unchanged. Local only; no push/release.
  The full objective remains open.
  Full language/public CLI/native Fuel matrices, Linux, allocator/OOM injection,
  general stack/performance and clean-machine delivery were not rerun.

- Ordered aggregate assignment source lowering is implemented at de0b4a0, with
  shared compiler selection/cleanup at ecf9cbb. Whole-array copy/self/fill/list
  and whole/child nominal record copy/constructor stores select before RHS, then
  END before anonymous result drops. Existing branch/return/propagation/loop
  cleanup sees the same pending mask. See the
  [source contract](docs/engineering/aggregate-place-assignment.md).
  Windows development/release each passed 4 source native groups and 282 tool-free
  CLI cases (169 aggregate source, 105 public Fuel, 4 reference-return and 4 switch
  cleanup cases). The helper checkpoint separately passed 2 native groups per
  profile on its own historical inputs. The current 197-input union matches
  checkout/Git raw bytes, with 178 LF modules and 307 test files / 1834 annotations.
  Both final source native selections run fresh. See the
  [Windows evidence](docs/evidence/aggregate-place-assignment-windows-20261107.json).
  Existing instruction prices/default 256/cap 16000000 remain; complete source
  budgets change deliberately, including list assignment 66083 to 72670.
  Resource/tag moves, grouped borrows, reference/Buffer joins and complete
  L04/C05/Engine/Instance/host/isolation/platform/delivery remain open. Full
  language/native Fuel matrices, LF mirrors, Linux, OOM/general stack/performance
  and clean-machine delivery were not rerun. Local only; no push/release/deployment.
  Earlier entries retain their checkpoint scopes.

- Aggregate-place driver integration now connects complete kind 3/4 and REPLACE87
  admission to both VM coordinators, with current array/record bindings, shared
  IDs, exact setup/instruction preflight and zero-Fuel place abort before native
  cleanup. Retained guards distinguish array roots from record nominal/site IDs
  and track every fill/list/constructor scalar input. See the
  [contract](docs/engineering/aggregate-place-execution.md).
  Windows development/release each passed 12 native groups (core 5/regression 7)
  and 105 tool-free public Fuel CLI cases on 199 checkout/Git-raw-matching inputs,
  177 LF production modules and 305 test-source files / 1828 annotations.
  Both profiles run final native selections fresh; no historical runtime result
  or native override is used. See the
  [Windows evidence](docs/evidence/aggregate-place-execution-windows-20261106.json).
  Public prices/default 256/cap 16000000 remain. Local implementation 3b1aa50.
  Full language/native Fuel matrices, LF mirrors, Linux, OOM/general stack/
  performance and clean-machine delivery were not rerun.
  Ordered aggregate-place source lowering and resource/tag move rules remain
  next; full L04/C05/Engine/Instance/host/isolation/platform/delivery remain open.
  Local only; no push/release/deployment. Earlier entries retain their scopes.

- Shared native place dispatch now uses one invocation vector and frame counter
  for scalar-array, exclusive-slice, scalar-record and both aggregate kinds.
  Legacy-only programs retain original formats/prices. Mixed aggregate programs
  use the same eighteen-word rows and END26; twenty directed cross-kind
  reselections cannot overwrite pending rows. Fuel precedes binding lookup;
  setup-prepaid abort keeps the serial and guest bytes. See the
  [contract](docs/engineering/place-dispatch.md).
  Windows development/release each passed 19 native groups and 105 tool-free
  public Fuel CLI cases on 198 checkout/Git-raw-matching current inputs, 177 LF
  production modules and 304 test-source files / 1821 annotations. Development
  combines four same-turn core groups with fifteen regression groups; only the
  unselected regression runner selector changed between them. Every production
  and test input stayed unchanged; release runs all nineteen fresh. See
  [Windows evidence](docs/evidence/place-dispatch-windows-20261106.json).
  Local implementation fa33853. Both VM drivers still use legacy dispatch;
  connect them and retained namespace/scalar-use guards before promoting kind3/4
  execution, then ordered source lowering. Public prices/default256/cap16000000
  and gates remain. Resource/tag moves and full L04/C05/Engine/Instance/host/
  isolation/delivery remain open. Full language/native Fuel, LF mirrors, Linux,
  OOM/general stack/performance and clean-machine delivery were not rerun.
  Local only; no push/release/deployment.

- Metered native aggregate places now capture invocation-local tickets and
  exact original array/nominal-subtree destinations in disjoint eighteen-word
  rows. All five final stores prepay Fuel, revalidate native owners/windows and
  publish atomically; shared list scratch recognizes selected REPLACE87. Setup
  prepays zero-Fuel abort, with up to 512 locations and 74,008 initialized metadata
  bytes. See the [contract](docs/engineering/aggregate-place-vm.md).
  Windows development/release each passed 15 native groups and 105 tool-free
  public Fuel CLI cases on 196 checkout/Git-raw-matching inputs, 176 LF production
  modules and 303 source-test files / 1817 test annotations. Both final native runs
  are fresh on implementation 48f6ef2, without historical reuse or native overrides.
  See [Windows evidence](docs/evidence/aggregate-place-vm-windows-20261106.json).
  Existing prices, default 256 and cap 16000000 and public executable gates remain.
  Next: shared legacy/aggregate IDs in both drivers, retained dependency guards
  and ordered source lowering. Resource/tag moves and full L04/C05/Engine/
  Instance/host/isolation/delivery remain open. Full language/native Fuel, LF
  mirrors, Linux, OOM/general stack/performance and clean-machine delivery were
  not rerun. Local only; no push/release/deployment.

- Independent aggregate-place IR now proves whole-array copy/fill/list stores
  and exact-nominal record copy/constructor replacement. Kinds3/4 and REPLACE87
  share the existing sixteen IDs, selecting-PC/phase graph, dense scalar pool and
  canonical scalar/owner/loan/CALL proof, without extra value registers. See the
  [contract](docs/engineering/aggregate-place-ir.md). Existing executable/image/
  returned-reference and native adapters retain their gates before Fuel/backing.
  Development/release each passed 15 native identities and 105 tool-free public
  Fuel CLI cases on 196 checkout/Git-raw-matching inputs, 175 LF modules and
  302-file/1808-test discovery. Development retains 13 unchanged same-turn groups
  and reruns two after a fixture-only repair/extension; release runs all15 fresh.
  Only that test file and the native runner selector changed after the initial
  14-pass/one-failure report; every production input stayed unchanged. See
  [Windows evidence](docs/evidence/aggregate-place-ir-windows-20261106.json).
  Public syntax/capabilities/prices/default256/cap16000000 remain. Metered
  aggregate snapshots, all five stores in both VM drivers, retained guards and
  ordered source lowering remain next. Resource/tag moves and full L04/C05/Engine/
  Instance/host/isolation/delivery remain open. Full language/native Fuel, LF
  mirrors, Linux, OOM/general stack/performance and clean-machine delivery were
  not rerun. Local implementation 2d36f3f.

- Private native aggregate destinations now capture whole scalar arrays and
  exact nominal record subtrees before RHS work, then revalidate original token,
  generation, shape/reservation and selected byte window before atomic owner-copy,
  fill, list or constructor publication. A reusable array scratch supplies only
  its checked selected-size prefix. See the
  [contract](docs/engineering/aggregate-selected-place.md).
  Development/release each passed 10 native groups on 180 checkout/Git-raw-matching
  inputs, 174 LF production modules and 301-file/1800-test discovery. Both final
  selections ran fresh after the scratch-prefix adapter fix. All six array tags,
  active/completed loans, expired generations, both record copy directions,
  canonical padding, late-source failures, maximum bytes/leaves/depth and full
  sixteen-owner/exact-backing stores pass. See
  [Windows evidence](docs/evidence/aggregate-selected-place-windows-20261106.json).
  No guest syntax, opcode, capability, price/default256/cap16000000 or allocation
  policy changes. Aggregate-place IR/lifetimes, metered snapshots, both drivers,
  retained guards and source integration remain next; native metadata pins no root.
  Full L04/C05/Engine/Instance/host/isolation/delivery remain open. Public CLI, full
  language/native Fuel, LF mirrors, Linux, OOM/general stack/performance and
  clean-machine delivery were not rerun. Local implementation 7403e9f.

- Independent aggregate copy IR now derives Direct, authenticated-identity
  candidate or complete Snapshot strategies for all five existing array/record
  copy operations and by-value CALL arguments. Canonical CFG owner/loan lifetimes
  and ordinary/image/returned-reference admission consume the same proof; native
  storage still validates actual tokens/windows before publication. Recursive
  equal static IDs retain fresh activation copies. See the
  [contract](docs/engineering/aggregate-copy-ir.md).
  Development/release each passed 30 native groups and 28 tool-free CLI cases.
  Development combines eight same-turn new core groups with 22 regression groups;
  release ran all 30 together. The 183-path manifest matches the checkout, with
  180 Git-raw matches and three pre-existing test CRLF/LF-only differences recorded.
  All 173 production modules are LF; discovery has 300 files and 1793 tests.
  Existing prices/default256/cap16000000 and public metadata remain. See
  [Windows evidence](docs/evidence/aggregate-copy-ir-windows-20261106.json).
  Generic aggregate selected places and resource/tag move rules remain next,
  alongside full L04/C05/Engine/Instance/host/isolation/delivery. Full language and
  native Fuel matrices, LF mirrors, Linux, OOM/general stack/performance and
  clean-machine delivery are outside this selection. Local implementation a31aeb8.

- Native aggregate byte-window proof now guards fresh array/record copies,
  homogeneous/mixed argument transactions and existing-owner assignment. Bounds
  use checked subtraction; direct copying needs disjoint windows, array self
  no-op needs authenticated identity after bool/loan checks, and records retain
  complete snapshots for overlap/padding normalization. See the
  [contract](docs/engineering/aggregate-copy-windows.md). Flat Shape preparation
  now constructs once at return, fixing reproduced release-only field metadata
  corruption; regression helpers check prepared tags/offsets before storage use.
  Development/release each pass 22 native groups and 20 tool-free CLI cases on
  184 Git-raw/checkout-matching inputs, 172 LF modules and 299-file discovery.
  Numeric self-array copies skip up to 65536 byte accesses without repricing;
  exact ordinary/retained marker Fuel stays65779/409865 for the array fixture
  and213577/557663 for the record fixture. No new opcode, owner, heap allocation,
  public flag or limit. See [Windows evidence](docs/evidence/aggregate-copy-windows-20261106.json).
  General IR copy/lifetime proof, aggregate selected places and resource/tag move
  rules remain open with full L04/C05/Engine/Instance/host/isolation/delivery.
  Full language/Fuel, LF mirrors, Linux, OOM/general stack/performance and
  clean-machine delivery were not rerun. Local only.

- Aggregate Fuel prices now come from `fuel.fy`; array/record/list adapters
  retain their validated layouts, dispatch rules and exact numeric charges.
  Default 256 and explicit CLI ceiling 16000000 remain. The public runner shares
  24 independent source/numeric oracles, including four grouped assignment target
  kinds in both actual routes. See the [contract](docs/engineering/public-fuel-limits.md).
  Development covers 51 native identities: 49 initially passed and two stale
  source-write oracles passed after repair. Release passes 24 affected identities
  (22 price/list/public-route cases plus the two repairs), and both profiles pass
  105 tool-free CLI cases. The full release attempt reached its 1200-second tool
  timeout; the remaining 27 native identities are not claimed as release passes.
  Product sources/CLI fixtures stayed unchanged after the native-test repair, so
  same-turn results are retained with the one test-only input delta explicit.
  See [Windows evidence](docs/evidence/public-fuel-aggregate-prices-windows-20261106.json).
  Current 187 inputs match checkout/staged Git raw bytes; all 171 production
  modules are LF. Full language, LF mirrors, Linux, OOM/general stack/performance,
  Engine/Instance/step/deadline/isolation/delivery were not rerun. Local only.

- Grouped scalar, array, exclusive-slice and record assignment targets now
  consume original-span syntax plans through existing typed slot/place lowering.
  Whole-array and whole/child-record transactions, index/old-value ordering,
  CALL/reborrow restoration and nonlocal cleanup retain their semantics. See the
  [contract](docs/engineering/grouped-assignment.md). Development/release each
  passed 18 native groups and 416 tool-free CLI cases (359 grouped assignment,
  57 public Fuel) on 195 Git-raw/checkout-matching inputs, 171 LF modules,
  297-file discovery and both locked LF mirrors. See
  [Windows evidence](docs/evidence/grouped-assignment-windows-20261106.json).
  Seven source pairs preserve instruction bytes/counts; all four kinds retain
  their exact ordinary/retained costs and 64 bindings. Twelve CLI cases preserve
  grouped final-value classification and one-time index CALLs. No extra opcode,
  runtime allocation, price/default256/cap16000000 change. Version JSON adds
  grouped_assignment_targets. Grouped borrows, generic aggregate overlap and
  full L04/C05/Instance/host/delivery remain open. Full language/original full
  native Fuel, Linux, OOM/general stack/performance/isolation/delivery were not
  rerun. Local only; earlier checkpoints retain their scopes.

- Private grouped-assignment syntax plans now preserve root/field spans,
  index operand lexer states and the pending operator without rewriting source
  or evaluating expressions. See the [contract](docs/engineering/grouped-place-syntax.md).
  Development/release each passed six native groups on 176 Git-raw/checkout-
  matching inputs, 171 LF modules, 296-file discovery and both locked LF
  mirrors. See [Windows evidence](docs/evidence/grouped-place-syntax-windows-20261106.json).
  Exact grouping32/33, selectors16/17, index-stack32/33, scoped EOF, token/native
  state bounds, literals/comments and original diagnostic offsets pass. The
  4097-byte fixture uses Buffer instead of an unsupported fixed array.
  This syntax-only prerequisite is not consumed by public lowering yet; no
  capability/profile/operation-price/default256/cap16000000 change. Public
  grouped assignment, grouped borrows, overlap and full L04/C05/Instance/host/
  delivery remain open. Public CLI/full language/Fuel, Linux, OOM/general stack/
  performance/isolation/delivery were not rerun. Local only; earlier checkpoints
  retain their scopes.

- Scalar-local source assignment now captures stable frame slots and old LOAD
  values before ten checked integer compounds, including value arms and pure
  for headers. Existing LOAD/operation/STORE proof needs no new opcode, place
  ID, native vector, owner or extent. See the [contract](docs/engineering/scalar-assignment.md).
  Development/release each passed 13 native groups and 186 tool-free CLI cases
  (129 scalar-assignment and 57 public Fuel) on 190 Git-raw/checkout-matching
  inputs, 170 LF modules, 295-file discovery and both locked LF mirrors.
  See [Windows evidence](docs/evidence/scalar-assignment-windows-20261106.json).
  Plain/compound ordinary exact Fuel is6/8; retained marker public Fuel is
  344088/344090. Plain assignment IR and all existing prices/default256/
  cap16000000 remain. Compound bytes match explicit old LOAD/operation/STORE.
  Version JSON adds scalar_local_compound_assignment. Grouped lvalues/borrows,
  aggregate overlap and full L04/C05/Instance/host/delivery remain open. Full
  language/original full native Fuel, Linux, OOM/general stack/performance/
  isolation/delivery were not rerun. Local only; earlier checkpoints retain
  their scopes.

- Owned-record scalar field source assignment now selects before RHS and captures
  old fields before ten checked integer compounds. Shared record/array/slice IDs
  and lexical snapshots preserve nested targets and nonlocal cleanup. See the
  [contract](docs/engineering/record-place-assignment.md). Development/release each
  passed 21 native groups and 286 tool-free CLI cases (111 selected-place,
  118 existing struct-write and 57 public Fuel) on 193 Git-raw/checkout-matching
  inputs, 170 LF modules, 294-file discovery and both locked LF mirrors.
  See [Windows evidence](docs/evidence/record-place-assignment-windows-20261106.json).
  Plain/compound ordinary public exact Fuel is240190/281220; retained marker
  public exact Fuel is584278/625309. Source IR/Fuel changes deliberately;
  existing prices/default256/cap16000000 remain. Version JSON adds two narrow
  record-assignment flags. A new native rejection test's excess result temporaries
  were moved to a per-case helper; no stack overrides. Scalar-local/grouped
  places, overlap and full L04/C05/Instance/host/delivery remain open. Full
  language/original full native Fuel, Linux, OOM/general stack/performance/
  isolation/delivery were not rerun. Local only; earlier checkpoints retain
  their original scopes.

- Owned-record selected-place IR now executes in both VM drivers through
  canonical current record bindings, exact setup/operation preflight and shared
  frame/END cleanup. See the [contract](docs/engineering/record-place-execution.md).
  Complete ordinary/image/returned-reference admission accepts kind2; recipe
  scalar-use and returned-array/record namespace guards are connected.
  Development/release each passed 27 native groups (seven new record execution,
  twenty record-proof/adapter/slice/guard/CALL regressions) and 57 tool-free
  public Fuel CLI cases on 190 Git-raw/checkout-matching inputs,
  170 LF modules, 293-file discovery and both locked LF mirrors.
  See [Windows evidence](docs/evidence/record-place-execution-windows-20261106.json).
  Exact ordinary native/public Fuel is215691/281219; retained native/public is
  559753/625290. Existing prices/default256/cap16000000 and source capabilities
  remain. Record source early selection/compounds, other places/overlap and full
  L04/C05/Instance/host/delivery remain open. Full language/original full native
  Fuel, Linux, OOM/general stack/performance/isolation/delivery were not rerun.
  Local only; earlier checkpoints retain their scopes.

- Private metered owned-record selected-place storage now has a distinct
  two-word prefix, mixed frame counters and atomic SELECT/READ/STORE/END
  preflight. See the [contract](docs/engineering/record-place-vm.md).
  Development/release each passed 34 native groups (nine new record adapter,
  twenty-five existing array/slice/proof/CALL groups) and 57 tool-free public Fuel
  CLI cases on 189 Git-raw/checkout-matching inputs, 170 LF
  modules, 292-file discovery and both locked LF mirrors. See the
  [Windows evidence](docs/evidence/record-place-vm-windows-20261106.json).
  Exact setup is 5077..72277; record SELECT/READ/STORE cost 41025 /
  41025+stride / 41025+2*stride; mixed END is 22. One Vec uses at most
  7202 words/57616 amd64 bytes. Existing prices/default256/cap16000000 and
  source capabilities remain. Executable kind2 remains gated; both drivers,
  image/returned-owner/recipe guards, record source and other places/overlap,
  full L04/C05/Instance/host/delivery remain open. Full language/original full
  native Fuel, Linux, OOM/general stack/performance/isolation/delivery were
  not rerun. Local only; earlier checkpoints retain their original scopes.

- Owned-record selected-place IR now has separate complete analysis with exact
  kind/site/scalar-ordinal identity, prepared scalar types, live mutable owners,
  common phases and root/CFG lifetime guards. See the
  [contract](docs/engineering/record-place-ir.md). Existing ordinary/image/
  returned-reference admission and both native adapters still reject the new
  kind before guest Fuel/backing work. Development/release each passed 28 native
  groups (nine new record, nineteen array/slice/CALL regressions) and 57
  tool-free public Fuel CLI cases on 187 Git-raw/checkout-matching inputs,
  169 LF modules, 291-file discovery and both locked LF mirrors. See the
  [Windows evidence](docs/evidence/record-place-ir-windows-20261106.json).
  All six scalars, same-type field substitution, mixed namespaces, phase/drop/
  return/abort guards, joins/backedges, per-function IDs, 128 leaves/registers,
  sixteen IDs, final selecting PC and original 32/33 CALL bounds pass. No old
  prices/default256/cap16000000, source syntax or capability changes. Record
  metered storage/VM/source integration, other places/overlap and full
  L04/C05/Instance/host/delivery remain open. Full language/original full native
  Fuel, Linux, OOM/general stack/performance/isolation/delivery were not rerun.
  Local only; earlier checkpoints retain their scopes.

- Native owned-record scalar locations now capture the original nominal owner,
  generation/reservation and nested scalar ordinal. Metadata-only selection and
  revalidated atomic read/store reuse the existing ledger, layout iterator and
  scalar codec. See the [contract](docs/engineering/record-selected-place.md).
  Development/release each passed 28 native groups (eight new record-place,
  six owner, six nested-storage and eight array-place groups), on
  176 inputs matching checkout and staged Git raw bytes. Both locked LF mirrors pass
  with 168 LF production modules and 290-file discovery. See the
  [Windows evidence](docs/evidence/record-selected-place-windows-20261106.json).
  All six scalars, replacement/RHS descriptor changes, invalid bool repair,
  stale/reused/cleared roots, malformed snapshots/ledgers, 16-deep nesting,
  128 leaves and full 16-owner/backing capacity pass. No guest syntax/opcode,
  price/default256/cap16000000 or capability changes. Record-place IR, metered
  VM/source integration, scalar-local/grouped places, overlap and full
  L04/C05/Instance/host/delivery remain open. Public CLI/full language/Fuel,
  Linux, OOM/general stack/performance/isolation/delivery were not rerun.
  Local only; earlier checkpoints retain their scopes.

- Exclusive-slice source assignment now selects/checks bounds before RHS and
  captures old scalars before ten checked integer compounds. Shared array/slice
  IDs and lexical snapshots preserve targets across nested writes/CALL/reborrow
  restoration and nonlocal cleanup. See the
  [contract](docs/engineering/slice-place-assignment.md). Development/release each
  passed 17 native groups and 533 tool-free CLI cases: 112 new assignment,
  222 existing exclusive-source, 74 mutable-parameter, 68 reborrow and 57 public
  Fuel cases. The 194-path input union matches checkout hashes; 189 also match
  staged Git raw bytes, with five selected legacy CRLF/LF-only differences
  recorded separately. Both locked LF mirrors pass with 167 LF production
  modules and 289-file discovery. See the
  [Windows evidence](docs/evidence/slice-place-assignment-windows-20261106.json).
  Plain/compound ordinary public exact Fuel is 152817/156984; retained marker
  public exact Fuel is 496907/501075. Source IR/Fuel changed deliberately;
  existing prices/default256/cap16000000 remain. Version JSON adds two narrow
  slice-assignment flags. Record/scalar-local/grouped places, overlap and full
  L04/C05/Instance/host/delivery remain open. Full language/original full native
  Fuel matrices, Linux, OOM/general stack/performance/isolation/delivery were
  not rerun. Local only. Earlier checkpoint notes retain their scopes.

- Exclusive-slice selected-place IR now executes in ordinary and retained VM
  drivers through canonical frame/site ticket maps, complete admission and
  metered setup/operation preflight. See the
  [contract](docs/engineering/slice-place-execution.md). CALL/frame cleanup,
  retained owner-root mapping, image recipes and scalar-use guards are connected.
  Development/release each passed 22 native groups (six execution and sixteen
  existing proof/array/guard/CALL groups) and 57 tool-free public Fuel CLI cases
  on a 186-path Git-raw/checkout-matching input union, 167 LF production
  modules, 288-file discovery and both locked LF mirrors; see the
  [Windows evidence](docs/evidence/slice-place-execution-windows-20261106.json).
  Independent exact Fuel is 91458 ordinary with eight backing bytes, 156986
  ordinary public, 435522 retained native and 501059 retained public. All six
  scalars, caller/formal same-ID snapshots, restored CALL/lexical tickets,
  post-store Fuel abort with payload preservation/explicit retry, malformed
  admission and original ordinary/retained 32/33 CALL bounds pass. Existing
  prices/default256/cap16000000 and source capability metadata remain. Source
  slice early selection/compounds, other places/overlap and full
  L04/C05/Instance/host/delivery remain open. Full language/original native Fuel
  matrices, Linux, OOM/general stack/performance/isolation/delivery were not
  rerun. Local only.

- Metered exclusive-slice selected-place storage now supplies explicit slice/mixed
  invocation vectors, frame phases/counters and native setup/operation preflight.
  See the [contract](docs/engineering/slice-place-vm.md). Canonical caller-supplied
  restored tickets preserve the original location across CALL/reborrow rotation;
  existing executable VM admission and source capabilities remain gated.
  Development/release each passed 20 native groups (eight adapter and twelve
  existing array/slice/restoration groups) and 57 tool-free public Fuel CLI cases
  on a 186-path Git-raw/checkout-matching input union, 167 LF production
  modules, 287-file discovery and both locked LF mirrors; see the
  [Windows evidence](docs/evidence/slice-place-vm-windows-20261106.json).
  Extended preparation is 5067/72267 Fuel at widths 1/16; slice SELECT/READ/STORE
  cost 4129 / 4162+stride / 4162+2*stride, and extended END costs 22. One metadata
  vector has at most 7201 words/57608 amd64 bytes. Legacy array-only storage and
  instruction prices/default256/cap16000000 remain. Next: canonical current-binding
  integration in both drivers, frame/CALL cleanup, returned/image/recipe guards,
  slice source lowering and other places; full L04/C05/Instance/host/delivery stays
  open. Full language/original native Fuel matrices, Linux, OOM/general stack/
  performance/isolation/delivery were not rerun. Local only.

- Exclusive-slice selected-place IR now has separate analysis-only admission,
  with exact kind/site identity, available authority, phases and close/end guards.
  See the [contract](docs/engineering/slice-place-ir.md). Existing validators and
  native snapshot preflight/cost reject the new kind before execution; no source
  syntax, public capability, instruction price or limit changes.
  Development/release each passed 24 native groups and 57 tool-free public Fuel
  CLI cases on a 185-path Git-raw/checkout-matching input union, 166 LF production
  modules, 286-file discovery and locked LF mirrors; see the
  [Windows evidence](docs/evidence/slice-place-ir-windows-20261106.json).
  Same-ordinal kind confusion, suspended parents, selected close/child-end,
  phases/joins/backedges, existing exact Fuel and original 32/33 CALL bounds pass.
  Metered slice storage, both VM drivers, image/returned-view/source integration,
  other places and full L04/C05/Instance/host/delivery remain open. Full language/
  original native Fuel matrices, Linux, OOM/general stack/performance/isolation/
  delivery were not rerun. Local only.

- Native exclusive-slice selected locations now retain the original range,
  owner/session and reservation while revalidating canonical restored tickets.
  See the [contract](docs/engineering/slice-selected-place.md).
  Development/release each passed 13 native groups (nine snapshots, four existing
  restoration groups), with 172 Git-raw/checkout-matching inputs, 165 LF production
  modules, 285-file discovery and locked LF mirrors; see the
  [Windows evidence](docs/evidence/slice-selected-place-windows-20261106.json).
  In-bounds narrowed children, stale/reopened/reused sessions and malformed
  metadata fail; all sixteen owners/tickets and backing quota can be full.
  No opcode, price, source syntax or public capability changes. Exclusive-slice
  IR/metered storage/VM/source integration, other places and full L04/C05/Instance/
  host/delivery remain open. Public CLI/full language/Fuel matrices, Linux, OOM,
  general stack/performance/isolation/delivery were not rerun. Local only.

- Owned scalar-array source assignment now selects/checks bounds before RHS.
  Ten exact-type integer compounds capture the old scalar before RHS, reuse
  checked operations and preserve nonlocal cleanup across both VM drivers.
  See the [contract](docs/engineering/array-place-assignment.md).
  Development/release each passed 30 native groups and 230 tool-free CLI cases
  (61 legacy writes, 112 selected-place cases, 57 public Fuel), on a 188-path
  Git-raw/checkout-matching input union, 164 LF modules and common 284-file
  discovery; both locked LF mirrors pass. Fifty integer/operator pairs, all return
  kinds, loop/propagation exits, original CALL bounds, 64 locals and 30 sequential
  compounds pass. Source plain/compound public exact Fuel is 69308/69378 ordinary,
  413396/413467 with a retained marker. Existing instruction prices/default256/
  cap16000000 remain; source IR/Fuel changed deliberately. Version JSON adds two
  narrow array-assignment flags. Other place kinds/grouped lvalues/overlap,
  complete L04/C05/Instance/host/delivery remain open. No full language/original
  full native Fuel matrices, Linux, OOM/general stack/performance/isolation/
  delivery rerun. Local only. See the
  [Windows evidence](docs/evidence/array-place-assignment-windows-20261106.json).

- Compiler pending-place cleanup now preserves all 64 guest bindings with one
  native mask per lexical table and reuses existing loop metadata words. Return,
  failed propagation and loop-transfer paths emit END before owner/view cleanup
  or promotion, preserving selections surrounding an inner loop. See the
  [contract](docs/engineering/array-place-cleanup.md). Development/release each
  passed 21 native groups and 57 tool-free public Fuel CLI cases on a 184-path
  Git-raw/checkout-matching input union, 164 LF modules and common 283-file
  discovery; both locked LF mirrors pass. Existing exact costs and original
  ordinary/retained 32/33 CALL limits pass. Current guest bytecode/prices/default
  256/cap16000000 remain; source ordered selection/compound emission and other
  place kinds, full L04/C05/Instance/host/delivery remain open. No full language/
  original full native Fuel matrices, Linux, OOM/general stack/timing/isolation/
  delivery rerun. Local only. See the
  [Windows evidence](docs/evidence/array-place-cleanup-windows-20261106.json).

- Owned-array selected-place IR now executes in both ordinary and retained VM
  drivers with setup preflight, frame/CALL cleanup, returned-owner protection and
  recipe scalar-use checks. See the [contract](docs/engineering/array-place-execution.md).
  Development/release each passed 23 native groups and 57 tool-free public Fuel
  CLI cases on a 183-path Git-raw/checkout-matching input union, 163 LF modules
  and common 282-file discovery; both locked LF mirrors pass. Exact ordinary
  native/public/retained boundaries are 3853/69381/413452. Existing operation
  prices/default256/cap16000000 remain. Ordered source/compound assignment and
  other place kinds, complete L04/C05/Instance/host/delivery remain open. Full
  language/original full native Fuel matrices, Linux, OOM/general stack/timing,
  isolation and delivery were not rerun. Local only. See the
  [Windows evidence](docs/evidence/array-place-execution-windows-20261106.json).

- Metered native place storage: development/release each passed 14 native groups
  (six executor and eight location primitives), with 169 matching input hashes,
  163 LF production modules and locked LF mirrors. Exact per-instruction Fuel,
  type/shape/generation validation, descriptor/index rebinding, old scalar
  preservation, failed-store atomicity, last-frame/slot bounds and reuse pass.
  Driver/setup and retained guard admission remain gated; no public CLI/full Fuel,
  Linux/general stack/performance/isolation/delivery rerun. See the
  [contract](docs/engineering/array-place-storage.md) and
  [Windows evidence](docs/evidence/array-place-storage-windows-20261106.json).

- Independent owned-array place IR analysis: development/release each passed
  16 native groups (eight new proof, five array-IR, three void execution) on
  169 matching inputs and 162 LF production modules, with locked LF mirrors.
  Identity/phase, exact joins/backedges, normal root/return lifetimes, structural
  unreachable checks and execution rejection before Fuel/backing pass. These
  are analysis results; new VM dispatch and source syntax remain unimplemented.
  Existing void exact Fuel/full-register regressions pass; no full CLI/Fuel
  matrices, Linux or general stack/performance/delivery rerun. See the
  [contract](docs/engineering/array-place-ir.md) and
  [Windows evidence](docs/evidence/array-place-ir-windows-20261106.json).

- Native owned-array selected locations: development/release each passed 24
  native groups (eight new plus 16 existing owner/storage/layout groups), with
  169 matching inputs, 161 LF production modules and locked LF mirrors.
  These are native location snapshots, not guest source/IR place obligations.
  No CLI/full Fuel matrices, Linux, OOM/general stack/performance or delivery
  checks were rerun. Prices/default256/cap16000000 remain unchanged. See the
  [contract](docs/engineering/array-selected-place.md) and
  [Windows evidence](docs/evidence/array-selected-place-windows-20261106.json).

- Constructor arm inference is implemented at `bdb6d2b` on the bounded
  `6aaf473` constraint foundation. Complete final none/some and ok/err atoms,
  known typed values and shared mixed if/switch tails resolve existing shallow
  wrapper domains in either branch order. Ambiguous domains still fail.
  Development/release each passed 18 native groups and 440 tool-free CLI cases
  on 177 Git-raw/checkout-matching inputs, 160 LF modules and common
  278-file discovery; both locked LF mirrors pass. Forty-one unselected
  legacy fixtures differ only by CRLF/LF, with both hashes recorded. All six
  types, pending registers above/below 64, independent tag rejection, identical
  annotated/inferred IR, exact ordinary 9/8 and retained 344091 Fuel, qualified
  modules and original CALL bounds pass. See the
  [contract](docs/engineering/constructor-join-inference.md) and
  [Windows evidence](docs/evidence/constructor-join-inference-windows-20261106.json).
  Existing types/prices/default256/cap16000000 remain. Wider/resource wrappers,
  inference outside these final atoms/shared tails, general reference/Buffer
  joins, grouped lvalues/borrows and full C05/Instance/host/delivery remain open.
  No full language/public Fuel matrices/Linux/OOM/general stack/timing/delivery
  rerun. Local only.

- Fixed-array/plain-record switch values are implemented at `b6ed621` through
  the common exact-shape if/switch join, without a new opcode or result owner phi.
  Locals, arguments, returns, whole/child assignment, child constructor fields and
  scalar projections preserve selected-arm order, snapshots and nonlocal cleanup.
  Development/release each passed 24 native groups and 361 tool-free CLI cases on
  174 Git-raw/checkout-matching inputs, 160 LF modules and common 276-file
  discovery. Both locked LF mirrors pass; forty-one unselected legacy fixtures
  differ only by CRLF/LF, with both hashes recorded. One-site/four-byte backing,
  independent malformed-initialization rejection, exact ordinary/retained Fuel,
  native qualified modules and original CALL bounds pass. See the
  [contract](docs/engineering/aggregate-switch-expressions.md) and
  [Windows evidence](docs/evidence/aggregate-switch-expressions-windows-20261106.json).
  Existing prices/default256/cap16000000 remain. General reference/Buffer joins,
  broader constructor context, grouped lvalues/borrows, nested/resource array
  elements and full C05/Instance/host/delivery remain open. No full language/public
  Fuel matrices/Linux/OOM/general stack/timing/delivery rerun. Local only.

- Void functions/statements are implemented at `09e7250` on the independently
  verified IR foundation `ec20e7f`. Explicit/implicit returns and ordered CALLs
  retain existing owner/loan/image cleanup without a dummy result register.
  Development/release each passed 17 native groups, 298 tool-free language CLI
  cases and 57 public Fuel CLI cases on 182 Git-raw/checkout-matching inputs,
  160 LF modules and common 275-file discovery; both locked LF mirrors pass.
  Exact ordinary 4, retained native 688132 and public retained 688150 boundaries,
  the 128-register native limit and original CALL bounds pass. See the
  [contract](docs/engineering/void-source.md) and
  [Windows evidence](docs/evidence/void-functions-windows-20261106.json).
  Existing prices/default256/cap16000000 remain. Aggregate switch values, general
  reference/Buffer joins, broader constructor context, grouped lvalues/borrows
  and complete C05/Instance/host/delivery remain open. Original full public Fuel
  native selection, full matrices/Linux/OOM/general stack/timing/delivery not
  rerun. Local only.

- Fixed-array/plain-record if values are implemented at `33f32f4`, using lazy
  exact-shape result destinations and existing independent admission. Development
  and release each passed 21 native groups and 264 tool-free CLI cases on 172
  Git-raw/checkout-matching inputs, 160 LF modules and common 273-file discovery.
  Both locked LF mirrors pass. Forty-one unselected fixtures differ only by
  CRLF/LF, with both hashes recorded. Original record 32/33 native probes reproduce
  an existing overflow at `dda1cf6`; retained helper isolation preserves the
  original sources/limits/assertions, and eight exact originals additionally run
  through each public CLI. No stack override or reduced guest limit. See the
  [contract](docs/engineering/aggregate-if-expressions.md) and
  [Windows evidence](docs/evidence/aggregate-if-expressions-windows-20261106.json).
  General reference/Buffer joins, aggregate switch values, void, broader constructor
  context, grouped lvalues/borrows and the complete objective remain open.
  Existing operation prices/default256/cap16000000 remain. No full matrices/Linux/
  OOM/general stack/timing/delivery rerun. Local only.

- Scalar/shallow-tagged if expressions are implemented at `98a30ca`: exact bool
  conditions, mandatory value alternatives, else-if chains, inferred/contextual
  values, nested tails and existing arm scope/nonlocal cleanup use existing IR.
  Development/release each passed 11 native groups and 216 tool-free CLI cases
  on 168 checkout/Git-raw-matching inputs, 159 LF modules and common 271-file
  discovery; both locked LF mirrors pass. Forty-one unselected discovery files
  differ only by CRLF/LF, with both hashes recorded. Original inferred-local
  32/33 probes reproduced a pre-existing native harness overflow at `7b9a9de`;
  isolated ordinary/retained helper frames now preserve the original guest
  inputs, assertions and two successful runs. Four exact original sources also
  cover the full public wrappers in each native CLI profile. No stack override
  or smaller parser limit. See the [contract](docs/engineering/if-expressions.md)
  and [Windows evidence](docs/evidence/if-expressions-windows-20261106.json).
  Existing operation prices/default256/cap16000000 remain. Aggregate/reference/
  Buffer joins, broader constructor context, void functions, full C05/Instance/
  host/delivery and the full objective remain open. No full matrices/Linux/OOM/
  general stack/timing/delivery rerun. Local only.

- Grouped record values/projections are implemented at `7e26edd`, with focused
  verification at `7b9a9de`. Constructors, named owners and CALLs now compose
  through scalar field paths, inferred/typed locals, by-value arguments, returns,
  nested constructor fields and whole/child assignment. Constructor projections
  need zero record sites/backing; grouped pairs preserve exact instruction bytes.
  Development/release each passed 17 native groups and 178 tool-free CLI cases
  on 170 checkout/Git-raw-matching inputs, 158 LF production modules and common
  270-file discovery; both locked LF mirrors pass. Forty-one unselected legacy
  discovery files differ from Git only by CRLF/LF, with both hashes recorded.
  See the [contract](docs/engineering/record-expression-projections.md) and
  [Windows evidence](docs/evidence/record-expression-projections-windows-20261106.json).
  Existing prices/default256/cap16000000 remain. Aggregate-valued control flow,
  grouped lvalues/borrows, nested/resource array elements, full C05/Instance,
  host and delivery remain open. No full matrices/Linux/OOM/general stack/timing/
  delivery rerun. Local only.

# Validation

- Grouped array values/projections are implemented at `658ef47`: existing owners,
  literals and array CALLs now compose with index/length, inferred/typed locals,
  by-value arguments, returns, assignment and exact-u8 UTF-8 checks. Grouped
  immutable arguments retain the original 32/33 boundary without capture-table
  stack amplification. A development native harness overflow was isolated to
  unused ordinary Program staging and fixed by separating that test path, with
  original inputs/assertions retained. Development/release each passed 14 native
  groups and 145 tool-free CLI cases on 166 Git-raw/checkout-matching inputs,
  157 LF modules and 269-file discovery; both locked LF mirrors pass. See [the contract](docs/engineering/array-expression-projections.md) and
  [Windows evidence](docs/evidence/array-expression-projections-windows-20261106.json). Prices/default256/cap16000000
  remain. Record/control-flow expressions, grouped lvalues/borrows, nested/resource
  elements, full C05/Instance/host/delivery and the complete objective remain open.
  No full matrices/Linux/OOM/general stack/timing/delivery rerun. Local only.

- Public Fuel reconciliation is implemented at `31d784e`. Returned-runtime byte
  READ/LEN preflight now uses the shared price helper. Windows development and
  release each passed 35 native groups and 57 tool-free CLI cases, including eight
  independent public-source exact/one-short/one-more oracles. The same 169 inputs
  match the implementation commit's raw Git bytes; all 156 production modules are
  LF and the 268-file discovery identity matches. Verification used an isolated
  snapshot excluding preserved uncommitted grouped-array expression work. Default
  256, ceiling 16000000, operation prices and native host budgets are unchanged.
  See [the contract](docs/engineering/public-fuel-limits.md) and
  [Windows evidence](docs/evidence/public-fuel-reconciliation-windows-20261106.json).
  Full matrices/Linux/additional LF mirror/OOM/benchmarks/delivery were not rerun;
  Instance and the other C05 requirements remain open. Local only.

- Explicit native owned entry is implemented at `8bf37de`. The private
  `vm::run_slice_result_owned` accepts formal-indexed array/record owner tokens
  alongside scalar cells and borrowed captures. It prepays the existing aggregate
  CALL work and stages authority plus all value copies in one initial transaction.
  Copied formals bind into the existing frame/record registry; ordinary CALL,
  owned return and borrowed handoff cleanup reuse their existing paths. Value
  copying does not consume source tokens; borrowed Capture drop flags still apply.
  Admission/initial-entry failure preserves native owners/pool/payload. Execution
  failure after entry drains originals and copies at zero Fuel, preserving prior
  writes and the first error. Revalidate native input tokens after any error.
  Legacy `run_slice_result` stays scalar/borrowed-only. No public syntax, capability,
  Program-layout, price or public Fuel-cap changes; the private reserve is unchanged.
  Final Windows development/release each passed 30 native groups and 208 CLI cases
  on 497 matching input hashes. All 111 production files match `8bf37de`
  under Git LF. Development's seven-group entry batch began before the commit with
  identical final inputs; original batch HEADs are retained. Fresh native batches
  resume only with matching input/compiler/report hashes; no historical result reuse.
  Full M1/other M2/Linux/isolation/ABI/packaging/allocator/native size-stack/timing
  were not verified. Next: reconcile public metering, then general returned-view
  source bindings/admission. Local only; no push/release/deployment. See the
  [contract](docs/engineering/m2-slice-result-entry.md) and
  [Windows evidence](docs/evidence/m2-slice-result-entry-windows-20261104.json).

Earlier entries below retain their named implementation and verification scopes.

- Private record CALL and local ownership are implemented at `e01a9b1`, following
  shared record byte-view adapters at `bcd56f4`. The returned-view VM executes
  record create/copy/read/write/drop/assign/subassign/replace/subreplace and
  ordinary mixed scalar/array/record arguments/results. `enter_records` stages
  borrowed authority and the complete aggregate-copy batch together. SRET moves
  the sole validated owner token without payload copying. Proved terminal SDROP
  defers to the same atomic handoff as array/loan cleanup.
  The private registry retains sixteen exact-generation tokens/locations rather
  than a permanent 512-token record map. Frame initialization follows independent
  admission. Early dense-map native stack failures are superseded; final tests
  use no stack/compiler overrides and no result reuse.
  Final Windows development/release each passed 58 native groups and 506 CLI
  cases, with 494 matching input hashes and all 110 production files matching
  `e01a9b1` under Git LF. Both final profiles start at that implementation commit;
  native phase/CLI continuation inputs match. Full M1/other M2/Linux/
  isolation/ABI/packaging/allocator/native size-stack/timing were not verified.
  Native owned entry inputs, public metering and general result source bindings
  remain pending; public syntax/flags/Fuel stay unchanged. Local only; no push,
  release or deployment. See the [contract](docs/engineering/m2-slice-result-record-vm.md)
  and [Windows evidence](docs/evidence/m2-slice-result-record-vm-windows-20261104.json).

Earlier entries below retain their named implementation and verification scopes.

- Private owned-array and ordinary scalar/array CALL integration is implemented
  at `5cccbd3`, following native restoration/root cleanup at `9be6c7e`.
  `vm::run_slice_result` now runs owned locals, temporary repeated-array/owned
  CALL-result borrows, value argument copies, ordinary returns and token-moving
  ARET. Raw byte-view adapters reuse the existing public array VM semantics.
  `enter_arrays` stages borrowed authority and owned copies in one transaction;
  do not clone the full Runtime around it (that overflowed native dev stacks).
  Formal CLOSE is logical until Call restoration. Proved terminal CLOSE/END/DROP
  defer to atomic handoff_roots; failed cleanup preserves original metadata.
  Failures drain invocation state at zero Fuel, preserving first errors/writes.
  Final Windows development/release each passed 33 native groups and 2,215 CLI
  cases with 489 matching inputs, no final result reuse, and all 108 production
  sources matching `5cccbd3` under Git LF. Development started before the commit
  with identical final inputs; its original HEAD is retained. Full native M1/
  other M2/Linux/isolation/ABI/packaging/allocator/native size-stack/timing were
  not verified. Local only; no push/release/deployment.
  Next: record CALL and native owned entry inputs, public metering, then B04
  result source bindings/admission. Public syntax/flags/Fuel stay unchanged.
  See the [contract](docs/engineering/m2-slice-result-owned-vm.md) and
  [Windows evidence](docs/evidence/m2-slice-result-owned-vm-windows-20261104.json).

Earlier entries below describe their named implementation commits.

- Private returned-view VM bindings/dispatch are implemented at `e183e7a` and
  `d468ca1`; the existing scalar parser stack regression is fixed at `af4aa13`.
  `vm::run_slice_result` independently admits rootless borrowed inputs and executes
  63/64/65 with separate result identities, bounded frames, canonical loans,
  forwarding and transaction-owned terminal cleanup. A native Held receipt escapes
  only after successful handoff; parents stay suspended through descendants.
  After initial enter, failures drain invocation metadata at zero Fuel while
  preserving the first error and prior writes. Initial admission failure preserves
  input ownership. Guest-owned temporary roots and ordinary CALLs stay gated.
  Private reserve remains 80*65537; do not promote public syntax/flags/Fuel yet.
  Final Windows development/release each passed 11 native groups and 2,215 CLI
  cases, with 485 matching inputs and no final native result reuse. All production
  sources match `af4aa13` under Git LF. Pre-fix checks are superseded; final profiles
  rerun after the parser fix. Full native M1/other M2/Linux/isolation/ABI/packaging/
  allocator/native size-stack-usage/timing were not verified. Local only; no push.
  Next: mixed owned-local/ordinary CALL capture integration and public metering,
  then B04 source bindings/admission. See the
  [contract](docs/engineering/m2-slice-result-vm.md) and
  [Windows evidence](docs/evidence/m2-slice-result-vm-windows-20261104.json).

- Private scalar-slice body-origin analysis is implemented at `0d1a8cb`.
  `compiler::inspect_slice_results` returns one-based formal input summaries only.
  An internal length/CALL proxy Program reuses source and independent CFG/type/
  loan proof; no Program or runtime ticket escapes this entry point. Exact formal
  anchors, reordered forwarding, lexical subviews and grounded recursion resolve
  in at most 17 monotone passes. Conflicting, local/temporary/by-value origins and
  ungrounded cycles reject; every emitted return is checked conservatively.
  Public compilation and actual returned-reference execution remain gated.
  Windows development/release each passed 12 native groups and 990 CLI cases,
  with 462 matching final inputs and retained identities rechecked. Development
  native checks precede a CLI-only fixture-count correction; CLI results precede
  an ignored verifier serialization fix. Exact original inputs/reuse are recorded;
  release reruns all selected checks. Two production paths differ from `45e74f3`;
  99 old sources match under Git LF. VM layouts/opcodes/prices/capabilities stay.
  Next is returned-view IR/result handoff proof and selected-capture retention.
  Full native/M1/other M2/Linux/isolation/packaging/allocator/native size-stack/
  timing and actual returned-reference execution were not verified. Local only;
  no push/release/deployment. See the
  [contract](docs/engineering/m2-slice-result-origins.md) and
  [Windows evidence](docs/evidence/m2-slice-result-origins-windows-20261103.json).

- Private scalar-slice result signatures are implemented at `1ced18e`.
  `functions::scan` records exact scalar/access metadata and an eight-bit upper
  bound of compatible input positions. Candidates are not a body-origin or
  lifetime proof. Public compilation rejects every borrowed-result declaration
  before IR/result preparation, including unreachable functions. No returned
  borrow executes; VM layouts, prices, profiles and public capabilities stay
  unchanged. Windows development/release each passed 12 native groups and 902
  tool-free CLI cases, with 459 matching final inputs and retained identities
  rechecked. Two production paths differ from `d0924f8`; 98 match under Git LF.
  Next is independent single-origin body proof, then result/capture handoff.
  Full native/M1/other M2/Linux/isolation/packaging/allocator/native size-stack/
  timing and actual returned-reference execution were not verified. Local only;
  no push/release/deployment. See the
  [contract](docs/engineering/m2-slice-result-signatures.md) and
  [Windows evidence](docs/evidence/m2-slice-result-signatures-windows-20261103.json).

- Call-scoped temporary-array borrows are implemented at `8983737`.
  Explicit `ref [value; N]` and `ref mut make()[lo..hi]` accept repeated literals
  and owned array CALL results, with whole/open/empty ranges and exact six-scalar
  modes. The hidden owner is published after initialization/CALL and before
  endpoints; OPEN follows endpoint evaluation. Reverse capture cleanup closes
  the view before DROP on normal return and lexical exits. Runtime failure drains
  canonical sessions and preserves errors/prior writes; initialized native
  failure payload may remain until invocation disposal. No second borrow owner,
  payload copy, runtime layout, opcode, price, Fuel or profile change. Version
  JSON adds `array_slice_temporary_arguments: true`. Windows development/release
  each passed 16 native groups and 812 tool-free CLI cases, with 457 matching
  final inputs and retained identities rechecked. Three production paths differ
  from `cbb9c41`; 97 others match under Git LF. Six prior test modules now reject
  wrong temporary element types instead of rejecting every temporary root.
  Parenthesized roots, repeated slicing, coercions and returned/escaping borrows
  remain unsupported. Full native/M1/other M2/Linux/isolation/packaging/allocator/
  native size-stack/timing were not rerun. Local only; no push/release/deployment.
  See the [contract](docs/engineering/m2-temporary-array-borrow-arguments.md) and
  [Windows evidence](docs/evidence/m2-temporary-array-borrow-arguments-windows-20261103.json).

- Call-scoped named-slice range arguments are implemented at `b8ab0eb`.
  Exact-mode `ref part[lo..hi]` / `ref mut part[lo..hi]` support six scalar types,
  owned/formal/derived parents, relative open/empty ranges and aggregate results.
  Endpoints complete before acquisition; readonly children reuse SUBSLICE/CLOSE,
  mutable children reuse BEGIN/END and canonical derived CALLs. CALL restores the
  anonymous child before capture cleanup resumes its named parent. Existing
  early-exit/error cleanup preserves original errors and earlier writes. The
  source-only descriptor gains a parent discriminator; runtime layouts, prices,
  opcodes and payload-copy behavior are unchanged. Version JSON adds
  `array_slice_named_range_arguments: true`. Windows development/release each
  passed 12 native groups and 854 tool-free CLI cases, with 454 matching final
  inputs and retained identities rechecked. Three production paths differ from
  `4b6ab2c`; 97 others match under Git LF. The new mutable admission fixture uses
  public execution while legacy gates remain. Temporary roots, repeated slicing,
  mode coercions and escaping/returned borrows remain unsupported. Full native/
  M1/other M2/Linux/isolation/packaging/allocator/native size-stack/timing were not
  rerun. Local only; no push, release or deployment. See the
  [contract](docs/engineering/m2-named-slice-range-arguments.md) and
  [Windows evidence](docs/evidence/m2-named-slice-range-arguments-windows-20261103.json).

- Call-scoped owned-array range arguments are implemented at `749f9bf`.
  `ref array[lo..hi]` / `ref mut array[lo..hi]`, open-ended and empty ranges
  evaluate usize endpoints once in order before OPEN and anonymous publication.
  The source-only capture descriptor owns no runtime ticket. Endpoint/later
  argument exits and runtime failures reuse existing cleanup; prior writes and
  original errors survive. Six scalar types and aggregate results work. Exclusion
  remains per owned root, including disjoint mutable ranges. Version JSON adds
  `array_slice_array_range_arguments: true`. Windows development/release each
  passed 11 native groups and 752 tool-free CLI cases, with all 451 final input
  hashes matching and retained identities rechecked. Three production paths
  differ from `e51b0ed`; 97 others match under Git LF. No runtime layout, opcode,
  price or payload-copy change. Named-slice ranges, temporary roots, mode coercions
  and returned/escaping borrows remain unsupported. Full native/M1/other M2/Linux/
  isolation/packaging/allocator/native size-stack/timing were not rerun. Local only;
  no push, release or deployment. See the
  [contract](docs/engineering/m2-array-borrow-range-arguments.md) and
  [Windows evidence](docs/evidence/m2-array-borrow-range-arguments-windows-20261103.json).

- Call-scoped whole-array borrows are implemented at `528934b`. Explicit
  `ref array` / `ref mut array` open anonymous handles during argument evaluation,
  before later arguments. Existing mixed capture cleanup closes them after CALL
  or on argument-time lexical exits; invocation cleanup drains runtime failures.
  Six scalar types, exact modes, duplicate readers, independent writers, nested
  calls and scalar/array/record results work. One temporary adds a static slice
  site/local, two registers and four existing instructions, without a payload
  copy or array owner. Version JSON adds `array_slice_array_arguments: true`.
  Windows development/release each passed 11 native groups and 644 tool-free CLI
  cases, with 448 matching final inputs and rechecked retained hashes. Development
  native results are reused after a readonly CLI expected-value-list correction;
  its original inputs/command are recorded. Three production paths differ from
  `04ab3ef`; 97 others match under Git LF. Inline ranges, temporary roots, mode
  coercions and returned/escaping borrows remain unsupported. Full native/M1/
  other M2/Linux/isolation/packaging/allocator/native size-stack/timing were not
  rerun. Local only; no push, release or deployment. See the
  [contract](docs/engineering/m2-array-borrow-arguments.md) and
  [Windows evidence](docs/evidence/m2-array-borrow-arguments-windows-20261103.json).

- Derived mutable CALL record results are implemented at `e8105f6`. Strict
  zero-slot/zero-generation record destinations precede loan staging and owned
  copying. Unchanged canonical SRET validates the exact-nominal unique result,
  restores the child and moves its existing token, without a second persistent
  result extent or payload snapshot. Six scalar field types, nested records,
  owned/shared/multiple-writer arguments, forwarding, recursion and assignment
  are supported. Version JSON adds `array_slice_reborrow_record_results: true`.
  Windows development/release each passed 20 native groups and 282 tool-free CLI
  cases (50 record result, 44 array result, 46 owned argument, 68 lexical reborrow,
  74 mutable parameter), with 445 matching final inputs and rechecked retained
  hashes. Development native results are reused after a CLI-only harness change;
  original native inputs and that reuse are recorded. Three production paths
  differ from `f8642ea`; 97 others match under Git LF. Full native/M1/other M2/
  Linux/isolation/packaging/allocator/native size-stack/timing were not rerun.
  Local only; no push, release or deployment. See the
  [contract](docs/engineering/m2-slice-reborrow-record-results.md) and
  [Windows evidence](docs/evidence/m2-derived-record-result-windows-20261103.json).

Earlier entries record their named commits; superseded gates are historical.

- Derived mutable CALL array results: implemented at `56842b9`. Strict empty
  caller destinations precede loan staging/copy publication. Existing canonical
  result validation, restoration and token transfer are unchanged. Development/
  release each passed 13 native groups and 232 tool-free CLI cases (44 array
  result, 46 owned argument, 68 lexical reborrow, 74 mutable parameter), with all
  443 input hashes matching and compiler/artifact/receipt identities rechecked.
  Derived record results remain gated. Full native/M1/other M2/Linux/isolation/
  packaging/allocator/native size-stack/timing were not rerun. See the
  [contract](docs/engineering/m2-slice-reborrow-array-results.md) and
  [Windows evidence](docs/evidence/m2-derived-array-result-windows-20261103.json).

- Owned arguments in derived mutable CALLs: implemented at `c9f2294`. Loan
  preparation precedes atomic array/record copying; only infallible authority and
  control publication follows. Exact charge, late bool/quota/stale-token failures,
  dirty cells and short register spans preserve the original invocation. Windows
  development/release each passed 16 native groups and 188 tool-free CLI cases,
  with 441 matching input hashes and retained compiler/artifact/receipt identities
  rechecked. Derived aggregate results remain gated. Full native/M1, other M2,
  Linux, isolation, packaging, allocator, native size/stack and timing were not
  rerun. See the [contract](docs/engineering/m2-slice-reborrow-owned-calls.md) and
  [Windows evidence](docs/evidence/m2-derived-owned-call-windows-20261103.json).

- Lexical mutable reborrow source: implemented at `3a07820`. Exact-mode children
  use existing op61/62 and restore their parents at all lexical exits, including
  array/record result transfer. Public independent proof rejects suspended access
  and unsupported derived CALLs before effects. Windows development/release each
  passed 9 native groups and 2,615 CLI cases (68 new reborrow, 74 mutable parameter,
  222 mutable slice, 244 readonly alias/subslice, 2,007 full M1). All 438 inputs and
  retained compiler/CLI/receipt identities were rechecked. Full native/other M2/Linux,
  isolation, packaging, allocator, native size/stack and timing were not rerun.
  See the [source contract](docs/engineering/m2-slice-reborrow-source.md) and
  [Windows evidence](docs/evidence/m2-slice-reborrow-source-windows-20261103.json).

- Public readonly u8 slice parameters: implemented at `6a7d206`.
  Public VM and CLI now admit verified `ref u8[]` signatures and explicit
  ref-name arguments. Full metadata/type/flow/lifetime validation remains;
  version JSON adds `array_slice_parameters: true`. Existing profiles, schemas,
  instruction prices and CLI Fuel limits are unchanged. Public calls use the
  shared metered CALL, dynamic slice dispatch and normal/error cleanup.
  Development and release each passed eleven native groups and 2,605 CLI cases,
  with 373 matching input hashes and retained CLI identities. Full native suites
  and Linux were not rerun.
  See [the public parameter contract](docs/engineering/m2-array-slice-parameters-public.md).

- Shared VM slice lifecycle: implemented at `eb8fcdd`.
  The shared execution loop tracks function/frame context, uses dynamic slice
  dispatch, and cleans borrowed roots before scalar/array/record returns.
  Invocation cleanup drains loans before clearing root bindings, preserving
  the original outcome or surfacing cleanup failure with metadata retained.
  Public borrowed execution remains gated; native integration exercises the
  shared loop after independent inspection. Public gate/CLI promotion is next.
  Development and release each passed five native groups and 2,541 CLI cases,
  with 372 matching input hashes and retained CLI identities.
  See [the lifecycle contract](docs/engineering/m2-array-slice-lifecycle-vm.md).

- Gated VM CALL frame publication: implemented at `89bd0bf`.
  CALL now uses mixed owner/borrow admission, stages at most eight scalar values,
  and publishes scalar arguments and child return metadata only after success.
  Non-scalar positions remain untouched. Public borrowed execution stays gated;
  dynamic slice dispatch and automatic normal/error cleanup are the next slice.
  Development and release each passed four native groups and 2,297 CLI cases,
  with 369 matching input hashes and retained CLI identities.
  See [the CALL frame contract](docs/engineering/m2-array-call-frame-vm.md).

- Parser stack containment: implemented at `10822ee` and `6cbe716`.
  Separate statement, identifier and local-read handlers keep unrelated scratch
  off recursive paths. Mixed-arm depth 10 and scalar-call depth 32 remain valid;
  excessive nesting returns `compile_limit`. Both Windows profiles passed six
  focused native groups and 2,335 CLI cases (full M1: 2,007; relevant M2: 328),
  with 127 matching input hashes. The full 84-group native suite, other M2
  matrices and Linux were not rerun. This resolves the parser follow-up from
  the historical toolchain adoption below without changing its evidence.
  See [the parser contract](docs/engineering/m1-parser-stack.md).

- Fairy C toolchain adoption: implemented at `465e380`.
  Historical result: compiler `eb274643` with SDK `0.0.0-stage0.87`; language `/20`
  and runtime ABI `/0` remain unchanged. Root and M0 SDK locks were adopted
  together. Windows exact-source reproduction and eleven provisioning cases pass;
  Linux is cross-built with static ELF/build-metadata checks only.
  Development M1 exposed a pre-existing parser stack overflow on
  `arm-depth-mixed-10`, reproduced in both old/new images with identical Brownie
  source bytes. The full development M1 matrix is not a pass. Both profiles
  passed nine native groups; development passed 526 M2 CLI cases, and release
  passed 2,495 CLI cases including all 1,969 M1 cases. Further verification
  and its limits are recorded in [the adoption contract](docs/engineering/toolchain-setup.md).

- Private dynamic slice instruction adapter: implemented at `af8ad1e`.
  Borrowed and derived u8 sites now resolve full-width owner tokens from the
  function/frame context for length, read, UTF-8, subslice and close. Retained
  children work after formal close. Fixed metadata Fuel precedes runtime root
  resolution; UTF-8 prepays the actual full-origin length before reading bytes.
  Owned sites retain existing dispatch and prices. Executable VM wiring and
  automatic normal/error cleanup remain pending; the execution gate is unchanged.
  Development and release each passed seven native groups and 326 tool-free CLI
  invocations, with 337 matching input hashes and retained CLI binaries.
  See [the dynamic slice contract](docs/engineering/m2-array-slice-frame-vm.md).

- Private mixed owned/borrowed CALL admission: implemented at `6282245`.
  Borrowed retention now prepares an unpublished pool/argument plan. Atomic owned
  array/record copying runs next; only success publishes retained tickets and
  origins. Complete Fuel combines the existing base/scalar, owned and borrowed
  costs once. Failures preserve original metadata and backing bytes without a
  payload clone or full frame snapshots. Executable dispatch and automatic VM
  cleanup remain pending, so the borrowed-signature gate is unchanged.
  Development passed 21 native groups; release passed nine focused native groups
  after the combined 21-group command timed out at 600 seconds. Both profiles
  passed 326 tool-free CLI invocations, with 335 matching input hashes.
  See [the mixed CALL contract](docs/engineering/m2-array-mixed-call-vm.md).

- Private metered borrowed-frame adapter: implemented at `c70abfa`.
  A separate native context binds dynamic roots by frame/formal ordinal. Entry
  prepays retention and cleanup, validates every original caller ticket, then
  atomically publishes independent child handles and root bindings. Cleanup stages
  all frame closes before clearing bindings; caller tickets and payload survive.
  Retained children remain forwardable after anchor close. This adapter is not
  connected to executable dispatch or mixed aggregate copies; the gate remains.
  Development and release each passed 16 native groups and 326 tool-free CLI
  invocations. See [the frame adapter contract](docs/engineering/m2-array-slice-call-vm.md).

- Independent borrowed slice flow inspection: implemented at `b6b5525`.
  `verifier.inspect` uses the shared validator to check formal entry masks,
  rootless reads/subranges/cleanup, exact join/backedge live sets, mixed CALL
  argument kinds and nonescaping normal exits. Borrowed positions never become
  scalar values; retained children can outlive closed formal tickets. Execution
  verify and VM/CLI admission retain the early borrowed-signature gate. No VM
  frame, opcode, Fuel or capability is enabled. Development and release each
  passed 16 native groups and 326 tool-free CLI invocations.
  See [the flow inspection contract](docs/engineering/m2-array-slice-borrow-flow.md).

- Gated borrowed slice source parameters: implemented at `8278682`.
  Source lowering accepts readonly `ref u8[]` formals and explicit `ref name`
  arguments over existing lexical slices, including forward/recursive forms and
  mixed scalar/array/record signatures. Formal-derived bindings use rootless
  origins and existing reverse cleanup. The core verifier still rejects every
  borrowed signature before runtime admission; CLI check/run return verification
  errors. No borrowed CALL execution or new opcode/Fuel/capability is enabled.
  Development and release each passed 19 native groups and 326 tool-free CLI
  invocations. See [the source contract](docs/engineering/m2-array-slice-parameter-source.md).

- Private borrowed slice instruction builders: implemented at `d001a75`.
  Existing UTF-8, length, read, close and subslice helpers now construct typed IR
  for rootless u8 formal/derived sites. Shape checks require one same-function
  formal; subslices require a derived destination and matching origin/function.
  Validation and capacity failures preserve IR. Owned-root open remains private
  to owned sites, and the core execution gate remains unchanged. No guest syntax,
  VM dispatch, Fuel or capability is enabled. Development and release each passed
  19 native groups and 252 tool-free CLI invocations.
  See [the instruction builder contract](docs/engineering/m2-array-slice-borrow-ir.md).

- Private borrow-aware slice IR builders: implemented at `d776d1d`.
  Owned, formal and derived sites share one collision-free sixteen-site lookup.
  Formal declarations reserve non-scalar positions; derived declarations flatten
  origins to the same-function formal. Checked live argument helpers return the
  existing CALL-table encoding. Admission failures preserve prior declarations.
  The execution gate remains; guest signatures, borrowed instruction lowering,
  VM CALL/frame transactions and metering are pending. No capability changes.
  Development and release each passed 15 native groups and 252 tool-free CLI
  invocations. See [the builder contract](docs/engineering/m2-array-slice-builders.md).

- Private borrowed slice parameter origins: implemented at `3f678ca`.
  Bounded formal-position, formal/derived origin and function metadata share the
  existing sixteen slice sites, with exclusive parameter kinds and independent
  liveness/ownership checks for proposed u8 call arguments. Entry masks do not
  claim owned array roots. The core verifier checks then rejects declared borrow
  parameters before VM backing/Fuel/dispatch until runtime integration exists.
  Existing source Programs keep zero metadata; no source syntax, opcode, Fuel
  price or version capability is enabled. Development and release each passed
  20 native groups and 252 tool-free CLI invocations.
  See [the origin contract](docs/engineering/m2-array-slice-parameters.md).

- Private atomic slice argument batches: implemented at `515c274`.
  Up to eight incoming tickets are validated against the original pool before
  staging independent whole-range handles sharing their existing read sessions.
  Reverse-order batch cleanup stages both metadata tables; late failures preserve
  the original tables, generations and batch. Caller/peer handles survive.
  No payload copy, new owner, opcode, Fuel price or version capability is added.
  This is an unmetered native foundation: source slice parameters/results,
  dynamic parameter origins, CALL/frame integration and mixed argument
  transactions remain pending. Development and release each passed 14 native
  groups and 252 tool-free CLI invocations.
  See [the batch contract](docs/engineering/m2-array-slice-arguments.md).

- Checked read-only slice aliases: implemented at `1ed056f`.
  `let ref u8[] other = ref part;` reborrows the complete retained range through
  the same checked length/subslice/close lowering as `ref part[..]`. Each alias
  receives an independent handle sharing the root session; no payload copy,
  owner, opcode or Fuel price is added. Aliases remain immutable and lexical,
  using one static site, live handle and lexical entry. Version JSON adds
  `array_slice_alias: true`. Development and release each passed 15 native
  groups and 500 tool-free CLI invocations. Slice
  parameters/results, mutable/non-u8 slices, temporary roots and general slice
  expressions remain unavailable. See [the alias contract](docs/engineering/m2-array-slice-alias.md).

- Checked read-only subslice bindings: implemented at `f1216c3` on VM
  foundation `5b37d6b`. `let ref u8[] child = ref parent[start..end];` supports
  parent-relative computed/open/empty/nested ranges. Private opcode 59 validates
  the live parent and shared root before publishing one independent handle,
  without copying payload or adding an owner. Parent close preserves children;
  the last handle restores writes. It prepays 65537 Fuel; omitted ends also use
  the existing 4097-Fuel checked length getter. Version JSON adds
  `array_slice_sub: true`. Development and release each passed 19 native groups
  and 670 tool-free CLI invocations. Slice parameters/results, mutable slices
  and temporary roots remain unavailable.
  See [the subslice contract](docs/engineering/m2-array-slice-sub.md).

- Checked read-only slice indexing: implemented at `b7eda85` on VM foundation
  `74ce29c`. `part[index]` evaluates an ordinary usize index once and returns a
  fresh u8 snapshot. Private opcode 58 validates the active origin, ticket,
  session, range, backing and selected-length bound before publication. Reads
  preserve lexical loans and prepay 4131 Fuel for u8; existing prices stay
  unchanged. Version JSON adds `array_slice_index: true`. Development and
  release each passed 27 native groups and 546 tool-free CLI invocations.
  Slice parameters/results, mutable slices and temporary
  roots remain unavailable. See [the indexing contract](docs/engineering/m2-array-slice-index.md).

- Checked slice length: implemented at `f56e4aa`.
  `part.len` returns a fresh usize byte count through private opcode 57, after
  active origin/ticket/session/range/backing validation, including empty ranges.
  The getter prepays 4097 Fuel, does not scan/copy payload or reexecute bounds,
  and preserves root loans. Existing cleanup and ordinary array length prices
  are unchanged. Version JSON adds `array_slice_length: true`. Development and
  release each passed 21 native groups and 360 tool-free CLI invocations.
  Slice parameters/results and temporary
  roots remain unavailable. See [the length contract](docs/engineering/m2-array-slice-length.md).

- Lexical read-only u8 slices: implemented at `718ab34`.
  `let ref u8[] part = ref bytes[start + 1..bytes.len];` supports named u8
  locals/parameters/results and `text::valid_utf8(part)`. Ordinary usize bounds
  evaluate before publication. Reverse-order cleanup closes loans on block,
  value-arm and return/question/break/continue exits, including aggregate returns.
  Borrowed-root writes/fills/assignments are source type errors; reads/copies
  remain allowed. No payload copy, extra owner, opcode or Fuel schedule is added.
  Version JSON adds `array_utf8_slices: true`. Development and release each
  passed 29 native groups and 762 tool-free CLI invocations. Slice
  parameters/results and borrowing temporaries remain
  unavailable. Sixteen static sites and 64 lexical entries remain bounded.
  See [the source slice contract](docs/engineering/m2-array-utf8-slices.md).

- Private metered slice VM: implemented at `272f359`.
  Opcodes 54/55/56 open, scan and close function-local slice sites. Independent
  verification tracks exact live sets through branches/backedges and blocks
  borrowed-root mutation, release and transfer. Invocation cleanup drains all
  remaining sessions after success or VM error, preserving the original outcome
  when cleanup succeeds. Open prepays cleanup; no source capability is added.
  Development and release each passed 39 native groups and 14 tool-free CLI
  sentinels. Guest slice syntax and automatic lexical lowering remain pending.
  See [the slice VM contract](docs/engineering/m2-array-slice-vm.md).

- Private shared read-only array slices: implemented at `12071a8`.
  Sixteen independently closable range handles share one explicit session per
  root. Parent cleanup preserves children/peers; the final close unlocks the
  root. Admission failures preserve both tables; whole-pool clear stages only
  metadata. Generations never wrap; no payload copy or extra owner is added.
  Development and release each passed 28 native groups and 14 tool-free CLI
  sentinels. Guest slice syntax, independent IR borrow verification, automatic
  lexical cleanup and metering remain pending; no version capability changes.
  See [the slice registry contract](docs/engineering/m2-array-slices.md).

- Computed UTF-8 endpoints on temporary arrays: implemented at `62ad15f`.
  `text::valid_utf8(make()[start + 1..end()])` and repeated-literal ranges
  reuse ordinary usize expressions. Computed suffixes capture the published
  owner anonymously for existing reverse-order cleanup on return, question
  propagation, continue and break; normal completion scans then immediately drops.
  Simple suffixes retain their code, Fuel and binding requirements. The computed
  path needs one entry in the existing 64-binding table; nested temporaries need
  overlapping capacity. No extra root owner or payload copy is added. Version
  JSON adds `array_utf8_temporary_computed_ranges: true`. Development and
  release each passed 23 native groups and 1,518 CLI invocations.
  General slices and persistent borrows remain unavailable. See
  [the source contract](docs/engineering/m2-array-utf8-temporary-computed-ranges.md).

- Computed UTF-8 range endpoints: implemented at `b2ce341` on named live u8 arrays.
  `text::valid_utf8(a[start + 1..a.len])` reuses ordinary usize expression
  parsing with once-only left-to-right evaluation and existing exit cleanup.
  Calls, scalar fields, indexed reads, widening casts and switches are supported.
  Original literal/name forms retain their code and Fuel; computed forms use
  existing opcode 53 after ordinary endpoint evaluation, with no new root owner
  or payload copy. Version JSON adds `array_utf8_computed_ranges: true`.
  Development and release each passed 23 native groups and 1,794 CLI
  invocations. Computed temporary bounds were unavailable at this checkpoint;
  the successor above now supports them. Persistent borrows remain unavailable.
  See [the source contract](docs/engineering/m2-array-utf8-computed-ranges.md).

- Dynamic UTF-8 ranges on temporary arrays: implemented at `bb7476a`.
  `text::valid_utf8(make()[lo..hi])` and
  `text::valid_utf8([value; N][lo..hi])` accept
  scalar `usize` local/parameter endpoints, mixed literals and omitted bounds.
  Arguments/fillers finish before mutable bounds load; the scan immediately
  drops its temporary. No extra owner, payload copy or retained lease is added.
  The shared parser retains static opcode 52 and dynamic opcode 53 with existing
  Fuel prices. Version JSON adds `array_utf8_temporary_dynamic_ranges: true`.
  Development and release each passed 23 native groups and 1,646 CLI
  invocations. Endpoint expressions were unavailable at this checkpoint;
  the successor above accepts them on named arrays. Computed temporary bounds
  and persistent borrows remain unavailable. See [the source contract](docs/engineering/m2-array-utf8-temporary-dynamic-ranges.md).

- Named-array dynamic UTF-8 ranges: implemented at `9bb31ed`.
  `text::valid_utf8(a[lo..hi])` accepts existing scalar `usize` locals and
  parameters, mixed literal bounds and omitted endpoints on named live u8 arrays.
  Mutable names load their current value; immutable names reuse their register.
  Opcode 53 prepays `65 + 4*N` for the full root, with runtime bounds errors
  and no owner, payload copy or retained lease. Static forms keep opcode 52.
  Version JSON adds `array_utf8_dynamic_ranges: true`. Dynamic temporaries
  were unavailable at this checkpoint; the successor above now supports them.
  Endpoint expressions and persistent borrows remain unavailable.
  Development and release each passed 24 native groups and 1,114 CLI
  invocations. See
  [the source contract](docs/engineering/m2-array-utf8-dynamic-ranges.md).

- Register-bounded UTF-8 ranges: private VM foundation implemented at `4a076e5`
  and verified in development/release, each with 30 native groups and 18 CLI
  invocations. Opcode 53 takes `a` as the array catalog ID,
  `b` as the start `usize` register and byte 4 as the end `usize` register,
  producing a fresh bool. It prepays the full root length `65 + 4*N` before
  reading endpoint cells and reuses the checked view scan with no owner, payload
  copy or retained lease. Guest syntax was unavailable at that checkpoint;
  the named-array source successor above now exposes scalar usize bounds. See
  [the dynamic-range foundation](docs/engineering/m2-array-dynamic-utf8.md).

- Open-ended UTF-8 ranges: implemented at `c7830fc` and verified in
  development/release, each with 12 native groups and 1102 CLI cases.
  `text::valid_utf8(a[..])`, `a[..END]` and `a[START..]` accept omitted bounds
  for named `u8` arrays, direct call results and repeated-byte literals; the
  missing bound becomes 0 or the catalog length at compile time, reusing opcode
  52 with `65 + 4*K` Fuel and adding no register, owner or payload copy. Version
  JSON adds `array_utf8_open_ranges: true`. General slices, dynamic bounds and
  persistent borrows remain deferred. See
  [the open-range contract](docs/engineering/m2-array-utf8-open-ranges.md).

- UTF-8 ranges on temporary arrays: implemented at `d70da59` and verified in
  development/release, each with 16 native groups and 832 CLI cases.
  `text::valid_utf8(make()[S..E])` and `text::valid_utf8([value; N][S..E])`
  scan a literal range of a temporary and drop it immediately after the existing
  opcode 52, with no new opcode, Fuel price or second owner. Empty ranges still
  evaluate their filler and arguments once. Version JSON adds
  `array_utf8_temporary_ranges: true`. Dynamic endpoints, repeated slicing and persistent
  borrows remain deferred. See [the temporary-range contract](docs/engineering/m2-array-utf8-temporary-ranges.md).

- Named-array UTF-8 ranges: implemented at `92feb5e` and verified in
  development/release, each with 15 native groups and 582 CLI cases.
  `text::valid_utf8(a[START..END])` accepts a named live `u8` array (local,
  parameter or named array result) with explicit literal endpoints in 0..4096 and
  `start <= end <= length`. It reuses opcode 52 with prepaid `65 + 4*K` Fuel and
  adds no owner, payload copy or retained borrow. Version JSON adds
  `array_utf8_ranges: true`. Dynamic and persistent-borrow ranges remain
  deferred. See [the range-source contract](docs/engineering/m2-array-utf8-ranges.md).

- Private array range UTF-8 instruction: implemented at `65af78d` and verified
  in development/release, each with 41 native groups and 14 CLI cases. Opcode 52
  checks a literal half-open
  u8 range without a payload copy, new owner or retained lease. It prepays
  `65 + 4*K` Fuel for K selected bytes and preserves the source owner.
  Independent verification checks function ownership, liveness, destination
  and range bounds. Guest range syntax now comes from the range-source successor
  above; persistent borrows remain pending.
  See [the range VM contract](docs/engineering/m2-array-range-utf8.md).

- Explicit array read sessions: implemented at `f85bd4d` and verified in
  development/release, each with 34 native groups and 14 CLI cases. One session per root allows
  multiple range reads while blocking write/fill/destination assignment, result
  transfer, release and clear. Value copies stay allowed and start unleased.
  Old tickets cannot end a new session. Guest origins, automatic scope cleanup
  and metering remain pending.
  See [the session contract](docs/engineering/m2-array-read-leases.md) for verification and limits.

- Private checked array views: implemented at `0c22fb8` and verified in development/
  release, each with 16 native groups and 14 CLI cases. Range descriptors support
  scalar reads, subviews and selected u8 UTF-8 checks without payload copies or
  new owner slots. Every use revalidates current metadata and backing bounds.
  Descriptors do not pin roots or enforce borrow conflicts; guest integration,
  metering and origin table/backing association remain separate obligations.
  See [the range contract](docs/engineering/m2-array-views.md) for verification and limits.

- Direct UTF-8 repeated-byte literals: implemented at `3d569fa` and verified in
  development/release, each with 13 native groups and 380 CLI cases.
  `text::valid_utf8([value; N])` evaluates
  its u8 filler once before publishing one temporary array, then scans and drops
  it immediately. Pending filler exits create no owner; nested temporaries reuse
  capacity. Version JSON adds `array_utf8_literals: true`.
  See [the literal contract](docs/engineering/m2-array-utf8-literals.md) for verification and limits.

- Direct UTF-8 array-result calls: implemented and verified in development/release,
  each with 13 native groups and 356 CLI cases. `text::valid_utf8(make(...))` reuses ordinary
  CALL/ARET, scans once and immediately drops its anonymous result. Argument
  exits retain existing cleanup; no result payload copy is added. Version JSON
  adds `array_utf8_call_results: true`.
  See [the call-result contract](docs/engineering/m2-array-utf8-calls.md) for verification and limits.

- Source u8-array UTF-8 predicate: implemented and verified in development/release,
  each with 18 native groups and 256 CLI cases. `text::valid_utf8(bytes)` lowers to opcode 51
  without an array copy or extra owner. Named locals, parameters and array-result
  bindings are supported. Direct temporary calls were unavailable at that checkpoint;
  the successor above now accepts them. Buffer/text APIs remain unavailable. Version JSON adds `array_utf8_predicate: true`.
  See [the source contract](docs/engineering/m2-array-utf8-source.md) for verification and limits.

- Private u8-array UTF-8 opcode: implemented and verified in development/release,
  each with 25 native groups (6 new, 19 regressions) and 8 CLI sentinels.
  Opcode 51 independently verifies a live function-owned u8 array and bool
  result, prepays 33+4*length Fuel and preserves payload/ownership. Guest
  syntax and version capabilities were unchanged at that checkpoint; the source
  successor above now exposes the named-array predicate.
  See [the UTF-8 VM contract](docs/engineering/m2-array-utf8.md).

- Host shutdown descriptor sweep: implemented and verified in development/release,
  each with 99 native scenarios; all 198 processes exit with zero tracked live
  allocations. Existing owners are enumerated in descending slot order; failed
  preflight advances the pass, pending accounting pins its offer, and explicit
  retry revisits survivors. Native resources remain host-owned.
  See [the sweep contract](docs/engineering/m2-buffer-host-sweep.md).

- Explicit multi-root host shutdown visitation: implemented and verified in
  development/release, each with 95 native scenarios; all 190 processes exit
  with zero tracked live allocations. Independently writable roots close during
  partial lease cleanup; one shared pending close Plan blocks other closes
  until settled. Completion requires no live owners or pending accounting.
  See [the visitation contract](docs/engineering/m2-buffer-host-batch.md).

- Explicit single-root host shutdown: implemented and verified in development/
  release, each with 91 lifecycle/allocator scenarios; all 182 processes exit
  with zero tracked live allocations. One ownership-taking call drains sessions,
  destroys the selected native root and refunds its charge. Preflight errors
  return ownership; failed finish retains the Plan for accounting-only retry.
  Provider regressions also passed 16 processes. Full Instance wiring is pending.
  See [the host close contract](docs/engineering/m2-buffer-host-close.md).

- Buffer Provider inconsistency injection: verified in development and release,
  each with four injected faults and four no-fault controls; all 16 processes
  exit with zero tracked live allocations. Capacity/copy/append/resize failures
  preserve the old root/token and registry charge, clean unpublished storage,
  restore reservations, and allow explicit retry. Product Fairy sources unchanged.
  See [the provider probe](docs/engineering/m2-buffer-provider.md).

- Private UTF-8 registry storage admission: implemented and verified in development/
  release, each with 87 native scenarios (4 new, 83 regressions); all 174 processes
  exit with zero tracked live allocations. Each active Pool reserves 2,112 logical
  bytes against Instance/Engine limits before use. Failed shutdown keeps its charge;
  completed shutdown refunds once and preserves peaks. No new heap allocation.
  See [the admission contract](docs/engineering/m2-buffer-utf8-admission.md).

- Private UTF-8 registry shutdown: implemented and verified in development/release,
  each with 83 native scenarios (4 new, 79 regressions); all 166 processes exit
  with zero tracked live allocations. One-way Open/Closing/Closed state blocks
  admission and scan progress once shutdown starts; failures remain retryable.
  Explicit host hook only; automatic Instance teardown/VM wiring is pending.
  See [the shutdown contract](docs/engineering/m2-buffer-utf8-shutdown.md).

- Private host UTF-8 session registry: implemented and verified in development/
  release, each with 79 native scenarios (4 new, 75 regressions); all 158 processes
  exit with zero tracked live allocations. Sixteen fixed slots retain sessions,
  generation tickets reject stale operations, and batch cleanup retains failures
  for retry. No extra heap allocation; the explicit shutdown successor is above.
  Automatic Instance teardown and VM integration remain pending.
  See [the registry contract](docs/engineering/m2-buffer-utf8-pool.md).
- Private leased UTF-8 sessions: implemented and verified in development/release,
  each with 75 native scenarios (4 new, 71 regressions); all 150 processes exit
  with zero tracked live allocations. Sessions acquire a read lease, retain it
  on Fuel shortage and release it on completion, scan error, cancellation or
  explicit abandonment. Cleanup failures retain ownership; VM/guest wiring is pending.
  See [the session contract](docs/engineering/m2-buffer-utf8-session.md).
- Private Buffer read leases: implemented and verified in development and release,
  each with 71 instrumented native scenarios (4 new, 67 regressions); all 142
  processes exit with zero tracked live allocations. A leased owner permits reads
  and rejects descriptor-aware writes, resizing, replacement, close and release.
  Acquisition/release are explicit; guest borrow enforcement remains unfinished.
  See [the read-lease contract](docs/engineering/m2-buffer-read-lease.md).
- Private cooperative UTF-8 scan cancellation: implemented and verified in
  development and release, each with 67 native scenarios (4 new, 63 regressions);
  all 134 processes exit with zero tracked live allocations. A caller-supplied
  cancellation snapshot retires scan progress before Fuel or byte access, without
  changing Buffer storage or reservation accounting. VM/scheduler wiring is pending.
  See [the cancellation contract](docs/engineering/m2-buffer-utf8-cancel.md).
- Private prepaid Buffer UTF-8 scanning: implemented and verified in development
  and release, each with 63 native scenarios (4 new, 59 regressions); all 126
  processes exit with zero tracked live allocations. Begin costs 128 Fuel; each
  step prepays `128 + 4*min(request,256)` before validation. Short budgets preserve
  progress and Fuel; admitted errors keep their charge. VM/guest wiring is pending.
  See [the metered contract](docs/engineering/m2-buffer-utf8-meter.md).
- Private resumable Buffer UTF-8 scanning: implemented and verified in development
  and release, each with 59 native scenarios (4 new, 55 regressions); all 118
  processes exit with zero tracked live allocations. Each call processes at most
  256 new bytes, retaining at most three suffix bytes across calls. No allocation;
  stable content remains a caller obligation. Its prepaid successor is above;
  VM and guest integration remain pending.
  See [the scan contract](docs/engineering/m2-buffer-utf8-scan.md).
- Private Buffer UTF-8 validation: implemented and verified in development and
  release, each with 55 native scenarios (4 new, 51 regressions); all 110 processes
  exit with zero tracked live allocations. Token/table/backing checks precede an
  allocation-free SDK scan of initialized bytes. Results are not cached; the
  resumable successor is described above. Fuel and guest integration are pending.
  See [the UTF-8 contract](docs/engineering/m2-buffer-utf8.md).
- Private Buffer writes before replacement publication: implemented and verified
  in development and release, each with 51 native scenarios (4 new, 47 regressions);
  all 102 processes exit with zero tracked live allocations. Writes validate full
  transaction snapshots, native metadata, current quotas and initialized bounds.
  The old root, Plan, table and ledger remain unchanged; writes add no allocation.
  See [the prepared-write contract](docs/engineering/m2-buffer-prepared-write.md).
- Private Buffer writes within initialized length: implemented and verified in
  development and release, each with 47 native scenarios (4 new, 43 regressions);
  all 94 processes exit with zero tracked live allocations. Complete preflight
  includes ledger and current-quota checks even for empty input; this guarded
  path rejects pending growth with State. No allocation, resize, token/generation
  or accounting change. The Windows receipt is archived.
  See [the write contract](docs/engineering/m2-buffer-write.md).
- Private Buffer bulk copy-out: implemented and verified in development and
  release, each with 43 native scenarios (4 new, 39 regressions); all 86 processes
  exit with zero tracked live allocations. Copies initialized binary bytes into
  distinct caller-owned native output after token, full-table, exact backing
  metadata and overflow-safe range checks. No allocation, token/generation,
  metadata or ledger change. The Windows receipt is archived.
  See [the copy-out contract](docs/engineering/m2-buffer-copy-out.md).
- Empty Buffer registration: implemented and verified in development and release,
  each with 39 native scenarios (4 new, 35 regressions); all 78 processes exit
  with zero tracked live allocations. Each registration
  admits a 64-byte logical owner without payload allocation. Multiple empty roots
  and registration after final close share caller-managed accounting.
  See [the create contract](docs/engineering/m2-buffer-create.md).
- Buffer grow-and-resize preparation: implemented and verified in development and
  release, each with 35 native scenarios (7 new, 28 regressions); all 70 processes
  exit with zero tracked live allocations. Growth-only
  preparation preserves the old root and zeroes the unpublished replacement's
  new bytes. Publication and metadata commit remain explicit caller steps.
  See [the grow-and-resize contract](docs/engineering/m2-buffer-grow-resize.md).
- Buffer resize within retained capacity: implemented and verified in development
  and release, each with 28 native scenarios (4 new, 24 regressions); all 56
  processes exit with zero tracked live allocations.
  Shrinking preserves the prefix; growing zeroes newly exposed bytes. Capacity
  and accounting stay unchanged; equal length retains the token without SDK work.
  See [the resize contract](docs/engineering/m2-buffer-resize.md).
- Buffer truncate and clear: implemented and verified in development and release,
  each with 24 native scenarios (4 new, 20 regressions); all 48 processes exit
  with zero tracked live allocations. Shortening advances generation once;
  equal length retains the token. Capacity and accounting stay unchanged.
  See [the truncate contract](docs/engineering/m2-buffer-truncate.md).
- Status: accepted evidence policy; M0 verified; bool/branch, loop, tagged, `?`, switch-expression, i64, and unsigned receipts are verified historical evidence; explicit widening historically verified; integer operators historically verified; switch-arm statements implemented and verified; private entry-array IR/VM and source-array reads, writes, copy initializers, parameters, results, and assignment forms implemented; in-place repeated-literal assignment verified; private entry-owned struct IR/verifier verified historically; private struct VM verified with native 38/38 and CLI 115 in both profiles; declaration-only source structs historically verified in development and release (23 native groups and 2,208 CLI cases per profile); bounded source struct construction and field reads form a verified historical read baseline; entry-only one-level scalar-field writes have historical focused development/release validation; entry-only scalar-record copy initialization and whole-record assignment are verified stepwise in development and release; bounded nested constructors, multi-segment scalar paths, and whole-root copies have results that are historical after child-binding compiler changes; whole-record child binding initializers have historical receipts; subrecord declaration initializer receipts are historical after assignment changes; atomic subrecord assignment is verified in development and release; constructor child subrecord paths verified in development and release; private scalar-value record replacement verified; metered atomic root replacement verified; private frame-local record VM verified in development and release (46 native groups and 2,383 CLI cases per profile); immutable by-value source record parameters are verified in development and release (51 native groups and 2,318 CLI cases per profile); private record-result IR/verifier verified in development and release (39 native groups and 2,317 CLI cases per profile), with its kind 11 VM gate historical and superseded; private record-result VM ownership transfer is verified for its source-gated inputs; bounded source record results are verified in development and release at `bb401a4` (14 native groups and 2,438 CLI cases per profile), with 219 rechecked inputs and a focused 70-case-per-profile checker metadata repair; direct nominal record constructor returns are verified in development and release at `0a7b539`; exact-nominal subrecord return paths are implemented at `d4aa643`; development and release each passed 25 native groups and 579 CLI cases with 205 matching input hashes; record calls in constructor child fields are implemented at `c4cd6ab`, verified in development and release
- Root constructor assignment: verified in development and release; child constructor assignment is verified in development and release.
- Child record call-result assignment: implemented at `63be9e5` and verified in
  development and release, with 26 native groups and 575 CLI cases per profile.
- Constructor child record calls: implemented at `c4cd6ab` and verified in
  development and release, each with 23 native groups and 529 CLI cases across
  separate core/regression phases and 211 verified input identities. See the
  [Windows receipt](docs/evidence/m2-struct-child-calls-windows-20261028.json).
- Private function-owned record IR/verifier and frame-local record VM execution
  are verified in development and release.
- Current implementation: M0 primitives and experimental M1 scalar source CLI/VM with i32/i64/u8/u32/usize/bool values, explicit widening, branches, loops, shallow Option/Result, switch statements and expressions, and scalar `?` propagation; private function-owned array IR/native dispatch with separate recursive frame tokens, let/var scalar arrays in lexical scopes of ordinary functions, indexed reads/writes, copy initializers, length access, lexical cleanup including `?` failure, by-value parameters, source results, and bare-name, call-result, and repeated-literal assignment are implemented; private entry-owned struct IR/verifier and metered VM dispatch exist; source struct declarations attach immutable layouts; bounded entry construction, record bindings, one-level scalar field reads/writes, bare-name record copy initialization, and whole-record assignment lower to `SINIT`, `SREAD`, `SWRITE`, `SCOPY`, `SASSIGN`, and atomic `SSUBASSIGN`; helper-local records are implemented; for-header record writes/copies remain rejected; bounded nested constructors, multi-segment scalar paths, and whole-root copies are implemented, and child fields also accept whole visible bindings of the exact nominal type; the nested result is historical after that compiler change, subrecord declaration extraction is also implemented; immutable nominal by-value record parameters with bare binding arguments are verified in development and release, while bounded bare-name record returns and exact-nominal `let`/`var` call initializers are now implemented through the existing record-result IR and VM at `bb401a4`; direct nominal record constructor returns are verified in development and release at `0a7b539`; exact-nominal subrecord return paths are implemented at `d4aa643`; development and release each passed 25 native groups and 579 CLI cases with 205 matching input hashes; exact-nominal record calls in constructor child fields are implemented at `c4cd6ab`, verified in development and release; record borrows remain unavailable; private record-result VM transfer is verified for its original source-gated inputs
- Nominal record-result signature metadata is implemented and verified for its
  original baseline (22 native groups and 2,317 CLI cases per profile). A nominal
  result stores ID + 1 in `return_records`. Its former blanket pre-IR rejection is
  historical and superseded by [bounded source record results](docs/engineering/m2-struct-result-source.md).
  See [the signature contract](docs/engineering/m2-struct-result-signatures.md).
- Private record-result IR/verifier metadata is implemented at `dc1574b` and verified in development and release.
  `record_results` stores a callee-owned shape site + 1, `SRET` requires one live
  exact-nominal record, and a record-result CALL writes to `144 + site`. Its kind 11
  runtime gate is historical and superseded by [record-result VM transfer](docs/engineering/m2-struct-result-vm.md).
  Its blanket source gate is historical and superseded by
  [bounded source record results](docs/engineering/m2-struct-result-source.md).
  See [the IR contract](docs/engineering/m2-struct-results-ir.md).
- Bounded source record results are verified in development and release at
  `bb401a4` with tooling `78a1fb4`. A bare visible
  exact-nominal `return name;` and an exact-nominal `let`/`var` call initializer
  reach `SRET` (50). Result anchors are reserved before bodies by reusing a
  matching formal or adding a dead function-owned site. Development and release
  each passed 14 native groups and 2,438 CLI cases. See [the source
  contract](docs/engineering/m2-struct-result-source.md) and [Windows
  receipt](docs/evidence/m2-struct-result-source-windows-20261028.json).
- Direct nominal record constructor returns are implemented at `0a7b539` and verified in development and release. A record-result `return` followed by an
  exact nominal type and `{` consumes that constructor prefix and evaluates all
  fields in declaration order. The anonymous immutable result site and `SINIT`
  are created only after field evaluation finishes, so nested returns and loop
  transfers leave no pending owner or name. The shared reverse mixed finisher
  then emits `SRET`. Transfer adds no payload extent, while the constructor still
  needs the result extent and a reconstructed parameter keeps its old formal copy
  live until cleanup. No opcode, VM charge, profile, or version field changes.
  See [the constructor contract](docs/engineering/m2-struct-return-constructors.md).
  The [Windows receipt](docs/evidence/m2-struct-return-constructors-windows-20261028.json)
  records 26 passed native groups per profile (6 new and 20 regressions) and 532
  passed CLI cases (144 new and 388 regressions) in separate phase invocations.

## Validation source of truth

This file defines evidence expectations for Brownie C. `tools/verify-m0.ps1` verifies
the native M0 primitives. `tools/verify-m1.ps1` builds and verifies the experimental
scalar `browniec` CLI, native compiler/verifier/VM, and black-box source cases.

Do not report a proposed command as executed. Do not treat a design package, static
link check, Python model, or source fixture as proof of the Brownie VM.

Run the [Windows file publication probe](tools/verify-cli-output-publication.py)
with Python and MSVC to exercise the production output shim in development and
optimized hosts. It forces a short write, a write failure after a real partial
write, and a failure status after actually closing the writing handle. Each
case asserts that the destination and temporary sibling are absent and the
publisher's handles are closed. A fresh call verifies exact binary output to the
same path. The public CLI contract check separately covers concurrent writers,
preservation of existing files, and exit 7 for file publication failures.

## Binary order ledger regression

Use an already built Brownie C CLI. On Linux, pass `./build/browniec` and
use `python3`.

```powershell
python -B tools/check-cli-examples.py --exe ./build/browniec.exe examples/packet-ledger.brc
python -B tools/check-cli-examples.py --exe ./build/browniec.exe --packet-ledger-corpus fixed examples/packet-ledger.brc
python -B tools/check-cli-examples.py --exe ./build/browniec.exe --packet-ledger-corpus full examples/packet-ledger.brc
```

The fixed set covers 24 cases, including empty input, the maximum valid order,
and all five error values. The default quick run adds four cases per mutation
family, for 32 generated cases. The opt-in full run adds 128 per family, for
1,024 distinct generated packets. Both generated sets use seed `20261205` and
the same eight mutation families.

The runner checks `--entry-input` once and exercises `--input` and `--stdin`
for every packet. An independent Python decoder supplies expected values. Each
successful process must emit one `browniec.result/v2` completed result with
the expected signed integer and an empty diagnostic stream. Each process has
an eight-second timeout. Inputs are generated in memory and temporary files.
Four additional fixed standard-input runs flush separate writes across the
header, record and checksum boundaries. They cover a complete order and early
EOF in the header, in a record, and before the checksum. Their count is the
same for every corpus selection.

Locked builds from runtime revision `3365b832` used Fairy C preview.6.
Windows AMD64 with MSVC 14.52.37025 and Ubuntu 26.04.1 WSL2 with GCC 15.2
and glibc 2.43 each passed 2,096 full-run results per profile. Every run
agreed with the reference decoder. The 1,024 generated inputs included 995
expected error values and 29 valid packets with recomputed checksums.

## Evidence levels

| Level | What it can establish |
| --- | --- |
| Document check | Links, required sections, terminology, and status consistency |
| Independent model | Small expected examples for layout, quota, ordering, or codec rules |
| Native unit probe | A shim or VM primitive behaves under recorded inputs |
| Source end-to-end | .brc source compiles, verifies, runs, and publishes as specified |
| OS integration | Actual Windows isolation, cancellation, IPC, and cleanup behavior |
| Performance measurement | A named workload meets or misses a measured budget |

Higher-level behavior requires its own evidence. A passing lower level is useful
context, never automatic acceptance of the next level.

## Current documentation checks

No link checker or Markdown linter is configured. A reviewer may run
git diff --check for whitespace and patch integrity. Markdown links and status
language should be checked without claiming a product test.

Historical design-package note: the external package reported 746 passing design
checks on Windows with Python 3.14.6. C/C++ header syntax and layout checks were
skipped because cc and c++
were unavailable. That result is design-package evidence only.

The package contains 29 .brc examples and 32 acceptance cases recorded as not
executed. None proves parser, compiler, verifier, VM, allocator, ABI, or sandbox behavior.

## v0.30.0 scalar CLI route inspection

With Fairy C v0.29.0 and SDK stage0.88, root and M0 locked checks passed
on Windows AMD64 and Ubuntu 26.04.1 WSL2 AMD64. MSVC 14.52.37025 and Clang
21.1.8 built the development and optimized CLIs on their respective hosts.
The optimized WSL build passed after retrying a native partition deadline
with the isolated object cache.

The optimized builds passed `tools/check-cli-contract.py` with the Windows
adapter fixture and `tools/verify-linux-cli.py --configured-isolation` on WSL.
Both development builds passed the focused capability, route preflight, and
local and isolated i64 checks. Each platform and profile also matched 106
legacy scalar invocations against the compiler-pinned v0.29.0 baseline, with
identical exit code, stdout, and stderr. The previously observed Windows
development stack overflow on the configured host-project check remains
reproducible on the same fixture. The optimized check passes.

The optimized C SDK checks ran against newly built Windows and Linux libraries.
The release verifier's compatibility checks compared 19 existing CLI calls
and the capability and version reports against each local v0.28.0 and v0.29.0
release candidate. The same checks compared all four old and new host/library
pairings per baseline and OS. Each host returned 77. Public headers matched
byte for byte, and all 45 Windows and 34 Linux ABI 2 exports were preserved.
The installed i64 entry and staged scalar project tables also passed on both
platforms. Private Engine review changed the transport digest and reproduced
all 64 typed bindings and 81 reviewed layouts.

| Optimized artifact | SHA-256 |
| --- | --- |
| Windows AMD64 CLI | `63b27404cc16eab78bd56ace30103ddbef986d563fb5e56c16a4e51a4586cc00` |
| Linux AMD64 CLI | `127708595a161dfa231f99a8356c0e95675eb8c9c586c86ed8335c9633008628` |
| Windows AMD64 C SDK DLL | `86ba663810689a1c00b35cbea6f9958a1dc1547a2dc35c3bacba9d3bd81bb678` |
| Linux AMD64 C SDK shared library | `671be0d73b7c23147b665d58d34c392dc30a0931b541306a88b22759d397ae30` |

## v0.31.0 scalar project work baseline

The [full-call scalar work verifier](docs/embedding/staged-compile.md#full-call-scalar-work-baseline)
passed on Windows AMD64 with MSVC 14.52.37025 in development and optimized
profiles and on Ubuntu 26.04.1 WSL2 AMD64 with GCC 15.2 development and
Clang 21.1.8 optimized. Each configuration exercised 81 cancellation
boundaries across scalar project revisions 1–4 and matched the recorded
per-call work peaks. The maximum v3 and v4 fixtures each took 2,656
steps to publish. Simulated publication allocation failure and snapshot
quota rejection both left the previous Program live.

With the same Fairy C v0.31.0 and SDK stage0.89 pin, root and M0 locked
checks and the two native CLI profiles passed on both hosts.
`inspect --release --json` reported Brownie C `0.31.0` with the v0.30.0
schema and capabilities. The optimized Windows `tools/check-cli-contract.py`
run with the adapter fixture passed on retry after a worker deadline.
The WSL optimized `experimental build-workspace` passed on retry with
the existing read-only Clang object cache after the uncached build hit
the Fairy C driver's 60-second partition deadline. Its
`tools/verify-linux-cli.py --configured-isolation` checks passed. Both
optimized CLIs matched 106 v0.30.0 scalar calls exactly, including exit
status and both output streams. The development CLIs passed the focused
capability, route and host-reply checks.

The Windows optimized DLL and WSL development shared library passed
the C SDK builders' native verification. The release verifier compared
19 legacy CLI calls and all four v0.30.0/current C host/library pairings
on each OS. The guest returned 77 in every ABI pairing. All installed public
headers and the 45 Windows and 34 Linux exports matched the baseline.
The Engine transport review covered 64 bindings and 81 layouts. The
version changed the private snapshot vector's generated type name
while the reviewed layout and parameter types stayed equivalent.

| Artifact | SHA-256 |
| --- | --- |
| Windows AMD64 optimized CLI | `38d3a905556d67edfe587d82f23431d1dcb5eafe52184adb9e9b94ca2f234022` |
| Linux AMD64 optimized CLI | `5466f2ab5a798ceff1d74b05e89be03eb898a8521de62aca42a7d60dfd431007` |
| Windows AMD64 optimized C SDK DLL | `0d482ef6507c162a13eda41ff952125cba7140043cdabb66d1c03dd7e9a835a8` |
| Linux AMD64 development C SDK shared library | `dde1e64ea57fb5a933e8b8a6048b6af1476d2fdd92e635001c9b6a713c67c4c3` |

## v0.32.0 named i64 project CLI

The rooted project path and scalar result format passed native checks for
four 4,096-byte modules and eight guest call frames. The checks covered the
signed i64 endpoints, integers past JSON's exact numeric range, exhausted
Fuel, cycle and private-entry rejection, manifest/declaration mismatch,
a 4,097-byte member, five sources, denied requirements and isolation flags,
and an overflow with a member-local source position. Route preflight used
a missing manifest to check argument handling without source acquisition.

Root and M0 `fairyc check --locked` passed on Windows AMD64 and Ubuntu
26.04.1 WSL2 AMD64 with glibc 2.43. The compiler and SDK pins remain Fairy C
v0.31.0 and SDK stage0.89. Both CLI profiles built on each host. Windows
`tools/check-cli-contract.py` with the adapter fixture passed on the
optimized executable after a retry for a transient project input I/O
failure. The Windows development executable passed `--scalar-i64-only`.
Its full suite hit a stack overflow in the existing configured host
project check. The same command also returned `0xC00000FD` on the v0.31.0
development binary and passed on the v0.32.0 release binary.
`tools/verify-linux-cli.py --configured-isolation` passed on both Clang
21.1.8 profiles. Both optimized CLIs matched 106 prior scalar invocations,
with the new help line checked separately.

`tools/build-embed-preview.py --profile optimized` and
`tools/build-linux-c-sdk.py --profile development --cc gcc` passed their
native tests on Windows and WSL respectively. All installed public headers
and named exports matched v0.31.0 (45 Windows and 34 Linux). On each OS,
four old/new C host and library pairings returned 77 and the installed
scalar tables, including project revision 4, passed. The Engine transport
review checked 64 bindings and 81 layouts. The private declarations and
snapshot vector changes are generated identifier updates.

| Artifact | SHA-256 |
| --- | --- |
| Windows AMD64 optimized CLI | `84cd579a8468a3eb9efba103be5e71e96ccbc6573c27a76f47d988a9159a76ca` |
| Linux AMD64 optimized CLI | `a22ea8be35c08a601913708cec86f59146eaf023200dd5ac15de29e7d7272f62` |
| Windows AMD64 optimized C SDK DLL | `82051b11209ad0a942a80ac3ed8a108a83570fd8381cb6b439edd6be4b6814c5` |
| Linux AMD64 development C SDK shared library | `9517384d4e94437a6bb8b784cf4b24cfd775c428627cc99d2cc8aef5fe08ed2b` |

## v0.33.0 isolated i64 batches

`test-i64 --isolated` passed the signed endpoints, exact large decimal
mismatches, first failing row, trap byte location, per-row and total Fuel
limits, malformed and oversized CSV, duplicate options, and cancellation.
Windows worker lifecycle records confirmed the expected worker count and
reap before the next row. The Linux verifier removed a source file after
its first worker started and the 40-row batch still completed. Lowering
the Linux descriptor limit rejected worker launch with exit 4 at row 1.
A separate optimized Linux run also completed 1,000 isolated rows.

Root and M0 locked checks passed with Fairy C v0.31.0 and SDK stage0.89.
Both CLI profiles built on Windows AMD64 and Ubuntu 26.04.1 WSL2 AMD64
with glibc 2.43. Windows `tools/check-cli-contract.py` passed on the
release executable with the adapter fixture. The Windows development
executable passed `--scalar-i64-only` on retry after one single-eval
worker deadline. Linux `tools/verify-linux-cli.py --configured-isolation`
passed on both Clang 21.1.8 profiles. On each OS, 108 previous CLI cases
matched the v0.32.0 exit status and both output streams after accounting
for the new help option. Capability and route checks confirm isolated
batch discovery and preserve the local batch route.

`tools/build-embed-preview.py --profile optimized` and
`tools/build-linux-c-sdk.py --profile development --cc gcc` passed their
native C SDK tests. Public headers and 45 Windows and 34 Linux named
exports matched v0.32.0. All four old/new C host and library pairings
returned 77 on each OS. The installed scalar entry and project tables
also passed, including project revision 4. The private Engine transport
review found the same 64 bindings and 81 layouts, with an updated
generated identifier for the snapshot vector.

| Artifact | SHA-256 |
| --- | --- |
| Windows AMD64 optimized CLI | `f6f52768a0c7092188b347274bb86d1910278c6c821e07817c9eb59fd8d64c44` |
| Linux AMD64 optimized CLI | `14f462c4bf12adee13c50f60a01e96e8ac71b590e0f3b62eba417c6e53ad36a4` |
| Windows AMD64 optimized C SDK DLL | `8aa8692b1efa986ee876c7c1e6c2add80abd864399eb1c84a176ef10f1fae822` |
| Linux AMD64 development C SDK shared library | `6f13f17aa5dae75fb789c8663e164f7efd7a781229b02a4870dcac5896fb58c6` |

## v0.34.0 staged byte-output compilation

The optional output project C table compiles a named byte entry with a
fixed input-prefix emit and an explicit 1–4,096 byte cap. The native SDK
fixture changes the caller's source after `begin`, exercises preparation,
body, verification, image retention and publication, and checks that
only the final step produces a Program. Test runs match the synchronous
fixture's result 77, bytes `41 00` and runtime Fuel. A short input traps at
the original source row and leaves the output empty. A body error matches
the first synchronous diagnostic's code and source byte span. Separate
cases exercise the cap, missing Engine capability, import alias and
session-table separation.

The standalone `--scalar-work-probe` also compares the two retained
verified instruction streams, typed operands, function/call tables and
slice metadata directly. It checks exact control quota recovery with the
original Program live after cancellation and after the failure cases.
Cancellation checkpoints cover the call before preparation, lowering,
verification and image retention. The test fixture is aggregate-free.

Fairy C v0.31.0 and SDK stage0.89 verified the root and M0 locks.
Windows AMD64 MSVC and Ubuntu 26.04.1 WSL2 AMD64 built both CLI profiles with
the default stack. The Windows development CLI passed the focused i64
suite. The Windows optimized CLI passed `tools/check-cli-contract.py`
with the Windows adapter fixture on retry after one transient `input_io`
during the configured compile-denial test. The Linux Clang 21.1.8 CLI
passed `tools/verify-linux-cli.py` with `--configured-isolation` on both
profiles, with glibc 2.43.
The optimized CLIs matched v0.33.0 in 108 scalar commands on each OS
(exit, stdout and stderr), alongside 19 release compatibility cases.

The native C SDK suites passed both profiles with
`tools/build-embed-preview.py --profile all` on Windows MSVC and
`tools/build-linux-c-sdk.py` with GCC 15.2 development and Clang 21.1.8
optimized on Linux. The private probe runs use the same build commands
with the development profile and `--scalar-work-probe`.

The public headers retain all previous declarations and the old library
exports remain available. Windows adds the new query and its private
owner entry, and Linux adds the query and its ELF symbol version. All
four v0.33/v0.34 host and library pairings return 77 on both OSes.
The Windows old-owner-first and new-owner-first processes also resolve
the extension according to the elected DLL while serving the old table.
The installed scalar tests and the private Engine transport review
passed, with the same 64 reviewed bindings and 81 layouts.

| Artifact | SHA-256 |
| --- | --- |
| Windows AMD64 optimized CLI | `d197e45d21260773d2520d61fb087f526adfbd231326b2da921cf809b9d53047` |
| Linux AMD64 optimized CLI | `ec6939629434ce3b5c40937e051b5032a3bd2a4ed6fcd86c918f13a7d0dae34e` |
| Windows AMD64 optimized C SDK DLL | `668bbe77c2659d30a907e9ac0233852e91579fda8c0105d357fdf473ded95c17` |
| Linux AMD64 development C SDK shared library | `616f70fa6252d855b2f86b0c266a315af8b8ff13e4a372fee5ebe98f44cb6324` |
| Linux AMD64 optimized C SDK shared library | `371183325e837746940342f2a1f06d188bd7a4e7049fee7d1d10411741a60ade` |

## v0.35.0 byte-output execution work

The standalone SDK work verifier runs the v0.34 fixed-prefix profile via the
public C API. It uses a two-file rule that emits 4,096 binary bytes and
returns 77. With quanta 1, 64 and 4,096, success consumes exactly 753,819
Fuel. One less unit fails at seal, leaves the 512-unit seal charge unpaid
and exposes no payload. The verifier also denies a 4,095-byte run output
limit, cancels after all output bytes have been staged and before seal,
and repeats cancellation during both cancellation and Fuel-trap cleanup.
First cause, Fuel, terminal event and the existing payload lifetime are
checked. Each instance releases its allocation balance, restores the
control quota and leaves a stale handle after destroy.

The MSVC and GCC development probes on Windows and Ubuntu WSL2 AMD64
observed a peak of five dispatches, 4,096 guest output bytes copied and
4,096 metadata units admitted per API call. Step and cancel requested zero
heap bytes and released at most six allocations per call for this fixture.
Seal used one fresh metadata allowance, moved the existing backing into
the preallocated slot and performed zero recorded bridge copies or clears.
The probes measure explicit copies and runtime counters.

With 64 Programs, bound inputs and output owners, cancelling an early live
instance swapped one pair of owner rows (864 bridge bytes). Destroying the
first instance and reclaiming its previously released Program swapped three
pairs (2,880 bytes). The other sealed output kept its exact pointer and
bytes, and all remaining handles were finalized. These totals measure the
owner swaps and exclude compiler-generated assignments and allocator work.

Fairy C v0.31.0 and SDK stage0.89 verified the root and M0 locks on
Windows and WSL. Both CLI profiles built on Windows AMD64 with MSVC and
Ubuntu 26.04.1 WSL2 AMD64 with Clang 21.1.8 and glibc 2.43. The focused
Windows development suite passed on retry after one worker deadline. The
Windows optimized CLI passed `tools/check-cli-contract.py` with the adapter
fixture. Both Linux profiles passed `tools/verify-linux-cli.py` with
`--configured-isolation`. The pinned optimized Linux build passed after
warming an isolated Clang object cache across attempts that reached the
compiler's 60-second partition limit. The optimized CLIs matched v0.34.0
in 108 scalar commands on each OS (exit, stdout and stderr), plus 19
release compatibility cases on each OS.

Both profiles passed the native C SDK suites. Windows used
`tools/build-embed-preview.py --profile all` with MSVC, and Linux used
`tools/build-linux-c-sdk.py` with GCC 15.2 development and Clang 21.1.8
optimized. The standalone work verifier uses `--profile development
--scalar-work-probe` with the corresponding build commands. Public SDK
headers match v0.34.0 byte for byte. The 47 named Windows DLL exports
and the 36 versioned Linux ELF exports match. Old and current hosts each
returned 77 against both library versions on each OS. The installed scalar
tables ran successfully. The private transport review retained 64 bindings
and 81 layouts.

The separate Windows `tools/verify-runtime-engine.py` harness reproduced
the same failures on v0.34.0 and v0.35.0. Development exits with stack
overflow (`0xc00000fd`), and release traps at the adapter progress
assertion in `tools/runtime-engine/engine_host_tests.fy:1495`. The CLI
adapter contract suite and both public SDK suites passed on v0.35.0.

| Artifact | SHA-256 |
| --- | --- |
| Windows AMD64 optimized CLI | `7c299fbc2a4094aef1737f7d3b20af2b2323864320f9065b10d0f6abfa4a501f` |
| Linux AMD64 optimized CLI | `3dc9292260a2603f224268d473b637c0a6fd8042cc6e2099046bddf2c4d226ab` |
| Windows AMD64 optimized C SDK DLL | `7913cce42acdd912345adfbddf51adc3b95e83b9b251fcc6d30b4b0ef0d2ddfe` |
| Linux AMD64 development C SDK shared library | `ce1c80bab3a097fd88e4c79bc88287e71d10089a43c35cdb2c35a99828ac0eea` |
| Linux AMD64 optimized C SDK shared library | `4a17dc61cdf6184876f4b7803cefe4cea045642d5f31fe750061b711f5353d9f` |

## v0.39.0 release feature discovery

The four AMD64 candidates identify source
`3ad8d310208275667077890d605bdfe44c652f14`. Fairy C v0.31.0 and SDK
stage0.89 verified the root and M0 locks on Windows and WSL2. Windows used
MSVC. Linux used Clang 21.1.8. Both built development and optimized CLIs.

| Archive | SHA-256 |
| --- | --- |
| `browniec-0.39.0-linux-amd64-3ad8d310.zip` | `3d8c7fb7a22d07b14d9227afbe46e6fd43007b505f0eb2a36fbab7f7511fb4d2` |
| `browniec-0.39.0-linux-amd64-sdk.tar.gz` | `d7a547bf5431d71517d941e1923f8a734770ed4b342295bdb1cd4ca901e2b878` |
| `browniec-0.39.0-windows-amd64-3ad8d310.zip` | `392049b70f78ef3f4d962979fbab223f701869372003e2342bc0e74f983473d4` |
| `browniec-0.39.0-windows-amd64-sdk.zip` | `f11dacd4f1763508950363df3b8626fe2d8a19c791a011f7e4a9ee879d63f471` |

The installed optimized CLIs matched 108 v0.38.0 scalar invocations on each
OS in exit code, stdout and stderr. The v1 release query retained its exact
output on both platforms apart from the version. All public headers matched
v0.38.0 byte for byte. The 47 named DLL exports and 36 versioned ELF exports
matched exactly. Each old or new host returned 77 with either SDK library.

On Ubuntu 26.04.1 WSL2, `tools/verify-release-candidate.py` passed with
`--source 3ad8d310` and the publicly downloaded v0.10.0 archives selected by
`--previous` and `--previous-source v0.10.0`. The installed CLI passed the
configured isolation, console, interactive and trusted project suites.
The SDK advertised 12 optional tables. The candidate host confirmed each
with the requested revision and size. It found zero in the old library
before and after restoring its archives. All four host/library pairings
returned 77. GCC built and ran the source worker gate at `-O0` and `-O2`.
The development CLI passed `tools/verify-linux-cli.py --configured-isolation`.

On Windows 11 Pro build 26300, the same gate used the MSVC adapter fixture.
The SDK bundle's CLI matched the standalone package's v2 report. The full
CLI, verifier locations, console, interactive and trusted project checks
passed. The installed SDK's scalar tests and 12 optional table queries
passed. The published v0.10.0 archive comparison returned 77 in all four
host/library pairings. The candidate host found zero optional tables before
and after restoring the v0.10.0 SDK. The development CLI passed release
discovery and the i64 CLI subset.

The independent Debian 13.8 QEMU/KVM guest used kernel
`6.12.121+deb13-cloud-amd64`, glibc 2.41 and ext4 with 4 KiB pages. Running
as UID 65534 with no new privileges, the installed Linux CLI matched its
v2 archive report and passed configured isolation. The SDK's prelinked
example returned 77 for byte output and typed replies. Both worker gate
builds passed. The guest ran without a compiler or a network interface
beyond loopback.

The candidate verification rejected a missing CLI command and a mismatched
SDK table revision in feature metadata. The private Engine transport review
changed only generated identifiers in two declarations and one layout.

## v0.38.0 Linux AMD64 runtime coverage

The tested Linux CLI and SDK archives identify source
`aa83b265b1e1846cedd210af119c0d2f1912b1c7`. The optimized builds used
Clang 21.1.8 on Ubuntu 26.04.1 WSL2, Fairy C v0.31.0 and SDK stage0.89.
The root and M0 locks verified on Windows and Linux.

| Archive | SHA-256 |
| --- | --- |
| `browniec-0.38.0-linux-amd64-aa83b265.zip` | `e4a9867d539bf8e984a734fbca65ca3bb4b9466ee46c8c19d0be059cde59a803` |
| `browniec-0.38.0-linux-amd64-sdk.tar.gz` | `744ab61604adb89357804349209231d6d581488e7bb8407b7f791bf650f9d937` |

The independent Debian 13.8 guest used the
[Debian trixie generic cloud image](https://cloud.debian.org/images/cloud/trixie/)
with SHA-512
`5edd7292735159fc16780bd3a4316e35a3efd1cfd0bf4f8696ebb59142c764d793a4b274bbae704c7cf63b8de8dc8bff03ac8ec2c4f6e1d5e7bd0d13607afb9b`.
The image's kernel and initrd booted directly in QEMU 10.2.1/KVM.
The guest used `6.12.121+deb13-cloud-amd64`, glibc 2.41 and ext4 with
4 KiB pages. Both archive digests matched. The CLI archive smoke test
and `tools/verify-linux-cli.py --configured-isolation` passed as UID
65534 with no new privileges. The VM had no network interface other than
loopback. The packaged SDK's prelinked example returned 77 for both
byte output and typed host replies. Verification rejected an unrelated
executable that returned exit 0.

The first candidate reported `worker_io` in an isolated i64 evaluation
on Debian. A trace of the child showed `getrandom` immediately after
seccomp installation, followed by `SIGSYS`. Initializing the allocator
under the existing worker limits before installing seccomp fixed this
without changing the filter. On Debian, the new native fixture reproduced
the allocation failure with the old worker, and the updated worker
passed. The fixture also checks denied file opens, abnormal exits and
child reaping. GCC 15.2 built the fixture at `-O0` and `-O2`.

The same installed CLI passed the configured-isolation suite on WSL2.
The optimized Windows CLI passed the full CLI contract with the adapter
fixture on retry after one worker deadline. Each optimized CLI matched
108 v0.37.0 invocations exactly, including both output streams and exit
codes. On Windows and WSL2 the release compatibility gate also passed
19 invocations, preserved public headers and the exact export sets
(47 named Windows symbols and 36 versioned Linux symbols), and returned
77 in all four old/current host/library pairings per OS. The installed
i64 entry and scalar project v3 and v4 cases passed.

The version update changed two generated declaration identifiers and
one generated layout identifier in the private Engine transport review.
The 64 bindings, 81 reviewed layouts and all reviewed source digests
retain their previous structure.

## v0.37.0 scalar project proof publication

The instrumented Windows AMD64 MSVC comparison against v0.36.0 ran the
same four-file, 16 KiB fixture through every scalar project API revision.
Bridge totals cover successful steps after `begin`. Control bytes are the
native continuation allocation at entry preparation.

| API revision | Bridge bytes before / after | Control bytes before / after | Metered compile Fuel | Guest Fuel |
| --- | ---: | ---: | ---: | ---: |
| 1 | 23,544 / 23,544 | 23,568 / 23,568 | 206,545 | 29 |
| 2 | 26,944 / 26,944 | 23,576 / 23,576 | 7,874,257 | 29 |
| 3, 4 (each) | 29,632 / 29,368 | 26,368 / 26,104 | 10,823,496 | 41 |

The scalar IR fingerprint matched for each revision, and each guest returned
77. Revisions 3 and 4 still needed 2,656 steps. They passed 23 cancellation
checkpoints each, including exact quota restoration, and passed the injected
allocation failure at publication with the old Program still runnable.
The public host tests covered source locations, types, call graph failures
and traps. The probe counts copy bytes reported by the bridge and samples
Fuel after cursor initialization. It does not measure compiler-generated
copies or elapsed-time changes.

The pinned Fairy C v0.31.0 and SDK stage0.89 verified the root and M0 locks
and built the development and optimized CLI on Windows and Ubuntu 26.04.1
WSL2 AMD64 (Clang 21.1.8, glibc 2.43). The first Linux optimized build hit
the shared 60-second partition deadline. The same compiler completed on
retry with the isolated object cache. Both optimized CLIs matched 108
v0.36.0 commands exactly in exit code, stdout and stderr. Both Linux CLI
profiles passed `tools/verify-linux-cli.py --configured-isolation`. The
Windows optimized CLI passed `tools/check-cli-contract.py` with the
adapter fixture on retry after one `input_io` result during a project
input check. The development CLI passed the `--scalar-i64-only` subset.

The native C SDK tests passed in both Windows MSVC profiles and the Linux
GCC 15.2 development and Clang 21.1.8 optimized profiles.
The C SDK compatibility gate checked the installed headers and full export
inventories (47 Windows exports and 36 versioned Linux exports). All four
previous/current host and library pairings on each OS returned 77. The old
and current hosts were compiled and linked separately. Installed i64 entry
and scalar project v3 and v4 tests passed.

## v0.36.0 isolated project adapter registrations

The Windows MSVC optimized and Ubuntu 26.04.1 WSL2 AMD64 Clang 21.1.8
development and optimized CLIs passed the native multi-adapter cases.
Two executables were called in guest order `0, 1, 0` and returned a
combined 167. Reversed registration order retained the same result and
binary output in both CLI JSON versions. A project admitted all 64
registrations, and the parser rejected a 65th. The test checked duplicate
and unknown IDs, a wrong revision, a relative path, an ungranted import,
an unregistered request, and conflicting host options.

At 4,096 bytes each for the host request and response limits, the common
4 MiB budget admitted 252 reserved calls and rejected 253 before any
adapter launched. A two-call run limit prevented a third launch. A binding
error, expiry, or cancellation during the second adapter call prevented
the remaining call and left the guest output unpublished. The fixtures
checked every adapter PID after completion. Windows used CTRL+BREAK and
Linux used SIGINT.

Both Windows CLI profiles and both Linux CLI profiles built. Fairy C
v0.31.0 with SDK stage0.89 verified the root and M0 locks on both systems.
`tools/check-cli-contract.py --exe EXE --adapter-exe FIXTURE` passed on
Windows optimized, and `tools/verify-linux-cli.py EXE --configured-isolation`
passed on both Linux profiles with glibc 2.43. The Windows development
i64 CLI subset passed. The multi-adapter guest in that development CLI
reported `unavailable` after worker readiness and before the first
adapter call. The same guest and settings reproduced the failure through
configured reply replay in both v0.35.0 and v0.36.0 development builds.
Their optimized replay builds both returned 167.

The optimized CLI comparison against v0.35.0 covered 107 byte-for-byte
commands and the expected repeat-option addition to `--help` on each OS.
The separate release compatibility gate passed 19 CLI commands per OS.
The C SDK suites passed both profiles with
`tools/build-embed-preview.py --profile all` on Windows and
`tools/build-linux-c-sdk.py` with GCC 15.2 development and Clang 21.1.8
optimized on Linux. Each platform's public SDK headers match v0.35.0
byte for byte, along with all 47 named Windows exports and 36 versioned
Linux exports. Old and new hosts each returned 77 on both library
versions on both platforms. The installed scalar API tables passed.

| Artifact | SHA-256 |
| --- | --- |
| Windows AMD64 optimized CLI | `a2624a9b60b4d76e25a6dc7786ad33c99034e01e166111998a74769d99902299` |
| Linux AMD64 optimized CLI | `f0394f92a45bd5767751f3a6a66e785a7eb3038860544aea9ff3e19a78dec319` |
| Windows AMD64 optimized C SDK DLL | `7914bf7fca4d3a35942afcfdf9f79f02cd6e750b52b2114c8ef06804c779673b` |
| Linux AMD64 development C SDK shared library | `4fbb712a5c7e85c91969b93dc2a2a5ae6d92b44797d80617c71775fc1e7d96ae` |
| Linux AMD64 optimized C SDK shared library | `1594f43e6632d393a99adc395e7564c266e05702c4f527b905d13d92f1d17b67` |

## Toolchain provisioning

`python -B tools/verify-toolchain.py` passed 11 Windows native provisioning cases on
Python 3.14.6. The [receipt](docs/evidence/toolchain-portable-windows-20261025.json)
covers executable import and reuse, corrupt input and cache rejection before execution,
compiler/SDK-lock rejection, exact-revision source reproduction, unavailable-source
preservation, Windows/Linux host-selection logic, unsupported-host rejection, and
sanitized child environment without parent mutation. Direct Python setup and the
PowerShell wrapper also passed existing-cache reuse.

Static manifest and `fairy.lock` checks run before cache or receipt initialization;
later fetch, build, SHA-256, or compiler-identity failures preserve an existing valid
compiler and remove owned scratch. The Windows compiler retains SHA-256
`572395f7f1e425d613c5a69f50b30ed177cda37ca2b1638bd0c11cf79fcbcc77`.
The [Linux cross-build](docs/evidence/toolchain-linux-cross-build-20261025.json)
passed a repeat build and owned-source cleanup with Go 1.27.1, `GOOS=linux`,
`GOARCH=amd64`, `CGO_ENABLED=0`, the reviewed revision, and trimpath flags. Its
SHA-256 is `5c9e50e6b6ea45060a1b1511ab4b7c11fb9d6cc3939f65337970a6dfdc417b9b`;
ELF64/x86-64 and Go metadata were checked. No Linux compiler process was executed:
the WSL availability probe did not complete and was cancelled. No usable Linux
runtime was established for this session. Linux
setup, import, Brownie CLI build/runtime, and full harness portability remain
`UNVERIFIED`.

Full VM development/release regression was not repeated because the VM source, SDK,
and Windows compiler hash were unchanged. The previous
[2026-10-24 Windows receipt](docs/evidence/toolchain-windows-20261024.json) remains
historical evidence from the earlier PowerShell setup path. Authenticated HTTPS
acquisition, empty module-cache downloads, clean-machine installation, and automatic
update discovery remain unverified or outside this scope.

## Required milestone evidence

M0 has recorded native primitive evidence for:

- fallible storage and rollback;
- signed little-endian codec including i64 MIN and MAX;
- checked arithmetic including i64 MIN/MAX edge cases;
- generation reuse rejection without pointer dereference;
- runtime status return instead of a Fairy native trap;
- a one-shot real-target allocator failure with no leaked target heap allocation;
- typed owner rejection before payload access, including stale and retired tokens;
- scalar array frame copies and exclusive view updates.

The expanded run passed six native executions: development and release normal
baselines, development and release instrumented normal runs, and development and
release instrumented allocator-failure runs plus leak checks. It also produced the four exact
negative compiler diagnostics:

| Fixture | Diagnostic |
| --- | --- |
| use after move | `E1101` |
| grow with a live shared view | `E2101` |
| escape a local view | `E2102` |
| exclusive alias | `E2101` |

The run used Fairy source `4ce1264273be6051ee560173e94690e1b99c9eaf`, SDK
`0.0.0-stage0.86`, language `fairyc-language/20`, MSVC tools `14.51.36231`, `cl`
`19.51.36248.0`, Windows SDK `10.0.26100.0`, and Go `1.27.1`. The compiler build
identity is SHA-256
`572395f7f1e425d613c5a69f50b30ed177cda37ca2b1638bd0c11cf79fcbcc77`.
Exact transcript and artifact details belong to `build/m0/receipt.json` and
`docs/evidence/m0-windows-20261023.json`.

The [M1 requirements audit](docs/engineering/m1-checkpoint-audit.md) closes the
bounded scalar checkpoint by checking the identities of existing executed evidence.
Full-profile conformance remains incomplete. M2 has private scalar-array layout,
codec, caller-backed storage, owner/copy primitives, and entry-only array IR/VM.
Whole-array reassignment, aggregate guest calls, and borrow integration remain open. M3
through M5 remain not started.
M0's empty runtime-`PATH` execution does not
establish clean-machine packaging or Windows isolation.

M1 has scalar expressions, initialized locals, direct functions, and bool/branch,
loop, and shallow tagged slices implemented and historically verified. The
propagation slice is historically verified for the same one-level scalar wrappers.
The bool/branch slice adds canonical bool
values without integer conversion, typed operator rules, short-circuit `&&` and
`||`, if/else chains, standalone lexical blocks, early returns, forward-only jumps,
and definite initialization across CFG joins. It keeps `var` storage and
short-circuit result slots in the same bounded 128-cell global register file and
charges Fuel for executed `LOAD`, `STORE`, and branch instructions.

The loop slice adds `while`, classic `for`, optional header clauses, conservative
header purity, `break`/`continue`, per-iteration lexical reinitialization, and
metered forward-only branch plus backward-edge control flow. For return-completeness
checking, the compiler conservatively treats every loop as possibly zero-trip,
including a literal-true or omitted condition, so a following function return
remains required. The verifier checks backedge initialization conservatively from
the forward graph; it does not claim a termination proof.

The tagged slice adds one-level `Option<i32|bool>` and
`Result<i32|bool, i32|bool>` values, context-required constructors, exhaustive
`switch` statements with immutable scalar bindings, one i64 cell per wrapper, and
`MAKE`/`CASE`/`MATCH_FAIL` verification. It excludes nested wrappers. Its historical
contract covers switch statements; the later switch-expression increment owns
expression-position arms.

The propagation slice adds postfix `?` to expressions in functions returning
`Option<T>` or `Result<T, E>`. It evaluates the operand once, yields the
some/ok scalar payload on success, and returns the enclosing `.none` or `.err`
on failure. Option success types may differ; Result success types may differ while
the error type must match exactly. Families cannot mix, scalar-returning functions
including `main` reject `?`, and classic `for` headers remain pure scalar.
Postfix binding is tighter than unary and binary operators. Untaken paths skip
propagation, and an evaluated failure skips remaining expression, argument, loop,
and post work. Lowering uses existing CASE, JUMP, MAKE, RETURN, and MATCH_FAIL
instructions: a success costs two Fuel and a failure four, excluding operand and
outer use.

The [tagged receipt](docs/evidence/m1-tagged-windows-20261023.json) is historical
and records 33
native groups and 423 black-box CLI cases for both development and
release, together with toolchain, source, artifact, and harness identities. Coverage
includes constructor context, wrapper copy and call behavior, depth-one rejection,
switch exhaustiveness and arm order, `_` bindings, subject-once evaluation, terminal
joins, exact CASE initialization, wrapper type/variant corruption, internal
`MATCH_FAIL`, tag packing edges, Fuel, and prior scalar/branch/loop regressions.

The [tagged contract](docs/engineering/m1-tagged.md) owns the detailed wrapper and
switch-statement rules. The [propagation contract](docs/engineering/m1-propagation.md)
owns `?` typing, placement, lowering, and Fuel. The [switch-expression contract](docs/engineering/m1-switch-expressions.md)
adds expression-position exhaustive arms, restricted local declarations and
assignments, typed value joins, and direct-return arms. It admits one final
expression without a semicolon or `return EXPR;` in an enclosing function, at least
one yielding arm, and one exact result type across yielding arms. A single typed
join slot is loaded only after a value arm's forward jump; direct-return arms do
not join. The existing verifier proves that slot is initialized before its shared
`LOAD`, and the final variant mismatch targets `MATCH_FAIL`. No VM opcode is added.
Switch-expression arm nesting consumes two expression-depth levels per arm and one
for its subject; 16 nested switches are admitted and 17 are rejected. Classic `for`
headers reject switch expressions. Executed instructions use the existing Fuel
schedule; the compact non-propagating switch example costs 7 Fuel and fails at 6.
The switch expression creates no guest heap allocation and makes no performance claim.

The i64 slice adds scalar tag 9 at the existing local, function, argument, return,
assignment, loop, and switch-join positions. Unsuffixed decimals default to i32;
typed context or an already typed left integer operand admits i64, with no implicit
conversion or suffix. This left-to-right rule admits `n64 + 1` and `n64 == 1` but
rejects context-free `1 == n64`. That increment used negative accumulation and a sentinel to admit i64 MIN and
MAX without signed overflow; the unsigned increment replaces this scanner with
checked full-width unsigned accumulation. Arithmetic and comparisons use existing opcodes and i64 cells;
overflow, zero divisor, and MIN divided or remaindered by -1 become guest outcomes.
Wrappers remain one-level i32/bool payloads, and i64-returning functions reject
`?`. `main` remains a zero-argument i32 function, so `return_i32` and the
`brownie.m1-scalar/1` CLI profile are unchanged.

The unsigned slice adds `u8` tag 10, `u32` tag 11, and 64-bit guest `usize` tag 12
at the same source positions. The types remain distinct, even when a value fits
both `u32` and `usize`. Unsuffixed decimals still default to i32; typed context
admits unsigned literals without lookahead inference or implicit promotion. There
are no suffixes, and unary minus is forbidden for unsigned values, including `-0`.
Same-type arithmetic is
checked to the operand type's full unsigned range. Underflow and overflow produce
the guest `overflow` error, and a zero divisor produces `zero_divisor`. Unsigned
ordering decodes the stored cell as unsigned. Existing i64 constants and register
cells retain reversible packing that stores the upper half as negative bit
patterns, using checked conversions split at 2^63. The unsigned increment added no
opcode or guest heap allocation and kept the existing frame, cap, and Fuel policy.
Wrappers remain i32/bool payloads,
and unsigned-returning functions reject `?`.

The widening slice adds `EXPR as TYPE` with postfix `?`, then unary, then `as`,
then binary precedence. Casts associate left to right. Only seven domain-preserving
pairs are admitted: `u8` to `i32`, `i64`, `u32`, or `usize`; `u32` to `i64` or
`usize`; and `i32` to `i64`. Identity casts, narrowing, signed-to-unsigned,
`usize` to `i64`, bool/integer, and wrapper or aggregate casts are rejected
regardless of the current value. There is no implicit conversion or promotion.
The cast source receives no type from the target or surrounding context, so `1 as
i64` starts from an i32 source and works, while `1 as u8` and `2147483648 as i64`
are rejected.

Opcode 26, `WIDEN`, names a new destination value register whose type metadata
holds the target tag, the source register index in operand A, and zero in operand B
and all reserved bytes. Compiler and verifier
enforce the same seven-pair table. The verifier requires a readable initialized
non-slot source in the same function, a unique destination, and the existing CFG
rules. The VM copies the encoded i64 cell exactly; all seven source domains fit that
cell. Each executed cast costs one Fuel, including every step of a chain. Each cast
uses one instruction and one new value register, without guest heap allocation or
frame growth. Existing caps are unchanged. `let u8 b = 42; return b as i32;` costs
3 Fuel and fails at 2.

Casts are admitted in the existing scalar positions, including constructor payloads
whose final payload is i32/bool. `x? as i64` propagates first. Classic `for` headers
may widen but still reject calls, `?`, and switch expressions. Wrappers remain
i32/bool only, with no automatic payload mapping. The CLI profile and `return_i32`
JSON field are unchanged.

The [unsigned receipt](docs/evidence/m1-unsigned-windows-20261023.json) records
59 native groups and 1,159 CLI cases in both development and release: 760 prior
cases plus 399 unsigned cases. The total includes two codec native groups and
eight unsigned scalar native groups. It remains historical after explicit widening.
The [widening receipt](docs/evidence/m1-widening-windows-20261023.json) records
67 native groups and 1,272 CLI cases in each development and release profile:
1,159 prior cases plus 113 widening cases and eight additional native groups.
Both profiles used identical fixtures; all 54 frozen verification inputs remained
unchanged. The receipt records source commit `8acc675`, artifact hashes, compiler
identity, and the widening example's result of 42.

The [integer-operator contract](docs/engineering/m1-integer-operators.md) adds
fixed-width integer bitwise operations and checked shifts. The
[receipt](docs/evidence/m1-integer-operators-windows-20261023.json) records
75 native groups and 1,898 CLI cases in each development and release profile,
including eight new native groups, 292 bitwise cases, and 334 shift cases. Both
profiles used identical fixtures; all 78 frozen verification inputs are unchanged.
Source commits are `dcb6de2` and `80c7e18`. Coverage includes signed and unsigned
pattern edges, invalid counts, checked left-shift overflow, arithmetic negative
right shifts, exact types, precedence, eager evaluation, first error, IR corruption,
and exact Fuel boundaries. These operations add no guest heap or frame growth.

The widening receipt is historical after integer operators. The
[arm-statement contract](docs/engineering/m1-switch-arm-statements.md) adds blocks,
branches, loops, and lexical transfers within expression arms. Its
[receipt](docs/evidence/m1-switch-arm-statements-windows-20261023.json) records
81 native groups and 1,969 CLI cases in each development and release profile,
including six new native groups and 71 new cases. Both profiles used identical
fixtures; all 81 frozen inputs remained unchanged. Source commits are `ea2b915`
and `aa131b6`. The integer-operator receipt is now historical. Coverage includes typed
value joins, terminal and partial-return paths, nearest-loop ownership, for-post
ordering, while-condition transfers, skipped operands/arguments, propagation,
scope rejection, inherited independent depth budgets, Fuel, and corrupt join stores.

The switch-expression and i64 receipts are historical after the unsigned increment.
The switch-expression receipt records 41 native groups and 580 CLI cases in each
verified profile. The [i64 receipt](docs/evidence/m1-i64-windows-20261023.json)
records 49 native groups and 760 CLI cases in each profile. The propagation receipt
remains historical at 37 native groups and 510 CLI cases. The unsigned receipt
remains historical for its 59/1,159 subset.
The [loop receipt](docs/evidence/m1-loops-windows-20261023.json) is
historical for its 26-group/332-case slice; the [branch receipt](docs/evidence/m1-branches-windows-20261023.json)
is historical for 20/248, and the [function receipt](docs/evidence/m1-functions-windows-20261023.json)
and earlier locals/expression receipts are likewise historical for their narrower
slices. The arm-statement increment expands the scalar checkpoint; full-profile
conformance remains unverified. Full array integration, structs, and borrows remain M2 work.
Workers, DLL ABI, Windows isolation, and performance remain unverified. M0 was not
rerun for unchanged inputs. No new CI job or performance measurement was added.
M2 must cover arrays, structs, borrows, Buffer, input, output, and UTF-8.
The [M2 layout foundation](docs/engineering/m2-array-layout.md) has a separate
focused native harness and [receipt](docs/evidence/m2-array-layout-windows-20261023.json).
Its six groups per profile test compact scalar layouts, corrupt metadata,
overflow-safe alignment/size planning, arena quota ceilings, and checked offsets.
These are primitive tests only, not source-array or allocator evidence. Scalar M1
execution code is unchanged; its prior receipt remains the recorded runtime evidence.
The successor [M2 storage slice](docs/engineering/m2-array-storage.md) adds four
scalar-codec and five caller-backed-storage native groups per profile, recorded
in its own [receipt](docs/evidence/m2-array-storage-windows-20261023.json). This
tests real byte initialization and access without source-array or VM integration.
Allocator failure, owner generations, frame cleanup and aggregate Fuel remain open.
The [owner-lifetime slice](docs/engineering/m2-array-owners.md) adds five native
groups per profile with its own [receipt](docs/evidence/m2-array-owners-windows-20261023.json).
That later evidence covers Instance-local token generation/reuse, retirement,
typed descriptor lookup, bounded suffix reclamation and whole-table clear.
Backing ownership, source borrows, frame cleanup and aggregate Fuel remain open.
The [copy receipt](docs/evidence/m2-array-copy-windows-20261023.json) records four
additional native groups per profile for independent scalar-array values,
old-plus-new payload quota preflight, complete bool validation, rejected-copy
state preservation and survival after source release. Owner tests remain the
historical five-group receipt; only the new copy function changes that module.
The [array-IR contract](docs/engineering/m2-array-ir.md) adds five native verifier
groups and reruns 11 branch/loop groups in each profile. Its
[receipt](docs/evidence/m2-array-ir-windows-20261024.json) covers exact lifetime sets
at joins/backedges, scalar operand types, mutability and entry-only array access.
That receipt is historical after the [array-VM increment](docs/engineering/m2-array-vm.md).
Its [VM receipt](docs/evidence/m2-array-vm-windows-20261024.json) records 12 native
groups per profile (five IR, six VM, one allocation) and four instrumented allocator
executions. The forced allocation request is exactly 320 bytes. The fresh
scalar regression passed 81 native groups and 1,969 CLI cases per profile
after the shared VM change. Array dispatch/Fuel and allocator-NULL containment
are implemented. This VM receipt is historical after the source compiler change.

The [source-array contract](docs/engineering/m2-array-source.md) adds immutable
scalar arrays and exact `usize` indexed reads in outermost `main`. The
[source receipt](docs/evidence/m2-array-source-windows-20261024.json) records
18 native groups and 67 CLI cases per profile in development and release.
Coverage includes six scalar element types, scope/type rejection, early-return
cleanup, nested reads and loops, bounds, quota, and exact Fuel boundaries.
The subsequent full scalar regression passed 81 native groups and 1,969 CLI
cases in each development and release profile, recorded in the same source
receipt. All recorded source inputs, native artifacts, CLI receipts, and the
pinned compiler identity were rechecked. Dedicated instrumented allocator runs
were not repeated here; their earlier array-VM receipt remains historical.
M0 was reused after verifying all 18 recorded inputs and the compiler unchanged.
Linux execution, isolation, DLL delivery, and performance remain unverified.
Whole-array reassignment, aggregate guest calls, and borrow integration remain open.
The [source-write contract](docs/engineering/m2-array-write.md) adds mutable
arrays and indexed assignment through the existing AWRITE instruction. Its
[receipt](docs/evidence/m2-array-write-windows-20261024.json) records nine native
groups, 67 read CLI cases, and 61 write CLI cases per profile in development and
release. The read receipt above is now historical. Scalar CLI regression passed
all 1,969 cases per profile against the same verified binaries. The 81-group
scalar native rerun and private IR/VM native reruns are
skipped for this frontend slice; the recorded backend/verifier and fixture inputs
are unchanged. M0 inputs and compiler are also unchanged. Dedicated allocator
instrumentation, Linux, isolation, DLL, and performance checks were not repeated.

The [copy-initializer contract](docs/engineering/m2-array-copy-source.md) adds
new array bindings copied from a bare visible array of exactly matching type and
length, preserving the source with independent bytes. Its
[receipt](docs/evidence/m2-array-copy-source-windows-20261025.json) records
12 native groups, 67 read CLI cases, 61 write CLI cases, and 58 copy CLI cases per
profile in development and release. The earlier write receipt is now historical.
Scalar CLI regression passed all 1,969 cases per profile against those same
verified binaries. Backend/verifier and private IR/VM fixture
inputs are unchanged, as are the M0 inputs and compiler. Their native reruns and
the full 81-group scalar native rerun were skipped. No allocator instrumentation,
Linux, isolation, DLL, clean-machine, or performance check was added.

The [length contract](docs/engineering/m2-array-length.md) adds `NAME.len` as an
exact `usize` scalar constant without changing the VM or verifier. Its
[receipt](docs/evidence/m2-array-length-windows-20261025.json) records 15 native
groups, 226 array CLI cases (67 reads, 61 writes, 58 copies, 40 lengths), and
1,969 scalar CLI cases per profile in development and release. The current
backend inputs match the verifier-bitset receipt; earlier source receipts remain
historical. The full 84-group scalar native suite, dedicated allocator
instrumentation, Linux, isolation, DLL, and performance checks were skipped.

The [lexical-array contract](docs/engineering/m2-array-scopes.md) admits declarations
in nested `main` scopes with reverse cleanup on normal exits, arm yields, loop
transfers, and returns. The [scope receipt](docs/evidence/m2-array-scopes-windows-20261025.json)
records 19 native groups, 270 array CLI cases, and 1,969 scalar CLI cases per
development/release profile, including four new native groups and 44 scope CLI
cases. Native four-byte arena tests exercise 42 repeated array lifetimes;
malformed IR without cleanup is rejected independently. The VM/backend inputs
are unchanged from the length receipt, while compiler loop metadata changes.
The full 84-group scalar native suite, dedicated allocator instrumentation,
Linux, isolation, DLL, and performance checks are skipped.

The [whole-array assignment contract](docs/engineering/m2-array-assignment.md)
adds private `AASSIGN` opcode 38 and exact-shape mutable array assignment without
another payload reservation. The [receipt](docs/evidence/m2-array-assignment-windows-20261025.json)
records 16 native groups, 329 array CLI cases, and 1,969 scalar CLI cases per
development/release profile. Checks cover unchanged destination bytes on failed
bool/type/length/token preflight, full storage/owner capacity, self-assignment,
exact Fuel, and independent IR rejection at the assignment instruction. Changed
owner, IR, verifier, and array-dispatch inputs receive fresh checks; scalar VM,
codec, layout, and M0 inputs are compared with the prior receipts. The full scalar
native suite, M0 rerun, allocator instrumentation, Linux, isolation, DLL, and
performance checks are skipped.

The [private array-frame foundation](docs/engineering/m2-array-frames.md) adds
function-owned catalog metadata and separate tokens for recursive VM frames.
The [frame receipt](docs/evidence/m2-array-frames-windows-20261025.json) records
24 native groups, 329 array CLI cases, and 1,969 scalar CLI cases per
development/release profile. It covers recursive parent preservation, shared
owner/payload quotas, frame 31 with catalog ID 15, exact Fuel, and helper cleanup
rejection. Changed IR/verifier/VM and array IR fixture inputs receive fresh checks;
prior receipts remain historical for those inputs. Source arrays remain entry-only.
The full 84-group scalar native suite, M0 rerun, allocator instrumentation, Linux,
isolation, DLL, and performance measurements are skipped.

The [helper-local contract](docs/engineering/m2-array-helpers.md) extends source
arrays to scalar and shallow wrapper-returning functions and cleans visible
arrays on `?` failure returns. The
[helper receipt](docs/evidence/m2-array-helpers-windows-20261025.json) records
16 native groups (six helper, six read-source, four scalar propagation),
426 array CLI cases, and 1,969 scalar CLI cases per development/release profile.
It covers all element and shallow wrapper types, recursive/mutual calls, shared
quotas, incomplete initializers, pending writes, and independent rejection of
missing failure cleanup. IR/verifier/VM and primitive sources match the prior
frame inputs; changed compiler/local-table/array-source/propagation inputs
receive fresh source checks. The full 84-group scalar native suite, M0/private
array unit reruns, allocator instrumentation, Linux, isolation, DLL, and
performance checks are skipped.

The [array signature foundation](docs/engineering/m2-array-signatures.md) records
element and length metadata for parameter declarations while explicitly rejecting
their compilation before any body lowering. Its focused command is
`pwsh -NoProfile -File tools/verify-m2-array-signatures.ps1`; this is not array
call, copy-transaction, verifier, or recursive parameter execution evidence. The
[signature receipt](docs/evidence/m2-array-signatures-windows-20261025.json)
records 16 native groups and 2,133 CLI cases per development/release profile
(1,969 scalar, 67 array-read, 97 helper-local). IR/verifier/VM hashes match the
previous helper inputs. Other native suites, allocator instrumentation, Linux,
isolation, DLL, and performance checks are skipped for this metadata slice.

The [atomic argument-copy foundation](docs/engineering/m2-array-arguments.md)
preflights the entire copy batch before changing bytes or owner state. Its focused
command is `pwsh -NoProfile -File tools/verify-m2-arrays.ps1 -Slice arguments`.
It does not establish source argument capture, immutable parameters, call-shape
verification, VM Fuel accounting, or recursive parameter execution.
The [argument-copy receipt](docs/evidence/m2-array-arguments-windows-20261025.json)
records 18 native groups per development/release profile: seven batch-copy,
five owner, four single-copy, and two assignment-storage groups. Failed late
arguments preserve every byte and owner field. Cases cover exact combined peaks,
alignment, retired slots, deferred holes, stale/provisional tokens, all scalar
elements, and eight independent copies. CLI and other native suites, allocator
instrumentation, Linux, isolation, DLL, and performance checks are skipped; all
29 source inputs outside `array_owners.fy` match the prior signature receipt.

The [private array-call contract](docs/engineering/m2-array-calls.md) connects
exact-shape immutable argument snapshots to distinct callee owners through the
atomic batch-copy helper. It adds independent parameter/call metadata checks,
frame-specific bindings and prepaid Fuel. The focused command is
`pwsh -NoProfile -File tools/verify-m2-arrays.ps1 -Slice calls`. That checkpoint
retained the source gate; the subsequent source-parameter increment removes it.
The [call receipt](docs/evidence/m2-array-calls-windows-20261025.json) records
29 native groups and 2,395 CLI cases (426 array, 1,969 scalar) per development/
release profile. Fresh checks cover nine private call groups, four function,
five array IR, six array VM and five recursive-frame groups. It includes exact
670/669 Fuel, eight array arguments, 24 sequential calls, recursive frame
preservation, combined quota failures, and no partial token publication.
Changed IR/verifier/VM inputs receive fresh execution; 25 other source hashes
match the prior argument-copy receipt. The full scalar and other private-array/
M0 native suites, allocator instrumentation, Linux, isolation, DLL,
clean-machine packaging, and performance measurements are skipped.

The [source array-parameter contract](docs/engineering/m2-array-parameters.md)
removes the source gate and connects exact-shape names to immutable callee
parameters. The focused command is
`pwsh -NoProfile -File tools/verify-m2-arrays.ps1 -Slice parameters`. Mutable
arguments are captured before later argument effects; anonymous lexical entries
carry normal, nested-call, return, propagation, and loop-transfer cleanup.
The [parameter receipt](docs/evidence/m2-array-parameters-windows-20261025.json)
records 28 native groups and 2,475 CLI cases per development/release profile
(426 existing array, 80 parameter, 1,969 scalar). The native selections passed;
completed outputs were retained while a CLI fixture name collision was corrected.
The affected CLI matrix and all remaining steps passed individually. The aggregate
harness was not rerun after that correction and the final receipt-guard tightening.
Both artifact hashes, all 18 CLI receipt hashes and generated fixture hashes were
validated. Thirty unchanged backend source inputs match the private call receipt;
this is historical-input comparison rather than a rerun of those native suites.
The full scalar and other private-array/M0 native suites, allocator instrumentation,
Linux execution, isolation, DLL, clean-machine packaging, and performance checks
remain skipped for this slice.

The historical [array result signature foundation](docs/engineering/m2-array-result-signatures.md)
records exact scalar-array return shapes in 16 bounded slots. At that checkpoint,
compilation rejected all array results with `type` at the function name before
creating IR or lowering any parameter catalog/body; even unused helpers were gated. This is not result
copy, ownership, verifier, VM, or source return execution evidence.
The [result-signature receipt](docs/evidence/m2-array-result-signatures-windows-20261025.json)
records 16 native groups and 2,242 CLI cases per development/release profile:
six new result-signature, six parameter-signature and four scalar-function groups;
96 result-signature, 80 parameter, 97 helper-local and 1,969 scalar CLI cases.
All eight CLI receipt hashes, generated fixture hashes, binary identities and
current inputs were checked after execution. Thirty-one unchanged backend hashes
match the parameter receipt, and the standard-library lock entry is unchanged.
The prior parameter receipt is historical for the changed frontend/signature/CLI
inputs. Full scalar/private-array native suites, other array CLI matrices, M0,
allocator instrumentation, Linux, isolation, DLL, clean-machine packaging and
performance remain skipped. Checks were completed as individual recorded steps.

The [private array-result increment](docs/engineering/m2-array-results.md) adds
independent result shape/lifetime verification and native owner transfer. Private
ARET (39) requires the callee's sole live array; an array CALL defines an empty
exact-shape caller destination. All checks and Fuel admission precede the two
token assignments. Return performs no allocation, reservation or payload copy.
The [result receipt](docs/evidence/m2-array-results-windows-20261025.json) records
43 native groups and 2,571 CLI cases per development/release profile. Development
combines 41 plus two disjoint edge groups; release checks the same 43 identities
together. CLI cases are 426 existing array, 80 parameter, 96 result-signature,
and 1,969 scalar. Native cases cover all element types, maximum lengths, 32 frames,
24-call reuse, exact Fuel, original-argument independence, deferred holes, and
unchanged tokens/owners/bytes on malformed return preflight. The current input,
binary, CLI receipt, and generated fixture hashes are rechecked after execution.
Source results were gated at that checkpoint. Full scalar/other private-array and M0 native suites,
allocator instrumentation, Linux, isolation, DLL, clean-machine packaging and
performance checks are skipped. Twenty-nine earlier source hashes match the
signature receipt, while changed runtime inputs receive fresh native evidence.
The aggregate results slice was added and syntax-checked; executed commands were
the individual native/build/CLI steps, without a redundant aggregate rerun.

The [source result increment](docs/engineering/m2-array-result-source.md) connects
named exact-shape returns and let/var call-result initializers to verified owner
transfer. Other visible arrays/captures are dropped before ARET; pending result
names stay invisible during argument evaluation and early exits. The
[source receipt](docs/evidence/m2-array-result-source-windows-20261025.json) records
26 native groups and 2,690 CLI cases per profile: 119 new result, 96 signature,
80 parameter, 426 existing array and 1,969 scalar cases. Development combines
18 passing unchanged groups from the first selection with eight passing updated
source-result groups after correcting a mutual-call fixture; release selects all
26 identities together. Exact Fuel, 16-site/16-owner/32-frame limits and the 64KiB
arena have source-level evidence. Unchanged runtime hashes are compared with the
private-result receipt. Aggregate tooling is syntax-checked, not invoked. Full
scalar/private-array native suites, M0, allocator instrumentation, Linux, isolation,
DLL, clean-machine packaging and performance remain skipped. Direct return calls
were still unsupported at that checkpoint.

The [direct-return increment](docs/engineering/m2-array-return-calls.md) enables
exact-shape `return FUNCTION(arguments);` through the shared call parser and
return cleanup. The [focused receipt](docs/evidence/m2-array-return-calls-windows-20261025.json)
records 12 native groups and 509 CLI cases per development/release profile: four
new plus eight existing source-result native groups, and 117 direct-return, 119
source-result, 80 parameter, 96 result-signature and 97 helper-local CLI cases.
Exact Fuel, nested argument returns/loop exits, shared quota ceilings, capture
ordering and cleanup have direct evidence. Unchanged runtime inputs are compared,
not rerun. Other array/scalar CLI matrices, full native suites, M0, allocator
instrumentation, Linux, isolation, DLL, clean-machine packaging and performance
remain skipped. The expanded aggregate harness is syntax-checked, not invoked.
At that checkpoint, aggregate scalar expressions, result assignment RHS and for headers remained unsupported.

The [literal-return increment](docs/engineering/m2-array-return-literals.md) enables
`return [value; N];`, using the declared element context and evaluating the fill
once before initialization. The [focused receipt](docs/evidence/m2-array-return-literals-windows-20261025.json)
records 16 native groups and 628 CLI cases per development/release profile: four
new, four direct-return and eight source-result groups; 119 literal, 117 direct,
119 source-result, 80 parameter, 96 signature and 97 helper-local CLI cases.
Nested fill exits, capture cleanup, exact Fuel, all six element types and shared
quotas have direct evidence. Other array/scalar CLI matrices, full native suites,
M0, allocator instrumentation, Linux, isolation, DLL, clean-machine packaging and
performance remain skipped. The aggregate harness was syntax-checked, not invoked.

The [call-assignment increment](docs/engineering/m2-array-call-assignment.md) enables
direct function-call RHS for existing mutable arrays. A temporary receives the
result, then AASSIGN preserves destination storage and ADROP releases the temporary.
The [focused receipt](docs/evidence/m2-array-call-assignment-windows-20261025.json)
records 15 native groups (four new, three assignment, eight source-result) and
609 CLI cases (115 new, 59 assignment, 119 source-result, 117 direct-return,
119 literal-return, 80 parameter) per development/release profile. The initial
Fuel fixture was corrected and all 15 native groups rerun. Exact Fuel, quota caps,
capture order, self-input, early exits and missing-drop rejection have evidence.
The expanded aggregate harness is syntax-checked, not invoked. Unchanged backend
inputs are compared. Full native suites, other array/scalar CLI matrices, M0,
allocator instrumentation, Linux, isolation, DLL, clean-machine packaging and
performance remain skipped.

The [in-place literal assignment](docs/engineering/m2-array-literal-assignment.md)
increment adds typed AFILL (40), preflighted owner fill, and the source form
`a = [value; N];`. The [Windows receipt](docs/evidence/m2-array-literal-assignment-windows-20261025.json)
records 36 unique native groups and 2,693 CLI cases per development/release
profile. The final 36 combine 17 reused backend identities with 19 fresh frontend
groups in each profile; the aggregate harness was syntax-checked but not invoked.
Development reuses backend from `b5e0c98`, while release reuses the same identities
from its earlier 36-group selection. Reuse validation matched 28 unchanged source
and test files to their `b5e0c98` Git blobs and confirmed matching SDK and compiler
identities.

The 2,693 CLI cases comprise 724 array cases and 1,969 scalar cases. The array
total includes 115 new, 59 assignment, 115 call-assignment, 119 source-result,
117 direct-return, 119 literal-return, and 80 parameter cases. The example returns
42 in both profiles. Full-capacity fills, exact Fuel, unchanged metadata, rejected
preflight, and early exits have direct coverage.

AFILL writes only after owner, metadata, type, and encoding checks; effects from
evaluating the fill are not rolled back on later rejection. It writes B payload
bytes with eight scratch bytes and allocates no temporary owner, extent, or catalog
site. The final lowering separates array statement, copy, and index handling into
helpers. Scalar and composed-fill cases return 42 at depth 10; depth 11 reports
`compile_limit`. Two permanent CLI cases cover the composed boundary. The pre-fix
binary reproduces `0xC00000FD` at depth 10. These are correctness checks, not
stack-byte measurements. Other native/array CLI suites, M0, allocator
instrumentation, Linux, isolation, DLL, clean-machine packaging, and performance
remain skipped; aggregate tooling was only syntax-checked.

The [private struct-layout contract](docs/engineering/m2-struct-layout.md) adds
planner-only ordering, padding, and dependency checks for 0..32 acyclic records.
Its Windows receipt records eight new struct groups and six unchanged array-layout
regression groups per profile (14 each), with development and release both passed.
This evidence covers private planning only: no source structs, storage, IR, VM,
Fuel, allocation, CLI artifact, or wrapper budget coupling.

The [private struct-storage contract](docs/engineering/m2-struct-storage.md) adds
scalar-only record preparation, complete initialization, and indexed field access
in the shared caller-backed arena. Its Windows receipt records 20 native groups per
profile: eight storage groups, eight unchanged layout groups, and four unchanged
scalar-codec groups. Development and release both passed. This covers private
scalar storage only: no source structs, by-value copies, ownership, IR, VM, Fuel,
or allocator integration.

The [private struct-copy contract](docs/engineering/m2-struct-copy.md) adds
by-value record copy initialization and assignment. Its focused selection covers
28 native groups per profile: eight new copy groups, eight fresh storage groups,
eight struct-layout groups, and four scalar-codec groups. Development and release
both passed all 28 on a fresh full selection after moving snapshot staging into
caller-owned scratch. The original return-based staging failed five release
assertions; its results are superseded by the final receipt. Copy reserves
the old-plus-new peak including alignment padding, then publishes a zero-padded
snapshot of up to 128 record bytes from caller-owned scratch with the cursor
advancing last. Assignment validates both complete extents, snapshots all fields,
and overwrites existing storage without reserving an extent. A corrupt late bool
leaves every byte and the cursor unchanged. This covers private primitive
behavior only: no source structs, nested record storage, ownership, IR, VM, Fuel,
or allocator integration.

The [private nested-storage contract](docs/engineering/m2-struct-nested-storage.md)
adds initialization of selected acyclic records from depth-first scalar leaf
inputs and scalar field-path reads/writes in the shared caller-backed arena. The
`--nested` selection passed 18 native groups per profile: six
nested-storage, eight struct-layout, and four scalar-codec groups. Development and release both passed. Every public boundary
replans the full catalog and checks arena state; field access additionally checks
root alignment and the complete published root extent.
Selected roots are capped at 128 bytes, use at most 128 leaves and depth 16, and
are traversed iteratively into initialization-owned zeroed 128-byte scratch before
backing or cursor publication; the backing bytes and arena remain caller-provided.
Valid unselected records may be larger. Nested copy/assignment has the private
successor below; ownership, IR, VM, Fuel, and source struct grammar remain open.

The [private nested-copy contract](docs/engineering/m2-struct-nested-copy.md)
adds by-value nested-record copy initialization and assignment. The
`--nested-copy` selection passed 24 native groups per profile: six new
nested-copy, six nested-storage, eight struct-layout, and four scalar-codec
groups. Development and release both passed. Copy replans the full
catalog once, validates the complete source extent, reserves the old-plus-new
peak including padding, and publishes from caller-local zeroed scratch with the
cursor advancing last. Assignment validates both complete extents, snapshots all
scalar leaves, and overwrites existing storage without reserving an extent or
changing the cursor. Both normalize padding, preserve integer bits, and check
every bool before backing writes; self and both partial overlap directions use
prewrite values. Selected roots stay within 128 bytes, 128 leaves, and depth 16.
The earlier 18-group nested-storage receipt is historical for changed inputs.
Full CLI, scalar storage/copy native suites, M0, Linux, isolation, DLL,
packaging, performance, and allocator instrumentation were not rerun.

The [shared struct-owner contract](docs/engineering/m2-struct-owners.md) extends
the 16-slot owner table to nested records. Record owners use element 0 and store
record bytes, id, and alignment; arrays and records share slots, allocation order,
the caller-owned arena, generations, release, and clear. Record creation preflights
a free slot and catalog layout, then publishes the descriptor after staged
initialization. Record field access rechecks the token and current immutable
catalog layout; array-only APIs reject record tokens. Generation max retires to
zero, and dead middle extents retain bytes and descriptors until suffix release.
The `--owners` selection passed 34 native groups per profile: six struct
owners, five array owners, four array copy, two assignment storage, seven argument
copies, four fill, and six array VM groups. Development and release both passed
the full selection with matching identities and stable input/compiler hashes.
The trusted caller must bind one immutable catalog and backing region to the table
lifetime; catalog identity hashes and cross-Instance capabilities are not provided,
and same-id same-size schema substitution is outside the contract. No struct-owner
copies/assignment, source structs, borrows, struct IR/VM, or Fuel are added.
Earlier receipts are historical for changed owner, harness, and root-lock inputs.
Existing nested-storage and source CLI files are unchanged. Full CLI, other native
suites including call/result VM, M0, Linux, isolation, DLL, packaging, performance,
and allocation instrumentation were not rerun.

The [private struct-owner copy/assignment contract](docs/engineering/m2-struct-owner-copy.md)
adds record-owner copy and assignment. The `--owner-copy` selection passed
17 native groups per profile: six new struct-owner-copy, six struct-owner, and
five array-owner groups. Development and release both passed the full selection. Copy
derives metadata from a live descriptor, preflights one shared slot, and publishes
the new record owner only after nested old-plus-new copy succeeds; the copy
survives source release. Assignment requires the exact record id, delegates to
nested snapshot assignment, and changes no descriptor, extent, cursor, or
generation. Failures preserve bytes and table metadata. The shared 128-byte,
128-leaf, depth-16, and 16-owner bounds remain. The trusted caller still binds one
immutable catalog and backing region; no catalog identity, cross-Instance, borrow,
or mutability capability is added. Existing other 38 source files and old test
fixtures are unchanged. The previous 34-group owner receipt is historical for
changed owner and harness inputs. Full CLI, other native suites including array VM
and call/result VM, M0, Linux, isolation, DLL, packaging, performance, and
allocation instrumentation were not rerun.

The [private struct IR contract](docs/engineering/m2-struct-ir.md) adds
entry-owned record bindings and verifier rules for opcodes 41..46: `SINIT`,
`SCOPY`, `SREAD`, `SWRITE`, `SDROP`, and `SASSIGN`. Each eight-byte instruction
uses `op, dst, a, b, 0, 0, 0, 0`. Initialization consumes every depth-first scalar
leaf in consecutive registers with exact types; reads and writes use flattened
leaf ordinals. The full catalog is replanned under 32 definitions, 16 fields per
record, depth 16, selected-root 128 bytes, 128 leaves, and 16 bindings. Prepared
tags use 2048 bytes of algorithmic scratch, which is not a stack measurement.

Record lifetimes occupy bits 16..31 beside array bits 0..15. Forward joins and
backedges require exact combined live sets, and scalar returns require no live
aggregates. Array returns retain the existing sole-live-array transfer rule. Struct instructions are limited to entry. Calls into entry are
rejected whenever bindings exist, including calls in otherwise unused functions.
Copy and assignment require the exact nominal record ID; assignment also requires
mutable destination storage. Scalar registers never hold owner tokens. Existing
array calls and results retain independent verifier support.

The VM verifies first, then executes these entry-only instructions through the
private [struct VM](docs/engineering/m2-struct-vm.md). The former unavailable
kind-11 boundary no longer describes the runtime. The declaration-only source
contract remains historical: declarations without record bindings attach
immutable layout metadata and emit no struct opcodes. The bounded
[source struct-value contract](docs/engineering/m2-struct-values.md) is the
historical read baseline: entry construction and one-level scalar field reads
through `SINIT` and `SREAD`. The
[source struct-field write contract](docs/engineering/m2-struct-write.md) adds
one-level `NAME.FIELD = EXPR;` through `SWRITE`. The binding and field
resolve before a single exact-typed RHS, and the write reuses the existing record
extent. Bare-name record copies and whole-record assignment are owned by the
later source-copy contract described below. Inline nested constructors and scalar
paths are owned by the [nested contract](docs/engineering/m2-struct-source-nested.md),
and whole visible child bindings by its [successor](docs/engineering/m2-struct-child.md);
at that baseline, struct parameters/results, borrows, catalog identity, and
allocator integration were unsupported. Source record parameters and bounded
record results now have successors; record borrows remain unsupported. The read baseline's focused checks are recorded below as historical
evidence; field-write validation passed in both profiles for the earlier inputs.

The `python -B tools/verify-m2-struct-layout.py --ir` selection passed 46 native
groups per development and release profile: 9 new struct-IR groups and 37
regressions comprising array IR (5), array calls (9), array results (6),
array-result VM (6), branches (5), and loops (6). The [native receipt](docs/evidence/m2-struct-ir-windows-20261026.json)
records both profiles and the unchanged pinned compiler/input identities.

The focused repeated-literal assignment CLI suite passed 115 cases per profile,
including the prior composed depth-10 success and depth-11 compile-limit boundary.
The [CLI receipt](docs/evidence/m2-struct-ir-cli-windows-20261026.json) records
both native CLI artifact hashes, commands, input hashes and all 230 outcomes.
Full CLI matrices were not rerun. These native 46 and CLI 115 results are
historical for changed runtime, test, harness, and root-lock inputs. The previous
struct-owner-copy receipt is likewise historical for changed inputs; unchanged
primitive source evidence remains valid for its original scope.

The [private function-owned record IR foundation](docs/engineering/m2-struct-function-ir.md)
adds a 16-byte owner array for static record sites. Active owners must name
declared functions and unused owner bytes must be zero. Every opcode 41..49 must
target the active function, with copy, assign, and subassign sources owned by that
same function. Each function starts with records dead while existing cleanup,
joins, backedges, and entry reentry checks remain unchanged. No opcode, Fuel,
dispatch, version capability, or source form changes at this checkpoint. The
entry-frame-only kind-5 boundary is historical; the
[frame-local record VM](docs/engineering/m2-struct-function-vm.md) now executes
verified helper IR. Source helper records, parameters, and results remain
rejected. The complete `--function-ir` invocation passed 31 native groups and
2,383 CLI cases per development/release profile without result reuse. The
[receipt](docs/evidence/m2-struct-function-ir-windows-20261027.json) records 106 input hashes,
compiler/artifact identities, commands and outcomes. Other CLI matrices, full
native suites, Linux, packaging, isolation and performance were not rerun. That
31-group result remains historical for its original runtime and test inputs.

The [private frame-local record VM](docs/engineering/m2-struct-function-vm.md)
gives each of 32 guest frames sixteen record token slots over the same 16 shared
owners and payload arena, using array-style `frame * 16 + site` indexing. It adds
no opcode, Fuel, frontend, or version change. Frame entry allocates no separate
table or arena; `SINIT`/`SCOPY` reserve shared owners and payload and require dead
destination tokens, while writes and assignments require live mutable
destinations. Drops clear frame tokens; dead middle extents stay charged until
suffix reclamation. The complete `--function-vm` invocation passed 46 native groups and
2,383 CLI cases per development/release profile without result reuse. The
[receipt](docs/evidence/m2-struct-function-vm-windows-20261027.json) records 109 input hashes,
compiler/artifact identities, commands and outcomes. Implementation commit:
`80ed712`. Other CLI matrices, full native suites, Linux, packaging,
isolation and performance were not rerun. The 13 smoke groups ran as one native invocation and cover all opcodes
at frames 0, 1, and 31; frame-32 and
`usize`-maximum rejection; Fuel before mutation with all 512 token, owner,
payload, and register snapshots; mixed array/record quotas; stale generations;
depth-15 recursion at exactly 1,400,064 Fuel; repeated calls; frame-limit failure
after records are dropped; and helper record cleanup before an array result
transfer. At that checkpoint, source helper records and record
parameters/results remained unavailable; the source successors implement helper
records, record parameters, and bounded record results, while record borrows
remain unsupported. The 512-slot token array carries no measured allocation,
stack, or speed claim.

The original [private struct VM contract](docs/engineering/m2-struct-vm.md)
described opcodes 41..46 as entry-only. Its `struct_vm::State` held sixteen
binding tokens while sharing the existing array owner table and one payload
buffer. That contract prepared capacity 0..65,536 and charged `1 + capacity` before
allocation; pure scalar preparation and instruction prices are unchanged. Copies
are independent, assignment allocates no extent, and dead middle holes stay
charged until suffix release. Field ordinals use the existing owner field-path
APIs with 128 leaves, depth 16, and at most 4,096 traversal iterations.
The [frame-local successor](docs/engineering/m2-struct-function-vm.md) replaces
that entry-only token layout; the shared owner/payload rules and Fuel charges
below remain current.

Every struct opcode prepays before path traversal, owner validation, staging, or
token/register mutation. The fixed charges are `SINIT` 46,145, `SCOPY` 42,049,
`SREAD`/`SWRITE` 41,281, `SDROP` 65, and `SASSIGN` 60,545. These are algorithmic
accounting units, not measured CPU instructions, stack bytes, or throughput.
Insufficient Fuel preserves the tested complete state snapshots; a successful
step returns remaining Fuel; runtime failures abort the invocation. Corrupt bools,
stale tokens, and nominal-ID substitutions are covered.

The `python -B tools/verify-m2-struct-layout.py --vm` selection passed 38/38
native groups in each development and release profile: struct VM (8), struct IR
(9), array VM (6), array calls (9), and array-result VM (6). The
[native receipt](docs/evidence/m2-struct-vm-windows-20261026.json) records commands,
matching test identities, stable input hashes, and the pinned Fairy C compiler
`4ce1264273be` and SDK. The existing focused CLI suite passed 115 cases per profile;
its [receipt](docs/evidence/m2-struct-vm-cli-windows-20261026.json) records native
CLI artifact hashes, commands, input hashes and all 230 outcomes. Full native
suites and full scalar/array CLI matrices were not rerun. M0, Linux, OS isolation,
DLL, packaging, allocation instrumentation, and performance remain outside this
focused execution check.

The [declaration-only source struct contract](docs/engineering/m2-struct-source.md)
admits bounded top-level structs with forward references, scalar or by-value named
fields, source-span name resolution, declaration-order padding, and a shared
function/type namespace. The compiler attaches immutable layouts while leaving
the record binding catalog empty, so declarations emit no struct opcodes and add
no payload allocation or Fuel charge. That contract remains the historical
declaration-only slice.

Development and release each passed 23 native groups and 2,208 CLI cases: 124
source struct cases, 115 array-literal-assignment cases, and 1,969 scalar cases.
The [receipt](docs/evidence/m2-struct-source-windows-20261026.json) records stepwise
completion: the initial aggregate invocation completed development and release
native checks/build, then used an incorrect release artifact path. Remaining
release CLI checks ran directly against `build/browniec.exe`. The corrected
aggregate harness was syntax-checked, not rerun. The repeatable selection is:

```powershell
python -B tools/verify-m2-struct-source.py
```

The [bounded source struct-value contract](docs/engineering/m2-struct-values.md)
is the historical read baseline and adds entry-only scalar-field construction and
one-level scalar field reads. Fields appear exactly once in declaration order
with an optional final comma.
Each typed field expression is evaluated left to right and staged before
consecutive loads and `SINIT`; the binding becomes visible only after
initialization. Record bindings select `brownie.m2-struct-read/1`, while
declaration-only programs keep their existing profile. Construction is limited
to selected roots of at most 128 bytes and 16 fields, with up to 16 record
sites, the shared 16-entry owner table, 65,536-byte payload cap, and existing
Fuel. Nested construction and scalar paths are handled by the
[nested successor](docs/engineering/m2-struct-source-nested.md); whole visible
child bindings are owned by its [child-binding successor](docs/engineering/m2-struct-child.md).
That construction slice left struct parameters/results and borrows unsupported.
Source record parameters and bounded record results now have successors; record
borrows remain unsupported. The
[field-write successor](docs/engineering/m2-struct-write.md) adds mutable
one-level scalar assignment, and the later [source-copy successor](docs/engineering/m2-struct-source-copy.md)
adds bare-name copy initialization and whole-record assignment.

The full `python -B tools/verify-m2-struct-values.py` invocation passed 28 native
groups and 2,352 CLI cases per development/release profile: 144 struct-value,
124 declaration, 115 array-literal-assignment, and 1,969 scalar cases. Native
groups cover new values (5), declarations (5), struct VM (8), functions (4), and
loops (6). Three additional CLI cases per profile cover early return/continue
during initialization and a type declared after `main`. The
[receipt](docs/evidence/m2-struct-values-windows-20261026.json) binds matching
artifacts and stable source/compiler hashes. Full native suites, full array CLI
matrices, M0, Linux, isolation, DLL, packaging, allocation instrumentation, and
performance were not run. The declaration-only
receipt above remains historical evidence for declarations without record
bindings; it does not cover `SINIT`, `SREAD`, or the read profile.

The [source struct-field write contract](docs/engineering/m2-struct-write.md)
adds entry-only `NAME.FIELD = EXPR;` for a mutable scalar leaf. The existing
value harness is extended with `--write`:

```powershell
python -B tools/verify-m2-struct-values.py --write
```

The selection is 24 native groups per profile: 5 struct-write, 5 struct-values,
8 struct VM, and 6 switch-arm-statement groups. Each profile also covers 2,472 CLI
cases: 120 write, 144 constructor/read, 124 declaration, 115 array-literal, and
1,969 scalar cases.

The complete `--write` invocation passed in development and release: 24 native
groups and 2,472 CLI cases per profile. Cases include exact scalar types,
immutable-field rejection, single RHS evaluation, nested writes and final
member expressions, early return/continue/break cleanup, full owner pressure,
and composed RHS depth 10 success/depth 11 `compile_limit`. The basic example
returns 42 with 128,782 Fuel using a private 4-byte arena, or 194,314 Fuel with
the CLI's 65,536-byte capacity; one Fuel unit less fails. The receipt records
matching test selections, stable source/compiler hashes, both native artifacts,
commands, and outcomes. Full native suites, full array CLI matrices, M0, Linux,
isolation, DLL, packaging, allocation instrumentation, and performance were not
run. These are focused native checks, not full source conformance. The later
source-copy compiler change makes the read and write receipts historical for the
current inputs.

The [source struct-copy contract](docs/engineering/m2-struct-source-copy.md)
adds entry-only bare-name `let|var P q=p;` initialization and `p=q;` assignment
for exact nominal scalar-record types. `SCOPY` creates an independent owner and
extent; `SASSIGN` reuses a mutable destination's existing extent and accepts
self-assignment. Immutable source bindings are accepted. Helper-local records and
record statements in `for` initializer/post clauses remain rejected. Programs
with nonempty record bindings and opcode 42 or 46 select
`brownie.m2-struct-copy/1` before opcode 44 write and read fallback, and version
JSON adds `struct_copy_profile`.

Development and release each passed 39 native groups: 6 source-copy, 5
struct-write, 5 struct-values, 8 struct-VM, 9 struct-IR, and 6 switch-arm groups.
Each profile passed 2,582 CLI cases: 110 copy, 120 write, 144 values, 124
declarations, 115 array-literal assignment, and 1,969 scalar cases.

The complete selection is available as:

```powershell
python -B tools/verify-m2-struct-values.py --copy
```

The [receipt](docs/evidence/m2-struct-source-copy-windows-20261026.json) records
stepwise execution. The initial aggregate invocation completed development
native/build, then stopped at a CLI fixture profile mismatch. After correcting
only Python fixtures (profile, Fuel cap, and obsolete copy-rejection cases), all
development CLI suites passed individually. Unchanged native source/test inputs,
root lock, compiler and build were reused. Release ran the full 39-group native
selection, build, and all six CLI suites. The complete aggregate harness was not
rerun. Input hashes, reuse provenance, artifact identities and commands are
recorded. Full native suites, full array CLI matrices, M0, Linux, isolation, DLL,
packaging, allocation instrumentation and performance were not run.

The [source nested-struct contract](docs/engineering/m2-struct-source-nested.md)
adds inline named child constructors, multi-segment scalar read/write paths, and
whole-root copies for entry-owned nested records. The constructor cursor walks
the record tree iteratively; scalar leaves are staged left to right before one
`SINIT` for the root. Children add no site, owner, or extent. Paths resolve to
depth-first scalar-leaf ordinals, including leaves in preceding nested siblings.
A bound record with a nested field selects `brownie.m2-struct-nested/1` ahead of
the copy, write, and read profiles; unused nested declarations do not promote a
flat, array, or scalar program. Version JSON adds `struct_nested_profile`.

Source staging allows 16 scalar leaves in total, record nesting and path length
16, and selected roots 128 planned bytes. The existing 16 record sites,
shared 16 owners, 65,536-byte payload cap, 128 registers, 256 instructions, and
private VM bounds remain; the private VM still accepts 128 leaves. Traversal is
iterative; scalar expression depth limits are unchanged.

The nested contract's `python -B tools/verify-m2-struct-values.py --nested`
invocation passed on its corrected inputs in development and release. Each profile passed
36 native groups: 6 nested, 6 source-copy, 5 write, 5 values, 8 struct VM and 6
switch-arm groups. Each passed 2,710 CLI cases: 128 nested, 110 copy, 120 write,
144 values, 124 declarations, 115 array-literal assignment and 1,969 scalar.

The [receipt](docs/evidence/m2-struct-source-nested-windows-20261027.json) records
91 source/tool hashes, compiler and artifact identities, commands and outcomes.
Those input hashes are historical after the child-binding compiler change.

The [child binding initializer contract](docs/engineering/m2-struct-child.md)
admits a whole visible record binding as an inline child value when the field and
binding have the same nominal identity. At that field, each source scalar leaf is
copied with `SREAD` and `STORE` into the parent's staging before a later sibling
expression can mutate the source. The snapshot is independent; the source stays
live and its normal cleanup remains. No `SCOPY`, temporary owner, site, or extent
is created. Only the new parent root consumes an owner and extent, and its name
becomes visible after the complete initializer and `SINIT`. Opcodes, verifier,
VM ownership, the `brownie.m2-struct-nested/1` profile, and all existing quotas
are unchanged. Version JSON adds `struct_child_binding_initializers: true`.

The implementation is commit `ed63d1550ffd820e2ad197fe1be9d6b2e0b197a0`. The 88-case
child CLI harness passed in both development and release. It covers immutable and
mutable sources and targets, all six scalar types at their extremes, sibling
mutation after a child snapshot, nested child bindings, whole-root copies and
cleanup, the full owner table, and depth 2/8/16 checks. Depth 16 was check-only
because its runtime cost exceeds the CLI's 1,000,000 Fuel cap. Source leaves were
checked at 16 admitted and 17 `compile_limit`. The minimal i32 program succeeds
at 174,997 Fuel with an eight-byte private arena and fails at 174,996; with the
CLI arena it succeeds at 240,525 and fails at 240,524. Seven payload bytes fail
with `array_limit`.

The complete `python -B tools/verify-m2-struct-values.py --child` invocation passed
on the final source in development and release. Each profile passed 21 native
groups (5 child, 6 nested, 5 values, 5 write) and 2,798 CLI cases.
The CLI components are 88 child, 128 nested, 110 copy,
120 write, 144 values, 124 declarations, 115 array-literal assignment, and 1,969
scalar cases. The [combined receipt](docs/evidence/m2-struct-child-windows-20261027.json)
records 90 input hashes, compiler and CLI artifact hashes, commands, and outcomes.
All input hashes and the compiler hash were rechecked before archival; the final
release binary matches its recorded CLI hash. The two profiles select the same
21 native identities. No previous test results were reused for this invocation.

Full native suites, full array CLI matrices, M0, Linux, isolation, DLL, packaging,
allocation instrumentation and performance were not run. Full-profile
conformance remains incomplete.

The [subrecord declaration successor](docs/engineering/m2-struct-extract.md)
admits exact-nominal record paths in `let`/`var` initializers. Scalar endpoints
remain scalar expressions. Each extraction emits one `SREAD` per selected leaf
into consecutive registers and one `SINIT`, with no temporary owner or staging
instructions. Source and destination remain independent live owners. The private
verifier, VM, quotas, and nested profile are unchanged. At that extraction
checkpoint, helper records, struct parameters/results, and borrows were
unsupported. Helper records, source record parameters, and bounded record results
now have successors; record borrows remain unsupported.
`python -B tools/verify-m2-struct-values.py --extract` is the combined selection;
development and release each passed 26 native groups and 2,915 CLI cases stepwise.
The groups are 5 extraction, 5 child, 6 nested, 5 values, and 5 write. CLI counts
are 117 extraction, 88 child, 128 nested, 110 copy, 120 write, 144 values, 124
declarations, 115 array-literal assignment, and 1,969 scalar. Development reuses
its unchanged native result after correcting two CLI-only expectations from
`syntax` to `type` for scalar/missing record endpoints. All final CLI selections
and the complete release native selection ran afterward. The original aggregate
did not complete as one invocation. The
[receipt](docs/evidence/m2-struct-extract-windows-20261027.json) records 92 input
hashes, compiler/artifact hashes, actual commands, and native reuse provenance.
All input and compiler hashes, the reused native report hash, and the final
release binary hash were rechecked before archival. Both profiles select the same
26 native identities. Implementation commit: `f65a1d7`. The earlier child-binding receipt is
historical for changed compiler, fixture, and tool inputs.

The [subrecord assignment successor](docs/engineering/m2-struct-subassign.md)
admits exact-nominal paths and bare bindings with a mutable destination. It reads
all source leaves before writing existing target storage, adding no site, owner,
or payload. Whole bare-name assignment retains `SASSIGN`. Partial assignment uses
only existing `SREAD`/`SWRITE`, so fatal errors abort the invocation without a
transactional rollback guarantee. Existing bounds, verifier/VM rules, and the
nested profile remain. Version JSON adds `struct_subrecord_assignment`.
`python -B tools/verify-m2-struct-values.py --subassign` is the combined selection;
the complete invocation passed in development and release without reusing prior
results. Each profile passed 15 native groups (5 assignment, 5 extraction, 5 write)
and 3,044 CLI cases: 129 assignment, 117 extraction, 88 child, 128 nested, 110 copy,
120 write, 144 values, 124 declarations, 115 array-literal assignment, and 1,969
scalar. The [receipt](docs/evidence/m2-struct-subassign-windows-20261027.json)
records 91 harness input hashes plus four CLI generator fixture hashes, compiler
and artifact hashes, commands, and outcomes. All hashes were checked before
archival; the added fixtures match the implementation-commit Git blobs. The
final release binary matches its CLI hash and both profiles select the same
15 native identities. Implementation commit: `666da70`. The extraction receipt
is historical for changed compiler, fixture, and tool inputs.

The [atomic successor](docs/engineering/m2-struct-subassign-atomic.md) emits
`SSUBASSIGN` (47) with independently checked live bindings, target mutability,
nominal record endpoints, and leaf ordinals. It prepays 131,072 Fuel and stages
at most 128 canonical bytes before publishing any target byte. Invalid source bools,
metadata, ranges, tokens, or insufficient Fuel leave the destination unchanged.
Existing owners/sites/storage are reused; no scalar register is allocated.
Sixteen-leaf and 128-byte source records now execute in the CLI allowance.
Version JSON adds `struct_subrecord_assignment_atomic` under the nested profile.
`python -B tools/verify-m2-struct-values.py --atomic` is the combined selection;
the complete invocation passed in development and release without reusing prior
results. Each profile passed 26 native groups (4 atomic, 5 source assignment,
8 existing VM, 9 existing IR) and 3,046 CLI cases: 131 assignment, 117 extraction,
88 child, 128 nested, 110 copy, 120 write, 144 values, 124 declarations, 115
array-literal assignment, and 1,969 scalar. The
[receipt](docs/evidence/m2-struct-subassign-atomic-windows-20261027.json) records
99 input hashes, compiler/artifact identities, commands, and outcomes. All input
and compiler hashes were rechecked before archival, and the final release binary
matches its CLI hash. Both profiles select the same 26 native identities.
Integration commit: `5589803`. The
[foundation receipt](docs/evidence/m2-struct-atomic-foundation-windows-20261027.json)
records nine groups per profile at `2b5917c`, before integration; those results
are separate from the final 26-group selection. The earlier per-leaf receipt is
historical for changed verifier, VM, compiler, fixture, and tool inputs.

The [constructor child-path successor](docs/engineering/m2-struct-child-path.md)
admits `R { .i = p.i }` and deeper exact-nominal record endpoints. It snapshots
selected leaves before later sibling expressions and introduces no temporary
owner, site or extent. The VM, verifier, bounds and nested profile are unchanged;
version JSON adds `struct_child_path_initializers`. The complete `--child-path`
selection passed 19 native groups and 419 CLI cases in each development/release
profile. The [receipt](docs/evidence/m2-struct-child-path-windows-20261027.json) records 99 input hashes, compiler/artifact
identities, commands and outcomes. Implementation commit: `680f57a`. This focused
selection does not rerun scalar/array or other struct CLI matrices, full native
suites, Linux, packaging, isolation or performance. Earlier receipts are historical
for changed frontend, root-lock, fixture and harness inputs.

A [private scalar-value replacement foundation](docs/engineering/m2-struct-replace-values.md) now stages every scalar
field before overwriting an existing exact-nominal root. Owner tokens, order and
payload use remain unchanged, including at full capacity. Initialization and
replacement share one encoder. This adds no source syntax, opcode, verifier,
VM dispatch, Fuel charge or version capability; constructor RHS assignment
remained unavailable in that slice. The complete `--replace-values` invocation passed 21 native
groups and 214 CLI cases per development/release profile. The [receipt](docs/evidence/m2-struct-replace-values-windows-20261027.json)
records 102 input hashes, compiler/artifact identities, commands and outcomes.
Implementation commit: `6509e27`. The selection covers six new replacement groups,
six nested-storage, six owner-copy and three subrecord-owner groups, plus 83
existing child-path and 131 existing assignment CLI cases. Other CLI matrices,
full native suites, Linux, packaging, isolation and performance were not rerun.
Earlier receipts are historical for changed storage, owner, root-lock and harness
inputs. Metered VM integration is covered by the successor below; source lowering
is covered by the [constructor-assignment successor](docs/engineering/m2-struct-replace-source.md).

Private [metered root replacement](docs/engineering/m2-struct-replace-vm.md) now executes `SREPLACE` (48) after
independent live/mutable/nominal and consecutive scalar-input verification.
The VM prepays 46,145 Fuel, stages canonical bytes and overwrites existing storage
without a temporary owner, site or extent. Scalar definitions and owner live sets
are unchanged. No constructor-assignment source syntax or version capability
was added by that slice. The complete `--replace-vm` invocation passed 27 native groups (6 new,
8 existing VM, 9 IR, 4 atomic assignment) and 214 CLI cases (83 child path,
131 assignment) per development/release profile. The [receipt](docs/evidence/m2-struct-replace-vm-windows-20261027.json) records
102 input hashes, compiler/artifact identities, commands and outcomes.
Implementation commit: `6f1b38f`. Other CLI matrices, full native suites, Linux,
packaging, isolation and performance were not rerun. Earlier receipts are
historical for changed verifier, VM, profile-selection, root-lock, test and harness
inputs. Those results remain scoped to the metered VM slice.

[Entry-only mutable root constructor assignment](docs/engineering/m2-struct-replace-source.md)
is now implemented at `1627ee4`. Constructor RHS values stage in source order
before consecutive `LOAD`s and one `SREPLACE` (48), without another owner, site,
or extent. Version JSON reports `struct_constructor_assignment: true`.
The complete `--replace-source` invocation passed 28 native groups and 2,390
CLI cases per development/release profile without result reuse. The [receipt](docs/evidence/m2-struct-replace-source-windows-20261027.json)
records 101 input hashes, compiler/artifact identities, commands and outcomes.
Other CLI matrices, full native suites, Linux, packaging, isolation and
performance were not rerun.
That 28-group and 2,390-CLI result remains historical for `1627ee4` after the
later backend inputs; it remains recorded for that commit.

[Entry-only child constructor assignment](docs/engineering/m2-struct-subreplace-source.md)
is now implemented at frontend `a24c0b1` on backend `9fa0180`. It reuses
constructor staging, then consecutive loads and one `SSUBREPLACE` (49) for an
exact nominal child path, without another owner, site, or extent. Version JSON
reports `struct_subrecord_constructor_assignment: true` under the unchanged
nested profile. The complete `--subreplace-source` invocation passed 36 native groups and
2,383 CLI cases per development/release profile without result reuse. The
[receipt](docs/evidence/m2-struct-subreplace-source-windows-20261027.json) records 105 input hashes,
compiler/artifact identities, commands and outcomes. Other CLI matrices, full
native suites, Linux, packaging, isolation and performance were not rerun.

Source [helper-local records](docs/engineering/m2-struct-function-source.md) are implemented at `98a4525` for ordinary scalar, wrapper-returning, and array-returning helpers. Constructor, copy, and subrecord-extraction paths use `ir::record_in` with the lowering function. Existing record forms run in callee frames under the shared sixteen sites and owners, 128-byte roots, sixteen-leaf staging, and 32 VM frames. Array-returning helpers drop local records in reverse mixed array-record order before `ARET`, preserving the returned array. Version JSON reports `struct_helper_locals: true`; opcodes, Fuel, and profile strings are unchanged.

Development and release each passed 48 native groups and 2,860 CLI cases, including 89 helper-local record cases. The native report was retained after correcting the aggregate expected count from 47 to 48; CLI matrices ran individually, including a fresh nested matrix after updating an obsolete root-replacement expectation. Release completed the `--function-source --profile release` aggregate. The [receipt](docs/evidence/m2-struct-function-source-windows-20261027.json) records 153 input hashes, compiler and artifact identities, and equal native identities across profiles. At `98a4525`, source record parameters/results and borrows were unavailable; [record parameters](docs/engineering/m2-struct-parameters-source.md) and a [bounded record-result subset](docs/engineering/m2-struct-result-source.md) now have successors, while record borrows remain unavailable. Full native suites, other struct/array matrices, Linux, packaging, DLL, isolation, and performance were not run.

The [record-parameter signature foundation](docs/engineering/m2-struct-parameter-signatures.md) recognizes bare nominal parameter types and stores each record ID separately from scalar tags and array lengths. The bounded signature table adds 128 bytes. Its rejection before IR, array catalog preparation, and body lowering was the source gate at that checkpoint; the [source parameter successor](docs/engineering/m2-struct-parameters-source.md) removes it. The historical signature evidence does not establish executable source record calls. Record results now have a separate [bounded source successor](docs/engineering/m2-struct-result-source.md); record borrows remain unavailable. That increment added no opcode, Fuel charge, profile, or version capability.

Development and release each passed 16 native groups and 2,226 CLI cases: 88 signature-gate, 89 helper-record, 80 array-parameter, and 1,969 M1 cases. Development ran individual commands; release completed `--parameter-signatures --profile release`. The [receipt](docs/evidence/m2-struct-parameter-signatures-windows-20261027.json) records compiler/artifact identities, 181 input hashes, and equal native identities across profiles. This is focused signature verification; full native/array suites, M0, Linux, isolation, DLL, packaging, allocation instrumentation, and performance were not run.

The private [record-parameter IR foundation](docs/engineering/m2-struct-parameters-ir.md) adds immutable callee-owned record sites and 128 zero-tag parameter placeholders. CALL arguments distinguish scalar registers, array sites, and record sites; record arguments require exact nominal identity, caller ownership, liveness, and an immutable source or explicit snapshot. Parameter lifetimes occupy bits 16..31, participate in joins/backedges, and must be dropped before scalar or array returns. Its initial VM availability gate is superseded by the metered record-call successor below, and its source-gate claim is superseded by the current source parameter lowering.

The complete `--parameter-ir` aggregate passed 28 native groups (7 new record-parameter, 9 array-call, 6 record function-IR, 6 source signature) and 2,226 CLI cases per development/release profile without result reuse. The [receipt](docs/evidence/m2-struct-parameters-ir-windows-20261027.json) records 182 input hashes, compiler/artifact identities, commands and outcomes. Matching native identities, all input hashes, and the current compiler/release binary were rechecked before archival. Implementation: `9b43e0d`. Full native suites, other CLI matrices, M0, Linux, packaging, DLL, isolation, allocation instrumentation and performance were not run.

The private [mixed argument-copy foundation](docs/engineering/m2-call-argument-copies.md) now stages 0..8 array/record arguments as one transaction. It checks every source against the original owner table, normalizes record padding, validates nested bools, and admits all owner/payload reservations before publishing bytes or tokens. Failed batches preserve all backing bytes and owner metadata. That storage-only increment changed no VM gate, source grammar, Fuel or capabilities; the VM integration is described below.

The complete `--call-copies` aggregate passed 70 native groups (9 new, 61 affected) per development/release profile without result reuse. The [receipt](docs/evidence/m2-call-argument-copies-windows-20261027.json) records 62 input hashes and matching native identities. All inputs, compiler and unchanged SDK identities were rechecked before archival. No CLI build/matrix, full native suite, M0, Linux, packaging, DLL, isolation, allocation instrumentation or performance measurement was run. Earlier receipts remain historical for changed owner/storage, root-lock and harness inputs.

The [private record-call VM](docs/engineering/m2-struct-call-vm.md) executes verified record-parameter IR through one mixed array/record copy transaction. It prepays the complete CALL before frame admission or payload/token changes, binds aggregate tokens, then publishes scalar arguments and the child return frame. Array-only/scalar-only prices are unchanged; record calls add 2,048 batch Fuel plus 43,008 per record and existing array work. The kind 11 VM gate is removed. That slice's statement that source record parameters remained rejected is historical and superseded by the current source lowering; opcodes, other charges, profiles and version capabilities are unchanged.

Implementation: `97bf1e2`. Development and release each passed 47 unique native groups in two separate invocations: [core, 21 groups](docs/evidence/m2-struct-call-vm-core-windows-20261027.json) followed by [regressions, 26 groups](docs/evidence/m2-struct-call-vm-regressions-windows-20261027.json). This is stepwise verification, not a single combined aggregate run. Both receipts have the same 58 input hashes, compiler and SDK identities, and disjoint test selections; all were rechecked before archival. No CLI build/matrix, full native suite, M0, Linux, isolation, DLL, packaging, allocation instrumentation or performance measurement was run. Earlier receipts remain historical for changed VM, root-lock, test and harness inputs.

Source [record parameters](docs/engineering/m2-struct-parameters-source.md) are implemented at `d0ca7e7` and verified in development and release. A call argument is one bare visible record binding with the exact formal nominal type; constructors, paths, casts, and aggregate expressions are rejected. Mutable inputs receive an anonymous `SCOPY` capture before later arguments evaluate. Record sites are predeclared after the catalog scan and bound by owning function plus record-formal ordinal within the 16 static sites, with no extra 128-byte signature site map. The callee formal is immutable and by value. Record results were unavailable at that checkpoint and now have a [bounded source successor](docs/engineering/m2-struct-result-source.md); record borrows, `ref`, and `var` parameters remain unavailable.

The source slice reuses the existing record-aware `array_source::release_from` and array-result finisher. Those paths already supported record drops, so no new cleanup behavior is claimed. A scalar return drops every visible record formal before `RET`; an array return preserves the selected array result and drops all other visible records before `ARET`. Source record values were never returned at this checkpoint; the result successor adds a separate bare-name `SRET` finisher.

Development and release each passed 51 unique native groups and 2,318 CLI cases. The [core receipt](docs/evidence/m2-struct-parameters-source-core-windows-20261028.json) records 14 native groups and 180 CLI cases; the [regression receipt](docs/evidence/m2-struct-parameters-source-regressions-windows-20261028.json) records 37 native groups and 2,138 CLI cases. The CLI selections comprise 114 source parameter, 66 signature, 80 array parameter, 89 helper-local record and 1,969 M1 cases per profile. These are two separate phase runs with disjoint native selections, matching profiles, and identical 206 input hashes, compiler and SDK identities; all inputs were rechecked before archival. Native stress tests use 16,000,000 Fuel; the CLI retains its 1,000,000 ceiling, with four costly fixtures expected to pass `check` and report `fuel` on `run`. Other native/CLI matrices, M0, Linux, isolation, DLL, packaging, allocation instrumentation and performance were not run.

Development and release each passed 22 native groups and 2,317 CLI cases. The [Windows receipt](docs/evidence/m2-struct-result-signatures-windows-20261028.json) records the original baseline, executed commands, compiler/SDK and CLI identities, input hashes, and outcomes. The native selection comprises 6 new record-result, 6 record-formal, 6 array-result and 4 scalar-function groups. CLI coverage comprises 72 new record-result, 66 record-formal, 114 source record-parameter, 96 array-result and 1,969 M1 cases per profile. All 209 input hashes, the compiler, SDK and final release CLI were checked before archival. Full native suites, other CLI matrices, M0, Linux, isolation, DLL, packaging, allocation instrumentation and performance were not run.

The [private record-result IR/verifier](docs/engineering/m2-struct-results-ir.md) adds a `u8[16]` `record_results` table, `SRET` (50), and record CALL destinations at `144 + site`. Metadata requires a non-entry function with zero `return_types` and `array_results`; SRET requires the sole live exact-nominal callee record. The existing dense argument schema is unchanged. At `dc1574b`, a verified program with record-result metadata reported kind 11 at offset 0 before Fuel or payload work, and malformed IR still reported kind 5 first. That slice added no source return, owner transfer, Fuel, profile, or version capability. Its kind 11 gate is historical and superseded by the [record-result VM successor](docs/engineering/m2-struct-result-vm.md).

The private record-result VM now executes verified `SRET` (50) through a 42,113-Fuel prepayment. It checks bounds, exact nominal metadata, an empty parent destination, every child array token, every other child record token, owner generation and metadata, and the complete planned record through a 128-byte scratch snapshot. Validation covers every scalar leaf, including nested canonical bools, without writing payload. Success clears the child token and publishes the same token in the caller; owner descriptors, arena order, generations, and payload stay unchanged. The VM handles `SRET` before generic record dispatch and publishes the return frame and PC only after success. Development and release each passed 34 native groups and 2,317 CLI cases. See the [Windows receipt](docs/evidence/m2-struct-result-vm-windows-20261028.json).

The record-result IR slice's evidence remains 39 unique native groups and 2,317 CLI cases per profile. The [core receipt](docs/evidence/m2-struct-results-ir-core-windows-20261028.json) records 21 native groups (8 new record-result, 6 array-result, 7 record-parameter), CLI builds and all 2,317 cases; the [regression receipt](docs/evidence/m2-struct-results-ir-regressions-windows-20261028.json) records 18 native-only groups (6 array-result VM, 8 record-call VM, 4 scalar-function), with no build or CLI rerun. CLI coverage is 72 record-result signature, 66 record-formal signature, 114 source record-parameter, 96 array-result signature and 1,969 M1 cases per profile. These were two separate phase invocations across implementation commit `dc1574b`, with disjoint native selections and matching 212 input hashes, compiler and SDK identities. All inputs and the final release CLI were rechecked before archival. Full native/CLI suites, M0, Linux, isolation, DLL, packaging, allocation instrumentation and performance were not run.

The [bounded source record-result successor](docs/engineering/m2-struct-result-source.md)
is verified in development and release at implementation `bb401a4` with tooling
`78a1fb4`. A bare visible exact-nominal `return name;` and an exact-nominal
`let`/`var` call initializer now lower through CALL at `144 + site` and `SRET`
(50). Before bodies, result anchors reuse a matching nominal formal or reserve a
dead function-owned record site. The internal record-result context is `255`;
`return_types` stays zero. The finisher drops other visible records and arrays in
reverse mixed lexical order before `SRET`. Development and release each passed 14
native groups and 2,438 CLI cases. The [Windows receipt](docs/evidence/m2-struct-result-source-windows-20261028.json)
records 219 rechecked input hashes, matching native identities, compiler/SDK and
artifact identities, commands, outcomes, and repair provenance.

The core aggregate ran first. One result-signature CLI checker then showed a
metadata-only defect: its `for source, kind` loop overwrote the global `kind`
label and emitted `browniec.m2-4-cli/v1` even though all 70 checks passed. After
the aggregate, the checker renamed that loop variable to `error_kind`. The 70
result-signature cases were rerun for each profile against the retained,
hash-checked binaries; sources, exits, result JSON, and version output matched.
Native groups, builds, and the other CLI selections were not rerun. The receipt
records this as a focused stepwise repair, not one unchanged aggregate run.

The [record layout dependency refactor](docs/engineering/struct-layout-traversal.md)
replaces repeated readiness passes with iterative DFS and preserves complete
metadata validation, checked layout arithmetic and conservative VM Fuel prices.
Development and release each passed 24 focused native groups and 166 source
record-result CLI cases. The [Windows receipt](docs/evidence/struct-layout-traversal-windows-20261028.json)
records the current input and compiler/artifact hashes. The dense fixture's
dependency-field count drops from 4,352 to 512 by loop analysis; elapsed-time
performance, full suites, Linux, M0, packaging and isolation were not measured or
rerun. Earlier receipts remain evidence for their original inputs.

The [copy-batch owner validation refactor](docs/engineering/call-owner-validation.md)
validates the original table once before preflight, while private per-argument
lookups retain token checks and record metadata validation. Public owner entry
points still validate the complete table. Development and release each passed
27 owner/copy native groups and 194 parameter CLI cases. The [Windows receipt](docs/evidence/call-owner-validation-windows-20261028.json)
records commands and exact input/compiler/SDK/artifact identities. Full suites,
Linux, M0, packaging, isolation and elapsed-time benchmarks were not run.

### Direct nominal record return calls

[Direct nominal record return calls](docs/engineering/m2-struct-return-calls.md)
are implemented at `c23e6e4` for a bounded source form. A
`return callee(...);` may return a nominal record when `callee` returns the exact
nominal type declared by the enclosing function and its name does not collide
with a visible local. The compiler reserves a dead function-owned destination
before argument evaluation, keeps the destination out of the local binding
table, and uses the shared CALL/SRET finisher to release other live arrays and
records before owner transfer.

Development and release each passed 18 native groups: six core groups and twelve
regression groups. The [Windows receipt](docs/evidence/m2-struct-return-calls-windows-20261028.json)
records the four separate phases, executed commands, compiler/SDK and artifact
identities, 196 matching rechecked input hashes, outcomes, and skips. Both CLI
artifact hashes were rechecked against retained binaries. The phase runs are not
one aggregate invocation.

Each profile also passed 505 CLI cases: 152 direct record-return, 166 named
result, 70 result-signature, and 117 direct array-return cases. Development core
was first run directly with `fairyc test --native --capture-output --json
--locked --file tests/m2/struct_return_calls.fy` before the harness was written.
The later harness run covers that phase in addition to the other three. The
native exact-form fixture establishes that the named and direct forwarding forms
produce identical IR and the same exact runtime boundary in a four-byte payload
arena: 171,728 Fuel succeeds and 171,727 fails. The prior named-result receipt
is historical for its changed compiler, fixture, and harness inputs. This focused
selection does not cover full native or CLI suites, M0, Linux, isolation, DLL,
packaging, allocation instrumentation, or performance.

### Direct nominal record constructor returns

[Direct nominal record constructor returns](docs/engineering/m2-struct-return-constructors.md)
are implemented at `0a7b539` and verified in development and release. A record-result
`return` whose next token is `{` after an identifier enters the constructor path.
`record_values::constructor` checks and consumes the exact nominal type name and
opening brace. The shared constructor helper evaluates fields from left to right
in declaration order, allowing nested constructors and existing exact-nominal
child binding or path staging. Only after all field expressions and the
terminator finish does the compiler allocate one immutable anonymous
function-owned site and emit `SINIT`. The shared `record_results::finish` path
then performs reverse mixed cleanup and emits `SRET`.

The deferred publication is the safety boundary for early exits. A nested return
inside a field expression has no pending record owner or constructor name to
clean up, and a `break` or `continue` also leaves before publication. On normal
completion, earlier locals and formals stay live through field evaluation and
`SINIT` and are released by the finisher. Transfer adds no payload extent, but
the constructor requires its result extent. A four-byte factory can therefore
fit a four-byte payload quota, while reconstructing a four-byte parameter keeps
the old formal copy and the new result live together until cleanup: eight
callee payload bytes, plus caller originals and any captures in the shared quota.

General return expressions, parenthesized constructor returns, general aggregate
arguments, parenthesized child calls, and call-result field selection remain
unsupported. Exact-nominal record calls in constructor child fields now have a
[successor contract](docs/engineering/m2-struct-child-calls.md); exact-nominal
subrecord paths and child call-result assignment also have successors below.
There is no new opcode, VM charge, profile, or version field.

The fixture at `tests/m2/struct_return_constructors.fy` has six native groups,
including eleven successful programs, eleven type rejections, and the
direct-versus-named IR and payload quota checks. The harness has separate
`--phase core|regressions` and `--profile development|release` selections. Core
selects the six new groups; regressions selects eight named source-result, six
direct return-call, and six result-signature groups. That is 26 native groups per
profile. The regression phase also runs 532 CLI cases per profile: 144
constructor-return, 152 direct return-call, 166 named source-result, and 70
result-signature cases. These are four separate phase/profile invocations, not one
aggregate run.

Development and release each passed all 26 native groups and 532 CLI cases.
The [Windows receipt](docs/evidence/m2-struct-return-constructors-windows-20261028.json)
records 199 matching rechecked input hashes, identical compiler/SDK identities
and both retained CLI hashes. Development core ran before the implementation
commit with the same source changes; the other three phases ran after it. Earlier receipts remain historical for their original compiler, fixture,
and harness inputs. The focused harness does not cover full native or CLI suites,
M0, Linux, isolation, DLL embedding, packaging, allocation instrumentation, or
performance.

### Record calls in constructor child fields

[Record calls in constructor child fields](docs/engineering/m2-struct-child-calls.md)
are implemented at `c4cd6ab` and verified in development and release. An
exact-nominal child field may now use a bare call,
such as `R { .p = make(args) }`. `compiler::record_child_call` reuses the exact
record-result destination and normal `call_value` argument evaluation. It then
emits `SREAD` and `STORE` for every returned scalar leaf through the shared
`struct_value_source::stage_part`, followed by `SDROP`, before any later field
or the parent's `SINIT`, `SREPLACE`, or `SSUBREPLACE`.

A new parent binding and the anonymous child destination are absent from the
local name table during argument evaluation. An existing replacement parent
stays visible and live; early-exit cleanup may drop it. Existing cleanup handles
early `return`, `?`, `break`, and `continue`; argument effects are not rolled
back. A pending constructor parent occupies no payload during the child call.
A live eight-byte replacement parent plus a four-byte child needs twelve bytes
before captures, formals, or other locals are counted. A fresh four-byte parent
and four-byte child have nonoverlapping lifetimes: four bytes succeeds and
three reports `array_limit`.

The shared `record_constructor` reaches this path from declarations, root and
child replacement, and direct constructor returns. Existing child binding and
path staging delegates to `stage_part` without an owner. Scalar calls are
unchanged. General aggregate arguments outside the exact-record-formal call position,
parenthesized child calls, and
call-result field selection remain unsupported. No opcode, VM rule, Fuel price,
profile, or version field changes.

The fixture at `tests/m2/struct_child_calls.fy` has six native groups with
fifteen successful and twelve type-rejection programs. It checks instruction
order, rejects a missing `SDROP` mutation, and exercises the four/three-byte
quota boundary. The new CLI matrix has 154
cases: 27 fixture programs through `check` and `run`, 48 scalar-boundary programs
through both commands, and two repeated-assignment boundaries through both.
The native selection is 23 groups per profile: six new, five child-path, six
constructor-return, and six child-call-assignment regressions. The regression
CLI totals 529 cases: 154 new, 83 child path, 144 constructor return, and 148
child call-assignment.

Development and release each passed all 23 native groups (6 core,
17 regressions) and 529 CLI cases (154 + 83 + 144 + 148) in four separate phase
invocations. Development core ran before implementation commit
`c4cd6ab4a317aedfe46af9266b10eee9de30a9e3` with the same implementation files
uncommitted; development regressions, release core, and release regressions
ran after it. All four phases rechecked the same 211 raw input hashes before
final formatting, with identical compiler/SDK identities and confirmed hashes
for both retained executables.

After all four phases, removing sixteen spaces from otherwise empty checker
line 63 was validated as an exact reversible byte change with an identical
Python AST, recorded in `postVerificationFormatting` with verified/current
hashes; product tests were not rerun.

The [Windows receipt](docs/evidence/m2-struct-child-calls-windows-20261028.json)
archives all four phases. This focused selection does not cover
full native or CLI suites, M0, Linux, isolation, DLL embedding, packaging,
allocation instrumentation, or performance.

### Exact-nominal subrecord return paths

[Exact-nominal subrecord return paths](docs/engineering/m2-struct-return-paths.md)
are implemented at `d4aa643` and verified in development and release. A bare
`return outer.child;` returns an independent exact-nominal record copy; deep
paths resolve to a depth-first leaf range. `record_values::extracted` emits one
`SREAD` per consecutive leaf into consecutive registers, allocates one
immutable anonymous site, and emits one `SINIT`. The source remains live through
creation and initialization: there is no staging store/load pair, `SCOPY`, or
temporary owner. `record_results::finish` then drops other mixed arrays and
records in reverse lexical order and emits `SRET`.

A four-byte source record and its four-byte extracted result require eight
payload bytes together; seven bytes fail. Existing `SREAD`, `SINIT`, and
`SRET` Fuel charges apply. No opcode, charge, profile string, or version field
changes. Record borrows, general or parenthesized return expressions, and
`call().child` returns remain unsupported.

The fixture has six native groups: 12 positive programs, 12 negative programs,
direct-versus-named IR equivalence, and the payload boundary. Core selects six
new groups. Regressions select 19 (5 extract, 8 named result, 6 call
assignment), for 25 native groups per profile. The regression phase runs 579 CLI
cases per profile (148 return-path, 117 extract, 166 named result, 148 call
assignment). Development and release each passed all 25 native groups and 579
CLI cases in four separate phase invocations, with 205 identical inputs
rechecked across them. Development core ran before `d4aa643` with its
implementation files uncommitted; the other three phases ran after it. Earlier
receipts remain historical for their original inputs. Full suites, M0, Linux,
isolation, DLL, packaging, allocation instrumentation, and performance remain
outside this selection.

M3 must use a fake in-memory typed host adapter without live keys or network services.
M4 requires real Windows AppContainer, Job, bounded IPC, I/O leases, and the broker
publication barrier. Compile untrusted source only inside the restricted worker.
M5 requires actual DLL export/call, clean-machine packaging, and full metrics.

### Record call-result assignment

Implemented at `0a6a759`, `root = callee(...);` accepts an exact-nominal result
for an existing mutable root in ordinary function statements and statement-bearing
value arms. The destination stays live while arguments and CALL execute. Normal
capture cleanup precedes `SASSIGN` and `SDROP` of the anonymous result. Early
returns, propagation and loop transfers never drop a pending result. Parenthesized
RHS calls and for-header aggregate writes remain rejected.
The [child call-assignment successor](docs/engineering/m2-struct-child-call-assignment.md)
now supports exact-nominal child paths; for-header aggregate writes and
parenthesized RHS calls remain rejected.

The [contract](docs/engineering/m2-struct-call-assignment.md) and
[receipt](docs/evidence/m2-struct-call-assignment-windows-20261028.json) track
passed development/release verification: six new native groups plus 24 regressions, and 725 CLI
cases per profile (148 assignment, 144 constructor-return, 166 named-result,
152 direct-return and 115 array call-assignment). Core/regression and development/
release selections are separate invocations. Earlier receipts remain historical
for their original inputs. Full suites, M0, Linux, isolation, DLL, packaging,
allocation instrumentation and performance are outside this selection.

The four phases share 202 matching rechecked input hashes and the same compiler/
SDK identities. Both CLI hashes match retained executables. Development core ran
before implementation commit `0a6a759` with the same implementation files in the
working tree; the other phases ran after that commit.

### Child record call-result assignment

[Exact-nominal child call-result assignment](docs/engineering/m2-struct-child-call-assignment.md)
is implemented at `63be9e5`. The shared `compiler::record_call_assignment`
handles both a mutable root and a mutable exact-nominal child path. It reserves
a dead anonymous result site before argument evaluation, uses the existing
left-to-right call path, and emits capture cleanup after CALL. A child destination
then uses `SSUBASSIGN` (47) with source leaf zero and `SDROP`; the destination
root and owner stay live, neighboring bytes stay in place, and the returned
temporary is released.

Early returns, `?`, `break`, and `continue` cannot drop an unpublished
result because the temporary is absent from locals. Arguments can mutate the
destination root before the normal assignment, and those changes are not
rolled back. The existing `SSUBASSIGN` charge is 131,072 Fuel. No opcode, VM
rule, Fuel price, profile, or version field changes.

The fixture has six native groups with twelve successful and twelve negative
programs; the negatives comprise eleven type errors and one syntax error for
`make().p`. It covers deep paths, neighbor preservation, scalar extrema,
mutable argument effects, early transfers, inner-loop captures, repeated
assignment, IR equivalence to an explicit scoped temporary and child copy, the
eight-versus-seven payload boundary for `struct R { P p; }` plus a returned
`P`, and verifier corruption that removes `SDROP` or corrupts the target
leaf.

Development passed all 26 native groups (6 core, 20 regressions) and all 575 CLI
cases (148 new, 148 root, 131 atomic subassignment, 148 return paths). The
development artifact was retained, and 208 inputs stayed unchanged. The initial
core attempt passed five groups and failed the trailing-field case because the
fixture expected a type error where the parser reported syntax. The fixture-only
repair changed that expectation; no production code changed, and the six-group
core was fully rerun without result reuse.

Development and release each passed 26 native groups (6 core, 20 regressions)
and 575 CLI cases in four separate phase invocations. All 208 input hashes
matched; compiler and SDK identities matched, and the retained development and
release executable hashes were confirmed. Development core ran before
`63be9e5` with the implementation files uncommitted; the other three phases ran
after it. The [Windows receipt](docs/evidence/m2-struct-child-call-assignment-windows-20261028.json)
records the provenance, commands, identities, and outcomes.

## M2 record call results as arguments

Implemented at `7671f25`; development and release each passed 29 native groups
(7 new and 22 regressions) and 588 CLI cases (154 new, 114 source parameters,
166 source results, 154 constructor child calls).

The [source contract](docs/engineering/m2-struct-result-arguments.md) covers
bare exact-nominal result calls used as record arguments, nested calls,
array/wrapper-returning consumers, evaluation before later argument effects,
and mixed capture cleanup on normal and early exits. The native fixture checks
byte-for-byte IR equivalence to a named temporary, missing-drop verifier
rejection, and the eight-versus-seven payload boundary. No opcode, VM, Fuel,
profile or version-field change is involved.

The four focused phases share 214 tracked input identities. Development core
ran from baseline `7f758e4` with the implementation uncommitted; the remaining
phases used `7671f25`. The
[Windows receipt](docs/evidence/m2-struct-result-arguments-windows-20261028.json)
retains commands, input and compiler/SDK identities, outcomes and both CLI
binary hashes, all rechecked before archival. Prior receipts remain historical for their original inputs.

Full native/CLI suites, M0, Linux, isolation, DLL embedding, packaging,
allocation instrumentation and elapsed-time performance are outside this
focused verification.

## M2 subrecord paths as arguments

Implemented at `9650f12` and verified in development and release, each with
27 native groups and 570 CLI cases. Both combined invocations rechecked the
same 217 inputs, compiler and SDK identities, and retained CLI binary hashes. The
[source contract](docs/engineering/m2-struct-path-arguments.md) covers bare
exact-nominal subrecord paths used as record arguments. Consecutive SREAD values
feed SINIT before the anonymous capture becomes visible to cleanup; later
argument effects cannot change the captured value. Root, snapshot, and formal
are live together: twelve payload bytes pass for three four-byte records,
eleven reports array_limit. Source-site and shared-owner budgets are unchanged.

The focused harness selects 27 native groups per profile: six new path-argument,
seven result-argument, eight source-parameter, and six subrecord-return groups.
The CLI selections total 570 cases: 154 new, 154 result-argument, 114 source
parameter, and 148 subrecord-return cases. Development and release use separate
combined invocations. Commands, matching input/compiler/SDK identities, native
outcomes and both CLI hashes are retained in the
[Windows receipt](docs/evidence/m2-struct-path-arguments-windows-20261028.json).
Previous receipts remain historical for their original inputs.

Full native/CLI suites, M0, Linux, isolation, DLL embedding, packaging, allocation
instrumentation and elapsed-time performance are outside this focused selection.

## M2 record constructors as arguments

Implemented at `bd9db83` and verified in development and release, each with
26 native groups and 874 CLI cases. Both combined invocations rechecked the
same 220 input hashes and matching compiler/SDK identities. The
[source contract](docs/engineering/m2-struct-constructor-arguments.md) covers a
bare exact-nominal constructor used as a record argument. Fields stage before
LOAD/SINIT and anonymous capture publication. A four-byte argument and formal
need eight payload bytes; seven reports array_limit. An early return during a
pending scalar field needs zero payload bytes; a child call result can stage
and drop within four bytes before an early return skips its pending parent.

The combined harness selects 26 native groups per profile: six new, eight source
parameter, six constructor-return, and six constructor child-call groups.
The 874 CLI cases comprise 154 new, 114 source parameter, 154 result-argument,
154 path-argument, 144 constructor-return, and 154 constructor child-call cases.
Legacy direct-constructor rejections now reject parenthesized constructors;
all affected CLI selections passed before the native harness began.
The [Windows receipt](docs/evidence/m2-struct-constructor-arguments-windows-20261028.json)
retains commands, input/compiler/SDK identities, both profile outcomes and
retained executable hashes. Previous receipts remain historical for their inputs.

Full native/CLI suites, M0, Linux, isolation, DLL embedding, packaging, allocation
instrumentation and elapsed-time performance are outside this focused selection.

## M2 array call results as arguments

Implemented at `03795b9602eaa160e633d750a91c98743b23dc97` and verified in development and release.
Both combined invocations rechecked 223 identical input hashes and matching
compiler/SDK identities. The
[source contract](docs/engineering/m2-array-result-arguments.md) covers a bare
exact-shape array-result call as an array argument. The destination remains
unnamed until CALL completion and delimiter validation. Existing mixed capture
cleanup handles normal calls, early scalar/array returns, question-mark exits,
and loop transfers. No opcode, VM, Fuel price, profile, or version-field change.

Each profile passed 29 native groups and 507 CLI cases:
six new, eight array-parameter, eight array-result, and seven record-result
argument groups; 154 new, 80 array-parameter, 119 array-result, and 154
record-result argument CLI cases. The native fixture checks IR equality with a
named temporary, missing-ADROP verifier rejection, an eight-versus-seven payload
boundary, and zero payload when a nested argument returns before the result CALL.

Development and release ran as separate combined profile invocations. The
[Windows receipt](docs/evidence/m2-array-result-arguments-windows-20261028.json)
retains commands, matching input/compiler/SDK identities, native outcomes,
and retained executable hashes. Older receipts remain historical for their inputs.
The formerly rejected bare array-call argument in the record-result fixture now
uses a parenthesized array call; the modified CLI matrix passed before native checks.

Full native/CLI suites, M0, Linux, isolation, DLL embedding, packaging, allocation
instrumentation and elapsed-time performance are outside this focused selection.

## M2 repeated array literals as arguments

Implemented at `ea6854f1e97cb6c2c6f85cdeee44d1800e078497` and verified in development and release.
The two combined invocations rechecked 226 identical input hashes and matching
compiler/SDK identities. See the [Windows receipt](docs/evidence/m2-array-literal-arguments-windows-20261028.json). See the
[source contract](docs/engineering/m2-array-literal-arguments.md) for single filler
evaluation, delayed owner publication, mixed cleanup and exact shape rules.
Each profile passed 20 native groups (6 new, 8 array-parameter, 6
array-result-argument) and 344 CLI cases (110 new, 80 array-parameter, 154
array-result-argument) per development/release profile. Full suites, M0, Linux,
isolation, DLL, packaging, allocation instrumentation and performance are excluded.

## M2 direct array call-result reads

Implemented at `b8220890cb2c7a7aed6579c35c572e69ee43cc2a` and verified in development and release.
Both invocations rechecked 229 identical input hashes and matching compiler/SDK
identities. See the [Windows receipt](docs/evidence/m2-array-call-reads-windows-20261028.json). See the
[source contract](docs/engineering/m2-array-call-reads.md) for evaluation order,
result lifetime, index-expression cleanup and effectful length queries.
Each profile passed 18 native groups (4 new, 8 source-array-result, 6
literal-argument) and 335 CLI cases (106 new, 119 source-array-result, 110
literal-argument) per profile. Full suites, M0, Linux, isolation, DLL, packaging,
allocation instrumentation and performance are excluded.

## M2 direct record call-result scalar reads

Implemented at `aee98856f2890f7fafe2c657712c1cadbff8250b` and verified in development and release.
Both invocations rechecked 232 identical input hashes and matching compiler/SDK
identities. See the [Windows receipt](docs/evidence/m2-struct-call-reads-windows-20261028.json). See the
[source contract](docs/engineering/m2-struct-call-reads.md) for exact nominal
results, existing scalar field-path resolution and immediate root release.
Each profile passed 16 native groups (4 new, 8 source-record-result, 4
array-read) and 374 CLI cases (102 new, 166 source-record-result, 106 array-read)
per profile. Full suites, M0, Linux, isolation, DLL, packaging, allocation
instrumentation and performance are excluded.

## M2 returned subrecords as arguments

Implemented at `7284da8c98f21500af44a2d97537497a8604cfb5` and verified in development and release.
Both invocations rechecked 235 identical input hashes and matching compiler/SDK
identities. See the [Windows receipt](docs/evidence/m2-struct-call-path-arguments-windows-20261028.json). See the
[source contract](docs/engineering/m2-struct-call-path-arguments.md) for exact
nominal extraction, root release before child creation and mixed cleanup.
Each profile passed 17 native groups (4 new, 6 named-path-argument, 7
record-result-argument) and 410 CLI cases (102 new, 154 named-path-argument, 154
record-result-argument) per profile. Full suites, M0, Linux, isolation, DLL,
packaging, allocation instrumentation and performance are excluded.

## Review obligations

Three reviewed counterexamples must remain explicit acceptance tests:

1. Before cancellation, broker messages must obey the protocol phase. Reject the
   illegal sequence RESULT, HOST_REQUEST, exit 0, EOF. After cancellation, only
   bounded legitimate late messages may be drained, without adapter dispatch or
   output publication.
2. Structural depth, tagged wrapper depth, and total traversal budget are tested
   independently. A 16-level struct accepted alone must not become invalid only
   because it is wrapped twice in Option.
3. Buffer growth computes a rounded preferred candidate, then retries the minimum
   rounded requirement when that candidate exceeds any applicable reservation
   ceiling, while still reserving old plus new peak and owner metadata.

## Reporting and release

Every final report must list executed checks, actual results, skipped checks and
reasons, artifact/toolchain identity, and remaining risk. Acceptance of a design does
not mean implementation. Release evidence must be tied to the shipped binary and its
supported profile.

## Returned-subrecord declaration initializers

Implemented at `e38f00ac92a7729efa8417982a8f096b0145838d` and verified in development and release.
Both invocations rechecked 238 identical input hashes and matching compiler/SDK
identities. See the [Windows receipt](docs/evidence/m2-struct-call-path-declarations-windows-20261028.json).
`let Point p = make().child;` and `var` resolve an exact-nominal child, snapshot
its scalar leaves, drop the anonymous root, then create an independent child.
The destination name is published only after CALL and path/delimiter validation.
Bare whole-result declarations retain direct ownership transfer. No opcode, VM,
Fuel price, profile or version capability changes.

Each profile passed 22 native groups (5 new, 5 named
extraction, 8 record-result source, 4 returned-subrecord arguments) and 537 CLI
cases (152 new, 117 extraction, 166 result source, 102 returned-subrecord
arguments). Run `python -B tools/verify-m2-struct-call-path-declarations.py
--profile development` and repeat with `--profile release`.
See [the source contract](docs/engineering/m2-struct-call-path-declarations.md).
Full suites, M0, Linux, isolation, DLL embedding, packaging, allocation
instrumentation and elapsed-time performance are outside this slice. Previous
receipts remain historical for their original inputs.

## Returned-subrecord assignment values

Implemented at `297116966cfedd0ed2eed8c93c0ef522da0ed1fd` and verified in development and release.
Both invocations rechecked 241 identical input hashes and matching compiler/SDK
identities. See the [Windows receipt](docs/evidence/m2-struct-call-path-assignment-windows-20261028.json).
Each profile passed 16 native groups and 440 CLI cases per development
and release profile: four new returned-subrecord assignment groups, six root
call-assignment regressions, and six child call-assignment regressions. The CLI
selection is 144 new cases plus 148 root-assignment and 148 child-assignment cases.


Run `python -B tools/verify-m2-struct-call-path-assignment.py --profile development`
and repeat with `--profile release`. Full suites, M0, Linux, isolation, DLL
embedding, packaging, allocation instrumentation, and elapsed-time performance are
outside this focused selection. Earlier receipts remain historical for their
original inputs.

## Returned-subrecord direct returns

Implemented at `c78930046a330cc940be20bfcfd4c5350047cbc5` and verified in development and release.
Both invocations rechecked 244 identical input hashes and matching compiler/SDK
identities. See the [Windows receipt](docs/evidence/m2-struct-call-path-returns-windows-20261028.json).
`return make().child;` resolves the declared exact nominal result, snapshots
its leaves, drops the unnamed returned root, then creates the child. Existing
reverse mixed cleanup precedes SRET. Bare whole-call return transfer is unchanged.
No opcode, VM, Fuel price, profile or version changes.

Each profile passed 16 native groups (4 new, 6 named return paths,
6 bare return calls) and 444 CLI cases (144 new, 148 named paths, 152 bare calls).
Run `python -B tools/verify-m2-struct-call-path-returns.py --profile development`
and repeat with `--profile release`. See [the source contract](docs/engineering/m2-struct-call-path-returns.md).
Full suites, M0, Linux, isolation, DLL embedding, packaging, allocation
instrumentation and elapsed-time performance are outside this focused selection.
Earlier receipts remain historical for their original inputs.

## Returned-subrecord constructor fields

Implemented at `c0d621745cd88b0de30e9c8a727e99e87dbc946e` and verified in development and release.
Both invocations rechecked 247 identical input hashes and matching compiler/SDK
identities. See the [Windows receipt](docs/evidence/m2-struct-child-call-paths-windows-20261028.json).
`Box { .child = make().child }` resolves the exact-nominal endpoint and stores
only its scalar leaves in existing parent staging slots. The returned root is
released before later fields; no independent source child is created. Pending
parents stay unnamed and dead; replacement destinations remain live until the
existing atomic overwrite. No opcode, VM, Fuel, profile or version change.

Each profile passed 16 native groups (4 new, 6 bare
child calls, 6 constructor returns) and 442 CLI cases (144 new, 154 bare child
calls, 144 constructor returns). Run `python -B tools/verify-m2-struct-child-call-paths.py
--profile development` and repeat with `--profile release`.
See [the source contract](docs/engineering/m2-struct-child-call-paths.md).
Full suites, M0, Linux, isolation, DLL embedding, packaging, allocation
instrumentation and elapsed-time performance are outside this focused selection.
Earlier receipts remain historical for their original inputs.

## Private Buffer growth admission

Implemented at `3f99138e98f9fc4779f70efa47bab6956fae756a` and verified in development and release.
Both invocations rechecked 250 identical input hashes and matching compiler/SDK
identities. See the [Windows receipt](docs/evidence/m2-buffer-growth-windows-20261028.json).
This foundation plans 64-byte-rounded capacities and reserves old-plus-new
payload and both logical 64-byte owner records. Object, Instance and Engine
ceilings each permit minimum-capacity fallback; allocator OOM is separate.
Exact pending snapshots are revalidated before commit/cancel arithmetic.
The trusted caller must publish/drop allocations in the documented order.
No allocation, byte copying, owner-token checks, guest Buffer syntax or VM
integration is supplied by this accounting-only increment.

Each profile passed 8 native groups and 8 CLI sentinels. CLI sentinels exercise unchanged scalar/array/record behavior and
continued rejection of Buffer syntax, not Buffer execution.
Run `python -B tools/verify-m2-buffer-growth.py --profile development` and repeat
with `--profile release`. See [the foundation](docs/engineering/m2-buffer-growth.md).
Full suites, M0, Linux, isolation, DLL embedding, packaging, allocation
instrumentation and elapsed-time performance are outside this focused selection.
Previous receipts remain historical for their original inputs.

## Private native Buffer storage

Verified in development and release: each passed 15 native groups (7 storage
plus 8 admission) and 8 CLI sentinels. Both invocations rechecked 253 identical
inputs and compiler/SDK identities. See the
[Windows receipt](docs/evidence/m2-buffer-storage-windows-20261028.json).
`buffer_storage::prepare_growth` reserves old-plus-new payload/owner charges,
allocates an exact-capacity owning native Buffer, and copies initialized bytes.
The original root remains live until the caller replaces it and commits.
Discarded replacements must be dropped before cancellation. Preparation failures
cancel after helper cleanup; quota/overflow/state/no-growth failures precede allocation.

The native groups exercise real allocation, copying, owning-root replacement,
explicit commit, abandonment/cancellation and data preservation. CLI sentinels
cover unchanged scalar/array/record behavior and continued Buffer syntax rejection.
Run `python -B tools/verify-m2-buffer-storage.py --profile development` and repeat
with `--profile release`. See [the storage contract](docs/engineering/m2-buffer-storage.md).
Full suites, M0, Linux, isolation, DLL embedding, packaging, allocator-failure
injection, allocation instrumentation and elapsed-time performance are not included.
Earlier receipts remain historical evidence for their original inputs.

## Private Buffer owner descriptors

Verified in development and release: each passed 23 native groups and 8 CLI
sentinels. Both invocations rechecked 256 identical inputs and compiler/SDK
identities. See the [Windows receipt](docs/evidence/m2-buffer-owners-windows-20261028.json).
A fixed table of 16 private descriptors validates slot/generation identity before
native backing metadata or payload access. Read/write require exact initialized
length and capacity plus index bounds. Release clears metadata and advances the
generation; MAX retires the slot at zero. This does not own native roots or charge
the descriptor table to an Instance. The caller supplies the correct table/root.

The verified selection is 8 descriptor groups, 7 native storage groups and
8 growth groups, plus 8 CLI compatibility/syntax-gate sentinels per profile.
Run `python -B tools/verify-m2-buffer-owners.py --profile development` and repeat
with `--profile release`. See [the contract](docs/engineering/m2-buffer-owners.md).
Full suites, M0, Linux, isolation, DLL embedding, packaging, allocator-failure
injection, allocation instrumentation and elapsed-time performance are not included.
Earlier receipts remain historical evidence for their original inputs.

## Private Buffer replacement transactions

Verified in development and release: each passed 31 native groups and 8 CLI
sentinels. Both invocations rechecked 259 identical inputs and compiler/SDK
identities. See the [Windows receipt](docs/evidence/m2-buffer-replacement-windows-20261029.json).
Preparation checks identity, native metadata and generation headroom before
reserving and copying. It snapshots all 16 descriptors and every ledger field.
Commit rechecks both snapshots and published capacity/length before advancing
the same slot generation and finishing accounting. Cancel retains old tokens.
Root publication/drop ordering and correct native root association remain caller
obligations; this does not make native root publication atomic with completion.

The verified selection is 8 replacement groups plus the existing 23 descriptor,
storage and admission groups, and 8 CLI compatibility/syntax-gate sentinels.
Run `python -B tools/verify-m2-buffer-replacement.py --profile development` and
repeat with `--profile release`. See [the contract](docs/engineering/m2-buffer-replacement.md).
Full suites, M0, Linux, isolation, DLL embedding, packaging, allocator-failure
injection, allocation instrumentation and elapsed-time performance are not included.
Earlier receipts remain historical evidence for their original inputs.

## Native Buffer allocator-failure probe

Development and release each passed 5 native executable scenarios: normal minimum
and preferred growth, abandoned replacement cancellation, minimum allocation OOM,
and preferred allocation OOM. Both OOM cases require Allocation to reach the
caller before an explicit retry, with old data/token retained, all pending fields
cleared, usage restored, and observed peaks retained. Retry commits the expected
capacity and next token generation. Every process reports zero live allocations
at the instrumented FY system-heap seam after native scope cleanup.

Run `python -B tools/verify-m2-buffer-failure.py` (Windows MSVC). The standalone
project builds byte-identical copies of the four production Buffer modules with
a test-only forced-include allocator header. Root sources and fairy.lock are
unchanged. The archive rechecks 11 selected inputs, 5 generated source files,
the generated SDK lock and both retained instrumented executables. See the
[contract](docs/engineering/m2-buffer-failure.md) and
[Windows receipt](docs/evidence/m2-buffer-failure-windows-20261029.json).

This is focused native allocator evidence, not new guest Buffer/CLI support,
whole-process leak proof, or a full M0/native/CLI regression result.
Provider inconsistency injection, Linux, isolation, DLL embedding, packaging and
elapsed-time performance were not run. Earlier receipts retain their original inputs.

## Native Buffer append within admitted capacity

Development and release each passed 9 native executable scenarios: 4 append cases
and the 5 allocator scenarios. Nonempty append advances initialized length and
generation in the existing slot. Empty append preserves the token. Capacity,
current usage, peaks and all pending ledger fields stay unchanged. Capacity,
identity, native metadata, exhausted generation, pending/corrupt accounting and
policy-limit rejections are checked before calling SDK append.

Run `python -B tools/verify-m2-buffer-failure.py`. The expanded probe builds
byte-identical copies of 5 production modules and reports allocator schema v2.
Each append scenario reports exactly 1 allocation attempt for initial creation,
1 final free and 0 live allocations; append causes no extra FY heap allocations.
The five prior minimum/preferred/abandon/OOM cases remain selected, now with total
attempt/free counts checked. The archive rechecks 12 inputs, 6 generated sources,
the generated SDK lock and both instrumented executable hashes. See the
[contract](docs/engineering/m2-buffer-append.md) and
[Windows receipt](docs/evidence/m2-buffer-append-windows-20261029.json).

This is private native API evidence. Guest Buffer syntax/VM ownership, grow-and-
append as one transaction, Provider inconsistency injection, full M0/native/CLI
suites, Linux, isolation, DLL embedding, packaging and elapsed-time performance
remain outside this check. Earlier receipts retain their original inputs.

## Native Buffer close accounting

Development and release each passed 13 native executable scenarios: 4 close cases
and 9 append/allocator regressions. Begin checks token/native metadata and clean
accounting, invalidates the token and retains the entire charge. After leaving
the owning root's scope, finish rechecks table and ledger snapshots, then returns
payload capacity plus the logical 64-byte owner charge. Peaks remain unchanged.
Duplicate completion, pending/corrupt accounting, bad backing, changed snapshots
and malformed Plans are rejected without partial accounting updates. MAX generation
retires its slot. Empty-root close returns its 64-byte charge without allocation.

Run `python -B tools/verify-m2-buffer-failure.py`. The shared probe now copies
6 production modules. Every close process reports 1 initial allocation attempt,
1 final free and 0 outstanding FY heap allocations; closing adds no allocations.
The empty-root subcase reuses the process and introduces no native allocation.
The archive rechecks 13 inputs, 7 generated sources, SDK lock and both instrumented
executables. See [the contract](docs/engineering/m2-buffer-close.md) and
[Windows receipt](docs/evidence/m2-buffer-close-windows-20261029.json).

The API cannot prove native root destruction or enforce exclusive lifetime ordering.
Guest VM cleanup, physical table/Plan memory admission, Provider fault injection,
full M0/native/CLI suites, Linux, isolation, DLL embedding, packaging and elapsed-time
performance were not run. Earlier receipts retain their original inputs.

## Private Buffer grow-and-append preparation

Development and release each passed 20 focused native scenarios: seven new
preparation cases plus thirteen lifecycle/allocator regressions. Run
`python -B tools/verify-m2-buffer-failure.py`. Root `fairyc check --locked` passes.
The successful preferred case also closes the published replacement and releases
its usage after native destruction. Every process reports `live=0`; both new
320/384-byte OOM cases fail once and succeed on explicit retry. The archive checks
13 selected inputs, 7 generated sources, SDK lock and both retained executables.
See [contract](docs/engineering/m2-buffer-grow-append.md) and
[Windows receipt](docs/evidence/m2-buffer-grow-append-windows-20261029.json).

This is private runtime preparation. Guest syntax, VM integration, borrow
enforcement and whole-Instance cleanup remain unfinished. Native root publication
still precedes metadata commit and is not atomic with it. Provider fault injection,
full native/CLI suites, M0, Linux, isolation, DLL embedding, packaging and elapsed-time
performance were not run. Earlier receipts retain their original inputs.

## Private Buffer truncate and clear

`fairyc check` passed with a lock refresh, followed by
`python -B tools/verify-m2-buffer-failure.py`: development and release each passed
24 native scenarios (4 truncate, 20 existing regressions). All 48 processes exit
with `live=0`. Each new truncate process records one initial native allocation
and one final free, with no extra allocation during shortening or clear.

The new cases cover `keep` -> `ke` -> `ke!` -> clear -> `new`, close after native
destruction, stale tokens, unrelated-slot preservation, Bounds through
`usize::MAX`, invalid identity/backing/table, generation exhaustion and no-op at
`MAX`, clear to `MAX`, all nine malformed ledger fields without mutation, and
current quota rejection even on shortening/no-op. Capacity and all ledger fields
stay unchanged until explicit close. Clear is logical, not secure erasure.

See [the contract](docs/engineering/m2-buffer-truncate.md) and
[Windows receipt](docs/evidence/m2-buffer-truncate-windows-20261029.json),
which records 14 input hashes, eight generated sources, seven byte-identical production
modules and two retained binaries. No source/test changes followed the pass.
Provider fault injection, full native/CLI suites, M0, Linux, isolation, DLL
embedding, packaging and elapsed-time performance were not run. This private API
does not complete guest syntax, VM integration, borrow enforcement or
whole-Instance cleanup; unexpected SDK mutation on `Provider` is not rolled back.

## Private Buffer resize within retained capacity

Root `fairyc check` passed with a lock refresh (66 sources, 542 MIR functions).
`python -B tools/verify-m2-buffer-failure.py` then passed 28 native scenarios
per development/release profile: four new resize cases plus 24 regressions.
All 56 processes exit with `live=0`. Each new process reports one initial native
allocation and one final free, with no extra allocation for resizing.

Coverage includes preserved prefixes and zeroed suffixes after shrink,
truncate and clear; append reuse and close after native destruction; invalid
token/backing/table; over-capacity requests including `usize::MAX`; generation
exhaustion/no-op/last growth; all nine malformed ledger fields and current quotas.
Capacity, all ledger fields and unrelated slots remain unchanged by resize.

See [the contract](docs/engineering/m2-buffer-resize.md) and
[Windows receipt](docs/evidence/m2-buffer-resize-windows-20261029.json), recording
15 input hashes, nine generated sources, eight byte-identical production modules
and two binaries. Provider fault injection, full native/CLI
suites, M0, Linux, isolation, DLL embedding, packaging and elapsed-time performance
were not run. Guest syntax, VM integration, borrow enforcement and whole-Instance
cleanup remain unfinished; unexpected SDK mutation is not rolled back.

## Private Buffer grow-and-resize preparation

Root `fairyc check` passed with a lock refresh (66 sources, 544 MIR functions).
`python -B tools/verify-m2-buffer-failure.py` then passed 35 native scenarios per
development/release profile: seven grow-resize cases plus 28 regressions. Coverage
includes preferred/minimum growth, both one-shot OOM/retry sizes, abandonment,
growth after truncation and preflight rejection. Full suffix checks pass before
and after commit; old data/token stay valid while pending. Preferred close reaches
0/32 usage after native destruction, preserving peaks; abandonment restores usage
after dropping the replacement and retains peaks. The final fixture confirms a
fresh-token zero read at index 256 and exactly `Token` for an old token with empty
backing; both profiles passed again after those assertions were added.

FY heap counts are two allocation attempts/two frees normally; three
attempts, one failure, two target-size attempts/two frees for OOM/retry; one initial
allocation/one free for preflight; all 70 processes exit with `live=0`.
See [the contract](docs/engineering/m2-buffer-grow-resize.md).
The regenerated [Windows receipt](docs/evidence/m2-buffer-grow-resize-windows-20261029.json)
records the final 16 input hashes, ten generated sources (eight byte-identical
production modules plus `main.fy` and `grow_resize.fy`) and two binaries.
Provider fault injection, full native/CLI suites, M0, Linux, isolation, DLL embedding,
packaging and elapsed-time performance were not run. Guest syntax, VM integration,
borrow enforcement, atomic native publication and whole-Instance cleanup remain
unfinished.

## Private empty Buffer registration

Root `fairyc check` passed with a lock refresh (67 sources, 548 MIR functions).
`python -B tools/verify-m2-buffer-failure.py` then passed 39 native scenarios per
development/release profile: `create-success`, `create-preflight`, `create-state`
and `create-slots`, plus 35 regressions. Coverage includes multiple registrations,
close/re-register accounting and peaks, current quotas, allocated-root rejection,
all nine malformed ledger fields, insufficient existing-table coverage, checked
addition overflow, exact-`MAX` admission and full/retired slots. Registering slot 2
at generation `MAX` then closing retires it at generation zero; further creation
rejects it. Slot and extreme-usage fixtures are synthetic, with no 16 real roots
or giant allocation.

Each new process allocates payload once for its seeded 256-byte root and frees it
once; empty registrations add no allocation.
All 78 processes exit with `live=0`. See [the contract](docs/engineering/m2-buffer-create.md).
The archived [Windows receipt](docs/evidence/m2-buffer-create-windows-20261029.json)
records 18 input hashes, twelve generated sources (nine byte-identical
production modules plus `main.fy`, `grow_resize.fy` and `create.fy`) and two binaries.
Provider fault injection, full native/CLI suites, M0, Linux,
isolation, DLL embedding, packaging and elapsed-time performance were not run.
Guest syntax, VM integration, borrow enforcement, whole-Instance integration and
physical table-memory admission remain unfinished.

## Private Buffer bulk copy-out

Root `fairyc check` passed with a lock refresh (67 sources, 549 MIR functions).
`python -B tools/verify-m2-buffer-failure.py` then passed 43 native scenarios
per development/release profile: `copy-out-success`, `copy-out-bounds`,
`copy-out-identity` and `copy-out-pending`, plus 39 regressions.
All 86 processes exited with `live=0`.

The authoritative `copy_out.fy` success fixture copies all six binary source
bytes (`0..6`) and subrange `1..4`, checks surrounding output canaries and counts,
and accepts empty output at initialized length. Binary coverage includes NUL,
255 and 128. Prefix coverage belongs to the identity case: after append makes
the source seven bytes long, generation `MAX` reads its first six bytes.
Invalid/stale tokens return exactly `Token` before missing-backing checks;
bad backing metadata and malformed table state return `State`.
Rejected identity/state and `MAX`/oversized/end range calls preserve output.

A real `prepare_resize` keeps old-root bytes readable while pending, without
changing reserved usage. Dropping the replacement before cancel restores
Instance/Engine usage 320/352 and retains peaks 768/800; the old root remains
readable after cancellation. FY heap counts are one initial allocation/one free
for each of the first three new cases and two allocations/two frees for the
pending case. Copy-out itself adds no allocation and leaves token/generation,
owner metadata and ledger unchanged.

See [the contract](docs/engineering/m2-buffer-copy-out.md) and the archived
[Windows receipt](docs/evidence/m2-buffer-copy-out-windows-20261029.json).
The receipt records 19 input hashes, 13 generated sources (nine byte-identical
production modules plus `main.fy`, `grow_resize.fy`, `create.fy` and `copy_out.fy`)
and two binaries. Final source and test inputs were unchanged after the pass.
Full native/CLI suites, M0, Linux, DLL embedding, isolation, packaging,
elapsed-time performance and Provider fault injection were not run.
Native root association and non-aliasing remain trusted caller obligations;
guest Buffer/VM integration and guest borrow enforcement remain unfinished.

## Private Buffer writes within initialized length

Root `fairyc check` passed with a lock refresh (68 sources, 550 MIR functions).
`python -B tools/verify-m2-buffer-failure.py` then passed 47 native scenarios per
development/release profile: `write-success`, `write-bounds`, `write-identity`
and `write-state`, plus 43 regressions. All 94 processes exited with `live=0`.

The authoritative `write.fy` fixture writes `[0,254,129]` at index 1, preserving
input and the outside prefix/suffix, then writes `[255,0,128,1,2,3]` across the
whole initialized range. Exact counts, empty input at the end and full copy-out
verify binary content. Rejected `MAX`/oversized/end ranges preserve the root.
Invalid/stale identity returns exactly `Token` before missing-backing checks;
bad backing metadata and malformed table state return `State`.
Generation `MAX` permits content writes without advancing generation.

The state case rejects corruption of each of the nine ledger fields without
changing content or the supplied ledger. Instance quota rejects a content write;
Engine and object quotas reject empty writes. A real pending replacement rejects
both content and empty writes with `State`, preserving old-root content,
the prepared prefix and reserved usage. Dropping the replacement before cancel
restores Instance/Engine usage 320/352 while retaining peaks 768/800.
FY heap counts are one initial allocation/one free for each of the first three
new cases and two allocations/two frees for the state case.
Writes themselves add no allocation and leave length, capacity, token/generation,
table and ledger unchanged.

See [the contract](docs/engineering/m2-buffer-write.md) and the archived
[Windows receipt](docs/evidence/m2-buffer-write-windows-20261029.json).
The receipt records 21 input hashes, 15 generated sources (ten byte-identical
production modules plus `main.fy`, `grow_resize.fy`, `create.fy`, `copy_out.fy`
and `write.fy`) and two binaries. Final inputs were unchanged after the pass.
Full native/CLI suites, M0, Linux, DLL embedding, isolation, packaging,
elapsed-time performance and Provider fault injection were not run.
Native input non-aliasing and root association remain trusted caller obligations.
The pending-write guard belongs to `within_length`; raw `owners::write` remains
a lower-level API whose trusted callers must follow the transaction protocol.
Guest Buffer/VM integration and guest borrow enforcement remain unfinished.

## Scalar batch reports on Ubuntu (v0.65.0)

Ubuntu 26.04.1 AMD64, Fairy C v0.57.0, SDK 0.9.0, default stack.
The release CLI SHA-256 was
`df729c799440a722bd988c7ab01fbd85caa7d045c50dbccf5447b1db03cc5434`.

```sh
./build/toolchain/fairyc build --release --locked --compile-timeout-seconds 300
python3 -B tools/check-cli-contract.py --exe build/browniec --test-i32-only
./build/browniec test-i32 examples/coupon-checkout.brc examples/coupon-checkout.csv --json
```

Passed the 15 coupon cases, text compatibility, CSV and Fuel limits, JSON
aggregation (16 retained and 984 omitted), diagnostic stages and a trap
after a mismatch. Both widths passed `check_scalar_batch_frames` with
1,000 rows. The Linux CLI and loose example files passed `package-cli.py`
`smoke` in a temporary directory. `read_verified` accepted the existing
v0.42.0 and v0.64.0 Linux CLI ZIPs. No new archive, Windows run, full
regression suite or performance measurements were included.
