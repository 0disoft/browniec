---
title: 当前支持范围与限制
description: Brownie C 4.9.0(ABI 6) 与 3.70.0(ABI 5) 的已验证上限与平台范围。
---

Brownie C 刻意保持严格的编译期与运行期边界，使 Guest 求值保持小巧且可预测。本页列出当前 Linux AMD64 **Brownie C 4.9.0（`ABI 6`）**与 **Brownie C 3.70.0（`ABI 5`）** SDK 的限制。

> **验证基线**：`2026-12-22` · 提交 [`b2e7fdd0`](https://github.com/0disoft/browniec/commit/b2e7fdd0)（`ABI 5`） · `2026-12-26` · 提交 [`1ec96b5a`](https://github.com/0disoft/browniec/commit/1ec96b5a)（`ABI 6`）

> <strong>警告</strong>：在 `v7.7.0` 发布之前，不建议将 Brownie C 用于重要项目。`v7.0.0` 发布后，之前的所有版本及其下游依赖将被移除。

## Brownie C 4.9.0（`ABI 6`，`Fuel 5`）

隔离的 `build/sdk6` 开发版 SDK 基于 Fairy C `v4.43.0`（`fairyc-language/24`），包含 `./brownie4`、`libbrownie.so.6`、`libbc6frame.so`、C 头文件与 Rust 绑定。每个单元运行一条规则，要求每条路径都有证明，使用调用方持有的对齐会话内存，并支持显式 `span` 与可选 `field` 帧边界（wire `4`）。

C 策略接口和命令行支持最多 16 条必执行的标量规则。所有检查完成后才发布结果，拒绝优先于允许。 (`bc_get_policy_v1`, `policy-check`, `policy-run`)

一次审批即可将已验证的数据包字段和主机事实绑定到策略图。 (`bc_get_frame_policy_v1`, `brownie.frame-policy/1`)

标签表支持最多 256 条 u8 规则。索引审批会验证指定标签以外的所有输入。 (`bc_get_tag_table_v1`, `brownie.tag-table/1`)

Linux C API 和命令行可使用已验证的 `segments.brc` 规则对分段的 16 位记录进行向量求和。 (`bc_get_segments_v1`, `--segment-size`)

数据包访问策略在 Linux C 和 Rust、标量参考实现及 Chrome Worker 上使用同一决策约定。每个目标都需要单独审批。 (`bc_get_cross_v1`, `brownie.cross/1`)

`policy-review` 使用同一组已批准的测试数据重放两项审批，报告首个差异并隐藏原始输入值。

格式 5 选择 packet/1，深度为 2，最多包含三个子项，每个子项最多有六个数据字节。版本 2 区分序号缺失和序号为零。

格式 6（stream）在单次调用中只读借用完整的已验证正文，并将分片输入保存在有界会话空间中。

## Brownie C 3.70.0（`ABI 5`，`brownie.fuel/4`）

Linux AMD64 规则 SDK 基于 Fairy C `v4.43.0`（`fairyc-language/24`），包含 `./brownie`、`libbrownie.so.5`、C/Rust 绑定、7 个 JSON Schema 文件以及 `brownie.fuel/4` 成本模型。运行 `./brownie limits --json` 可查看实时限制。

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

## 平台与范围外特性

- **Linux AMD64**：`ABI 6`（`4.9.0`、`libbrownie.so.6`、`libbc6frame.so`）与 `ABI 5`（`3.70.0`、`libbrownie.so.5`）的主要验证目标环境。
- **不在规划范围内**：JIT、GC、浮点数（`f32`/`f64`）、原始指针（`ptr`）、任意 C FFI、递归、导入以及 Guest 线程。
