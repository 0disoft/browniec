# Brownie C 3.65.0 · Fixed-width input experiment

## Scope

The candidate specializes numeric fuelBatch and session requests. Each
approved engine holds the cell width and constraints for canonical i32
and bool encodings. All i64 and u64 bit patterns are valid. The Worker
checks the entire transferred buffer, including offsets, slots, lengths
and the last cell, before the first VM call. A cursor then copies little
endian words directly to the plan's Wasm staging area. Only a per-plan
descriptor is reused within a request. The original shared Fuel loop
still charges actual usage, stops on the first failure and withholds
successful prefixes. The C adapter still checks ranges and admission.

The host packs equal-width numeric session steps into a fresh buffer and
retains only the slot array. Mixed widths use the original host packer.
Plans with byte inputs keep the original Worker decoding path. The replay
recorder continues to snapshot input values before dispatch.

## Reproduction

Use the same Ubuntu machine for both SDKs. Supply a v3.64.0 SDK as BASE
and a new staged v3.65.0 SDK as C. The experiment is local to C/experiment.
The staging command checks the original web inventory and digests, patches
a private copy of the JS sources, then assembles a matching web directory.
Run the unchanged scalar-source verification from that isolated tree.
The original SDK and development links are never switched.

```sh
BASE=build/v364-stage4
C=build/v365-stage5
python3 -B tools/build-abi5.py --candidate "$C"
python3 -B tools/web/build.py --candidate "$C"
python3 -B tools/web/experiments/stage-fixed.py "$C"
node tools/web/verify.cjs --sdk "$C/native" --web-dir "$C/web"
node "$C/experiment/tools/web/verify.cjs" --sdk "$C/native" --web-dir "$C/experiment/web"
taskset -c 0,2,4,6 node tools/web/measure-ticks.cjs "$BASE" --compare-web "$C/experiment/web" > "$C/paired.jsonl"
python3 -B tools/web/summarize-ticks.py "$C/paired.jsonl" "$C/paired.csv"
```

## Protocol

[Round data](abi5-365-measurements.csv) collected on Ubuntu 26.04.1,
i5-12450H, Chrome 159.0.8154.112, cross-origin isolated. Shared Fuel,
one Worker per request stream. The [3.64 inputs](abi5-364-profile.md)
are unchanged. The same compiled scalar.wasm was used on both sides.
Five rounds alternate variant order. Each condition has a fresh approval,
a separately reported first tick and 100 measured ticks. Both variants
run without timing probes. Results, stop position, Fuel and outgoing
buffer size are checked outside the measured calls. Each CSV row records
a round. The candidate flag identifies the experimental side.

Compare the median of round p95s. A negative change means lower latency.
Worst is the largest paired p95 change across the five rounds. The numeric
1000-row adoption thresholds are at least 10% lower median for each workload
and at most 5% slower in any individual round. Examine small inputs,
4096 rows and p99 separately. Bytes are an unchanged control. This study
does not measure allocation counts, GC time or peak Worker memory.

## Decision

**Keep the v3.64 runtime as the default.** All five numeric 1000-row
conditions beat the 10% median p95 goal. However, same-key fuelBatch was
7.9% slower in the fifth round, exceeding the 5% limit. One-row session
stop p95 rose from 0.150 to 0.250 ms and was worse in three rounds.
Alternating 4096-row session p99 rose from 13.170 to 14.140 ms.

The unchanged byte control also varied, including a 30.4% increase in
1000-row fuelBatch median p95. These measurements do not establish the
cause of any individual slowdown. No rounds were dropped. The experiment
is available for local study only. Keep the original adapter for subsequent
response-path measurements. A follow-up could isolate the session packer
from direct Wasm staging and retain the original small-request path.

The table reports ms and percentage changes. Positive percentages are
slowdowns. The one-row alternate case visits only the first plan.

| Rows | Work | Mode | Base p95 | Fixed p95 | Change | Worst | Base p99 | Fixed p99 |
|---:|---|---|---:|---:|---:|---:|---:|---:|
| 1 | alternate | session | 0.175 | 0.230 | +31.4% | +53.8% | 0.280 | 0.310 |
| 1 | bytes | fuelBatch | 0.215 | 0.170 | -20.9% | +30.2% | 0.620 | 0.260 |
| 1 | bytes | session | 0.260 | 0.225 | -13.5% | +25.0% | 0.335 | 0.395 |
| 1 | same | fuelBatch | 0.215 | 0.185 | -14.0% | +31.2% | 0.590 | 0.255 |
| 1 | same | session | 0.280 | 0.325 | +16.1% | +75.0% | 0.455 | 0.590 |
| 1 | stop | fuelBatch | 0.195 | 0.180 | -7.7% | +13.8% | 0.320 | 0.265 |
| 1 | stop | session | 0.150 | 0.250 | +66.7% | +116.7% | 0.245 | 0.325 |
| 100 | alternate | session | 1.135 | 1.195 | +5.3% | +48.5% | 1.760 | 2.435 |
| 100 | bytes | fuelBatch | 1.625 | 1.480 | -8.9% | +0.0% | 2.190 | 1.655 |
| 100 | bytes | session | 1.515 | 1.475 | -2.6% | +14.9% | 1.985 | 1.890 |
| 100 | same | fuelBatch | 1.110 | 0.765 | -31.1% | +19.9% | 1.590 | 2.310 |
| 100 | same | session | 1.235 | 1.030 | -16.6% | +29.9% | 2.090 | 2.750 |
| 100 | stop | fuelBatch | 0.900 | 0.505 | -43.9% | -10.5% | 2.155 | 0.770 |
| 100 | stop | session | 0.905 | 0.520 | -42.5% | -8.4% | 2.005 | 0.895 |
| 1000 | alternate | session | 5.215 | 4.220 | -19.1% | +1.0% | 7.780 | 5.260 |
| 1000 | bytes | fuelBatch | 5.135 | 6.695 | +30.4% | +98.9% | 6.295 | 7.795 |
| 1000 | bytes | session | 5.415 | 6.335 | +17.0% | +26.7% | 7.350 | 7.205 |
| 1000 | same | fuelBatch | 3.855 | 3.005 | -22.0% | +7.9% | 5.355 | 4.325 |
| 1000 | same | session | 4.605 | 3.420 | -25.7% | -10.2% | 6.785 | 6.040 |
| 1000 | stop | fuelBatch | 2.135 | 1.345 | -37.0% | -26.7% | 3.395 | 2.055 |
| 1000 | stop | session | 2.650 | 1.615 | -39.1% | +3.7% | 3.925 | 2.365 |
| 4096 | alternate | session | 12.060 | 11.380 | -5.6% | +16.4% | 13.170 | 14.140 |
| 4096 | bytes | fuelBatch | 16.865 | 17.865 | +5.9% | +10.6% | 19.915 | 20.515 |
| 4096 | bytes | session | 16.740 | 17.470 | +4.4% | +34.4% | 18.105 | 21.345 |
| 4096 | same | fuelBatch | 11.690 | 8.640 | -26.1% | -11.9% | 14.115 | 11.190 |
| 4096 | same | session | 16.825 | 11.360 | -32.5% | +16.4% | 20.115 | 14.455 |
| 4096 | stop | fuelBatch | 4.705 | 2.810 | -40.3% | -39.6% | 6.085 | 5.015 |
| 4096 | stop | session | 5.530 | 3.080 | -44.3% | -22.0% | 7.375 | 6.745 |
