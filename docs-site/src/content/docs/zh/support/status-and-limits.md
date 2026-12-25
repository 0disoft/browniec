---
title: 当前支持范围与限制
description: 已验证的 Brownie C 3.70.0(ABI 5) 规则 SDK 上限、遗留 browniec CLI 容量限制、平台状态与范围外特性。
---

Brownie C 刻意保持严格的编译期与运行期边界，使 Guest 求值保持小巧且可预测。本页同时列出当前 **Brownie C 3.70.0 (`ABI 5`)** 规则 SDK 与独立遗留 `browniec` (`0.73`) CLI 的限制。

> **验证基线**：`2026-12-22` · 提交 [`b2e7fdd0`](https://github.com/0disoft/browniec/commit/b2e7fdd0)

> <strong>警告</strong>：在 `v7.7.0` 发布之前，不建议将 Brownie C 用于重要项目。`v7.0.0` 发布后，之前的所有版本及其下游依赖将被移除。

## 当前主线：Brownie C 3.70.0 (`ABI 5`)

Linux AMD64 规则 SDK 包含 `./brownie`、`libbrownie.so.5`、C/Rust 绑定、7 个 JSON Schema 文件以及 `brownie.fuel/4` 成本模型。已配置的 ABI 5 开发工作区使用 Linux Fairy C `v4.38.0`（`fairyc-language/24`），而独立的历史根锁文件 `toolchain.json` 保持在 Fairy C `v3.30.0`（`language 21`）。运行 `./brownie limits --json` 可查看实时限制。

| 项目 | ABI 5 上限 |
| --- | --- |
| 源码大小 | `65,536` UTF-8 字节 |
| 函数数量 | `128` |
| 规则参数 | `8` |
| 局部绑定 | `512` |
| 数组元素 | `1,024` |
| VM 指令 | `4,096` |
| 紧凑布局 / 字段 | `64` 个布局，`512` 个字段 |
| 输入字节 | `1,048,576` 字节 |
| 有序批处理行数 | 每次调用 `4,096` 行 |
| Fuel 预算 | `16,000,000` |
| 超时限制（deadline） | `60,000` ms |

## 遗留 CLI 容量上限（`browniec` 0.73 / `ABI 2`）

根目录 `fairy.toml`、早期示例（`examples/*.brc`）与 `browniec` CLI 仍保留在独立的 `brownie.safe/0.3` / `0.73` 分支。

| 项目 | 遗留上限 |
| --- | --- |
| 源码输入 | `1` 个 UTF-8 `.brc` 文件，最大 `4,096` 字节（`1,024` 个 token）；项目在同一 `4,096` 字节预算内默认支持 `16` 个源文件（`--project-32` 为 `32` 个） |
| 入口函数 | `fn i32 main()`（`run`）、`fn i32 evaluate(i32)`（`eval-i32`），或配合 `--input` / `--stdin` 的字节规则 |
| 函数与 IR | `16` 个函数、`128` 个全局寄存器、`256` 条指令 |
| 调用栈帧 | `32` 层嵌套栈帧 |
| 数组与结构体 | `16` 个聚合分配点、每个数组最多 `4,096` 个元素、`64 KiB` 内存池 |
| Fuel 预算 | 默认 `256`，上限 `16,000,000` |

## 平台与特性状态

- **Linux AMD64**：`3.70.0`（`ABI 5`）规则 SDK（`libbrownie.so.5`、C/Rust 绑定；开发工作区 `v4.38.0`，历史根锁文件 `v3.30.0`）以及独立隔离的 `4.1.0`（`ABI 6`，`Fuel 5`，提交 [`b399e5ac`](https://github.com/0disoft/browniec/commit/b399e5ac)）开发版 SDK（`./brownie4`、`libbrownie.so.6`、`libbc6frame.so`）的主要目标环境。遗留 `browniec` 也支持在 seccomp 隔离工作进程（`--isolated`）中运行单文件字节规则。
- **Windows 11 x64（`MSVC`）**：支持遗留 `browniec` CLI（含 AppContainer/Job `--isolated` 工作进程）和 C ABI 第 2 版 SDK 包。
- **旧版 Linux SDK**：为回滚与既有部署保留 `ABI 4`（`2.5.0`）和 `ABI 3`（`1.59.0`）文档。
- **不在规划范围内**：JIT、GC、浮点数（`f32`/`f64`）、原始指针（`ptr`）、任意 C FFI 以及 Guest 线程。
- 实验性浏览器 Worker 支持类型化批处理和 64 位整数值。Worker 范围策略适用于 `i32`、`i64` 和 `u64`。原生回放无法验证浏览器中的执行结果。
