---
title: Brownie C
description: Un lenguaje embebido de reglas y transformación de bytes con una VM acotada, implementado en Fairy C.
tableOfContents: false
---

<div class="overview">

Ejecuta reglas y valida paquetes binarios en tu aplicación. Brownie C comprueba el código antes de ejecutarlo y limita las operaciones con un presupuesto de Fuel.

[Instalar Brownie C](./start/installation/) [Introducción](./start/introduction/)

</div>

> **Advertencia**: No se recomienda usar Brownie C en proyectos críticos antes de `v7.7.0`. Cuando se publique `v7.0.0`, todas las versiones anteriores y sus dependencias descendentes serán eliminadas.

## SDK de desarrollo para Linux AMD64

| Brownie C | Comando | Fuel | Primeros pasos |
| --- | --- | --- | --- |
| **4.9.0** · ABI 6 | `./brownie4` | `Fuel 5` | [Integración](./runtime/host-isolation-embedding/) |
| **3.70.0** · ABI 5 | `./brownie` | `brownie.fuel/4` | [Primera regla](./v3/first-rule/) |

[Soporte y límites](./support/status-and-limits/)

## Escribir reglas para 3.70.0

- [Guía del lenguaje](./v3/language-guide/)
- [Flujo CLI de brownie](./v3/cli-workflow/)
- [Rutas, pipelines y telemetría](./v3/routes-and-telemetry/)

## En qué se diferencia de Fairy C

Brownie C está implementado en **Fairy C**, pero las reglas no se compilan a ejecutables nativos independientes ni llaman a funciones arbitrarias de C. Se compilan en memoria y se ejecutan dentro de una VM acotada con aprobaciones explícitas del host y límites de Fuel.

Los archivos de reglas usan la extensión `.brc`. La VM no ofrece recolección de basura, aritmética de coma flotante ni E/S ambiental.
