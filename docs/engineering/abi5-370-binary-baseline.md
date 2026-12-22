# Binary parsing controls for Brownie C 3.70.0

The [portable corpus](../../tests/embed/abi5_binary_370.json) complements the
[rule observations](abi5-370-rule-baseline.md) on the [frozen SDK](abi5-370-baseline.md).
Keep the fixtures and runner fixed when evaluating a trusted candidate.
From the repository root on Linux AMD64, run

```sh
python3 -B tools/verify_binary_baseline.py build/sdk5 --require-lane 32 --web build/web5
python3 -B tools/verify_binary_baseline.py build/sdk5-reference
```

The [runner](../../tools/verify_binary_baseline.py) compares actual SDK
events and regenerated inputs to the fixture. Native-only `--dump` prints
a capture without comparing to disk. Keep it separate from the baseline.
The [Node adapter](../../tests/embed/abi5_binary.mjs) loads the installed
scalar.mjs and scalar.wasm through the module's inspection path.

## Replay format

Each group supplies source, output type, Linux input limit and cases.
Repeat the hex pattern from byte zero and truncate to size bytes. Empty
patterns represent empty input. Key events by group/id. Compare decimal
value strings, outcome, error, reason, source byte offset and Fuel.
A host denial has only outcome and error. Handles and generations are
local to each approval. The Linux probe checks untouched output on denial.

| Cases | Input and independent checks |
|---|---|
| 224 | Signed and unsigned reads at offsets 0–7, exact and one byte short. Single bytes have no endian suffix. Wider 16/32/64-bit reads cover both orders. Python decodes the expected integers. |
| 2 | Exact and out-of-range half-open byte span. |
| 15 | Byte sums from empty through 1 MiB + 1, including both sides of 16, 32 and 64 bytes. Check repeated 0–255 cycles by arithmetic. |
| 70 | Field sums at stride/offset 2/0, 4/1, 5/3, 8/2 and 64/60. Each layout includes a partial final record. |
| 19 | [Ledger](../../examples/v3/ledger.brc) with big-endian magic, item count, little-endian prices and sum modulo 251. Every strict prefix, incorrect length, checksum, order, quantity and count limit are covered. |

Linux checks 193 returns, 118 traps, 18 named failures and one denial.
Direct Wasm compares the same 330 inputs. Its 64 KiB cap requires denial
for 65,537, 1,048,576 and 1,048,577 bytes. The first two differ from Linux.
The web host receives the full input and checks the limit before VM access.

## Framed input

Only native exposes stream v1. Each schedule stores the entire hex stream,
chunk lengths and first output capacity. All subsequent capacities are one.
Repeat final on retries with the unconsumed suffix. Each call records
`[status, consumed, produced, index, state, detail]` as defined in
brownie_v5.h. Compare emitted results to the corresponding standalone
ledger events, including the completed prefix before a terminal error.
The 52-byte sequence contains valid, bad-checksum and excess-length
frames. Test all 51 single splits, whole, bytewise, mixed, zero initial
capacity, short header, short body and oversized length.

## Recorded evidence

Both commands passed on the frozen 3.70 Linux pair with Node 26.15.1.
Native accepted modes 0, 1, 16 and 32. Reference accepted 0 and 1.
Requiring 16 on reference failed as expected. Mode selection does not
imply vector execution for every input. Short inputs and unsupported
layouts can use scalar operations. Native stream schedules passed 58/58.
The existing abi5_bulk.c and abi5_composition.c checks passed with GCC
C11, -Wall -Wextra -Werror, including 11,550 projected-field cases.
Static contracts passed. A second native capture matched byte for byte.

- Corpus SHA-256 `363ecd2e23af6c8d1e35500c214c349acb2bbecbc36a0619c630e1acf4a08789`
- Scalar Wasm SHA-256 `d09dbf5a0e907f5648b5a5660478e459a32c9e8e912fb1c3d848380b4f840554`

No browser Worker, new compiler build or timing claim is covered.
