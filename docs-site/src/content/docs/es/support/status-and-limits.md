---
title: Soporte actual y limitaciones
description: Límites verificados y alcance de plataforma para Brownie C 4.9.0 (ABI 6) y 3.70.0 (ABI 5).
---

Brownie C mantiene límites estrictos de compilación y tiempo de ejecución a propósito para que la evaluación del código huésped siga siendo pequeña y predecible. Esta página recoge los límites de los SDK actuales para Linux AMD64 **Brownie C 4.9.0 (`ABI 6`)** y **Brownie C 3.70.0 (`ABI 5`)**.

> **Referencia verificada**: `2026-12-22` · commit [`b2e7fdd0`](https://github.com/0disoft/browniec/commit/b2e7fdd0) (`ABI 5`) · `2026-12-26` · commit [`1ec96b5a`](https://github.com/0disoft/browniec/commit/1ec96b5a) (`ABI 6`)

> **Advertencia**: No se recomienda usar Brownie C en proyectos críticos antes de `v7.7.0`. Cuando se publique `v7.0.0`, todas las versiones anteriores y sus dependencias descendentes serán eliminadas.

## Brownie C 4.9.0 (`ABI 6`, `Fuel 5`)

El SDK aislado en desarrollo `build/sdk6` incluye `./brownie4`, `libbrownie.so.6`, `libbc6frame.so`, cabeceras C y enlaces Rust sobre Fairy C `v4.43.0` (`fairyc-language/24`). Ejecuta una sola regla por unidad, exige prueba en cada ruta, usa memoria de sesión alineada del llamador y admite límites explícitos `span` y `field` opcional (wire `4`).

La API de políticas en C y la CLI admiten hasta 16 reglas escalares obligatorias. Todas deben terminar antes de publicar el resultado. La denegación tiene prioridad. (`bc_get_policy_v1`, `policy-check`, `policy-run`)

Una sola aprobación vincula los campos validados del paquete y los datos del host al grafo de políticas. (`bc_get_frame_policy_v1`, `brownie.frame-policy/1`)

Las tablas admiten hasta 256 reglas u8. La aprobación del índice verifica todas las entradas distintas de la etiqueta indicada. (`bc_get_tag_table_v1`, `brownie.tag-table/1`)

La API de C para Linux y la CLI permiten sumar registros de 16 bits fragmentados con la regla vectorizada `segments.brc`. (`bc_get_segments_v1`, `--segment-size`)

El perfil de acceso a paquetes comparte las decisiones entre C y Rust en Linux, la referencia escalar y un Worker de Chrome. Cada destino requiere su propia aprobación. (`bc_get_cross_v1`, `brownie.cross/1`)

`policy-review` reproduce dos aprobaciones con los mismos datos de prueba autorizados e indica la primera diferencia sin revelar los valores de entrada.

El formato 5 selecciona packet/1 con profundidad 2, hasta tres elementos y seis bytes por elemento. La versión 2 distingue una secuencia ausente de un valor cero.

El formato 6 (stream) toma prestado el cuerpo completo durante una llamada y guarda la entrada fragmentada en memoria de sesión acotada.

## Brownie C 3.70.0 (`ABI 5`, `brownie.fuel/4`)

El SDK de reglas para Linux AMD64 incluye `./brownie`, `libbrownie.so.5`, enlaces C y Rust, siete archivos de esquema JSON y el modelo de costos `brownie.fuel/4` sobre Fairy C `v4.43.0` (`fairyc-language/24`). Consulta los límites activos con `./brownie limits --json`.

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

## Plataforma y fuera de alcance

- **Linux AMD64**: Entorno principal verificado para `ABI 6` (`4.9.0`, `libbrownie.so.6`, `libbc6frame.so`) y `ABI 5` (`3.70.0`, `libbrownie.so.5`).
- **Fuera de alcance**: JIT, GC, punto flotante (`f32`/`f64`), punteros sin procesar (`ptr`), FFI arbitraria de C, recursión, importaciones e hilos del huésped.
