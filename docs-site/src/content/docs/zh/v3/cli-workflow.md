---
title: brownie CLI 工作流
description: Brownie C 3.70.0(ABI 5) 子命令参考以及项目创建、准备、分析、运行与部署对比流程。
---

根目录的 `./brownie` 启动器会运行通过 `python3 -B tools/build-abi5.py` 构建的 `build/sdk5/bin/brownie`（ABI 5 可信 CLI 宿主）。

## 核心子命令

| 命令 | 用途 |
| --- | --- |
| `init PROJECT [--template {shipping,checkout,ledger}]` | 创建 v3 规则项目模板 |
| `prepare PROJECT [--require-proof] [--output DIR] [--fuel N] [--generation N] [--deadline-ms N] [--input-bytes N] [--ranges FILE]` | 编译并准备含限制、上界与草稿/签发策略的部署目录 |
| `check PROJECT [--json]` | 不执行代码，仅编译与静态验证规则 |
| `fmt PROJECT` / `fix PROJECT` | 格式化源码或向标准输出应用安全修复 |
| `explain CODE` | 解释诊断码 |
| `inspect PROJECT [--layouts]` | 查看编译元数据或紧凑布局偏移与线格式 |
| `analyze PROJECT [--explain] [--input-bytes N] [--ranges FILE]` | 计算静态 Fuel 上界并解释成本路径 |
| `run PROJECT --deployment ... --policy ... --run ... --input ...` | 使用 JSON 标量或原始字节输入运行已批准规则 |
| `pipeline PROJECT --input ... [--stream [--batch-size N]] [--require-proof]` | 运行多阶段类型化规则流水线 |
| `stream PROJECT --deployment ... --policy ... --run ... --input ... [--batch-size N]` | 在有界缓冲下运行分帧行流 |
| `diff OLD NEW` | 比较两个准备目录的接口、布局、上界、授权、审核状态与世代 |
| `compare OLD NEW --input FILE [--require-proof]` | 在同一输入上执行两个已批准部署，报告结果一致性与 Fuel 差值 |
| `preflight PREPARED --target typed-worker --json` | 检查 Worker 兼容性，不授予执行权限 |
| `analyze PROJECT --compare-limits BEFORE AFTER` | 比较输入限制、Fuel 上界与预算 |
| `compare OLD NEW --corpus FILE --format jsonl --strict-contract` | 比较一组输入的执行结果与 Fuel 消耗，并报告严格的路由兼容性 |
| `tick-record TICK ACTIVE --inputs FILE` | 使用指定输入保存回放用例 |
| `tick-replay CASE ACTIVE CANDIDATE --inputs FILE --trace` | 定位首次差异，包括中间结果 |
| `tick-replay --suite SUITE ACTIVE CANDIDATE` | 检查必选用例与允许的变更，不切换会话 |
| `migrate PROJECT` | 迁移旧版项目清单 |
| `limits [--json]` | 显示当前 ABI 5 上限与类型 ID |

## 常见部署评审流程

1. **创建并检查**：`brownie init my-rule --template checkout`，随后执行 `brownie check my-rule --json`。
2. **分析 Fuel 上界**：`brownie analyze my-rule --explain`，确认 `status: "bounded"` 并检查最大开销节点。
3. **准备部署目录**：`brownie prepare my-rule --output my-rule.prepared`，审核 `policy.draft.json` 后在可信宿主流程中签发为 `policy.json`。
4. **上线前比较变更**：

```sh
./brownie diff old.prepared new.prepared
./brownie compare old.prepared new.prepared --input records.bin
```

可用 `--corpus orders.jsonl --format jsonl` 或 `--corpus packets.bin --format framed` 替代 `--input FILE`。分帧数据包前缀为 4 字节小端长度。退出码为 0 后请检查 `corpus.same_result`。退出码 3 表示因空输入、记录无效或宿主拒绝导致报告不完整。向 `diff` 或 `compare` 传入 `--strict-contract` 可获取单独的兼容性报告。

- 缺少 `policy.json` 时，`diff` 会仅用于检查目的读取 `policy.draft.json`。输入输出接口一致并不代表线格式布局一致，请单独核对布局差异。
- `compare` 要求两个目录都存在已签发的 `policy.json`，在 `--input` 模式下各执行一次并输出 `same_result` 与 `new - old` 的 Fuel 差值。范围策略（range policy）始终需要证明。

关于宿主侧快照切换与计数器，请参阅[路由、流水线与遥测](../routes-and-telemetry/)。

## 流水线流

多帧输入可使用 `./brownie pipeline chain.json --stream --input rows.bin --batch-size 64`。每个 4 字节小端长度前缀后跟随第一阶段的原始字节负载或标量槽位。所有阶段中最短的超时限制覆盖整个文件。每个已完成帧输出一行 JSON，包含索引、各阶段事件与从 0 开始的 `failed_stage`（成功时为 `null`）。
