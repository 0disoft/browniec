---
title: Brownie C
description: An embedded rule and byte-transformation language with a bounded VM implemented in Fairy C.
tableOfContents: false
---

<div class="overview">

Run rules and validate binary packets inside your application. Brownie C checks programs before execution and limits their work with a Fuel budget.

[Install Brownie C](./start/installation/) [Introduction](./start/introduction/)

</div>

> **Warning**: Do not use Brownie C for critical projects before `v7.7.0`. Once `v7.0.0` is released, all prior releases and downstream dependencies will be removed.

## Linux AMD64 development SDKs

| Brownie C | Command | Fuel | Start here |
| --- | --- | --- | --- |
| **4.9.0** · ABI 6 | `./brownie4` | `Fuel 5` | [Host integration](./runtime/host-isolation-embedding/) |
| **3.70.0** · ABI 5 | `./brownie` | `brownie.fuel/4` | [First rule](./v3/first-rule/) |

[Support and limits](./support/status-and-limits/)

## Writing rules for 3.70.0

- [Language Guide](./v3/language-guide/)
- [brownie CLI Workflow](./v3/cli-workflow/)
- [Routes, Pipelines, and Telemetry](./v3/routes-and-telemetry/)

## How It Differs from Fairy C

Brownie C is implemented in **Fairy C**, but rules do not compile to standalone native executables or call arbitrary C functions. They compile in memory and run inside a bounded VM with explicit host approvals and Fuel limits.

Rules use the `.brc` extension. The VM provides no garbage collection, floating-point math or ambient I/O.
