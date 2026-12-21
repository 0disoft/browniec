# Brownie C 3.60.0 · Ubuntu SDK handoff

Development candidate on main after 3ae86a88. The previous release is
v3.50.0 (c4925f52). ABI 5, rule language 3 and brownie.fuel/4 are unchanged.
The compiler is Fairy C 3.30.0 (2359bd86574a09bbcdf7eb06ede4ccc4f3b08fbf).
See the [reproduction commands](abi5-bundles.md#upgrade-from-3500-to-3600)
and [browser contract](abi5-web.md). This checkpoint does not publish a tag,
replace the development links or validate Windows.

## Selection

| Request | Keys | Budget | Replay |
|---|---:|---|---|
| TypedWorker rows or batch | 1 | Per row | No shared observation |
| TypedWorker fuelBatch | 1 | Shared | Independent deterministic steps |
| TypedPlanSession | 1–2 | Shared | Independent deterministic steps |
| Dedicated movement | Fixed add/sub | Shared | Separate movement adapter |

Use the existing batch for per-row grants. Select fuelBatch for one shared
budget and session for ordered interleaving. Never emulate a shared budget
on 3.50 with per-row grants. The host keeps worker-compat.mjs across switches.
The preflight result is advisory. Only fresh approvals can authorize execution.

## Measurement

Ubuntu 26.04.1 LTS x86-64, i5-12450H, taskset CPUs 0,2,4,6, Chrome
159.0.8154.112 headless with cross-origin isolation, Node 26.15.1.
[Per-round data](abi5-360-measurements.csv) came from
[measure-ticks.cjs](../../tools/web/measure-ticks.cjs). Each round starts
a fresh session per condition. One first tick precedes 100 repeated ticks.
Mode order rotates across five rounds. Times are in ms. The table gives
medians of five per-round statistics using nearest-rank quantiles. Each
result is checked outside the timed request. The host clock has finite
resolution. A displayed zero is below that resolution.

Same uses move_x(10,3). Alternate starts with move_x and alternates with
damage(10,3). At one row it only visits move_x. Stop replaces row
floor(N/2) with move_x(2147483647,1). Check the trap at that index,
four Fuel on the failing operation and no public prefix. Each grant is
five Fuel and shared modes receive 5N. These inputs isolate the cost of
a matching decision. Different budget semantics remain distinct.

Rows uses one message per executed row through tickMany. Batch, fuelBatch
and session use a single packed request. Single-plan modes are inapplicable
to alternating plans and omitted. Requests and buffer bytes count outbound
execution messages and transferred ArrayBuffers per tick. Zero for rows
excludes structured-clone traffic, which is not measured in bytes. Initial
approval takes one message per Worker session and prepares one instance
or two in session mode. No further approval messages are sent.

Wasm is a separate direct scalar baseline. Timings include JS cell writes,
the Wasm boundary, VM dispatch and result reads. They exclude Workers.
They cannot isolate interpreter-only cost. Linear memory is 16 MiB per
instance. Heap is the largest sampled main-page JS heap across five runs,
including earlier allocations. Worker heaps and total process peaks are
unmeasured. Preparation includes loading and approval within the same
browser process. It is not a cold network measurement.

At 1,000 successful rows the p95 median is 2.175 ms for batch and 2.270 ms
for fuelBatch (4.4% higher). A middle trap costs 1.075 and 0.895 ms
respectively (16.7% lower). The two-plan session takes 2.555 ms alternating.
The shared feature does not meet a 10% speedup across conditions. No
optional optimization or change to defaults was adopted. This comparison
is within the candidate and makes no cross-version speed claim.

| Rows | Work | Path | Prepare | First | p50 | p95 | p99 | Requests | Buffer B | Wasm MiB | Heap MiB |
|---:|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 1 | same | rows | 24.510 | 1.290 | 0.030 | 0.080 | 0.110 | 1 | 0 | 16 | 3.6 |
| 1 | same | batch | 26.600 | 1.805 | 0.035 | 0.085 | 0.150 | 1 | 16 | 16 | 2.0 |
| 1 | same | fuelBatch | 27.635 | 1.705 | 0.035 | 0.090 | 0.170 | 1 | 24 | 16 | 16.3 |
| 1 | same | session | 35.120 | 1.815 | 0.035 | 0.110 | 0.190 | 1 | 24 | 32 | 16.7 |
| 1 | same | wasm | 15.780 | 0.720 | 0.000 | 0.005 | 0.005 | 0 | 0 | 16 | 15.8 |
| 1 | alternate | session | 29.620 | 0.920 | 0.035 | 0.080 | 0.120 | 1 | 24 | 32 | 4.8 |
| 1 | alternate | wasm | 13.595 | 0.660 | 0.000 | 0.005 | 0.005 | 0 | 0 | 16 | 4.5 |
| 1 | stop | rows | 18.270 | 0.425 | 0.030 | 0.075 | 0.105 | 1 | 0 | 16 | 6.7 |
| 1 | stop | batch | 17.765 | 0.685 | 0.030 | 0.070 | 0.100 | 1 | 16 | 16 | 5.1 |
| 1 | stop | fuelBatch | 18.505 | 0.750 | 0.035 | 0.075 | 0.110 | 1 | 24 | 16 | 5.3 |
| 1 | stop | session | 25.730 | 0.885 | 0.040 | 0.095 | 0.140 | 1 | 24 | 32 | 5.7 |
| 1 | stop | wasm | 7.565 | 0.015 | 0.000 | 0.005 | 0.005 | 0 | 0 | 16 | 6.5 |
| 100 | same | rows | 17.900 | 3.180 | 2.365 | 3.205 | 3.560 | 100 | 0 | 16 | 18.6 |
| 100 | same | batch | 24.015 | 2.040 | 0.215 | 0.455 | 0.795 | 1 | 1600 | 16 | 13.2 |
| 100 | same | fuelBatch | 24.540 | 2.095 | 0.230 | 0.605 | 0.825 | 1 | 2400 | 16 | 15.3 |
| 100 | same | session | 32.330 | 2.230 | 0.280 | 0.625 | 1.105 | 1 | 2400 | 32 | 20.5 |
| 100 | same | wasm | 7.605 | 0.070 | 0.035 | 0.055 | 0.230 | 0 | 0 | 16 | 13.6 |
| 100 | alternate | session | 26.020 | 1.585 | 0.245 | 0.525 | 0.695 | 1 | 2400 | 32 | 25.7 |
| 100 | alternate | wasm | 14.200 | 0.760 | 0.040 | 0.060 | 0.195 | 0 | 0 | 32 | 26.6 |
| 100 | stop | rows | 18.125 | 1.830 | 1.235 | 1.700 | 3.090 | 51 | 0 | 16 | 29.6 |
| 100 | stop | batch | 19.420 | 1.070 | 0.100 | 0.250 | 0.420 | 1 | 1600 | 16 | 23.9 |
| 100 | stop | fuelBatch | 19.215 | 1.275 | 0.115 | 0.335 | 0.525 | 1 | 2400 | 16 | 24.1 |
| 100 | stop | session | 26.765 | 1.440 | 0.125 | 0.295 | 0.560 | 1 | 2400 | 32 | 26.0 |
| 100 | stop | wasm | 7.805 | 0.070 | 0.010 | 0.015 | 0.025 | 0 | 0 | 16 | 27.8 |
| 1000 | same | rows | 18.290 | 28.560 | 26.640 | 36.800 | 41.985 | 1000 | 0 | 16 | 27.8 |
| 1000 | same | batch | 25.870 | 4.910 | 1.515 | 2.175 | 2.925 | 1 | 16000 | 16 | 23.5 |
| 1000 | same | fuelBatch | 25.850 | 5.475 | 1.650 | 2.270 | 3.285 | 1 | 24000 | 16 | 28.9 |
| 1000 | same | session | 34.365 | 7.015 | 1.785 | 2.755 | 3.580 | 1 | 24000 | 32 | 27.6 |
| 1000 | same | wasm | 15.430 | 1.815 | 0.100 | 0.410 | 0.460 | 0 | 0 | 16 | 18.8 |
| 1000 | alternate | session | 29.465 | 6.075 | 1.835 | 2.555 | 4.225 | 1 | 24000 | 32 | 28.2 |
| 1000 | alternate | wasm | 15.270 | 1.560 | 0.125 | 0.415 | 0.530 | 0 | 0 | 32 | 18.5 |
| 1000 | stop | rows | 25.250 | 16.720 | 12.120 | 14.595 | 21.260 | 501 | 0 | 16 | 28.4 |
| 1000 | stop | batch | 29.360 | 3.995 | 0.515 | 1.075 | 1.515 | 1 | 16000 | 16 | 18.9 |
| 1000 | stop | fuelBatch | 24.630 | 4.265 | 0.525 | 0.895 | 1.245 | 1 | 24000 | 16 | 22.3 |
| 1000 | stop | session | 31.755 | 4.675 | 0.630 | 1.185 | 2.630 | 1 | 24000 | 32 | 27.5 |
| 1000 | stop | wasm | 14.920 | 1.190 | 0.065 | 0.215 | 0.275 | 0 | 0 | 16 | 24.0 |
| 4096 | same | rows | 18.680 | 107.210 | 88.515 | 115.120 | 119.845 | 4096 | 0 | 16 | 26.6 |
| 4096 | same | batch | 28.545 | 13.420 | 5.220 | 7.610 | 8.920 | 1 | 65536 | 16 | 28.5 |
| 4096 | same | fuelBatch | 27.190 | 14.075 | 5.095 | 7.145 | 9.030 | 1 | 98304 | 16 | 28.3 |
| 4096 | same | session | 31.615 | 17.845 | 5.630 | 7.675 | 9.255 | 1 | 98304 | 32 | 28.9 |
| 4096 | same | wasm | 16.195 | 3.070 | 0.390 | 0.425 | 1.355 | 0 | 0 | 16 | 14.1 |
| 4096 | alternate | session | 24.520 | 13.740 | 5.935 | 7.250 | 8.575 | 1 | 98304 | 32 | 33.6 |
| 4096 | alternate | wasm | 15.320 | 2.915 | 0.450 | 0.495 | 1.355 | 0 | 0 | 32 | 28.1 |
| 4096 | stop | rows | 25.850 | 57.285 | 49.125 | 59.125 | 65.840 | 2049 | 0 | 16 | 25.6 |
| 4096 | stop | batch | 26.935 | 6.980 | 1.520 | 2.410 | 2.920 | 1 | 65536 | 16 | 27.5 |
| 4096 | stop | fuelBatch | 27.695 | 8.710 | 2.055 | 2.835 | 3.990 | 1 | 98304 | 16 | 27.9 |
| 4096 | stop | session | 34.105 | 9.320 | 2.445 | 3.420 | 3.935 | 1 | 98304 | 32 | 30.6 |
| 4096 | stop | wasm | 17.450 | 2.310 | 0.215 | 0.695 | 1.040 | 0 | 0 | 16 | 24.6 |

## Verification and identity

On 2026-12-22 the Linux candidate passed 58 SDK checks, 113 parity
comparisons with zero differences, 17 Worker preflight comparisons and
six typed offline reproductions. The reference runner additionally
compared 6,150 events. External C, Rust and Chrome consumers exercised
the extracted SDK. The browser example, declarations, preflight, schemas,
recording and replay were checked from the unpacked files. The two
archives restored all 285 manifest entries. The optional Fairy Frames v2
CPU comparison used the local 3.39 example build and matched the sprite
frame and overflow rollback. This did not change the compiler pin.

The isolated upgrade used the previously verified v3.50.0 distribution.
The old recorded move reproduced with value 7 and Fuel 5. A rollback
request requiring shared Fuel was refused before dispatch. The test
then approved the compatible rule at generation 3 and restored it in
a fresh Worker. The retained candidate session continued to enforce
shared Fuel. Development SDK links remained at 3.40.0. There was no
production activation, network delivery, GPU or Windows test.

The first web build exited on a termination signal. A sequential retry
after reference compilation succeeded. Tool versions included Emscripten
3.1.69, TypeScript 7.1.2 and system Python 3.14.4.

| Local artifact | SHA-256 |
|---|---|
| Previous manifest | `5455b8cbe822b7203997e13a75d89ed3600a1e05dfc14bf69e57554ca94b5a72` |
| Candidate manifest | `f2215a7d21fb9c1b88222f729df7b1d4813edad9cad36ad4e0727ea023e7654c` |
| SDK archive | `1cfc269cca97a965cb5929d91ab7e75fdc4309ef831363d679ee833b9a5f755b` |
| Reference archive | `fe4d2dd282f5178e44d6fcd71ac76556ee671147c7104924d8d4fb8af42f9965` |
| scalar.wasm | `d09dbf5a0e907f5648b5a5660478e459a32c9e8e912fb1c3d848380b4f840554` |

The release-set checks live in tools/abi5/bundle.py and
tools/verify-abi5-{consumers,reference,bundle}.py. The web host guard
is tools/web/worker-compat.mjs. See schemas/v5 for the new documents
and tests/consumers for the host fixtures. The commit containing this
report identifies the candidate source. For a full path list run
`git diff --name-only c4925f52 HEAD` at that commit.
