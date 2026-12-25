---
title: 현재 지원 범위와 제한 사항
description: Brownie C 3.70.0(ABI 5) 규칙 SDK 한계, 레거시 browniec CLI 상한, 플랫폼 현황과 제외 기능을 정리합니다.
---

Brownie C는 가볍고 예측 가능한 임베디드 규칙 실행을 위해 엄격한 컴파일·런타임 경계를 둡니다. 이 페이지는 최신 **Brownie C 3.70.0 (`ABI 5`)** 규칙 SDK와 분리된 레거시 `browniec` (`0.73`) CLI의 지원 한계를 함께 정리합니다.

> **검증 기준**: `2026-12-22` · 커밋 [`b2e7fdd0`](https://github.com/0disoft/browniec/commit/b2e7fdd0)

> **주의**: `v7.7.0` 버전이 나오기 전까지는 중요한 프로젝트에 사용하는 것을 권장하지 않습니다. `v7.0.0`이 릴리스되면 이전의 모든 릴리스와 하위 의존성은 제거됩니다.

## 최신 라인: Brownie C 3.70.0 (`ABI 5`)

Linux AMD64 규칙 SDK는 `./brownie`, `libbrownie.so.5`, C·Rust 바인딩, JSON 스키마 파일 7개, `brownie.fuel/4` 비용 모델을 포함합니다. 구성된 ABI 5 개발 워크스페이스는 Linux Fairy C `v4.38.0`(`fairyc-language/24`)을 사용하며, 별도의 레거시 루트 `toolchain.json` 잠금은 Fairy C `v3.30.0`(`language 21`)을 유지합니다. 현재 제한값은 `./brownie limits --json`으로 조회할 수 있습니다.

| 항목 | ABI 5 상한 |
| --- | --- |
| 소스 크기 | `65,536` UTF-8 바이트 |
| 함수 | `128`개 |
| 규칙 파라미터 | `8`개 |
| 로컬 바인딩 | `512`개 |
| 배열 요소 | `1,024`개 |
| VM 명령어 | `4,096`개 |
| 패킹 레이아웃 / 필드 | 레이아웃 `64`개, 필드 `512`개 |
| 입력 바이트 | `1,048,576`바이트 |
| 일괄 실행 행 | 호출당 `4,096`행 |
| Fuel 예산 | `16,000,000` |
| 실행 시간 제한(deadline) | `60,000` ms |

## 레거시 CLI 용량 한계 (`browniec` 0.73 / `ABI 2`)

루트 `fairy.toml` 매니페스트, 기존 예제(`examples/*.brc`), `browniec` CLI는 별도의 `brownie.safe/0.3` / `0.73` 라인을 유지합니다.

| 항목 | 레거시 상한 |
| --- | --- |
| 소스 입력 | `.brc` 파일 `1`개 기준 최대 `4,096`바이트(`1,024` 토큰); 프로젝트는 같은 `4,096`바이트 예산 내에서 기본 `16`개(`--project-32` 지정 시 `32`개) |
| 진입 함수 | `fn i32 main()` (`run`), `fn i32 evaluate(i32)` (`eval-i32`), 또는 `--input` / `--stdin` 바이트 규칙 |
| 함수·명령어 | 함수 `16`개, 전역 레지스터 `128`개, VM 명령 `256`개 |
| 호출 스택 | 최대 `32`프레임 |
| 배열·레코드 | 사이트 `16`개, 배열당 최대 `4,096`개 요소, `64 KiB` 통합 아레나 |
| Fuel 예산 | 기본 `256`, 최대 `16,000,000` |

## 플랫폼 및 제외 기능

- **Linux AMD64**: `3.70.0` (`ABI 5`) 규칙 SDK(`libbrownie.so.5`, C·Rust 바인딩; 개발 워크스페이스 `v4.38.0`, 레거시 루트 잠금 `v3.30.0`)와 별도의 격리된 `4.1.0` (`ABI 6`, `Fuel 5`, 커밋 [`b399e5ac`](https://github.com/0disoft/browniec/commit/b399e5ac)) 개발용 SDK(`./brownie4`, `libbrownie.so.6`, `libbc6frame.so`)의 주 대상 환경입니다. 레거시 `browniec`도 seccomp 워커 격리(`--isolated`)로 단일 소스 바이트 규칙을 실행할 수 있습니다.
- **Windows 11 x64 (`MSVC`)**: 레거시 `browniec` CLI(AppContainer/Job `--isolated` 워커 포함)와 C ABI 리비전 2 SDK 패키지를 지원합니다.
- **이전 Linux SDK**: 롤백과 기존 배포본 유지를 위해 `ABI 4` (`2.5.0`)와 `ABI 3` (`1.59.0`) 문서가 유지됩니다.
- **영구 제외 기능**: JIT, 가비지 컬렉션, 부동소수점(`f32`/`f64`), 원시 포인터(`ptr`), 임의 C FFI, 게스트 스레드는 설계상 포함하지 않습니다.
- 실험용 브라우저 Worker는 타입이 지정된 일괄 입력과 64비트 정숫값을 지원합니다. Worker 범위 정책은 `i32`, `i64`, `u64`에 적용됩니다. 브라우저 실행은 네이티브 재생과 별도로 검증해야 합니다.
