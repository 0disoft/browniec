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

## Checked i32 arithmetic trial on the 3.50.0 SDK

The 3.46 experiment saved one dispatch by combining arithmetic with a
return. This trial keeps both instructions, both Fuel debits and all
polls. The VM calls `numeric::calc`, then `arithmetic::signed` for signed
addition and subtraction. This path tests for i64 overflow before computing
the result, checks the i32 interval and calls `scalar::fits` again. Two
verified i32 operands cannot overflow an i64 sum or difference. The trial
handled just these operations directly in `vm::execute` and checked the
i32 result once. Overflow still produces error 6 at the arithmetic site.

### Phase measurements

The [probe](../../tests/embed/abi5_tick_profile.py) ran on CPU 2 of an
Intel Core i5-12450H under Ubuntu 26.04.1 LTS, GCC 15.2.0, Fairy C 3.19.0.
The table uses the separate profiling run without a competing probe.
Measurements are raw mean ns per invocation over 500 ticks after 100
warmups. Final copy is per tick. The clock loop averaged 83.77 ns per
read. These intervals include instrumentation and scheduling noise.
Background load and frequency were uncontrolled.

| Case | Rows | Acquire | Admit | Stack | Before VM | VM | After VM | Drop | Write | Copy |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| same | 1 | 143.67 | 149.81 | 100.50 | 281.15 | 503.84 | 228.46 | 116.51 | 154.05 | 105.97 |
| same | 1000 | 100.49 | 95.19 | 71.33 | 180.69 | 265.71 | 169.99 | 88.13 | 109.21 | 9973.47 |
| alternate | 1 | 143.28 | 159.55 | 100.27 | 274.65 | 443.72 | 223.60 | 115.03 | 177.99 | 107.58 |
| alternate | 1000 | 138.98 | 138.08 | 93.33 | 242.80 | 419.26 | 212.00 | 107.85 | 146.86 | 14953.93 |
| stop | 1 | 110.96 | 114.33 | 76.56 | 201.85 | 287.92 | 177.80 | 93.16 | 0.00 | 0.00 |
| stop | 1000 | 105.23 | 102.98 | 74.03 | 189.15 | 287.21 | 173.67 | 91.03 | 114.25 | 0.00 |

The VM interval, including its initial poll, was the largest per-row
interval in each case. The probe does not isolate arithmetic from other
VM work. The stop workload traps at index floor(N/2) and skips the final copy.

### Paired tick durations

The [benchmark](../../tests/embed/abi5_tick_bench.c) alternates the order
of the two uninstrumented SDKs on each sample. Both use extension 12 with
preallocated event storage. Each run uses 100 warmups and 10,001 samples
per side for one row, 1,001 for 100 and 1,000 rows, and 501 for 4,096 rows.
Times in ns are medians of five per-run percentiles, baseline / trial.
Changes are medians of five paired percentage changes. Negative is faster.
The gate requires at least 10% lower median paired p95 for each 1,000-row
workload, no single-row or tail regression and the earlier 5% limit on
individual p95 regressions.

| Case | Rows | p95 ns | Δ p95 | p99 ns | Δ p99 | Five paired p95 changes |
|---|---:|---:|---:|---:|---:|---|
| same | 1 | 424 / 401 | -4.87% | 616 / 619 | -4.88% | -4.98%, -4.87%, -4.59%, -4.24%, -5.42% |
| same | 100 | 52550 / 49686 | -5.45% | 65211 / 60476 | -5.85% | -4.37%, -7.76%, -6.71%, -5.45%, -3.42% |
| same | 1000 | 543893 / 525085 | -3.51% | 630190 / 603095 | -4.30% | -4.63%, -3.15%, -3.59%, -3.46%, -3.51% |
| same | 4096 | 1996635 / 1936262 | -4.01% | 2071635 / 1997391 | -4.56% | -3.63%, -4.55%, -3.02%, -4.01%, -6.07% |
| alternate | 1 | 747 / 705 | -4.46% | 911 / 861 | -4.81% | -4.32%, -2.88%, -5.62%, -4.75%, -4.46% |
| alternate | 100 | 53651 / 51435 | -4.13% | 59882 / 60229 | -2.13% | -6.22%, -4.44%, -4.13%, -4.10%, -1.06% |
| alternate | 1000 | 515948 / 507650 | -4.12% | 555574 / 530657 | -3.56% | -4.23%, -4.12%, -1.61%, -4.06%, -5.25% |
| alternate | 4096 | 3052585 / 2760626 | -3.51% | 3357468 / 3199069 | -2.68% | -3.92%, -3.51%, -2.32%, -9.56%, -0.55% |
| stop | 1 | 733 / 708 | -3.34% | 821 / 779 | -2.82% | -3.10%, -3.41%, -3.34%, -2.03%, -4.92% |
| stop | 100 | 29588 / 28144 | -4.56% | 36210 / 32065 | -4.28% | -4.56%, -4.88%, -4.48%, -3.93%, -5.83% |
| stop | 1000 | 317783 / 307371 | -3.28% | 331162 / 320001 | -3.59% | -3.82%, -3.28%, -3.91%, -3.27%, -2.11% |
| stop | 4096 | 1321498 / 1286615 | -3.77% | 1347213 / 1312749 | -3.58% | -5.51%, -2.64%, -2.74%, -4.08%, -3.77% |

