---
title: Guía del lenguaje v3
description: Referencia compacta de la sintaxis, tipos, manejo de errores, layouts empaquetados y agregaciones de campos en Brownie C 3.53.0 (ABI 5).
---

Brownie C v3 está diseñado para evaluación acotada de reglas e inspección de registros binarios, separado de la sintaxis heredada `browniec` (`module main;`).

## Estructura del archivo y restricciones

- Escribe código fuente UTF-8 con identificadores ASCII.
- Declara primero los bloques `layout`, después las funciones auxiliares y al final **exactamente una `rule`**.
- Una auxiliar solo puede llamar a auxiliares anteriores. **No se permiten recursión, importaciones, efectos implícitos del host, punto y coma ni sombreado de variables.**
- Termina cada sentencia con salto de línea o llave de cierre. Toda ruta debe finalizar en `return` o `fail`.

## Enlaces y tipos

- Enlace inmutable: `x := expr`
- Enlace mutable: `var x: i64 = 0`
- Tipos escalares de `./brownie limits --json`: `bool`, `i8`, `i16`, `i32`, `i64`, `u8`, `u16`, `u32`, `u64`, `index` (tipo sin signo de 64 bits para índices y rangos).
- Vista de entrada: `bytes` (exclusiva de la `rule` de entrada).
- Los enteros sin contexto toman `i32` por defecto. La aritmética lanza trampa ante desbordamiento; usa conversión explícita de ampliación o `narrow[T]` verificado.

## Control de flujo y errores

- Los bucles `while` exigen un límite literal positivo.
- `match` evalúa variantes en orden `some`/`none` u `ok`/`err`. Solo las auxiliares pueden devolver variantes; usa `try` con tipos de fallo coincidentes.
- Una regla devuelve un escalar o termina explícitamente con `fail NombreRazon`.

## Slices, layouts empaquetados y agregaciones

- Pasa arreglos locales a auxiliares de slice, o añade `edit` tanto en la declaración como en la llamada para mutarlos. Las vistas nunca escapan.
- Los campos empaquetados mayores de 1 byte requieren endianness explícita (`le` o `be`), por ejemplo `u16be` o `u16le`.
- Lee un registro completo con `header := read[Header](packet, 0)`. Los registros parciales finales generan trampa antes de iterar; comprueba la longitud antes si necesitas un `fail` con nombre.
- Un `span` representa la entrada `bytes` o un subrango semiabierto (`packet[start..end]`).
- `find` devuelve la longitud del `span` si no hay coincidencia; `min` y `max` lanzan trampa en rangos vacíos.
- Agrega campos enteros proyectados (8, 16 o 32 bits en un layout de 1–64 bytes) con `records[P](span).field` en `sum(i64, ...)`, `min`, `max`, `count` y `find`. `find` proyectado devuelve el índice relativo de registro (o el total si no coincide) y los registros parciales lanzan trampa incluso tras una coincidencia temprana.

## Formato y diagnósticos

Ejecuta `./brownie fmt` o `./brownie fix` y revisa la salida estándar antes de guardar en un archivo nuevo. Usa `./brownie explain E1204` para consultar diagnósticos. Cualquier cambio en los bytes del código produce un nuevo digest y requiere nueva aprobación.
