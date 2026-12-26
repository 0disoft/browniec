# Brownie C

[English](README.md) | [한국어](README.ko.md) | **Español** | [中文](README.zh.md) | [Français](README.fr.md) | [हिन्दी](README.hi.md)

Brownie C (`.brc`) permite integrar en una aplicación reglas para calcular descuentos o validar registros binarios. Una máquina virtual de bytecode escrita en Fairy C verifica cada programa antes de ejecutarlo bajo un presupuesto explícito de Fuel, sin recolector de basura, coma flotante ni E/S ambiental.

[SDK 4.9.0 (ABI 6)](docs/embedding/abi6.md) ·
[SDK de reglas 3.70.0 (ABI 5)](docs/embedding/abi5.md) ·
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

## Brownie C 4.9.0 (`ABI 6`, `Fuel 5`)

El SDK aislado en desarrollo para Linux AMD64 (`build/sdk6`, `libbrownie.so.6`, `libbc6frame.so`) exporta `bc_get_api_v6` con interfaces C y Rust y la CLI `./brownie4` (`migrate`, `run`, `--version`). Enlaza una copia privada de Fairy C `v4.38.0` (`fairyc-language/24`), exige prueba en cada ruta, ejecuta una sola regla en memoria de sesión alineada del llamador y admite límites explícitos `span` y `field` opcional (wire `4`).

La API de políticas en C y la CLI admiten hasta 16 reglas escalares obligatorias. Todas deben terminar antes de publicar el resultado. La denegación tiene prioridad. (`bc_get_policy_v1`, `policy-check`, `policy-run`)

Una sola aprobación vincula los campos validados del paquete y los datos del host al grafo de políticas. (`bc_get_frame_policy_v1`, `brownie.frame-policy/1`)

Las tablas admiten hasta 256 reglas u8. La aprobación del índice verifica todas las entradas distintas de la etiqueta indicada. (`bc_get_tag_table_v1`, `brownie.tag-table/1`)

La API de C para Linux y la CLI permiten sumar registros de 16 bits fragmentados con la regla vectorizada `segments.brc`. (`bc_get_segments_v1`, `--segment-size`)

El perfil de acceso a paquetes comparte las decisiones entre C y Rust en Linux, la referencia escalar y un Worker de Chrome. Cada destino requiere su propia aprobación. (`bc_get_cross_v1`, `brownie.cross/1`)

`policy-review` reproduce dos aprobaciones con los mismos datos de prueba autorizados e indica la primera diferencia sin revelar los valores de entrada.

Ejemplo de regla enmarcada (`examples/v4/frame.brc`):

```text
rule frame(body: bytes): i32 {
    return sum(i32, body)
}
```

Compila, verifica y ejecuta desde un entorno configurado ABI 5 con Fairy C `v4.38.0`:

```sh
source build/abi5-dev/env.sh
python3 -B tools/abi6/build.py
/usr/bin/python3 -B tools/abi6/verify.py
./brownie4 --version
```

Consulta la [guía ABI 6](docs/embedding/abi6.md) y los [ejemplos v4](examples/v4) para `migrate`, `run`, opciones de enmarcado y el contrato de sesión.

## SDK de autoría y reglas múltiples (`3.70.0`, `ABI 5`, `brownie.fuel/4`)

El SDK de Linux AMD64 ofrece `./brownie`, `libbrownie.so.5`, enlaces C y Rust (`brownie_embed`), siete esquemas JSON y el modelo de costos `brownie.fuel/4` sobre [Fairy C `v4.38.0` y `fairyc-language/24`](tools/abi5/fc24/README.md).

- **Fuel estático y rangos escalares**: explica cotas sensibles al camino, especializa llamadas auxiliares, aplica rangos `i32`/`i64`/`u64`, compara límites y presupuestos (`analyze --compare-limits`) y genera imágenes compactas.
- **Layouts empaquetados y SIMD**: define registros con endianness explícita (`le`/`be`) y agrega campos (`sum`, `min`, `max`, `count`, `find`) sobre rangos acotados.
- **Pipelines, flujos y lotes**: encadena `2`–`8` reglas aprobadas, procesa flujos enmarcados con fecha límite compartida, reutiliza espacios de trabajo de VM y evalúa hasta `4,096` filas por lote.
- **Rutas, comparación y telemetría**: gestiona instantáneas con reversión re-aprobada (`BC5_EXT_ROUTE`), compara corpus y muestras (`compare --corpus`, `BC5_EXT_SHADOW`), activa contadores opcionales (`BC5_EXT_TELEMETRY`), verifica paquetes locales ([flujo de paquetes](docs/engineering/abi5-bundles.md)) y graba/reproduce ticks (`tick-record`, `tick-replay`).
- **SDK experimental para navegador**: compilación Wasm independiente en Ubuntu para reglas escalares, de bytes y de registros, recuperación de Workers, lotes ordenados y fechas límite por tick ([guía web](docs/engineering/abi5-web.md)).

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

