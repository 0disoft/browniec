---
title: 第一个 v3 规则
description: 构建 Brownie C 3.57.0(ABI 5) SDK，并使用 check、analyze 与 limits 检查 v3 规则。
---

Brownie C 3.57.0（`ABI 5`）使用不含分号与 `module main;` 的 v3 规则语法（`rule 名称(...): 类型 { ... }`）。请先参考[安装与环境准备](../../start/installation/)在 Linux AMD64 上构建 SDK。

## 1. 检查标量规则（`examples/v3/checkout.brc`）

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

仅编译并静态校验规则，不执行代码：

```sh
./brownie check examples/v3/checkout.brc
```

输出包含规则名、`deployment_digest`、指令/函数计数、按顺序排列的输入描述符（`subtotal`、`member`、`coupon`）以及返回类型（`i64`）。

## 2. 查看紧凑布局与 Fuel 上界（`examples/v3/ledger.brc`）

`examples/v3/ledger.brc` 用于校验含大端与小端字段（`Header`、`Item`）以及 mod-251 校验和的二进制包。

```sh
./brownie inspect examples/v3/ledger.brc --layouts
./brownie analyze examples/v3/ledger.brc --explain
```

- `inspect --layouts` 显示每个字段的偏移、字节大小和线格式（`u16be`、`u8`、`u16le`）。
- `analyze --explain` 输出 `status: "bounded"`、默认 `1,048,576` 输入字节下的 `fuel_upper`（`32806`）、循环/归约计数以及成本路径上开销最大的节点。

## 3. 查询当前 SDK 限制

```sh
./brownie limits --json
```

该命令按 `brownie.limits/1` 返回 `abi: 5`、`cost_model: "brownie.fuel/4"`、语言与执行上限、`batch_rows: 4096` 以及标量/视图类型 ID。

## 下一步

- 阅读 [v3 语言指南](../language-guide/)了解语法与紧凑记录规则。
- 阅读 [brownie CLI 工作流](../cli-workflow/)了解部署准备、执行与对比流程。
