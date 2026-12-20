# Fixed-width arithmetic in Brownie C 3.27.0

Ubuntu Linux AMD64, 2026-12-21. Both profiles used Fairy C v2.102.0
and GCC 15.2.0. Library SHA-256 digests follow.

| Profile | SHA-256 |
|---|---|
| Native | `8e80f7f428a80563572c852e827733f7979d7a7477e8f18bdb1e93f0f38c0313` |
| Scalar reference | `437cae3cb7a8965703309a9cbebe03301e1201bca23e56a5c2da52d4a834c1cf` |

## Representation

The pinned Fairy compiler lacks checked u64 operations. ABI 5 carries the
bits in i64 and uses the unsigned C primitives in `tools/abi5/cell_codec.h`.
Fairy owns width checks, division guards, overflow decisions, comparison,
saturation and conservative interval arithmetic. Negative bit carriers
sort after nonnegative carriers in the unsigned domain. An interval width
is computed before narrowing a proven count to the Fuel limit.

`tools/build-abi5.py` selects the shared raw scanner and signed guards.
The root CLI keeps its own staged lexer and metering. The standard library
digest depends on the set of imported modules, so the engine imports
`std::vec` explicitly after removing the legacy static image dependency.
Review the adapter when changing the boundaries of those shared functions.

## Checks

```sh
python3 -B tools/build-abi5.py
python3 -B tools/build-abi5.py --reference
/usr/bin/python3 -B tools/verify-abi5.py build/sdk5
python3 -B tools/verify-abi5-reference.py build/sdk5 build/sdk5-reference
```

Both generated engines passed `fairyc check --locked`. The reference
comparison exercised 11,550 field projections and 7,584 guard and loop
rows. The following additional checks used both profiles of this version
and the [3.26.0 baseline](abi5-instruction-layout.md).

- The 6,150 rows printed by `tests/embed/abi5_reference.c` matched byte for
  byte across all four libraries. Output SHA-256 was
  `85fb6b9a0c25ebb36294a865e11ee22d9e366f8b36357c7e3fe32cd43932e529`.
  The clock fixture also straddled bit 63 of the absolute tick count.
- `tests/embed/abi5_cells.c` checks decimal and hexadecimal limits, signed
  conversion, wrapping and saturating addition, division and traps.
  `tests/embed/abi5_proof.c` distinguishes unknown and over-budget loops
  and checks five-step ranges across the 32-bit and signed boundaries
  and up to the largest unsigned index.
- Local Python integer oracles checked 9,960 operand and operation cases
  and 3,840 range-approved executions per library. For the latter, two
  helper calls walked opposite directions over half-open index ranges.
  All 15 range policies yielded a bound of 579 and each execution stayed
  within it. These counts describe one-off probes outside the SDK suite.

This evidence covers native Linux execution. Host scratch slices still
require 64-bit pointers. It establishes neither wasm32 stack use nor a
browser build or a performance improvement.
