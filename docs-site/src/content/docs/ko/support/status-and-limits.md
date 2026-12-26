---
title: 현재 지원 범위와 제한 사항
description: Brownie C 4.9.0(ABI 6) 및 3.70.0(ABI 5)의 검증된 한계와 플랫폼 범위를 정리합니다.
---

Brownie C는 가볍고 예측 가능한 임베디드 규칙 실행을 위해 엄격한 컴파일·런타임 경계를 둡니다. 이 페이지는 최신 Linux AMD64 **Brownie C 4.9.0 (`ABI 6`)**과 **Brownie C 3.70.0 (`ABI 5`)** SDK의 지원 한계를 정리합니다.

> **검증 기준**: `2026-12-22` · 커밋 [`b2e7fdd0`](https://github.com/0disoft/browniec/commit/b2e7fdd0) (`ABI 5`) · `2026-12-26` · 커밋 [`1ec96b5a`](https://github.com/0disoft/browniec/commit/1ec96b5a) (`ABI 6`)

> **주의**: `v7.7.0` 버전이 나오기 전까지는 중요한 프로젝트에 사용하는 것을 권장하지 않습니다. `v7.0.0`이 릴리스되면 이전의 모든 릴리스와 하위 의존성은 제거됩니다.

## Brownie C 4.9.0 (`ABI 6`, `Fuel 5`)

격리된 `build/sdk6` 개발용 SDK는 Fairy C `v4.43.0`(`fairyc-language/24`) 기반으로 `./brownie4`, `libbrownie.so.6`, `libbc6frame.so`, C 헤더, Rust 바인딩을 포함합니다. 단위당 단일 규칙을 실행하며 모든 경로의 증명을 요구하고, 호출자 소유 정렬 세션 메모리와 명시적 `span`·선택형 `field` 프레이밍 경계(wire `4`)를 지원합니다.

C 정책 API와 CLI는 최대 16개의 필수 스칼라 규칙을 지원합니다. 모든 검사가 끝난 뒤 결정이나 값 묶음을 공개하며 거절이 허용보다 우선합니다. (`bc_get_policy_v1`, `policy-check`, `policy-run`)

검증된 패킷 필드와 호스트 사실을 한 번의 승인으로 정책 그래프에 연결합니다. (`bc_get_frame_policy_v1`, `brownie.frame-policy/1`)

태그 테이블은 최대 256개 u8 규칙을 지원합니다. 인덱스 승인 시 지정한 태그를 제외한 모든 입력을 검증합니다. (`bc_get_tag_table_v1`, `brownie.tag-table/1`)

Linux C API와 CLI에서 검증된 `segments.brc` 규칙으로 분할된 16비트 레코드를 벡터 연산으로 합산할 수 있습니다. (`bc_get_segments_v1`, `--segment-size`)

패킷 접근 정책은 Linux C·Rust, 스칼라 참조 실행기, Chrome Worker에서 같은 결정 규약을 사용합니다. 대상별 승인이 필요합니다. (`bc_get_cross_v1`, `brownie.cross/1`)

`policy-review`는 승인된 동일한 테스트 자료로 두 승인을 재생하고 입력 원문을 제외한 첫 차이를 보고합니다.

와이어 5의 packet/1은 깊이 2, 자식 최대 3개, 자식별 데이터 최대 6바이트를 지원합니다. 버전 2의 순번은 부재와 값 0을 구분합니다.

와이어 6(stream)은 한 호출에서 완성된 본문을 읽기 전용으로 빌리고, 분할 입력은 한도가 정해진 세션 공간에 보관합니다.

## Brownie C 3.70.0 (`ABI 5`, `brownie.fuel/4`)

Linux AMD64 규칙 SDK는 Fairy C `v4.43.0`(`fairyc-language/24`) 기반으로 `./brownie`, `libbrownie.so.5`, C·Rust 바인딩, JSON 스키마 파일 7개, `brownie.fuel/4` 비용 모델을 포함합니다. 현재 제한값은 `./brownie limits --json`으로 조회할 수 있습니다.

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

## 플랫폼 및 제외 기능

- **Linux AMD64**: `ABI 6` (`4.9.0`, `libbrownie.so.6`, `libbc6frame.so`)과 `ABI 5` (`3.70.0`, `libbrownie.so.5`)의 주 검증 대상 환경입니다.
- **영구 제외 기능**: JIT, 가비지 컬렉션, 부동소수점(`f32`/`f64`), 원시 포인터(`ptr`), 임의 C FFI, 재귀, import, 게스트 스레드는 설계상 포함하지 않습니다.
