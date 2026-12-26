---
title: Brownie C
description: 一个使用 Fairy C 实现的嵌入式规则与字节转换语言，配有带边界约束的虚拟机。
tableOfContents: false
---

<div class="overview">

在应用中运行规则并验证二进制数据包。Brownie C 在执行前静态检查程序，并通过 Fuel 预算限制运算量。

[安装 Brownie C](./start/installation/) [语言简介](./start/introduction/)

</div>

> <strong>警告</strong>：在 `v7.7.0` 发布之前，不建议将 Brownie C 用于重要项目。`v7.0.0` 发布后，之前的所有版本及其下游依赖将被移除。

## Linux AMD64 开发版 SDK

| Brownie C | 运行命令 | Fuel | 入门文档 |
| --- | --- | --- | --- |
| **4.9.0** · ABI 6 | `./brownie4` | `Fuel 5` | [宿主集成](./runtime/host-isolation-embedding/) |
| **3.70.0** · ABI 5 | `./brownie` | `brownie.fuel/4` | [第一个规则](./v3/first-rule/) |

[支持范围与限制](./support/status-and-limits/)

## 3.70.0 规则编写指南

- [语言指南](./v3/language-guide/)
- [brownie CLI 工作流](./v3/cli-workflow/)
- [路由、流水线与遥测](./v3/routes-and-telemetry/)

## 与 Fairy C 有什么区别

Brownie C 由 **Fairy C** 实现，但规则不会编译为独立原生可执行文件，也不能调用任意 C 函数。规则在内存中编译，并在带有宿主审批与 Fuel 上限的受限 VM 中执行。

规则文件使用 `.brc` 扩展名。虚拟机不提供垃圾回收、浮点运算或默认外部 I/O。
