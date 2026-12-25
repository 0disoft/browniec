---
title: 安装与环境准备
description: 使用 Fairy C v3.30.0 构建 Brownie C 3.70.0(ABI 5) Linux AMD64 规则 SDK，或在 Windows 上准备遗留 browniec CLI。
---

同一 `browniec` 仓库支持两条构建线：当前的 Linux AMD64 **3.70.0（`ABI 5`）**规则 SDK（`./brownie`），以及面向 Windows 与 Linux 的遗留 **`browniec`（`0.73`）**CLI（`fairy.toml`）。

> 请使用包含 3.70.0 SDK 源码的版本。构建前先检查 `tools/abi5/fairy.toml` 中的软件包版本。最新公开标签为 [v3.50.0](https://github.com/0disoft/browniec/tree/v3.50.0)；较早的 [v0.42.0](https://github.com/0disoft/browniec/tree/v0.42.0) 早于 ABI 5。

## 1. 克隆仓库

克隆 [browniec GitHub 仓库](https://github.com/0disoft/browniec)并进入根目录：

```sh
git clone https://github.com/0disoft/browniec.git
cd browniec
```

## 2. 在 Linux AMD64 上构建 3.70.0（`ABI 5`）SDK

### 前置条件

1. 已配置的 ABI 5 开发工作区中的 **Fairy C `v4.38.0`（`fairyc-language/24`）**（见 `tools/abi5/fc24/README.md`），或独立的历史根 **`v3.30.0`** 锁定版本（`toolchain.json`、`build/toolchain`、`language 21`）。
2. **Python 3.10+**（`python3`）：用于运行 SDK 构建与验证脚本。
3. **GCC、Cargo 以及 Python `jsonschema` / `referencing`**：运行完整 SDK 验证套件时需要。

### 构建与验证

```sh
python3 -B tools/setup-toolchain.py --from-release
python3 -B tools/build-abi5.py
./brownie check examples/v3/checkout.brc
./brownie limits --json
```

仓库根目录的 `./brownie` 启动器会调用 `build/sdk5/bin/brownie` 与 `libbrownie.so.5`。如需对构建出的 SDK 运行完整验证：

```sh
/usr/bin/python3 -B tools/verify-abi5.py build/sdk5
```

### 可选：隔离的 4.1.0（`ABI 6`）SDK

在已配置的 Fairy C `v4.38.0` ABI 5 开发套件基础上构建并验证独立的 `build/sdk6` / `./brownie4` SDK：

```sh
source build/abi5-dev/env.sh
python3 -B tools/abi6/build.py
/usr/bin/python3 -B tools/abi6/verify.py
./brownie4 --version
```

## 3. 遗留 `browniec` CLI（`0.73` / `ABI 2`）

预编译的 Windows AMD64 与 Linux AMD64 ZIP 压缩包及 `SHA256SUMS.txt` 发布在 [GitHub Releases](https://github.com/0disoft/browniec/releases)。

如需在 Windows 上从源码构建遗留 `browniec.exe`，请先准备 **MSVC x64 工具链 + Windows SDK**、**Python 3.10+**，以及在不使用 `--compiler-file` 直接指定编译器时所需的 **Go 和 Git**，然后执行：

```powershell
python3 tools/setup-toolchain.py
python3 -B tools/linux_native_lock.py
./build/toolchain/fairyc.exe build --release --locked
./build/browniec.exe --version --json
```

版本 JSON 会输出 `"fuel_default": 256`、`"fuel_limit": 16000000` 以及该 CLI 的能力标志。
