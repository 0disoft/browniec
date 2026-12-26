---
title: 宿主集成与嵌入
description: 介绍 Brownie C 4.9.0(ABI 6) 与 3.70.0(ABI 5) 的 C 与 Rust 原生嵌入。
---

## 隔离开发版 SDK：Brownie C 4.9.0（`ABI 6`）

`build/sdk6` 从 `libbrownie.so.6` 与 `libbc6frame.so` 导出 `bc_get_api_v6`，并提供 `./brownie4` CLI（`migrate`、`run`、`--version`）。它链接一份独立的 Fairy C `v4.38.0`（`fairyc-language/24`）标量引擎副本，要求每条路径都有 `Fuel 5` 证明，使用调用方持有的对齐会话内存执行单规则单元，并支持显式 `span` 与可选 `field` 帧边界（wire `4`）。详情见仓库中的 `docs/embedding/abi6.md`。

C 策略接口和命令行支持最多 16 条必执行的标量规则。所有检查完成后才发布结果，拒绝优先于允许。 (`bc_get_policy_v1`, `policy-check`, `policy-run`)

一次审批即可将已验证的数据包字段和主机事实绑定到策略图。 (`bc_get_frame_policy_v1`, `brownie.frame-policy/1`)

标签表支持最多 256 条 u8 规则。索引审批会验证指定标签以外的所有输入。 (`bc_get_tag_table_v1`, `brownie.tag-table/1`)

Linux C API 和命令行可使用已验证的 `segments.brc` 规则对分段的 16 位记录进行向量求和。 (`bc_get_segments_v1`, `--segment-size`)

数据包访问策略在 Linux C 和 Rust、标量参考实现及 Chrome Worker 上使用同一决策约定。每个目标都需要单独审批。 (`bc_get_cross_v1`, `brownie.cross/1`)

`policy-review` 使用同一组已批准的测试数据重放两项审批，报告首个差异并隐藏原始输入值。

## 规则编写与多规则 SDK：Brownie C 3.70.0（`ABI 5`）

切换 SDK 前，请审核离线回放报告和两个软件包的清单。在新进程中审批规则并运行有代表性的 tick，确认通过后再转发新请求。回滚时也要创建新会话。具体步骤见仓库中的 `docs/engineering/abi5-bundles.md`。

Linux AMD64 规则 SDK 将 Fairy C 编译器、结构验证器与受限 VM 封装在 `libbrownie.so.5` 中，并提供 C 和 Rust（`brownie_embed`）绑定。规则编译完全在内存中完成，不调用系统编译器。

- **预编译计划与有序批处理。** 规则计划只需编译和批准一次，可复用调用方持有的 VM 工作空间与批处理缓冲区，每次调用最多评估 `4,096` 行。
- **原生流水线与可恢复流。** 可将 `2` 至 `8` 条已批准规则组合成类型化流水线，并支持有界缓冲的分帧流处理及可选的共享超时（deadline）。
- **快照路由与回滚（`BC5_EXT_ROUTE`）。** 通过 `bc5_route_v1`（或 Rust `Route`）维护一个活动快照和一个候选快照，在校验预期世代号后发布；回滚必须为上一组阶段提供新的批准。执行中已获取的快照在释放前保持原世代，但撤销（revocation）仍会生效。
- **可选执行计数器（`BC5_EXT_TELEMETRY`）。** 可按计划或流水线阶段启用 `bc5_telemetry_v1`，统计结果分类与已完成 VM 事件的 Fuel 总量，不记录任何输入或返回值。未启用时不进行计数器加锁。
- **采样对比（`BC5_EXT_SHADOW`）。** 在单个工作线程会话中先交付活动结果，再同步比较候选世代。
