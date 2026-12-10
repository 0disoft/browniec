# Brownie C

[English](README.md) | [한국어](README.ko.md) | [Español](README.es.md) | **中文** | [Français](README.fr.md) | [हिन्दी](README.hi.md)

Brownie C（`.brc`）是一门使用 Fairy C 实现的嵌入式规则与字节转换语言及有界字节码虚拟机（VM）。程序在执行前经过静态检查，并在显式的 `--fuel` 操作预算内运行，不包含垃圾回收、浮点运算以及默认的文件或网络访问。

[文档](docs-site/src/content/docs/zh/index.md) ·
[CLI 契约](docs/cli/command-contract.md) ·
[v0.39.0 发布说明](docs/ops/releases/v0.39.0.md) ·
[发布版本](https://github.com/0disoft/browniec/releases)

## 概览

- **执行前静态检查**：类型不匹配、`switch` 分支遗漏以及冲突的 `ref` / `ref mut` 切片借用都会在 VM 启动前被拒绝。
- **确定性 `--fuel` 计量**：每条 VM 操作都会消耗 Fuel（默认 `256`，上限 `16,000,000`），可干净地终止死循环；整数溢出、除零与越界访问也会触发可控陷阱。
- **受控 VM 边界**：字节码仅从源码在内存中生成，不存在 JIT、外部字节码加载、GC、浮点类型、裸指针（`ptr`）或默认操作系统 I/O。
- **隔离执行与宿主策略**：支持 `--isolated` 隔离执行（Windows AppContainer/Job 工作进程或 Linux 子进程工作进程）以及基于策略和目录的显式宿主权限授予。
- **可嵌入的 C SDK（第 2 版）**：为可信原生宿主应用提供独立的 [Windows](docs/embedding/windows-c-sdk.md) 与 [Linux](docs/embedding/linux-c-sdk.md) C SDK 包。

规则示例（`examples/shipping-fee.brc`）：

```c
module main;

fn i32 evaluate(i32 order_total) {
    if (order_total < 30000) {
        return 3000;
    }
    return 0;
}
```

## 快速开始

将对应平台的 Windows AMD64 或 Linux AMD64 CLI ZIP 和同一版本的
`SHA256SUMS.txt` 下载到同一个目录。快速开始指南说明如何校验、解压并运行
`check`、`run` 和 `eval-i32`。
[最新版本](https://github.com/0disoft/browniec/releases/latest) · [分平台操作步骤](README.md#quickstart)

在 C 应用中嵌入 Brownie C 时，请下载相应平台的 C SDK。
[Windows C SDK](docs/embedding/windows-c-sdk.md) · [Linux C SDK](docs/embedding/linux-c-sdk.md)

从源码构建请参阅[开发指南](DEVELOPMENT.md)。

### 规则求值与示例运行

以下附加示例使用源码工作目录和在该目录构建的 CLI。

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

## CLI 命令

| 命令 | 用途 |
| --- | --- |
| `browniec check SOURCE` / `--project FILE` | 编译并检查语法、类型与借用，不运行客户代码 |
| `browniec run SOURCE` / `--project FILE` | 验证并运行程序（支持 `--input FILE\|--stdin`、`--fuel N`、`--isolated`） |
| `browniec eval-i32 SOURCE N` | 计算纯 `i32` `evaluate` 规则（Windows 支持 `--isolated`） |
| `browniec test-i32` / `test-project` | 单次编译运行 CSV / 用例预期结果批量测试 |
| `browniec inspect` | 查看 `--ir`、`--limits`、`--capabilities` 或 `--project-profiles` |
| `browniec catalog-hash` / `catalog-diff` | 计算目录 SHA-256 摘要并审计宿主写入权限 |

传入 `--json`（`browniec.result/v1`）或 `--json-v2`（`browniec.result/v2`）可输出机器可读结果。单文件 CLI 输入上限为 `4,096` UTF-8 字节；普通项目在相同的 `4,096` 字节源码预算下默认支持 `16` 个源文件（使用 `--project-32` 支持 `32` 个）。详见 [CLI 契约](docs/cli/command-contract.md)与[配置说明](docs/cli/configuration.md)。

## 语言配置与交付边界

`brownie.safe/0.3` 配置面向应用数据校验、字节编解码与规则求值：

- **包含**：`bool`、`u8`、`i32`、`i64`、`u32`、`usize`；标量数组（`1..4096` 个元素）；受限无环普通 `struct`；`ref` / `ref mut` 借用与文本/字节视图；`Option` / `Result` 与 `?`；受检算术。
- **排除**：用户自定义 `resource`、泛型、任意枚举、裸指针、FFI、JIT、动态字符串、映射表、闭包、线程及客户侧 GC。

| 层次 | 设计定位 | 当前状态 |
| --- | --- | --- |
| `core` | 源码编译器与有界 VM CLI | 实验子集已启用（`i32`/`i64`/`u8`/`u32`/`usize`/`bool`、数组、普通结构体、切片、`?`、`--project`、`eval-i32`） |
| `restricted` | 隔离工作进程 + 代理 | Windows AppContainer/Job 工作进程（支持标量规则、单文件与配置项目）；Linux 工作进程路由（支持字节输入与配置项目） |
| `embed` | 基于 C ABI 的原生宿主嵌入 | 面向 Windows 和 Linux 可信原生宿主的独立第 2 版 C SDK 包（[Windows 指南](docs/embedding/windows-c-sdk.md)、[Linux 指南](docs/embedding/linux-c-sdk.md)） |

常规 CLI 命令仅适用于**可信本地源码**；不可信源码必须通过系统隔离工作进程（`--isolated`）运行。通过 VM 检查并不代表规则业务逻辑正确，也不保证外部宿主适配器的安全性。

## 文档

| 主题 | 文档 |
| --- | --- |
| 用户指南与语言导览 | [docs-site](docs-site/src/content/docs/zh/index.md) · [v0.39.0 发布说明](docs/ops/releases/v0.39.0.md) |
| 架构与信任边界 | [ARCHITECTURE.md](ARCHITECTURE.md) · [产品规格](docs/product/02-spec.md) · [设计基线](docs/design-baseline.md) |
| CLI 与嵌入契约 | [命令契约](docs/cli/command-contract.md) · [输出与退出码](docs/cli/output-and-exit-codes.md) · [Linux CLI 说明](docs/engineering/linux-native-cli.md) |
| 工程索引与进展 | [docs/README.md](docs/README.md) · [路线图](docs/product/01-roadmap.md) · [待完成工作](docs/product/04-remaining-work.md) |
| 开发与验证 | [DEVELOPMENT.md](DEVELOPMENT.md) · [VALIDATION.md](VALIDATION.md) · [M0 探针](probes/m0/README.md) · [CONTRIBUTING.md](CONTRIBUTING.md) |

## 许可证

[Apache-2.0](LICENSE) — 第三方声明请参阅 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
