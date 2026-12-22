# Fairy C dependency register for Brownie C 3.70.0

Use the [26 decisions](abi5-370-fairy-dependencies.csv) alongside the
[architecture](abi5-370-architecture.md) and [module graph](abi5-370-dependencies.csv).
Source lines point to the first occurrence of the anchor at the
[frozen Ubuntu baseline](abi5-370-baseline.md). F01–F09 refer to the Fairy C
requirements, not to features already available in a candidate compiler.

Keep 10 contracts or controls. Replace 14 implementations only after their
acceptance checks pass. Remove two pieces of scaffolding only when every
consumer has stopped relying on them. P0 gates migration, P1 requires
individual parity checks, and P2 supports diagnosis. Scope "linux" covers
both local profiles, "native" only the accelerated host, "web" the browser
build, and "all" shared behavior or cross-target comparisons.

## Changes that must travel together

1. **F01 · Language and source identity (D01–D04).** Start from language
   21, SDK 2.0.0 and the staged modules. A diagnostic against the historical
   root manifest cannot establish readiness for language 24. In
   tools/build-abi5.py, shared_source cuts arithmetic, literal_source and
   lexer at textual boundaries and changes lexer magnitude handling.
   Compare staged bytes before separating scanner code from legacy metering.
   The unused std::vec import in tools/abi5/main.fy pins the native SDK
   module set. At Fairy revision 2359bd86, engineInput in
   tools/dev/fairyc-brownie/main.go requires this exact import and excludes
   its edge for Wasm. Deleting the line alone breaks that adapter.
2. **F02 · Native exports (D04–D08).** Locked experimental C emission feeds
   preview_bindings, which recognizes generated fy_b_ labels and fy_fn_
   names. main.fy supplies ten ordered roles. V1–V7 create workspace,
   compile, execute, convert guest format, analyze proof, describe and freeze.
   V8 and V9 expose instruction and function types. V10 describes layouts.
   host.c includes generated C and infers types with GNU typeof. Replace
   discovery and private slices together, preserving ABI 5. The runtime
   assembly uses five of seven runtimeInputs in native/runtime-engine/transport.json,
   not the older symbol table. Include the 16-byte alignment, trap edits
   and compile_metrics.inc hooks in the packaged runtime comparison.
3. **F03 · Web build (D03, D07, D09–D13).** The revision patch changes the Go
   adapter. scalar.c also includes Fairy's examples/brownie_engine/host.c.
   A maintained target must retain source digest checks and the inspection
   performed by internal/cdriver/browser_loader.mjs before retiring the three
   loader edits. Check the 16 MiB fixed memory and 4 MiB stack separately
   from the movement.patch single Worker API. A direct scalar pass does
   not exercise movement or Worker recovery.
4. **F04 · Execution limits (D14–D16, D25).** Preserve the first and every
   16th tick check in vm.fy and the matching boundaries in bulk.fy.
   platform.h and reference_clock.c supply host behavior. A Wasm poll
   counter and generation check do not establish elapsed time. Keep
   typed-client.mjs termination and explicit recovery independent of Fuel.

## Replacement order after parity

- **F05 then F06 (D17–D20).** cells.fy has ten imports, nine codec operations
  and host narrowing via bc5_bounded_word. Keep the low/high word boundary
  while comparing signed carriers with fixed-width arithmetic. Then compare
  both VM scalar reads and projected records against bytewise assembly.
- **F07 (D21–D23).** Track all six byte_slice::from_raw_parts sites in
  tools/abi5, two in bulk.fy and one each in compiler.fy, layouts.fy,
  migration.fy and vm.fy. A borrowed input cannot outlive a call. Retain
  owned partial frames across calls and check scratch partition sizes
  independently of input lifetime.
- **F08 and F09 (D24–D26).** Keep lanes.h as the accelerated control and
  reference and Wasm as scalar paths. Compare full vectors and tails with
  identical stop points. Report native -O2 and web -O1 -fno-inline separately.
  Use uninstrumented timing for decisions and profiling only for attribution.

## Evidence and rollback

See the [rule behavior baseline](abi5-370-rule-baseline.md) for executable checks of approval, cancellation, arithmetic and linked results.

The baseline has 19 foreign declarations with 17 distinct names. The VM
and bulk share both stop hooks. The other declarations are the ten cell
imports, three lane hooks and two entry scaffolding hooks. Recheck these
against the module graph before changing the boundary.

For the preserved SDK, regenerating runtime.c and bindings.h matched both
Linux profiles byte for byte. The pinned Go adapter and movement patches
applied to archived sources and movement.mjs matched the installed module.
Fairy C commit 82439c2dad8689f1ab56076c675f9a48c41ee927 supplied
tools/brownie-baseline/run.mjs, review.mjs, probe.c and
tools/consumer-v4/decision.mjs. Running the control against the exact
Brownie checkout and frozen bundle matched 33 cases across native,
reference and direct scalar Wasm (18 return, 11 fail, 3 trap, 1 denied).
Normalized control SHA-256 was
`6546c46b2afee0f7cd5374bfdd4b8db13d039e3d004988665a79d9cecebc2974`.
This checks existing Fairy C 3.30.0 artifacts only. It does not qualify
a new compiler, streams, Worker behavior or performance.

Keep candidates separate. If a gate fails, discard the isolated candidate
and use the complete verified baseline bundle with its original receipts.
Never combine a new runtime with old bindings or swap a live instance.
