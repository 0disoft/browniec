# Single-Worker movement, 3.38.0

Ubuntu AMD64, headless Chrome. The baseline is the saved 3.37.0 web
bundle with two Workers and grouped execution. The candidate uses one
Worker with the same two Wasm instances, grouping and Fuel policy.
The [runner](../../tools/web/verify-single-worker.cjs) alternates order
for four warm-up pairs and 36 measured pairs per workload. Each run
launches a fresh browser. Timings include snapshots, messaging, execution
and publication. Preparation is excluded. p95 is the nearest rank of block
means in microseconds per tick. Each block runs 100 single-row ticks,
10 same-plan 1,000-row ticks or one alternating 1,000-row tick.
These measurements include browser scheduling on a shared machine.

Preserve the old directory before rebuilding. The comparison checks
the old version and runtime file hashes against its build receipt.

```sh
# While the 3.37.0 bundle is still active
old=$(realpath build/web5)
# After building the 3.38.0 native SDK and web bundle
node tools/web/verify.cjs
for run in 1 2 3; do
  node tools/web/verify.cjs --movement-baseline "$old"
done
```

Chrome 159.0.8154.112, 12th Gen Intel(R) Core(TM) i5-12450H. SHA-256 of build.json follows.

- 3.37.0 `4f5fed77944f8f74cb9f98fa0529e641662f3d9b497d1defb85081c08abc804b`
- 3.38.0 `c4ba7019a334a1ec59a6d846a0ddce41a38da7ece2af8218788256c07f9276e7`

| Run | Rows | Plan | Old p95 µs | New p95 µs | Change |
|---:|---:|---|---:|---:|---:|
| 1 | 1 | Add | 102 | 90 | -11.76% |
| 1 | 1000 | Add | 450 | 390 | -13.33% |
| 1 | 1000 | Alternating | 86900 | 1600 | -98.16% |
| 2 | 1 | Add | 154 | 135 | -12.34% |
| 2 | 1000 | Add | 600 | 610 | +1.67% |
| 2 | 1000 | Alternating | 73200 | 1600 | -97.81% |
| 3 | 1 | Add | 98 | 89 | -9.18% |
| 3 | 1000 | Add | 640 | 590 | -7.81% |
| 3 | 1000 | Alternating | 74200 | 1500 | -97.98% |

All three runs met the 30% reduction target for alternating plans and
the 5% regression limit for same-plan and single-row ticks. Chrome
observed one execution message, 1,000 VM calls and 5,000 Fuel for the
alternating case. Both paths produced identical positions and spent Fuel.
The gain comes from eliminating per-row messaging. It does not measure
a VM instruction speedup. Direct execution was left unchanged. The new
mode is explicit because timeoutMs now covers a whole Worker request
instead of each of many requests.
