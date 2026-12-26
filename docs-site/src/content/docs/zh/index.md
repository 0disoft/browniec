---
title: Brownie C
description: 一个使用 Fairy C 实现的嵌入式规则与字节转换语言，配有带边界约束的虚拟机。
---

Brownie C（`.brc`）是一门小巧的**嵌入式规则与字节转换语言及受限虚拟机（VM）**，使用 Fairy C 实现。程序在执行前经过静态检查，并在显式 Fuel 预算内运行，不包含垃圾回收、浮点运算或默认外部 I/O。

当前的 Linux AMD64 开发版 SDK 为 `./brownie4` 提供的 **Brownie C 4.8.0（`ABI 6`，`Fuel 5`）**与 `./brownie` 提供的 **Brownie C 3.70.0（`ABI 5`，`brownie.fuel/4`）**。

> <strong>警告</strong>：在 `v7.7.0` 发布之前，不建议将 Brownie C 用于重要项目。`v7.0.0` 发布后，之前的所有版本及其下游依赖将被移除。

## 从哪里开始

- **开始**：[简介](./start/introduction/) · [安装与环境准备](./start/installation/)
- **Brownie C 3.70.0（`ABI 5`）**：[第一个规则](./v3/first-rule/) · [语言指南](./v3/language-guide/) · [brownie CLI 工作流](./v3/cli-workflow/) · [路由、流水线与遥测](./v3/routes-and-telemetry/)
- **运行时与支持状态**：[宿主集成与嵌入（`ABI 6` 与 `ABI 5`）](./runtime/host-isolation-embedding/) · [支持范围与限制](./support/status-and-limits/)

## 与 Fairy C 有什么区别

Brownie C 由 **Fairy C** 实现，但规则不会编译为独立原生可执行文件，也不能调用任意 C 函数。规则在内存中编译，并在带有宿主审批与 Fuel 上限的受限 VM 中执行。
