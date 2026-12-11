# Staged compilation for trusted C hosts

The Windows and Linux AMD64 C SDKs expose the optional
`bc_get_compile_session_api_v1` query. Load the symbol dynamically when
supporting earlier SDKs. Revision 1 supplies `begin`, `step`, and `cancel`
from [brownie_compile_session.h](../../include/brownie_compile_session.h).
An earlier elected Windows owner still serves ABI 2 and reports the extension
as unavailable. The synchronous `bc_compile` entry point retains its ABI 2
language and input contracts.

The first profile accepts one UTF-8 source of at most 4,096 bytes. It must
declare `module main;` and a single public i32 `main` function containing a
single return. The return may be a signed decimal literal or, with a
parameter spelled `ref u8[] data`, an expression of the form
`data[DECIMAL] as i32`. Ordinary whitespace and comments are allowed. The
existing compiler checks decimal ranges and types. Additional declarations,
calls, imports, and nested expression forms are outside this profile.

Call `begin` on the Engine owner thread. It snapshots the source and checks
profile eligibility, the Engine's compile policy and the selected entry
before returning a token. The caller can reuse the source storage on
return. There is one staged job per Engine. Keep the Engine and token together
and call `step` at times chosen by the host. Initialize the exact structure
sizes on the progress and diagnostic outputs.

`BC_COMPILE_PENDING` returns a zero Program handle. `BC_COMPILE_READY` transfers
one normal ABI 2 Program handle and consumes the token. A compilation failure
consumes it and returns `BC_COMPILE_FAILED`, a zero Program handle, and a
diagnostic. API-level errors such as an invalid handle or output structure
leave the progress output untouched. `cancel` consumes a live token and
returns its reservations. Step, cancel, Program release and Engine teardown
follow the existing owner-thread rules.

While a candidate is pending, the host can step Instances it already owns.
After a candidate publishes, use the new Program for subsequent requests
and release the host's old Program handle. An already-created Instance
keeps its Program pinned until its own teardown.

The profile admits one bounded lexical scan in addition to existing snapshot
and index work. Each step drives one Engine compile dispatch. The Engine
admits up to 4,096 logical metadata units per dispatch and uses separate
bounded copy and initialization chunks. Eligibility excludes arbitrary
synchronous child lowering. Allocator latency and scheduling remain
platform-specific.

## Multi-file byte-entry projects

Use the separate `bc_get_project_compile_session_api_v1` query to opt into
the trusted project profile. The table has the same step and cancel contracts.
Pass an array of `bc_source` rows and the module and function names of the
entry to `begin`. Names are copied along with the UTF-8 sources. Diagnostics
use the original row index and byte offsets. The C API opens no files.

The profile accepts up to 16 module files, 16,384 source bytes in total, and
4,096 bytes per file, further limited by the owning Engine policy. The
selected entry takes `ref u8[] data` and returns `i32`. Each file has one
public i32 function, with either no parameters or the same byte parameter,
and at most one qualified guest import written `import NAME as ALIAS;`.
Its single return can be a signed decimal of at most ten digits,
`data[DECIMAL] as i32` with the byte parameter, or `ALIAS::FUNCTION()`
calling a zero-argument helper. The usual module binding rules still apply.

The syntax gate excludes aggregate, host and nested operand lowering.
Source copying, syntax admission and indexing are bounded by the file and
byte ceilings during `begin`. Subsequent calls run the staged Engine with
the same metadata quantum as the single-source profile.

The SDK fixture exercises the full 16-file, 16,384-byte limit, rejects one
extra file or byte, cancels a candidate, reuses the input buffers and runs
a published project that calls across a module boundary.

The compiler still applies the Engine policy's Fuel and deadline. The padded
16 KiB example uses `100_000_000` compile Fuel to exercise the size limit.
After proof succeeds, the Program takes ownership of the retained source
buffer. Cancellation or compile failure releases it with the candidate.

## Deferred project preparation

Resolve `bc_get_project_compile_session_api_v2` to opt into deferred
preparation. Initialize `bc_compile_progress`, `bc_project_compile_work` and
`bc_diagnostic` to their exact structure sizes. The selected entry has the
same byte-input signature and the same size ceilings as the v1 project API.
The v1 query keeps its original structures, eligibility and error timing.

