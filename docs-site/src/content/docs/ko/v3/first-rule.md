---
title: 첫 v3 규칙 실행
description: Brownie C 3.59.0(ABI 5) SDK를 빌드하고 check, analyze, limits 명령으로 v3 규칙을 확인합니다.
---

Brownie C 3.59.0(`ABI 5`)은 `module main;`과 세미콜론 없이 작성하는 v3 규칙 문법(`rule 이름(...): 타입 { ... }`)을 사용합니다. 먼저 [설치와 환경 준비](../../start/installation/)를 따라 Linux AMD64 SDK를 빌드해 주세요.

## 1. 스칼라 규칙 검사 (`examples/v3/checkout.brc`)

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

실행하지 않고 컴파일과 정적 검증만 수행합니다.

```sh
./brownie check examples/v3/checkout.brc
```

결과 JSON에는 규칙 이름, `deployment_digest`, 명령어/함수 수, 입력 순서와 타입(`subtotal`, `member`, `coupon`), 출력 타입(`i64`)이 출력됩니다.

## 2. 패킹 레이아웃과 Fuel 상한 확인 (`examples/v3/ledger.brc`)

`examples/v3/ledger.brc`는 빅엔디언·리틀엔디언 필드(`Header`, `Item`)와 mod-251 체크섬을 검사하는 바이너리 패킷 규칙입니다.

```sh
./brownie inspect examples/v3/ledger.brc --layouts
./brownie analyze examples/v3/ledger.brc --explain
```

- `inspect --layouts`: 각 필드의 오프셋, 바이트 크기, 와이어 인코딩(`u16be`, `u8`, `u16le`)을 출력합니다.
- `analyze --explain`: `status: "bounded"`, 기본 입력 크기(`1,048,576`바이트) 기준 `fuel_upper`(`32806`), 루프/집계 횟수, 비용이 가장 큰 노드를 출력합니다.

## 3. 현재 SDK 제한 조회

```sh
./brownie limits --json
```

`brownie.limits/1` 스키마로 `abi: 5`, `cost_model: "brownie.fuel/4"`, 언어·실행 상한, `batch_rows: 4096`, 스칼라/뷰 타입 ID를 반환합니다.

## 다음 단계

- 문법과 패킹 레코드 규칙은 [v3 언어 가이드](../language-guide/)에서 확인하세요.
- 배포 준비·실행·비교 흐름은 [brownie CLI 워크플로](../cli-workflow/)에서 다룹니다.
