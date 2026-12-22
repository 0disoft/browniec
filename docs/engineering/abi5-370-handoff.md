# Brownie C 3.70.0 · SDK handoff on Ubuntu

Local development checkpoint. ABI 5, rule language 3, Fuel 4 and Fairy C
3.30.0 stay in place. No release or development link change is required.

## Consumer support

| Consumer | 3.60.0 | 3.70.0 | Restored 3.60.0 |
|---|---|---|---|
| C movement example and offline Rust tick crate | Pass | Pass | Pass |
| Chrome independent ticks, cancel, recover and atomic trap | Pass | Pass | Pass |
| Typed session with a shared budget | Pass | Pass | Pass |
| Linked Worker input and recording | Unsupported | Pass | Rejected |
| Reuse a plan or snapshot on another host | Unsupported | Rejected | Rejected |

Use a fresh host and reviewed generation after a switch. Keep the candidate
guard pinned to check the destination before dispatch. A request that needs
links must stop on rollback. Only independently authorized inputs can use
ordinary tick. A retained Worker can finish calls on its own pinned SDK.
The C and Rust examples use independent rules. This check does not add a
linked native interface or certify Windows, GPU rendering or other browsers.

## Reproduce

Follow the [toolchain and staging procedure](abi5-bundles.md). Use an unused
candidate directory and an already verified 3.60.0 bundle for previous.
The full staged candidate retains its engine for the temporary deployment
test. The two consumer archives contain only native and web.

```bash
set -eo pipefail
run=build/v370-stage10
candidate="$run/candidate"
previous=build/v360-stage10/candidate
python3 -B tools/abi5-bundle.py build "$candidate"
python3 -B tools/abi5-bundle.py verify "$candidate"
pack_sdk() {
  tar --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner \
    -C "$1" -cf - native web | gzip -n > "$run/brownie-$2.tar.gz"
}
pack_sdk "$previous" 3.60.0
pack_sdk "$candidate" 3.70.0
sha256sum "$run"/*.tar.gz
/usr/bin/python3 -B tools/verify-abi5-consumers.py "$run/brownie-3.70.0.tar.gz" \
  --previous "$run/brownie-3.60.0.tar.gz" --report "$run/samples.json"
python3 -B tools/verify-abi5-bundle.py "$candidate" --previous "$previous" --upgrade-from-360
node tools/web/verify-sprite-frames.mjs "$candidate/bundle.json" "$frames" "$fairy_example"
```

Set frames to a Fairy Frames CPU batch build exporting loadChecked, tickBatch
and applyPositions. Set fairy_example to the matching sprite_batch_v2 example.
The [versioned install](../../README.md#quickstart-abi-5--linux-amd64) uses the
consumer archive. Use the full verified bundle for activation.

## Local evidence

Ubuntu 26.04.1 LTS, i5-12450H, Chrome 159.0.8154.112 headless. The
[raw samples and target results](abi5-370-measurements.json) include
the first run during native verification and a second run after verification.
These SHA-256 values identify this local build. A new verification generates
a new timestamped manifest.

| Artifact | SHA-256 |
|---|---|
| 3.60.0 consumer tar.gz | `1cfc269cca97a965cb5929d91ab7e75fdc4309ef831363d679ee833b9a5f755b` |
| 3.70.0 consumer tar.gz | `e322a039640d747e436f3306beaea9612e10b48fa305554ec8df7b5a4907d738` |
| 3.60.0 bundle.json | `f2215a7d21fb9c1b88222f729df7b1d4813edad9cad36ad4e0727ea023e7654c` |
| 3.70.0 bundle.json | `18fb8d9d05ae6b35952a56c02c40e9ac2152bfa031a0aa034e7eb15b1c250979` |
| Frames CPU batch Wasm | `97829840a49a80469dfdc23b8bd2866f7414affcc789670523bd7d470775af60` |

The staged bundle passed 58 native checks, 24 snapshot cases and nine
recording replays. The scalar reference, scalar browser and typed Worker
each matched all 33 parity vectors. The movement-only direct and Worker
paths matched seven each and excluded 26 each. The raw file lists every
excluded vector. The Frames batch build applied the same 32-byte frame
from deltas and Chrome cells. Overflow at step 2 consumed 14 Fuel in
Brownie and preserved the old frame. Success consumed 20 Fuel.

The extracted apps prepared fresh grants for each archive. The second
archive check measured 30 two-rule Worker requests after five warmups
per mode, excluding preparation. Independent ticks returned 7 and 68.
Linked ticks returned 7 and 73. Each charged 10 Fuel. The candidate median
was 0.1 ms for each mode. Some samples fell below clock resolution.
These timings cannot establish a speedup.

A separate temporary deployment kept older sessions alive. Mixed files,
a stale verification, an interrupted link replacement and a refused
candidate grant left the original link intact. The host rejected rollback
while linked execution was required. With fresh approval for independent
calls the rollback succeeded. The restored host rejected the candidate
snapshot and earlier plans. Retained sessions still ran their own plans.
