---
title: Integración con el host, aislamiento e incrustación
description: Incrustación actual ABI 5 (3.70.0) en C y Rust, rutas de instantáneas, contadores opcionales, SDK ABI 3/4 anteriores y aislamiento en la CLI heredada browniec.
---

## Incrustación actual: Brownie C 3.70.0 (`ABI 5`)

Antes de cambiar el SDK, revisa el informe de reproducción y los manifiestos de ambos paquetes. Abre un proceso nuevo, aprueba las reglas y ejecuta un tick representativo antes de dirigir nuevas solicitudes al proceso. La reversión también requiere una sesión nueva. Consulta `docs/engineering/abi5-bundles.md` en el repositorio.

El SDK de reglas para Linux AMD64 empaqueta el compilador Fairy C, el verificador estructural y la VM acotada dentro de `libbrownie.so.5`, con enlaces para C y Rust (`brownie_embed`). La compilación de reglas ocurre en memoria sin invocar un compilador del sistema.

- **Planes preparados y lotes ordenados.** Compila y aprueba cada plan una vez, reutiliza espacios de trabajo de VM y búferes de lote propiedad del llamador y evalúa hasta `4,096` filas por llamada.
- **Pipelines nativos y flujos reanudables.** Compone de `2` a `8` reglas aprobadas en pipelines tipados y procesa flujos enmarcados con búfer acotado y fechas límite compartidas opcionales.
- **Rutas de instantáneas y reversión (`BC5_EXT_ROUTE`).** Usa `bc5_route_v1` (o `Route` en Rust) para mantener una instantánea activa, preparar un candidato contra la generación esperada, publicar atómicamente y revertir solo con nuevas aprobaciones para las etapas previas. Las instantáneas ya adquiridas conservan su generación hasta liberarse, aunque la revocación sigue aplicando.
- **Contadores de ejecución opcionales (`BC5_EXT_TELEMETRY`).** Activa `bc5_telemetry_v1` por plan o etapa de pipeline para contabilizar resultados y Fuel total de eventos de VM completados sin registrar valores de entrada ni de salida. Cuando está desactivado, no realiza bloqueo de contadores.
- **SDK de Linux anteriores.** `ABI 4` (`2.5.0`) y `ABI 3` (`1.59.0`) siguen disponibles bajo prefijos separados para reversión y despliegues existentes.

## SDK en desarrollo aislado: Brownie C 4.1.0 (`ABI 6`)

`build/sdk6` exporta únicamente `bc_get_api_v6` (`libbrownie.so.6` y `libbc6frame.so`) junto con la CLI `./brownie4` (`migrate`, `run`, `--version`). Enlaza una copia privada del motor escalar Fairy C `v4.38.0` (`fairyc-language/24`), exige prueba `Fuel 5` en cada ruta, ejecuta una sola regla por unidad con memoria de sesión alineada propiedad del llamador y añade límites explícitos `span` y `field` opcional (wire 4). Consulta `docs/embedding/abi6.md` en el repositorio.

## CLI heredada `browniec` y ABI de C revisión 2

- **Proyectos y E/S.** `check/run --project FILE` admite `16` fuentes por defecto y `32` con `--project-32` dentro del presupuesto de `4,096` bytes. Las reglas de bytes aceptan un archivo o stdin; una ejecución configurada puede publicar la salida autorizada por su política.
- **Llamadas al host.** Un catálogo explícito y sus permisos rigen las solicitudes tipadas. La CLI admite archivos de respuestas y adaptadores de proceso en Windows.
- **Aislamiento del sistema.** Windows usa trabajadores AppContainer/Job. Linux usa un trabajador seccomp para una regla de bytes de un solo archivo con `--input FILE` o `--stdin`. Si falla la preparación, la CLI devuelve `unavailable` (código `4`).
- **SDK de C (revisión 2).** Windows y Linux AMD64 admiten la revisión 2 de la ABI con `brownie.h`. El hilo propietario del Engine compila, avanza, responde, cancela y libera sus recursos dentro del proceso anfitrión.