**Decision.** Discard the trial. None of the three 1,000-row workloads
reached the 10% gate in any run. The largest median reduction among them
was 4.12% for alternating handles. The shortcut still dispatches the
return and pays for the initial poll, admission, event staging and release.
A smaller arithmetic cost alone did not achieve the target.

Two individual p99s increased. In run 3 the 100-row alternating case
rose from 59,882 to 60,229 ns (+0.58%). In run 5 the single-row same case
rose from 616 to 619 ns (+0.49%). These small changes are within the
observed variability. The table's paired ratios can differ from the
ratio of the two separate medians. The one-minute load average ranged
from 9.39 to 10.81 at run starts.

The paired fixture compared complete arenas including unpublished bytes,
guest stops and stale handles. The separate interruption fixture passed
deadline, mid-tick release and in-flight revocation checks. Fairy C
verified the trial lock and type-checked 32 source files. The build
wrapper terminated during GCC compilation. Its separate compiler process
finished linking the trial library, which was used directly for the
measurements. No candidate SDK was packaged or subjected to the full
SDK suite. The temporary engine and trial library were removed.

| Linux AMD64 library | SHA-256 |
|---|---|
| Unchanged baseline | `3dda70e8d4bff8f13191385b0d36eda07093cea6f911ebcb44a0875d2036740c` |
| Discarded trial | `ec539fd9f44bd3c85541d7187011abaea42c47db00232a7bf75c1106e4f00527` |

### Reproduction

Use a disposable checkout of `c3850618` with the pinned toolchain and a
verified baseline staged in `$base`. Build the phase probe from that
baseline using the commands in the 3.46 section. For the candidate, replace
the opening constant-load branch in `tools/abi5/vm.fy` immediately after
the local variables dst, a and b with the following block.

```text
if((op==2 || op==3) && code[ins.logical_a as usize].tag==1){
    // Both operands are verified i32 cells, so the intermediate fits i64.
    let i64 x=r[a];
    let i64 y=r[b];
    let i64 sum=if(op==2){x+y}else{x-y};
    if(!scalar::fits(sum,1)){return ir::event(0,used,sites[pc],6,0);}
    r[dst]=sum;
}else if(op==1){r[dst]=constants[ir::constant_slot(ins) as usize];}
```

Use a fresh output directory. The temporary measurement source extends
the same sorted samples with p99 without changing the timed loop.

```sh
set -eu
out=build/tick-i32
mkdir -p "$out"
python3 -B tools/build-abi5.py --candidate "$out/trial"
export BC5_BASELINE="$PWD/$base/native/lib/libbrownie.so.5"
export LD_LIBRARY_PATH="$PWD/$out/trial/native/lib"
flags="-O2 -std=gnu11 -Wall -Wextra -Werror -Iinclude"
gcc $flags tests/embed/abi5_tick_interrupt.c -L"$LD_LIBRARY_PATH" -lbrownie -o "$out/interrupt"
"$out/interrupt"
sed -e 's/change=%.2f%%/p99_ns=%lu\/%lu/' \
    -e 's/100.0\*((double)samples.*-1));/samples[0][count*99\/100],samples[1][count*99\/100]);/' \
    tests/embed/abi5_tick_bench.c > "$out/tail.c"
gcc $flags -DPAIR_SDK "$out/tail.c" -L"$LD_LIBRARY_PATH" -lbrownie -ldl -o "$out/pair"
for run in 1 2 3 4 5; do taskset -c 2 "$out/pair" > "$out/run$run.txt"; done
```

## 3.51.0 Fuel verification baseline

The [Fuel comparison](abi5-web.md#tick-fuel-baseline-in-351) adds verification
only. The 3.50.0 and 3.51.0 Linux AMD64 native libraries shared SHA-256
`3dda70e8d4bff8f13191385b0d36eda07093cea6f911ebcb44a0875d2036740c`.
The reference libraries and both Wasm modules also matched their respective
3.50.0 builds byte for byte. The engine review classified the source
snapshot as version-only.

On Ubuntu AMD64, Intel Core i5-12450H, Fairy C 3.30.0, the paired
benchmark ran five times on CPU 2 during the browser build. Median paired
p95 changes across the twelve conditions ranged from −0.88% to +1.22%.
For 1,000 rows they were +0.04% (same), −0.44% (alternate) and +0.28%
(stop). Identical binaries and concurrent compilation make these timing
differences useful only as a noise control. No optimization was selected.

Use absolute paths to the old and new bundle directories for this check.

```sh
gcc -O2 -std=gnu11 -Wall -Wextra -Werror -DPAIR_SDK -Iinclude \
    tests/embed/abi5_tick_bench.c -L"$candidate/native/lib" -lbrownie -ldl -o build/pair351
for run in 1 2 3 4 5; do
    BC5_BASELINE="$base/native/lib/libbrownie.so.5" LD_LIBRARY_PATH="$candidate/native/lib" \
        taskset -c 2 build/pair351 >"build/pair351-$run.txt"
done
```
