---
title: Host Integration and Embedding
description: Native embedding in C and Rust for Brownie C 4.9.0 (ABI 6) and 3.70.0 (ABI 5).
---

## Isolated Development SDK: Brownie C 4.9.0 (`ABI 6`)

`build/sdk6` exports `bc_get_api_v6` (`libbrownie.so.6` and `libbc6frame.so`) with the `./brownie4` CLI (`migrate`, `run`, `--version`). It links a private copy of the Fairy C `v4.38.0` (`fairyc-language/24`) scalar engine, enforces `Fuel 5` proofs on every path, runs single-rule units with caller-owned aligned session storage, and adds explicit `span` and optional `field` framing bounds (wire `4`). See `docs/embedding/abi6.md` in the repository.

The C policy API and CLI support up to 16 mandatory scalar rules. All must finish before publishing a decision or a set of values. A deny overrides an allow. (`bc_get_policy_v1`, `policy-check`, `policy-run`)

One approval binds validated packet fields and host facts to a policy graph. (`bc_get_frame_policy_v1`, `brownie.frame-policy/1`)

Tag tables support up to 256 u8 votes. Indexed approval verifies every off-key input before skipping a rule. (`bc_get_tag_table_v1`, `brownie.tag-table/1`)

The Linux C API and CLI can process split records with vector lanes for the reviewed `segments.brc` u16 sum. (`bc_get_segments_v1`, `--segment-size`)

The packet-access profile shares one decision contract across Linux C and Rust, the scalar reference and a Chrome Worker. Each target requires its own approval. (`bc_get_cross_v1`, `brownie.cross/1`)

`policy-review` replays two approvals on the same approved test data and reports the first difference without raw input values.

## Rule Authoring & Multi-Rule SDK: Brownie C 3.70.0 (`ABI 5`)

For an SDK change, review the offline suite and both bundle manifests. Start a fresh process, approve the rules, and run a representative tick before routing new requests. Rollback also requires a fresh session. See `docs/engineering/abi5-bundles.md` in the checkout.

The Linux AMD64 rule SDK embeds the Fairy C compiler, structural verifier, and bounded VM inside `libbrownie.so.5` with C and Rust (`brownie_embed`) bindings. Rule compilation runs in memory without invoking a system compiler.

- **Prepared plans & ordered batches.** Compile and approve rule plans once, reuse caller-owned VM workspaces and batch buffers, and evaluate up to `4,096` rows per call.
- **Native pipelines & resumable streams.** Compose `2` to `8` approved rules into typed pipelines and process framed streams with bounded buffering and optional shared deadlines.
- **Snapshot routes & rollbacks (`BC5_EXT_ROUTE`).** Use `bc5_route_v1` (or Rust `Route`) to keep one active snapshot, stage a candidate against an expected generation, publish atomically, and roll back only with fresh approvals for the previous stages. In-flight acquired snapshots keep their generation until released, while revocation still applies.
- **Optional execution counters (`BC5_EXT_TELEMETRY`).** Enable `bc5_telemetry_v1` counters per plan or pipeline stage to track outcomes and Fuel totals for completed VM events without recording input or result values. Disabled execution performs no counter locking.
- **Sampled comparison (`BC5_EXT_SHADOW`).** Compare active and staged generations inside one worker session after delivering the active result first.
