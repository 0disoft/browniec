---
title: Introduction
description: Why Brownie C exists, what syntax it shares with Fairy C, and what works in the public CLI today.
---

Sometimes an application needs to evaluate a small rule or byte check without letting that code touch files, open sockets, or spin forever in an infinite loop.

Brownie C is a **bounded embedded rule and byte-transformation language + VM** built in Fairy C for exactly that kind of contained evaluation.

## Current Rule SDK vs. Legacy CLI

The retained **Brownie C 3.70.0 (`ABI 5`)** Linux AMD64 rule SDK (`./brownie`, `libbrownie.so.5`) embeds the compiler, verifier, and bounded VM with C and Rust bindings, v3 rule syntax, packed layouts, native pipelines, resumable streams, and snapshot routes. An isolated **4.1.0 (`ABI 6`, `Fuel 5`)** development SDK (`./brownie4`, `build/sdk6`) adds proof-required execution and explicit `span`/`field` framing bounds. See [First v3 Rule](../../v3/first-rule/) to start on ABI 5.

The legacy `browniec` (`0.73`) CLI remains documented here for single `.brc` files (up to `4,096` UTF-8 bytes) and projects (`16` sources by default, `32` with `--project-32`), with Windows AppContainer/Job isolation, Linux seccomp single-source byte workers, and C ABI revision 2 SDK packages.

## Legacy CLI examples and limits

For existing projects, the following syntax, command examples and limits apply to `browniec` 0.73 (ABI 2).

- **Familiar Fairy C-like syntax**: Uses `let`/`var`, `if`/`switch`, `for`/`while`, plain `struct`s, and `Option`/`Result`.
- **Intentionally restricted**: Raw pointers (`ptr`), arbitrary C FFI, user `resource` types, floats, threads, and GC are excluded.
- **Checked math and `--fuel` metering**: Integer overflow, divide-by-zero, and out-of-bounds array accesses stop cleanly, while `--fuel` caps total VM operations.
- **Data return, not OS exit status**: Returning `77` from `fn i32 main()` reports `return_i32=77` while keeping the CLI process exit code at `0`.

## How Does It Compare to Lua and Python?

While Lua and Python are also used to run embedded scripts inside a host application, Brownie C takes a very different trade-off:

- **Static checking before anything runs**: Lua and Python check types dynamically at runtime, whereas Brownie C rejects mismatched integer types, missing `switch` cases, and conflicting `ref`/`ref mut` slice borrows before execution starts.
- **No GC, no floats, and no ambient I/O**: General-purpose scripting languages include garbage collection, floating-point math, and standard OS/file modules. Brownie C leaves those out so small integer and byte checks stay deterministic.
- **Built-in Fuel metering**: Instead of wiring custom interpreter hooks or watchdogs for infinite loops, Brownie C deducts `--fuel` on every VM operation and stops cleanly when the budget hits zero (while keeping in mind that Fuel is an operation counter, not a wall-clock timeout or OS sandbox).
- **Scope and maturity**: Lua and Python are mature ecosystems with rich libraries and host APIs, while Brownie C is an early single-file (up to 4096-byte) rule/byte-checking language with Windows single-file scalar isolation.
