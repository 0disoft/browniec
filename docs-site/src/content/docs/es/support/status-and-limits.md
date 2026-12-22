---
title: Soporte actual y limitaciones
description: Límites verificados del SDK de reglas Brownie C 3.69.0 (ABI 5), topes de la CLI heredada browniec, estado por plataforma y funciones fuera de alcance.
---

Brownie C mantiene límites estrictos de compilación y tiempo de ejecución a propósito para que la evaluación del código huésped siga siendo pequeña y predecible. Esta página recoge tanto los límites del SDK de reglas actual **Brownie C 3.69.0 (`ABI 5`)** como los de la CLI heredada `browniec` (`0.73`).

> **Referencia verificada**: `2026-12-21` · commit [`11f8dc08`](https://github.com/0disoft/browniec/commit/11f8dc08)

> **Advertencia**: No se recomienda usar Brownie C en proyectos críticos antes de `v7.7.0`. Cuando se publique `v7.0.0`, todas las versiones anteriores y sus dependencias descendentes serán eliminadas.

## Línea actual: Brownie C 3.69.0 (`ABI 5`)

El SDK de reglas para Linux AMD64 incluye `./brownie`, `libbrownie.so.5`, enlaces para C y Rust, siete archivos de esquema JSON y el modelo de costos `brownie.fuel/4`. Se compila con la cadena de herramientas fijada de Fairy C `v3.30.0` para Linux (`toolchain.json`). Consulta los límites activos con `./brownie limits --json`.

| Elemento | Límite ABI 5 |
| --- | --- |
| Tamaño del código fuente | `65,536` bytes UTF-8 |
| Funciones | `128` |
| Parámetros por regla | `8` |
| Enlaces locales | `512` |
| Elementos de array | `1,024` |
| Instrucciones de VM | `4,096` |
| Layouts empaquetados / campos | `64` layouts, `512` campos |
| Bytes de entrada | `1,048,576` bytes |
| Filas por lote ordenado | `4,096` filas por llamada |
| Presupuesto de Fuel | `16,000,000` |
| Fecha límite (deadline) | `60,000` ms |

## Capacidades de la CLI heredada (`browniec` 0.73 / `ABI 2`)

El manifiesto raíz `fairy.toml`, los ejemplos antiguos (`examples/*.brc`) y la CLI `browniec` permanecen en la línea independiente `brownie.safe/0.3` / `0.73`.

| Elemento | Límite heredado |
| --- | --- |
| Entrada de código fuente | `1` archivo `.brc` en UTF-8 de hasta `4,096` bytes (`1,024` tokens); los proyectos admiten `16` fuentes por defecto (`32` con `--project-32`) dentro del mismo presupuesto de `4,096` bytes |
| Punto de entrada | `fn i32 main()` (`run`), `fn i32 evaluate(i32)` (`eval-i32`), o reglas de bytes con `--input` / `--stdin` |
| Funciones e IR | `16` funciones, `128` registros globales, `256` instrucciones |
| Marcos de llamada | `32` marcos anidados |
| Arrays y structs | `16` sitios de agregados, hasta `4,096` elementos por array, arena de `64 KiB` |
| Presupuesto de Fuel | Predeterminado `256`, máximo `16,000,000` |

## Estado de plataformas y características

- **Linux AMD64**: Entorno principal del SDK de reglas `3.69.0` (`ABI 5`, `libbrownie.so.5`, enlaces C y Rust, Fairy C `v3.30.0`). La CLI heredada `browniec` también admite reglas de bytes de un solo archivo bajo aislamiento seccomp (`--isolated`).
- **Windows 11 x64 (`MSVC`)**: Compatible con la CLI heredada `browniec` (incluidos trabajadores `--isolated` con AppContainer/Job) y paquetes del SDK de C revisión 2.
- **SDK de Linux anteriores**: `ABI 4` (`2.5.0`) y `ABI 3` (`1.59.0`) siguen documentados para reversión y despliegues existentes.
- **Fuera de alcance**: JIT, GC, punto flotante (`f32`/`f64`), punteros sin procesar (`ptr`), FFI arbitraria de C e hilos del huésped.
- Los Workers experimentales del navegador admiten lotes tipados y valores enteros de 64 bits. Las políticas de rangos del Worker admiten `i32`, `i64` y `u64`. La reproducción nativa no verifica la ejecución en el navegador.
