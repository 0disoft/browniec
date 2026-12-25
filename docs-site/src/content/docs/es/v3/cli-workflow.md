---
title: Flujo CLI de brownie
description: Referencia de subcomandos y flujo de creación, preparación, análisis, ejecución y comparación de despliegues en Brownie C 3.70.0 (ABI 5).
---

El lanzador `./brownie` ejecuta el host CLI de confianza para ABI 5 compilado en `build/sdk5/bin/brownie`. Compílalo primero con `python3 -B tools/build-abi5.py`.

## Subcomandos principales

| Comando | Propósito |
| --- | --- |
| `init PROJECT [--template {shipping,checkout,ledger}]` | Crea un proyecto inicial de regla v3 |
| `prepare PROJECT [--require-proof] [--output DIR] [--fuel N] [--generation N] [--deadline-ms N] [--input-bytes N] [--ranges FILE]` | Compila y prepara un directorio de despliegue con límites, cotas y políticas |
| `check PROJECT [--json]` | Compila y verifica estáticamente una regla sin ejecutarla |
| `fmt PROJECT` / `fix PROJECT` | Formatea el código o aplica correcciones seguras en stdout |
| `explain CODE` | Explica un código de diagnóstico |
| `inspect PROJECT [--layouts]` | Inspecciona metadatos compilados o desplazamientos y tipos de layout |
| `analyze PROJECT [--explain] [--input-bytes N] [--ranges FILE]` | Calcula cotas estáticas de Fuel y explica la ruta de costo |
| `run PROJECT --deployment ... --policy ... --run ... --input ...` | Ejecuta una regla aprobada con un JSON escalar o payload binario |
| `pipeline PROJECT --input ... [--stream [--batch-size N]] [--require-proof]` | Ejecuta un pipeline tipado multietapa |
| `stream PROJECT --deployment ... --policy ... --run ... --input ... [--batch-size N]` | Procesa filas enmarcadas en flujo con búfer acotado |
| `diff OLD NEW` | Compara dos directorios preparados (interfaces, layouts, cotas, permisos, revisión y generaciones) |
| `compare OLD NEW --input FILE [--require-proof]` | Ejecuta ambos despliegues aprobados sobre una entrada y muestra resultados y diferencia de Fuel |
| `preflight PREPARED --target typed-worker --json` | Comprobar la compatibilidad del Worker sin autorizar la ejecución |
| `analyze PROJECT --compare-limits BEFORE AFTER` | Comparar límites de entrada, cotas y presupuestos de Fuel |
| `compare OLD NEW --corpus FILE --format jsonl --strict-contract` | Comparar resultados y Fuel en un conjunto de entradas e indicar la compatibilidad estricta de las rutas |
| `tick-record TICK ACTIVE --inputs FILE` | Guardar un caso con entradas explícitas |
| `tick-replay CASE ACTIVE CANDIDATE --inputs FILE --trace` | Localizar la primera diferencia, incluidos los resultados intermedios |
| `tick-replay --suite SUITE ACTIVE CANDIDATE` | Evaluar casos obligatorios y cambios permitidos sin cambiar de sesión |
| `migrate PROJECT` | Migra manifiestos de proyecto antiguos |
| `limits [--json]` | Muestra límites ABI 5 activos e IDs de tipo |

## Flujo habitual de revisión

1. **Crear y comprobar**: `brownie init my-rule --template checkout` y luego `brownie check my-rule --json`.
2. **Analizar cotas de Fuel**: `brownie analyze my-rule --explain` para confirmar `status: "bounded"` e inspeccionar el nodo más costoso.
3. **Preparar despliegue**: `brownie prepare my-rule --output my-rule.prepared`. Revisa `policy.draft.json` y promueve a `policy.json` dentro de tu flujo de confianza.
4. **Comparar antes de publicar**:

```sh
./brownie diff old.prepared new.prepared
./brownie compare old.prepared new.prepared --input records.bin
```

Usa `--corpus orders.jsonl --format jsonl` o `--corpus packets.bin --format framed` en lugar de `--input FILE`. Los paquetes enmarcados llevan un prefijo de longitud little-endian de cuatro bytes. Comprueba `corpus.same_result` tras una salida `0`. El código `3` indica un informe incompleto por entrada vacía, registros inválidos o rechazo del host. Añade `--strict-contract` a `diff` o `compare` para obtener un informe de compatibilidad separado.

- Cuando falta `policy.json`, `diff` lee `policy.draft.json` solo para inspección. Una interfaz idéntica no implica layouts idénticos; revisa las diferencias de layout por separado.
- `compare` exige `policy.json` emitido en ambos directorios; con `--input` ejecuta cada plan una vez e informa `same_result` junto al delta `new - old` de Fuel. Las políticas de rango siempre requieren prueba.

Para cambio de instantáneas y contadores desde el host, consulta [Rutas, pipelines y telemetría](../routes-and-telemetry/).

## Flujos de pipeline

Usa `./brownie pipeline chain.json --stream --input rows.bin --batch-size 64` para múltiples marcos. Cada longitud little-endian de cuatro bytes precede al payload sin procesar o a las celdas escalares de la primera etapa. La fecha límite más corta de las etapas cubre todo el archivo. Cada marco completado produce una línea JSON con su índice, los eventos por etapa y `failed_stage` desde cero (`null` si tiene éxito).
