---
title: Integración con el host, aislamiento e incrustación
description: Distingue qué ejecuta hoy la CLI pública, qué vive en el código interno de Engine y qué sigue planificado.
---

- **Proyectos y E/S.** `check/run --project FILE` admite 16 fuentes por defecto y 32 con `--project-32`. Las reglas de bytes aceptan un archivo o stdin; una ejecución configurada puede publicar la salida autorizada por su política.
- **Llamadas al host.** Un catálogo explícito y sus permisos rigen las solicitudes tipadas. La CLI admite archivos de respuestas y adaptadores de proceso en Windows.
- **Aislamiento del sistema.** Windows usa AppContainer. Linux usa seccomp para una regla de bytes de un solo archivo con `--input FILE` o `--stdin`. Si falla la preparación, la CLI devuelve `unavailable` (código `4`).
- **SDK de C.** Windows y Linux AMD64 admiten la revisión 2 de la ABI con `brownie.h`. El hilo propietario del Engine compila, avanza, responde, cancela y libera sus recursos. El SDK se ejecuta dentro del proceso anfitrión.
