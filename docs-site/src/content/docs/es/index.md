---
title: Brownie C
description: Un lenguaje embebido de reglas y transformación de bytes con una VM acotada, implementado en Fairy C.
---

Brownie C (`.brc`) es un pequeño **lenguaje embebido de reglas y transformación de bytes junto con una VM acotada**, implementado en Fairy C. Cada programa se verifica estáticamente antes de ejecutarse y corre bajo un presupuesto explícito de Fuel, sin recolector de basura, coma flotante ni E/S ambiental.

Los SDK de desarrollo actuales para Linux AMD64 son **Brownie C 4.8.0 (`ABI 6`, `Fuel 5`)** mediante `./brownie4` y **Brownie C 3.70.0 (`ABI 5`, `brownie.fuel/4`)** mediante `./brownie`.

> **Advertencia**: No se recomienda usar Brownie C en proyectos críticos antes de `v7.7.0`. Cuando se publique `v7.0.0`, todas las versiones anteriores y sus dependencias descendentes serán eliminadas.

## Por dónde empezar

- **Comenzar**: [Introducción](./start/introduction/) · [Instalación y configuración](./start/installation/)
- **Brownie C 3.70.0 (`ABI 5`)**: [Primera regla](./v3/first-rule/) · [Guía del lenguaje](./v3/language-guide/) · [Flujo CLI de brownie](./v3/cli-workflow/) · [Rutas, pipelines y telemetría](./v3/routes-and-telemetry/)
- **Runtime y soporte**: [Integración e incrustación (`ABI 6` y `ABI 5`)](./runtime/host-isolation-embedding/) · [Soporte y limitaciones](./support/status-and-limits/)

## En qué se diferencia de Fairy C

Brownie C está implementado en **Fairy C**, pero las reglas no se compilan a ejecutables nativos independientes ni llaman a funciones arbitrarias de C. Se compilan en memoria y se ejecutan dentro de una VM acotada con aprobaciones explícitas del host y límites de Fuel.
