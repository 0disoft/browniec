---
title: Brownie C
description: 一个使用 Fairy C 实现的嵌入式规则与字节转换语言，配有带边界约束的虚拟机。
---

Brownie C 是一门小巧的<strong>嵌入式规则与字节转换语言及受限虚拟机（VM）</strong>，使用 Fairy C 实现。

Linux AMD64 上保留的 **3.70.0 开发版 SDK（ABI 5）** 使用 `./brownie`，独立的 **4.1.0 开发版 SDK（ABI 6，Fuel 5）** 使用 `./brownie4`（`build/sdk6`）。最新公开标签为 [v3.50.0](https://github.com/0disoft/browniec/tree/v3.50.0)；较早的 [v0.42.0](https://github.com/0disoft/browniec/tree/v0.42.0) 早于 ABI 5。

> <strong>警告</strong>：在 `v7.7.0` 发布之前，不建议将 Brownie C 用于重要项目。`v7.0.0` 发布后，之前的所有版本及其下游依赖将被移除。

## 从哪里开始

- <strong>Brownie C 3.70.0（ABI 5，推荐）</strong>：[第一个 v3 规则](./v3/first-rule/) · [v3 语言指南](./v3/language-guide/) · [brownie CLI 工作流](./v3/cli-workflow/) · [路由、流水线与遥测](./v3/routes-and-telemetry/)
- <strong>快速入门</strong>：[简介](./start/introduction/) · [安装与环境配置](./start/installation/) · [第一个程序（遗留）](./start/first-program/)
- <strong>学习语言（遗留 `browniec`）</strong>：[变量、类型与函数](./language/basics/) · [控制流与 switch](./language/control-flow-and-switch/) · [结构体、Option/Result 与 ?](./language/structs-and-error-handling/) · [数组、切片与 UTF-8](./language/arrays-slices-and-utf8/) · [借用、重借用与生命周期](./language/memory-and-resources/)
- <strong>示例（遗留）</strong>：[公开 CLI 示例](./examples/cli-examples/)
- <strong>运行时、CLI 与支持状态</strong>：[Fuel 与执行限制](./runtime/fuel-and-limits/) · [宿主集成、隔离与嵌入](./runtime/host-isolation-embedding/) · [CLI 用法与常见错误](./cli/commands-and-errors/) · [当前支持范围与限制](./support/status-and-limits/)

## 它与 Fairy C 有什么区别

编译器和虚拟机用 Fairy C 编写。v3 规则在虚拟机内按 Fuel 预算运行，并向宿主返回带类型的结果。规则无法直接访问文件或网络。
