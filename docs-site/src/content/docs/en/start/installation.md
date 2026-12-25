---
title: Installation and Setup
description: Build the Brownie C 3.70.0 (ABI 5) Linux AMD64 rule SDK with Fairy C v3.30.0, or set up the legacy browniec CLI on Windows.
---

Brownie C supports two build lines from the same repository: the current **3.70.0 (`ABI 5`)** rule SDK on Linux AMD64 (`./brownie`), and the legacy **`browniec` (`0.73`)** CLI (`fairy.toml`) for Windows and Linux.

> Use a checkout containing the 3.70.0 SDK sources. Check the package version in `tools/abi5/fairy.toml` before building. The latest public tag is [v3.50.0](https://github.com/0disoft/browniec/tree/v3.50.0); earlier tag [v0.42.0](https://github.com/0disoft/browniec/tree/v0.42.0) predates ABI 5.

## 1. Clone the Repository

Clone the [browniec GitHub repository](https://github.com/0disoft/browniec) and enter its root directory:

```sh
git clone https://github.com/0disoft/browniec.git
cd browniec
```

## 2. Build the 3.70.0 (`ABI 5`) SDK on Linux AMD64

### Prerequisites

1. **Fairy C `v4.38.0` (`fairyc-language/24`)** in configured ABI 5 development workspaces (see `tools/abi5/fc24/README.md`), or the separate historical root **`v3.30.0`** lock under `build/toolchain` (`toolchain.json`, `language 21`).
2. **Python 3.10+** (`python3`) to run the SDK builder and verifier.
3. **GCC, Cargo, and Python `jsonschema` / `referencing`** when running the full SDK verifier.

### Build and Verify

```sh
python3 -B tools/setup-toolchain.py --from-release
python3 -B tools/build-abi5.py
./brownie check examples/v3/checkout.brc
./brownie limits --json
```

The repository `./brownie` launcher delegates to `build/sdk5/bin/brownie` and uses `libbrownie.so.5`. To run the full verification suite against the built SDK:

```sh
/usr/bin/python3 -B tools/verify-abi5.py build/sdk5
```

### Optional: Isolated 4.1.0 (`ABI 6`) SDK

From a configured Fairy C `v4.38.0` ABI 5 development bundle, build and verify the separate `build/sdk6` / `./brownie4` SDK:

```sh
source build/abi5-dev/env.sh
python3 -B tools/abi6/build.py
/usr/bin/python3 -B tools/abi6/verify.py
./brownie4 --version
```

## 3. Legacy `browniec` CLI (`0.73` / `ABI 2`)

Prebuilt Windows AMD64 and Linux AMD64 ZIP archives with `SHA256SUMS.txt` are published on [GitHub Releases](https://github.com/0disoft/browniec/releases).

To build the legacy Windows `browniec.exe` from source, install the **MSVC x64 toolchain + Windows SDK**, **Python 3.10+**, and **Go + Git** (if bootstrapping `fairyc` from source instead of supplying `--compiler-file path/to/fairyc.exe`), then run:

```powershell
python3 tools/setup-toolchain.py
python3 -B tools/linux_native_lock.py
./build/toolchain/fairyc.exe build --release --locked
./build/browniec.exe --version --json
```

Version JSON reports `"fuel_default": 256` and `"fuel_limit": 16000000`, along with the CLI's active capability flags.
