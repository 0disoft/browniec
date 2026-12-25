# Brownie C

[English](README.md) | **한국어** | [Español](README.es.md) | [中文](README.zh.md) | [Français](README.fr.md) | [हिन्दी](README.hi.md)

Brownie C(`.brc`)는 할인액 계산이나 바이너리 레코드 검사 같은 규칙을 애플리케이션에 내장하는 언어입니다. Fairy C로 구현한 바이트코드 VM이 실행 전에 프로그램을 정적으로 검사합니다.

[4.1.0 개발용 SDK (ABI 6)](docs/embedding/abi6.md) ·
[3.70.0 SDK 가이드 (ABI 5)](docs/embedding/abi5.md) ·
[로컬 번들 검증과 롤백](docs/engineering/abi5-bundles.md) ·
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

## 개발용 SDK · Brownie C 4.1.0 (ABI 6)

Linux AMD64의 격리된 **[Brownie C 4.1.0 개발용 SDK(`ABI 6`, `Fuel 5`)](docs/embedding/abi6.md)**는 `build/sdk6` (`libbrownie.so.6`, `libbc6frame.so`)와 `./brownie4` CLI(`migrate`, `run`, `--version`)로 `bc_get_api_v6`만 내보냅니다. 검토된 Fairy C `4.38.0` (`fairyc-language/24`) 스칼라 엔진 사본을 링크하며 모든 경로의 증명을 요구하고, `4.1.0`에서는 명시적 `span`·선택형 `field` 프레이밍 경계(`examples/v4/frame.brc`)를 지원합니다. 기존 ABI 5 프로그램과 `./brownie`는 별도로 유지됩니다.

```sh
source build/abi5-dev/env.sh
python3 -B tools/abi6/build.py
/usr/bin/python3 -B tools/abi6/verify.py
./brownie4 --version
```

## 유지 중인 개발 기준선 · Brownie C 3.70.0 (ABI 5)

