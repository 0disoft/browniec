---
title: Instalación y configuración
description: Compila el SDK de reglas Brownie C 3.70.0 (ABI 5) para Linux AMD64 con Fairy C v3.30.0 o prepara la CLI heredada browniec en Windows.
---

El mismo repositorio ofrece dos líneas de compilación: el SDK de reglas actual **3.70.0 (`ABI 5`)** para Linux AMD64 (`./brownie`) y la CLI heredada **`browniec` (`0.73`)** (`fairy.toml`) para Windows y Linux.

> Usa una revisión que incluya el código del SDK 3.70.0. Comprueba la versión del paquete en `tools/abi5/fairy.toml` antes de compilar. La etiqueta pública más reciente es [v3.50.0](https://github.com/0disoft/browniec/tree/v3.50.0); la anterior [v0.42.0](https://github.com/0disoft/browniec/tree/v0.42.0) es anterior a la ABI 5.

## 1. Clonar el repositorio

Clona el [repositorio de browniec en GitHub](https://github.com/0disoft/browniec) y entra en su directorio raíz:

```sh
git clone https://github.com/0disoft/browniec.git
cd browniec
```

## 2. Compilar el SDK 3.70.0 (`ABI 5`) en Linux AMD64

### Requisitos previos

1. **Fairy C `v4.38.0` (`fairyc-language/24`)** en entornos configurados de desarrollo ABI 5 (consulta `tools/abi5/fc24/README.md`), o el bloqueo histórico raíz **`v3.30.0`** en `build/toolchain` (`toolchain.json`, `language 21`).
2. **Python 3.10+** (`python3`) para ejecutar los scripts de compilación y verificación del SDK.
3. **GCC, Cargo y `jsonschema` / `referencing` en Python** para ejecutar la verificación completa del SDK.

### Compilación y verificación

```sh
python3 -B tools/setup-toolchain.py --from-release
python3 -B tools/build-abi5.py
./brownie check examples/v3/checkout.brc
./brownie limits --json
```

El lanzador `./brownie` del repositorio invoca `build/sdk5/bin/brownie` y `libbrownie.so.5`. Para ejecutar la verificación completa del SDK compilado:

```sh
/usr/bin/python3 -B tools/verify-abi5.py build/sdk5
```

### Opcional: SDK aislado 4.1.0 (`ABI 6`)

A partir de un paquete de desarrollo ABI 5 con Fairy C `v4.38.0`, compila y verifica el SDK independiente `build/sdk6` / `./brownie4`:

```sh
source build/abi5-dev/env.sh
python3 -B tools/abi6/build.py
/usr/bin/python3 -B tools/abi6/verify.py
./brownie4 --version
```

## 3. CLI heredada `browniec` (`0.73` / `ABI 2`)

Los archivos ZIP precompilados para Windows AMD64 y Linux AMD64 junto con `SHA256SUMS.txt` se publican en [GitHub Releases](https://github.com/0disoft/browniec/releases).

Para compilar la CLI heredada `browniec.exe` desde el código fuente en Windows, instala la **cadena de herramientas MSVC x64 + Windows SDK**, **Python 3.10+** y **Go + Git** (si compilas `fairyc` desde el código fuente en lugar de usar `--compiler-file`), y ejecuta:

```powershell
python3 tools/setup-toolchain.py
python3 -B tools/linux_native_lock.py
./build/toolchain/fairyc.exe build --release --locked
./build/browniec.exe --version --json
```

El JSON de versión muestra `"fuel_default": 256`, `"fuel_limit": 16000000` y las banderas de capacidad activas de esa CLI.
