# Brownie C

[English](README.md) | **한국어** | [Español](README.es.md) | [中文](README.zh.md) | [Français](README.fr.md) | [हिन्दी](README.hi.md)

Brownie C(`.brc`)는 할인액 계산이나 바이너리 레코드 검사 같은 규칙을 애플리케이션에 내장하는 언어입니다. Fairy C로 구현한 바이트코드 VM이 실행 전에 프로그램을 정적으로 검사하며, 가비지 컬렉션·부동소수점 연산·임의 외부 입출력 없이 명시적 Fuel 예산 안에서 실행합니다.

[4.9.0 SDK (ABI 6)](docs/embedding/abi6.md) ·
[3.70.0 규칙 SDK (ABI 5)](docs/embedding/abi5.md) ·
[언어 요약 명세](tools/abi5/spec/language.md) ·
[문법](tools/abi5/grammar.ebnf) ·
[문서 사이트](docs-site/src/content/docs/ko/index.md) ·
[릴리스](https://github.com/0disoft/browniec/releases)

> [!WARNING]
> `v7.7.0` 버전이 나오기 전까지는 중요한 프로젝트에 사용하는 것을 권장하지 않습니다.
> `v7.0.0`이 릴리스되면 이전의 모든 릴리스와 하위 의존성은 제거됩니다.

## 지향점

호스트가 규칙을 안전하게 내장하고 실행 비용을 예측할 수 있도록 설계합니다. 호스트가 입력 조건을 승인하고 Fuel 예산을 정합니다. 규칙은 가비지 컬렉션, 부동소수점 연산, 외부 입출력 없이 실행됩니다.

런타임을 작게 유지하고 대상별로 필요한 빌드 산출물만 배포하는 것이 목표입니다. 검증 결과는 명시된 대상과 작업에 한정됩니다. 실제 크기와 지연 시간은 사용 환경에서 측정하세요.

## Brownie C 4.9.0 (`ABI 6`, `Fuel 5`)

Linux AMD64의 격리된 개발용 SDK(`build/sdk6`, `libbrownie.so.6`, `libbc6frame.so`)는 C·Rust 인터페이스와 `./brownie4` CLI(`migrate`, `run`, `--version`)로 `bc_get_api_v6`을 내보냅니다. Fairy C `v4.43.0`(`fairyc-language/24`) 사본을 링크하며 모든 경로의 증명을 요구하고, 호출자 소유 정렬 세션 메모리에서 단일 규칙을 실행하며 명시적 `span`·선택형 `field` 프레이밍 경계(wire `4`)를 지원합니다.

C 정책 API와 CLI는 최대 16개의 필수 스칼라 규칙을 지원합니다. 모든 검사가 끝난 뒤 결정이나 값 묶음을 공개하며 거절이 허용보다 우선합니다. (`bc_get_policy_v1`, `policy-check`, `policy-run`)

검증된 패킷 필드와 호스트 사실을 한 번의 승인으로 정책 그래프에 연결합니다. (`bc_get_frame_policy_v1`, `brownie.frame-policy/1`)

태그 테이블은 최대 256개 u8 규칙을 지원합니다. 인덱스 승인 시 지정한 태그를 제외한 모든 입력을 검증합니다. (`bc_get_tag_table_v1`, `brownie.tag-table/1`)

Linux C API와 CLI에서 검증된 `segments.brc` 규칙으로 분할된 16비트 레코드를 벡터 연산으로 합산할 수 있습니다. (`bc_get_segments_v1`, `--segment-size`)

패킷 접근 정책은 Linux C·Rust, 스칼라 참조 실행기, Chrome Worker에서 같은 결정 규약을 사용합니다. 대상별 승인이 필요합니다. (`bc_get_cross_v1`, `brownie.cross/1`)

`policy-review`는 승인된 동일한 테스트 자료로 두 승인을 재생하고 입력 원문을 제외한 첫 차이를 보고합니다.

와이어 6은 [분할 입력과 본문 대여](docs/embedding/abi6.md#incremental-packet-input-in-43)를 지원합니다. 기존 [패킷 형식](docs/embedding/abi6.md#bounded-packets-in-42)은 버전별 선택 필드와 최대 세 개의 하위 레코드를 지원합니다.

프레이밍 규칙 예제(`examples/v4/frame.brc`):

```text
rule frame(body: bytes): i32 {
    return sum(i32, body)
}
```

구성된 Fairy C `v4.43.0` ABI 5 개발 환경에서 빌드·검증·실행합니다.

```sh
source build/abi5-dev/env.sh
python3 -B tools/abi6/build.py
/usr/bin/python3 -B tools/abi6/verify.py
./brownie4 --version
```

`migrate`, `run`, 프레이밍 인자와 호스트 세션 계약은 [ABI 6 가이드](docs/embedding/abi6.md)와 [v4 예제](examples/v4)를 참고하세요.

## 규칙 작성 및 다중 규칙 SDK (`3.70.0`, `ABI 5`, `brownie.fuel/4`)

Linux AMD64 규칙 SDK는 [Fairy C `v4.43.0` 및 `fairyc-language/24`](tools/abi5/fc24/README.md) 기반으로 `./brownie`, `libbrownie.so.5`, C/Rust(`brownie_embed`) 바인딩, JSON 스키마 7개, `brownie.fuel/4` 비용 모델을 제공합니다.

- **정적 Fuel 분석과 스칼라 범위**: 경로별 Fuel 상한을 설명하고, 헬퍼 호출 문맥을 특화하며, 승인된 `i32`/`i64`/`u64` 범위 강제, 입력 한도·예산 비교(`analyze --compare-limits`), 경량 이미지 생성을 지원합니다.
- **패킹 레이아웃과 SIMD 바이트 연산**: `le`/`be` 엔디언을 명시한 패킹 레코드와 제한된 범위 집계(`sum`, `min`, `max`, `count`, `find`)를 지원합니다.
- **파이프라인·스트림·일괄 실행**: 승인된 규칙 `2`~`8`개 파이프라인, 공유 시간 제한 프레이밍 스트림, 호출자 소유 VM 작업 공간 재사용, 호출당 최대 `4,096`행 일괄 실행을 지원합니다.
- **라우트·비교·텔레메트리**: 재승인 롤백을 포함한 스냅샷 교체(`BC5_EXT_ROUTE`), 코퍼스/샘플 비교(`compare --corpus`, `BC5_EXT_SHADOW`), 선택형 실행 카운터(`BC5_EXT_TELEMETRY`), 로컬 번들 검증·롤백([번들 워크플로](docs/engineering/abi5-bundles.md)), 틱 기록·재생(`tick-record`, `tick-replay`)을 제공합니다.
- **실험용 브라우저 SDK**: 타입 스칼라·바이트·레코드 규칙, Worker 복구, 순서 보장 일괄 실행, 틱 전체 시간 제한을 지원하는 별도 Ubuntu Wasm 빌드입니다([웹 가이드](docs/engineering/abi5-web.md)).

규칙 예제(`examples/v3/checkout.brc`):

```text
rule checkout(subtotal: i64, member: bool, coupon: i64): i64 {
    if subtotal < 0 {
        fail InvalidSubtotal
    }
    if coupon < 0 {
        fail InvalidCoupon
    }
    var total := subtotal
    if member && subtotal >= 30000 {
        if coupon > subtotal {
            total = 0
        } else {
            total -= coupon
        }
    }
    if total < 30000 {
        total += 3000
    }
    return total
}
```

### 빠른 시작 (`./brownie`, Linux AMD64)

```sh
python3 -B tools/build-abi5.py
./brownie check examples/v3/checkout.brc
./brownie analyze examples/v3/ledger.brc --explain
./brownie limits --json
```

빌드한 SDK 검증은 `/usr/bin/python3 -B tools/verify-abi5.py build/sdk5`로 실행합니다. [v3 예제](examples/v3), [언어 요약 명세](tools/abi5/spec/language.md), [문법](tools/abi5/grammar.ebnf)을 참고하세요.

### `brownie` CLI 명령어

| 명령어 | 용도 |
| --- | --- |
| `brownie init PROJECT [--template ...]` | 규칙 프로젝트 생성 (`shipping`, `checkout`, `ledger`) |
| `brownie prepare PROJECT [옵션]` | 상한·실행 제한·정책(초안/승인)을 포함한 배포 디렉터리 준비 |
| `brownie check PROJECT [--json]` | v3 규칙을 실행하지 않고 컴파일 및 정적 검증 |
| `brownie run PROJECT --deployment ... --policy ... --run ... --input ...` | 승인된 규칙을 JSON 스칼라 또는 바이트 입력으로 실행 |
| `brownie pipeline PROJECT --input ... [--stream [--batch-size N]]` | 다단계 타입 규칙 파이프라인 또는 프레이밍 파이프라인 스트림 실행 |
| `brownie stream PROJECT --deployment ... --policy ... --run ... --input ...` | 프레이밍된 행 스트림 실행 (`--batch-size` 지정 가능) |
| `brownie analyze PROJECT [--explain] [--compare-limits BEFORE AFTER]` | Fuel 상한 계산, 비용 경로 설명, 한도·예산 쌍 비교 |
| `brownie inspect PROJECT [--layouts]` | 컴파일된 규칙 메타데이터 및 패킹 레코드 레이아웃 조회 |
| `brownie fmt` / `brownie fix` / `brownie explain` | 소스 포맷, 안전한 자동 수정, 진단 코드 설명 |
| `brownie diff OLD NEW` / `brownie compare OLD NEW --input ...` | 준비된 배포본 메타데이터 비교 또는 실행 결과·Fuel 차이 비교 |
| `brownie compare OLD NEW --corpus FILE --format jsonl --strict-contract` | 여러 입력의 결과와 Fuel을 비교하고 엄격한 경로 호환성 표시 |
| `brownie preflight PREPARED --target typed-worker --json` | 승인을 부여하지 않고 Worker 호환성 검사 |
| `brownie tick-record TICK ACTIVE --inputs FILE` | 지정한 입력으로 재생 사례 저장 |
| `brownie tick-replay CASE ACTIVE CANDIDATE --inputs FILE --trace` | 중간 결과를 포함해 첫 차이 추적 |
| `brownie tick-replay --suite SUITE ACTIVE CANDIDATE` | 세션 전환 없이 필수 사례와 허용 변경 평가 |
| `brownie migrate PROJECT` | 프로젝트 매니페스트 마이그레이션 |
| `brownie limits [--json]` | ABI 5 제한(`65,536` 소스 바이트, `128` 함수, `4,096` 배치 행, `1,048,576` 입력 바이트)과 입력 타입 조회 |

## 문서

| 주제 | 문서 |
| --- | --- |
| ABI 6 SDK 및 예제 | [ABI 6 가이드](docs/embedding/abi6.md) · [v4 예제](examples/v4) |
| ABI 5 SDK 및 언어 | [ABI 5 가이드](docs/embedding/abi5.md) · [언어 요약 명세](tools/abi5/spec/language.md) · [문법](tools/abi5/grammar.ebnf) · [v3 예제](examples/v3) |
| 번들·브라우저·툴체인 | [로컬 번들](docs/engineering/abi5-bundles.md) · [브라우저 SDK](docs/engineering/abi5-web.md) · [Fairy C `v4.43.0` 프로필](tools/abi5/fc24/README.md) |
| 튜토리얼 사이트 | [docs-site](docs-site/src/content/docs/ko/index.md) |
| 개발 및 기여 | [DEVELOPMENT.md](DEVELOPMENT.md) · [CONTRIBUTING.md](CONTRIBUTING.md) |

## 라이선스

[Apache-2.0 WITH LLVM-exception](LICENSE) (`Copyright 2026 0disoft`) — [LICENSE-LLVM-EXCEPTION](LICENSE-LLVM-EXCEPTION), [NOTICE](NOTICE), [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)를 참고하세요. `editors/vscode` 패키지는 `Apache-2.0`을 유지합니다.
