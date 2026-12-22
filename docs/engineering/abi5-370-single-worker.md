# Single-worker movement event comparison

The [original rehearsal](abi5-370-rehearsal.json) preserved three
unverified IDs. The [follow-up comparison](abi5-370-single-worker.json)
uses the same 3.70.0 SDK payload with new verification tooling. The
historical manifests and their approval hashes remain unchanged.

| Vector | Input | Outcome | Error | Source offset | Fuel | Completed | Committed | Plan use |
|---|---|---|---:|---:|---:|---:|---|---|
| add | 10, -3 | 7 | 0 | 0 | 5 | 1 | yes | initial |
| subtract | 10, -3 | 13 | 0 | 0 | 5 | 1 | yes | initial |
| overflow | 2147483647, 1 | trap | 6 | 49 | 4 | 1 | no | retained |

All outputs are i32 and all reason fields are null. Overflow leaves the
position unchanged and publishes no value. Thirty vectors outside the
fixed source set remain unsupported.

## Measurement boundary

[Chrome](../../tools/web/verify.cjs) first runs the packaged
single-worker path with one row per call. The public movement report
omits successful offsets and internal generations. A second Worker
receives an in-memory [loader probe](../../tools/web/verify-single-worker.cjs)
that reports the two actual approvals and the six Wasm event words for
each tick. It uses the same Wasm binary. The public reports and positions
must agree between runs. Each diagnostic tick must match its approved
instance, generation, input and observed spend. Missing or ambiguous
probe locations fail verification. No SDK file or Worker API changes.

The normal [native runner](../../tools/abi5/parity.py) replaces its handle
for each vector. Movement instead keeps two independent plans approved
at five Fuel each. A second native pass uses the same lifetime per
source and retains the input tick budget. Its nine non-lifecycle fields
must still match the original native run. The ten-field comparison uses
initial for the first use of each plan and retained for the later add.
The original replacement and stale-handle tests remain in force.

## Reproduce

Use the [Linux and Chrome prerequisites](abi5-bundles.md), including
Playwright on NODE_PATH. From the repository root, use a trusted complete
staged candidate. Verify a disposable copy when retaining a prior approval.

```sh
python3 -B tools/verify-abi5-reference.py "$B/native" "$B/reference" --web-dir "$B/web"
```

The first JSON line must include single-worker, three comparisons, zero
differences and 30 exclusions. For a new manifest use the full
[verification procedure](abi5-370-migration.md). Its target evidence
must list exactly the three supported IDs as verified and none unverified.
These measurements cover the fixed movement path only. The typed Worker,
multi-row scheduling and cancellation have separate tests.
