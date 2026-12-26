# Verified tag table measurements, 2026-12-26

Brownie C 4.7.0, ABI 6, Fuel 5, Fairy C 4.38.0, Ubuntu 26.04.1 AMD64,
Intel Core i5-12450H, logical CPU 2, GCC 15.2.0. Library SHA-256
`5b48cb5948cceaa95c54bc3b1566cbec0c1c03fd117b94aa55fcbc0179bb94a5`.

Build the [development SDK](../embedding/abi6.md) and run from the repository root.

~~~sh
gcc -std=c11 -Wall -Wextra -Werror -O2 -Ibuild/sdk6/include tests/abi6/table.c \
  -Lbuild/sdk6/lib -Wl,-rpath,"$PWD/build/sdk6/lib" -lbrownie -o build/sdk6/check-table
build/sdk6/check-table
for run in 1 2 3; do taskset -c 2 build/sdk6/check-table --bench; done
~~~

The [consumer](../../tests/abi6/table.c) checked all 256 tags for each of
16 configurations. All 4,096 paired runs agreed on decision, winner and
logical report excluding the physical skip count. Additional cases cover
a misleading hint, variable miss cost, first failure, ties, VM ceilings,
truncated trace, stale generation and revocation.

The benchmark repeats tag 7 on the same approved plan with full traces.
Hits are rounded to the nearest rule. Zero and one percent therefore
coincide for small tables. Only run time is compared. One warm-up pair
precedes 11 alternating pairs, each with floor(16000 / rules) calls.
[Raw run medians](abi6-tag-table.csv) include one separate approval timing
per configuration and run, excluding compilation. The table shows the
median of three within-run percentage savings and the observed range.
Negative savings indicate slower execution.

| Rules | Target % | Hits | Median saving % | Range % | Median indexed approval ms |
|---:|---:|---:|---:|---:|---:|
| 1 | 0 | 0 | 66.71 | 63.57 to 67.01 | 0.46 |
| 1 | 1 | 0 | 66.43 | 63.81 to 67.81 | 0.32 |
| 1 | 50 | 1 | -0.05 | -5.15 to 6.65 | 0.27 |
| 1 | 100 | 1 | -2.36 | -3.67 to -1.31 | 0.28 |
| 8 | 0 | 0 | 87.00 | 86.99 to 87.37 | 2.01 |
| 8 | 1 | 0 | 87.51 | 86.15 to 87.70 | 1.89 |
| 8 | 50 | 4 | 42.64 | 31.20 to 43.46 | 2.08 |
| 8 | 100 | 8 | -0.03 | -1.93 to 1.97 | 2.12 |
| 64 | 0 | 0 | 90.22 | 89.05 to 90.78 | 16.76 |
| 64 | 1 | 1 | 89.31 | 87.59 to 89.98 | 18.25 |
| 64 | 50 | 32 | 46.27 | 44.20 to 46.94 | 16.26 |
| 64 | 100 | 64 | -4.08 | -16.65 to 1.68 | 22.67 |
| 256 | 0 | 0 | 90.85 | 90.26 to 90.86 | 69.73 |
| 256 | 1 | 3 | 90.12 | 89.72 to 90.91 | 62.16 |
| 256 | 50 | 128 | 43.28 | 40.85 to 45.81 | 72.12 |
| 256 | 100 | 256 | 3.78 | -0.04 to 4.61 | 50.51 |

The sparse 64 and 256 rule workloads exceeded the 20% target in each run.
Approval work is substantial and full-hit results vary across runs on this
shared machine. The final build bypasses the skip loop tests when the entire
mask is empty. The 64-rule full-hit case still lost up to 16.65% in one run.
Use an indexed grant for reused sparse tables only. Sequential approval
avoids the extra 10 KiB and certification cost. These measurements do not
predict one-shot CLI or general graph performance.
