# Brownie C 3.3 generation guide

Write UTF-8 source with ASCII names. Declare layouts first, then helpers,
then exactly one rule. Only earlier helpers can be called. No recursion,
imports, implicit host effects, semicolons or shadowing. End each statement
with a newline or a closing brace. Every path must return or fail.

```text
rule shipping(total: i32): i32 {
    if total < 0 {
        fail InvalidTotal
    }
    if total >= 30000 {
        return 0
    }
    return 3000
}
```

Use `x := expr` for immutable bindings and `var x: i64 = 0` for a
mutable wide accumulator. Arithmetic traps on overflow. Use an explicit
widening conversion or checked narrow[T]. Untyped integers default to
i32 without integer context. Indices and half-open range bounds use
index. A while requires a positive literal limit. Use match in some/none
or ok/err order. Only a helper can return a variant. Use try with matching
failure types. A rule returns a scalar or uses fail with a reason name.

Pass a local array to a slice helper or use edit at both declaration and
call for mutation. Views never escape. Only an entry rule can consume
bytes. Packed fields wider than one byte require le or be. Bind a whole
record with `header := read[Header](packet, 0)`. Partial records trap
before iteration. Guard lengths explicitly for a named rejection.
A span is the bytes input or a half-open subrange. find returns the span
length on a miss. Empty min and max trap. Use records[P](span).field in sum(i64, ...), min, max, count and find.
Select an 8-, 16- or 32-bit integer field in a 1–64 byte packed layout.
Min and max preserve the field type. Match the needle type exactly.
Projected find returns a relative record index or the record count on
a miss. Partial records trap even on an early match.

Use grammar.ebnf for syntax and examples/ for complete rules. Run
`brownie check file.brc --json`, then `brownie explain E1204` for a
diagnostic. Review stdout from fmt or fix before saving to a new file.
Changed source bytes require new deployment approvals. Input limits
and execution costs are described in the SDK README.
