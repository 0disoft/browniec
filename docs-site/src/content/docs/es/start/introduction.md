---
title: Introducción
description: Por qué existe Brownie C, qué sintaxis comparte con Fairy C y qué funciona hoy en la CLI pública.
---

A veces una aplicación necesita evaluar una regla pequeña o validar unos bytes sin permitir que ese código toque archivos, abra sockets ni se quede atascado en un bucle infinito.

Brownie C es un **lenguaje embebido de reglas y transformación de bytes + VM acotada** construido en Fairy C precisamente para ese tipo de evaluación contenida.

## SDK de reglas actual frente a la CLI heredada

El SDK conservado **Brownie C 3.70.0 (`ABI 5`)** para Linux AMD64 (`./brownie`, `libbrownie.so.5`) integra el compilador, el verificador y la VM acotada con enlaces C y Rust, sintaxis de reglas v3, layouts empaquetados, pipelines nativos, flujos reanudables y rutas de instantáneas. El SDK aislado en desarrollo **4.1.0 (`ABI 6`, `Fuel 5`)** (`./brownie4`, `build/sdk6`) exige prueba en cada ruta y añade límites explícitos `span`/`field`. Empieza por [Primera regla v3](../../v3/first-rule/) para ABI 5.

La CLI heredada `browniec` (`0.73`) sigue documentada para archivos `.brc` individuales (hasta `4,096` bytes UTF-8) y proyectos (`16` fuentes por defecto, `32` con `--project-32`), con aislamiento AppContainer/Job en Windows, trabajadores seccomp para reglas de bytes en Linux y paquetes del SDK de C revisión 2.

## Ejemplos y límites de la CLI heredada

La sintaxis, los comandos y los límites siguientes corresponden a `browniec` 0.73 (ABI 2) para proyectos existentes.

- **Sintaxis familiar similar a Fairy C**: Usa `let`/`var`, `if`/`switch`, `for`/`while`, `struct` simples y `Option`/`Result`.
- **Restringido a propósito**: Quedan excluidos los punteros sin procesar (`ptr`), la FFI arbitraria con C, los tipos `resource` de usuario, los números de punto flotante, los hilos y el recolector de basura (GC).
- **Aritmética verificada y medición con `--fuel`**: El desbordamiento de enteros, la división por cero y los accesos fuera de rango en arrays se detienen limpiamente, mientras que `--fuel` limita el total de operaciones de la VM.
- **Retorno de datos, no código de salida del sistema operativo**: Devolver `77` desde `fn i32 main()` informa `return_i32=77` manteniendo el código de salida del proceso CLI en `0`.

## ¿En qué se diferencia de Lua o Python?

Aunque Lua y Python también se utilizan para ejecutar scripts embebidos dentro de un programa anfitrión, Brownie C apuesta por un enfoque muy distinto:

- **Comprobación estática antes de ejecutar**: Lua y Python validan tipos dinámicamente en tiempo de ejecución, mientras que Brownie C rechaza mezclas implícitas de enteros, casos faltantes en `switch` y conflictos de préstamos `ref`/`ref mut` antes de arrancar la VM.
- **Sin GC, sin flotantes ni E/S ambiental**: Los lenguajes de scripting generales incluyen recolector de basura, aritmética de punto flotante y módulos del sistema operativo; Brownie C los omite para que las reglas sobre enteros y bytes sean deterministas.
- **Medición de Fuel integrada**: En lugar de montar hooks o temporizadores externos para cortar bucles infinitos, la VM de Brownie C descuenta `--fuel` en cada operación y se detiene limpiamente al agotarse el presupuesto (recordando que Fuel es un contador de operaciones, no un timeout de reloj ni un sandbox del SO).
- **Alcance y madurez**: Lua y Python cuentan con ecosistemas maduros y amplias bibliotecas, mientras que Brownie C es hoy una implementación temprana centrada en archivos `.brc` individuales (de hasta 4096 bytes), con aislamiento escalar de un solo archivo en Windows.
