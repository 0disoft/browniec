# Pre-migration performance controls for 3.70.0

The [historical 880 pairs](abi5-370-native-baseline.csv) and the
[new 880 pairs](measurements/abi5-370/pairs.csv) each compare identical
native binaries. In the new run the 22 median candidate/base ratios
range from 0.967 to 1.034. Shipping measured 319.63 ns versus 81.55 ns
historically. Do not use a ratio across these sessions as a regression
estimate. Keep the [rule](abi5-370-rule-baseline.md) and
[binary](abi5-370-binary-baseline.md) checks as correctness prerequisites.

## Repeat on Ubuntu AMD64

Use trusted, separately staged bundles. Set NODE_PATH to the existing
Playwright installation. Run sequentially. The output directory must be new.

```sh
base=$(dirname "$(realpath build/sdk5)")
out=build/bench-control
python3 -B tools/bench-abi5-baseline.py "$base" "$out"
taskset -c 0,2,4,6 node tools/web/measure-ticks.cjs "$base" --profile > "$out/profile.jsonl"
python3 -B tools/web/summarize-ticks.py "$out/profile.jsonl" "$out/profile.csv"
taskset -c 0,2,4,6 node tools/web/bench-transfer.cjs > "$out/transfer.json"
```

Recorded on Ubuntu 26.04.1, i5-12450H, GCC 15.2, Node 26.15.1 and
Chrome 159.0.8154.112. See [identities and statistics](measurements/abi5-370/summary.json).
SDK sizes are summed regular file bytes excluding symlinks. The native
CLI is a script. The measurement binaries are outside the SDK.

## Attribution

The [runner](../../tools/bench-abi5-baseline.py) accepts an optional
`--candidate B --axis toolchain`. Use the same examples, CPU, host sources,
flags and public header. Check the build logs and host source diff manually.
Receipts cannot identify every shim or compiler flag. The axis guard checks
library hashes, public headers, staged Fairy files and compiler revisions.

| Axis | Pair to run | Allowed interpretation |
|---|---|---|
| control | A vs a separate copy of A | Session noise |
| toolchain | A vs B with unchanged staged Fairy files and a new compiler | Toolchain including runtime, only if host and flags are fixed |
| migration | A vs B when both compiler and Fairy files changed | Combined migration cost |
| brownie | B vs optimized C under B's compiler | Brownie delta after reviewing build inputs |

If the new compiler needs syntax changes, keep B as a minimal port. If
possible build that same source with the old compiler as a bridge. Without
this bridge or identical sources, leave compiler-only attribution unknown.
Repeat control and reversed pairs before adopting a change. The original
drivers use CPU 2, thread CPU time, four warmups and 40 alternating pairs
per key. Only the paired columns are interleaved across libraries. Lifecycle
and web runs measure one SDK at a time. Repeat those for each candidate.

## Native phases

The [phase driver](../../tools/bench-abi5-phases.c) uses MONOTONIC_RAW,
201 samples and nearest-rank percentiles. The empty interval median is
36 ns and is not subtracted. First and repeat mean the first two calls
per fresh plan in an already running process. CSV writes occur outside
the intervals. See [raw latency](measurements/abi5-370/latency.csv).

| Phase | p50 ns | p95 ns | p99 ns |
|---|---:|---:|---:|
| Compile inc | 54212 | 62422 | 79737 |
| Approve | 98 | 150 | 208 |
| First | 415 | 725 | 1124 |
| Repeat | 299 | 485 | 515 |
| Approve with range proof | 40781 | 49139 | 69005 |
| Reject outside range | 128 | 226 | 321 |

For add, range and chain the CSV holds whole 4096-call blocks. Summary
values are per-call block averages. The paired range-minus-add median
was 5.91 ns. Chain-minus-add divided by eight was 41.73 ns per extra
source addition. This includes VM dispatch, arithmetic, register access
and metering. It cannot isolate dispatch or count fused instructions.
The 1 MiB sum returned 133693440 with equal Fuel. Median throughput was
239, 1094, 1473 and 1491 MiB/s for scalar, SSE2 ceiling, AVX2 and auto.

[Import counts](measurements/abi5-370/imports.csv) come from a separate
single-threaded glibc executable. It counts marked malloc/calloc calls,
tracks requested live bytes through free, and sums memcpy and checked
memcpy lengths. Peak includes earlier live objects. No stack, allocator
overhead, unmarked allocations, inline copies or RSS are inferred.
Compile requested two allocations, peaking at 170652 bytes. The first
and second calls made no observed allocations. A complete 1 MiB body
showed zero imported copy bytes versus 1048576 when split in half.
Recheck imported symbols before interpreting a new runtime.

## Web phases

[280 rounds](measurements/abi5-370/profile.csv) follow the
[Worker profiling protocol](abi5-364-profile.md). Use medians across five
rounds of 100 requests. For 1000 same-plan session steps, uninstrumented
p50/p95/p99 were 2.115/3.300/4.730 ms. The median instrumented mean
inside the Wasm export was 0.3514 ms including the adapter. Do not subtract
it from the uninstrumented latency.

The [transport control](../../tools/web/bench-transfer.cjs) sends a
transferable buffer to a dedicated Worker and receives only its length.
[Rows](measurements/abi5-370/transfer.json) are [bytes, round-trip ms],
100 samples per size after one warmup each. At 24000 bytes the median was
0.085 ms. This includes scheduling and acknowledgment, excludes rule
processing, and does not model full reply serialization.

## Cross-revision Chrome timing control for the 4.38 port

The pinned 3.70 Linux and language 24 host candidates ship identical JS,
Wasm and rule bytes. The ordinary --compare-web revision guard still applies.
Use --migration-pair only for this specific experiment. It verifies both
web manifests and all 32 executable and fixture files before starting Chrome.
Use trusted SDK roots and check their native receipts separately.

~~~sh
set -e
mkdir "$RESULTS"
for n in 1 2 3; do
    first=$BASE
    second=$PORT
    if [ "$n" = 2 ]; then first=$PORT; second=$BASE; fi
    taskset -c 0,2,4,6 node tools/web/measure-ticks.cjs "$first" \
        --migration-pair "$second/web" >"$RESULTS/$n.jsonl"
done
python3 -B tools/web/migration-pairs.py "$RESULTS/1.jsonl" "$RESULTS/2.jsonl" \
    "$RESULTS/3.jsonl" "$RESULTS/summary.csv"
~~~

Each run uses a fresh browser and two isolated pages. They share grants
prepared by the first SDK. Each of 28 cases gets five paired rounds of
100 samples per page. The first page runs first on odd rounds. Reverse
the SDKs in the middle run to expose page-order effects. Each reported
ratio is the median of five candidate/base p95 ratios after normalizing
direction. The last column counts runs above 1.05. Inspect all three
ratios, including the reversed run, before attributing any difference.
This experiment measures browser timing variation with identical code.
It does not measure compiler speed, native approval or changed Wasm.
