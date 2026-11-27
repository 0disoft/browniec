# Terminal Buffer and view operands

Private retained-value source now propagates a terminal expression through final
Buffer/view operands. The actual return, break or continue edge performs its
existing checked cleanup. The enclosing byte operation is not emitted, and no
consumer tries to read or capture an absent value afterward.

```c
module main;
fn i32 main() {
    var b = bytes::empty();
    _ = bytes::push(ref mut b,
        if (true) { return 42; } else { return 0; });
}
```

## Admitted positions

Both `bytes::` and `brownie::bytes::` retain the existing explicit prefixes and
exact types on every continuing operand.

| Position | Terminal behavior |
| --- | --- |
| Sole `ref` receiver of len/copy/view | Require `)`; do not begin a receiver loan or allocate a result/view. |
| Namespace or method receiver of read/write/push/reserve/append | Check the remaining arguments at their exact types in a private candidate. Preserve the original exit without opening a receiver loan. |
| Final read index, push byte or reserve count | Require `)`; retain prior receiver evaluation, omit the operation. |
| Write index | Check the following byte as `u8` with the existing receiver loan in a private candidate. Preserve the original exit and omit WRITE. |
| Final write byte | Preserve receiver/index evaluation; require `)`, omit WRITE. |
| Final append `ref` source | Preserve the destination loan/effects; require `)`, do not begin another loan or APPEND. |
| View index or range upper endpoint | Preserve receiver capture and any lower endpoint. Require `]` and omit READ/RANGE. |
| Slice receiver with both bounds omitted | Require `[..]` without capturing a receiver or emitting a range. |
| Terminal receiver followed by an explicit index or range bound | Check each explicit operand as `usize` in a private compiler candidate, then preserve the terminal edge. |
| Slice lower endpoint with the upper bound omitted | Preserve receiver capture. Require `..]` without computing the default length or emitting a range. |
| Slice lower endpoint followed by an explicit upper bound | Type-check the upper endpoint as `usize` in a private compiler candidate. Keep the original terminal edge and omit every upper-endpoint instruction. |

Prior receivers, captures, scalar work and effects are real and evaluate once.
Their function/loop cleanup already knows the active values and views. A terminal
path must not subsequently call the ordinary operation's loan-end, publication,
result capture or receiver-drop helpers. No pinned root is moved and no owner is
fabricated. Declared/contextual type nodes may already be interned; they are not
runtime values or result destinations.

Owning, tagged, shared-view and void returns keep their original rules. Result
failure propagation inside an operand still abandons and cleans the pending
receiver. Break/continue restore the target loop's loan masks and close departed
captures; classic-for continues still execute the real post step. Later legal
Buffer mutation observes that those transient loans/views have ended.

## Grammar and rejection

A terminal receiver checks explicit indices and range bounds with the bindings
from before its postfix expression. A terminal slice lower endpoint checks
an explicit upper endpoint with the bindings from before the lower endpoint.
The temporary candidate owns its IR, binding, branch and loop state. Calls or
loop transfers in a checked operand cannot change the emitted program or the
already recorded exit. The write byte uses the same checking path with the
bindings and receiver loan from before the index. If a namespace or method receiver
terminates first, checking starts before the receiver with no receiver loan.
Append still checks the source's shared `ref` prefix and Buffer loan.
Early bottom cannot repair a missing argument, wrong arity or closing delimiter.
Ordinary void CALLs remain distinct from bottom. Missing reference prefixes,
immutable mutation, pins, overlapping loans and unhandled Results still reject.
Trailing invalid or unreachable statements are not silently skipped.

There are no new instructions, runtime fields, existing prices, public gates,
source/operand/depth capacities or Fuel changes (default256/ceiling16000000).

## Verification

Five new groups contain 41 successful guest compilations/executions and 44
rejections. Every successful guest independently verifies before the VM returns
42. Compact per-function opcode histograms check omitted byte/view operations,
return/read/capture/drop counts and real nonzero cleanup. Runtime sentinels check
both branch choices, a real receiver CALL, once-only index/lower-endpoint effects,
temporary owners, selected shared returns, Result failures and loop transfers.

Development evidence reuses four passing groups from an initial frozen module
and one corrected group from a second frozen module. The sole correction gives
an ambiguous `.none` its required `Option<i32>` annotation in the fixture. All
production/config bytes, helpers and the four retained group bodies are identical
across the snapshots. No production code or limit changed to accommodate it.
There was no second all-five development run on the final complete module.

Integration runs seven existing development regressions and all twelve release
groups in disjoint locked mirrors through `tools/verify-value-terminal-operands.py`.
The existing checks cover ordinary Buffer operations/loans, ordered view endpoints,
return/propagation, deferred loop-header owners and the unchanged 32/33 fixture.
Unfiltered invocation runs all twelve groups in both profiles.

Implementation `093475d` passed seven integrated development regressions and all
twelve final release groups, complementing the five current worker development
passes described above. All 227 union inputs match checkout and Git raw bytes;
all 216 production modules retain LF. All 220 final worker inputs match the
checkout. The complete combined admitted32/rejected33 fixture is byte-identical
to `edf6d76` and ran in both root profiles. See
[focused evidence](../evidence/value-terminal-operands-windows-20261107.json).

Both locked Windows profiles passed six groups for the omitted-bound slices.
The new tests check both lowerers, independently verify and execute the cases
and their baselines to 42, and match instruction and register counts plus the
selected opcode counts. Malformed delimiters and an explicit upper bound after
a terminal lower endpoint are rejected. The development fixture records
comparison counts from one Program at a time to fit the default stack.
Local receipts: `build/terminal-slice-nyerjpva/{development,release}/receipt.json`.

The explicit-upper successor passed 22 smoke checks in both Windows profiles.
Both lowerers independently verify and execute the explicit and omitted forms
to 42 with equal instruction, register and selected opcode counts. The upper
bound can use an outer local, call a function or contain checked loop transfers.
An invalid bound reports its own type or delimiter error.
Local receipt: `build/value-bottom-smoke/20261127T125915Z-tvsr39sa/receipt.json`.

## Remaining work

General unreachable checking, bottom conditions and subjects, and arbitrary
reference composition
remain open. Fresh loop-carried owners, general aggregates/modules/public
admission, methods/public AllocError and the runtime/host/isolation/embed/platform
inventory remain open. No public CLI, cross-platform, allocation-failure or full
accounting/leak evidence is claimed by this source increment.
