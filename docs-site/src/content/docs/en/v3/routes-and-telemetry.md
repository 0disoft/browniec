---
title: Routes, Pipelines, and Telemetry
description: Atomic snapshot switching, reapproved rollbacks, native 2–8 stage pipelines, resumable streams, and optional execution counters in ABI 5 (3.43.0).
---

In production native hosts embedding `libbrownie.so.5` (C or Rust `brownie_embed`), rules are managed through explicit approvals, generations, and optional ABI 5 extensions.

## Snapshot Routes (`BC5_EXT_ROUTE`)

Extension ID `7` (version `1`) exposes `bc5_route_v1` in C and `Route` in Rust. A route holds:

- one **active** snapshot,
- at most one **staged** candidate snapshot, and
- one **previous** snapshot.

A snapshot contains either one approved rule or an entire `2`–`8` stage pipeline sharing a single generation.

1. **Create** the route with approved plans and run limits. Compatible replacements must keep identical outer input names, order, scalar IDs, and output type.
2. **Stage** a candidate against the expected active generation using a fresh generation above `inspect().latest`. A pending candidate must be published or explicitly discarded (discarding consumes its generation).
3. **Publish** with both the expected active and candidate generations. Stale updates or revoked candidates are denied (`BC5_DENIED`).
4. **Acquire once per request or batch** before executing and release after completion. Acquired snapshots stay on their original generation even while a new snapshot is published; revocation still applies. The route mutex is never held while executing rules.
5. **Roll back via reapproval.** Rollback requires fresh approvals for the previous stages in order with their original digests and a new generation. Rollback never unrevokes or reuses a stale plan.

Route history, approvals, and revocations are process-local—persist generation high-water marks, source bytes, and approval records in your host.

```rust
use brownie_embed::Route;

let route = Route::create(&[(&first, limits)])?;
let in_flight = route.acquire()?;
route.stage(1, &[(&replacement, limits)])?;
route.publish(1, 2)?;
let current = route.acquire()?;
```

## Native Pipelines and Resumable Streams

- **Pipelines** connect `2` to `8` approved rules in sequence (the public pipeline constructor requires at least two stages).
- **Framed streams** decode rows with bounded buffering, resumable output, optional shared deadlines across batches, and caller-owned workspace reuse (`4,096` max batch rows).

## Optional Execution Counters (`BC5_EXT_TELEMETRY`)

Extension ID `8` (version `1`) exposes `bc5_telemetry_v1` in C and `Plan::enable_telemetry`, `Plan::counters`, `Pipeline::enable_stage_telemetry`, and `Pipeline::stage_counters` in Rust.

- Enable per plan or snapshot stage; repeated enabling preserves counts.
- Counters record outcomes (returns, failures, traps, deadlines, revocations, rejections) and Fuel sums for completed VM events entering dispatch.
- Input and output values are never recorded.
- When disabled, execution performs a single pointer check with no counter locking.

## Sampled comparison (BC5_EXT_SHADOW)

Acquire the active and staged generations together with extension 11
(version 1) or Rust `Route::shadow`. Use one session per worker for one
request or bounded batch. The delivery callback receives the active result
first. Return zero to skip or a positive candidate deadline in milliseconds.
The worker runs the candidate synchronously after delivery. Input must
remain valid and unchanged until the call returns.

Read the pair's matched, different, incomparable and skipped counts, first
failure stage changes and candidate CPU time. The report stores no payloads.
Publication and discard leave acquired snapshots pinned. Revocation still
applies. Use `Route::publish_shadow` for explicit publication of the same
staged pair. A stale or unrelated pair is denied. No sampling is enabled
on the regular execution path.
