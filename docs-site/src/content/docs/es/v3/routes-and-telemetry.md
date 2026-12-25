---
title: Rutas, pipelines y telemetría
description: Cambio atómico de instantáneas, reversión re-aprobada, pipelines nativos de 2–8 etapas, flujos reanudables y contadores opcionales en ABI 5 (3.70.0).
---

En hosts nativos que incrustan `libbrownie.so.5` (C o Rust `brownie_embed`), las reglas se gestionan mediante aprobaciones explícitas, generaciones y extensiones opcionales de ABI 5.

## Rutas de instantáneas (`BC5_EXT_ROUTE`)

La extensión ID `7` (versión `1`) expone `bc5_route_v1` en C y `Route` en Rust. Una ruta mantiene:

- una instantánea **activa (active)**,
- como máximo una instantánea **candidata (staged)** y
- una instantánea **anterior (previous)**.

Cada instantánea contiene una regla aprobada o un pipeline completo de `2` a `8` etapas que comparten una misma generación.

1. **Crear** la ruta con planes aprobados y límites de ejecución. Un reemplazo compatible debe mantener idénticos nombres de entrada, orden, IDs escalares y tipo de salida.
2. **Preparar (`stage`)** un candidato contra la generación activa esperada usando una generación nueva mayor que `inspect().latest`. Un candidato pendiente debe publicarse o descartarse explícitamente (descartarlo consume su generación).
3. **Publicar** indicando tanto la generación activa esperada como la del candidato. Las actualizaciones obsoletas o los candidatos revocados devuelven `BC5_DENIED`.
4. **Adquirir una vez por solicitud o lote** antes de ejecutar y liberar al terminar. Las instantáneas adquiridas mantienen su generación original aunque se publique una nueva, mientras que la revocación sigue aplicando. El mutex de la ruta nunca se mantiene durante la ejecución.
5. **Revertir mediante nueva aprobación.** La reversión exige nuevas aprobaciones para las etapas previas en orden, con sus digests originales y una generación nueva; nunca reactiva un plan revocado ni reutiliza un plan obsoleto.

El historial de rutas, las aprobaciones y las revocaciones residen en memoria del proceso: persiste los máximos de generación, los bytes del código y las decisiones de aprobación en el host.

```rust
use brownie_embed::Route;

let route = Route::create(&[(&first, limits)])?;
let in_flight = route.acquire()?;
route.stage(1, &[(&replacement, limits)])?;
route.publish(1, 2)?;
let current = route.acquire()?;
```

## Pipelines nativos y flujos reanudables

- Los **pipelines** conectan de `2` a `8` reglas aprobadas en secuencia (el constructor público exige al menos dos etapas).
- Los **flujos enmarcados** decodifican filas con búfer acotado, salida reanudable, fechas límite compartidas opcionales entre lotes y reutilización de espacios de trabajo del llamador (hasta `4,096` filas por lote).

## Contadores de ejecución opcionales (`BC5_EXT_TELEMETRY`)

La extensión ID `8` (versión `1`) expone `bc5_telemetry_v1` en C y `Plan::enable_telemetry`, `Plan::counters`, `Pipeline::enable_stage_telemetry` y `Pipeline::stage_counters` en Rust.

- Se habilita por plan o etapa de instantánea; volver a habilitar conserva los conteos.
- Registra desenlaces (retornos, fallos, trampas, fechas límite, revocaciones y rechazos) y sumas de Fuel de eventos de VM completados que entran al despacho.
- Nunca almacena valores de entrada ni de salida.
- Cuando está desactivado, solo comprueba un puntero sin realizar bloqueo de contadores.

## Comparación muestreada (`BC5_EXT_SHADOW`)

Adquiere juntas las generaciones activa y candidata mediante la extensión `11` (versión `1`) o `Route::shadow` en Rust. Usa una sesión por trabajador para una solicitud o lote acotado. La devolución de llamada recibe primero el resultado activo y devuelve `0` para omitir o una fecha límite positiva en milisegundos para la candidata. El trabajador ejecuta la candidata de forma síncrona tras la entrega; la entrada debe permanecer válida y sin cambios hasta que regrese la llamada.

Lee los conteos del par (coinciden, difieren, incomparables, omitidos), los cambios en la primera etapa de fallo y el tiempo de CPU de la candidata. El informe no guarda cargas útiles. Publicar o descartar deja fijadas las instantáneas adquiridas, mientras que la revocación sigue aplicando. Usa `Route::publish_shadow` para publicar explícitamente el mismo par preparado; los pares obsoletos o ajenos se rechazan. No hay muestreo activo en la ruta de ejecución normal.
