---
title: Introduction
description: Why Brownie C exists, what the current ABI 6 and ABI 5 SDKs provide, and how it compares to Lua and Python.
---

Sometimes an application needs to evaluate a small rule or byte check without letting that code touch files, open sockets, or spin forever in an infinite loop.

Brownie C is a **bounded embedded rule and byte-transformation language + VM** built in Fairy C for exactly that kind of contained evaluation.

## Current SDKs

- **Brownie C 4.1.0 (`ABI 6`, `Fuel 5`)**: Isolated Linux AMD64 single-rule SDK (`./brownie4`, `build/sdk6`, `libbrownie.so.6`, `libbc6frame.so`) exporting `bc_get_api_v6`. Requires proofs on every path and supports explicit `span` and optional `field` framing bounds (wire `4`).
- **Brownie C 3.70.0 (`ABI 5`, `brownie.fuel/4`)**: Linux AMD64 rule authoring and multi-rule SDK (`./brownie`, `libbrownie.so.5`) with C and Rust bindings, packed layouts, static Fuel analysis, `2`–`8` stage pipelines, resumable framed streams, snapshot routes, and optional execution counters. Start with [First Rule](../../v3/first-rule/).

## How Does It Compare to Lua and Python?

While Lua and Python are also used to run embedded scripts inside a host application, Brownie C takes a very different trade-off:

- **Static checking before execution**: Brownie C rejects type mismatches, invalid layouts, recursion, and unbounded loops before execution starts.
- **No GC, no floats, and no ambient I/O**: General-purpose scripting languages include garbage collection, floating-point math, and standard OS modules. Brownie C omits those so integer and byte rules stay deterministic.
- **Built-in Fuel metering and static bounds**: Every VM operation deducts Fuel, and static analysis computes structural upper bounds ahead of execution (Fuel is an operation counter, not a wall-clock timeout or OS sandbox).
- **Focused scope**: Lua and Python offer broad general-purpose ecosystems, while Brownie C targets small, reviewed business rules and binary record checks embedded in a trusted host.
