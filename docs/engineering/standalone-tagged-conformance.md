# Standalone tagged-value conformance, 2026-12-02

The initial Windows development and release builds each passed 92 tagged CLI checks on 38
source programs. Each build also passed the 102 reference CLI checks on
45 sources. The tagged suite produced identical normalized outcomes in
both builds. [Recorded executable identities and outcomes](../evidence/standalone-tagged-windows-20261202.json).

| Design obligation | Executed case | Result |
| --- | --- | --- |
| Fixed scalar arrays in Option | Return `.some([10,20])`, extract the payload and read element 1; also run `.none` and a repeated bool initializer. Check length, type and index errors. | Returned 20; invalid constructors failed at check time and an out-of-range read failed at run time. |
| Arrays in either Result arm | Pass an array success through a function and return an array error from another. Modify a mutable copy after unpacking. | Both arms executed; the source retained its elements. |
| Plain and nested nominal records | Construct a record with reordered fields, pass a nested record through a Result error and read its child field. Supply a same-shape record with a different name. | Both field projections returned the expected values; the nominal mismatch was rejected. |
| Result handling | Leave an array result unhandled, overwrite it, exit early with a pending record result, or ignore a parameter in a helper. Handle a value before replacement. Run the legacy scalar control. | New-profile cases reported `must_use_result` on the unhandled paths. The handled and legacy controls ran successfully. |
| Buffer ownership and errors | Move a Buffer through a Result, copy it, attempt a second move, supply a numeric error, or exceed the per-object limit. | Valid returned data survived; the compiler rejected the second move and numeric error. The quota breach remained a run error. |
| Allocator failure and rollback | In a native test image, deny one real SDK allocation during reserve and one during copy, with successful controls. | Both /Od and /O2 took the guest AllocError arm and read back the original length and byte. |

The [CLI suite](../../tools/check-standalone-tags.py) records source hashes,
command flags and observed exits with `--receipt FILE`. The
[allocation fixture](../../tools/verify-standalone-alloc-error.py) exercises
the same standalone compiler and execution path with a test-only allocator.

## Tagged entry points and execution

| Entry point | Contract and verification |
| --- | --- |
| Single-file records | An unpacked plain record can be copied to a `var`. Field assignment supports scalar fields and nested paths. Integer compound assignment reads the old field before evaluating the right-hand side. Writes to the copy preserve the original. |
| Shared aggregate parameters | `fn i32 read(ref P p)` and `fn i32 read(ref i32[2] a)` accept mutable and immutable named payloads with matching nominal identity or exact array shape. The call captures the plain value for its duration. The formal is read-only. Multiple shared arguments may name the same variable. Later arguments cannot assign to it until the call ends. Returning a reference to a local payload is rejected. |
| Mutable aggregate parameters | A named mutable record or fixed array may be passed to a matching `ref mut` formal. Writes, whole-value replacements and nested forwarding reach the caller. Other arguments cannot read or borrow the same variable during the exclusive loan. |
| Returned aggregate references | A shared or exclusive reference to a whole fixed array or nominal record can return through a matching borrowed input. The compiler checks each return against the selected input and preserves the caller’s lexical loan. Branches that yield a reference must agree on a live origin. |
| Single-file input | `check SOURCE --entry-input` verifies the byte-input entry signature. `run SOURCE --input FILE` and `run SOURCE --stdin` bind bytes to `main(ref u8[] p)`. Empty and nonempty payloads exercise opposite arms of the same Result. |
| Projects | A named public i32 entry can take a shared byte slice and branch on an imported Result. Configured projects charge indexing, typed lowering, verification and execution under their policy. A zero-argument entry can consume an imported `Result<Point,AllocError>`. The module index resolves aliases, private declarations and nominal record types. Source diagnostics identify the original member and byte offset. A module imported as `bytes` keeps its ordinary function namespace. |
| Engine lifecycle | The allocator fixture runs five Instances from one retained Program. It checks successful reserve, Fuel exhaustion, cancellation after backing allocation, a denied SDK allocation handled in the guest, and successful reuse. Each terminal path releases the Instance charge. SDK live allocations reach zero after destruction. |
| Windows worker | Ordinary single-file programs and projects with empty requirements can select the tagged profile inside the managed AppContainer. Configured projects also transport profile 9 for named tagged byte entries. The project check compares complete local and worker JSON for empty and nonempty input and compile and run limit failures. The worker and ordinary CLI agree on successful values, Fuel failure and compile diagnostics for the exercised sources. |
| Trusted C preview | `bc_preview_compile` admits a tagged public `main` through the module index. The C host creates and steps an Instance, observes result 42, then checks a Fuel trap from a second Instance of the same Program. Revision 2 accepts a named tagged byte entry with an empty capability set. The development and optimized C hosts verify input ownership, a 255 return, Fuel denial and cancellation. |

The [tagged CLI checks](../../tools/check-standalone-tags.py) accept
`--isolated` to include single-file workers. The
[project checks](../../tools/check-tagged-project.py) exercise imports, visibility,
source locations and managed project execution. Use
`python tools/verify-standalone-alloc-error.py --engine` for the Engine
lifecycle fixture and `python tools/build-embed-preview.py --profile all`
for both DLL builds and their native C hosts. The
[Windows integration receipt](../evidence/tagged-integration-windows-20261202.json)
records the CLI and DLL identities for the December 2 integration run.


