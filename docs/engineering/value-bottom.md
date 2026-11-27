# Terminal value expressions

Private retained-value source now distinguishes a terminal expression (bottom)
from an ordinary void call. An `if` or exhaustive Option/Result switch whose
every arm returns, breaks or continues produces no value on any continuing edge.

```c
module main;
fn i32 main() {
    return if (true) { return 42; } else { return 0; };
}
```

Both branch returns execute directly. There is no join destination, capture,
read or outer RETURN to execute after them. Bottom is compiler control metadata,
not a guest slot, runtime value, public type declaration or new instruction.

## Supported composition

An explicit `Value.bottom` bit is separate from `Value.nothing`. Expected-type
checking accepts bottom in scalar, owning and shared-view contexts; ordinary
capture, scalar conversion, publication and discard helpers reject it so no
consumer can manufacture a value from a terminal edge.

Return, declaration, assignment, explicit discard and value-arm tails propagate
terminal control. Declarations create no binding; assignment creates no store.
The parser uses reserved declaration result 64 and assignment result 256, outside
the corresponding binding and instruction namespaces.

Parentheses, unary operands, constructor payloads, ordinary binary right operands
and CALL arguments propagate bottom. Earlier arguments evaluate once, and the
terminal edge performs checked cleanup with the existing Result obligations.
For a nonfinal terminal argument, the compiler validates the remaining argument
list in a private candidate. Type, arity, reference prefixes and ordered
captures are checked there. The emitted program contains neither the outer CALL
nor work from the later arguments.

For `&&` and `||`, a terminal right operand terminates only the evaluated path.
The skip path restores its binding state and reads the already initialized
boolean destination. Existing branch and loop-effect machinery preserves
break/continue transfers and outer scalar mutations without replaying effects.

Shared and owning returns retain their existing selected-origin and cleanup
proof. Independent canonical IR verification still rejects forged return values.
No verifier, VM opcode, existing price, public admission gate, native frame or
native stack setting changes. Public Fuel default 256 and ceiling 16000000 remain.

