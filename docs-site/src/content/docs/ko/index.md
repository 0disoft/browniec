---
title: Brownie C
description: Fairy C로 구현 중인 작고 결정적인 임베디드 규칙·바이트 변환 언어와 가상 머신 런타임입니다.
---

Brownie C는 프로그램 안에 끼워 넣어 **작은 규칙 계산이나 바이트 데이터 검사를 안전하게 돌리기 위해 만든 미니 언어와 VM 런타임**입니다. 언어 자체의 컴파일러·검증기·VM이 모두 Fairy C로 작성되고 있습니다.

유지 중인 Linux AMD64용 **개발 SDK 3.70.0(ABI 5)**은 `./brownie`를 사용하며, 격리된 **개발 SDK 4.1.0(ABI 6, Fuel 5)**은 `./brownie4`(`build/sdk6`)를 사용합니다. 최신 공개 태그는 [v3.50.0](https://github.com/0disoft/browniec/tree/v3.50.0)이며, 이전 태그 [v0.42.0](https://github.com/0disoft/browniec/tree/v0.42.0)는 ABI 5 도입 이전 버전입니다.

> **주의**: `v7.7.0` 버전이 나오기 전까지는 중요한 프로젝트에 사용하는 것을 권장하지 않습니다. `v7.0.0`이 릴리스되면 이전의 모든 릴리스와 하위 의존성은 제거됩니다.

## 어디부터 볼까요?

- **Brownie C 3.70.0 (ABI 5, 권장)**: [첫 v3 규칙 실행](./v3/first-rule/) · [v3 언어 가이드](./v3/language-guide/) · [brownie CLI 워크플로](./v3/cli-workflow/) · [라우트·파이프라인·텔레메트리](./v3/routes-and-telemetry/)
- **시작하기**: [소개](./start/introduction/) · [설치와 환경 준비](./start/installation/) · [첫 프로그램 (레거시)](./start/first-program/)
- **문법 배우기 (레거시 `browniec`)**: [변수, 타입, 연산자와 함수](./language/basics/) · [조건문, 반복문, switch](./language/control-flow-and-switch/) · [구조체, Option/Result, ?](./language/structs-and-error-handling/) · [배열, 슬라이스, UTF-8 리터럴](./language/arrays-slices-and-utf8/) · [빌림(ref), 재빌림과 수명](./language/memory-and-resources/)
- **예제 (레거시)**: [공개 CLI 실행 예제](./examples/cli-examples/)
- **런타임·CLI·지원 현황**: [Fuel 사용법, 소진 결과와 한계](./runtime/fuel-and-limits/) · [호스트 연동·격리·임베딩 범위](./runtime/host-isolation-embedding/) · [CLI 사용법과 자주 만나는 오류](./cli/commands-and-errors/) · [현재 지원 범위와 제한 사항](./support/status-and-limits/)

## Fairy C와 어떻게 다른가요?

컴파일러와 가상 머신은 Fairy C로 구현했습니다. v3 규칙은 VM 안에서 Fuel 예산만큼 연산하고 타입이 지정된 결과를 호스트에 돌려줍니다. 규칙은 파일이나 네트워크에 직접 접근할 수 없습니다.
