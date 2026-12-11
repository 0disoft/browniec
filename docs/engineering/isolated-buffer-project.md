# Linux isolated Buffer project run

On 2026-12-12, the Ubuntu 26.04.1 LTS AMD64 development build of
v0.60.0 produced CLI SHA-256
`1375be16fac328746016e985c112c4cf2db74f1275db4a647ed49256068dffad`.

```sh
build/toolchain/fairyc build
python3 -B tools/verify-buffer-output.py build/browniec
build/toolchain/fairyc test --native --locked --file tests/m2/worker_scalar_result.fy --file tests/m2/worker_project_wire.fy
```

Verified file and pipe runs, binary output including zero and 65,536 bytes,
compile and execution Fuel exhaustion, helper diagnostics, output limit,
bounds failure, SIGINT cancellation and forced worker death. Both process
tests observed a child and confirmed reaping without output publication.
All five native wire tests passed with the lock verified. The focused
CLI capability and release metadata checks also passed.

The parent reads the payload before the worker compiles. The worker
receives no host routes. A configured output grant and a Buffer return
use separate response profiles. See the [CLI contract](../cli/configuration.md#bounded-buffer-result).
This run excluded the full suite, Windows execution, batch reuse and
performance measurements.
