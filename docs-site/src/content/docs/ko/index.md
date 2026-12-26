---
title: Brownie C
description: Fairy C로 구현한 작고 결정적인 임베디드 규칙·바이트 변환 언어와 제한된 가상 머신 런타임입니다.
tableOfContents: false
---

<div class="overview">

앱에서 규칙을 실행하고 바이너리 패킷을 검사하세요. 실행 전에 코드를 검증하고 Fuel 예산으로 연산량을 제한합니다.

[설치하기](./start/installation/) [언어 소개](./start/introduction/)

</div>

> **주의**: `v7.7.0` 버전이 나오기 전까지는 중요한 프로젝트에 사용하지 마세요. `v7.0.0`이 릴리스되면 이전의 모든 릴리스와 하위 의존성은 제거됩니다.

## Linux AMD64 개발용 SDK

| Brownie C | 실행 명령 | Fuel | 시작 문서 |
| --- | --- | --- | --- |
| **4.9.0** · ABI 6 | `./brownie4` | `Fuel 5` | [호스트 연동](./runtime/host-isolation-embedding/) |
| **3.70.0** · ABI 5 | `./brownie` | `brownie.fuel/4` | [첫 규칙 실행](./v3/first-rule/) |

[지원 범위와 제한](./support/status-and-limits/)

## 3.70.0 규칙 작성 가이드

- [언어 가이드](./v3/language-guide/)
- [brownie CLI 워크플로](./v3/cli-workflow/)
- [라우트·파이프라인·텔레메트리](./v3/routes-and-telemetry/)

## Fairy C와 어떻게 다른가요?

Brownie C는 **Fairy C**로 구현돼 있지만, 규칙 코드를 독립 네이티브 실행 파일로 컴파일하거나 임의의 C 함수를 호출하지 않습니다. 메모리 안에서 컴파일해 호스트 승인과 Fuel 한도가 적용되는 제한된 VM에서 실행합니다.

규칙 파일의 확장자는 `.brc`입니다. VM은 가비지 컬렉션, 부동소수점 연산, 임의의 외부 입출력을 지원하지 않습니다.
