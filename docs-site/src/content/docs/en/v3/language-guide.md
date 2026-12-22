---
title: v3 Language Guide
description: Compact reference for Brownie C 3.70.0 (ABI 5) v3 syntax, types, error handling, packed layouts, and record field operations.
---

Brownie C v3 is designed for bounded rule evaluation and binary record inspection. It is separate from the legacy `browniec` (`module main;`) syntax.

## File Structure and Restrictions

- Write UTF-8 source with ASCII identifiers.
- Declare `layout` blocks first, then helper functions, then **exactly one `rule`**.
- Helpers can call only earlier helpers. **Recursion, imports, implicit host effects, semicolons, and variable shadowing are not allowed.**
- End each statement with a newline or closing brace. Every control path must end in `return` or `fail`.

## Bindings and Types

- Immutable binding: `x := expr`
- Mutable binding: `var x: i64 = 0`
- Scalar types from `./brownie limits --json`: `bool`, `i8`, `i16`, `i32`, `i64`, `u8`, `u16`, `u32`, `u64`, `index` (64-bit unsigned index/range type).
- Input view type: `bytes` (exclusive to the entry `rule`).
- Untyped integers default to `i32` when no integer context exists. Arithmetic traps on overflow; use explicit widening conversions or checked `narrow[T]`.

## Control Flow and Errors

- `while` loops require a positive literal upper bound.
- `match` checks variants in `some`/`none` or `ok`/`err` order. Only helpers can return variants; use `try` with matching failure types.
- Rules return a scalar value or abort explicitly with `fail ReasonName`.

## Slices, Packed Layouts, and Record Aggregations

- Pass local arrays to slice helpers, or use `edit` at both declaration and call site for mutation. Views never escape.
- Packed fields wider than 1 byte require explicit endianness (`le` or `be`), such as `u16be` or `u16le`.
- Read a full record with `header := read[Header](packet, 0)`. Partial trailing records trap before iteration, so guard lengths explicitly when you want a named `fail` reason.
- Spans represent the `bytes` input or a half-open subrange (`packet[start..end]`).
- `find` returns the span length on a miss; `min` and `max` trap on empty spans.
- Aggregate projected integer fields (8-, 16-, or 32-bit fields in a 1–64 byte packed layout) using `records[P](span).field` inside `sum(i64, ...)`, `min`, `max`, `count`, and `find`. Projected `find` returns a relative record index (or the record count on a miss), and partial records trap even if an earlier record matches.

## Formatting and Diagnostics

Run `./brownie fmt` or `./brownie fix` and inspect stdout before writing to a new file. Run `./brownie explain E1204` to read diagnostic code details. Any changed source byte produces a new deployment digest and requires fresh approval.
