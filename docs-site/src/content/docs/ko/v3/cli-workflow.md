---
title: brownie CLI 워크플로
description: Brownie C 3.70.0(ABI 5)의 서브커맨드와 프로젝트 생성, 준비, 분석, 실행, 배포본 비교 절차를 정리합니다.
---

저장소 루트의 `./brownie` 런처는 `python3 -B tools/build-abi5.py`로 빌드한 `build/sdk5/bin/brownie`(ABI 5 신뢰 CLI 호스트)를 실행합니다.

## 주요 서브커맨드

| 명령어 | 용도 |
| --- | --- |
| `init PROJECT [--template {shipping,checkout,ledger}]` | v3 규칙 프로젝트 초안 생성 |
| `prepare PROJECT [--require-proof] [--output DIR] [--fuel N] [--generation N] [--deadline-ms N] [--input-bytes N] [--ranges FILE]` | 상한, 실행 제한, 정책(초안/승인)을 포함한 배포 디렉터리 준비 |
| `check PROJECT [--json]` | 실행 없이 규칙 컴파일 및 정적 검증 |
| `fmt PROJECT` / `fix PROJECT` | 소스 포맷 및 안전한 자동 수정 결과를 표준 출력으로 표시 |
| `explain CODE` | 진단 코드 설명 조회 |
| `inspect PROJECT [--layouts]` | 컴파일 메타데이터 또는 패킹 레이아웃 오프셋·와이어 타입 조회 |
| `analyze PROJECT [--explain] [--input-bytes N] [--ranges FILE]` | 정적 Fuel 상한 계산 및 비용 경로 설명 |
| `run PROJECT --deployment ... --policy ... --run ... --input ...` | 승인된 규칙을 JSON 스칼라 또는 바이트 입력으로 실행 |
| `pipeline PROJECT --input ... [--stream [--batch-size N]] [--require-proof]` | 다단계 타입 규칙 파이프라인 실행 |
| `stream PROJECT --deployment ... --policy ... --run ... --input ... [--batch-size N]` | 버퍼 제한이 적용된 프레이밍 행 스트림 실행 |
| `diff OLD NEW` | 두 준비 디렉터리의 인터페이스, 레이아웃, 상한, 권한, 검토 상태, 세대 비교 |
| `compare OLD NEW --input FILE [--require-proof]` | 같은 입력으로 두 승인 배포본을 실행해 결과 일치 여부와 Fuel 차이 비교 |
| `preflight PREPARED --target typed-worker --json` | 승인을 부여하지 않고 Worker 호환성 검사 |
| `analyze PROJECT --compare-limits BEFORE AFTER` | 입력 한도와 Fuel 상한·예산 비교 |
| `compare OLD NEW --corpus FILE --format jsonl --strict-contract` | 여러 입력의 결과와 Fuel을 비교하고 엄격한 경로 호환성 표시 |
| `tick-record TICK ACTIVE --inputs FILE` | 지정한 입력으로 재생 사례 저장 |
| `tick-replay CASE ACTIVE CANDIDATE --inputs FILE --trace` | 중간 결과를 포함해 첫 차이 추적 |
| `tick-replay --suite SUITE ACTIVE CANDIDATE` | 세션 전환 없이 필수 사례와 허용 변경 평가 |
| `migrate PROJECT` | 이전 프로젝트 매니페스트 마이그레이션 |
| `limits [--json]` | ABI 5 제한값과 타입 ID 조회 |

## 일반적인 배포 검토 흐름

1. **생성과 검사**: `brownie init my-rule --template checkout` 후 `brownie check my-rule --json`을 실행합니다.
2. **Fuel 상한 분석**: `brownie analyze my-rule --explain`으로 `status: "bounded"` 여부와 최대 비용 노드를 확인합니다.
3. **배포본 준비**: `brownie prepare my-rule --output my-rule.prepared`를 실행하고, 신뢰 호스트 절차에 따라 `policy.draft.json`을 검토해 `policy.json`으로 승인합니다.
4. **교체 전 변경 비교**:

```sh
./brownie diff old.prepared new.prepared
./brownie compare old.prepared new.prepared --input records.bin
```

단건 입력 대신 `--corpus orders.jsonl --format jsonl` 또는 `--corpus packets.bin --format framed`를 지정합니다. 각 패킷 앞에는 4바이트 리틀엔디언 길이를 붙입니다. 종료 코드 0이면 `corpus.same_result`에서 일치 여부를 확인하세요. 빈 파일, 입력 손상, 호스트 거절로 비교가 불완전하면 종료 코드 3과 보고서를 반환합니다. diff와 compare에 `--strict-contract`를 추가하면 계약 호환성도 확인할 수 있습니다.

- `policy.json`이 없으면 `diff`는 검토용으로 `policy.draft.json`을 읽습니다. 입출력 인터페이스가 같아도 와이어 레이아웃은 다를 수 있으므로 레이아웃 차이를 따로 확인하세요.
- `compare`는 두 디렉터리 모두에 승인된 `policy.json`이 있어야 하며, 단건 입력에서 각 플랜을 한 번씩 실행해 `same_result`와 `new - old` Fuel 차이를 출력합니다. 범위 정책(range policy)은 항상 증명을 요구합니다.

호스트에서 스냅샷을 교체하고 카운터를 수집하는 방법은 [라우트·파이프라인·텔레메트리](../routes-and-telemetry/)를 참고하세요.

## 파이프라인 스트림

여러 프레임은 `./brownie pipeline chain.json --stream --input rows.bin --batch-size 64`로 실행합니다. 첫 단계의 바이트 입력이나 스칼라 셀 앞에 4바이트 리틀엔디언 길이를 붙입니다. 단계 중 가장 짧은 시간 제한이 파일 전체에 적용됩니다. 완료된 프레임마다 행 번호, 단계별 이벤트, `failed_stage`(0부터 시작하는 실패 단계, 성공 시 `null`)를 JSON 한 줄로 출력합니다.
