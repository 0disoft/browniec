---
title: 安装与环境准备
description: 使用 Fairy C v4.38.0 构建并验证 Linux AMD64 上的 Brownie C 3.70.0(ABI 5) 与 4.1.0(ABI 6) SDK。
---

在仓库根目录使用 **Fairy C `v4.38.0`（`fairyc-language/24`）** 构建 Linux AMD64 SDK。

## 1. 克隆仓库

```sh
git clone https://github.com/0disoft/browniec.git
cd browniec
```

## 2. 前置条件

1. 已在 ABI 5 开发工作区配置好的 **Fairy C `v4.38.0`（`fairyc-language/24`）**（见 `tools/abi5/fc24/README.md`）。
2. **Python 3.10+**（`python3`）：用于运行 SDK 构建与验证脚本。
3. **GCC、glibc、OpenSSL `libcrypto.so.3`、Cargo、`tsc` 以及 Python `jsonschema` / `referencing`**：运行完整验证套件时需要。

## 3. 构建规则 SDK（`3.70.0`，`ABI 5`）

```sh
python3 -B tools/build-abi5.py
/usr/bin/python3 -B tools/verify-abi5.py build/sdk5
./brownie check examples/v3/checkout.brc
./brownie limits --json
```

`./brownie` 调用 `build/sdk5/bin/brownie` 与 `libbrownie.so.5`。

## 4. 构建隔离证明 SDK（`4.1.0`，`ABI 6`）

```sh
source build/abi5-dev/env.sh
python3 -B tools/abi6/build.py
/usr/bin/python3 -B tools/abi6/verify.py
./brownie4 --version
```

`./brownie4` 使用 `build/sdk6` 中的 `libbrownie.so.6` 与 `libbc6frame.so`。
