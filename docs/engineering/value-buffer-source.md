# Private Buffer source operations and argument loans

The typed-source implementation lowers namespace calls to the existing
Buffer value instructions. The implementation and verification below include
private native fixtures and the standalone CLI.

## Standalone CLI contract

Single-file `check`, `inspect` and `run` support owned Buffer values. The
standalone compiler gives allocation failure the distinct type `AllocError`.
A guest can match the error arm, forward the error, or explicitly discard it.
An integer is not an AllocError constructor. Buffer growth returns
`Result<usize, AllocError>` and copying returns `Result<Buffer, AllocError>`.
Quota exhaustion, out-of-bounds access and insufficient Fuel remain run errors.
The standalone limits are 65,536 bytes per Buffer and 1 MiB of accounted
value storage per invocation. Use `--fuel 16000000` for the tagged VM.

The [bounded Buffer result](../cli/configuration.md#bounded-buffer-result)
profile adds a verified `Buffer` entry return. It shares the standalone source
and value-flow proof. The verifier requires exactly one live value slot at
the return site.
The VM pauses at the return site and keeps the root live while it checks the
output limit, admits both allocations against the same quota, and prepays
the copy. Later advances copy up to 256 bytes into the private destination
without additional Fuel or allocation. The invocation then uses the same
staged cleanup for success, failure and cancellation. The CLI publishes only
after cleanup completes and a final cancellation check. The Engine's scalar
entry retention rejects this CLI-specific profile.

In v0.57.0 the CLI starts a monotonic deadline after source acquisition.
`compile_buffer_output_limited` charges the source length before the staged
signature scan. It passes the remaining balance to the lowering meter and
returns its balance to the caller. `fits_values` checks distinct types before
`retain_buffer_output_metered` verifies the candidate, prepares scratch and
frame layouts, and charges one 4,096-unit metadata stage to seal the fixed
snapshot. The workspace cap covers metered lowering allocations. Process
RSS, the fixed compiler structures and the VM value quota are separate.
See the [CLI limits](../cli/configuration.md#bounded-buffer-result).

The v0.54.0 CLI passed `tools/verify-buffer-output.py` in locked low and
optimized builds with MSVC 14.52 on Windows AMD64 and Clang 21.1.8 on Ubuntu
WSL2 AMD64 (glibc 2.43). The verifier checks byte-exact output up to
65,536 bytes, the Fuel boundary and output-limit precedence. The Windows
`tools/verify-value-bottom-smoke.py --selection invocation --profile all`
probe checks individual advances and cancellation before, during and after
copying in both native profiles. The optimized Windows executable passed
`tools/check-cli-contract.py`, and both Linux executables passed
`tools/verify-linux-cli.py --configured-isolation`. Old and new C SDK hosts
and libraries passed all four pairings against the local v0.53.0 candidate
on each host, with identical public exports (49 on Windows and 38 on Linux).

Two cold Clang optimized builds reached Fairy C's shared 60-second C build
deadline on this WSL host. An isolated compiler with a longer deadline
populated ccache 4.12.3. The pinned Fairy C v0.39.0 then built using all 36
cacheable objects as direct hits. The two optimized executables were
byte-identical, with SHA-256
`ed6dc684e7714fe72ca57f0d4ba553dc9cbf825e83fa5c0f7207464c8e67030e`.

`tools/verify-standalone-alloc-error.py` builds a verifier-only native image
with the pinned SDK allocator. Control runs reserve space and copy a Buffer.
Each injected run denies one backing allocation and checks the error arm,
original length and original byte in the same guest program. The production CLI has no injection hook.

## Private call contract

Both `bytes::` and `brownie::bytes::` select the same private operations. The
leading namespace must not resolve to an active local binding. In the table,
`b` and `s` have exact type `Buffer`, `i` and `n` are `usize`, and `v` is `u8`.
Reference prefixes are required source syntax, not first-class reference values.

| Call (either namespace) | Result | Effect / lowering |
| --- | --- | --- |
| `bytes::empty()` | `Buffer` | New empty owner; EMPTY95. |
| `bytes::copy(ref b)` / `bytes::copy(ref view)` | `Result<Buffer,u8>` | [Owned Buffer copy](value-buffer-copy.md) or [selected view copy](value-view-copy.md), retaining the source. |
| `bytes::view(ref b)` | `ref u8[]` | [Readonly lexical view](value-view-source.md), ranges, length/index and ordered cleanup. |
| `bytes::len(ref b)` | `usize` | Retain owner; LEN99. |
| `bytes::read(ref b, i)` | `u8` | Read initialized byte; READ100. |
| `bytes::write(ref mut b, i, v)` | `void` (no value) | Write initialized byte; WRITE101. |
| `bytes::push(ref mut b, v)` | `Result<usize,u8>` | New length on success; PUSH102. |
| `bytes::reserve(ref mut b, n)` | `Result<usize,u8>` | Actual capacity on success, length unchanged; RESERVE103. |
| `bytes::append(ref mut b, ref s)` | `Result<usize,u8>` | New destination length on success. A Buffer source uses APPEND104. A readonly `ref u8[]` source uses APPEND_VIEW112. Both preserve the source. |

Types use canonical exact catalog nodes. Scalar operands must have the stated
types; contextual integer literals do not authorize conversion of an already
typed `i32` index or `usize` byte. Growth returns exactly `Result<usize,u8>`,
not a boolean or a public allocator-error wrapper. The existing native contract
uses error byte `1` for allocator failure; bounds, Fuel and hard-quota failures
remain execution errors. See [Buffer execution](value-buffer-execution.md) for
native ownership, publication and Fuel details; this source layer adds no opcode
or Fuel schedule.

## Read-only methods

The private source accepts `b.len()`, `b.view()` and `b.copy()` on an exact
`Buffer`, including grouped receivers and owned temporaries. All three require
empty parentheses and evaluate their receiver once. They share the same loan,
operation and cleanup as `bytes::len(ref b)`, `bytes::view(ref b)` and
`bytes::copy(ref b)`. `view()` retains the selected root and accepts the existing
view suffixes. `copy()` keeps the source live and returns the same must-use
`Result<Buffer,u8>`. A terminal receiver validates the method and its empty
argument list while carrying forward the existing terminal control edge.

Windows development and /O2 verified all three methods and their namespace
counterparts through both source lowerers. Independent verification and VM
execution returned 42 for each pair, with matching instruction, register and
selected opcode counts. Rejection cases cover extra arguments, missing
parentheses, a view receiver, discarded Result obligations, an overlapping
exclusive loan and malformed terminal method syntax. Both smoke images passed
15 checks. Local receipt:
`build/value-bottom-smoke/20261127T120647Z-8b_hcmxu/receipt.json`.

## Methods with arguments

The private source also accepts `b.read(i)`, `b.write(i, v)`, `b.push(v)`,
`b.reserve(n)` and `b.append(ref s)`. Both lowerers evaluate the receiver once
and open its loan before evaluating any explicit argument. Mutation requires a
mutable binding or an owned temporary. Append keeps the explicit shared
`ref` prefix on its source. Exact operand types, Result obligations and
temporary-owner cleanup follow the namespace call contract.

A terminal final argument ends the pending method and retains the original
control edge without emitting the operation. A terminal write index checks its
byte in a private candidate with the receiver loan still active. A terminal
method receiver checks its explicit arguments from the receiver's entry
bindings without opening a receiver loan or publishing the operation.

Both Windows profiles passed the 17-check smoke fixture. For both source
lowerers it compares method and namespace execution result (42), total
instruction and register counts, and counts for thirteen selected opcodes.
Coverage includes ordered and once-only arguments, nested shared loans,
temporary receiver/source cleanup, terminal final arguments and rejections
for conflicting loans, invalid arity/types and unused Results. Local receipt:
`build/value-bottom-smoke/20261127T121509Z-b_sh_xjx/receipt.json`.

## Appending a readonly byte view

The namespace call and `b.append(ref view)` accept the same readonly byte
view expressions, including ranges and views over temporary Buffers. The
destination loan opens before the source expression runs. The existing
APPEND_VIEW112 instruction copies exactly the selected window and reports
the destination's new length on success. The compiler closes the temporary
view capture after append. Named source views stay usable, and an anonymous
source owner is dropped when its last capture closes. The destination and
any possible source root must be distinct, even for an empty source window.
The operation reuses the existing instruction's allocator, quota and Fuel
contract.

## Argument lifetime and ownership

Arguments evaluate once, left to right. After evaluating the receiver, lowering
opens its shared or exclusive loan before evaluating any later argument. Append
then evaluates its source. Buffer loans close in reverse order immediately
before instruction emission, restoring the enclosing loan masks exactly.
A captured readonly view stays live through APPEND_VIEW112.

`State.reads` and `State.writes` are compiler-only masks over live exact Buffer
slots. Shared loans can nest on the same slot; an exclusive loan conflicts with
any loan on that slot. Snapshots preserve the masks and continuing joins require
them to match. Loan checks block overlapping moves, assignment, discard and
scope cleanup. They create no guest handle, runtime lease or owner alias; the
independent scalar/value CFG admission remains required for executable code.

A named shared receiver may be immutable. A named mutation receiver must be a
live mutable binding (`var`); `ref mut` alone cannot make a `let` mutable. Owned
temporary receivers are allowed, including mutation of `ref mut bytes::empty()`.
They stay live through argument evaluation and are dropped after the operation.
Append likewise drops a temporary source after emission, retaining named owners.
Self append rejects even for an empty Buffer: its shared source conflicts with
the destination loan, and the lowering helper also rejects identical slot IDs.

For example, `bytes::read(ref b, bytes::len(ref b)-1)` permits nested shared
access. `bytes::reserve(ref mut b, bytes::len(ref b))` rejects because the receiver
is already exclusively loaned while the length argument evaluates. Compute the
length before starting that call. Effects on distinct owners remain possible.

Loans follow control flow through argument expressions. Continuing branches and
successful `?` propagation retain enclosing loans until the call completes.
Explicit return abandons the pending call and clears its loans before evaluating
the return operand; propagated failure clears loans for function cleanup.
Break/continue restore the target loop's entry masks before cleaning transferred
scopes and anonymous values. Thus an inner loop entered during argument
evaluation preserves the enclosing call's loan, while an exit abandoning that
call releases its inner loans. Clearing a loan never acknowledges a Result or
restores a moved owner. Function boundaries require empty loan masks.

## Typed boolean short circuit

`&&` and `||` require `bool` operands and produce `bool`; `&&` binds more tightly
than `||`. Lowering stores the left value in a scalar slot and emits a forward
guard: false skips the RHS for `&&`, true skips it for `||`. The RHS is still
compiled and type/ownership checked. Only its selected runtime path executes;
calls, Buffer effects and propagation on the skipped path do not execute.

Evaluated and skipped paths use the existing branch join. If the RHS moves an
owner, the skipped path explicitly drops the still-live owner and
the joined binding is Dead. Subsequent use rejects until legal mutable
reinitialization. No runtime drop flag, owner resurrection or loan bypass is
introduced. Cleanup must also respect any enclosing argument loan.

Result handling is separate from copyability and ownership. Growth results must
be acknowledged by the existing predicate, match, propagation, explicit discard
or transfer rules. A Result handled only on the RHS remains pending on a skipped
edge: conditional `.is_ok`/`.is_err` does not acknowledge it on every path.
Joins union pending obligations; implicit cleanup cannot discard a pending
Result. Loop summaries retain their existing intersected kills, unioned
generation and monotonic requirements, including second-iteration checks. See
[typed loops](value-loops.md). Passing a captured Result to a call transfers its
obligation only after CALL emission, so an exit during later argument evaluation
cannot silently discharge it.

## Verification and remaining work

Implementation commit: `e8d2a7d`. Run
`python -B tools/verify-value-buffer-source.py --batch source --profile development`
and the release counterpart; use `--batch native` for the disjoint emitter/VM
selection. The four batch/profile combinations use separate locked mirrors and
output directories and can run concurrently. `--discover` only lists identities.

Development and release each passed 12 groups: seven source/boolean/loop/depth
groups and five emitter/VM groups, with 62 new guest programs (30 success and 32
rejection). The existing admitted 32/rejected 33 conditional fixture remains
byte-identical and executes in both profiles without native stack overrides.
All 217 inputs match checkout and committed Git raw bytes; all 206 production
modules use LF. No historical result reuse or native override was used. See
[Windows evidence](../evidence/value-buffer-source-windows-20261107.json) and the
[input manifest](../evidence/value-buffer-source-inputs-windows-20261107.json).

The source fixture initially reused an active outer name in a later switch
payload. Its corrected payload name preserves the no-shadowing contract; both
final profile runs use that corrected fixture. Loan rejection also covers the
native lowering helpers and direct ownership handoff before any publication.

Successor: [owned copy](value-buffer-copy.md) now connects `bytes::copy` through
the same private source/owner rules. Its evidence is recorded separately.

Remaining work includes first-class references,
public AllocError and intentional public source/CLI/capability
admission, text/I/O and broader host/runtime composition. Actual allocator/OOM
failure injection, full language/public CLI/native Fuel matrices, Linux, general
performance and clean-machine delivery were not run. Existing opcode prices and
Fuel default256/ceiling16000000 remain unchanged. Local commits only; no push,
release or deployment. The full implementation objective remains open.