Both source lowerers accept `.len`, `.is_some`, `.is_none`, `.is_ok`
and `.is_err` after a terminal receiver. They validate each property name
and carry the same terminal edge through the chain. A `?` anywhere in that
chain still requires an Option or Result enclosing function. When the terminal
operand has a known type, propagation also checks the wrapper family and exact
Result error type using the normal propagation rules. The success payload type
remains available for further suffixes and switch patterns. The compiler emits
no length read, tag test, result slot, CASE, return or cleanup for these suffixes. [Read-only Buffer methods](value-buffer-source.md#read-only-methods)
also propagate a terminal receiver after checking the empty argument list.
Unknown properties and ordinary void receivers still reject.

## Deliberate remaining limits

This is a bounded bottom-expression increment. The
[terminal-operand successor](value-terminal-operands.md) now propagates final
Buffer/view operands, including sole len/copy/view receivers, final byte arguments,
view indices and range upper endpoints. A terminal receiver checks an explicit
index or slice bound in a private candidate. A terminal lower endpoint uses the
same path for an explicit upper endpoint. A terminal Buffer write index checks
the byte argument in a private candidate before preserving the original exit.
That candidate also checks explicit arguments after a terminal namespace or
method receiver. A terminal condition in statement or value `if` leaves the
condition's control edge intact and checks both arms in a private candidate.
The arms use the bindings from before the condition. Their guards, calls and
join destinations stay in the candidate. A terminal `while` condition
checks the body in a private candidate with the loop in scope. In emitted IR,
a condition `continue` reaches the header and a condition `break` reaches the
continuation. With no break, the whole loop is terminal. A terminal binary
operand checks subsequent operators and operands with their ordinary precedence
in a private candidate. An operator with an available scalar operand type
keeps that type requirement. A terminal left operand with no such type gets
its constraints from the operator, the integer context if available, and the
right operand. No operator or short-circuit guard from the checked suffix is
published. When a terminal switch subject has no payload type, an exhaustive
pair of Option or Result patterns may discard the payloads. Both arms are
checked in a private candidate using the bindings from before the subject.
When an argument terminates a call with a declared Option or Result return
type, the arms may bind and check named payloads against that signature. The
type is diagnostic metadata on the terminal edge and the candidate emits
neither a guest CALL nor CASE instructions into the retained Program.
Classic for headers retain their existing pure-expression restriction.
The [void-bottom successor](value-void-bottom.md) now admits private
`return <bottom>;` while keeping ordinary void-CALL/value operands rejected.

Both private lowerers diagnose an unreachable statement tail after `break`,
`continue`, or an explicit return whose operand reaches the return itself.
The compiler checks the original exit first, including Result obligations and
loop backedge ownership, then checks the tail with the bindings and loans from
before exit cleanup. It reports the first syntax or type error in
that tail, or a syntax error at the first unreachable statement if checking
reaches the closing brace, another terminal statement or a checked value tail.
Any provisional instructions and metadata belong to the rejected candidate.

Statement `if` and exhaustive `switch` use the same checker when every arm
terminates. The diagnostic starts from the arm-entry bindings, after evaluation
of the condition or subject. It retires the anonymous switch subject and uses
the outer scope, so case payloads and arm-local bindings cannot leak into the
tail. An `else if` chain checks the tail from the outermost entry.

A terminal standalone block checks its following statements with the
bindings visible at the opening brace. Braces that enclose a continuing
path preserve all ordinary ownership and assignment effects.

Declarations, assignments, returns, discards and expression statements
also check their unreachable tails when an operand ends every path. The
tail uses the statement-entry bindings. An error in the original transfer
takes precedence, and a well-formed tail still reports the first unreachable
statement. Named payloads without an established switch subject type and
remaining nonfinal expression operands are still open.

## Verification

`tools/verify-value-bottom.py` selects ten new groups and sixteen existing
join/view/Result/loop/depth regressions, with disjoint locked development/release
mirrors and default native stacks. The source suite includes both branch choices,
nested terminal tails, Buffer and shared-view cleanup, earlier CALL captures,
short-circuit effects, loop transfers, malformed input and tampered canonical IR.
The former fully-terminal shared-return rejection is now an execution regression.

For quick local regression checks, [optional bottom smoke](value-bottom-smoke.md)
calls the original ten checks and three postfix and slice checks in one native
image per profile. It shares process state and adds a frame. The isolated
boundary checks and focused verifier provide separate coverage.

Implementation `6f39099` passed 26 groups in each Windows native profile: ten
new groups and sixteen focused regressions. Fresh locked mirrors use exact final
inputs, default native stacks and no overrides. The shared-return oracle now
executes the formerly rejected guest; Result and lifetime rejection rules remain.
All 227 union inputs match checkout and Git raw bytes; all
216 production modules are LF. The full admitted32/rejected33 source fixture
is byte-identical to `8757f40` and ran in both profiles. See [focused evidence](../evidence/value-bottom-windows-20261107.json).

For terminal receiver properties, the Windows development and /O2 fixture
executables ran four groups in fresh processes with default stacks. The new
group executes all five properties through both lowerers and checks exact
return and Buffer drop counts, zero tag tests and zero view length reads.
It also rejects seven invalid forms. The other groups cover terminal operands,
unreachable source rejection and the combined 32/33 conditional-depth fixture.
The fixtures use locked mirrors and the production Windows clock companion.
Local receipts: `build/value-bottom-properties-7ug15y53/{development,release}/receipt.json`.

For terminal `?`, both locked Windows profiles ran five groups in fresh
processes on the default stack. The new group checks Option and Result through
both lowerers, with the same instruction, register, CASE, return and drop
counts as the corresponding sources without `?`. Both programs execute to
42. Four groups cover receiver properties, propagation rejection, regular
chained propagation and the 32/33 depth fixture.
Local receipts: `build/terminal-propagation-amhzd0w2/{development,release}/receipt.json`.

Chained terminal properties and `?` passed the same five groups in fresh
Windows development and /O2 builds. The mixed Result chain matches the
source without suffixes in instruction, register, CASE, return, drop,
tag-test and length-read counts. Both lowerers still reject an unknown
property and propagation in a scalar function after a valid suffix.
Local receipts: `build/terminal-postfix-mmptz4cu/{development,release}/receipt.json`.

This increment does not establish full bottom syntax, public CLI admission,
Linux/macOS, restricted execution, embedding or the remaining runtime/host work.
