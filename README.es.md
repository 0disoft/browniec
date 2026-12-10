# Brownie C

[English](README.md) | [한국어](README.ko.md) | **Español** | [中文](README.zh.md) | [Français](README.fr.md) | [हिन्दी](README.hi.md)

Brownie C (`.brc`) es un lenguaje embebido de reglas y transformación de bytes con una máquina virtual de bytecode acotada implementada en Fairy C. Los programas se verifican estáticamente antes de ejecutarse y corren bajo un presupuesto explícito de operaciones `--fuel`, sin recolector de basura, aritmética de punto flotante ni acceso ambiental a archivos o red.

[Documentación](docs-site/src/content/docs/es/index.md) ·
[Contrato CLI](docs/cli/command-contract.md) ·
[Notas de la versión v0.39.0](docs/ops/releases/v0.39.0.md) ·
[Lanzamientos](https://github.com/0disoft/browniec/releases)

## De un vistazo

- **Comprobación estática previa a la ejecución**: los errores de tipos, ramas faltantes en `switch` y préstamos conflictivos de slices `ref` / `ref mut` se rechazan antes de iniciar la VM.
- **Medición determinista con `--fuel`**: cada operación de la VM consume Fuel (predeterminado `256`, máximo `16,000,000`) para detener bucles infinitos limpiamente; el desbordamiento de enteros, la división por cero y los accesos fuera de límites también producen trampas limpias.
- **Frontera de VM contenida**: el bytecode se genera solo en memoria desde código fuente; no hay JIT, carga externa de bytecode, GC, tipos de punto flotante, punteros sin procesar (`ptr`) ni E/S ambiental del sistema operativo.
- **Ejecución aislada y políticas de host**: admite ejecución `--isolated` (workers AppContainer/Job en Windows o workers hijo en Linux) y concesiones explícitas mediante políticas y catálogos para acceso estructurado al host.
- **SDK de C integrable (revisión 2)**: paquetes independientes del SDK de C para [Windows](docs/embedding/windows-c-sdk.md) y [Linux](docs/embedding/linux-c-sdk.md) destinados a hosts nativos de confianza.

Regla de ejemplo (`examples/shipping-fee.brc`):

```c
module main;

fn i32 evaluate(i32 order_total) {
    if (order_total < 30000) {
        return 3000;
    }
    return 0;
}
```

## Inicio rápido

### Compilar y ejecutar

Requisitos previos: **Python 3.10+**, **Git**, **Go 1.27.4** (para el bootstrap del compilador) y una cadena de herramientas C (**MSVC + Windows SDK** en Windows x64, o **GCC** en Linux AMD64 / Ubuntu WSL). Consulta [toolchain.json](toolchain.json) y [Configuración de la cadena de herramientas](docs/engineering/toolchain-setup.md) para ver la versión fijada de Fairy C (`v0.31.0`, SDK `stage0.89`).

**Windows (PowerShell):**

```powershell
python -B tools/setup-toolchain.py --from-source
./build/toolchain/fairyc.exe build --release --locked
./build/browniec.exe check examples/answer.brc --json
./build/browniec.exe run examples/answer.brc --json
```

**Linux AMD64 (shell):**

```sh
python3 -B tools/setup-toolchain.py --from-source
./build/toolchain/fairyc build --release --locked
./build/browniec run examples/answer.brc --json
```

Omite `--release` para una compilación de desarrollo. Al ejecutar `examples/answer.brc`, el comando termina con código `0` e imprime un objeto JSON con `return_i32: 77`.

### Evaluar reglas y ejemplos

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

## Comandos CLI

| Comando | Propósito |
| --- | --- |
| `browniec check SOURCE` / `--project FILE` | Compila y verifica sintaxis, tipos y préstamos sin ejecutar código invitado |
| `browniec run SOURCE` / `--project FILE` | Verifica y ejecuta un programa (`--input FILE\|--stdin`, `--fuel N`, `--isolated`) |
| `browniec eval-i32 SOURCE N` | Evalúa una regla `evaluate` pura de `i32` (`--isolated` compatible en Windows) |
| `browniec test-i32` / `test-project` | Ejecuta lotes CSV/casos de resultados esperados con una sola compilación |
| `browniec inspect` | Inspecciona `--ir`, `--limits`, `--capabilities` o `--project-profiles` |
| `browniec catalog-hash` / `catalog-diff` | Calcula resúmenes SHA-256 de catálogo y audita permisos de escritura del host |

Usa `--json` (`browniec.result/v1`) o `--json-v2` (`browniec.result/v2`) para salida legible por máquina. Las entradas CLI de un solo archivo admiten hasta `4,096` bytes UTF-8; los proyectos ordinarios aceptan `16` fuentes por defecto (`32` con `--project-32`) dentro del mismo presupuesto de `4,096` bytes. Consulta [Contrato CLI](docs/cli/command-contract.md) y [Configuración](docs/cli/configuration.md).

## Perfil del lenguaje y frontera de entrega

El perfil `brownie.safe/0.3` está orientado a validación de datos de aplicación, códecs de bytes y evaluación de reglas:

- **Incluido**: `bool`, `u8`, `i32`, `i64`, `u32`, `usize`; arreglos escalares (`1..4096` elementos); `struct` planos acíclicos acotados; préstamos `ref` / `ref mut` y vistas de texto/bytes; `Option` / `Result` con `?`; aritmética verificada.
- **Excluido**: tipos `resource` de usuario, genéricos, enumeraciones arbitrarias, punteros sin procesar, FFI, JIT, cadenas dinámicas, mapas, clausuras, hilos y GC invitado.

| Nivel | Rol previsto | Estado actual |
| --- | --- | --- |
| `core` | Compilador de código fuente y CLI de VM acotada | Subconjuntos experimentales activos (`i32`/`i64`/`u8`/`u32`/`usize`/`bool`, arreglos, structs planos, slices, `?`, `--project`, `eval-i32`) |
| `restricted` | Worker aislado + intermediario | Workers AppContainer/Job en Windows para reglas escalares, archivo único y proyectos configurados; rutas de worker en Linux para entrada de bytes y proyectos configurados |
| `embed` | Integración en host nativo mediante ABI C | Paquetes separados del SDK de C revisión 2 para hosts nativos de confianza en Windows y Linux ([guía de Windows](docs/embedding/windows-c-sdk.md), [guía de Linux](docs/embedding/linux-c-sdk.md)) |

Las ejecuciones CLI ordinarias son solo para **código fuente local de confianza**; el código no confiable requiere un worker aislado por el sistema operativo (`--isolated`). Superar la verificación de la VM no garantiza la validez de negocio de una regla ni la seguridad de adaptadores externos del host.

## Documentación

| Tema | Documento |
| --- | --- |
| Guía de usuario y recorrido del lenguaje | [docs-site](docs-site/src/content/docs/es/index.md) · [Notas de la versión v0.39.0](docs/ops/releases/v0.39.0.md) |
| Arquitectura y fronteras de confianza | [ARCHITECTURE.md](ARCHITECTURE.md) · [Especificación del producto](docs/product/02-spec.md) · [Línea base de diseño](docs/design-baseline.md) |
| Contratos CLI y de integración | [Contrato de comandos](docs/cli/command-contract.md) · [Salidas y códigos de retorno](docs/cli/output-and-exit-codes.md) · [Notas CLI de Linux](docs/engineering/linux-native-cli.md) |
| Índice de ingeniería y estado | [docs/README.md](docs/README.md) · [Hoja de ruta](docs/product/01-roadmap.md) · [Trabajo pendiente](docs/product/04-remaining-work.md) |
| Desarrollo y validación | [DEVELOPMENT.md](DEVELOPMENT.md) · [VALIDATION.md](VALIDATION.md) · [Sondas M0](probes/m0/README.md) · [CONTRIBUTING.md](CONTRIBUTING.md) |

## Licencia

[Apache-2.0](LICENSE) — consulta [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) para los avisos de terceros.
