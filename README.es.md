# Brownie C

[English](README.md) | [한국어](README.ko.md) | **Español** | [中文](README.zh.md) | [Français](README.fr.md) | [हिन्दी](README.hi.md)

Brownie C (`.brc`) permite integrar en una aplicación reglas para calcular descuentos o validar registros binarios. Una máquina virtual de bytecode escrita en Fairy C verifica cada programa antes de ejecutarlo.

[SDK en desarrollo 4.1.0 (ABI 6)](docs/embedding/abi6.md) ·
[Guía del SDK 3.70.0 (ABI 5)](docs/embedding/abi5.md) ·
[Paquetes locales y reversión](docs/engineering/abi5-bundles.md) ·
[Guía del lenguaje](tools/abi5/spec/language.md) ·
[Gramática](tools/abi5/grammar.ebnf) ·
[Documentación](docs-site/src/content/docs/es/index.md) ·
[Lanzamientos](https://github.com/0disoft/browniec/releases)

> [!WARNING]
> No se recomienda usar Brownie C en proyectos críticos antes de `v7.7.0`.
> Cuando se publique `v7.0.0`, todas las versiones anteriores y sus dependencias descendentes serán eliminadas.

## Objetivos de diseño

El objetivo es integrar reglas de forma segura y prever su coste. La aplicación anfitriona aprueba las condiciones de entrada y fija el presupuesto de Fuel. Las reglas se ejecutan sin recolector de basura, operaciones de coma flotante ni acceso directo a recursos externos de entrada y salida.

Buscamos un entorno de ejecución pequeño y paquetes que incluyan solo los archivos necesarios para cada destino. Las pruebas cubren los entornos y casos indicados. Mide el tamaño y la latencia en tu aplicación.

## SDK en desarrollo · Brownie C 4.1.0 (ABI 6)

En Linux AMD64, el **[SDK en desarrollo Brownie C 4.1.0 (`ABI 6`, `Fuel 5`)](docs/embedding/abi6.md)** aislado exporta `bc_get_api_v6` mediante `build/sdk6` (`libbrownie.so.6`, `libbc6frame.so`) y la CLI `./brownie4` (`migrate`, `run`, `--version`). Enlaza una copia privada del motor escalar Fairy C `4.38.0` (`fairyc-language/24`), exige prueba en cada ruta y añade límites explícitos `span` y `field` (`examples/v4/frame.brc`). Los programas ABI 5 y `./brownie` permanecen separados.

```sh
source build/abi5-dev/env.sh
python3 -B tools/abi6/build.py
/usr/bin/python3 -B tools/abi6/verify.py
./brownie4 --version
```

## Base de desarrollo conservada · Brownie C 3.70.0 (ABI 5)

Esta guía corresponde a `HEAD`. La etiqueta pública más reciente es **[`v3.50.0`](https://github.com/0disoft/browniec/tree/v3.50.0)** ([notas](docs/ops/releases/v3.50.0.md)); la etiqueta anterior [v0.42.0](https://github.com/0disoft/browniec/tree/v0.42.0) es anterior a la ABI 5.

La línea conservada **Brownie C 3.70.0 (`ABI 5`, `brownie.fuel/4`)** para Linux AMD64 se expone mediante `./brownie` y `libbrownie.so.5` con enlaces para C y Rust. Los entornos configurados de desarrollo ABI 5 usan [Fairy C v4.38.0 y language 24](tools/abi5/fc24/README.md); el bloqueo histórico raíz `toolchain.json` permanece en `v3.30.0` (`language 21`).

- **[Rangos de Worker](docs/engineering/abi5-web.md#wide-endpoints)** — Las políticas de rangos del Worker admiten `i32`, `i64` y `u64`.
- **[3.47–3.50](docs/embedding/abi5.md#rust-multi-plan-ticks-in-347)** — Rust admite varios planes por tick. Puedes localizar diferencias intermedias, revisar conjuntos de casos y probar la nueva sesión antes del cambio.
- **[3.46](docs/engineering/abi5-tick-workspace.md)** — La prueba no alcanzó la reducción prevista del 10 % en el p95. Se mantuvo la máquina virtual original.
- **[3.41–3.45](docs/embedding/abi5.md#execution-targets-in-341)** — Comprueba la compatibilidad antes de aprobar. Los lotes tipados conservan el orden y admiten valores `u64`.
- **[3.37–3.40](docs/engineering/abi5-bundles.md)** — Reutiliza la memoria del tick, procesa movimientos con una sola petición al Worker, reproduce ticks sin conexión y restaura paquetes verificados.
- **[3.33–3.36 · SDK experimental para navegadores](docs/engineering/abi5-web.md)** — Los casos comunes permiten comparar resultados y Fuel entre los motores nativo, de referencia y web. Los Workers tipados admiten entradas escalares, bytes y registros, recuperación y un plazo para todo el tick.
- [Comparar límites de entrada y presupuestos de Fuel (3.32)](docs/embedding/abi5.md#compare-input-limits-and-fuel-in-332) · `analyze --compare-limits`
- **Rutas de reglas y comparación de despliegues (3.14)**: prepara, publica y revierte mediante nueva aprobación instantáneas de reglas, y ejecuta `diff` / `compare` entre despliegues preparados ([detalles](docs/embedding/abi5.md#rule-routes-and-deployment-comparison-in-314)).
- **Pipelines nativos y flujos reanudables (3.13)**: ejecuta pipelines tipados de 2–8 etapas y flujos enmarcados reanudables con fecha límite compartida opcional (3.8) ([detalles](docs/embedding/abi5.md#native-pipelines-and-resumable-streams-in-313)).
- **Registros empaquetados y operaciones SIMD (3.12)**: inspecciona layouts empaquetados (`le`/`be`) y agrega campos tipados (`sum`, `min`, `max`, `count`, `find`) ([detalles](docs/embedding/abi5.md#record-field-operations-in-312)).
- **Espacios de trabajo reutilizables y lotes ordenados (3.7, 3.11)**: reutiliza búferes de VM y lotes del llamador para evaluar hasta `4,096` filas por llamada ([detalles](docs/embedding/abi5.md#reusable-execution-workspace-in-311)).
- **Cotas estáticas de Fuel e imágenes compactas (3.5, 3.6, 3.10)**: explica cotas de Fuel sensibles al camino, especializa llamadas auxiliares, aplica rangos escalares aprobados y genera imágenes compactas ([detalles](docs/embedding/abi5.md#call-contexts-and-scalar-ranges-in-310)).
- **Descubrimiento de contrato y telemetría opcional (3.9, 3.14)**: consulta límites y tipos con `./brownie limits --json`, y activa contadores por plan/etapa con `BC5_EXT_TELEMETRY`.

Regla de ejemplo (`examples/v3/checkout.brc`):

```text
rule checkout(subtotal: i64, member: bool, coupon: i64): i64 {
    if subtotal < 0 {
        fail InvalidSubtotal
    }
    if coupon < 0 {
        fail InvalidCoupon
    }
    var total := subtotal
    if member && subtotal >= 30000 {
        if coupon > subtotal {
            total = 0
        } else {
            total -= coupon
        }
    }
    if total < 30000 {
        total += 3000
    }
    return total
}
```

### Inicio rápido (ABI 5 / Linux AMD64)

Para el archivo local `3.70.0` y la reversión a `3.60.0`, consulta la [guía de traspaso](docs/engineering/abi5-370-handoff.md). Con el [perfil de desarrollo ABI 5](tools/abi5/fc24/README.md) activado se recompilan nativo, referencia y web; sin él sigue disponible `language 21` (`toolchain.json`, `v3.30.0`).

```sh
python3 -B tools/build-abi5.py
./brownie check examples/v3/checkout.brc
./brownie analyze examples/v3/ledger.brc --explain
./brownie limits --json
```

Consulta [examples/v3](examples/v3), la [guía compacta del lenguaje](tools/abi5/spec/language.md), la [gramática](tools/abi5/grammar.ebnf) y la [verificación ABI 5](docs/embedding/abi5.md#build-and-verify-in-the-repository). Para verificar el SDK compilado, ejecuta `/usr/bin/python3 -B tools/verify-abi5.py build/sdk5`.

### Comandos CLI de `brownie` (ABI 5)

| Comando | Propósito |
| --- | --- |
| `brownie init PROJECT [--template ...]` | Crea un proyecto de regla (`shipping`, `checkout` o `ledger`) |
| `brownie prepare PROJECT [opciones]` | Compila y prepara un directorio de despliegue con cotas, límites y políticas |
| `brownie check PROJECT [--json]` | Compila y verifica estáticamente una regla v3 sin ejecutarla |
| `brownie run PROJECT --deployment ... --policy ... --run ... --input ...` | Ejecuta una regla aprobada con un JSON escalar o bytes sin procesar |
| `brownie pipeline PROJECT --input ...` | Ejecuta un pipeline tipado multietapa |
| `brownie stream PROJECT --deployment ... --policy ... --run ... --input ...` | Procesa filas enmarcadas en flujo (`--batch-size` opcional) |
| `brownie analyze PROJECT [--explain] [--input-bytes N] [--ranges ...]` | Calcula cotas estructurales de Fuel y explica rutas de costo |
| `brownie inspect PROJECT [--layouts]` | Inspecciona metadatos compilados y layouts empaquetados |
| `brownie fmt` / `brownie fix` / `brownie explain` | Formatea el código, aplica correcciones seguras o explica diagnósticos |
| `brownie diff OLD NEW` / `brownie compare OLD NEW --input ...` | Compara metadatos o resultados de ejecución y deltas de Fuel |
| `brownie preflight PREPARED --target typed-worker --json` | Comprobar la compatibilidad del Worker sin autorizar la ejecución |
| `brownie analyze PROJECT --compare-limits BEFORE AFTER` | Comparar límites de entrada, cotas y presupuestos de Fuel |
| `brownie compare OLD NEW --corpus FILE --format jsonl --strict-contract` | Comparar resultados y Fuel en un conjunto de entradas e indicar la compatibilidad estricta de las rutas |
| `brownie tick-record TICK ACTIVE --inputs FILE` | Guardar un caso con entradas explícitas |
| `brownie tick-replay CASE ACTIVE CANDIDATE --inputs FILE --trace` | Localizar la primera diferencia, incluidos los resultados intermedios |
| `brownie tick-replay --suite SUITE ACTIVE CANDIDATE` | Evaluar casos obligatorios y cambios permitidos sin cambiar de sesión |
| `brownie migrate PROJECT` | Migra manifiestos de proyecto antiguos |
| `brownie limits [--json]` | Muestra límites ABI 5 (`65,536` bytes fuente, `128` funciones, `4,096` filas por lote, `1,048,576` bytes de entrada) y tipos |

## SDK anteriores (ABI 4 / ABI 3)

- **[SDK Linux AMD64 2.5.0 (ABI 4)](docs/embedding/abi4.md)**: conecta hasta ocho [reglas en un pipeline](docs/embedding/abi4.md#rule-pipelines-in-25), admite [flujos enmarcados](docs/embedding/abi4.md#framed-streams-in-24), demuestra cotas de Fuel para [reglas de bytes compatibles](docs/embedding/abi4.md#byte-rule-proofs-in-22) y acepta registros con hasta ocho campos enteros. Consulta las [mediciones de un solo worker](docs/embedding/abi4.md#single-worker-execution-in-23) y el [ejemplo de checkout](examples/record-checkout.brc). Conserva el SDK ABI 3 para reversión y re-aprueba los proyectos migrados antes de ejecutarlos.
- **[SDK de desarrollo Linux AMD64 1.59.0 (ABI 3)](docs/embedding/abi3.md#relocatable-sdk)**: ofrece `browniec-sdk`, CMake, pkg-config y Rust para reglas enteras y de bytes de solo lectura. [Benchmark de paquetes](docs/embedding/abi3.md#prepared-byte-calls-and-benchmarking-in-115) · [Planificación automática y ajuste](docs/embedding/abi3.md#adaptive-byte-batches-in-119)

## CLI y lenguaje heredados (`browniec` 0.73 / ABI 2)

> [!NOTE]
> El manifiesto raíz `fairy.toml`, los ejemplos antiguos (`examples/*.brc`) y la CLI `browniec` permanecen en la línea heredada `brownie.safe/0.3` / `0.73` (separada de `brownie` 3.70.0 / ABI 5). El [sitio de documentación](docs-site/src/content/docs/es/index.md) incluye ahora tanto la ruta v3 (ABI 5) como los capítulos heredados.

### De un vistazo

- **Comprobación estática previa a la ejecución**: los errores de tipos, ramas faltantes en `switch` y préstamos conflictivos de slices `ref` / `ref mut` se rechazan antes de iniciar la VM.
- **Medición determinista con `--fuel`**: cada operación de la VM consume Fuel (predeterminado `256`, máximo `16,000,000`) para detener bucles infinitos limpiamente; el desbordamiento de enteros, la división por cero y los accesos fuera de límites también producen trampas limpias.
- **Frontera de VM contenida**: el bytecode se genera solo en memoria desde código fuente; no hay JIT, carga externa de bytecode, GC, tipos de punto flotante, punteros sin procesar (`ptr`) ni E/S ambiental del sistema operativo.
- **Ejecución aislada y políticas de host**: admite ejecución `--isolated` (workers AppContainer/Job en Windows o workers hijo en Linux) y concesiones explícitas mediante políticas y catálogos para acceso estructurado al host.
- **SDK de C integrable (revisión 2)**: paquetes independientes del SDK de C para [Windows](docs/embedding/windows-c-sdk.md) y [Linux](docs/embedding/linux-c-sdk.md) destinados a hosts nativos de confianza.

Ejemplo heredado (`examples/shipping-fee.brc`):

```c
module main;

fn i32 evaluate(i32 order_total) {
    if (order_total < 30000) {
        return 3000;
    }
    return 0;
}
```

### Inicio rápido (lanzamientos heredados de `browniec`)

Descarga el ZIP de la CLI para Windows AMD64 o Linux AMD64 y el archivo
`SHA256SUMS.txt` de la misma versión en una carpeta. La guía por plataforma
incluye la verificación, la extracción y los comandos `check`, `run` y `eval-i32`.
[Lanzamientos](https://github.com/0disoft/browniec/releases) · [Guía por plataforma](README.md#quickstart-legacy-browniec-releases)

Para integrar Brownie C en un programa C, descarga el SDK de tu plataforma.
[SDK para Windows](docs/embedding/windows-c-sdk.md) · [SDK para Linux](docs/embedding/linux-c-sdk.md)

Para compilar desde el código fuente, consulta la [guía de desarrollo](DEVELOPMENT.md).

### Evaluar reglas y ejemplos heredados

Los siguientes ejemplos usan una copia del código fuente y la CLI `browniec` compilada en ella.

- **Regla escalar única y lote de pruebas CSV**:
  ```powershell
  ./build/browniec.exe eval-i32 examples/shipping-fee.brc 29999 --json
  ./build/browniec.exe eval-i32 examples/shipping-fee.brc 30000 --json
  ./build/browniec.exe test-i32 examples/shipping-fee.brc examples/shipping-fee.csv
  ```
  `eval-i32` devuelve `3000` y `0` respectivamente; `test-i32` compila una sola vez e informa `test-i32: 2 cases passed`.
- **Libro mayor binario de pedidos (`examples/packet-ledger.brc`)**:
  ```powershell
  python -c "from pathlib import Path; Path('build/packet-ledger.bin').write_bytes(bytes.fromhex('464201010102030090'))"
  ./build/browniec.exe run examples/packet-ledger.brc --input build/packet-ledger.bin --fuel 16000000 --json-v2
  ```
  Valida un libro mayor binario con suma de comprobación módulo 251 y devuelve `return_i32: 6` (o de `-1` a `-5` ante paquetes inválidos). Consulta los [comandos de regresión](VALIDATION.md#binary-order-ledger-regression).

### Comandos CLI heredados de `browniec`

| Comando | Propósito |
| --- | --- |
| `browniec check SOURCE` / `--project FILE` | Compila y verifica sintaxis, tipos y préstamos sin ejecutar código invitado |
| `browniec run SOURCE` / `--project FILE` | Verifica y ejecuta un programa (`--input FILE\|--stdin`, `--fuel N`, `--isolated`) |
| `browniec eval-i32 SOURCE N` | Evalúa una regla `evaluate` pura de `i32` (`--isolated` compatible en Windows) |
| `browniec test-i32` / `test-project` | Ejecuta lotes CSV/casos de resultados esperados con una sola compilación |
| `browniec inspect` | Inspecciona `--ir`, `--limits`, `--capabilities` o `--project-profiles` |
| `browniec catalog-hash` / `catalog-diff` | Calcula resúmenes SHA-256 de catálogo y audita permisos de escritura del host |

Usa `--json` (`browniec.result/v1`) o `--json-v2` (`browniec.result/v2`) para salida legible por máquina. Las entradas CLI de un solo archivo admiten hasta `4,096` bytes UTF-8; los proyectos ordinarios aceptan `16` fuentes por defecto (`32` con `--project-32`) dentro del mismo presupuesto de `4,096` bytes. Consulta [Contrato CLI](docs/cli/command-contract.md) y [Configuración](docs/cli/configuration.md).

### Perfil del lenguaje heredado y frontera de entrega

El perfil `brownie.safe/0.3` está orientado a validación de datos de aplicación, códecs de bytes y evaluación de reglas:

- **Incluido**: `bool`, `u8`, `i32`, `i64`, `u32`, `usize`; arreglos escalares (`1..4096` elementos); `struct` planos acíclicos acotados; préstamos `ref` / `ref mut` y vistas de texto/bytes; `Option` / `Result` con `?`; aritmética verificada.
- **Excluido**: tipos `resource` de usuario, genéricos, enumeraciones arbitrarias, punteros sin procesar, FFI, JIT, cadenas dinámicas, mapas, clausuras, hilos y GC invitado.

| Nivel | Rol previsto | Estado actual |
| --- | --- | --- |
| `core` | Compilador de código fuente y CLI de VM acotada | Subconjuntos experimentales activos (`i32`/`i64`/`u8`/`u32`/`usize`/`bool`, arreglos, structs planos, slices, `?`, `--project`, `eval-i32`) |
| `restricted` | Worker aislado + intermediario | Workers AppContainer/Job en Windows para reglas escalares, archivo único y proyectos configurados; rutas de worker en Linux para entrada de bytes y proyectos configurados |
| `embed` | Integración en host nativo mediante ABI C | Paquetes del SDK de C revisión 2 en Windows y Linux ([Windows](docs/embedding/windows-c-sdk.md), [Linux](docs/embedding/linux-c-sdk.md)); SDK ABI 3/4/5/6 para Linux AMD64 |

Las ejecuciones CLI ordinarias son solo para **código fuente local de confianza**; el código no confiable requiere un worker aislado por el sistema operativo (`--isolated`). Superar la verificación de la VM no garantiza la validez de negocio de una regla ni la seguridad de adaptadores externos del host.

## Documentación

| Tema | Documento |
| --- | --- |
| SDK en desarrollo y lenguaje actual | [Guía 4.1.0 ABI 6](docs/embedding/abi6.md) · [Ejemplos v4](examples/v4) · [Guía 3.70.0 ABI 5](docs/embedding/abi5.md) · [Guía del lenguaje](tools/abi5/spec/language.md) · [Gramática](tools/abi5/grammar.ebnf) · [Ejemplos v3](examples/v3) |
| SDK anteriores | [Guía ABI 4](docs/embedding/abi4.md) · [Guía ABI 3](docs/embedding/abi3.md) |
| Sitio de documentación | [docs-site](docs-site/src/content/docs/es/index.md) · [Notas v3.50.0](docs/ops/releases/v3.50.0.md) · [v0.39.0 (heredado)](docs/ops/releases/v0.39.0.md) |
| Arquitectura y fronteras de confianza | [ARCHITECTURE.md](ARCHITECTURE.md) · [Especificación del producto](docs/product/02-spec.md) · [Línea base de diseño](docs/design-baseline.md) |
| Contratos CLI e integración heredados | [Contrato de comandos](docs/cli/command-contract.md) · [Salidas y códigos de retorno](docs/cli/output-and-exit-codes.md) · [Notas CLI de Linux](docs/engineering/linux-native-cli.md) |
| Índice de ingeniería y estado | [docs/README.md](docs/README.md) · [Hoja de ruta](docs/product/01-roadmap.md) · [Trabajo pendiente](docs/product/04-remaining-work.md) |
| Desarrollo y validación | [DEVELOPMENT.md](DEVELOPMENT.md) · [VALIDATION.md](VALIDATION.md) · [Sondas M0](probes/m0/README.md) · [CONTRIBUTING.md](CONTRIBUTING.md) |

## Licencia

[Apache-2.0 WITH LLVM-exception](LICENSE) (`Copyright 2026 0disoft`) — consulta [LICENSE-LLVM-EXCEPTION](LICENSE-LLVM-EXCEPTION), [NOTICE](NOTICE) y [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). El paquete `editors/vscode` conserva `Apache-2.0`.
