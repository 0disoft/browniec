---
title: Primera regla v3
description: Compila el SDK Brownie C 3.62.0 (ABI 5) e inspecciona una regla v3 con check, analyze y limits.
---

Brownie C 3.62.0 (`ABI 5`) usa la sintaxis de reglas v3 (`rule nombre(...): T { ... }`) sin punto y coma ni `module main;`. Primero compila el SDK de Linux AMD64 siguiendo [Instalación y configuración](../../start/installation/).

## 1. Verificar una regla escalar (`examples/v3/checkout.brc`)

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

Compila y verifica estáticamente la regla sin ejecutarla:

```sh
./brownie check examples/v3/checkout.brc
```

La salida muestra el nombre de la regla, `deployment_digest`, el conteo de instrucciones y funciones, los descriptores de entrada en orden (`subtotal`, `member`, `coupon`) y el tipo de salida (`i64`).

## 2. Inspeccionar layouts empaquetados y cotas de Fuel (`examples/v3/ledger.brc`)

`examples/v3/ledger.brc` valida un paquete binario con campos big-endian y little-endian (`Header`, `Item`) y una suma de comprobación módulo 251.

```sh
./brownie inspect examples/v3/ledger.brc --layouts
./brownie analyze examples/v3/ledger.brc --explain
```

- `inspect --layouts` muestra el desplazamiento exacto, el tamaño en bytes y la codificación (`u16be`, `u8`, `u16le`).
- `analyze --explain` informa `status: "bounded"`, `fuel_upper` (`32806` para `ledger` con `1,048,576` bytes de entrada por defecto), conteos de bucles/reducciones y el nodo más costoso de la ruta.

## 3. Consultar los límites activos del SDK

```sh
./brownie limits --json
```

Devuelve el contrato `brownie.limits/1`: `abi: 5`, `cost_model: "brownie.fuel/4"`, todos los límites de lenguaje y ejecución, `batch_rows: 4096` y los IDs de tipo.

## Siguientes pasos

- Revisa la sintaxis y los registros empaquetados en la [Guía del lenguaje v3](../language-guide/).
- Prepara, ejecuta y compara despliegues en [Flujo CLI de brownie](../cli-workflow/).
