---
title: brownie CLI Workflow
description: Subcommand reference and end-to-end project setup, preparation, analysis, execution, and comparison workflow for Brownie C 3.58.0 (ABI 5).
---

The `./brownie` launcher runs the ABI 5 trusted command-line host built into `build/sdk5/bin/brownie`. Build it with `python3 -B tools/build-abi5.py` first.

## Core Subcommands

| Command | Purpose |
| --- | --- |
| `init PROJECT [--template {shipping,checkout,ledger}]` | Create a starter v3 rule project |
| `prepare PROJECT [--require-proof] [--output DIR] [--fuel N] [--generation N] [--deadline-ms N] [--input-bytes N] [--ranges FILE]` | Compile and prepare a deployment directory with limits, bounds, and draft/issued policies |
| `check PROJECT [--json]` | Compile and statically verify a rule without executing it |
| `fmt PROJECT` / `fix PROJECT` | Format source or apply safe fixes to stdout |
| `explain CODE` | Explain a diagnostic code |
| `inspect PROJECT [--layouts]` | Inspect compiled metadata or packed layout offsets/wire types |
| `analyze PROJECT [--explain] [--input-bytes N] [--ranges FILE]` | Compute static Fuel upper bounds and explain cost paths |
| `run PROJECT --deployment ... --policy ... --run ... --input ...` | Run an approved rule on one JSON scalar object or raw byte payload |
| `pipeline PROJECT --input ... [--stream [--batch-size N]] [--require-proof]` | Run a multi-stage typed rule pipeline |
| `stream PROJECT --deployment ... --policy ... --run ... --input ... [--batch-size N]` | Stream framed rows with bounded buffering |
| `diff OLD NEW` | Compare two prepared directories (interfaces, layouts, bounds, grants, review state, generations) |
| `compare OLD NEW --input FILE [--require-proof]` | Execute both approved deployments on one input and report results plus Fuel deltas |
| `preflight PREPARED --target typed-worker --json` | Check Worker compatibility without granting approval |
| `analyze PROJECT --compare-limits BEFORE AFTER` | Compare input limits, Fuel bounds and budgets |
| `compare OLD NEW --corpus FILE --format jsonl --strict-contract` | Compare results and Fuel across a corpus and report strict route compatibility |
| `tick-record TICK ACTIVE --inputs FILE` | Save a replay case using explicit inputs |
| `tick-replay CASE ACTIVE CANDIDATE --inputs FILE --trace` | Locate the first difference, including intermediate results |
| `tick-replay --suite SUITE ACTIVE CANDIDATE` | Evaluate required cases and allowed changes without switching sessions |
| `migrate PROJECT` | Migrate older project manifests |
| `limits [--json]` | Show active ABI 5 limits and type IDs |

## Typical Deployment Review Flow

1. **Create and check**: scaffold with `brownie init my-rule --template checkout`, then run `brownie check my-rule --json`.
2. **Analyze Fuel bounds**: run `brownie analyze my-rule --explain` to confirm `status: "bounded"` and inspect the highest-cost node.
3. **Prepare for review**: run `brownie prepare my-rule --output my-rule.prepared`. Review `policy.draft.json` and promote approved deployments to `policy.json` in your trusted host workflow.
4. **Compare changes before rollout**:

```sh
./brownie diff old.prepared new.prepared
./brownie compare old.prepared new.prepared --input records.bin
```

Use `--corpus orders.jsonl --format jsonl` or `--corpus packets.bin --format framed` in place of `--input FILE`. Framed packets have a four-byte little-endian length prefix. Check `corpus.same_result` after exit 0. Exit 3 means the report is incomplete because of empty input, invalid records or host rejection. Add `--strict-contract` to diff or compare for a separate compatibility report.

- `diff` reads `policy.draft.json` for inspection when `policy.json` is absent. Matching input/output interfaces do not imply matching wire layouts, so review layout diffs separately.
- `compare` requires an issued `policy.json` in both directories. With --input it executes each plan once and reports `same_result` alongside `new - old` Fuel deltas. Range policies always require proof.

For host-managed snapshot switching and counters, see [Routes, Pipelines, and Telemetry](../routes-and-telemetry/).

## Pipeline streams

Use `./brownie pipeline chain.json --stream --input rows.bin --batch-size 64` for multiple frames. Each four-byte little-endian length precedes the first stage’s raw payload or scalar cells. The shortest stage deadline covers the entire file. Each completed frame produces one JSON line with its index, stage events and zero-based failed_stage (null on success).