`begin` validates transport sizes, UTF-8 and unique caller-supplied row
names, then owns the source snapshot. `step` runs eligibility checks and
indexing one file at a time, binds one import or supplied module name at
a time, and selects
the entry before driving the existing compiler. Syntax and binding failures
consume the token from `step` and retain the original row and byte span.
Step and cancel continue to use the Engine owner thread.

The work report identifies the phase that ran and gives conservative bounds
on logical metadata visits and source or binding bytes read and copied.
Each scan is fenced to one 4,096-byte file and each import compares up to
16 module names. The preparation fields are bounded by 4,096 metadata
visits, 266,240 bytes read and 256 bytes copied per call. Registration
owns the one-time source copy. A lower-phase
report carries the Engine's 4,096-unit dispatch budget and sets both
preparation byte fields to zero. The counters measure compiler work bounds
independently of wall time and allocator latency.

Cancellation or failure returns the reservations and leaves previously
published Programs and their Instances available. The Engine allows a single
compile candidate during deferred preparation.

### Scalar rules in the deferred profile

A v2 project function can declare up to eight immutable `let i32` locals
and end with a return or with `if (ATOM CMP ATOM)` and a return in each
braced arm. A local initializer or return can contain one `+`, `-`, `*`
or `/`. Atoms are signed decimal literals of at most ten digits, local
names, or `data[DECIMAL] as i32`. Conditions allow `==`, `!=`, `<`,
`<=`, `>` and `>=`. A qualified zero-argument helper call is still
permitted as the complete return expression.

```brownie
module main;
pub fn i32 main(ref u8[] data) {
    let i32 amount = data[0] as i32;
    if (amount >= 5) {
        return amount * 2;
    } else {
        return 0;
    }
}
```

The syntax gate still fences each file to a single function and each
expression to two atoms. The Engine uses its existing metered signature,
body and proof stages, and the ordinary checked arithmetic and runtime Fuel
rules. The SDK check compares synchronous and deferred results, traps, Fuel
and the first compiler diagnostic. The v1 project profile keeps its
original single-return grammar.

### Per-call work reports

