# Frozen instruction layout in Brownie C 3.26.0

On Ubuntu Linux AMD64, both builds used Fairy C v2.102.0 and GCC 15.2.0.
The native library SHA-256 was
`ca2522643a052789b83d2c557eec1417a666efdbdd03e1d07aa83b71ccb1a46d`.
The scalar reference library SHA-256 was
`094b1333554222114bbd841b0d5044d37c1a1ecb86ad3059fb23d9717dabb9b5`.

The verifier and register allocator consume logical instructions.
Only freeze creates the private 24-byte records. The new record has
four-byte alignment. The host checks that images also align the following
function, constant and site arrays for every instruction count. Source
locations stay in a separate array. This is not a serialized format.

## Equivalence to 3.25.0

The two 3.25.0 profiles and two 3.26.0 profiles produced identical output
from tests/embed/abi5_reference.c (6,150 events) and tests/embed/abi5_encoding.c.
The latter checks the proof, return and one-unit-short trap for each case.

| Case | Instructions | Functions | Value | Fuel bound | Used | Short-budget source offset |
|---|---:|---:|---:|---:|---:|---:|
| Maximum program | 4096 | 1 | -1364 | 4097 | 4097 | 9579 |
| Nested calls | 764 | 128 | 136 | 1527 | 1527 | 5388 |
| Edit last element | 3093 | 2 | 5 | 3097 | 3097 | 2165 |
| Read last element | 3093 | 2 | 9 | 3097 | 3080 | 2199 |

Adding a second negation to the 4096-instruction rule produced compiler
limit error 4. Both array paths use 1024 elements and the edit uses
the subrange 1023..1024. The call test checks all 127 call nodes.

## Image and stack measurements

The following values were the same on all four builds. Image bytes
use the glibc allocation delta across 128 retained images with distinct
comment suffixes. Compilation scratch and execution storage are excluded.
Stack columns report the distance from the stack top to the lowest
resident page after each phase, measured with mincore. Each phase ran in
a fresh process on a default 8 MiB pthread stack. Before each phase 8 KiB
was already resident. Analysis received an image compiled on the main
thread, with no concurrent SDK calls. The 4 KiB page resolution and
untouched pages make these observations estimates, not exact stack
usage or a safe limit for another platform.

| Rule | Bytes per image | Compile depth | Analysis depth |
|---|---:|---:|---:|
| checkout | 2384 | 240 KiB | 544 KiB |
| exact | 152480 | 240 KiB | 544 KiB |
| chain | 36848 | 240 KiB | 592 KiB |

After building [both profiles](../embedding/abi5.md#scalar-reference-profile-in-324),
run the following from the repository root. Use a retained SDK prefix
and its own library for the previous release comparison.

```sh
mkdir -p build/layout
python3 - <<'PY'
from pathlib import Path
d = Path('build/layout')
(d/'exact.brc').write_text("rule exact(): i32 {\nvar x := 0\n"+"x += 1\n"*1364+"return -x\n}")
(d/'chain.brc').write_text("fn f0(x: i32): i32 { return x + 1 }\n"
    + "".join(f"fn f{i}(x: i32): i32 {{ return f{i-1}(x) + 1 }}\n" for i in range(1,127))
    + "rule chain(x: i32): i32 { return f126(x) }")
PY
for test in stack images; do
    gcc -std=c11 -O2 -Wall -Wextra -Werror -pthread -Iinclude \
        tests/embed/abi5_$test.c -Lbuild/sdk5/lib -l:libbrownie.so.5 -o build/layout/$test
done
for sdk in build/sdk5 build/sdk5-reference; do
    export LD_LIBRARY_PATH="$PWD/$sdk/lib"
    for rule in examples/v3/checkout.brc build/layout/exact.brc build/layout/chain.brc; do
        build/layout/images "$rule" 128
        build/layout/stack compile "$rule"
        build/layout/stack analyze "$rule"
    done
done
```

No wasm32 or browser execution was performed. Unsigned arithmetic and
interval analysis still assume a 64-bit usize.
