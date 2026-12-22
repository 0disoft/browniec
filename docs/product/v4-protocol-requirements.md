# Binary data and protocol requirements · v4 preparation, stage 9

**Status** — Proposed behavior for the initial bounded parsing profile.
No new grammar, layout encoding, ABI, global limit or protocol is approved.
The [migration register](../engineering/abi5-370-contracts.md) preserves
C10 and C12 during the Fairy C port. C42 reserves additional framing for
a separate Brownie design. Never reinterpret stream v1's four-byte
little-endian prefix. Begin implementation only after the stable toolchain
port and parity checks.

## Required behavior

P01–P05 define what may be read. P06–P07 constrain suspension and ownership.
P08–P09 apply to every path, including invalid input. The source anchors
refer to 3.70.0 at b2e7fdd0. Each ID links to one or more
[proposed acceptance cases](v4-protocol-acceptance.csv).

### P01 · Variable fields

Wire fields are fixed integers. Require explicit length units, a finite maximum and a zero-length policy. Check the enclosing remainder before reading or reserving storage.

[tools/abi5/grammar.ebnf:7](../../tools/abi5/grammar.ebnf#L7) · T01, T02, T03, T04, T18

### P02 · Length prefixes

Stream v1 reads four little-endian bytes. Require explicit width, byte order, units and whether the prefix counts toward the declared size. Reject impossible sizes as soon as known. Never consume a following frame to satisfy an inner length.

[tools/abi5/composition.inc:171](../../tools/abi5/composition.inc#L171) · T05, T06, T07, T18

### P03 · Optional fields

Offsets currently advance by a static width. Presence must follow a previously validated version or flag. Preserve absent versus present zero. A declared but truncated field is an error.

[tools/abi5/layouts.fy:56](../../tools/abi5/layouts.fy#L56) · T08, T09, T10, T11, T14

### P04 · Conditional layouts

The ledger checks one version manually. Require an unambiguous branch for each supported discriminator and an explicit unknown-case policy. Read only the selected branch and enforce its exact boundary.

[examples/v3/ledger.brc:21](../../examples/v3/ledger.brc#L21) · T08, T11, T12, T13, T14, T15, T19

### P05 · Nested records

Projection metadata assumes a fixed stride. Bound nesting depth, siblings and total expanded elements independently. Validate each child inside its parent. Keep fixed projections eligible for existing kernels only when their invariants hold.

[tools/abi5/ir.fy:120](../../tools/abi5/ir.fy#L120) · T01, T02, T03, T16, T17, T18, T20, T25

### P06 · Incremental parsing

The current reader waits for the whole body. Require resumable progress within a frame, exact consumed and produced counts, a final-input distinction and bounded pending state. Never emit an unfinished frame or replay a completed one.

[tools/abi5/composition.inc:189](../../tools/abi5/composition.inc#L189) · T05, T10, T21, T22, T23, T24, T27

### P07 · Borrowed views

Support read-only call-scoped access to a complete contiguous field without an extra payload copy. Retain only bounded owned state across calls. Output pressure and fragmented input must not require the caller to preserve consumed memory.

[tools/abi5/composition.inc:179](../../tools/abi5/composition.inc#L179) · T21, T22, T23, T28

### P08 · Cost proof

Existing reductions charge bytes. Before strict approval require finite worst-case Fuel, retained bytes and work per frame and per feed. Include partial reads, branch maxima, repeats, diagnostics and rejection paths. No reset on fragmentation.

[tools/abi5/proof.fy:223](../../tools/abi5/proof.fy#L223) · T17, T21, T25, T26, T27, T28

### P09 · Structured errors

A VM site identifies source code. Also distinguish frame index, input byte position, field path, nested index, failure class and known required versus available bytes. Preserve source location separately and omit raw data by default.

[tools/abi5/vm.fy:90](../../tools/abi5/vm.fy#L90) · T04, T06, T07, T10, T13, T14, T15, T16, T18, T19, T20, T24

## Worked fixture for T01–T28

These bytes are synthetic acceptance data. The first 20 rows contain hex
with whitespace for readability. The remaining eight specify schedules
or approval checks. Use the following conventions only for this fixture.

| Field | Interpretation |
|---|---|
| Prefix | Unsigned 16-bit big-endian body length, excluding the prefix, 3–30 bytes |
| Common body | One version byte (1 or 2), then one kind byte (1 list, 2 status) |
| Version 2 only | One flags byte. Bit 0 adds an unsigned 16-bit little-endian sequence immediately after flags. Other bits must be zero. |
| List | One count byte, 0–3 children. Each child has one tag byte, one length byte and 0–6 opaque data bytes. |
| Status | Exactly one unsigned 16-bit big-endian value |
| End | No trailing bytes inside the body. The next prefix belongs to the next frame. |

The largest list body is 2 + 1 + 2 + 1 + 3 × (2 + 6) = 30 bytes.
The root counts as depth one and the children as depth two. No child
contains another list. Empty data must still advance through tag and length.
T17 occupies 32 bytes with the prefix. It has 31 possible single cuts.

### Failure and progress rules

- All offsets and indices start at zero. Frame-relative offsets include
  the prefix. Add the frame's stream start for absolute positions. Report
  the offending field start for invalid values and the first missing byte
  for shortage. Never interpret an ABI 5 source offset as an input offset.
- Check prefix bounds before dispatch. Check required fields in wire order,
  then exact end. Reject an impossible child extent immediately even when
  more stream bytes exist. In T18, byte 8 belongs to the next frame and
  cannot complete the first one. Do not guess a new synchronization point.
- A still-possible incomplete field waits for input until final. Between
  frames, final with no pending bytes completes normally. Preserve valid
  preceding outputs on a terminal error. Retry with only the unconsumed
  suffix and repeat final on the last chunk. A completed frame waiting
  for output must survive caller buffer reuse without reevaluation.
- Bound frame bytes, field lengths, repeat counts, nesting, total children,
  retained bytes, diagnostic size and frames per feed before activation.
  Charge every visited child, length check and data scan. Use the maximum
  applicable branch cost and checked sums and products. Reject an unbounded,
  overflowing or non-progressing path. A frame cap alone cannot bound an
  unlimited stream. Limit per-call work and allow the host to stop it.
- Preserve logical frame Fuel across splits. Bound transport work separately
  including empty retries. Waiting must not renew the deadline or approval.
  A supported contiguous borrow path must not copy merely to construct a
  field view. Retention across calls requires an explicit ownership boundary.
  Pass only complete validated values to [policy decisions](v4-policy-requirements.md).

## Existing controls and limits

The [ten selected native observations](v4-protocol-controls.csv) come from
the [stage 5 corpus](../../tests/embed/abi5_binary_370.json). Repeating the
[two baseline commands](../engineering/abi5-370-binary-baseline.md) matched
330 inputs each on Linux native, reference and direct scalar Wasm, including
target-specific denials. Native alone matched 58 stream schedules.
The 13-byte ledger checksum failure reports source offset 650.
The [stage 6 import counts](../engineering/measurements/abi5-370/imports.csv)
observed zero imported copy bytes on a complete 1 MiB body and 1048576
on a split body. This excludes inlined copies.

The current [field reducer](../../tools/abi5/bulk.fy#L87) uses one stride
and offset per projection. Keep its fixed-width controls. Neither SIMD
support for variable fields nor Worker streaming is assumed. No proposed
case is an execution pass for Brownie C v4.
