---
title: 宿主集成、隔离与嵌入
description: 区分当前公开 CLI 可运行的功能、内部 Engine 代码中的组件，以及尚在规划中的特性。
---

- **项目和输入输出。** `check/run --project FILE` 默认支持 16 个源文件，使用 `--project-32` 时支持 32 个。字节规则可读取文件或标准输入。配置化运行可按策略发布输出。
- **宿主调用。** 显式目录和授权控制类型化请求。CLI 支持响应文件，Windows 还支持进程适配器。
- **操作系统隔离。** Windows 使用 AppContainer。Linux 对通过 `--input FILE` 或 `--stdin` 输入字节的单文件规则使用 seccomp。隔离准备失败时返回 `unavailable`（退出码 `4`）。
- **C SDK。** Windows 和 Linux AMD64 通过 `brownie.h` 支持第 2 版 C ABI。Engine 所属线程负责编译、步进、回复、取消和清理。SDK 在宿主进程内执行。
