---
title: 简介
description: 了解 Brownie C 的设计目标、当前 ABI 6 与 ABI 5 SDK 组成，以及与 Lua、Python 的区别。
---

有时应用程序需要执行一段简短的规则校验或字节检查，但又不能让这段代码访问文件、打开网络连接或陷入死循环。

Brownie C 是用 Fairy C 构建的**有界嵌入式规则与字节转换语言 + VM**，专门面向这类受控求值场景。

## 当前 SDK

- **Brownie C 4.9.0（`ABI 6`，`Fuel 5`）**：隔离的 Linux AMD64 单规则 SDK（`./brownie4`、`build/sdk6`、`libbrownie.so.6`、`libbc6frame.so`），仅导出 `bc_get_api_v6`。要求每条执行路径都有证明，并支持显式 `span` 与可选 `field` 帧边界（wire `4`）。
- **Brownie C 3.70.0（`ABI 5`，`brownie.fuel/4`）**：Linux AMD64 规则编写与多规则 SDK（`./brownie`、`libbrownie.so.5`），提供 C 与 Rust 绑定、紧凑布局、静态 Fuel 分析、`2`–`8` 阶段流水线、可恢复分帧流、快照路由与可选执行计数器。请从[第一个规则](../../v3/first-rule/)开始。

## 与 Lua、Python 有何不同？

虽然都可在宿主程序中嵌入逻辑，但 Brownie C 做出了不同取舍：

- **执行前静态检查**：在运行前拒绝类型不匹配、无效布局、递归和无上界循环。
- **无 GC、无浮点、无默认 I/O**：省去垃圾回收、浮点运算与操作系统模块，让整数和字节规则保持确定性。
- **内置 Fuel 计量与静态上界**：每条 VM 指令消耗 Fuel，并可在运行前计算结构上界（Fuel 是操作计数，不是真实时间超时或 OS 沙箱）。
- **专注窄场景**：Lua 与 Python 适合通用脚本生态，Brownie C 专注于嵌入可信宿主的小型、经审核的规则与二进制记录校验。
