---
title: Current Support and Limitations
description: Verified limits and platform scope for Brownie C 4.9.0 (ABI 6) and 3.70.0 (ABI 5).
---

Brownie C keeps strict compile and runtime boundaries on purpose so guest evaluation stays small and predictable. This page lists the limits for the current Linux AMD64 **Brownie C 4.9.0 (`ABI 6`)** and **Brownie C 3.70.0 (`ABI 5`)** SDKs.

> **Verified snapshot**: `2026-12-22` · commit [`b2e7fdd0`](https://github.com/0disoft/browniec/commit/b2e7fdd0) (`ABI 5`) · `2026-12-26` · commit [`28012d0a`](https://github.com/0disoft/browniec/commit/28012d0a) (`ABI 6`)

> **Warning**: Do not use Brownie C for critical projects before `v7.7.0`. Once `v7.0.0` is released, all prior releases and downstream dependencies will be removed.

## Brownie C 4.9.0 (`ABI 6`, `Fuel 5`)

The isolated `build/sdk6` development SDK ships `./brownie4`, `libbrownie.so.6`, `libbc6frame.so`, C headers, and Rust bindings built on Fairy C `v4.38.0` (`fairyc-language/24`). Its single-rule API runs one rule per unit, requires proofs on every path, reserves caller-owned aligned session storage, and supports explicit `span` and optional `field` framing bounds (wire `4`).

The C policy API and CLI support up to 16 mandatory scalar rules. All must finish before publishing a decision or a set of values. A deny overrides an allow. (`bc_get_policy_v1`, `policy-check`, `policy-run`)

One approval binds validated packet fields and host facts to a policy graph. (`bc_get_frame_policy_v1`, `brownie.frame-policy/1`)

Tag tables support up to 256 u8 votes. Indexed approval verifies every off-key input before skipping a rule. (`bc_get_tag_table_v1`, `brownie.tag-table/1`)

The Linux C API and CLI can process split records with vector lanes for the reviewed `segments.brc` u16 sum. (`bc_get_segments_v1`, `--segment-size`)

The packet-access profile shares one decision contract across Linux C and Rust, the scalar reference and a Chrome Worker. Each target requires its own approval. (`bc_get_cross_v1`, `brownie.cross/1`)

`policy-review` replays two approvals on the same approved test data and reports the first difference without raw input values.

Wire 5 selects packet/1 with depth 2, up to three items and up to six data bytes per item. Version 2 distinguishes an absent sequence from zero.

Wire 6 (stream) borrows a complete validated body for one call and retains split input in bounded session storage.

## Brownie C 3.70.0 (`ABI 5`, `brownie.fuel/4`)

The Linux AMD64 rule SDK ships `./brownie`, `libbrownie.so.5`, C and Rust bindings, seven JSON schema files, and the `brownie.fuel/4` cost model built on Fairy C `v4.38.0` (`fairyc-language/24`). Query live limits with `./brownie limits --json`.

| Item | ABI 5 Limit |
| --- | --- |
| Source size | `65,536` UTF-8 bytes |
| Functions | `128` |
| Parameters per rule | `8` |
| Local bindings | `512` |
| Array elements | `1,024` |
| VM instructions | `4,096` |
| Packed layouts / fields | `64` layouts, `512` fields |
| Input bytes | `1,048,576` bytes |
| Ordered batch rows | `4,096` rows per call |
| Execution Fuel budget | `16,000,000` |
| Deadline | `60,000` ms |

## Platform and Out of Scope

- **Linux AMD64**: Primary verified target for both `ABI 6` (`4.9.0`, `libbrownie.so.6`, `libbc6frame.so`) and `ABI 5` (`3.70.0`, `libbrownie.so.5`).
- **Out of scope**: JIT, GC, floating point (`f32`/`f64`), raw pointers (`ptr`), arbitrary C FFI, recursion, imports, and guest threads.
