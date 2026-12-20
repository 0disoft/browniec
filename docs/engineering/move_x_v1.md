# Native movement baseline for SDK 3.21.0

On 2026-12-21 the Ubuntu AMD64 run used an Intel Core i5-12450H, CPU 2,
GCC 15.2.0 with -O2 and Fairy C 2.102.0. The ABI 5 shared library SHA-256
was `a997229f8f220c96be019c9fffdc46aece9ecd581a58953b4888d8d17e62c55a`.
The rule SHA-256 was `6c79ecd8b47af5966f78982c05b70f9f79594c4ec28003097d6c26758f8bcd2f`.

Build and verify from the repository root, then use the [native example](../embedding/abi5.md#native-movement-rule-in-321).

```sh
python3 -B tools/build-abi5.py
/usr/bin/python3 -B tools/verify-abi5.py build/sdk5
cd build/sdk5
gcc -std=c11 -O2 -Wall -Wextra -Werror -Iinclude examples/move_x_v1.c -Llib -l:libbrownie.so.5 -o move_x_v1
for i in $(seq 1 34); do
    LD_LIBRARY_PATH="$PWD/lib" taskset -c 2 ./move_x_v1 examples/move_x_v1.brc --bench
done
```

Discard three warm-up processes. Each of the 31 remaining processes
prepared one plan and ran 100,000 ticks. The p95 is the 30th sorted sample.

| Monotonic wall time | Median | p95 |
| --- | ---: | ---: |
| Compile, check signature and approve | 728,214 ns | 1,205,556 ns |
| Execute and check 100,000 ticks | 23,826,237 ns | 36,877,742 ns |

Every run ended at x = 10. The median total divided by the tick count
is about 238 ns per tick. This is a block average, not a latency percentile.
The timer excludes loading the SDK and file, formatting output and releasing
handles. No rendering, browser, engine integration or other rules were timed.
The full relocated SDK verification passed. AddressSanitizer with leak
detection and UndefinedBehaviorSanitizer also passed for the C lifetime
test linked to the ordinary SDK library. The library itself was not instrumented.
