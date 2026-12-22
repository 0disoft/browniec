# Brownie C 3.70 migration contract register

The [50 decisions](abi5-370-contracts.csv) refer to source lines at
b2e7fdd0. The [measured surface](abi5-370-surface.json) records the
[frozen SDK](abi5-370-baseline.md) on Linux AMD64. Brownie release 3.70,
ABI 5, engine 1, rule language 3 and Fuel 4 are separate revision axes.
Fairy C 3.30.0 and its language edition 21 identify the build toolchain.

## Two separate decisions

| Class | Fairy C port | Future Brownie major |
|---|---|---|
| keep (33) | Preserve callers, wire bytes, limits and results | Require explicit versioning for any incompatible change |
| internal (5) | Replace behind equivalent inputs, outputs and ownership | No public transition required if equivalence holds |
| retire-review (2) | Keep both paths callable | Review usage and alternatives before removal |
| redesign (3) | Leave current contracts intact | Resolve requirements before choosing syntax, codes or layout |
| experimental (7) | Keep current shape and capability checks | Evaluate independently before stabilization |

No deprecation or new version is declared. For example, preserve the
migrate slot even if legacy conversion later moves offline. Old engine
ticks still need the allocating Rust backend. Do not reuse an outcome
number for policy decisions, change the four-byte frame prefix in place,
or silently coerce a native u64 generation to a JavaScript number.

## C and Rust boundaries

Both profiles expose ten BROWNIE_5 functions and a 64-byte API table.
The installed engine v1 reports bits 31. The following table lists byte
sizes from bc5_query_extension in version order starting at v1, with a
working boot clock. A blank capability is unavailable to that profile.

| ID | Table | Native bytes | Reference bytes |
|---|---|---|---|
| 1 | analysis | 24, 40, 56 | 24, 40, 56 |
| 2 | execution | 24, 32, 48, 64 | 24, 32, 48, 64 |
| 3 | named input | 24 | 24 |
| 4 | layouts | 24 | 24 |
| 5 | pipeline | 48 | — |
| 6 | stream | 40 | — |
| 7 | route | 80 | — |
| 8 | telemetry | 48 | — |
| 9 | compatibility | 32 | — |
| 10 | pipeline stream | 40 | — |
| 11 | shadow | 56 | — |
| 12 | engine tick workspace | 32 | 32 |

The feature masks are 0xfff and 0x80f. Query before use. The no-clock
branch in tools/abi5/host.c denies timed queries and engine.inc advertises
zero engine features. Reference requires a single owner thread. Keep the
Rust repr(C) fields, drop semantics and thread restrictions. A batch may
publish a completed prefix. Engine ticks publish the event array only on
commit. A host error is separate from a guest fail or trap. Confirmed
Fuel and unknown spend are distinct.

## Document and target boundaries

Both Linux SDKs contain all ten schemas in schemas/v4 and schemas/v5.
The browser archive mirrors the five v5 files. Directory names alone
cannot select the document parser. In tools/abi5/cli.py, compile_rule
links project/4 to deployment/4. validate_policy checks policy/4 or
policy/5 against run/4, deployment digest, generation and ceilings.
issue_plan applies the requested approval. A draft is insufficient.
pipeline/2 groups two to eight sets. Shape validation alone cannot
authorize them.

The limits and target manifests govern the numeric IDs and capabilities.
Native supports eight scalar cells or a single byte input up to 1 MiB.
The typed web path supports i32, bool, i64, u64 and up to 64 KiB of bytes.
Movement has two i32 inputs. Keep raw engine handles, approval generations
and snapshot identities separate. Worker bindings have no schema tag.
The web snapshot preflight/2 in worker_snapshot.py checks references,
modes and eligibility. It does not execute or approve a plan.
tick_replay.py and tick_suite.py distinguish recorded evidence from
execution. A linked trace can differ before an identical terminal event.

## Recheck and rollback

From the unchanged control checkout, pass a trusted complete bundle to
the [checker](../../tools/verify_abi5_surface.py). Keep candidates separate.

```sh
bundle=$(dirname "$(realpath build/sdk5)")
/usr/bin/python3 -B tools/verify_abi5_surface.py "$bundle"
python3 -B tools/abi5/contracts.py
```

The checker uses jsonschema, nm and one child per library. It checks
receipts, symbols, API negotiation, table sizes, short buffers, the next
unsupported version, both schema sets, limits, targets and TS declarations.
Header and declaration hashes are byte-sensitive. JSON hashes ignore
indentation and key order. A mismatch calls for review even if only a
comment changed. Identical hashes cannot prove runtime semantics or Rust
source compatibility. Use the [rule](abi5-370-rule-baseline.md) and
[binary](abi5-370-binary-baseline.md) controls before performance comparisons.

On the original bundle, both commands passed. GCC C11 with -Wall -Wextra
-Werror passed abi5_extensions.c, abi5_engine.c and abi5_tick.c against
each library. Native cargo test --locked --offline passed 15 tests including
doctests. TypeScript strict NodeNext checking passed both typed-client and
typed-replay declarations in .d.ts and .d.mts form. No new browser run,
clock fault injection or compiler port was performed for this inventory.

Block activation on an unexplained difference. Reopen the complete
previous bundle with its original sources and approvals. Never carry
live plans, pointers or handles across a library swap.
