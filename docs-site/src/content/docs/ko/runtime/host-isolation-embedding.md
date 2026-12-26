---
title: 호스트 연동·임베딩
description: Brownie C 4.9.0(ABI 6)과 3.70.0(ABI 5)의 C·Rust 네이티브 임베딩을 정리합니다.
---

## 격리된 개발용 SDK: Brownie C 4.9.0 (`ABI 6`)

`build/sdk6`는 `libbrownie.so.6`과 `libbc6frame.so`에서 `bc_get_api_v6`을 내보내며 `./brownie4` CLI(`migrate`, `run`, `--version`)를 제공합니다. Fairy C `v4.43.0`(`fairyc-language/24`) 스칼라 엔진 사본을 링크하고 모든 경로의 `Fuel 5` 증명을 요구하며, 호출자 소유 정렬 세션 메모리로 단일 규칙을 실행하고 명시적 `span`·선택형 `field` 프레이밍 경계(wire `4`)를 지원합니다. 자세한 계약은 저장소의 `docs/embedding/abi6.md`를 참고하세요.

C 정책 API와 CLI는 최대 16개의 필수 스칼라 규칙을 지원합니다. 모든 검사가 끝난 뒤 결정이나 값 묶음을 공개하며 거절이 허용보다 우선합니다. (`bc_get_policy_v1`, `policy-check`, `policy-run`)

검증된 패킷 필드와 호스트 사실을 한 번의 승인으로 정책 그래프에 연결합니다. (`bc_get_frame_policy_v1`, `brownie.frame-policy/1`)

태그 테이블은 최대 256개 u8 규칙을 지원합니다. 인덱스 승인 시 지정한 태그를 제외한 모든 입력을 검증합니다. (`bc_get_tag_table_v1`, `brownie.tag-table/1`)

Linux C API와 CLI에서 검증된 `segments.brc` 규칙으로 분할된 16비트 레코드를 벡터 연산으로 합산할 수 있습니다. (`bc_get_segments_v1`, `--segment-size`)

패킷 접근 정책은 Linux C·Rust, 스칼라 참조 실행기, Chrome Worker에서 같은 결정 규약을 사용합니다. 대상별 승인이 필요합니다. (`bc_get_cross_v1`, `brownie.cross/1`)

`policy-review`는 승인된 동일한 테스트 자료로 두 승인을 재생하고 입력 원문을 제외한 첫 차이를 보고합니다.

## 규칙 작성 및 다중 규칙 SDK: Brownie C 3.70.0 (`ABI 5`)

SDK를 교체할 때는 오프라인 재생 보고서와 두 번들의 매니페스트를 검토하세요. 새 프로세스에서 규칙을 승인하고 대표 틱을 실행한 뒤에 새 요청을 넘깁니다. 롤백할 때도 새 세션이 필요합니다. 저장소의 `docs/engineering/abi5-bundles.md`에 절차가 있습니다.

Linux AMD64 규칙 SDK는 Fairy C 컴파일러, 구조 검증기, 제한된 VM을 `libbrownie.so.5` 안에 담아 C와 Rust(`brownie_embed`) 바인딩으로 제공합니다. 규칙 컴파일은 시스템 컴파일러를 호출하지 않고 메모리 안에서 수행됩니다.

- **준비된 플랜과 일괄 실행.** 승인된 규칙 플랜을 한 번 컴파일해 두고 호출자가 소유한 VM 작업 공간과 일괄 버퍼를 재사용해 호출당 최대 `4,096`행을 평가합니다.
- **네이티브 파이프라인과 재개 가능한 스트림.** 승인된 규칙 `2`~`8`개를 타입이 맞는 파이프라인으로 연결하고, 버퍼 크기를 제한한 프레이밍 스트림과 전체 시간 제한(deadline)을 지원합니다.
- **스냅샷 라우트와 롤백 (`BC5_EXT_ROUTE`).** `bc5_route_v1`(또는 Rust `Route`)으로 활성 스냅샷 하나와 후보 스냅샷을 관리하며, 예상 세대(generation) 검증 후 발행합니다. 롤백할 때는 이전 단계에 대한 새 승인을 다시 제공해야 하며, 이미 획득한 진행 중 스냅샷은 해제 전까지 기존 세대를 유지하고 폐기(revocation)는 계속 적용됩니다.
- **선택형 실행 카운터 (`BC5_EXT_TELEMETRY`).** `bc5_telemetry_v1`을 플랜이나 파이프라인 단계별로 활성화해 입출력 값은 기록하지 않고 결과 분류와 완료된 VM Fuel 합계를 집계합니다. 비활성 상태에서는 카운터 잠금을 사용하지 않습니다.
- **후보 규칙 샘플 비교 (`BC5_EXT_SHADOW`).** 단일 워커 세션 안에서 활성 응답을 먼저 전달한 뒤 후보 세대를 동기 비교합니다.
