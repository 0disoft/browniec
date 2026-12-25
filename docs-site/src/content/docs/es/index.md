---
title: Brownie C
description: Un lenguaje embebido de reglas y transformación de bytes con una VM acotada, implementado en Fairy C.
---

Brownie C es un pequeño **lenguaje embebido de reglas y transformación de bytes junto con una máquina virtual (VM) acotada**, implementado en Fairy C.

El **SDK en desarrollo conservado 3.70.0 (ABI 5)** usa `./brownie` en Linux AMD64, y el **SDK en desarrollo aislado 4.1.0 (ABI 6, Fuel 5)** usa `./brownie4` (`build/sdk6`). La etiqueta pública más reciente es [v3.50.0](https://github.com/0disoft/browniec/tree/v3.50.0); la etiqueta anterior [v0.42.0](https://github.com/0disoft/browniec/tree/v0.42.0) es anterior a la ABI 5.

> **Advertencia**: No se recomienda usar Brownie C en proyectos críticos antes de `v7.7.0`. Cuando se publique `v7.0.0`, todas las versiones anteriores y sus dependencias descendentes serán eliminadas.

## Por dónde empezar

- **Brownie C 3.70.0 (ABI 5, recomendado)**: [Primera regla v3](./v3/first-rule/) · [Guía del lenguaje v3](./v3/language-guide/) · [Flujo CLI de brownie](./v3/cli-workflow/) · [Rutas, pipelines y telemetría](./v3/routes-and-telemetry/)
- **Primeros pasos**: [Introducción](./start/introduction/) · [Instalación y configuración](./start/installation/) · [Primer programa (heredado)](./start/first-program/)
- **Aprende el lenguaje (`browniec` heredado)**: [Variables, tipos y funciones](./language/basics/) · [Control de flujo y switch](./language/control-flow-and-switch/) · [Structs, Option/Result y ?](./language/structs-and-error-handling/) · [Arrays, slices y UTF-8](./language/arrays-slices-and-utf8/) · [Préstamos, représtamos y tiempos de vida](./language/memory-and-resources/)
- **Ejemplos (heredado)**: [Ejemplos de la CLI pública](./examples/cli-examples/)
- **Runtime, CLI y estado**: [Fuel y límites de ejecución](./runtime/fuel-and-limits/) · [Integración con el host, aislamiento e incrustación](./runtime/host-isolation-embedding/) · [Uso de la CLI y errores frecuentes](./cli/commands-and-errors/) · [Soporte actual y limitaciones](./support/status-and-limits/)

## En qué se diferencia de Fairy C

El compilador y la máquina virtual están escritos en Fairy C. Las reglas v3 se ejecutan en la máquina virtual con un presupuesto de Fuel y devuelven un resultado tipado al anfitrión. No tienen acceso directo a archivos ni a la red.
