# Game batching measurements for the proposed 3.30.0

Historical baseline. See the [3.30 browser SDK and Chrome results](abi5-web.md) for the completed integration.

**Keep sequential dispatch.** The native same-plan 1,000-row p95 fell
by 4.1%, 0.8% and 4.8% in three runs. The target was a repeatable 15%.
In the third run single-row p95 increased from 85.7 to 94.5 ns, above
the 5% tolerance. Both single-row paths make the same call, so this
variation does not establish a systematic regression. The browser
control cannot qualify Brownie dispatch for activation.

Ubuntu AMD64, 2026-12-21, Core i5-12450H, CPU 2. Each table shows
nearest-rank p50 and p95 of elapsed time per complete set of rows.
Four warmup pairs precede measured pairs, alternating execution order.
Samples are block averages, not distributions of individual call latency.

## Native ABI 5

Use the [3.27.0 libraries](abi5-fixed-arithmetic.md) and GCC 15.2.0.

```sh
gcc -std=c11 -Wall -Wextra -Werror -O2 -pthread -Ibuild/sdk5/include \
  tests/embed/abi5_game_batch.c -Lbuild/sdk5/lib -l:libbrownie.so.5 -o build/game-batch
LD_LIBRARY_PATH=build/sdk5/lib taskset -c 2 build/game-batch
```

The [fixture](../../tests/embed/abi5_game_batch.c) uses execution v4
with the same scratch, rows and event buffers on both paths. One path
submits one row per call. The other scans consecutive independent rows
of the same approved plan. A group needs enough remaining Fuel for all
proven upper bounds. Interleaving addition and subtraction forces single
calls. The second plan is idle for a single row. No rows are reordered.

Only the two known movement expressions have a host preflight that can
exclude overflow. A Fuel proof alone cannot exclude a guest failure.
The fixture checks prefix and event parity for budget exhaustion, a
dependency barrier, malformed input, overflow, expired deadline and
revocation. It measures ordered execution before atomic publication.
An engine must keep results staged until the whole tick commits.

First run, 40 pairs, 10,000 rows per sample. Times in ns.

| Plans | Rows | Sequential p50 | p95 | Candidate p50 | p95 |
|---|---:|---:|---:|---:|---:|
| Single | 1 | 79.7 | 81.9 | 79.7 | 81.2 |
| Single | 100 | 7805.8 | 8002.5 | 7511.3 | 7656.9 |
| Single | 1000 | 78141.2 | 80867.0 | 75194.5 | 77514.3 |
| Alternating | 1 | 79.3 | 82.7 | 79.3 | 82.3 |
| Alternating | 100 | 7799.6 | 7911.9 | 7806.4 | 7993.9 |
| Alternating | 1000 | 78017.6 | 79530.6 | 78190.2 | 79578.9 |

Compilation, analysis, approval and workspace sizing took 283 µs for
addition and 96 µs for subtraction in order. Peak process RSS across
three runs was 3,240 KiB. The shared library was 554,536 bytes.

## Chrome transport control

Build the [Fairy echo control](abi5-browser-handoff.md#positive-control)
and use the same Playwright and Chrome setup as the Worker probe.

```sh
/usr/bin/time -f '%M KiB' taskset -c 2 node tests/browser/check-worker.cjs /path/to/site --batch
```

Chrome 159.0.8154.112. Each row carries two i64 cells. The benchmark
prepares message buffers before timing and includes structured cloning,
Worker scheduling, two Wasm echoes per row and copying replies into
the destination. It verifies the final cells after every sample.
The single destination receives one grouped message. Two alternating
destinations receive one message per row in both modes. These workers
run identical echo modules. They do not execute Brownie plans.

32 pairs, 64 repetitions for one row and eight otherwise. Times in ms.

| Workers | Rows | Sequential p50 | p95 | Candidate p50 | p95 |
|---|---:|---:|---:|---:|---:|
| 1 | 1 | 0.0156 | 0.0391 | 0.0156 | 0.0266 |
| 1 | 100 | 1.6000 | 2.1500 | 0.0250 | 0.1875 |
| 1 | 1000 | 16.0750 | 24.5375 | 0.0375 | 0.0500 |
| 2 | 1 | 0.0156 | 0.0281 | 0.0156 | 0.0172 |
| 2 | 100 | 1.5750 | 1.9750 | 1.5625 | 3.0625 |
| 2 | 1000 | 19.1875 | 24.3125 | 19.7375 | 24.1875 |

One Worker took 33.8 ms to prepare and two in parallel took 39.4 ms.
Each module has fixed 16 MiB linear memory. GNU time reported 199,060 KiB
peak RSS for the command, which does not measure aggregate Chrome memory.
The echo Wasm and generated loader total 2,504 bytes. The session and
batch Worker add 3,767 bytes. Brownie's browser size, memory and execution
cost remain unknown until the [link prerequisite](abi5-browser-handoff.md)
is met. Repeat the complete matrix with real rules, cancellation and
atomic publication before making an engine decision.
