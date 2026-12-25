---
title: Current Support and Limitations
description: Verified ABI 5 (3.70.0) rule SDK limits, legacy browniec CLI caps, platform status, and features outside Brownie C's scope.
---

Brownie C keeps strict compile and runtime boundaries on purpose so guest evaluation stays small and predictable. This page lists the limits for the current **Brownie C 3.70.0 (`ABI 5`)** rule SDK and the separate legacy `browniec` (`0.73`) CLI.

> **Verified snapshot**: `2026-12-22` · commit [`b2e7fdd0`](https://github.com/0disoft/browniec/commit/b2e7fdd0)

> **Warning**: Do not use Brownie C for critical projects before `v7.7.0`. Once `v7.0.0` is released, all prior releases and downstream dependencies will be removed.

## Current Line: Brownie C 3.70.0 (`ABI 5`)

The Linux AMD64 rule SDK ships `./brownie`, `libbrownie.so.5`, C and Rust bindings, seven JSON schema files, and the `brownie.fuel/4` cost model. Configured ABI 5 development workspaces use Linux Fairy C `v4.38.0` (`fairyc-language/24`), while the separate historical root `toolchain.json` lock stays on Fairy C `v3.30.0` (`language 21`). Query live limits with `./brownie limits --json`.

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

## Legacy CLI Capacities (`browniec` 0.73 / `ABI 2`)

The root `fairy.toml` manifest, older examples (`examples/*.brc`), and `browniec` CLI stay on the separate `brownie.safe/0.3` / `0.73` line.

| Item | Legacy Cap |
| --- | --- |
| Source input | `1` UTF-8 `.brc` file up to `4,096` bytes (`1,024` tokens); projects accept `16` sources by default (`32` with `--project-32`) within the same `4,096`-byte budget |
| Entry point | `fn i32 main()` (`run`), `fn i32 evaluate(i32)` (`eval-i32`), or byte rules with `--input` / `--stdin` |
| Functions & IR | `16` functions, `128` global registers, `256` instructions |
| Call frames | `32` nested frames |
| Arrays & structs | `16` aggregate sites, up to `4,096` elements per array, `64 KiB` arena |
| Fuel budget | Default `256`, max `16,000,000` |

## Platform & Feature Status

- **Linux AMD64**: Primary target for the `3.70.0` (`ABI 5`) rule SDK (`libbrownie.so.5`, C and Rust bindings; `v4.38.0` in configured dev workspaces, `v3.30.0` historical root lock) and the separate isolated `4.1.0` (`ABI 6`, `Fuel 5`, commit [`b399e5ac`](https://github.com/0disoft/browniec/commit/b399e5ac)) development SDK (`./brownie4`, `libbrownie.so.6`, `libbc6frame.so`). Legacy `browniec` also supports single-source byte rules under seccomp worker isolation (`--isolated`).
- **Windows 11 x64 (`MSVC`)**: Supported by the legacy `browniec` CLI (including AppContainer/Job `--isolated` workers) and C ABI revision 2 SDK packages.
- **Previous Linux SDKs**: `ABI 4` (`2.5.0`) and `ABI 3` (`1.59.0`) remain documented for rollback and existing deployments.
- **Out of scope**: JIT, GC, floating point (`f32`/`f64`), raw pointers (`ptr`), arbitrary C FFI, and guest threads.
- Experimental browser Workers support typed batches and 64-bit integer values. Worker range policies support `i32`, `i64` and `u64`. Native replay suites do not verify browser execution.
