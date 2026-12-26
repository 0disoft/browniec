---
title: Instalación y configuración
description: Compila y verifica los SDK de Brownie C 3.70.0 (ABI 5) y 4.8.0 (ABI 6) para Linux AMD64 con Fairy C v4.38.0.
---

Compila los SDK de Linux AMD64 desde la raíz del repositorio usando **Fairy C `v4.38.0` (`fairyc-language/24`)**.

## 1. Clonar el repositorio

```sh
git clone https://github.com/0disoft/browniec.git
cd browniec
```

## 2. Requisitos previos

1. **Fairy C `v4.38.0` (`fairyc-language/24`)** configurado en el entorno de desarrollo ABI 5 (consulta `tools/abi5/fc24/README.md`).
2. **Python 3.10+** (`python3`) para ejecutar los scripts de compilación y verificación.
3. **GCC, glibc, OpenSSL `libcrypto.so.3`, Cargo, `tsc` y `jsonschema` / `referencing` en Python** para ejecutar las verificaciones completas.

## 3. Compilar el SDK de reglas (`3.70.0`, `ABI 5`)

```sh
python3 -B tools/build-abi5.py
/usr/bin/python3 -B tools/verify-abi5.py build/sdk5
./brownie check examples/v3/checkout.brc
./brownie limits --json
```

`./brownie` invoca `build/sdk5/bin/brownie` y `libbrownie.so.5`.

## 4. Compilar el SDK aislado con prueba (`4.8.0`, `ABI 6`)

```sh
source build/abi5-dev/env.sh
python3 -B tools/abi6/build.py
/usr/bin/python3 -B tools/abi6/verify.py
./brownie4 --version
```

`./brownie4` usa `libbrownie.so.6` y `libbc6frame.so` desde `build/sdk6`.
