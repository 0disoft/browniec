# Segmented u16 totals on Linux AMD64, 2026-12-26

[SDK instructions](../embedding/abi6.md) · [raw samples](abi6-segments.csv) · [consumer](../../tests/abi6/segments.c)

Ubuntu 26.04.1, Core i5-12450H, logical CPU 2, powersave, GCC 15.2.0,
Fairy C 4.38.0, Brownie C 4.8.0. Library SHA-256
`8480e6f5907b7963d2eecafc745b08335b95e7d45df8dd3903b7b204715badb6`.
The separately loaded 4.3.0 Linux library SHA-256 was
`62300dfd7c773fd1f22bbf8744019806682539d873570e86e5b20a71194a302b`.
Set V43_LIBRARY to the absolute path of the trusted retained library after
checking its digest, and build the isolated development SDK.

~~~sh
gcc -std=c11 -Wall -Wextra -Werror -O2 -Ibuild/sdk6/include tests/abi6/segments.c \
  -Lbuild/sdk6/lib -Wl,-rpath,"$PWD/build/sdk6/lib" -lbrownie -o build/sdk6/check-segments
build/sdk6/check-segments build/sdk6/segments.brc
for n in 1 2 3 4; do
  taskset -c 2 build/sdk6/check-segments build/sdk6/segments.brc --bench "$V43_LIBRARY" > "session-$n.csv"
done
~~~

The workload uses tag 2 and a deterministic byte pattern, with one or
17 feeds. Sizes include the tag. Each process warms once, then alternates
forward and reverse order for 40 paired observations per configuration.
Time covers session open through publication on one thread, excluding
close, allocation, I/O and approval. Modes 0 and 4 are scalar controls
inside the current build. Mode 6 runs the actual 4.3.0 library through a
separate loader namespace. Both SDKs compiled the same source and approved
their own plans with identical digest, workspace and Fuel bounds. Mode 1 is copied input with automatic VM vector dispatch,
2 borrowed scalar segments, 3 borrowed vector segments, 5 copied vector
segments. Every timed result and Fuel count was checked against ordinary
step. The A/A column compares 4 to 0. Mode 6 copied bytes follow the fixed-wire copy contract.

For each session, ratios are median paired elapsed time of the comparator
divided by mode 3 time. Larger than one means higher throughput for mode 3.
Brackets show percentile bootstrap 95% intervals (2,000 resamples of 40
ratios, Python random seed 480 in row order, scalar then auto). The last
two columns isolate vector dispatch at equal borrowing and borrowing at
equal vector dispatch. The focused matrix does not rerun unrelated ABI 5
workloads or estimate production tail latency.

Each condition uses its first three runs with A/A in [0.95, 1.05].
For 262145 bytes and 17 feeds, run 1 was outside this interval (0.949)
and run 4 replaced it. All four runs are included in the raw CSV.
For the 65537-byte frame split 17 ways, the input bytes copied fell from
65537 to 9 (tag plus 8 split bytes). Vector lanes covered 65280 bytes.

