---
title: Host Integration, Isolation, and Embedding
description: Current ABI 5 (3.70.0) embedding in C and Rust, snapshot routes, telemetry, previous ABI 3/4 SDKs, and legacy browniec OS isolation.
---

## Current Embedding: Brownie C 3.70.0 (`ABI 5`)

For an SDK change, review the offline suite and both bundle manifests. Start a fresh process, approve the rules and run a representative tick before routing new requests. Rollback also requires a fresh session. See `docs/engineering/abi5-bundles.md` in the checkout.

The Linux AMD64 rule SDK embeds the Fairy C compiler, structural verifier, and bounded VM inside `libbrownie.so.5` with C and Rust (`brownie_embed`) bindings. Rule compilation runs in memory without invoking a system compiler.

- **Prepared plans & ordered batches.** Compile and approve rule plans once, reuse caller-owned VM workspaces and batch buffers, and evaluate up to `4,096` rows per call.
- **Native pipelines & resumable streams.** Compose `2` to `8` approved rules into typed pipelines and process framed streams with bounded buffering and optional shared deadlines.
- **Snapshot routes & rollbacks (`BC5_EXT_ROUTE`).** Use `bc5_route_v1` (or Rust `Route`) to keep one active snapshot, stage a candidate against an expected generation, publish atomically, and roll back only with fresh approvals for the previous stages. In-flight acquired snapshots keep their generation until released, while revocation still applies.
- **Optional execution counters (`BC5_EXT_TELEMETRY`).** Enable `bc5_telemetry_v1` counters per plan or pipeline stage to track outcomes and Fuel totals for completed VM events without recording input or result values. Disabled execution performs no counter locking.
- **Previous Linux SDKs.** `ABI 4` (`2.5.0`) and `ABI 3` (`1.59.0`) remain available under separate prefixes for rollback and existing deployments.

## Isolated Development SDK: Brownie C 4.1.0 (`ABI 6`)

`build/sdk6` exports only `bc_get_api_v6` (`libbrownie.so.6` and `libbc6frame.so`) with the `./brownie4` CLI (`migrate`, `run`, `--version`). It links a private copy of the Fairy C `v4.38.0` (`fairyc-language/24`) scalar engine, enforces `Fuel 5` proofs on every path, runs single-rule units with caller-owned aligned session storage, and adds explicit `span` and optional `field` framing bounds (wire 4). See `docs/embedding/abi6.md` in the repository.

## Legacy `browniec` CLI and C ABI Revision 2

- **Projects and I/O.** `check/run --project FILE` accepts `16` sources by default, or `32` with `--project-32`, within the `4,096`-byte source budget. Byte rules accept a file or stdin, and configured runs can publish output under policy.
- **Host calls.** An explicit catalog and grants govern typed requests. The CLI accepts reply fixtures and supports process adapters on Windows.
- **Operating-system isolation.** Windows uses AppContainer/Job workers. Linux uses a seccomp worker for a single-source byte rule with `--input FILE` or `--stdin`. Isolation setup failure returns `unavailable` (exit `4`).
- **C SDK (revision 2).** Windows and Linux AMD64 support C ABI revision 2 with `brownie.h`. Engines are thread-owned, with explicit compile, step, reply, cancel, and teardown calls running in the host process.
