---
title: Integración e incrustación
description: Incrustación nativa en C y Rust para Brownie C 4.9.0 (ABI 6) y 3.70.0 (ABI 5).
---

## SDK en desarrollo aislado: Brownie C 4.9.0 (`ABI 6`)

`build/sdk6` exporta `bc_get_api_v6` (`libbrownie.so.6` y `libbc6frame.so`) junto con la CLI `./brownie4` (`migrate`, `run`, `--version`). Enlaza una copia privada del motor escalar Fairy C `v4.43.0` (`fairyc-language/24`), exige prueba `Fuel 5` en cada ruta, ejecuta una sola regla por unidad con memoria de sesión alineada propiedad del llamador y añade límites explícitos `span` y `field` opcional (wire `4`). Consulta `docs/embedding/abi6.md` en el repositorio.

La API de políticas en C y la CLI admiten hasta 16 reglas escalares obligatorias. Todas deben terminar antes de publicar el resultado. La denegación tiene prioridad. (`bc_get_policy_v1`, `policy-check`, `policy-run`)

Una sola aprobación vincula los campos validados del paquete y los datos del host al grafo de políticas. (`bc_get_frame_policy_v1`, `brownie.frame-policy/1`)

Las tablas admiten hasta 256 reglas u8. La aprobación del índice verifica todas las entradas distintas de la etiqueta indicada. (`bc_get_tag_table_v1`, `brownie.tag-table/1`)

La API de C para Linux y la CLI permiten sumar registros de 16 bits fragmentados con la regla vectorizada `segments.brc`. (`bc_get_segments_v1`, `--segment-size`)

El perfil de acceso a paquetes comparte las decisiones entre C y Rust en Linux, la referencia escalar y un Worker de Chrome. Cada destino requiere su propia aprobación. (`bc_get_cross_v1`, `brownie.cross/1`)

`policy-review` reproduce dos aprobaciones con los mismos datos de prueba autorizados e indica la primera diferencia sin revelar los valores de entrada.

## SDK de autoría y reglas múltiples: Brownie C 3.70.0 (`ABI 5`)

Antes de cambiar el SDK, revisa el informe de reproducción y los manifiestos de ambos paquetes. Abre un proceso nuevo, aprueba las reglas y ejecuta un tick representativo antes de dirigir nuevas solicitudes al proceso. La reversión también requiere una sesión nueva. Consulta `docs/engineering/abi5-bundles.md` en el repositorio.

El SDK de reglas para Linux AMD64 empaqueta el compilador Fairy C, el verificador estructural y la VM acotada dentro de `libbrownie.so.5`, con enlaces para C y Rust (`brownie_embed`). La compilación de reglas ocurre en memoria sin invocar un compilador del sistema.

- **Planes preparados y lotes ordenados.** Compila y aprueba cada plan una vez, reutiliza espacios de trabajo de VM y búferes de lote propiedad del llamador y evalúa hasta `4,096` filas por llamada.
- **Pipelines nativos y flujos reanudables.** Compone de `2` a `8` reglas aprobadas en pipelines tipados y procesa flujos enmarcados con búfer acotado y fechas límite compartidas opcionales.
- **Rutas de instantáneas y reversión (`BC5_EXT_ROUTE`).** Usa `bc5_route_v1` (o `Route` en Rust) para mantener una instantánea activa, preparar un candidato contra la generación esperada, publicar atómicamente y revertir solo con nuevas aprobaciones para las etapas previas. Las instantáneas ya adquiridas conservan su generación hasta liberarse, aunque la revocación sigue aplicando.
- **Contadores de ejecución opcionales (`BC5_EXT_TELEMETRY`).** Activa `bc5_telemetry_v1` por plan o etapa de pipeline para contabilizar resultados y Fuel total de eventos de VM completados sin registrar valores de entrada ni de salida. Cuando está desactivado, no realiza bloqueo de contadores.
- **Comparación muestreada (`BC5_EXT_SHADOW`).** Compara las generaciones activa y candidata dentro de una sesión de trabajador tras entregar primero el resultado activo.