| Bytes | Feeds | Run | A/A | 4.3 / 3 | Auto / 3 | 2 / 3 | 5 / 3 |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 65537 | 1 | 1 | 1.003 | 9.75 [9.29, 9.97] | 2.10 [2.06, 2.13] | 4.48 | 1.17 |
| 65537 | 1 | 2 | 1.033 | 9.90 [9.61, 10.21] | 2.02 [1.94, 2.09] | 4.22 | 1.11 |
| 65537 | 1 | 3 | 1.005 | 9.74 [9.39, 10.23] | 2.01 [1.95, 2.06] | 4.39 | 1.15 |
| 65537 | 17 | 1 | 1.007 | 8.65 [8.32, 8.79] | 1.85 [1.81, 1.88] | 3.92 | 1.12 |
| 65537 | 17 | 2 | 0.998 | 8.81 [8.28, 9.24] | 1.84 [1.76, 1.91] | 3.80 | 1.09 |
| 65537 | 17 | 3 | 0.996 | 8.63 [8.21, 8.89] | 1.83 [1.79, 1.90] | 3.70 | 1.08 |
| 131073 | 1 | 1 | 1.002 | 9.62 [9.52, 9.92] | 2.07 [2.01, 2.12] | 4.39 | 1.14 |
| 131073 | 1 | 2 | 1.004 | 9.36 [8.93, 10.00] | 2.05 [2.00, 2.11] | 4.23 | 1.18 |
| 131073 | 1 | 3 | 0.985 | 10.21 [9.70, 10.64] | 2.12 [2.04, 2.16] | 4.50 | 1.20 |
| 131073 | 17 | 1 | 0.989 | 8.81 [8.43, 9.11] | 1.93 [1.88, 1.99] | 4.10 | 1.13 |
| 131073 | 17 | 2 | 1.018 | 8.83 [8.32, 9.20] | 1.93 [1.87, 1.99] | 4.00 | 1.12 |
| 131073 | 17 | 3 | 0.998 | 8.66 [8.32, 9.05] | 1.90 [1.86, 1.95] | 4.00 | 1.16 |
| 262145 | 1 | 1 | 0.986 | 9.63 [8.85, 10.16] | 2.04 [1.89, 2.15] | 4.24 | 1.13 |
| 262145 | 1 | 2 | 0.991 | 10.18 [9.64, 10.76] | 2.17 [2.08, 2.28] | 4.49 | 1.25 |
| 262145 | 1 | 3 | 0.993 | 9.36 [8.94, 9.79] | 2.03 [2.01, 2.10] | 4.39 | 1.18 |
| 262145 | 17 | 2 | 1.019 | 9.38 [9.05, 9.78] | 2.06 [2.01, 2.12] | 4.18 | 1.26 |
| 262145 | 17 | 3 | 1.013 | 9.42 [9.21, 10.00] | 2.02 [1.99, 2.07] | 4.33 | 1.24 |
| 262145 | 17 | 4 | 1.009 | 9.94 [9.39, 10.57] | 2.01 [1.97, 2.07] | 4.32 | 1.26 |
| 524289 | 1 | 1 | 1.011 | 10.08 [9.33, 10.75] | 2.20 [1.99, 2.42] | 4.42 | 1.20 |
| 524289 | 1 | 2 | 0.951 | 10.41 [9.78, 10.74] | 2.20 [2.12, 2.33] | 4.60 | 1.26 |
| 524289 | 1 | 3 | 0.996 | 9.91 [9.59, 10.17] | 2.11 [2.06, 2.18] | 4.49 | 1.23 |
| 524289 | 17 | 1 | 0.990 | 9.94 [9.54, 10.44] | 2.18 [2.13, 2.29] | 4.54 | 1.25 |
| 524289 | 17 | 2 | 1.015 | 9.93 [9.32, 10.60] | 2.09 [1.98, 2.20] | 4.33 | 1.25 |
| 524289 | 17 | 3 | 0.994 | 9.95 [9.50, 10.23] | 2.09 [1.93, 2.25] | 4.32 | 1.24 |
| 1048575 | 17 | 1 | 0.997 | 9.82 [9.47, 10.25] | 2.30 [2.21, 2.38] | 4.59 | 1.25 |
| 1048575 | 17 | 2 | 0.989 | 9.81 [9.26, 10.08] | 2.19 [2.11, 2.25] | 4.62 | 1.27 |
| 1048575 | 17 | 3 | 0.975 | 9.32 [9.14, 9.97] | 2.17 [2.07, 2.25] | 4.53 | 1.23 |

All 27 session medians cleared 1.25× scalar and 1.00× automatic.
This result covers the exact fixed tagged rule only. The 32-byte packet
profile, general scripts, Rust wrappers and browser workers are outside
this experiment. Reduced copying does not reduce reserved session memory.
On this shared machine the absolute time varied between runs.
