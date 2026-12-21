# Brownie C

[English](README.md) | [한국어](README.ko.md) | [Español](README.es.md) | **中文** | [Français](README.fr.md) | [हिन्दी](README.hi.md)

Brownie C（`.brc`）是一门使用 Fairy C 实现的嵌入式规则与字节转换语言及有界字节码虚拟机（VM）。程序在执行前经过静态检查，并在显式的 Fuel 操作预算内运行，不包含垃圾回收、浮点运算以及默认的文件或网络访问。

[3.39.0 SDK 指南（ABI 5）](docs/embedding/abi5.md) ·
[语言指南](tools/abi5/spec/language.md) ·
[语法](tools/abi5/grammar.ebnf) ·
[文档站点](docs-site/src/content/docs/zh/index.md) ·
[发布版本](https://github.com/0disoft/browniec/releases)

## 当前版本：Brownie C 3.39.0（ABI 5）

当前开发主线是面向 Linux AMD64 的 **Brownie C 3.39.0 规则 SDK（`ABI 5`，`brownie.fuel/4`）**，通过 `./brownie`、`libbrownie.so.5` 以及 C 和 Rust 绑定提供。使用锁定的 Linux Fairy C **[`v3.19.0`](https://github.com/0disoft/fairyc/releases/tag/v3.19.0)** 工具链（`toolchain.json`）构建。

- [比较两组输入限制与 Fuel 预算是否满足证明上限 (3.32)](docs/embedding/abi5.md#compare-input-limits-and-fuel-in-332) · `analyze --compare-limits`
- [实验性浏览器 SDK（3.28–3.30）、Worker 恢复与有序批处理](docs/engineering/abi5-web.md)
- **规则路由与部署对比（3.14）**：支持规则快照的暂存、发布与重新审批回滚，并可对准备目录执行 `diff` / `compare`（[详情](docs/embedding/abi5.md#rule-routes-and-deployment-comparison-in-314)）。
- **原生流水线与可恢复流（3.13）**：支持 `2`–`8` 阶段类型化流水线和带可选共享超时（3.8）的可恢复分帧流（[详情](docs/embedding/abi5.md#native-pipelines-and-resumable-streams-in-313)）。
- **紧凑记录与 SIMD 字节操作（3.12）**：支持查看紧凑布局（`le`/`be`）并聚合类型化记录字段（`sum`、`min`、`max`、`count`、`find`）（[详情](docs/embedding/abi5.md#record-field-operations-in-312)）。
- **可复用工作空间与有序批处理（3.7, 3.11）**：复用调用方持有的 VM 工作空间与批处理缓冲区，单次调用最多评估 `4,096` 行（[详情](docs/embedding/abi5.md#reusable-execution-workspace-in-311)）。
- **静态 Fuel 上界与紧凑镜像（3.5, 3.6, 3.10）**：解释路径敏感的 Fuel 上界、按调用上下文特化辅助函数、强制已批准的标量范围并生成紧凑镜像（[详情](docs/embedding/abi5.md#call-contexts-and-scalar-ranges-in-310)）。
- **契约查询与可选遥测（3.9, 3.14）**：通过 `./brownie limits --json` 查看 SDK 上限与输入类型，并可通过 `BC5_EXT_TELEMETRY` 按计划/阶段启用执行计数器。

规则示例（`examples/v3/checkout.brc`）：

```text
rule checkout(subtotal: i64, member: bool, coupon: i64): i64 {
    if subtotal < 0 {
        fail InvalidSubtotal
    }
    if coupon < 0 {
        fail InvalidCoupon
    }
    var total := subtotal
    if member && subtotal >= 30000 {
        if coupon > subtotal {
            total = 0
        } else {
            total -= coupon
        }
    }
    if total < 30000 {
        total += 3000
    }
    return total
}
```

### 快速开始（ABI 5 / Linux AMD64）

在 `build/toolchain` 中准备好锁定的 Fairy C `v3.19.0` 工具链后运行：

```sh
python3 -B tools/build-abi5.py
./brownie check examples/v3/checkout.brc
./brownie analyze examples/v3/ledger.brc --explain
./brownie limits --json
```

请参阅 [examples/v3](examples/v3)、[语言指南](tools/abi5/spec/language.md)、[语法](tools/abi5/grammar.ebnf)以及 [ABI 5 构建与验证说明](docs/embedding/abi5.md#build-and-verify-in-the-repository)。可使用 `python3 -B tools/verify-abi5.py build/sdk5` 验证构建出的 SDK。

### `brownie` CLI 命令（ABI 5）

| 命令 | 用途 |
| --- | --- |
| `brownie init PROJECT [--template ...]` | 创建规则项目模板（`shipping`、`checkout` 或 `ledger`） |
| `brownie prepare PROJECT [选项]` | 编译并准备含上限、限制与策略的部署目录 |
| `brownie check PROJECT [--json]` | 不执行代码，仅编译并静态验证 v3 规则 |
| `brownie run PROJECT --deployment ... --policy ... --run ... --input ...` | 使用 JSON 标量或字节输入运行已批准规则 |
| `brownie pipeline PROJECT --input ...` | 运行多阶段类型化规则流水线 |
| `brownie stream PROJECT --deployment ... --policy ... --run ... --input ...` | 运行分帧行流（可选 `--batch-size`） |
| `brownie analyze PROJECT [--explain] [--input-bytes N] [--ranges ...]` | 计算结构化 Fuel 上界并解释成本路径 |
| `brownie inspect PROJECT [--layouts]` | 查看编译元数据与紧凑记录布局 |
| `brownie fmt` / `brownie fix` / `brownie explain` | 格式化源码、应用安全修复或解释诊断码 |
| `brownie diff OLD NEW` / `brownie compare OLD NEW --input ...` | 对比部署元数据或运行结果与 Fuel 差值 |
| `brownie migrate PROJECT` | 迁移旧版项目清单 |
| `brownie limits [--json]` | 显示 ABI 5 限制（`65,536` 源码字节、`128` 函数、`4,096` 批处理行数、`1,048,576` 输入字节）及类型 |

## 旧版 SDK（ABI 4 / ABI 3）

- **[Linux AMD64 SDK 2.5.0（ABI 4）](docs/embedding/abi4.md)**：支持在流水线中串联最多八条[规则](docs/embedding/abi4.md#rule-pipelines-in-25)、[分帧流](docs/embedding/abi4.md#framed-streams-in-24)、[受支持字节规则的 Fuel 上界证明](docs/embedding/abi4.md#byte-rule-proofs-in-22)以及最多八个整数字段的记录。详见[单工作进程测量](docs/embedding/abi4.md#single-worker-execution-in-23)与 [checkout 示例](examples/record-checkout.brc)。请保留 ABI 3 SDK 以便回滚，并在运行迁移项目前重新批准。
- **[Linux AMD64 开发 SDK 1.59.0（ABI 3）](docs/embedding/abi3.md#relocatable-sdk)**：为单次与批量整数及只读字节规则提供 `browniec-sdk`、CMake、pkg-config 和 Rust 集成。[数据包基准](docs/embedding/abi3.md#prepared-byte-calls-and-benchmarking-in-115) · [自动调度与调优](docs/embedding/abi3.md#adaptive-byte-batches-in-119)

## 遗留 CLI 与语言（`browniec` 0.73 / ABI 2）

> [!NOTE]
> 根目录 `fairy.toml`、早期示例（`examples/*.brc`）与 `browniec` CLI 仍保留在独立的遗留 `brownie.safe/0.3` / `0.73` 分支（与 `brownie` 3.39.0 / ABI 5 分离）。[文档站点](docs-site/src/content/docs/zh/index.md)现已同时包含 v3（ABI 5）与遗留章节。

### 概览

- **执行前静态检查**：类型不匹配、`switch` 分支遗漏以及冲突的 `ref` / `ref mut` 切片借用都会在 VM 启动前被拒绝。
- **确定性 `--fuel` 计量**：每条 VM 操作都会消耗 Fuel（默认 `256`，上限 `16,000,000`），可干净地终止死循环；整数溢出、除零与越界访问也会触发可控陷阱。
- **受控 VM 边界**：字节码仅从源码在内存中生成，不存在 JIT、外部字节码加载、GC、浮点类型、裸指针（`ptr`）或默认操作系统 I/O。
- **隔离执行与宿主策略**：支持 `--isolated` 隔离执行（Windows AppContainer/Job 工作进程或 Linux 子进程工作进程）以及基于策略和目录的显式宿主权限授予。
- **可嵌入的 C SDK（第 2 版）**：为可信原生宿主应用提供独立的 [Windows](docs/embedding/windows-c-sdk.md) 与 [Linux](docs/embedding/linux-c-sdk.md) C SDK 包。

遗留示例（`examples/shipping-fee.brc`）：

```c
module main;

fn i32 evaluate(i32 order_total) {
    if (order_total < 30000) {
        return 3000;
    }
    return 0;
}
```

### 快速开始（遗留 `browniec` 发布包）

将对应平台的 Windows AMD64 或 Linux AMD64 CLI ZIP 和同一版本的
`SHA256SUMS.txt` 下载到同一个目录。快速开始指南说明如何校验、解压并运行
`check`、`run` 和 `eval-i32`。
[发布版本](https://github.com/0disoft/browniec/releases) · [分平台操作步骤](README.md#quickstart-legacy-browniec-releases)

在 C 应用中嵌入 Brownie C 时，请下载相应平台的 C SDK。
[Windows C SDK](docs/embedding/windows-c-sdk.md) · [Linux C SDK](docs/embedding/linux-c-sdk.md)

从源码构建请参阅[开发指南](DEVELOPMENT.md)。

### 遗留规则求值与示例运行

以下附加示例使用源码工作目录和在该目录构建的 `browniec` CLI。

- **单标量规则与 CSV 批量测试**：
  ```powershell
  ./build/browniec.exe eval-i32 examples/shipping-fee.brc 29999 --json
  ./build/browniec.exe eval-i32 examples/shipping-fee.brc 30000 --json
  ./build/browniec.exe test-i32 examples/shipping-fee.brc examples/shipping-fee.csv
  ```
  `eval-i32` 分别返回 `3000` 和 `0`；`test-i32` 仅编译一次并报告 `test-i32: 2 cases passed`。
- **二进制订单账本（`examples/packet-ledger.brc`）**：
  ```powershell
  python -c "from pathlib import Path; Path('build/packet-ledger.bin').write_bytes(bytes.fromhex('464201010102030090'))"
  ./build/browniec.exe run examples/packet-ledger.brc --input build/packet-ledger.bin --fuel 16000000 --json-v2
  ```
  校验带模 251 校验和的二进制账本帧并返回 `return_i32: 6`（格式错误返回 `-1` 至 `-5`）。详见[回归验证命令](VALIDATION.md#binary-order-ledger-regression)。

### 遗留 `browniec` CLI 命令

| 命令 | 用途 |
| --- | --- |
| `browniec check SOURCE` / `--project FILE` | 编译并检查语法、类型与借用，不运行客户代码 |
| `browniec run SOURCE` / `--project FILE` | 验证并运行程序（支持 `--input FILE\|--stdin`、`--fuel N`、`--isolated`） |
| `browniec eval-i32 SOURCE N` | 计算纯 `i32` `evaluate` 规则（Windows 支持 `--isolated`） |
| `browniec test-i32` / `test-project` | 单次编译运行 CSV / 用例预期结果批量测试 |
| `browniec inspect` | 查看 `--ir`、`--limits`、`--capabilities` 或 `--project-profiles` |
| `browniec catalog-hash` / `catalog-diff` | 计算目录 SHA-256 摘要并审计宿主写入权限 |

传入 `--json`（`browniec.result/v1`）或 `--json-v2`（`browniec.result/v2`）可输出机器可读结果。单文件 CLI 输入上限为 `4,096` UTF-8 字节；普通项目在相同的 `4,096` 字节源码预算下默认支持 `16` 个源文件（使用 `--project-32` 支持 `32` 个）。详见 [CLI 契约](docs/cli/command-contract.md)与[配置说明](docs/cli/configuration.md)。

### 遗留语言配置与交付边界

`brownie.safe/0.3` 配置面向应用数据校验、字节编解码与规则求值：

- **包含**：`bool`、`u8`、`i32`、`i64`、`u32`、`usize`；标量数组（`1..4096` 个元素）；受限无环普通 `struct`；`ref` / `ref mut` 借用与文本/字节视图；`Option` / `Result` 与 `?`；受检算术。
- **排除**：用户自定义 `resource`、泛型、任意枚举、裸指针、FFI、JIT、动态字符串、映射表、闭包、线程及客户侧 GC。

| 层次 | 设计定位 | 当前状态 |
| --- | --- | --- |
| `core` | 源码编译器与有界 VM CLI | 实验子集已启用（`i32`/`i64`/`u8`/`u32`/`usize`/`bool`、数组、普通结构体、切片、`?`、`--project`、`eval-i32`） |
| `restricted` | 隔离工作进程 + 代理 | Windows AppContainer/Job 工作进程（支持标量规则、单文件与配置项目）；Linux 工作进程路由（支持字节输入与配置项目） |
| `embed` | 基于 C ABI 的原生宿主嵌入 | Windows 与 Linux 第 2 版 C SDK 包（[Windows](docs/embedding/windows-c-sdk.md)、[Linux](docs/embedding/linux-c-sdk.md)）；Linux AMD64 ABI 3/4/5 SDK |

常规 CLI 命令仅适用于**可信本地源码**；不可信源码必须通过系统隔离工作进程（`--isolated`）运行。通过 VM 检查并不代表规则业务逻辑正确，也不保证外部宿主适配器的安全性。

## 文档

| 主题 | 文档 |
| --- | --- |
| 当前 3.39.0 SDK 与语言 | [ABI 5 指南](docs/embedding/abi5.md) · [语言指南](tools/abi5/spec/language.md) · [语法](tools/abi5/grammar.ebnf) · [v3 示例](examples/v3) |
| 旧版 SDK | [ABI 4 指南](docs/embedding/abi4.md) · [ABI 3 指南](docs/embedding/abi3.md) |
| 文档站点 | [docs-site](docs-site/src/content/docs/zh/index.md) · [v0.39.0 发布说明](docs/ops/releases/v0.39.0.md) |
| 架构与信任边界 | [ARCHITECTURE.md](ARCHITECTURE.md) · [产品规格](docs/product/02-spec.md) · [设计基线](docs/design-baseline.md) |
| 遗留 CLI 与嵌入契约 | [命令契约](docs/cli/command-contract.md) · [输出与退出码](docs/cli/output-and-exit-codes.md) · [Linux CLI 说明](docs/engineering/linux-native-cli.md) |
| 工程索引与进展 | [docs/README.md](docs/README.md) · [路线图](docs/product/01-roadmap.md) · [待完成工作](docs/product/04-remaining-work.md) |
| 开发与验证 | [DEVELOPMENT.md](DEVELOPMENT.md) · [VALIDATION.md](VALIDATION.md) · [M0 探针](probes/m0/README.md) · [CONTRIBUTING.md](CONTRIBUTING.md) |

## 许可证

[Apache-2.0 WITH LLVM-exception](LICENSE) (`Copyright 2026 0disoft`) — 请参阅 [LICENSE-LLVM-EXCEPTION](LICENSE-LLVM-EXCEPTION)、[NOTICE](NOTICE) 与 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。`editors/vscode` 扩展包保留 `Apache-2.0`。
