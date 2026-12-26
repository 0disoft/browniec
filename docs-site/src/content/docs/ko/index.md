---
title: Brownie C
description: Fairy C로 구현한 작고 결정적인 임베디드 규칙·바이트 변환 언어와 제한된 가상 머신 런타임입니다.
---

Brownie C(`.brc`)는 프로그램 안에 끼워 넣어 **작은 규칙 계산이나 바이트 데이터 검사를 안전하게 실행하는 임베디드 언어와 제한된 VM 런타임**입니다. 실행 전 정적 검사를 거치며, 가비지 컬렉션·부동소수점 연산·임의 외부 입출력 없이 명시적 Fuel 예산 안에서 동작합니다.

현재 Linux AMD64 개발용 SDK는 `./brownie4` 기반 **Brownie C 4.6.0(`ABI 6`, `Fuel 5`)**과 `./brownie` 기반 **Brownie C 3.70.0(`ABI 5`, `brownie.fuel/4`)**입니다.

> **주의**: `v7.7.0` 버전이 나오기 전까지는 중요한 프로젝트에 사용하는 것을 권장하지 않습니다. `v7.0.0`이 릴리스되면 이전의 모든 릴리스와 하위 의존성은 제거됩니다.

## 어디부터 볼까요?

- **시작**: [소개](./start/introduction/) · [설치와 환경 준비](./start/installation/)
- **Brownie C 3.70.0 (`ABI 5`)**: [첫 규칙 실행](./v3/first-rule/) · [언어 가이드](./v3/language-guide/) · [brownie CLI 워크플로](./v3/cli-workflow/) · [라우트·파이프라인·텔레메트리](./v3/routes-and-telemetry/)
- **런타임·지원 현황**: [호스트 연동·임베딩 (`ABI 6`·`ABI 5`)](./runtime/host-isolation-embedding/) · [지원 범위와 제한](./support/status-and-limits/)

## Fairy C와 어떻게 다른가요?

Brownie C는 **Fairy C**로 구현돼 있지만, 규칙 코드를 독립 네이티브 실행 파일로 컴파일하거나 임의의 C 함수를 호출하지 않습니다. 메모리 안에서 컴파일해 호스트 승인과 Fuel 한도가 적용되는 제한된 VM에서 실행합니다.
