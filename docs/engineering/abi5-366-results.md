# Brownie C 3.66.0 · Packed success replies

## What changed

The shared Worker loop still constructs normal events and stops on the
first non-return. Only a complete success with at least 256 steps is
eligible for an optional transfer. The Worker validates the output identity,
writes fixed-width records, and transfers one ArrayBuffer. The receiving
client checks the format, byte count, generations, expected slots, scalar
types, canonical cells, individual bounds, total charge and shared budget.
It restores the public return events before resolving the request. The
client and Worker use the same version of typed-batch.mjs.

The cutoff is an initial design choice between the 100 and 1000 row test
sizes. It is not an empirically tuned crossover. For usage see the
[JS option](abi5-web.md#packed-worker-results).

## Correctness

The Chrome test in tools/web/verify-results.cjs compares complete public
reports with the option off and on. It observes the raw message before
the client decodes it, including the change from 255 to 256 rows.
Coverage includes bool, signed i32 minimum, i64 endpoints, u64 maximum,
ledger input, two interleaved plans and 4096 rows. Middle fail, trap and
deferred responses have one stop event and no successful prefix.
Cancellation after dispatch leaves spend unknown.

The test corrupts nine real session responses, changing the format,
length, slot, output tag, signed cell, per-event Fuel, plan generation,
snapshot generation or total spend. Each case terminates the session
without publishing events. Recovery requires fresh approval and never
resends the interrupted tick.

## Reproduction

Use the original v3.65.0 SDK as BASE, with the fixed-input experiment
disabled. Set NODE_PATH to the Playwright installation. Start with an
unused candidate directory.

```sh
BASE=build/v365-stage5
C=build/v366-stage6
python3 -B tools/build-abi5.py --candidate "$C"
python3 -B tools/web/build.py --candidate "$C"
node tools/web/verify.cjs --sdk "$C/native" --web-dir "$C/web"
taskset -c 0,2,4,6 node tools/web/measure-ticks.cjs "$BASE" --compare-web "$C/web" --packed-results > "$C/paired.jsonl"
python3 -B tools/web/summarize-ticks.py "$C/paired.jsonl" "$C/paired.csv"
```

## Measurement protocol

[Per-round measurements](abi5-366-measurements.csv) on Ubuntu 26.04.1,
i5-12450H, Chrome 159.0.8154.112 headless with cross-origin isolation.
Both SDKs have identical scalar.wasm bytes and use the same rules, inputs
and budgets as the [3.64 profile](abi5-364-profile.md). One Worker per
stream. Two pages in one browser process, no timing probes. Five rounds
alternate variant order. Each fresh approval has one first call followed
by 100 measured calls per condition. The timer includes response encoding,
delivery, validation and event reconstruction. Value, Fuel, stop position
and transport assertions run after timing.

The candidate column identifies 3.66 with packedResults enabled. The
replyBytes column counts only transferred buffers, excluding the envelope
and structured-clone traffic. Zero means no transferred reply buffer.
Successful 1000 and 4096 row requests transfer 20000 and 81920 bytes.
The experiment does not measure the size of the old serialized objects.
The one-row alternate case only visits the first plan.

The adoption criteria are 10% lower p95 median across five rounds at every
applicable 1000-row success workload, no round more than 5% slower and no
repeatable small-input, tail or stop regression. Negative change means lower
latency. Worst is the largest paired p95 change. Unchanged small and
stopped requests are controls for measurement variability.

### Interrupted attempts

Two attempts stopped with Worker deadlines. The first stopped during the
v3.65.0 baseline at 4096 alternating rows in round 4, the second during the
v3.66.0 candidate at one same-key row in round 3. The machine showed
high memory pressure and nearly full swap. The cause was not isolated.
[All completed observations from those attempts](abi5-366-interrupted.csv)
are retained separately, including the partial rounds. Neither attempt
is a complete comparison. All five fully recorded rounds across these
two attempts showed faster candidate p95 for each 1000-row success
condition. Stop timing was variable in both directions. A fresh comparison
used the same deadlines, inputs, order and validation after a cooldown.

## Decision

**Keep packedResults opt-in.** The complete run had 28 conditions, two
variants, five rounds and 100 timed requests per round (28000 requests).
Median p95 fell 14.6–48.0% across the five successful 1000-row conditions.
However, one same-key session round was 21.2% slower and one ledger
fuelBatch round was 6.3% slower, both beyond the 5% limit. Session
middle-stop median p95 also rose 10.6% at 1000 rows. That response was
not packed. These results cannot isolate the cause of the variation.

The clearest use case was alternating successful session steps. At 4096
rows median p95 fell from 10.360 to 5.650 ms, including reconstruction.
Every paired round improved for this workload at both 1000 and 4096
rows. Benchmark with actual inputs before enabling this option. Keep
the default object replies for the next baseline.

The table reports medians of per-round percentiles in ms. Worst is
calculated before rounding.

| Rows | Work | Mode | Base p95 | Option p95 | Change | Worst | Base p99 | Option p99 |
|---:|---|---|---:|---:|---:|---:|---:|---:|
| 1 | alternate | session | 0.115 | 0.095 | -17.4% | +5.6% | 0.200 | 0.130 |
| 1 | bytes | fuelBatch | 0.120 | 0.210 | +75.0% | +88.9% | 0.195 | 0.290 |
| 1 | bytes | session | 0.205 | 0.225 | +9.8% | +97.6% | 0.285 | 0.345 |
| 1 | same | fuelBatch | 0.125 | 0.100 | -20.0% | +25.8% | 0.190 | 0.180 |
| 1 | same | session | 0.100 | 0.110 | +10.0% | +97.0% | 0.230 | 0.175 |
| 1 | stop | fuelBatch | 0.165 | 0.135 | -18.2% | +39.5% | 0.240 | 0.230 |
| 1 | stop | session | 0.105 | 0.130 | +23.8% | +309.7% | 0.190 | 0.195 |
| 100 | alternate | session | 1.330 | 1.205 | -9.4% | +9.2% | 2.740 | 2.495 |
| 100 | bytes | fuelBatch | 1.405 | 1.525 | +8.5% | +13.0% | 1.650 | 1.980 |
| 100 | bytes | session | 1.440 | 1.470 | +2.1% | +16.4% | 2.345 | 1.840 |
| 100 | same | fuelBatch | 0.895 | 0.650 | -27.4% | +11.1% | 1.110 | 0.950 |
| 100 | same | session | 0.770 | 0.695 | -9.7% | +93.2% | 1.345 | 1.390 |
| 100 | stop | fuelBatch | 0.595 | 0.650 | +9.2% | +33.1% | 1.005 | 1.020 |
| 100 | stop | session | 0.600 | 0.540 | -10.0% | +28.6% | 0.890 | 0.910 |
| 1000 | alternate | session | 4.565 | 2.635 | -42.3% | -24.1% | 5.510 | 4.140 |
| 1000 | bytes | fuelBatch | 4.185 | 3.070 | -26.6% | +6.3% | 4.870 | 3.560 |
| 1000 | bytes | session | 4.365 | 2.920 | -33.1% | -23.7% | 6.030 | 3.730 |
| 1000 | same | fuelBatch | 3.315 | 2.830 | -14.6% | -4.2% | 4.540 | 3.665 |
| 1000 | same | session | 4.875 | 2.535 | -48.0% | +21.2% | 6.355 | 5.260 |
| 1000 | stop | fuelBatch | 1.665 | 1.655 | -0.6% | +27.9% | 2.480 | 2.780 |
| 1000 | stop | session | 1.845 | 2.040 | +10.6% | +29.5% | 3.860 | 3.030 |
| 4096 | alternate | session | 10.360 | 5.650 | -45.5% | -24.9% | 11.690 | 7.615 |
| 4096 | bytes | fuelBatch | 13.725 | 8.505 | -38.0% | -15.7% | 15.690 | 9.855 |
| 4096 | bytes | session | 11.900 | 9.470 | -20.4% | +43.5% | 13.375 | 11.370 |
| 4096 | same | fuelBatch | 8.065 | 4.960 | -38.5% | -31.0% | 10.000 | 7.165 |
| 4096 | same | session | 9.040 | 5.045 | -44.2% | -28.6% | 10.810 | 7.310 |
| 4096 | stop | fuelBatch | 3.115 | 3.055 | -1.9% | +5.6% | 4.815 | 5.010 |
| 4096 | stop | session | 3.760 | 3.625 | -3.6% | +5.5% | 5.130 | 4.450 |
