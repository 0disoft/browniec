# Brownie C

[English](README.md) | [한국어](README.ko.md) | [Español](README.es.md) | **中文** | [Français](README.fr.md) | [हिन्दी](README.hi.md)

Brownie C（`.brc`）让应用程序可以嵌入计算折扣、校验二进制记录等规则。用 Fairy C 编写的字节码虚拟机会在执行前进行静态检查，并在显式 Fuel 预算内运行，不包含垃圾回收、浮点运算或默认外部 I/O。

[4.9.0 SDK（ABI 6）](docs/embedding/abi6.md) ·
[3.70.0 规则 SDK（ABI 5）](docs/embedding/abi5.md) ·
[语言指南](tools/abi5/spec/language.md) ·
[语法](tools/abi5/grammar.ebnf) ·
[文档站点](docs-site/src/content/docs/zh/index.md) ·
[发布版本](https://github.com/0disoft/browniec/releases)

> [!WARNING]
> 在 `v7.7.0` 发布之前，不建议将 Brownie C 用于重要项目。
> `v7.0.0` 发布后，之前的所有版本及其下游依赖将被移除。

## 设计目标

让宿主程序能够安全地嵌入规则并预估执行成本。宿主程序审核输入条件并设置 Fuel 预算。规则运行时不使用垃圾回收或浮点运算，也不能直接访问外部输入输出资源。

我们的目标是保持运行时精简，每个目标平台只分发必要的构建产物。验证结果仅适用于列出的平台和用例。请在实际应用中测量体积和延迟。

## Brownie C 4.9.0（`ABI 6`，`Fuel 5`）

Linux AMD64 上的隔离开发版 SDK（`build/sdk6`、`libbrownie.so.6`、`libbc6frame.so`）通过 C 与 Rust 接口及 `./brownie4` CLI（`migrate`、`run`、`--version`）导出 `bc_get_api_v6`。它链接一份独立的 Fairy C `v4.43.0`（`fairyc-language/24`）标量引擎副本，要求每条执行路径都有证明，在调用方持有的对齐会话内存中执行单规则单元，并支持显式 `span` 与可选 `field` 帧边界（wire `4`）。

C 策略接口和命令行支持最多 16 条必执行的标量规则。所有检查完成后才发布结果，拒绝优先于允许。 (`bc_get_policy_v1`, `policy-check`, `policy-run`)

一次审批即可将已验证的数据包字段和主机事实绑定到策略图。 (`bc_get_frame_policy_v1`, `brownie.frame-policy/1`)

标签表支持最多 256 条 u8 规则。索引审批会验证指定标签以外的所有输入。 (`bc_get_tag_table_v1`, `brownie.tag-table/1`)

Linux C API 和命令行可使用已验证的 `segments.brc` 规则对分段的 16 位记录进行向量求和。 (`bc_get_segments_v1`, `--segment-size`)

数据包访问策略在 Linux C 和 Rust、标量参考实现及 Chrome Worker 上使用同一决策约定。每个目标都需要单独审批。 (`bc_get_cross_v1`, `brownie.cross/1`)

`policy-review` 使用同一组已批准的测试数据重放两项审批，报告首个差异并隐藏原始输入值。

分帧规则示例（`examples/v4/frame.brc`）：

```text
rule frame(body: bytes): i32 {
    return sum(i32, body)
}
```

在已配置的 Fairy C `v4.43.0` ABI 5 开发环境中构建、验证并运行：

```sh
source build/abi5-dev/env.sh
python3 -B tools/abi6/build.py
/usr/bin/python3 -B tools/abi6/verify.py
./brownie4 --version
```

`migrate`、`run`、分帧参数与宿主会话契约见 [ABI 6 指南](docs/embedding/abi6.md)与 [v4 示例](examples/v4)。

## 规则编写与多规则 SDK（`3.70.0`，`ABI 5`，`brownie.fuel/4`）

Linux AMD64 规则 SDK 基于 [Fairy C `v4.43.0` 与 `fairyc-language/24`](tools/abi5/fc24/README.md)，提供 `./brownie`、`libbrownie.so.5`、C/Rust（`brownie_embed`）绑定、7 个 JSON Schema 以及 `brownie.fuel/4` 成本模型。

- **静态 Fuel 与标量范围**：解释路径敏感的 Fuel 上界、按调用上下文特化辅助函数、强制已批准的 `i32`/`i64`/`u64` 范围、比较两组限额与预算（`analyze --compare-limits`）并生成紧凑镜像。
- **紧凑布局与 SIMD 字节操作**：定义显式 `le`/`be` 字节序的紧凑记录，并在有界范围内聚合字段（`sum`、`min`、`max`、`count`、`find`）。
- **流水线、流与批处理**：串联 `2`–`8` 条已批准规则、运行共享超时的分帧流、复用调用方持有的 VM 工作空间，并支持单批最多 `4,096` 行。
- **路由、对比与遥测**：支持重新审批回滚的快照切换（`BC5_EXT_ROUTE`）、语料与采样对比（`compare --corpus`、`BC5_EXT_SHADOW`）、可选执行计数器（`BC5_EXT_TELEMETRY`）、本地软件包验证与回滚（[软件包流程](docs/engineering/abi5-bundles.md)）及 tick 记录/回放（`tick-record`、`tick-replay`）。
- **实验性浏览器 SDK**：独立的 Ubuntu Wasm 构建，支持类型化标量、字节和记录规则、Worker 恢复、有序批处理与整 tick 超时控制（[网页指南](docs/engineering/abi5-web.md)）。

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

### 快速开始（`./brownie`，Linux AMD64）

```sh
python3 -B tools/build-abi5.py
./brownie check examples/v3/checkout.brc
./brownie analyze examples/v3/ledger.brc --explain
./brownie limits --json
```

使用 `/usr/bin/python3 -B tools/verify-abi5.py build/sdk5` 验证构建出的 SDK。参阅 [examples/v3](examples/v3)、[语言指南](tools/abi5/spec/language.md)与[语法](tools/abi5/grammar.ebnf)。

### `brownie` CLI 命令

| 命令 | 用途 |
| --- | --- |
| `brownie init PROJECT [--template ...]` | 创建规则项目模板（`shipping`、`checkout` 或 `ledger`） |
| `brownie prepare PROJECT [选项]` | 编译并准备含上限、限制与策略的部署目录 |
| `brownie check PROJECT [--json]` | 不执行代码，仅编译并静态验证 v3 规则 |
| `brownie run PROJECT --deployment ... --policy ... --run ... --input ...` | 使用 JSON 标量或字节输入运行已批准规则 |
| `brownie pipeline PROJECT --input ... [--stream [--batch-size N]]` | 运行多阶段类型化规则流水线或分帧流水线流 |
| `brownie stream PROJECT --deployment ... --policy ... --run ... --input ...` | 运行分帧行流（可选 `--batch-size`） |
| `brownie analyze PROJECT [--explain] [--compare-limits BEFORE AFTER]` | 计算 Fuel 上界、解释成本路径或比较限额与预算 |
| `brownie inspect PROJECT [--layouts]` | 查看编译元数据与紧凑记录布局 |
| `brownie fmt` / `brownie fix` / `brownie explain` | 格式化源码、应用安全修复或解释诊断码 |
| `brownie diff OLD NEW` / `brownie compare OLD NEW --input ...` | 对比部署元数据或运行结果与 Fuel 差值 |
| `brownie compare OLD NEW --corpus FILE --format jsonl --strict-contract` | 比较一组输入的执行结果与 Fuel 消耗，并报告严格的路由兼容性 |
| `brownie preflight PREPARED --target typed-worker --json` | 检查 Worker 兼容性，不授予执行权限 |
| `brownie tick-record TICK ACTIVE --inputs FILE` | 使用指定输入保存回放用例 |
| `brownie tick-replay CASE ACTIVE CANDIDATE --inputs FILE --trace` | 定位首次差异，包括中间结果 |
| `brownie tick-replay --suite SUITE ACTIVE CANDIDATE` | 检查必选用例与允许的变更，不切换会话 |
| `brownie migrate PROJECT` | 迁移项目清单 |
| `brownie limits [--json]` | 显示 ABI 5 限制（`65,536` 源码字节、`128` 函数、`4,096` 批处理行数、`1,048,576` 输入字节）及类型 |

## 文档

| 主题 | 文档 |
| --- | --- |
| ABI 6 SDK 与示例 | [ABI 6 指南](docs/embedding/abi6.md) · [v4 示例](examples/v4) |
| ABI 5 SDK 与语言 | [ABI 5 指南](docs/embedding/abi5.md) · [语言指南](tools/abi5/spec/language.md) · [语法](tools/abi5/grammar.ebnf) · [v3 示例](examples/v3) |
| 软件包、浏览器与工具链 | [本地软件包](docs/engineering/abi5-bundles.md) · [浏览器 SDK](docs/engineering/abi5-web.md) · [Fairy C `v4.43.0` 配置](tools/abi5/fc24/README.md) |
| 文档站点 | [docs-site](docs-site/src/content/docs/zh/index.md) |
| 开发与贡献 | [DEVELOPMENT.md](DEVELOPMENT.md) · [CONTRIBUTING.md](CONTRIBUTING.md) |

## 许可证

[Apache-2.0 WITH LLVM-exception](LICENSE) (`Copyright 2026 0disoft`) — 请参阅 [LICENSE-LLVM-EXCEPTION](LICENSE-LLVM-EXCEPTION)、[NOTICE](NOTICE) 与 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。`editors/vscode` 扩展包保留 `Apache-2.0`。
