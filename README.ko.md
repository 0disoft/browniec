# Brownie C

[English](README.md) | **한국어** | [Español](README.es.md) | [中文](README.zh.md) | [Français](README.fr.md) | [हिन्दी](README.hi.md)

Brownie C(`.brc`)는 Fairy C로 구현된 제한된 바이트코드 VM과 임베디드 규칙·바이트 변환 언어입니다. 프로그램은 실행 전 정적 검사를 거치며, 가비지 컬렉터·부동소수점 연산·임의 파일 및 네트워크 접근 없이 명시적인 `--fuel` 연산 예산 안에서 실행됩니다.

[문서](docs-site/src/content/docs/ko/index.md) ·
[CLI 계약](docs/cli/command-contract.md) ·
[v0.39.0 릴리스 노트](docs/ops/releases/v0.39.0.md) ·
[릴리스](https://github.com/0disoft/browniec/releases)

[Brownie C 3.14.0 규칙 SDK (ABI 5)](docs/embedding/abi5.md)는 C·Rust에서 이름과 타입으로 값을 전달할 수 있습니다. [규칙 세대 교체·롤백과 배포본 비교](docs/embedding/abi5.md#rule-routes-and-deployment-comparison-in-314)를 지원합니다. [네이티브 파이프라인과 재개 가능한 스트림](docs/embedding/abi5.md#native-pipelines-and-resumable-streams-in-313)을 제공합니다. [레코드 필드 집계와 레이아웃 조회](docs/embedding/abi5.md#record-field-operations-in-312)를 지원합니다. [VM 작업 공간과 일괄 실행 버퍼](docs/embedding/abi5.md#reusable-execution-workspace-in-311)를 재사용할 수 있습니다. [함수 호출별 Fuel 분석과 입력 범위 승인](docs/embedding/abi5.md#call-contexts-and-scalar-ranges-in-310)을 지원합니다. `./brownie limits --json`으로 SDK 제한과 입력 타입을 확인할 수 있습니다. [스트림 전체 시간 제한](docs/embedding/abi5.md#shared-deadlines-and-batched-streams-in-38)을 적용하고 [일괄 실행](docs/embedding/abi5.md#ordered-batches-in-37)으로 한 번에 최대 4,096행을 처리할 수 있습니다. [컴파일 이미지](docs/embedding/abi5.md#compact-images-in-36)는 규칙마다 실제로 쓰는 명령과 상수만 저장합니다. [프로젝트 생성과 배포 준비](docs/embedding/abi5.md#project-setup-and-review-in-34)를 참고하세요. SDK는 [언어 요약 명세](tools/abi5/spec/language.md), JSON 진단, fmt·fix 명령과 코드 생성 평가 도구를 제공합니다. 빌드 후 `./brownie analyze examples/v3/ledger.brc --explain`으로 확인할 수 있습니다. [원장 예제](examples/v3/ledger.brc)에서 확인할 수 있습니다. `python3 -B tools/build-abi5.py`로 빌드한 뒤 `./brownie check examples/v3/checkout.brc`로 확인하세요. [새 문법](tools/abi5/grammar.ebnf)과 [v3 예제](examples/v3)는 기존 Fairy 매니페스트와 구문법 예제에서 분리했습니다.

[Linux AMD64 SDK 2.5.0 (ABI 4)](docs/embedding/abi4.md)은 [최대 8단계 규칙 파이프라인](docs/embedding/abi4.md#rule-pipelines-in-25), [스트림 실행](docs/embedding/abi4.md#framed-streams-in-24), [바이트 규칙의 실행 비용 상한 증명](docs/embedding/abi4.md#byte-rule-proofs-in-22)과 최대 8개 정수 필드의 레코드 입력을 지원합니다. [단일 작업자 실측 결과](docs/embedding/abi4.md#single-worker-execution-in-23)와 [쿠폰 적용 예제](examples/record-checkout.brc)를 참고하세요. 전환 전 ABI 3 SDK를 보관하고 새 프로젝트는 재승인 후 실행하세요.

[Linux AMD64 개발 SDK 1.59.0 (ABI 3)](docs/embedding/abi3.md#relocatable-sdk)은 정수 규칙과 읽기 전용 바이트 규칙의 단건·일괄 실행을 위한 `browniec-sdk` 명령과 CMake, pkg-config, Rust 연동을 제공합니다. 루트 CLI와 SDK 2는 0.73을 유지합니다. [패킷 벤치마크](docs/embedding/abi3.md#prepared-byte-calls-and-benchmarking-in-115) · [자동 작업자 선택과 실측 튜닝](docs/embedding/abi3.md#adaptive-byte-batches-in-119)

## 한눈에 보기

- **실행 전 정적 검사**: 타입 불일치, 누락된 `switch` 분기, 충돌하는 `ref` / `ref mut` 슬라이스 빌림을 VM 실행 전에 차단합니다.
- **결정적 `--fuel` 계량**: 모든 VM 연산은 Fuel(기본 `256`, 최대 `16,000,000`)을 소모해 무한 루프를 안전하게 중단하며, 정수 오버플로·0으로 나누기·범위 초과 접근도 즉시 트랩됩니다.
- **격리된 VM 경계**: 바이트코드는 소스로부터 메모리 내에서만 생성되며 JIT, 외부 바이트코드 로딩, GC, 부동소수점 타입, 원시 포인터(`ptr`), 임의 OS I/O가 없습니다.
- **격리 실행과 호스트 정책**: `--isolated` 실행(Windows AppContainer/Job 워커 또는 Linux 자식 워커)과 구조화된 호스트 접근을 위한 명시적 정책/카탈로그 권한 부여를 지원합니다.
- **임베딩용 C SDK(리비전 2)**: 신뢰할 수 있는 네이티브 호스트 애플리케이션을 위한 별도의 [Windows](docs/embedding/windows-c-sdk.md) 및 [Linux](docs/embedding/linux-c-sdk.md) C SDK 패키지를 제공합니다.

규칙 예제(`examples/shipping-fee.brc`):

```c
module main;

fn i32 evaluate(i32 order_total) {
    if (order_total < 30000) {
        return 3000;
    }
    return 0;
}
```

## 빠른 시작

최신 릴리스에서 플랫폼에 맞는 Windows AMD64 또는 Linux AMD64 CLI ZIP과
`SHA256SUMS.txt`를 같은 폴더에 내려받으세요. 체크섬 검증, 압축 해제와
`check`·`run`·`eval-i32` 실행 명령을 안내합니다.
[최신 배포본](https://github.com/0disoft/browniec/releases/latest) · [플랫폼별 빠른 시작](README.md#quickstart)

C 임베딩에는 플랫폼별 C SDK 압축 파일을 사용하세요.
[Windows C SDK](docs/embedding/windows-c-sdk.md) · [Linux C SDK](docs/embedding/linux-c-sdk.md)

소스에서 빌드하려면 [개발 가이드](DEVELOPMENT.md)를 참고하세요.

### 규칙 평가 및 예제 실행

아래 추가 예제는 소스 체크아웃과 그곳에서 빌드한 CLI를 사용합니다.

[Linux SDK 통합 C 예제](docs/embedding/linux-c-sdk.md#commerce-host)는 한 엔진에서 배송비와 쿠폰을 계산하고 바이너리 원장을 검사합니다.
실행 예산 소진과 파일 읽기 권한 거부도 재현합니다. 권한을 허용한 대조 사례는 메모리에서 모의 응답을 돌려줍니다.

- **단일 스칼라 규칙 및 CSV 테스트 배치**:
  ```powershell
  ./build/browniec.exe eval-i32 examples/shipping-fee.brc 29999 --json
  ./build/browniec.exe eval-i32 examples/shipping-fee.brc 30000 --json
  ./build/browniec.exe test-i32 examples/shipping-fee.brc examples/shipping-fee.csv
  ```
  `eval-i32`는 각각 `3000`과 `0`을 반환하며, `test-i32`는 한 번만 컴파일해 `test-i32: 2 cases passed`를 출력합니다.
- **Linux에서 쿠폰과 배송비 경계값 확인**
  ```sh
  ./build/browniec test-i32 examples/coupon-checkout.brc examples/coupon-checkout.csv --json
  ```
  [쿠폰 예제](examples/coupon-checkout.brc)는 음수에 `-1`을 반환합니다.
  30,000원 이상 주문에 10%를 할인하며 원 미만은 버리고 최대 10,000원까지 할인합니다.
  할인 후 30,000원 미만이면 배송비 3,000원을 더합니다.
  따라서 주문액이 33,332원에서 33,333원으로 오르면 결제액은 32,999원에서 30,000원으로 내려갑니다.
  [공통 입력 15건](examples/coupon-checkout.csv)으로 이 경계와 할인 한도, i32 양 끝값을 확인할 수 있습니다.
- **바이너리 주문 원장(`examples/packet-ledger.brc`)**:
  ```powershell
  python -c "from pathlib import Path; Path('build/packet-ledger.bin').write_bytes(bytes.fromhex('464201010102030090'))"
  ./build/browniec.exe run examples/packet-ledger.brc --input build/packet-ledger.bin --fuel 16000000 --json-v2
  ```
  mod-251 체크섬이 포함된 프레이밍 바이너리 원장을 검증하고 `return_i32: 6`(형식 오류 시 `-1`~`-5`)을 반환합니다. [회귀 검증 명령](VALIDATION.md#binary-order-ledger-regression)을 참고하세요.

### 쿠폰 규칙 반복 실행 측정

[Ubuntu 비교 방법과 결과](docs/engineering/03-performance-budget.md#checkout-comparison-on-ubuntu)에서
Brownie C와 Lua 5.4의 규칙 준비 시간, 1만 회 호출 시간, 메모리 사용량, 추가 배포 크기를 확인할 수 있습니다.
두 구현은 같은 C 측정 코드와 CSV를 사용하며 격리 워커 비용은 따로 측정합니다.

Linux SDK는 준비된 규칙으로 [i32 또는 i64 입력을 한 번에 최대 64개까지 평가](docs/embedding/scalar-entry.md#ordered-scalar-batches)할 수 있습니다.
[v0.73 Ubuntu 측정 결과](docs/engineering/03-performance-budget.md#ordered-scalar-batches-on-ubuntu)에서 준비 시간과 쿠폰 규칙 1만 회 평가 비용을 비교할 수 있습니다.

## CLI 명령어

| 명령어 | 용도 |
| --- | --- |
| `browniec check SOURCE` / `--project FILE` | 게스트 코드를 실행하지 않고 구문, 타입, 빌림 검증 |
| `browniec run SOURCE` / `--project FILE` | 프로그램 검증 및 실행(`--input FILE\|--stdin`, `--fuel N`, `--isolated`) |
| `browniec eval-i32 SOURCE N` | 순수 `i32` `evaluate` 규칙 평가(Windows에서 `--isolated` 지원) |
| `browniec test-i32` / `test-project` | 단일 컴파일로 CSV/케이스 기대 결과 배치 테스트 |
| `browniec inspect` | `--ir`, `--limits`, `--capabilities`, `--project-profiles` 조회 |
| `browniec catalog-hash` / `catalog-diff` | 카탈로그 SHA-256 해시 계산, [호스트 계약 변경 검토](docs/cli/configuration.md#review-host-contract-changes) 및 쓰기 권한 감사 |

기계 판독용 출력이 필요하면 `--json`(`browniec.result/v1`) 또는 `--json-v2`(`browniec.result/v2`)를 전달하세요. 단일 파일 CLI 입력은 최대 `4,096` UTF-8 바이트까지 허용되며, 일반 프로젝트는 동일한 `4,096`바이트 소스 예산 내에서 기본 `16`개 소스(`--project-32`로 `32`개)를 허용합니다. 자세한 내용은 [CLI 계약](docs/cli/command-contract.md)과 [CLI 구성](docs/cli/configuration.md)을 참고하세요.

## 언어 프로필과 제공 범위

`brownie.safe/0.3` 프로필은 애플리케이션 데이터 검증, 바이트 코덱, 규칙 평가를 목표로 합니다.

- **포함**: `bool`, `u8`, `i32`, `i64`, `u32`, `usize`; 스칼라 배열(`1..4096`개 원소); 제한된 비순환 일반 `struct`; `ref` / `ref mut` 빌림과 텍스트·바이트 뷰; `Option` / `Result` 및 `?`; 검사된 산술 연산.
- **제외**: 사용자 정의 `resource`, 제네릭, 임의 열거형, 원시 포인터, FFI, JIT, 동적 문자열, 맵, 클로저, 스레드, 게스트 GC.

| 계층 | 의도된 역할 | 현재 상태 |
| --- | --- | --- |
| `core` | 소스 컴파일러 및 제한된 VM CLI | 실험적 부분집합 활성(`i32`/`i64`/`u8`/`u32`/`usize`/`bool`, 배열, 일반 구조체, 슬라이스, `?`, `--project`, `eval-i32`) |
| `restricted` | 격리 워커 + 브로커 | 스칼라 규칙·단일 파일·구성 프로젝트를 위한 Windows AppContainer/Job 워커; 바이트 입력 및 구성 프로젝트용 Linux 워커 경로 |
| `embed` | C ABI 기반 네이티브 호스트 임베딩 | Windows 및 Linux용 신뢰할 수 있는 네이티브 호스트 전용 리비전 2 C SDK 패키지([Windows 가이드](docs/embedding/windows-c-sdk.md), [Linux 가이드](docs/embedding/linux-c-sdk.md)) |

일반 CLI 실행은 **신뢰할 수 있는 로컬 소스** 전용이며, 신뢰할 수 없는 소스에는 OS 격리 워커(`--isolated`)가 필요합니다. VM 검사를 통과했다고 해서 규칙의 비즈니스 타당성이나 외부 호스트 어댑터의 안전성이 보장되지는 않습니다.

## 문서

| 주제 | 문서 |
| --- | --- |
| 사용자 가이드 및 언어 둘러보기 | [docs-site](docs-site/src/content/docs/ko/index.md) · [v0.39.0 릴리스 노트](docs/ops/releases/v0.39.0.md) |
| 아키텍처 및 신뢰 경계 | [ARCHITECTURE.md](ARCHITECTURE.md) · [제품 명세](docs/product/02-spec.md) · [설계 기준선](docs/design-baseline.md) |
| CLI 및 임베딩 계약 | [명령어 계약](docs/cli/command-contract.md) · [출력 및 종료 코드](docs/cli/output-and-exit-codes.md) · [Linux CLI 참고](docs/engineering/linux-native-cli.md) |
| 엔지니어링 색인 및 현황 | [docs/README.md](docs/README.md) · [로드맵](docs/product/01-roadmap.md) · [남은 작업](docs/product/04-remaining-work.md) |
| 개발 및 검증 | [DEVELOPMENT.md](DEVELOPMENT.md) · [VALIDATION.md](VALIDATION.md) · [M0 프로브](probes/m0/README.md) · [CONTRIBUTING.md](CONTRIBUTING.md) |

## 라이선스

[Apache-2.0](LICENSE) — 제3자 고지는 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)를 참고하세요.
