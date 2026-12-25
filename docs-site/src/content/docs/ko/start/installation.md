---
title: 설치와 환경 준비
description: Fairy C v3.30.0으로 Brownie C 3.70.0(ABI 5) Linux AMD64 규칙 SDK를 빌드하거나 Windows에서 레거시 browniec CLI를 준비합니다.
---

Brownie C 저장소에서는 두 가지 라인을 빌드할 수 있습니다. 최신 **3.70.0 (`ABI 5`)** Linux AMD64 규칙 SDK(`./brownie`)와, Windows·Linux용 레거시 **`browniec` (`0.73`)** CLI(`fairy.toml`)입니다.

> 3.70.0 SDK 소스가 포함된 체크아웃에서 빌드하세요. 먼저 `tools/abi5/fairy.toml`의 패키지 버전을 확인하세요. 최신 공개 태그는 [v3.50.0](https://github.com/0disoft/browniec/tree/v3.50.0)이며, 이전 태그 [v0.42.0](https://github.com/0disoft/browniec/tree/v0.42.0)는 ABI 5 도입 이전 버전입니다.

## 1. 저장소 내려받기

[browniec GitHub 저장소](https://github.com/0disoft/browniec)를 복제한 뒤 루트 폴더로 이동합니다.

```sh
git clone https://github.com/0disoft/browniec.git
cd browniec
```

## 2. Linux AMD64에서 3.70.0 (`ABI 5`) SDK 빌드하기

### 필요한 도구

1. 구성된 ABI 5 개발 워크스페이스의 **Fairy C `v4.38.0` (`fairyc-language/24`)** (`tools/abi5/fc24/README.md` 참고), 또는 별도의 레거시 루트 **`v3.30.0`** 잠금 (`toolchain.json`, `build/toolchain`, `language 21`)
2. **Python 3.10+** (`python3`): SDK 빌드 및 검증 스크립트 실행용
3. **GCC, Cargo, Python `jsonschema` / `referencing`**: 전체 SDK 검증 스크립트 실행 시 필요

### 빌드와 확인

```sh
python3 -B tools/setup-toolchain.py --from-release
python3 -B tools/build-abi5.py
./brownie check examples/v3/checkout.brc
./brownie limits --json
```

저장소 루트의 `./brownie` 런처는 `build/sdk5/bin/brownie`와 `libbrownie.so.5`를 호출합니다. 빌드한 SDK 전체를 검증하려면 아래 명령을 실행합니다.

```sh
/usr/bin/python3 -B tools/verify-abi5.py build/sdk5
```

### 선택 사항: 격리된 4.1.0 (`ABI 6`) SDK

구성된 Fairy C `v4.38.0` ABI 5 개발 번들에서 별도의 `build/sdk6` / `./brownie4` SDK를 빌드·검증합니다.

```sh
source build/abi5-dev/env.sh
python3 -B tools/abi6/build.py
/usr/bin/python3 -B tools/abi6/verify.py
./brownie4 --version
```

## 3. 레거시 `browniec` CLI (`0.73` / `ABI 2`)

미리 빌드된 Windows AMD64 및 Linux AMD64 ZIP 파일과 `SHA256SUMS.txt`는 [GitHub 릴리스](https://github.com/0disoft/browniec/releases)에서 내려받을 수 있습니다.

Windows에서 레거시 `browniec.exe`를 소스에서 빌드하려면 **MSVC x64 툴체인 + Windows SDK**, **Python 3.10+**, 그리고 `--compiler-file`을 직접 넘기지 않는 경우 **Go와 Git**을 준비한 뒤 아래 명령을 실행합니다.

```powershell
python3 tools/setup-toolchain.py
python3 -B tools/linux_native_lock.py
./build/toolchain/fairyc.exe build --release --locked
./build/browniec.exe --version --json
```

버전 JSON 출력에서 `"fuel_default": 256`, `"fuel_limit": 16000000`과 현재 CLI의 기능 플래그를 확인할 수 있습니다.
