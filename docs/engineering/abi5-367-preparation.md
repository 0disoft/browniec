# Brownie C 3.67.0 · Two-plan Worker preparation

## Lifecycle

Enable the paired path with `session.prepare({generation, plans, shareModule: true})`.
The default retains separate module loads. The paired path validates the two independent bundles, fetches scalar.wasm
relative to the current SDK, and runs the existing Fairy inspection once.
The scalar loader checks the module imports, exports, start section and
memory limits before constructing either instance. The module is local to
one approval. Both openModule calls allocate separate Wasm instances.
Each instance initializes its stack and owns its memory, input views,
current plan and events. Both rules must compile and pass their own
Fuel proofs before a snapshot can replace the current one.

A failed candidate Worker is terminated. The caller can continue to use
the previously approved snapshot. Neither the host nor the Worker retains
a reusable failed promise. Recovery prepares new instances. Two plans
still require 32 MiB of linear memory, and old and new sessions overlapping
during replacement can occupy 64 MiB.

## Verification

The local verification server instruments a copy of the actual loader.
It counts fetch and WebAssembly.compile calls, and uses object identity
to count compiled modules, memory objects and backing buffers. Probes
run separately from performance measurements. The test prepares move
and damage, rejects a replacement with insufficient Fuel for its second
plan, and checks the original session again. It then loads a second SDK
URL namespace with the same files and checks both live sessions. This
exercises URL isolation without pretending that the two copies are
different releases.

## Reproduction

Use a fresh candidate directory with the v3.66 baseline available separately.
Set NODE_PATH for Playwright and use the installed Chrome channel.

```sh
BASE=build/v366-stage6
C=build/v367-stage7-final
python3 -B tools/build-abi5.py --candidate "$C"
python3 -B tools/web/build.py --candidate "$C"
node tools/web/verify.cjs --sdk "$C/native" --web-dir "$C/web"
taskset -c 0,2,4,6 node tools/web/measure-ticks.cjs "$BASE" --compare-web "$C/web" --prepare-pairs > "$C/paired.jsonl"
python3 -B tools/web/summarize-ticks.py "$C/paired.jsonl" "$C/paired.csv"
```

The benchmark uses a single Chrome process and two isolated pages served
from separate URL paths on loopback. Each of five rounds includes twelve
approval pairs with alternating order. Every trial starts a new Worker,
approves two plans, then runs one first tick and 100 timed ticks with
1000 alternating move and damage steps. Each tick has a 5000 Fuel budget.
Only ordinary object replies are used. Result values, charges and the
24000-byte request are checked separately from timing.

Preparation includes Worker startup, module loading and approval. Module
imports on the host precede the clock. Browser caching is permitted, so
the comparison describes repeated local preparation. It does not quantify
cold network fetches, browser-internal native compilation or process RSS.

## Selection

On Ubuntu 26.04.1, i5-12450H, Chrome 159.0.8154.112, the initial
[paired measurements](abi5-367-measurements.csv) and an independent
[confirmation](abi5-367-confirmation.csv) used the same shared-module
prototype and the v3.66 default SDK. Each set contains 60 trials per
version. Values below are medians in milliseconds. The percentile columns
in the raw files are calculated within each 100-tick trial. Preparation
and first-tick times are separate. Negative changes indicate lower latency.

| Trial set | Metric | 3.66 | Shared | Change |
|---|---|---:|---:|---:|
| Initial | Prepare | 90.445 | 76.485 | -15.43% |
| Initial | First tick | 17.343 | 16.935 | -2.35% |
| Initial | Repeated p50 | 5.810 | 5.538 | -4.69% |
| Initial | Repeated p95 | 9.828 | 9.323 | -5.14% |
| Initial | Repeated p99 | 12.200 | 11.903 | -2.44% |
| Confirmation | Prepare | 49.970 | 39.225 | -21.50% |
| Confirmation | First tick | 8.775 | 8.648 | -1.45% |
| Confirmation | Repeated p50 | 2.620 | 2.730 | +4.20% |
| Confirmation | Repeated p95 | 4.075 | 4.433 | +8.77% |
| Confirmation | Repeated p99 | 6.060 | 6.428 | +6.06% |

**Keep sharing opt-in.** Both runs met the 10% preparation target. The
confirmation run did not meet the no-regression condition for repeated
execution. System load varied considerably and the measurements cannot
identify a causal slowdown. Use within-run comparisons only. The first
Chrome functional run timed out during sprite verification under memory
pressure and passed on retry without changes to the deadlines.

## Final option check

The [final build](abi5-367-final.csv) was measured separately with
`shareModule: true` against v3.66.0. The preparation reduction ranged
from 17.68% to 27.90% across all five rounds. Repeated p99 increased in
three of the five rounds despite a lower overall median. The earlier
confirmation and this variation support keeping the default unchanged.

| Metric | 3.66 | 3.67 opt-in | Change |
|---|---:|---:|---:|
| Prepare | 64.2025 | 49.7650 | -22.49% |
| First tick | 11.9225 | 11.5300 | -3.29% |
| Repeated p50 | 3.2150 | 3.1950 | -0.62% |
| Repeated p95 | 6.2325 | 5.5325 | -11.23% |
| Repeated p99 | 8.7525 | 8.5075 | -2.80% |

Final browser checks observed one fetch and one compiled module per
shared pair, two of each by default, and two independent 16 MiB memory
objects in both cases. The single-plan option used one instance. Loader
tests rejected an HTTP 503 and invalid Wasm without automatic retry,
then succeeded on a new explicit call. Direct custom URLs still worked.