### Inicio rápido (`./brownie`, Linux AMD64)

```sh
python3 -B tools/build-abi5.py
./brownie check examples/v3/checkout.brc
./brownie analyze examples/v3/ledger.brc --explain
./brownie limits --json
```

Ejecuta `/usr/bin/python3 -B tools/verify-abi5.py build/sdk5` para verificar el SDK compilado. Consulta [examples/v3](examples/v3), la [guía del lenguaje](tools/abi5/spec/language.md) y la [gramática](tools/abi5/grammar.ebnf).

### Comandos CLI de `brownie`

| Comando | Propósito |
| --- | --- |
| `brownie init PROJECT [--template ...]` | Crea un proyecto de regla (`shipping`, `checkout` o `ledger`) |
| `brownie prepare PROJECT [opciones]` | Compila y prepara un directorio de despliegue con cotas, límites y políticas |
| `brownie check PROJECT [--json]` | Compila y verifica estáticamente una regla v3 sin ejecutarla |
| `brownie run PROJECT --deployment ... --policy ... --run ... --input ...` | Ejecuta una regla aprobada con un JSON escalar o bytes sin procesar |
| `brownie pipeline PROJECT --input ... [--stream [--batch-size N]]` | Ejecuta un pipeline tipado multietapa o en flujo enmarcado |
| `brownie stream PROJECT --deployment ... --policy ... --run ... --input ...` | Procesa filas enmarcadas en flujo (`--batch-size` opcional) |
| `brownie analyze PROJECT [--explain] [--compare-limits BEFORE AFTER]` | Calcula cotas de Fuel, explica rutas de costo o compara límites y presupuestos |
| `brownie inspect PROJECT [--layouts]` | Inspecciona metadatos compilados y layouts empaquetados |
| `brownie fmt` / `brownie fix` / `brownie explain` | Formatea el código, aplica correcciones seguras o explica diagnósticos |
| `brownie diff OLD NEW` / `brownie compare OLD NEW --input ...` | Compara metadatos o resultados de ejecución y deltas de Fuel |
| `brownie compare OLD NEW --corpus FILE --format jsonl --strict-contract` | Compara resultados y Fuel en un corpus y muestra la compatibilidad estricta de rutas |
| `brownie preflight PREPARED --target typed-worker --json` | Comprueba la compatibilidad del Worker sin autorizar la ejecución |
| `brownie tick-record TICK ACTIVE --inputs FILE` | Guarda un caso de reproducción con entradas explícitas |
| `brownie tick-replay CASE ACTIVE CANDIDATE --inputs FILE --trace` | Localiza la primera diferencia, incluidos los resultados intermedios |
| `brownie tick-replay --suite SUITE ACTIVE CANDIDATE` | Evalúa casos obligatorios y cambios permitidos sin cambiar de sesión |
| `brownie migrate PROJECT` | Migra manifiestos de proyecto |
| `brownie limits [--json]` | Muestra límites ABI 5 (`65,536` bytes fuente, `128` funciones, `4,096` filas por lote, `1,048,576` bytes de entrada) y tipos |

## Documentación

| Tema | Documento |
| --- | --- |
| SDK ABI 6 y ejemplos | [Guía ABI 6](docs/embedding/abi6.md) · [Ejemplos v4](examples/v4) |
| SDK ABI 5 y lenguaje | [Guía ABI 5](docs/embedding/abi5.md) · [Guía del lenguaje](tools/abi5/spec/language.md) · [Gramática](tools/abi5/grammar.ebnf) · [Ejemplos v3](examples/v3) |
| Paquetes, navegador y toolchain | [Paquetes locales](docs/engineering/abi5-bundles.md) · [SDK navegador](docs/engineering/abi5-web.md) · [Perfil Fairy C `v4.38.0`](tools/abi5/fc24/README.md) |
| Sitio de documentación | [docs-site](docs-site/src/content/docs/es/index.md) |
| Desarrollo y contribución | [DEVELOPMENT.md](DEVELOPMENT.md) · [CONTRIBUTING.md](CONTRIBUTING.md) |

## Licencia

[Apache-2.0 WITH LLVM-exception](LICENSE) (`Copyright 2026 0disoft`) — consulta [LICENSE-LLVM-EXCEPTION](LICENSE-LLVM-EXCEPTION), [NOTICE](NOTICE) y [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). El paquete `editors/vscode` conserva `Apache-2.0`.
