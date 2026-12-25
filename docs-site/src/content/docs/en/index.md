---
title: Brownie C
description: An embedded rule and byte-transformation language with a bounded VM implemented in Fairy C.
---

Brownie C is a small **embedded rule and byte-transformation language and bounded VM** implemented in Fairy C.

The retained **3.70.0 development SDK (ABI 5)** uses `./brownie` on Linux AMD64, and the isolated **4.1.0 development SDK (ABI 6, Fuel 5)** uses `./brownie4` (`build/sdk6`). The latest public tag is [v3.50.0](https://github.com/0disoft/browniec/tree/v3.50.0); earlier tag [v0.42.0](https://github.com/0disoft/browniec/tree/v0.42.0) predates ABI 5.

> **Warning**: Do not use Brownie C for critical projects before `v7.7.0`. Once `v7.0.0` is released, all prior releases and downstream dependencies will be removed.

## Where to Start

- **Brownie C 3.70.0 (ABI 5, recommended)**: [First v3 Rule](./v3/first-rule/) · [v3 Language Guide](./v3/language-guide/) · [brownie CLI Workflow](./v3/cli-workflow/) · [Routes, Pipelines, and Telemetry](./v3/routes-and-telemetry/)
- **Getting Started**: [Introduction](./start/introduction/) · [Installation and Setup](./start/installation/) · [First Program (Legacy)](./start/first-program/)
- **Learn the Language (Legacy `browniec`)**: [Variables, Types, and Functions](./language/basics/) · [Control Flow and Switch](./language/control-flow-and-switch/) · [Structs, Option/Result, and ?](./language/structs-and-error-handling/) · [Arrays, Slices, and UTF-8](./language/arrays-slices-and-utf8/) · [Borrows, Reborrowing, and Lifetimes](./language/memory-and-resources/)
- **Examples (Legacy)**: [Public CLI Examples](./examples/cli-examples/)
- **Runtime, CLI & Status**: [Fuel and Execution Limits](./runtime/fuel-and-limits/) · [Host Integration, Isolation, and Embedding](./runtime/host-isolation-embedding/) · [CLI Usage and Common Errors](./cli/commands-and-errors/) · [Current Support and Limitations](./support/status-and-limits/)

## How It Differs from Fairy C

Fairy C implements the compiler and virtual machine. A v3 rule runs inside the VM under a Fuel budget and returns a typed result to the host. Rules have no direct file or network access.
