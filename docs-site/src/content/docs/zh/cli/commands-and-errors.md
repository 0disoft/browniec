---
title: CLI 用法与常见错误
description: 公开 browniec 命令、退出码以及常见错误的快速排查方法。
---

> 本页为维护现有项目介绍旧版 `browniec` CLI（0.73，ABI 2）。新项目请从[运行第一条 ABI 5 规则](../../v3/first-rule/)开始。

`check` 用于验证，`run` 用于执行。两者都支持 `--project FILE`。指定 `--project-32` 可将默认 16 个源文件的上限提高到 32 个，源码总大小仍为 4096 字节。`eval-i32` 调用 `evaluate(i32)`。

## 公开命令

<!-- cli-output:start -->
| 命令 | 输出选项 | 通道 | 模式 |
| --- | --- | --- | --- |
| `browniec --version` | — | `stdout` | — |
| `browniec --version` | `--json` | `stdout` | `browniec.version/v1` |
| `browniec check SOURCE` | — | `stderr` | — |
| `browniec check SOURCE` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec check SOURCE` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec check SOURCE --isolated` | — | `stderr` | — |
| `browniec check SOURCE --isolated` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec check SOURCE --isolated` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec check --project FILE --source-manifest` | `--json` | `stdout` | `browniec.source-manifest/v1` |
| `browniec check --project FILE --policy FILE --run FILE --effective-config` | `--json` | `stdout` | `browniec.effective-config/v1` |
| `browniec check --project FILE --isolated` | — | `stderr` | — |
| `browniec check --project FILE --isolated` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec check --project FILE --isolated` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec check SOURCE --catalog FILE --policy FILE --run FILE` | — | `stderr` | — |
| `browniec check SOURCE --catalog FILE --policy FILE --run FILE` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec check SOURCE --catalog FILE --policy FILE --run FILE` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec check --project FILE --catalog FILE --policy FILE --run FILE` | — | `stderr` | — |
| `browniec check --project FILE --catalog FILE --policy FILE --run FILE` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec check --project FILE --catalog FILE --policy FILE --run FILE` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec check --project FILE --catalog FILE --policy FILE --run FILE --isolated` | — | `stderr` | — |
| `browniec check --project FILE --catalog FILE --policy FILE --run FILE --isolated` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec check --project FILE --catalog FILE --policy FILE --run FILE --isolated` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec run SOURCE --catalog FILE --policy FILE --run FILE --host-replies FILE` | — | `stderr` | — |
| `browniec run SOURCE --catalog FILE --policy FILE --run FILE --host-replies FILE` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec run SOURCE --catalog FILE --policy FILE --run FILE --host-replies FILE` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec run SOURCE --isolated [--fuel N]` | — | `stderr` | — |
| `browniec run SOURCE --isolated [--fuel N]` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec run SOURCE --isolated [--fuel N]` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec run --project FILE --isolated [--fuel N]` | — | `stderr` | — |
| `browniec run --project FILE --isolated [--fuel N]` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec run --project FILE --isolated [--fuel N]` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec run SOURCE --catalog FILE --policy FILE --run FILE --host-adapter ID REVISION EXE` | — | `stderr` | — |
| `browniec run SOURCE --catalog FILE --policy FILE --run FILE --host-adapter ID REVISION EXE` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec run SOURCE --catalog FILE --policy FILE --run FILE --host-adapter ID REVISION EXE` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec run --project FILE --catalog FILE --policy FILE --run FILE --host-replies FILE [--input FILE\|--stdin] [--output FILE\|--output-text FILE]` | — | `stderr` | — |
| `browniec run --project FILE --catalog FILE --policy FILE --run FILE --host-replies FILE [--input FILE\|--stdin] [--output FILE\|--output-text FILE]` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec run --project FILE --catalog FILE --policy FILE --run FILE --host-replies FILE [--input FILE\|--stdin] [--output FILE\|--output-text FILE]` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec run --project FILE --catalog FILE --policy FILE --run FILE --host-replies FILE [--input FILE\|--stdin] [--output FILE\|--output-text FILE] --isolated` | — | `stderr` | — |
| `browniec run --project FILE --catalog FILE --policy FILE --run FILE --host-replies FILE [--input FILE\|--stdin] [--output FILE\|--output-text FILE] --isolated` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec run --project FILE --catalog FILE --policy FILE --run FILE --host-replies FILE [--input FILE\|--stdin] [--output FILE\|--output-text FILE] --isolated` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec run --project FILE --catalog FILE --policy FILE --run FILE --host-adapter ID REVISION EXE [--input FILE\|--stdin] [--output FILE\|--output-text FILE]` | — | `stderr` | — |
| `browniec run --project FILE --catalog FILE --policy FILE --run FILE --host-adapter ID REVISION EXE [--input FILE\|--stdin] [--output FILE\|--output-text FILE]` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec run --project FILE --catalog FILE --policy FILE --run FILE --host-adapter ID REVISION EXE [--input FILE\|--stdin] [--output FILE\|--output-text FILE]` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec run --project FILE --catalog FILE --policy FILE --run FILE --host-adapter ID REVISION EXE [--input FILE\|--stdin] [--output FILE\|--output-text FILE] --isolated` | — | `stderr` | — |
| `browniec run --project FILE --catalog FILE --policy FILE --run FILE --host-adapter ID REVISION EXE [--input FILE\|--stdin] [--output FILE\|--output-text FILE] --isolated` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec run --project FILE --catalog FILE --policy FILE --run FILE --host-adapter ID REVISION EXE [--input FILE\|--stdin] [--output FILE\|--output-text FILE] --isolated` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec run SOURCE [--input FILE\|--stdin] [--fuel N]` | — | `stderr` | — |
| `browniec run SOURCE [--input FILE\|--stdin] [--fuel N]` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec run SOURCE [--input FILE\|--stdin] [--fuel N]` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec check --project FILE` | — | `stderr` | — |
| `browniec check --project FILE` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec check --project FILE` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec run --project FILE [--input FILE\|--stdin] [--fuel N]` | — | `stderr` | — |
| `browniec run --project FILE [--input FILE\|--stdin] [--fuel N]` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec run --project FILE [--input FILE\|--stdin] [--fuel N]` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec check --project FILE --policy FILE --run FILE` | — | `stderr` | — |
| `browniec check --project FILE --policy FILE --run FILE` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec check --project FILE --policy FILE --run FILE` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec check --project FILE --isolated --policy FILE --run FILE` | — | `stderr` | — |
| `browniec check --project FILE --isolated --policy FILE --run FILE` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec check --project FILE --isolated --policy FILE --run FILE` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec run --project FILE --policy FILE --run FILE [--input FILE\|--stdin] [--output FILE\|--output-text FILE]` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec run --project FILE --policy FILE --run FILE [--input FILE\|--stdin] [--output FILE\|--output-text FILE]` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec run --project FILE --isolated --policy FILE --run FILE [--input FILE\|--stdin] [--output FILE\|--output-text FILE]` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec run --project FILE --isolated --policy FILE --run FILE [--input FILE\|--stdin] [--output FILE\|--output-text FILE]` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec eval-i32 SOURCE N [--fuel N]` | — | `stderr` | — |
| `browniec eval-i32 SOURCE N [--fuel N]` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec eval-i32 SOURCE N [--fuel N]` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec eval-i32 SOURCE N [--fuel N] --isolated` | — | `stderr` | — |
| `browniec eval-i32 SOURCE N [--fuel N] --isolated` | `--json` | `stdout` | `browniec.result/v1` |
| `browniec eval-i32 SOURCE N [--fuel N] --isolated` | `--json-v2` | `stdout` | `browniec.result/v2` |
| `browniec catalog-diff OLD NEW --deny-new-write` | — | `stdout` | — |
| `browniec catalog-diff OLD NEW` | `--json` | `stdout` | `browniec.catalog-diff/v1` |
| `browniec test-i32 SOURCE CASES [--fuel N]` | — | `stderr` | — |
| `browniec inspect SOURCE --ir` | — | `stdout` | — |
| `browniec inspect SOURCE --ir` | `--json` | `stdout` | `browniec.ir/v1` |
| `browniec inspect SOURCE --limits` | `--json` | `stdout` | `browniec.limits/v1` |
<!-- cli-output:end -->

