# ABI 5 engine tick workspace measurements, 3.37.0

The [fixture](../../tests/embed/abi5_tick_bench.c) runs the shipped
`bc5_engine_tick` and extension 12 v1 `tick_into` in the same process.
Each request adds the same two signed i32 values using a live handle
with a proven bound of five Fuel. Both paths include handle lookup,
execution, staging and final publication. The workspace is allocated
once outside the timed region. The fixture compares full arenas on
success and on a stale handle at the midpoint, including untouched
events, the stop report and spent Fuel.

Ubuntu 26.04.1 LTS AMD64, Core i5-12450H, CPU 2, GCC 15.2.0.
Native libbrownie.so.5 SHA-256
`3dda70e8d4bff8f13191385b0d36eda07093cea6f911ebcb44a0875d2036740c`.

```sh
python3 -B tools/build-abi5.py
export LD_LIBRARY_PATH="$PWD/build/sdk5/lib"
for mode in alloc time; do
  flag=
  if [ "$mode" = alloc ]; then flag=-DCOUNT_ALLOCATIONS; fi
  gcc -O2 -std=c11 -Wall -Wextra -Werror $flag -Ibuild/sdk5/include \
    tests/embed/abi5_tick_bench.c -Lbuild/sdk5/lib -l:libbrownie.so.5 -o build/tick-$mode
done
build/tick-alloc
for run in 1 2 3 4 5; do taskset -c 2 build/tick-time; done
```

The glibc malloc probe counted 100 calls for 100 legacy ticks and zero
for 100 workspace ticks at each size. Timing uses a separate executable
without interposition. Each run warms up 100 ticks per size and alternates
call order in each pair. Samples per path are 10,001 for one row, 1,001
for 100 and 1,000 rows, and 501 for 4,096 rows. Times are nearest-rank
p95 nanoseconds per complete tick. The first two columns of measurements
are medians across runs. Changes use paired p95 ratios, negative is faster.

| Rows | Legacy ns | Workspace ns | Median change | Five paired changes |
|---:|---:|---:|---:|---|
| 1 | 424 | 391 | -5.21% | -5.21%, -5.61%, -7.78%, -4.64%, -4.84% |
| 100 | 48773 | 48812 | -0.52% | -0.52%, -1.95%, +0.08%, -0.75%, -0.27% |
| 1000 | 414325 | 416387 | +0.47% | +0.79%, +0.47%, -1.55%, +0.50%, -0.21% |
| 4096 | 1819174 | 1810044 | +0.19% | +3.63%, +1.82%, -0.50%, -0.59%, +0.19% |

The single-row path met the 5% regression limit in all five runs.
The 1,000-row p95 did not improve by 10% in any run. The workspace
remains opt-in. One allocation is saved per tick, while all per-row
checks, VM work and the final copy remain. Concurrent machine activity
and frequency variation were uncontrolled. These results do not predict
other rule mixes or isolate the cost of individual VM operations.
