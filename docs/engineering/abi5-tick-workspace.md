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

## Native tick phase probe and paired trial, 3.46.0

Ubuntu 26.04.1 LTS AMD64, Core i5-12450H, CPU 2, GCC 15.2.0.
The baseline was the 3.45.0 native shared library above. Each measured
side uses extension 12 with preallocated event storage. Same repeats
addition. Alternate switches add and subtract handles each row. Stop
overflows i32 addition at zero-based index floor(N/2). Reported times
include all work up to the stop. A separate stale-handle check runs
outside the timed region. The fixture compares full arenas including
unpublished bytes, every event, stop report and actual Fuel.

### Instrumentation

The probe builds a disposable native host from the staged generated C,
with no instrumentation in the SDK. The table shows raw mean nanoseconds
per phase over 500 ticks of 1,000 requests after 100 warmups. Copy is
per **tick**. Other columns are per invocation. Start and end marks use
CLOCK_MONOTONIC_RAW. A clock read averaged 62.61 ns in a separate loop,
so the shorter intervals are near the measurement floor. The clock cost
varies with load. Do not sum these figures to predict uninstrumented p95.

| Case | Acquire | Limits and admit | Stack | Before VM | VM | After VM | Drop and debit | Event write | Copy per tick |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Same | 98.52 | 99.13 | 67.69 | 175.36 | 275.54 | 157.01 | 81.01 | 105.55 | 12839.41 |
| Alternate | 83.59 | 78.56 | 59.51 | 148.93 | 248.74 | 142.21 | 73.67 | 90.13 | 9765.88 |
| Stop | 73.43 | 65.67 | 52.21 | 129.27 | 187.47 | 127.30 | 66.51 | 78.58 | 0 |

The VM was the largest interval in all three workloads. The trial
extended the existing copy-and-return fusion to numeric operations whose
immediate successor returns their result. It dispatched numeric operations
early and skipped the second dispatch only after successful evaluation at
depth zero with enough Fuel and no intervening poll. The independent
return instruction stayed available for branches. No registry, staging,
deadline or revocation check was removed.

### Uninstrumented comparison

Five runs use the warmups, sample counts and paired alternating order
described above. Before and after are medians of p95 tick durations
in ns. The change column is the median of five paired percentages.
Background load and CPU frequency were uncontrolled.

| Case | Rows | Before | After | Change | Paired changes (%) |
|---|---:|---:|---:|---:|---|
| same | 1 | 556 | 530 | -4.36% | -3.64, -4.68, -3.99, -4.36, -5.19 |
| same | 100 | 39900 | 38027 | -4.46% | -4.05, -4.69, -4.32, -4.50, -4.46 |
| same | 1000 | 463000 | 448718 | -3.84% | -3.68, -3.08, -5.60, -4.81, -3.84 |
| same | 4096 | 1811263 | 1699024 | -4.68% | -4.49, -6.20, -4.68, -4.79, -4.50 |
| alternate | 1 | 416 | 394 | -4.10% | -5.29, -4.22, +1.00, -4.05, -4.10 |
| alternate | 100 | 40541 | 37278 | -5.69% | -5.69, -8.05, -10.35, -5.21, -4.66 |
| alternate | 1000 | 468755 | 444762 | -5.12% | -4.77, -5.12, -5.37, -5.07, -5.20 |
| alternate | 4096 | 2705040 | 2551063 | -5.66% | -6.67, -5.26, -4.60, -5.66, -5.69 |
| stop | 1 | 490 | 477 | -2.65% | -2.14, -2.65, +7.92, -3.77, -3.49 |
| stop | 100 | 21660 | 20508 | -5.32% | -4.86, -5.08, -5.60, -5.77, -5.32 |
| stop | 1000 | 227792 | 216654 | -5.07% | -5.27, -4.50, -6.51, -5.07, -4.89 |
| stop | 4096 | 866849 | 826639 | -4.64% | -3.54, -5.63, -5.28, -3.45, -4.64 |

**Decision.** Keep the original VM and performance rating. No 1,000-row
case reached a median 10% reduction. The one-row stop regressed 7.92%
in run three, above the 5% limit. Both builds passed full arena comparison
and the midpoint release, revocation, deadline and guest error checks.
The allocation probe counted zero malloc calls per 100 workspace ticks
and 100 per 100 allocating ticks at every size and workload.

The rejected native library SHA-256 was
`b97886689927270634ca12cadb3e9b0a9f703e4d02d181104d82d371b0d2de84`.
The final 3.46.0 native library is byte-identical to 3.45.0.
The trial is excluded from the SDK. A comparison against the final
library therefore serves as a control. Use a distinct Linux candidate
for subsequent paired trials. Build and run from the repository root
with paths to separately staged native SDKs.

```sh
base=build/v345/candidate
candidate=build/v346/base
out=build/tick-check
mkdir -p "$out"
export BC5_BASELINE="$PWD/$base/native/lib/libbrownie.so.5"
export LD_LIBRARY_PATH="$PWD/$candidate/native/lib"
flags="-O2 -std=gnu11 -Wall -Wextra -Werror -Iinclude"
bench=tests/embed/abi5_tick_bench.c
python3 -B tests/embed/abi5_tick_profile.py "$base/.build/native" "$out/probe"
gcc $flags -DPROFILE_TICK "$bench" "$PWD/$out/probe/probe.so" -o "$out/profile"
taskset -c 2 "$out/profile"
gcc $flags -DCOUNT_ALLOCATIONS "$bench" -L"$LD_LIBRARY_PATH" -lbrownie -o "$out/alloc"
taskset -c 2 "$out/alloc"
gcc $flags tests/embed/abi5_tick_interrupt.c -L"$LD_LIBRARY_PATH" -lbrownie -o "$out/interrupt"
"$out/interrupt"
gcc $flags -DPAIR_SDK "$bench" -L"$LD_LIBRARY_PATH" -lbrownie -ldl -o "$out/pair"
for run in 1 2 3 4 5; do taskset -c 2 "$out/pair"; done
```

The interruption fixture uses Linux clock interposition only in its
own process. It releases a pinned handle during the first row and
checks rejection at the next lookup. It also forces a deadline and
revokes an ABI plan during execution. Neither timing nor allocation
measurements use that fixture.
