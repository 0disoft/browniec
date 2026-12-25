---
title: Introducción
description: Por qué existe Brownie C, qué ofrecen los SDK actuales ABI 6 y ABI 5 y en qué se diferencia de Lua y Python.
---

A veces una aplicación necesita evaluar una regla pequeña o validar bytes sin permitir que ese código toque archivos, abra sockets ni entre en un bucle infinito.

Brownie C es un **lenguaje embebido de reglas y transformación de bytes + VM acotada** construido en Fairy C para ese tipo de evaluación contenida.

## SDK actuales

- **Brownie C 4.2.0 (`ABI 6`, `Fuel 5`)**: SDK aislado para Linux AMD64 de una regla por unidad (`./brownie4`, `build/sdk6`, `libbrownie.so.6`, `libbc6frame.so`) que exporta únicamente `bc_get_api_v6`. Exige prueba en cada ruta y admite límites explícitos `span` y `field` opcional (wire `4`).
- **Brownie C 3.70.0 (`ABI 5`, `brownie.fuel/4`)**: SDK de autoría y reglas múltiples para Linux AMD64 (`./brownie`, `libbrownie.so.5`) con enlaces C y Rust, layouts empaquetados, análisis estático de Fuel, pipelines de `2`–`8` etapas, flujos reanudables, rutas de instantáneas y contadores opcionales. Empieza por [Primera regla](../../v3/first-rule/).

## ¿En qué se diferencia de Lua y Python?

Aunque también permiten incrustar lógica en una aplicación anfitriona, Brownie C aplica criterios distintos:

- **Comprobación estática previa**: rechaza errores de tipos, layouts inválidos, recursión y bucles sin cota antes de ejecutar.
- **Sin GC, sin coma flotante ni E/S ambiental**: omite el recolector de basura, la coma flotante y los módulos del sistema para mantener deterministas las reglas de enteros y bytes.
- **Fuel integrado y cotas estáticas**: cada operación descuenta Fuel y el análisis estático calcula cotas estructurales antes de ejecutar (Fuel mide operaciones, no tiempo de reloj ni aislamiento del SO).
- **Alcance acotado**: Lua y Python cubren ecosistemas generales; Brownie C se centra en reglas pequeñas y revisadas y validación de registros binarios dentro de un host de confianza.