Rust hosts can query `Engine::project_compiler` and interleave a candidate
with existing requests. See the [Rust project example](../../bindings/rust/examples/project.rs)
and [session ownership guide](../../bindings/rust/README.md#replace-a-byte-input-project-in-stages).

The optional `bc_get_project_compile_session_api_v3` table uses the same
project grammar, limits and compile-token lifecycle as v2. The step and
cancel calls take an exact-size `bc_compile_step_work`. Step distinguishes
preparation, initialization, body lowering, verification, image work and
publication. Cancel reports cleanup. An invalid argument or stale token leaves
the work object untouched.

`metadata_bound` is the logical allowance for a dispatch. The preparation
read and copy fields are conservative estimates for that part of the compiler.
The heap fields count actual Fairy SDK heap requests, attempted allocation
bytes and non-null releases on the calling thread. The bridge fields count
explicit native copies and clears. They exclude generated aggregate assignments
and allocator-internal operations. `elapsed_ns` is elapsed monotonic time and
is zero when the clock is unavailable. No elapsed-time limit follows from
these counters.

The SDK's `staged-measured` check compiles a 16-file, 16 KiB project with
eight locals, two terminal arms and a cross-module call. It checks per-call
limits, including at most 4,096 explicit bridge clear bytes, and cancels before
each reached phase. It runs the published Program before and after the
cancellations with fixed and mixed execution quanta and compares the result
and Fuel. General Engine compilation can still reach lowering paths outside
this tested fixture and profile.

## Single-source `i32` rules

Resolve `bc_get_scalar_compile_session_api_v1` from
[brownie_scalar_entry.h](../../include/brownie_scalar_entry.h) to compile a
single `main::evaluate(i32)` function in stages. The source ceiling is
4,096 bytes. The grammar admits up to eight immutable `i32` locals, one flat
arithmetic operation per expression, and either a return or a flat
comparison with a return in each arm. Atoms are signed decimal literals or
local names, including the parameter. A function cannot import or call other
functions in this profile.

`begin` copies the source and starts the policy deadline. Each `step` indexes
the source, lowers one statement, completes the independent verifier or
publishes the retained Program. The work report marks these stages. Only a
ready step returns a Program. A failed or cancelled candidate consumes the
token and releases its reservations. Existing Instances can run between
steps. Use `bc_scalar_entry_api::entry_info` and `instance_create` with the
new Program, and use the ordinary ABI 2 functions to step Instances or
release the Program. The synchronous scalar `compile` retains its grammar.
## Single-source `i64` rules

Discover `bc_get_scalar_i64_entry_api_v1` in `brownie_scalar_entry.h`.
The opt-in table compiles `module main; fn i64 evaluate(i64 x) { ... }`,
takes a signed `int64_t` argument, and returns a signed `int64_t` in a
`bc_scalar_i64_event` on completion. The grammar admits up to eight
immutable `i64` locals, flat checked arithmetic and a return or flat
comparison with terminal returns. Decimal literals cover the signed
64-bit range. The maximum source size is 4,096 bytes. The named run
configuration must declare no capabilities.

Use the new table for entry information, instance creation and stepping.
An i32/i64 table or step mismatch returns `BC_BAD_ARGUMENT` without
advancing the instance. ABI 2 cancel, instance destruction and Program
release still apply. Terminal events replay with their original value,
diagnostic and Fuel counters. The ordinary `bc_event` layout and the i32
entry table continue to use a 32-bit return value.

## Scalar projects

Use `bc_get_scalar_project_compile_session_api_v1` from
`brownie_scalar_entry.h` to compile a pure `i32` rule split across modules.
Pass up to four named sources, with at most 4,096 bytes per file and 16,384
bytes total, and select a `module::function` by passing the two names.
The SDK snapshots the source and entry names at `begin`. The run configuration
must name the same entry and declare no capabilities. Use the existing scalar
entry API for typed instance creation and the ordinary ABI 2 lifecycle for
programs, instances, stepping and cancellation.

Each source declares one module and one public `fn i32` taking exactly one
`i32` argument. A file can import one other module under an alias. Module
names and aliases are single identifiers. The body
accepts up to eight immutable `i32` locals, flat arithmetic and a return or a
flat `if`/`else` with terminal returns. A terminal return may call an imported
function with one integer literal, parameter or local as its argument.

Eligibility and indexing visit one file at a time. Import and name checks
advance by row. Entry binding and signature initialization use separate calls.
Body calls bind parameters, lower one statement, or seal one
function. The final calls independently verify and then publish the Program.
`bc_compile_step_work` uses the same units as the measured byte project API.
The scalar entry and signature stages report heap work, bridge copies and
elapsed time. These measurements are observations. The preparation bound
fields are zero for those stages.

Compilation shares the Engine's pending slot with the earlier APIs. Existing
instances can still run while a candidate is pending. A failed or cancelled
candidate does not publish a handle. Located diagnostics use the caller's
source order and byte offsets within the corresponding file.

### Resumable scalar project preparation

Discover `bc_get_scalar_project_compile_session_api_v2` with revision 2.
The table uses the v1 layout and language profile. Use a token with the
same revision that created it. The ABI 2 Program and Instance lifecycle
also applies to v2 results.

The context and signature phases advance one metadata stage per call.
Each reports at most 4,096 logical metadata units and 4,096 source-byte
reads for that stage. The existing source eligibility, index, import,
name, and entry phases report their own preparation bounds. Scratch
initialization and the final IR seed run separately from the scanners.
Heap and bridge counters describe observed work and elapsed time is an
observation. Body, verifier, and publication calls still use the fixed
scalar profile limits. The preparation fields do not express a bound on
those calls or on OS and allocator latency.

The Engine's absolute compile deadline applies across the session.
Finished scanner state becomes eligible for body lowering only after the
same signature validation used by revision 1. Failure or cancellation
releases the private scratch and leaves existing Programs live.

### Scalar projects with private helpers

`bc_get_scalar_project_compile_session_api_v3` keeps the v2 preparation
stages and the four-file, 16 KiB project limits. Each module declares its
public `i32 → i32` function first and can then declare one private helper
with the same signature. Terminal return expressions can use either a
local call such as `adjust(x)` or a public imported call such as
`tax::apply(x)`. Their arguments are single atoms. The host still selects
a public entry and uses the i32 scalar entry table to run it.

The verifier rejects cyclic calls throughout the project, including
private functions. The file and declaration limits and acyclic call graph
bound execution to eight simultaneous call frames. Revisions 1, 2 and 3
use distinct session tokens. Failure and cancellation release the
candidate, with diagnostics mapped to the caller's source order.

For scalar project v3, a conditional body yields between the condition and
each terminal arm. Flat expressions and their names remain bounded by the
admitted grammar and the source-file limit. Canonical IR validation runs its
metadata preflight, one function per advance, then the final call-site checks.
The graph proof visits at most 16 instructions or one closure row (up to eight
functions) in a call. Storage preparation reuses the list and place cursors.
The final publication call rechecks live quota before allocating and sealing
the fixed-size snapshot. Pending storage preparation owns no snapshot and
cannot expose a Program handle. Cancellation discards the candidate as before.

These steps report the existing body, verify and publish phases. The existing
preparation counters retain their units and scope. The proof bounds are
profile-specific and do not impose an elapsed-time bound or extend the
preparation read/copy counters to every generated aggregate assignment.

### Signed 64-bit scalar projects

Query `bc_get_scalar_project_compile_session_api_v4` for the same project
shape as revision 3 with signed `i64 → i64` functions throughout. The
source snapshot can contain four files of at most 4 KiB each. Each module
may define one exported function and one private helper. Calls take one
identifier or signed decimal literal, including the full signed i64 range.
The same acyclic eight-frame and per-step preparation rules apply.

Poll the revision-4 table until publication. Create and step instances with
`bc_scalar_i64_entry_api`; the selected module and public function names
still bind the run configuration. Release Programs and destroy Instances
through ABI 2. The i32 and i64 tables reject each other's Programs, and a
session token belongs to its originating compile table.

### Native bridge copy measurement

The metered scalar project paths initialize the body cursor in its existing
candidate storage. The validated function table is copied there once. The
cursor itself no longer returns by value across the native bridge.

On Windows AMD64 with the development C SDK, a C ABI client compiled and
published a project with four 4 KiB sources and an eight-frame call chain
through both revisions 3 and 4. Summed `bridge_copied_bytes` fell from 37,832
to 29,632 for each revision. Summed `heap_requested_bytes` stayed at 379,584
and the smallest policy `engine.control_bytes` that admitted publication
stayed at 309,020. The bridge counter covers explicit native bridge copies.
The measurements do not count all compiler-generated copies or establish an
elapsed-time improvement.

### Full-call scalar work baseline

The standalone verifier tracks scalar project ABI revisions 1–4 across
`begin`, each `step`, and `cancel`. It runs the normal native SDK entries
with private instrumentation linked into a test executable. The SDK
builds that produce a shared library omit this instrumentation, and
`bc_compile_step_work` retains its layout and semantics.

```powershell
python -B tools/build-embed-preview.py --profile all --scalar-work-probe
```

```sh
python3 -B tools/build-linux-c-sdk.py --profile development --scalar-work-probe
python3 -B tools/build-linux-c-sdk.py --profile optimized --scalar-work-probe
```

The fixture uses four 4,096-byte sources, the eight-function call chain
where supported, and eight locals in the final function. Its compile
policy grants 20 million Fuel for the full input. A separate `begin`
exercises the maximum source identity and entry-selector lengths. The
verifier overwrites the original source bytes and names after `begin` and
checks the result of the published rule.

The report distinguishes actual host source-row visits, native and Fairy
heap requests and frees, explicit bridge copies, compiler Fuel debits
after initialization, and the existing declared preparation bounds.
The Windows AMD64 MSVC development and optimized profiles and Ubuntu
WSL AMD64 (GCC 15.2 development and Clang 21.1.8 optimized) agreed on the
following per-call peaks. The preparation read figure is a declared
bound. The Fuel figure is an observed debit.

| Call or phase | Peak work on the fixture |
| --- | --- |
| `begin` | Four rows per pass, 16,384 source bytes snapshotted, one Fairy allocation (16,384 bytes) and two native allocations (22,120 bytes total) |
| Preparation | 266,240 bytes of declared source reads in a single call, and one Fairy allocation of 174,080 bytes during entry binding |
| Body and verification | 4,096 Fuel per body step, and up to 139,264 Fuel for verification in revisions 1–2 or 90,112 in revisions 3–4 |
| Publication | One Fairy allocation of 205,504 bytes on the final call |
| `cancel` | Zero allocations, up to two Fairy frees and three native frees |

For each reported pending phase, the verifier cancels after the first and
last observed call in that phase. It also cancels before the first step.
It checks that cancellation invalidates both `step` and `cancel` for the
old token and restores the exact control quota while an existing Program
remains runnable. Additional cases cover failure to reserve the snapshot,
a late invalid source at `begin`, and an allocation failure during the
final publication call.

The probes cover this fixture and these profiles. Fuel is a compiler work
unit. The report excludes compiler-generated copies, OS and allocator
latency, and registry contention. The quota checks run outside the
measured calls.

In v0.37.0, revisions 3 and 4 keep the verified borrow sites in the
validation cursor through the final publication call. The retained Program
still owns its immutable snapshot. A four-file, eight-function instrumented
build measured 29,368 bridge-copied bytes across the successful steps after
`begin`, down from 29,632, and 26,104 bytes for the native compile control
allocation, down from 26,368. The 72-byte handoff of the owner of the heap
index, selected entry and deadline still occurs at entry preparation.

## Byte-input projects with staged output

From Brownie C v0.34.0, the Windows and Linux AMD64 C SDKs expose the optional
`bc_get_project_output_compile_session_api_v1` query in
[brownie_compile_session.h](../../include/brownie_compile_session.h). Request
revision 1 and pass the exact output table size. Resolve the symbol
dynamically when supporting older SDKs. Existing project session queries
and synchronous `bc_compile` keep their contracts.

Pass the named entry to `begin` with an explicit `output_bytes` cap of
1–4,096 bytes. The Engine policy must allow `brownie.output.emit` and its
run output ceiling must cover the requested cap. The selected entry belongs
to a project of up to four files, 4,096 bytes each and 16,384 bytes in total,
subject to the Engine's source limits. For example:

```c
module main;
import helper as h;
pub fn i32 main(ref u8[] data) {
    output::emit(ref data[0..2]);
    return h::answer();
}
```

Pass this source row as `main` and the following row as `helper`.

```c
module helper;
pub fn i32 answer() { return 77; }
```

The first statement emits one prefix of the input. Its upper endpoint must
be a positive decimal literal within the cap passed to `begin`. The remaining
statements and the other files use the bounded byte-project grammar. That
grammar admits limited scalar locals, a final return or conditional, and
qualified zero-argument guest calls. Host imports, dynamic output ranges and
additional output statements are outside the profile. The entry module
reserves the import alias `output` for the built-in.

`begin` copies the sources and entry names. Initialize `bc_compile_progress`,
`bc_compile_step_work`, and `bc_diagnostic` with their exact sizes. Keep
calling `step` until it reports ready or failed. The Engine meters lowering
and output proof, then retains the verified image before returning a Program.
Any failed compilation or successful cancel consumes its token. The previous
Program stays usable. Tokens only work with their originating table.

Use `bc_instance_create` and `bc_step` on the resulting ABI 2 Program.
The run configuration must require and grant `brownie.output.emit`.
Its own output limit and the actual input length apply at runtime. After a
successful run, `BC_DONE` carries the binary output with its exact length.

### Byte-output execution work

For the fixed-prefix profile, `bc_step` dispatches at most the requested
work units, with a ceiling of 4,096. An owning machine call copies at most
4,096 guest output bytes and admits at most 4,096 metadata units. These
are separate units. Execution setup and cleanup have their own resumable
stages. Seal consumes a fresh allowance and moves the backing into the
preallocated publication slot. A yield exposes an empty payload, even
after the bytes have been staged. Terminal polls reuse the stored event.

On cancellation before seal, the same continuation enters cleanup with
the remaining Fuel and keeps output private. A pending cleanup call
advances one zero-Fuel stage. The host may drive it with `bc_step` or
repeat `bc_cancel`. The successful event owns its bytes through
`bc_instance_destroy`. Closing an unfinished Instance drops its private
owners through the existing destroy operation.

Engine handle lookups and ledger checks use tables capped at 64 rows
each. A normal cancellation moves at most one pair of fixed-size owner
rows. Destroy moves at most three pairs, one each for Output, bound
input and a released Program's last pin. The C bridge swaps initialized
rows within each typed vector and the typed pop performs destruction.
Other Instances retain their handles and any sealed payload views. The
old cleanup path moved every following row through scratch and back.

The private work probe measures dispatches, metadata admissions, guest
output copies, bridge moves and heap requests/releases through the real
C SDK calls. The bounds cover cooperative machine work and fixed
Engine bookkeeping for this admitted profile. Allocator internals, OS
scheduling, native instruction count and fail-closed Engine quarantine
are outside the measured units. Instance creation still reserves from
the caller's existing run-policy limits. The run policy can admit up to
1 MiB of input or output backing, independently of this profile's actual
4,096-byte maximum emission.


## Catalog-backed projects

Resolve `bc_get_host_project_compile_session_api_v1` for optional staged
compilation of small catalog-backed projects. The base ABI remains revision 2.
Use the synchronous host compile entry points for projects outside this profile.

Begin takes a source set, a `brownie.catalog/1` JSON catalog, a
`brownie.run/0.3` JSON configuration and the selected module and function.
The names must agree with the run configuration. Begin copies the sources
and names and owns the parsed catalog and run configuration before returning.
It performs no guest execution or host calls. The profile accepts up to four
files of 1,024 bytes each, one to four catalog imports, 160 scanned tokens
and four functions. Each JSON input is limited to 4,096 bytes. Verification accepts
an IR with at most 32 instructions and 32 registers. The Engine policy can
further restrict admission.

A session occupies the Engine's existing compile slot. Previously published
Programs remain available. Initialize `bc_compile_progress`,
`bc_host_project_compile_work` and `bc_diagnostic` with their exact
`struct_size` values. A step reports the phase it ran. Indexing advances one
source, import or name. Binding seals the index and selects the entry.
Lowering advances one catalog, source context, signature, body or literal
unit. Verification checks the catalog digest, required capabilities and IR.
Publish makes the verified Program available as an ordinary ABI 2 handle.

Each step may consume at most 262,144 compile Fuel, further limited by the
remaining Engine compile Fuel. `compile_fuel_used` reports charges recorded
by the phase, including any recorded before failure. The hard profile sizes
bound the other work such as fixed table initialization and copying, bounded
JSON parsing at Begin, and freeing private owners. Fuel measures compiler
work. Allocator latency, OS scheduling and native instruction counts have
separate costs. The Engine compile deadline continues between calls.

Only `BC_COMPILE_READY` returns a Program. A terminal compile failure releases
the provisional owners and returns the diagnostic. Cancel releases the same
owners without publishing. Both invalidate the token. Use ABI 2
`bc_instance_create` with a valid run configuration to execute a published
Program. Instance admission independently checks its capabilities and limits.

## Rust project v3 check on Ubuntu

On 2026-12-12, Ubuntu 26.04.1 AMD64, Cargo 1.100.1, the v0.62.0 host
passed two unit tests and six compile-fail ownership tests. The release
examples passed the synchronous ABI 2 and catalog paths, project
replacement (77 during compilation, 88 after publication), explicit
and drop cancellation, deferred diagnostics and missing-export handling.

```sh
python3 -B tools/verify-rust-embedding.py --previous BASE --without-project BASE --candidate SDK/libbrownie.so.2 --fixtures SDK/examples
```

The existing development SDK had SHA-256
`b79eb8763a1f51aa21ef5e6341c7ebc7aedde7796a125082dad509a71b4ce1a2`.
BASE was a test library linked from the same objects using only the
`BROWNIE_2` export block in `native/runtime-engine/linux-sdk.map`, SHA-256
`dbc52a5e4c7dad5e324d351e492b933bfcf8104f15a5cd084eb7c000f5111803`.
Historical SDK binaries, Windows execution and the full suite were outside
this check.
