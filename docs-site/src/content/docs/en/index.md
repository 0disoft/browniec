---
title: Brownie C
description: An embedded rule and byte-transformation language with a bounded VM implemented in Fairy C.
---

Brownie C (`.brc`) is a small **embedded rule and byte-transformation language and bounded VM** implemented in Fairy C. Programs are statically checked before execution and run inside an explicit Fuel budget without garbage collection, floating-point math, or ambient I/O.

The current Linux AMD64 development SDKs are **Brownie C 4.1.0 (`ABI 6`, `Fuel 5`)** via `./brownie4` and **Brownie C 3.70.0 (`ABI 5`, `brownie.fuel/4`)** via `./brownie`.

> **Warning**: Do not use Brownie C for critical projects before `v7.7.0`. Once `v7.0.0` is released, all prior releases and downstream dependencies will be removed.

## Where to Start

- **Start**: [Introduction](./start/introduction/) · [Installation and Setup](./start/installation/)
- **Brownie C 3.70.0 (`ABI 5`)**: [First Rule](./v3/first-rule/) · [Language Guide](./v3/language-guide/) · [brownie CLI Workflow](./v3/cli-workflow/) · [Routes, Pipelines, and Telemetry](./v3/routes-and-telemetry/)
- **Runtime and Support**: [Host Integration and Embedding (`ABI 6` & `ABI 5`)](./runtime/host-isolation-embedding/) · [Support and Limits](./support/status-and-limits/)

## How It Differs from Fairy C

Brownie C is implemented in **Fairy C**, but rules do not compile to standalone native executables or call arbitrary C functions. They compile in memory and run inside a bounded VM with explicit host approvals and Fuel limits.
