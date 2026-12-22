---
title: brownie CLI 工作流
description: Brownie C 3.69.0(ABI 5) 子命令参考以及项目创建、准备、分析、运行与部署对比流程。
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
| `pipeline PROJECT --input ... [--require-proof]` | 运行多阶段类型化规则流水线 |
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

- 缺少 `policy.json` 时，`diff` 会仅用于检查目的读取 `policy.draft.json`。输入输出接口一致并不代表线格式布局一致，请单独核对布局差异。
- `compare` 要求两个目录都存在已签发的 `policy.json`，各执行一次并输出 `same_result` 与 `new - old` 的 Fuel 差值。范围策略（range policy）始终需要证明。

关于宿主侧快照切换与计数器，请参阅[路由、流水线与遥测](../routes-and-telemetry/)。