## December 3 integration checks

On Windows x64, the development CLI at `4ae8d1cd` passed 147 tagged
checks on 65 sources with `--isolated` and 102 reference CLI checks on 45
sources. Its SHA-256 was
`9de154b822320c2df32a3ddd1743046df6d0956adcb0b92bf9e96d2c4984f52f`.
The project checks also compared complete local and AppContainer reports
for a policy-bound imported record inside a Result and a borrowed record
returned across a module boundary. Both programs returned 42.

The development and optimized DLLs passed the revision 2 native host checks.
The pinned Fairy compiler listed 2,856 tests with `test --list --locked`.
The focused native run of `tests/m2/worker_scalar_result.fy` executed both
tests successfully. The private Engine harness (`python tools/verify-runtime-engine.py
--profile all`) passed on development and release builds, with zero live heap
allocations after teardown in both.

## Projected field and element loans

For a whole aggregate return, body analysis follows calls, local reference aliases
and reachable branches to a single input. A choice between distinct input roots
is a type error. The CLI suite includes forward declarations and both `if` and
`switch` returns.

A plain record field can be passed to a shared parameter and returned through
that parameter. The caller keeps the enclosing record borrowed until the alias
leaves scope. An exclusive field argument writes the updated field back after
the call. A fixed scalar array can supply `ref a[index]` or `ref mut a[index]`.
The generated call checks the index before dispatch and reuses its register for
writeback. The same root cannot be read by another argument during an exclusive
loan. The CLI checks cover sibling conflicts, forwarding a writable scalar
formal, a side-effecting index and an out-of-bounds index.

The project and revision 2 C host checks exercise a named byte-input function
that writes the input byte through a mutable array-element argument and reads
it back through a shared argument. Both also compile a conflicting access to
the same array. These comparison fixtures use 100,000,000 compile Fuel.
The CLI reports a type error and the C API reports
`BC_COMPILE_ERROR` at the conflicting read. On Windows x64, the development CLI passed 179
tagged checks on 79 sources with `--isolated` and 102 reference checks on
45 sources. Both development and optimized preview DLLs passed the C host.

## Lexical projected references

Call arguments can group field and element places with parentheses. Local
reference declarations can borrow plain record fields and fixed scalar array
elements. A mutable local loan updates the original on assignment or normal
return from a reborrowed call. Root conflicts include access through siblings,
and scope exit releases the lexical loan.

A function can return a shared or exclusive reference to a plain record field
or an indexed element of a borrowed fixed scalar array. The compiler checks the
returned place against the selected input. Direct fields can be scalar, array,
or record values. Alias declarations and forwarded calls preserve the
projection. Returns that choose among top-level fields of the same input carry
a checked ordinal to the caller. A fixed nested path uses its static field
sequence. An array result carries the index evaluated in the callee as a
checked scalar. A reference declaration can also select its lender's place in
an `if` or `switch` expression.

The final Windows development CLI passed 214 tagged checks on 94 sources,
including the worker checks, and 102 reference CLI checks. The configured
project and the managed AppContainer returned identical JSON for the array
bounds diagnostic. The development and optimized revision 2 hosts both
returned 42 through the projected reference and checked the trap source
position for an out-of-range index.

The shared [projected-reference fixture](../../tests/embed/projected-reference.brc)
selects a forwarded element loan or a direct one, updates the selected element,
and reads the original array after the loan's scope ends. Both paths return 42.
The configured CLI and managed AppContainer emit the same bounds diagnostic for
an invalid forwarded index. The revision 2 C hosts check the same source byte
offset using the same fixture. The Windows CLI passed 250 tagged checks on 108
sources with `--isolated` and 102 public reference checks on 45 sources.

The [nested record fixture](../../tests/embed/projected-record-reference.brc)
chooses between different nested fields of one borrowed record and writes back
through the selected reference. Ordinary CLI, configured CLI, the Windows
worker and both revision 2 C host builds return 42 for each branch and
report an empty-input bounds trap at the same source byte.

## Buffer views returned through helpers

A shared Buffer formal can return a read-only byte view using
`bytes::view(ref b)` or `brownie::bytes::view(ref b)`.
Calls and forwarding keep the caller's original Buffer borrowed while the result
is live. The typed compiler lowers the formal to the existing byte-view ABI.
The tests check successful forwarding and rejection of mutation while a returned
view is still in use, an exclusive Buffer formal, and a byte view supplied as a
Buffer argument.

## Status of the 32 original cases

The [design baseline](../design-baseline.md#source-provenance) identifies the
v0.3.0 archive by SHA-256 and records 32 acceptance cases and 29 examples.
The original case inputs, expected outcomes and policy/entry envelopes were
unavailable for this audit. The retained ABI, catalog and policy extracts
cover individual contracts. They do not supply the original 32-case corpus.

**Directly matched: 0. Unverified against the originals: 32.** The executed
cases above establish the listed standalone behaviors. They cannot establish
which numbered original cases pass, fail or require further implementation.
V01 remains open.
