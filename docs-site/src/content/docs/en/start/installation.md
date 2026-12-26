---
title: Installation and Setup
description: Build and verify the Brownie C 3.70.0 (ABI 5) and 4.9.0 (ABI 6) Linux AMD64 SDKs with Fairy C v4.38.0.
---

Build the Linux AMD64 SDKs from the repository root using **Fairy C `v4.38.0` (`fairyc-language/24`)**.

## 1. Clone the Repository

```sh
git clone https://github.com/0disoft/browniec.git
cd browniec
```

## 2. Prerequisites

1. **Fairy C `v4.38.0` (`fairyc-language/24`)** configured in the ABI 5 development workspace (see `tools/abi5/fc24/README.md`).
2. **Python 3.10+** (`python3`) to run SDK build and verification scripts.
3. **GCC, glibc, OpenSSL `libcrypto.so.3`, Cargo, `tsc`, and Python `jsonschema` / `referencing`** when running the full verifiers.

## 3. Build the Rule SDK (`3.70.0`, `ABI 5`)

```sh
python3 -B tools/build-abi5.py
/usr/bin/python3 -B tools/verify-abi5.py build/sdk5
./brownie check examples/v3/checkout.brc
./brownie limits --json
```

`./brownie` invokes `build/sdk5/bin/brownie` and `libbrownie.so.5`.

## 4. Build the Isolated Proof SDK (`4.9.0`, `ABI 6`)

```sh
source build/abi5-dev/env.sh
python3 -B tools/abi6/build.py
/usr/bin/python3 -B tools/abi6/verify.py
./brownie4 --version
```

`./brownie4` runs from `build/sdk6` using `libbrownie.so.6` and `libbc6frame.so`.
