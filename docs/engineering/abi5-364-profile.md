# Brownie C 3.64.0 · Single Worker costs on Ubuntu

## Reproduction

Use the native and browser SDKs staged together. The commands below use a
fresh candidate directory. Set NODE_PATH to the Playwright installation.

```sh
C=build/v364-stage4
python3 -B tools/build-abi5.py --candidate "$C"
python3 -B tools/web/build.py --candidate "$C"
taskset -c 0,2,4,6 node tools/web/measure-ticks.cjs "$C" --profile > "$C/profile.jsonl"
python3 -B tools/web/summarize-ticks.py "$C/profile.jsonl" "$C/profile.csv"
```

[Per-round CSV](abi5-364-measurements.csv) from Ubuntu 26.04.1, i5-12450H,
Chrome 159.0.8154.112 headless, cross-origin isolated, Fairy C 3.30.0.
One browser process, separate baseline and instrumented pages. Each of
28 conditions has five rounds per variant, alternating which runs first.
Each round uses fresh approval, a separate first tick and 100 timed ticks.
Checks on results and actual Fuel are outside the timed interval. Baseline
uses the original SDK files. The local diagnostic server checks the hashes
of the probed modules and Wasm, then inserts JS timers only in memory.
A missing or ambiguous insertion marker fails the benchmark.

- Same uses move(10,3). Alternate starts with move and alternates with
  damage(10,3). Only session can alternate. At one row it only runs move.
- Stop traps on move(2147483647,1) at zero-based floor(N/2). A successful
  step uses 5 Fuel, the trap uses 4. The host receives no successful prefix.
- Bytes uses ledger with one record, hex 464201010102000390. Its result is
  1536n, bound 99 and spend 98. This measures repeated small packets only.
- Session prepares two instances even when only one plan is called.
  fuelBatch prepares one. Each instance has 16 MiB linear memory. The
  probe verifies instance count and memory size against the staged build.
  mainHeapPeak is the maximum sampled page JS heap after requests. Prior
  allocations contribute. Worker heap, GC attribution and process peak are
  unmeasured. transferBytes counts only the outgoing ArrayBuffer (24 bytes
  per numeric step, 21 per session packet, 25 per fuelBatch packet). Reply
  clone size is unknown. One execution message per tick. The diagnostic
  trace is fetched once after timing, independently of the result payload.

## Reading the clocks

Each phase uses elapsed time on its own clock. Times in the CSV are ms.
Baseline phase cells are empty. Round means exclude the first request.

| Field | Interval |
|---|---|
| pack | Host validation and packing inside packRows or packSteps |
| decode | Worker dispatch through request validation and decoding up to runShared |
| write | Scalar adapter argument checks and cell writes or packet copy |
| wasm | Capped Wasm export call including the adapter and VM |
| read | Status, event reads, value decoding and JS event creation |
| assemble | Remaining Worker time in the shared loop and response construction including budget accounting, dispatch and timer overhead |
| post | Synchronous Worker postMessage call for the result |
| check | Host message handler through promise completion including session report checks |
| residual | Signed end-to-end remainder including unassigned host work, delivery, scheduling and clock resolution |

The residual is computed from round means. It cannot isolate the transport
cost. Per-step timers perturb JIT decisions and add work proportional to the
number of executed rows. One-row phase values approach clock resolution.
Use probe-off p95 for adoption decisions. Phase values guide experiments.

## Results

Each p95 is the median of five round p95s. Delta is the median paired
percentage change in **mean** latency with timers enabled. Variance is
substantial. For example, probe-off 4096 same session p95 ranged from
6.850 to 20.515 ms. All rounds are retained. Compare future candidates
with a fresh interleaved control on the same machine.

| Rows | Work | Mode | p95 off | p95 on | Mean delta |
|---:|---|---|---:|---:|---:|
| 1 | alternate | session | 0.075 | 0.090 | -2.2% |
| 1 | bytes | fuelBatch | 0.120 | 0.120 | +2.7% |
| 1 | bytes | session | 0.120 | 0.155 | +6.0% |
| 1 | same | fuelBatch | 0.090 | 0.105 | +18.5% |
| 1 | same | session | 0.160 | 0.105 | -0.7% |
| 1 | stop | fuelBatch | 0.105 | 0.075 | +10.8% |
| 1 | stop | session | 0.090 | 0.105 | +14.5% |
| 100 | alternate | session | 0.610 | 0.775 | +30.8% |
| 100 | bytes | fuelBatch | 0.960 | 1.075 | +29.6% |
| 100 | bytes | session | 0.920 | 1.115 | +16.9% |
| 100 | same | fuelBatch | 0.775 | 0.905 | +26.3% |
| 100 | same | session | 0.740 | 0.820 | +43.7% |
| 100 | stop | fuelBatch | 0.465 | 0.475 | +23.1% |
| 100 | stop | session | 0.415 | 0.505 | +28.5% |
| 1000 | alternate | session | 2.795 | 3.750 | +37.8% |
| 1000 | bytes | fuelBatch | 2.815 | 4.050 | +36.5% |
| 1000 | bytes | session | 3.390 | 3.945 | +25.7% |
| 1000 | same | fuelBatch | 2.495 | 3.390 | +43.1% |
| 1000 | same | session | 2.935 | 3.740 | +36.1% |
| 1000 | stop | fuelBatch | 1.165 | 1.550 | +57.2% |
| 1000 | stop | session | 1.280 | 1.900 | +51.0% |
| 4096 | alternate | session | 8.270 | 11.645 | +47.1% |
| 4096 | bytes | fuelBatch | 10.355 | 14.785 | +37.4% |
| 4096 | bytes | session | 11.645 | 15.605 | +34.0% |
| 4096 | same | fuelBatch | 9.630 | 10.750 | +52.1% |
| 4096 | same | session | 7.450 | 15.820 | +43.3% |
| 4096 | stop | fuelBatch | 2.845 | 4.625 | +79.4% |
| 4096 | stop | session | 3.300 | 5.015 | +60.0% |

## Decisions for the next experiments

The following phase times are medians of instrumented round means in ms.
Independent medians need not sum to the median total.

- **3.65, prototype fixed numeric staging.** In 4096 alternating steps,
  packing took 0.988, decoding 0.341 and cell staging 1.315. With 4096
  same steps, session packing took 1.036 versus 0.367 for fuelBatch.
  Prioritize the per-step arrays in the scalar adapter and session packing.
  Keep full validation before execution. The timings do not identify the
  fraction attributable to allocation or prove that reuse will be faster.
- **3.66, prototype compact success replies.** Synchronous reply posting
  took 1.477 for 4096 alternating steps and 1.663 for same session steps.
  With a middle trap the same session sent a single failure in 0.018.
  Measure reconstruction on the host and keep the failure path unchanged.
  The 2.414 residual for alternating steps cannot be credited to this change.
- **Keep packet measurements separate.** The 4096 ledger session spent
  5.668 inside Wasm calls versus 1.408 for alternating numeric rules.
  Ledger uses 98 Fuel per row versus 5. This experiment cannot identify
  the cost of parsing larger packets or isolate interpreter dispatch.

Both prototypes require unchanged semantics, a 10% p95 improvement at
1000 applicable rows and checks for small-input and tail regressions
before adoption. No optimization was enabled in this checkpoint.
