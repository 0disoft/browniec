---
title: 宿主集成、隔离与嵌入
description: 介绍当前 ABI 5(3.70.0) 的 C/Rust 嵌入、快照路由、遥测计数、旧版 ABI 3/4 SDK 与遗留 browniec 的操作系统隔离。
---

## 当前嵌入方案：Brownie C 3.70.0 (`ABI 5`)

切换 SDK 前，请审核离线回放报告和两个软件包的清单。在新进程中审批规则并运行有代表性的 tick，确认通过后再转发新请求。回滚时也要创建新会话。具体步骤见仓库中的 `docs/engineering/abi5-bundles.md`。

Linux AMD64 规则 SDK 将 Fairy C 编译器、结构验证器与受限 VM 封装在 `libbrownie.so.5` 中，并提供 C 和 Rust（`brownie_embed`）绑定。规则编译完全在内存中完成，不调用系统编译器。

- **预编译计划与有序批处理。** 规则计划只需编译和批准一次，可复用调用方持有的 VM 工作空间与批处理缓冲区，每次调用最多评估 `4,096` 行。
- **原生流水线与可恢复流。** 可将 `2` 至 `8` 条已批准规则组合成类型化流水线，并支持有界缓冲的分帧流处理及可选的共享超时（deadline）。
- **快照路由与回滚（`BC5_EXT_ROUTE`）。** 通过 `bc5_route_v1`（或 Rust `Route`）维护一个活动快照和一个候选快照，在校验预期世代号后发布；回滚必须为上一组阶段提供新的批准。执行中已获取的快照在释放前保持原世代，但撤销（revocation）仍会生效。
- **可选执行计数器（`BC5_EXT_TELEMETRY`）。** 可按计划或流水线阶段启用 `bc5_telemetry_v1`，统计结果分类与已完成 VM 事件的 Fuel 总量，不记录任何输入或返回值。未启用时不进行计数器加锁。
- **旧版 Linux SDK。** `ABI 4`（`2.5.0`）与 `ABI 3`（`1.59.0`）可安装在独立前缀下，用于回滚与既有部署。

## 隔离开发版 SDK：Brownie C 4.1.0（`ABI 6`）

`build/sdk6` 仅从 `libbrownie.so.6` 与 `libbc6frame.so` 导出 `bc_get_api_v6`，并提供 `./brownie4` CLI（`migrate`、`run`、`--version`）。它链接一份独立的 Fairy C `v4.38.0`（`fairyc-language/24`）标量引擎副本，要求每条路径都有 `Fuel 5` 证明，使用调用方持有的对齐会话内存执行单规则单元，并支持显式 `span` 与可选 `field` 帧边界（wire 4）。详情见仓库中的 `docs/embedding/abi6.md`。

## 遗留 `browniec` CLI 与第 2 版 C ABI

- **项目和输入输出。** `check/run --project FILE` 在 `4,096` 字节源码预算内默认支持 `16` 个源文件，使用 `--project-32` 时支持 `32` 个。字节规则可读取文件或标准输入，配置化运行可按策略发布输出。
- **宿主调用。** 显式目录和授权控制类型化请求。CLI 支持响应文件，Windows 还支持进程适配器。
- **操作系统隔离。** Windows 使用 AppContainer/Job 工作进程。Linux 对通过 `--input FILE` 或 `--stdin` 输入字节的单文件规则使用 seccomp 工作进程。隔离准备失败时返回 `unavailable`（退出码 `4`）。
- **C SDK（第 2 版）。** Windows 和 Linux AMD64 通过 `brownie.h` 支持第 2 版 C ABI。Engine 所属线程负责编译、步进、回复、取消和清理，并在宿主进程内执行。
