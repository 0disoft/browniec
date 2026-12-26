---
title: 설치와 환경 준비
description: Fairy C v4.38.0으로 Linux AMD64용 Brownie C 3.70.0(ABI 5) 및 4.8.0(ABI 6) SDK를 빌드·검증합니다.
---

**Fairy C `v4.38.0`(`fairyc-language/24`)**을 사용해 저장소 루트에서 Linux AMD64 SDK를 빌드합니다.

## 1. 저장소 내려받기

```sh
git clone https://github.com/0disoft/browniec.git
cd browniec
```

## 2. 필요한 도구

1. ABI 5 개발 워크스페이스에 구성된 **Fairy C `v4.38.0`(`fairyc-language/24`)** (`tools/abi5/fc24/README.md` 참고)
2. **Python 3.10+** (`python3`): SDK 빌드 및 검증 스크립트 실행용
3. **GCC, glibc, OpenSSL `libcrypto.so.3`, Cargo, `tsc`, Python `jsonschema` / `referencing`**: 전체 검증 스크립트 실행 시 필요

## 3. 규칙 SDK 빌드 (`3.70.0`, `ABI 5`)

```sh
python3 -B tools/build-abi5.py
/usr/bin/python3 -B tools/verify-abi5.py build/sdk5
./brownie check examples/v3/checkout.brc
./brownie limits --json
```

`./brownie`는 `build/sdk5/bin/brownie`와 `libbrownie.so.5`를 호출합니다.

## 4. 격리된 증명 SDK 빌드 (`4.8.0`, `ABI 6`)

```sh
source build/abi5-dev/env.sh
python3 -B tools/abi6/build.py
/usr/bin/python3 -B tools/abi6/verify.py
./brownie4 --version
```

`./brownie4`는 `build/sdk6`의 `libbrownie.so.6`과 `libbc6frame.so`로 동작합니다.
