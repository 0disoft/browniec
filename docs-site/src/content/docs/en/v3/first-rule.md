---
title: First v3 Rule
description: Build the Brownie C 3.55.0 (ABI 5) SDK and inspect a v3 rule with check, analyze, and limits.
---

Brownie C 3.55.0 (`ABI 5`) uses the v3 rule syntax (`rule name(...): T { ... }`) without semicolons or `module main;`. Build the Linux AMD64 SDK first by following [Installation and Setup](../../start/installation/).

## 1. Check a Scalar Rule (`examples/v3/checkout.brc`)

```text
rule checkout(subtotal: i64, member: bool, coupon: i64): i64 {
    if subtotal < 0 {
        fail InvalidSubtotal
    }
    if coupon < 0 {
        fail InvalidCoupon
    }
    var total := subtotal
    if member && subtotal >= 30000 {
        if coupon > subtotal {
            total = 0
        } else {
            total -= coupon
        }
    }
    if total < 30000 {
        total += 3000
    }
    return total
}
```

Compile and statically check the rule without executing it:

```sh
./brownie check examples/v3/checkout.brc
```

The output prints the rule name, `deployment_digest`, instruction/function counts, ordered input descriptors (`subtotal`, `member`, `coupon`), and output type (`i64`).

## 2. Inspect Packed Layouts and Fuel Bounds (`examples/v3/ledger.brc`)

`examples/v3/ledger.brc` validates a binary packet with big-endian and little-endian fields (`Header`, `Item`) and a mod-251 checksum.

```sh
./brownie inspect examples/v3/ledger.brc --layouts
./brownie analyze examples/v3/ledger.brc --explain
```

- `inspect --layouts` reports exact field offsets, byte sizes, and wire encodings (`u16be`, `u8`, `u16le`).
- `analyze --explain` reports `status: "bounded"`, `fuel_upper` (`32806` for the `ledger` rule at default `1,048,576` input bytes), loop/reduction counts, and the highest-cost node on the cost path.

## 3. Query Active SDK Limits

```sh
./brownie limits --json
```

This reports the `brownie.limits/1` contract: `abi: 5`, `cost_model: "brownie.fuel/4"`, all language/execution caps, `batch_rows: 4096`, and scalar/view type IDs.

## Next Steps

- Learn the syntax and packed record rules in the [v3 Language Guide](../language-guide/).
- Prepare, run, and compare deployments in the [brownie CLI Workflow](../cli-workflow/).