表格列出成功时的输出。选项列中的破折号表示默认文本模式。文本错误写入 stderr。使用 JSON 选项时，结果或源代码错误均以单个对象写入 stdout。

## 退出码

- <strong>`0`</strong>：执行成功完成（即使 Guest 代码返回的 `return_i32` 非零）
- <strong>`2`</strong>：CLI 参数无效，或 `--fuel` 超出 `0..16000000` 范围
- <strong>`3`</strong>：编译/类型/借用检查失败，或超出 `compile_limit`
- <strong>`4`</strong> — 策略拒绝、不支持的模式或隔离准备失败（`unavailable`）
- <strong>`5`</strong>：运行时陷阱或配额耗尽（`fuel`、`overflow`、`zero_divisor`、`bounds`、`frame_limit`）
- <strong>`6`</strong>：编译器或虚拟机内部不变量错误
- <strong>`7`</strong>：源文件 IO 读取失败（`input_io`）

## 常见错误与解决方法

1. <strong>在循环或数组程序中遇到 `fuel` 错误（退出码 `5`）</strong>：请记住，在 `main()` 运行之前，数组初始化就要消耗 `65,537` Fuel。请传入 `--fuel 100000` 或 `--fuel 1000000`。
2. <strong>使用 `--isolated` 时返回 `unavailable`（退出码 `4`）</strong>：Windows 支持隔离运行使用标量、定长数组、普通记录或字节和文本视图的单文件 `check` 和 `run`。在 Linux 上，`run SOURCE --isolated` 支持通过 `--input FILE` 或 `--stdin` 接收字节的规则。隔离准备失败或选项组合不受支持时，命令会停止。
3. <strong>处理较大文件时出现 `compile_limit`（退出码 `3`）</strong>：公开 CLI 的输入上限为 `4096` 个 UTF-8 字节、`1024` 个 token、`16` 个函数以及 `256` 条指令。
4. <strong>运行时陷阱（退出码 `5`）</strong>：结合 `--json` 查看 `error.kind` 和 `byte_offset`，定位 `overflow`、`zero_divisor` 或越界 `bounds` 错误。