이 안내는 `HEAD` 기준입니다. 최신 공개 Git 태그는 **[`v3.50.0`](https://github.com/0disoft/browniec/tree/v3.50.0)** ([릴리스 노트](docs/ops/releases/v3.50.0.md))이며, 이전 태그 [v0.42.0](https://github.com/0disoft/browniec/tree/v0.42.0)는 ABI 5 도입 이전 버전입니다.

유지 중인 Linux AMD64 **Brownie C 3.70.0 규칙 SDK(`ABI 5`, `brownie.fuel/4`)**는 `./brownie` CLI와 `libbrownie.so.5`, C/Rust 바인딩을 제공합니다. 구성된 ABI 5 개발 워크스페이스는 [Fairy C v4.38.0 및 language 24](tools/abi5/fc24/README.md)를 사용하며, 별도의 레거시 루트 `toolchain.json` 잠금은 `v3.30.0` (`language 21`)을 유지합니다.

- **[Worker 범위 정책](docs/engineering/abi5-web.md#wide-endpoints)** — Worker는 `i32`, `i64`, `u64` 범위 정책을 지원합니다.
- **[3.47–3.50](docs/embedding/abi5.md#rust-multi-plan-ticks-in-347)** — Rust에서 여러 실행 계획을 한 틱에 처리합니다. 중간값 차이를 추적하고 재생 사례 묶음을 검토한 뒤 전환 전에 새 세션을 검사합니다.
- **[3.46](docs/engineering/abi5-tick-workspace.md)** — 최적화 후보가 p95 단축 목표 10%에 미달해 기존 VM을 유지했습니다.
- **[3.41–3.45](docs/embedding/abi5.md#execution-targets-in-341)** — 승인 전에 실행 대상과의 호환성을 검사합니다. 일괄 실행은 입력 순서를 보존하고 `u64` 값을 지원합니다.
- **[3.37–3.40](docs/engineering/abi5-bundles.md)** — 틱 작업 공간을 재사용하고 이동 연산을 Worker 요청 한 번으로 처리합니다. 선택한 틱을 오프라인에서 재생하고 검증된 번들로 복귀할 수 있습니다.
- **[3.33–3.36 · 실험용 브라우저 SDK](docs/engineering/abi5-web.md)** — 공통 사례로 네이티브·참조 엔진·브라우저의 결과와 Fuel을 비교합니다. Typed Worker는 스칼라·바이트·레코드 입력과 장애 복구, 틱 전체 시간 제한을 지원합니다.
- [두 설정의 입력 한도와 Fuel 상한·예산 충족 여부 비교 (3.32)](docs/embedding/abi5.md#compare-input-limits-and-fuel-in-332) · `analyze --compare-limits`
- [고정폭 연산과 Fuel 분석(3.27)](docs/embedding/abi5.md#fixed-width-arithmetic-and-fuel-in-327)은 주소 폭과 독립적으로 64비트 값과 구간 끝점을 유지합니다.
- [고정폭 명령어(3.26)](docs/embedding/abi5.md#fixed-width-instructions-in-326)는 예산 분석용 피연산자와 VM 레지스터를 별도 워드에 저장합니다.
- [고정폭 VM 이벤트(3.25)](docs/embedding/abi5.md#fixed-width-events-in-325)는 두 개의 32비트 워드로 64비트 결과를 보존합니다.
- [스칼라 참조 빌드(3.24)](docs/embedding/abi5.md#scalar-reference-profile-in-324)로 x86 벡터 코덱과 pthread 없이 단일 스레드에서 실행할 수 있습니다.
- [게임 틱(3.23)](docs/embedding/abi5.md#game-ticks-in-323)은 여러 규칙의 Fuel을 합산하고 모두 성공할 때만 결과를 공개합니다.
- [엔진 어댑터(3.22)](docs/embedding/abi5.md#engine-adapter-in-322)에서 정수 핸들, 승인 후 교체, 바이트 버퍼 기반 결과 처리를 지원합니다.
- [네이티브 게임 규칙 예제(3.21)](docs/embedding/abi5.md#native-movement-rule-in-321)에서 승인 재사용, 오버플로 처리, 틱 시간 측정을 확인할 수 있습니다.
- **후보 규칙 비교(3.20)**: 활성 응답을 먼저 전달한 뒤 선택한 요청만 별도 시간 제한으로 후보와 비교합니다. [호스트 API](docs/embedding/abi5.md#sampled-deployment-comparison-in-320)
- **패킷 처리(3.19)**: 연속된 프레임의 본문 복사를 줄이고 8바이트 레코드의 i32le 필드 합계를 벡터화했습니다. [실측 결과](docs/embedding/abi5.md#contiguous-frames-and-packed-sums-in-319)
- **파이프라인 스트림(3.18)**: 동일한 실행 세대와 시간 제한을 유지하면서 프레임별로 여러 단계의 결과를 출력합니다. [SDK](docs/embedding/abi5.md#pipeline-streams-in-318)
- **스칼라 입력 처리(3.17)**: 입력을 VM 작업 공간에 한 번 읽어 범위 검사와 실행에 함께 사용합니다. [CPU 실측 결과](docs/embedding/abi5.md#scalar-entry-in-317)
- **입력 묶음 비교(3.16)**: 승인한 두 배포본에 JSONL 또는 프레임 패킷을 실행해 결과 차이, 호스트 거절, Fuel 변화를 확인합니다. [CLI](docs/embedding/abi5.md#compare-a-corpus-in-316)
- **규칙 세대 교체와 배포본 비교 (3.14)**: 규칙 스냅샷의 스테이징·발행·재승인 롤백을 지원하고, `diff` / `compare`로 준비된 배포본을 비교합니다 ([자세히](docs/embedding/abi5.md#rule-routes-and-deployment-comparison-in-314)).
- **네이티브 파이프라인과 재개 가능한 스트림 (3.13)**: 타입이 지정된 2~8단계 파이프라인과 재개 가능한 프레이밍 스트림을 실행하며, 스트림 전체 시간 제한(3.8)을 지정할 수 있습니다 ([자세히](docs/embedding/abi5.md#native-pipelines-and-resumable-streams-in-313)).
- **패킹 레코드와 SIMD 바이트 연산 (3.12)**: 패킹 레이아웃(`le`/`be`)을 조회하고 레코드 필드를 집계(`sum`, `min`, `max`, `count`, `find`)합니다 ([자세히](docs/embedding/abi5.md#record-field-operations-in-312)).
- **재사용 작업 공간과 일괄 실행 (3.7, 3.11)**: 호출자가 소유한 VM 작업 공간과 일괄 버퍼를 재사용해 한 번에 최대 `4,096`행을 평가합니다 ([자세히](docs/embedding/abi5.md#reusable-execution-workspace-in-311)).
- **정적 Fuel 상한 분석과 경량 이미지 (3.5, 3.6, 3.10)**: 경로별 Fuel 상한을 설명하고, 헬퍼 호출 문맥별 특화·승인 스칼라 범위 강제·실제 사용 명령/상수만 담은 경량 이미지를 지원합니다 ([자세히](docs/embedding/abi5.md#call-contexts-and-scalar-ranges-in-310)).
- **계약 조회와 선택형 실행 카운터 (3.9, 3.14)**: `./brownie limits --json`으로 SDK 제한과 입력 타입을 조회하고, `BC5_EXT_TELEMETRY`로 플랜·단계별 실행 카운터를 선택적으로 활성화합니다.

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

### 빠른 시작 (ABI 5 / Linux AMD64)

3.70.0 로컬 소비자 아카이브(`build/v370-stage10/brownie-3.70.0.tar.gz`) 생성·검증·`3.60.0` 롤백 절차는 [핸드오프 가이드](docs/engineering/abi5-370-handoff.md)를 참고하세요.

[ABI 5 개발 프로필](tools/abi5/fc24/README.md)이 활성화돼 있으면 아래 명령으로 네이티브·참조·웹 빌드를 함께 갱신합니다. 이 프로필이 없으면 기존 `language 21` (`toolchain.json` `v3.30.0`) 워크플로를 계속 사용할 수 있습니다.

```sh
python3 -B tools/build-abi5.py
./brownie check examples/v3/checkout.brc
./brownie analyze examples/v3/ledger.brc --explain
./brownie limits --json
```

[v3 예제](examples/v3), [언어 요약 명세](tools/abi5/spec/language.md), [문법](tools/abi5/grammar.ebnf), [ABI 5 빌드·검증 안내](docs/embedding/abi5.md#build-and-verify-in-the-repository)를 참고하세요. 빌드한 SDK 검증은 `/usr/bin/python3 -B tools/verify-abi5.py build/sdk5`로 실행합니다.

### `brownie` CLI 명령어 (ABI 5)

| 명령어 | 용도 |
| --- | --- |
| `brownie init PROJECT [--template ...]` | 규칙 프로젝트 생성 (`shipping`, `checkout`, `ledger`) |
| `brownie prepare PROJECT [옵션]` | 상한·실행 제한·정책(초안/승인)을 포함한 배포 디렉터리 준비 |
| `brownie check PROJECT [--json]` | v3 규칙을 실행하지 않고 컴파일 및 정적 검증 |
| `brownie run PROJECT --deployment ... --policy ... --run ... --input ...` | 승인된 규칙을 JSON 스칼라 또는 바이트 입력으로 실행 |
| `brownie pipeline PROJECT --input ...` | 다단계 타입 규칙 파이프라인 실행 |
| `brownie stream PROJECT --deployment ... --policy ... --run ... --input ...` | 프레이밍된 행 스트림 실행 (`--batch-size` 지정 가능) |
| `brownie analyze PROJECT [--explain] [--input-bytes N] [--ranges ...]` | 구조적 Fuel 상한 계산 및 비용 경로 설명 |
| `brownie inspect PROJECT [--layouts]` | 컴파일된 규칙 메타데이터 및 패킹 레코드 레이아웃 조회 |
| `brownie fmt` / `brownie fix` / `brownie explain` | 소스 포맷, 안전한 자동 수정, 진단 코드 설명 |
| `brownie diff OLD NEW` / `brownie compare OLD NEW --input ...` | 준비된 배포본 메타데이터 비교 또는 실행 결과·Fuel 차이 비교 |
| `brownie preflight PREPARED --target typed-worker --json` | 승인을 부여하지 않고 Worker 호환성 검사 |
| `brownie analyze PROJECT --compare-limits BEFORE AFTER` | 입력 한도와 Fuel 상한·예산 비교 |
| `brownie compare OLD NEW --corpus FILE --format jsonl --strict-contract` | 여러 입력의 결과와 Fuel을 비교하고 엄격한 경로 호환성 표시 |
| `brownie tick-record TICK ACTIVE --inputs FILE` | 지정한 입력으로 재생 사례 저장 |
| `brownie tick-replay CASE ACTIVE CANDIDATE --inputs FILE --trace` | 중간 결과를 포함해 첫 차이 추적 |
| `brownie tick-replay --suite SUITE ACTIVE CANDIDATE` | 세션 전환 없이 필수 사례와 허용 변경 평가 |
| `brownie migrate PROJECT` | 이전 프로젝트 매니페스트 마이그레이션 |
| `brownie limits [--json]` | ABI 5 제한(`65,536` 소스 바이트, `128` 함수, `4,096` 배치 행, `1,048,576` 입력 바이트)과 입력 타입 조회 |

## 이전 SDK (ABI 4 / ABI 3)

- **[Linux AMD64 SDK 2.5.0 (ABI 4)](docs/embedding/abi4.md)**: [최대 8단계 규칙 파이프라인](docs/embedding/abi4.md#rule-pipelines-in-25), [스트림 실행](docs/embedding/abi4.md#framed-streams-in-24), [바이트 규칙의 실행 비용 상한 증명](docs/embedding/abi4.md#byte-rule-proofs-in-22), 최대 8개 정수 필드의 레코드 입력을 지원합니다. [단일 작업자 실측 결과](docs/embedding/abi4.md#single-worker-execution-in-23)와 [쿠폰 적용 예제](examples/record-checkout.brc)를 참고하세요. 전환 전 ABI 3 SDK를 보관하고 마이그레이션한 프로젝트는 재승인 후 실행하세요.
- **[Linux AMD64 개발 SDK 1.59.0 (ABI 3)](docs/embedding/abi3.md#relocatable-sdk)**: 정수 규칙과 읽기 전용 바이트 규칙의 단건·일괄 실행을 위한 `browniec-sdk` 명령과 CMake, pkg-config, Rust 연동을 제공합니다. [패킷 벤치마크](docs/embedding/abi3.md#prepared-byte-calls-and-benchmarking-in-115) · [자동 작업자 선택과 실측 튜닝](docs/embedding/abi3.md#adaptive-byte-batches-in-119)

## 레거시 CLI 및 언어 (`browniec` 0.73 / ABI 2)

> [!NOTE]
> 루트 `fairy.toml` 매니페스트, 기존 예제(`examples/*.brc`), `browniec` CLI는 `brownie` 3.70.0(ABI 5)과 분리된 레거시 `brownie.safe/0.3` / `0.73` 라인을 유지합니다. [문서 사이트](docs-site/src/content/docs/ko/index.md)에는 3.70.0(ABI 5) 트랙과 레거시 챕터가 함께 정리돼 있습니다.

### 한눈에 보기

- **실행 전 정적 검사**: 타입 불일치, 누락된 `switch` 분기, 충돌하는 `ref` / `ref mut` 슬라이스 빌림을 VM 실행 전에 차단합니다.
- **결정적 `--fuel` 계량**: 모든 VM 연산은 Fuel(기본 `256`, 최대 `16,000,000`)을 소모해 무한 루프를 안전하게 중단하며, 정수 오버플로·0으로 나누기·범위 초과 접근도 즉시 트랩됩니다.
- **격리된 VM 경계**: 바이트코드는 소스로부터 메모리 내에서만 생성되며 JIT, 외부 바이트코드 로딩, GC, 부동소수점 타입, 원시 포인터(`ptr`), 임의 OS I/O가 없습니다.
- **격리 실행과 호스트 정책**: `--isolated` 실행(Windows AppContainer/Job 워커 또는 Linux 자식 워커)과 구조화된 호스트 접근을 위한 명시적 정책/카탈로그 권한 부여를 지원합니다.
- **임베딩용 C SDK(리비전 2)**: 신뢰할 수 있는 네이티브 호스트 애플리케이션을 위한 별도의 [Windows](docs/embedding/windows-c-sdk.md) 및 [Linux](docs/embedding/linux-c-sdk.md) C SDK 패키지를 제공합니다.

레거시 규칙 예제(`examples/shipping-fee.brc`):

```c
module main;

fn i32 evaluate(i32 order_total) {
    if (order_total < 30000) {
        return 3000;
    }
    return 0;
}
```

### 빠른 시작 (레거시 `browniec` 릴리스)

릴리스에서 플랫폼에 맞는 Windows AMD64 또는 Linux AMD64 CLI ZIP과
`SHA256SUMS.txt`를 같은 폴더에 내려받으세요. 체크섬 검증, 압축 해제와
`check`·`run`·`eval-i32` 실행 명령을 안내합니다.
[릴리스 목록](https://github.com/0disoft/browniec/releases) · [플랫폼별 빠른 시작](README.md#quickstart-legacy-browniec-releases)

C 임베딩에는 플랫폼별 C SDK 압축 파일을 사용하세요.
[Windows C SDK](docs/embedding/windows-c-sdk.md) · [Linux C SDK](docs/embedding/linux-c-sdk.md)

소스에서 빌드하려면 [개발 가이드](DEVELOPMENT.md)를 참고하세요.

### 레거시 규칙 평가 및 예제 실행

아래 추가 예제는 소스 체크아웃과 그곳에서 빌드한 `browniec` CLI를 사용합니다.

[Linux SDK 통합 C 예제](docs/embedding/linux-c-sdk.md#commerce-host)는 한 엔진에서 배송비와 쿠폰을 계산하고 바이너리 원장을 검사합니다.
실행 예산 소진과 파일 읽기 권한 거부도 재현합니다. 권한을 허용한 대조 사례는 메모리에서 모의 응답을 돌려줍니다.

- **단일 스칼라 규칙 및 CSV 테스트 배치**:
  ```powershell
  ./build/browniec.exe eval-i32 examples/shipping-fee.brc 29999 --json
  ./build/browniec.exe eval-i32 examples/shipping-fee.brc 30000 --json
  ./build/browniec.exe test-i32 examples/shipping-fee.brc examples/shipping-fee.csv
  ```
  `eval-i32`는 각각 `3000`과 `0`을 반환하며, `test-i32`는 한 번만 컴파일해 `test-i32: 2 cases passed`를 출력합니다.
- **Linux에서 쿠폰과 배송비 경계값 확인**:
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

### 레거시 `browniec` CLI 명령어

| 명령어 | 용도 |
| --- | --- |
| `browniec check SOURCE` / `--project FILE` | 게스트 코드를 실행하지 않고 구문, 타입, 빌림 검증 |
| `browniec run SOURCE` / `--project FILE` | 프로그램 검증 및 실행(`--input FILE\|--stdin`, `--fuel N`, `--isolated`) |
| `browniec eval-i32 SOURCE N` | 순수 `i32` `evaluate` 규칙 평가(Windows에서 `--isolated` 지원) |
| `browniec test-i32` / `test-project` | 단일 컴파일로 CSV/케이스 기대 결과 배치 테스트 |
| `browniec inspect` | `--ir`, `--limits`, `--capabilities`, `--project-profiles` 조회 |
| `browniec catalog-hash` / `catalog-diff` | 카탈로그 SHA-256 해시 계산, [호스트 계약 변경 검토](docs/cli/configuration.md#review-host-contract-changes) 및 쓰기 권한 감사 |

기계 판독용 출력이 필요하면 `--json`(`browniec.result/v1`) 또는 `--json-v2`(`browniec.result/v2`)를 전달하세요. 단일 파일 CLI 입력은 최대 `4,096` UTF-8 바이트까지 허용되며, 일반 프로젝트는 동일한 `4,096`바이트 소스 예산 내에서 기본 `16`개 소스(`--project-32`로 `32`개)를 허용합니다. 자세한 내용은 [CLI 계약](docs/cli/command-contract.md)과 [CLI 구성](docs/cli/configuration.md)을 참고하세요.

### 레거시 언어 프로필과 제공 범위

`brownie.safe/0.3` 프로필은 애플리케이션 데이터 검증, 바이트 코덱, 규칙 평가를 목표로 합니다.

- **포함**: `bool`, `u8`, `i32`, `i64`, `u32`, `usize`; 스칼라 배열(`1..4096`개 원소); 제한된 비순환 일반 `struct`; `ref` / `ref mut` 빌림과 텍스트·바이트 뷰; `Option` / `Result` 및 `?`; 검사된 산술 연산.
- **제외**: 사용자 정의 `resource`, 제네릭, 임의 열거형, 원시 포인터, FFI, JIT, 동적 문자열, 맵, 클로저, 스레드, 게스트 GC.

| 계층 | 의도된 역할 | 현재 상태 |
| --- | --- | --- |
| `core` | 소스 컴파일러 및 제한된 VM CLI | 실험적 부분집합 활성(`i32`/`i64`/`u8`/`u32`/`usize`/`bool`, 배열, 일반 구조체, 슬라이스, `?`, `--project`, `eval-i32`) |
| `restricted` | 격리 워커 + 브로커 | 스칼라 규칙·단일 파일·구성 프로젝트를 위한 Windows AppContainer/Job 워커; 바이트 입력 및 구성 프로젝트용 Linux 워커 경로 |
| `embed` | C ABI 기반 네이티브 호스트 임베딩 | Windows·Linux 리비전 2 C SDK 패키지([Windows](docs/embedding/windows-c-sdk.md), [Linux](docs/embedding/linux-c-sdk.md)); 최신 규칙 라인용 Linux AMD64 ABI 3/4/5/6 SDK |

일반 CLI 실행은 **신뢰할 수 있는 로컬 소스** 전용이며, 신뢰할 수 없는 소스에는 OS 격리 워커(`--isolated`)가 필요합니다. VM 검사를 통과했다고 해서 규칙의 비즈니스 타당성이나 외부 호스트 어댑터의 안전성이 보장되지는 않습니다.

## 문서

| 주제 | 문서 |
| --- | --- |
| 최신 개발 SDK 및 언어 | [4.1.0 ABI 6 가이드](docs/embedding/abi6.md) · [v4 예제](examples/v4) · [3.70.0 ABI 5 가이드](docs/embedding/abi5.md) · [언어 요약 명세](tools/abi5/spec/language.md) · [문법](tools/abi5/grammar.ebnf) · [v3 예제](examples/v3) |
| 이전 SDK | [ABI 4 가이드](docs/embedding/abi4.md) · [ABI 3 가이드](docs/embedding/abi3.md) |
| 튜토리얼 사이트 및 릴리스 노트 | [docs-site](docs-site/src/content/docs/ko/index.md) · [v3.50.0 노트](docs/ops/releases/v3.50.0.md) · [v0.39.0 (레거시)](docs/ops/releases/v0.39.0.md) |
| 아키텍처 및 신뢰 경계 | [ARCHITECTURE.md](ARCHITECTURE.md) · [제품 명세](docs/product/02-spec.md) · [설계 기준선](docs/design-baseline.md) |
| 레거시 CLI 및 임베딩 계약 | [명령어 계약](docs/cli/command-contract.md) · [출력 및 종료 코드](docs/cli/output-and-exit-codes.md) · [Linux CLI 참고](docs/engineering/linux-native-cli.md) |
| 엔지니어링 색인 및 현황 | [docs/README.md](docs/README.md) · [로드맵](docs/product/01-roadmap.md) · [남은 작업](docs/product/04-remaining-work.md) |
| 개발 및 검증 | [DEVELOPMENT.md](DEVELOPMENT.md) · [VALIDATION.md](VALIDATION.md) · [M0 프로브](probes/m0/README.md) · [CONTRIBUTING.md](CONTRIBUTING.md) |

## 라이선스

[Apache-2.0 WITH LLVM-exception](LICENSE) (`Copyright 2026 0disoft`) — [LICENSE-LLVM-EXCEPTION](LICENSE-LLVM-EXCEPTION), [NOTICE](NOTICE), [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)를 참고하세요. `editors/vscode` 패키지는 `Apache-2.0`을 유지합니다.
