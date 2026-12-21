# Performance Budget

- Status: Initial targets and measured Windows and Ubuntu embedding workloads
- Scope: small reused runs, pure compilation, scalar loops, and retained builds

## Workloads

Benchmark small data validation, byte transform, rule evaluation, scalar loops,
Buffer growth, host request/reply, and compile/run reuse separately. Use fixed input
and observable output so dead-code removal cannot hide work. Record warm and cold
conditions and the build ID that produced each binary.

## Released v0.10.0 compile baseline

The [v0.10.0 archives](https://github.com/0disoft/browniec/releases/tag/v0.10.0)
at `1030772e06aa64ce95878a7611b55e5b17a756b1` were verified against the published
checksums. Measurements used Windows 11 build 26300 and Ubuntu 26.04.1 WSL2
with glibc 2.43 and native Linux storage, on the same Intel Core i5-11400F.
Other local activity was present during collection. The upper tail includes
OS and host scheduling, especially for Windows process startup.

Build [the C benchmark](../../tools/bench-embed-reuse.c) against the extracted
revision-2 SDK and run `bench-embed-reuse policy.json run.json --source FILE`.
Use `policy.pure.json` and `run-base.json` from `tools/runtime-policy/reference`.
The source is `module main;pub fn i32 main(){return 77;}` followed by LF and
spaces through byte 4096. Its SHA-256 is
`d2bdf0222f7ee5ac396b8934af02e7e01dc4344258fca9ecea19433fc1ba8fc5`.
`--source` validates that every read returns the same bytes and each run returns
77. It measures 201 warm reads, compile/verify calls, instance preparations and
executions of a retained Program. Execution consumes 345,090 Fuel on both
platforms. Timings below are microseconds as p50 / p95 / observed maximum.

| Separate phase | Windows | WSL2 Linux |
| --- | ---: | ---: |
| Source file read | 109.9 / 189.8 / 413.7 | 5.2 / 5.9 / 68.2 |
| `bc_compile`, including source admission and verification | 1,028.6 / 2,323.3 / 17,190.3 | 498.6 / 8,039.5 / 11,980.8 |
| `bc_instance_create`, reused Program | 39.9 / 84.8 / 1,223.8 | 26.4 / 50.3 / 305.5 |
| `bc_step` through completion, quantum 64 | 646.9 / 906.0 / 3,367.6 | 642.0 / 10,853.6 / 12,384.9 |

`python -B tools/bench-cli-workflows.py --exe EXE --samples 31` measures full
process latency in round-robin order. `--linux-isolated` adds the worker modes.
The Windows executable SHA-256 is
`157c2821c78d1e56224ca988bd45ef226a863285ceb4f53f7b294292886f3f50`.
The Linux executable SHA-256 is
`a561355b789c299b6c96e0ec21f0d7663d7f4f8391422f2db49b64b54fbab78b`.
Times are milliseconds as p50 / p95 / observed maximum.

| CLI workflow | Windows | WSL2 Linux |
| --- | ---: | ---: |
| `--version` | 104.78 / 455.57 / 782.71 | 1.62 / 7.50 / 11.47 |
| Ledger `check` | 75.77 / 392.95 / 643.91 | 4.67 / 15.79 / 20.62 |
| Ledger file `run` | 89.67 / 414.50 / 723.47 | 7.56 / 26.49 / 31.01 |
| Ledger stdin `run` | 112.58 / 364.11 / 425.53 | 7.70 / 23.78 / 24.61 |
| Ledger isolated file `run` | — | 23.85 / 41.01 / 51.72 |

The [Engine phase probe](runtime-engine-compile-memory.md) provides separate
counters for allocation attempts, explicit native memory operations and
admitted work batches. The release SDK's elapsed samples include those
operations and all generated assignments in the timed region.

## Released v0.4.0 baseline

The inputs were the [published v0.4.0 artifacts](../evidence/v0.4.0-native-release.md)
from `71a60466`, on an Intel Core i5-11400F with 6 cores and 12 logical CPUs.
Windows 11 build 26300 ran the packaged MSVC release. Ubuntu 26.04.1 WSL2,
kernel `6.18.58.1` and glibc 2.43, ran the packaged Clang release. The two
platform runs were sequential. Each CLI sample starts a new process. The OS
file cache was warm during the repeated samples and was left under OS control.

The [CLI workflow benchmark](../../tools/bench-cli-workflows.py) took 31
samples in round-robin order and checked each result. `--linux-isolated`
adds the isolated file and stdin cases on Linux. CLI `check` includes process
start, source opening, compile and verification. The SDK benchmark below
separates the in-process compile call. Times are milliseconds (p50 / p95).

| Workload | Windows | WSL2 Linux |
| --- | ---: | ---: |
| CLI `--version` | 17.87 / 31.79 | 1.69 / 2.04 |
| Ledger check | 23.61 / 42.01 | 4.86 / 6.33 |
| Ledger run from file | 26.69 / 64.03 | 27.09 / 29.72 |
| Ledger run from stdin | 27.72 / 55.52 | 27.38 / 28.36 |
| Ledger isolated file | — | 28.28 / 36.59 |
| Ledger isolated stdin | — | 27.55 / 36.90 |
| Shipping batch, 1,000 cases | 35.33 / 56.19 | 10.00 / 13.93 |

GNU `time` reported 4,628,480 bytes peak RSS for one Linux ledger file
run and one shipping batch. The [standalone Linux worker probe](../../tools/bench-linux-worker.c)
measured a 20.69 / 20.86 ms round trip over 41 samples, including 20.18 /
20.21 ms from the first reap poll to return. It used the checked-out native
worker with a single-byte result. Its measurement is separate from the
public executable and from guest execution time.

The [Windows C ABI benchmark](../../tools/bench-embed-reuse.c) compiled with
MSVC 14.52.37025 `/O2` against the public SDK. It ran 201 samples per
phase with ABI revision 2, including result and Fuel verification. Times
below are microseconds (p50 / p95). Peak accounted Instance bytes use the
ABI event metric.

| Source and input | Compile | Reused Instance setup | Step to completion | Peak Instance bytes |
| --- | ---: | ---: | ---: | ---: |
| 104-byte rule, one input byte | 519.9 / 753.7 | 25.3 / 48.7 | 524.0 / 811.6 | 147,721 |
| 45-byte rule, empty input | 299.3 / 430.0 | 18.8 / 38.0 | 363.7 / 551.1 | 129,288 |

The same 4 KiB public source limit applies to the released CLI. These
workloads do not measure the separate 10 KiB compile target. The figures
serve as a baseline for this hardware and workload mix.

## CLI and retained-Program baseline for v0.2.0

The locked release candidates came from `c08a4399c28b6e884e14f363588dcb644b0973b3`
with Fairy C `v0.1.0-preview.6` and SDK `0.0.0-stage0.88`. Both ran on an
Intel Core i5-11400F. Windows 11 build 26300 used MSVC 14.52.37025 and
Windows SDK 10.0.26100.0. Ubuntu 26.04.1 WSL2 used kernel 6.18.58.1, glibc
2.43 and GCC 15.2. The exact CLI executable digests were
`0f605d43ab6bbd4b01ba09a845db982b20b00a33ba3650b9aa6c6817fc94dfce`
on Windows and `c463036e7152bb88dea7a373182eedc3ab64e6a1be834d25a754502965f06fbc`
on Linux. Both digests were checked against the extracted build metadata.

Build or verify a candidate using the [native packaging instructions](../ops/release.md#native-cli-release-candidates).
Run [the workflow benchmark](../../tools/bench-cli-workflows.py), pointing
`--exe` at the extracted executable. The report includes the artifact
identity and exact fixture digests.

```text
python -B tools/bench-cli-workflows.py --exe PATH_TO_BROWNIEC --samples 21
```

Each row covers 21 validated invocations. Times are p50/p95 in milliseconds
from parent launch through process exit. `--version` approximates process
startup with a small write. The first invocation, before the repeated
samples, took 209.062 ms on Windows and 1.124 ms on WSL. OS caches were left
in their current state. The order ledger validates a 261-byte, 64-record
packet and returns 318500. Split stdin writes five pieces with four 50 ms
delays. Those delays are included in the measured workflow. The shipping
batch verifies 1,000 rows in one process with Fuel 256 per row.

| Workflow | Windows p50 / p95 | WSL p50 / p95 |
| --- | ---: | ---: |
| `--version` | 13.576 / 23.130 | 1.205 / 1.520 |
| Ledger `check --entry-input` | 18.832 / 22.654 | 4.368 / 6.135 |
| Ledger file | 19.825 / 29.981 | 26.833 / 31.115 |
| Ledger piped stdin | 20.091 / 23.500 | 27.084 / 29.734 |
| Ledger split stdin | 211.183 / 223.591 | 233.789 / 234.719 |
| Shipping batch | 28.677 / 44.884 | 11.592 / 21.220 |

On Linux, `--linux-rss` takes a separate GNU `time` sample with the same
fixture and reports maximum RSS as bytes. The ledger file run reported
5,160,960 bytes and the shipping batch reported 5,136,384 bytes. These
samples describe process RSS. Engine accounting and component timings use
the separate probes below.

The [native Linux worker benchmark](../../tools/bench-linux-worker.c) runs
41 successful exchanges with a minimal child that sends a single byte. It
measures socket/fork/result/reap end to end and, using the first `waitpid`
after EOF, measures time until the parent completes the worker call. It
checks result bytes and successful child cleanup per sample. The worker
round trip measured 0.333/0.488 ms p50/p95 and the post-EOF window measured
0.007/0.011 ms p50/p95. This fixture measures the worker transport boundary
without guest compilation or execution.

An Ubuntu 26.04.1 WSL2 comparison used the same GCC `-O2` benchmark before
and after adding the parent-only exit notification. Each run sampled 41
exchanges. The worker round-trip p95 fell from 20.77 ms to 0.93 ms. The
post-EOF p95 fell from 20.25 ms to 0.10 ms. The native worker gate also
checks reaping without notification and a shutdown deadline after EOF.

```sh
gcc -std=c11 -O2 -Wall -Wextra -Werror -I. tools/bench-linux-worker.c \
    native/linux-input-worker.c -Wl,--wrap=waitpid -o build/bench-linux-worker
./build/bench-linux-worker
```

The [Windows C benchmark](../../tools/bench-embed-reuse.c) used the /O2
revision-2 preview DLL with SHA-256
`4a46c757607a98b5b81d797c9237bbf38a42dba3670fcbc05db76d79db238c57`.
Build it with `python -B tools/build-embed-preview.py --profile optimized`.
From the resulting `optimized` directory in the MSVC x64 developer shell,
compile the C benchmark against the matching header and import library.

```powershell
cl /nologo /std:c11 /MT /O2 /W4 /WX /I../include PATH_TO_REPO/tools/bench-embed-reuse.c /link brownie-preview.lib
.\bench-embed-reuse.exe policy.json run.json
```

Each of three fresh hosts took 201 samples per phase with the same 104-byte
rule and one-byte order input. Values are ranges across hosts in microseconds.

| Phase | p50 | p95 |
| --- | ---: | ---: |
| Compile, verify and retain | 451.9–472.2 | 497.3–502.2 |
| Prepare Instance from retained Program | 23.4–23.9 | 28.7–35.0 |
| Step retained Program to completion | 498.3–565.2 | 527.1–649.4 |
| Destroy Instance | 1.9–4.1 | 3.8–7.4 |

The first compile took 1,437.1–2,026.6 µs. Each input used 380,332 Fuel
and peaked at 160,545 Engine-accounted bytes per Instance. The host process
peak working set ranged from 6,262,784 to 6,778,880 bytes. The compile and
step measurements apply to this Windows DLL and fixture. The Linux CLI
`check` row includes launch and output. Local raw reports are under
`build/v020-bench`. These measurements leave the 10 KiB compile target,
Linux embedding timings and other Linux distributions open.

## Initial targets

| Metric | Target | State |
| --- | --- | --- |
| Reused small Instance setup | p95 at or below 1 ms | Met for one Windows embedding workload |
| 10 KiB pure source compile plus verify | p95 at or below 10 ms | Unmeasured |
| Empty Instance accounted memory | at or below 32 KiB | Missed: 145,520 bytes with no input or output |
| Warm scalar loop heap allocation | zero | Met for SDK heap across steps of the measured Windows loop |
| 100 retained edit builds | at or below 32 MiB project output, excluding explicit debug/toolchain artifacts | Met on Windows: 3,539,968 bytes after each of 100 edits |

A tuned low p95 is not a guarantee for allocator, kernel, or process-startup delay.

## Measurement boundaries

Use repeated independent runs and enough timed samples to justify reported
percentiles; disclose sample count, median, and spread. For small work, batch calls
and record harness cost. Distinguish:

- source read, compile, verify, run, and result publication;
- VM accounted memory, retained capacity, process private bytes, commit, working set, and startup;
- developer build cache, compiler installation, binary output, and OS page cache;
- core VM time, worker process cost, IPC, and native-host work.

Emptying only Program retention is not the same as an OS file-cache reset. Worker
measurement includes process creation, isolation preparation, and transport.

## Optimization and evidence

Benchmark small real workloads before fixing firm targets. Compare identical input,
artifact, optimization profile, hardware, and power state. Do not claim VM speed by
offloading the measured workload to a native host. Report correctness, peak memory,
code size, compile time, and safety cost with every optimization.

Long fuzzing and precise benchmarks are manual, risk-based runs rather than mandatory
per-push suites. The Windows embedding benchmark below runs on demand.

## Current measurement blockers (2026-11-03)

The native CLI currently caps source at 4096 UTF-8 bytes, so the 10KiB compile
workload cannot yet run through it. Explicitly reconcile the benchmark/profile
before raising limits; do not describe this target as measured. Full Instance
setup, guest Buffer/input/output, host, worker and embed workloads need their
missing integration first. The [remaining-work audit](../product/04-remaining-work.md)
tracks those prerequisites and separate runtime/build-footprint measurements.

## Measured control-storage increment (2026-11-07)

[Engine control storage](runtime-engine-control-memory.md) now measures SDK
requests and typed inline size in development/O2. One Program/Instance needs
6,592 heap bytes plus a 600-byte inline Engine; all-64 backing uses 52,736 heap
bytes. This measures fixed descriptor storage, not full Instance setup, VM frames,
input/output payloads, compile work, process memory or timing. The initial full
Instance and latency targets above therefore remain unmeasured.

The [retained Program successor](runtime-engine-program-memory.md) adds exact
source/IR/image budget metadata. Its current one-slot control request is 6,720
bytes plus a 688-byte inline Engine after the compile successor; maximum backing
is 53,760 bytes. Programs
add 176,512 bytes (ordinary/output) or 176,448 bytes (input), plus actual literal
payload. Native development/O2 independently match these ledger charges against
SDK live allocations. The [compile successor](runtime-engine-compile-memory.md)
now enforces a conservative 256KiB lowering-heap reservation plus actual Index/
incoming backing under working/combined ceilings. VM/Instance totals, native
stacks, process RAM and timing remain outside these measurements; no original
full-profile target is promoted.

## Shared-byte rule reuse on Windows (2026-11-22)

The native C benchmark uses the revision-2 DLL from `90db042`. The 104-byte
rule reads a one-byte order amount and returns 3000 at 127 and 0 at 128.
Each profile ran three fresh host processes. Each process measured one first
compile, 201 subsequent compiles on the same Engine and 201 executions using
one retained Program. The benchmark checks the result on every execution.
With a quantum of 64, both inputs used 380,332 Fuel and reached a peak of
212,265 accounted bytes in every sample.

The ranges below come from the three process reports. Times are microseconds.

| Phase | Development median | Development p95 | /O2 median | /O2 p95 |
| --- | ---: | ---: | ---: | ---: |
| Subsequent compile | 3,924.9–4,202.3 | 5,209.8–6,143.9 | 997.1–1,098.7 | 1,540.9–1,658.5 |
| Reused Instance setup | 363.8–367.0 | 522.5–543.5 | 49.6–60.6 | 82.0–111.7 |
| Step to done | 5,434.5–5,519.4 | 6,528.1–7,736.7 | 1,097.9–1,162.3 | 1,392.7–1,939.1 |
| Destroy | 28.2–28.5 | 41.7–44.4 | 8.1–11.2 | 15.8–19.6 |

First compile took 6,620.8–7,030.7 µs in development and 2,149.1–2,640.0 µs
in /O2. Engine creation, DLL loading and file reads were outside the timed
intervals. One QPC measurement pair had a 0.1 µs p95. The host ran Windows
11 build 26100 on an Intel Core i5-8265U with MSVC 14.51.36231 and Windows
SDK 10.0.26100.0. The setup result applies to this nonempty input and policy.
The 10 KiB compile target, process memory and worker startup require
separate workloads.

Build the preview with `python -B tools/build-embed-preview.py`. In either
profile's artifact directory, use the x64 MSVC developer shell to compile
[the benchmark](../../tools/bench-embed-reuse.c) against the generated
`brownie-preview.lib` and repository `include` directory. Match `/Od` or
`/O2` to the directory. Run `bench-embed-reuse.exe policy.json run.json`
three times. Raw reports and DLL hashes are in the local
`build/embed-preview-io6zkobo` artifact directory.

## Empty Instance on Windows (2026-11-22)

On the same DLLs and host, append `--empty` to run a 45-byte rule that returns
77 with no input, output, or host calls. Each profile ran 201 executions in each
of three fresh host processes. Every execution used 345,090 Fuel and reached
187,688 peak accounted bytes. This exceeds the 32 KiB target by 154,920 bytes
(5.73 times the target). This is the Instance ledger peak, separate from DLL,
Engine and retained Program memory or process private bytes.

| Phase | Development median | Development p95 | /O2 median | /O2 p95 |
| --- | ---: | ---: | ---: | ---: |
| Subsequent compile | 2,313.9–2,730.8 | 3,245.3–3,900.7 | 478.6–539.5 | 676.8–882.5 |
| Reused Instance setup | 336.2–345.4 | 522.0–542.6 | 37.3–44.2 | 66.2–89.0 |
| Step to done | 4,609.5–4,964.7 | 5,922.6–7,431.9 | 959.9–1,002.9 | 1,275.0–1,780.3 |
| Destroy | 17.8–19.3 | 29.2–31.6 | 7.1–9.1 | 14.0–19.0 |

Times are microseconds. First compile took 4,880.3–5,326.4 µs in development
and 1,737.4–2,626.2 µs in /O2. The same harness still checks the original
shared-byte rule when run without `--empty`.

## Scalar rule loop on Windows (2026-11-22)

On the same DLLs and host, `--loop` compiles a 129-byte scalar rule that
sums 0 through 63. Each of three fresh processes per profile ran 201
Instances from one Program, alternating between quanta of 64 (101 samples)
and 1 (100 samples). All returned 2016, used 345,930 Fuel and reached
187,688 peak accounted bytes. The two schedules took 309 and 1,137
`bc_step` calls respectively, including setup and cleanup advances.

| Phase | Development median | Development p95 | /O2 median | /O2 p95 |
| --- | ---: | ---: | ---: | ---: |
| Subsequent compile | 5,360.8–5,424.7 | 6,135.3–7,094.7 | 1,361.5–1,976.0 | 1,646.5–2,771.8 |
| Reused Instance setup | 350.5–355.3 | 509.0–536.3 | 40.3–42.3 | 70.8–77.3 |
| Step to done, quantum 64 | 7,225.8–7,319.0 | 9,274.8–9,887.3 | 1,098.4–1,115.4 | 1,576.9–1,605.5 |
| Step to done, quantum 1 | 20,995.5–21,548.8 | 25,265.0–28,656.1 | 3,108.0–3,178.6 | 3,783.6–4,569.3 |
| Destroy | 20.6–20.7 | 32.3–38.8 | 4.8–4.9 | 13.5–16.0 |

Times are microseconds. First compile took 7,697.0–10,177.4 µs in development
and 2,561.1–3,784.6 µs in /O2. The event reports reservation peaks.
The same hosts also ran against the original DLL objects relinked with the
SDK heap observer. Each profile completed 201 more Instances with zero SDK
allocation attempts from the first step through the terminal event at both
quanta. Engine destruction left zero live SDK allocations. The probe starts
after Instance creation and covers SDK heap calls. It excludes OS allocations
and the host C runtime. Timing above uses the original DLLs.

```powershell
python -B tools/verify-embed-loop-allocations.py build/embed-preview-io6zkobo
```

The local allocation reports are in `build/embed-allocations-ofhf_qw8`.

## Pending Instance metadata reuse on Windows

Pending execution reads static sites and selected return origins directly
from the immutable, pinned Program. The Instance Core still owns mutable
static bindings, registers, and work state. Removing the two metadata copies
reduces the Windows x64 Core from 172,416 to 171,168 bytes. The same Core
stride determines both the allocation and its Engine memory charge.

The empty and scalar loop benchmarks each ran 201 Instances per Windows
profile with the SDK heap observer. Both peaked at 186,440 accounted bytes
per Instance, down 1,248 bytes from the baseline above. Results remained 77
and 2016, with 345,090 and 345,930 Fuel respectively. The loop took 308 steps
at quantum 64 and 1,136 at quantum 1, one fewer setup batch at each quantum.
Both workloads made zero SDK allocations during steps and left zero live
SDK allocations after Engine destruction. The empty Instance still exceeds
the 32 KiB target by 153,672 bytes.

The native Engine suite passed both profiles, including exact admission and
one-byte-short refusal, preparation allocation rollback, and output after
the caller releases its Program handle. The embedding C hosts also passed
both profiles. Local evidence is in
`build/runtime-engine/20261122T120431926885Z/receipt.json`,
`build/embed-preview-cdl9wkrx/receipt.json`, and
`build/embed-allocations-0u99y3ad`.

## Pending register storage on Windows

The pending VM allocates its fixed 138,400-byte Core and register rows in one
buffer. A verified Program with an empty call table needs two rows, including
the reserved row zero. A Program with calls reserves one row per allowed call
frame plus row zero. Each row occupies 1,024 bytes. The Engine accounts for
the same buffer size used at allocation and the VM checks each live or
destination frame before accessing its register row.

Both Windows profiles ran 201 empty Instances and 201 scalar-loop Instances
with the SDK heap observer. Peak accounted memory fell from 186,440 to
155,720 bytes for both workloads, saving 30,720 bytes per Instance. The empty
rule still exceeds the 32 KiB target by 122,952 bytes. The results remained
77 and 2016, with 345,090 and 345,930 Fuel respectively. The loop used 278
steps at quantum 64 and 1,106 at quantum 1, 30 fewer setup batches in each
case. Both workloads allocated zero SDK blocks during steps and left zero
live SDK allocations after Engine destruction.

The same calling Program returned 77 with a two-frame quota and trapped
with a one-frame quota. The reported peak differed by exactly 1,024 bytes
between those runs and by 29,696 bytes between the two-frame and default
31-frame runs. Both native Engine profiles also passed memory admission,
one-byte-short rejection, rollback, and teardown tests. Local evidence:
`build/runtime-engine/20261122T121824410399Z/receipt.json`,
`build/embed-preview-mw87c0c3/receipt.json`, and
`build/embed-allocations-57f229k3`.

## Optional CALL copy plan on Windows

A verified Program with an empty call table skips the 10,200-byte CALL copy
plan. Pending Instances with calls reserve it alongside registers in the
same allocation. The dispatcher checks the plan is present before it starts
or resumes a call. Return and cleanup state remain in the fixed Core.
Allocation, setup and the Engine ledger share the same size calculation.

In each Windows profile, 201 empty Instances and 201 scalar-loop Instances
peaked at 145,520 accounted bytes, down from 155,720 in the preceding
measurements. The empty Instance still exceeds the 32 KiB target by
112,752 bytes. Results remained 77 and 2016, with 345,090 and 345,930 Fuel,
respectively. The loop used 268 steps at quantum 64 and 1,096 at quantum 1,
saving ten setup batches at each quantum. Both workloads allocated zero SDK
blocks during steps and left zero live SDK allocations after teardown.

The native Engine and embedding checks passed in development and optimized
builds, including CALL/return, cancellation, memory limits and teardown.
The official locked release build returned 77 on the quickstart example.
Local evidence: `build/runtime-engine/20261122T123209603132Z/receipt.json`,
`build/embed-preview-sbng5haj/receipt.json`, and
`build/embed-allocations-ptdbgy8e`.

## Pending static slots on Windows

Pending execution now reserves its per-frame static liveness mask and 16 static
words alongside the 128 scalar registers. The typed bridge checks the complete
buffer size before exposing the three slices. CALL and RET validate the rows
they use, including the child row before publishing a CALL frame.

Both Windows profiles ran 201 empty Instances and 201 scalar-loop Instances.
Each workload peaked at 143,360 accounted bytes, down from 145,520. The
2,160-byte saving is 30 rows at 72 bytes each. The empty Instance exceeds the
32 KiB target by 110,592 bytes. Results and Fuel remained 77 and 345,090 for
the empty workload, and 2016 and 345,930 for the loop. The loop ran in 266 steps
at quantum 64 and 1,094 at quantum 1. Both workloads had zero SDK allocations
during steps and zero live SDK allocations after Engine destruction.

The native Engine and C embedding suites passed in both profiles. The same
calling Program returned 77 with two frames and trapped with one. The difference
in accounted peak was exactly 1,096 bytes per frame. Local evidence:
`build/runtime-engine/20261122T124923630620Z/receipt.json`,
`build/embed-preview-6me9336n/receipt.json`, and
`build/embed-allocations-rt666_xs`.

## Function calls and byte scans on Windows

In the same [revision-2 benchmark](../../tools/bench-embed-reuse.c), run
`--calls` for 16 direct calls in a scalar loop or `--scan` to sum a
64-byte input. The existing `--loop` mode sums the same 64 integers without
input or calls. Each mode compiled once for first-compile timing and 201 times
on the same Engine for subsequent-compile timing. Another 201 Instances
reused the first Program, alternating step quanta of 64 and 1.

Both Windows profiles returned 120 for calls and 2016 for the other two
workloads. Fuel, accounted Instance peak and step counts matched between
profiles. Each workload used the same Fuel and peak at both quanta.

| Workload | Fuel | Instance peak (bytes) | Steps at 64 | Steps at 1 |
| --- | ---: | ---: | ---: | ---: |
| Scalar loop | 345,930 | 143,360 | 266 | 1,094 |
| Direct calls | 5,850,394 | 186,440 | 1,384 | 1,601 |
| Byte scan | 399,789 | 161,856 | 318 | 1,274 |

The /O2 run measured these phases separately. Times are milliseconds.
Step timing includes VM work and the maintenance performed by `bc_step`.

| Workload | First compile | Subsequent compile median / p95 | Reused setup median / p95 | Step to done at 64 median / p95 |
| --- | ---: | ---: | ---: | ---: |
| Scalar loop | 2.648 | 1.777 / 2.586 | 0.072 / 0.104 | 1.870 / 2.679 |
| Direct calls | 4.004 | 2.769 / 4.053 | 0.079 / 0.107 | 12.997 / 16.350 |
| Byte scan | 6.322 | 2.752 / 4.503 | 0.089 / 0.151 | 2.449 / 3.120 |

Separately, 41 fresh /O2 CLI processes running `--version --json` took
51.208 ms median and 61.306 ms p95 from spawn through output capture and exit.
This interval includes Windows process startup and version rendering. The
OS file cache was warm, and a retained-build workload ran concurrently
during both measurements. Use the timings as a baseline for this run.
Local receipt: `build/embed-workloads-ze6dglcu/receipt.json`.

### Windows process memory

The same benchmark reports Windows private commit before Engine creation,
after Engine creation, after the first Program compile, with the first
Instance live after the warm compilation series, and after Engine destruction.
It also reports the peak working set across the host process lifetime.
The snapshots include the host, DLL and native allocator. The Instance ledger
above measures the runtime's accounting separately.

The optimized benchmark returned 77, 120 and 2016 for the empty, direct-call
and byte-scan workloads. Process memory in bytes was:

| Workload | Startup commit | Engine commit | First Program commit | Warm Instance commit | Final commit | Peak working set |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Empty | 692,224 | 995,328 | 1,708,032 | 1,769,472 | 1,527,808 | 6,643,712 |
| Direct calls | 692,224 | 995,328 | 1,982,464 | 1,757,184 | 1,826,816 | 6,815,744 |
| Byte scan | 716,800 | 1,032,192 | 2,072,576 | 2,023,424 | 1,351,680 | 6,795,264 |

The development and optimized samples use the same DLLs as the previous
workload measurements. Windows can retain committed heap pages after release,
so final process commit cannot establish the number of live SDK allocations.
Both profiles and all six reports are in
`build/embed-memory-4t2_vl9u/receipt.json`.

## Shipping-rule batch on Windows

`python -B tools/bench-cli-test-i32.py --exe build/browniec.exe` compares
1,000 individual `eval-i32` calls against one `test-i32` call using the
same CLI and 256 Fuel per case. The fixture covers every order total from
29,500 through 30,499, checking for 3,000 below the 30,000 threshold and 0
from the threshold onward. All 1,000 individual results and batch checks
matched the expected fees.

| CLI path | Processes | Compilations | Program verifications | Guest evaluations | Measured CLI time |
| --- | ---: | ---: | ---: | ---: | ---: |
| Individual `eval-i32` | 1,000 | 1,000 | 1,000 | 1,000 | 108.355 s |
| Batch `test-i32` | 1 | 1 | 1 | 1,000 | 0.131 s |

Times for this single /O2 comparison cover subprocess launch, source and
case I/O, execution, output capture and exit. CSV generation and Python
result validation fall outside the measured intervals. A retained-build
workload ran concurrently. The operation counts follow from the CLI and
VM entry points. Local receipt: `build/cli-loc-8xxmqnwu/batch-bench.json`.

## Retained Windows CLI builds

Run the retention check against an installed pinned compiler:

```powershell
python -B tools/verify-retained-builds.py
```

The default workload is 100 locked release builds in one isolated copy of the
project. Each edit changes the CLI version text, refreshes the lock, and checks
that the executable reports that edit and returns 77 on the quickstart example.
After each build the check accounts for the retained project output and looks
for leftover files in the invocation scratch directory. A deliberate C
compilation failure must leave the previous executable's digest intact and
reclaim its scratch. Another scratch owner's sentinel stays intact.

The Windows release run finished on 2026-11-23 with 100 of 100 locked
builds passing. Every edited executable reported its own version and returned
77 for the quickstart example. Each build retained one 3,539,968-byte
project executable (3.38 MiB against the 32 MiB target), with no invocation
scratch left behind. The deliberate C compilation failure exited 6, reclaimed
its scratch, left the other owner's sentinel intact, and preserved the final
executable's SHA-256. Release build times ranged from 169.281 to 455.630
seconds (median 222.934 seconds). This run used the earlier verifier, so the
receipt does not include scratch or symbol peaks during compilation.
Command: `python -B tools/verify-retained-builds.py --builds 100 --profile release`.
Local receipt: `build/retained-builds-wufxm3cm/receipt.json`.

The two-edit development smoke retained exactly one 11,008,000-byte executable
after each successful build. The failed build exited 6 and preserved the second
executable. The pinned compiler itself occupied 18,591,232 bytes and is accounted
separately. Local evidence: `build/retained-builds-6c9xrfxy/receipt.json`.
Subsequent runs sample invocation scratch every 250 ms during both successful
and failed builds. The receipt records the largest observed total file length
and symbol or incremental-link file length, excluding the other owner's
directory. Brief peaks can fall between samples. The receipt is updated after
each verified edit so a partial run preserves its evidence.

On a one-edit Windows development run, 593 samples observed up to
69,701,868 bytes of invocation scratch and zero bytes of symbol or
incremental-link files. The retained executable occupied 11,158,528 bytes.
The deliberate compile failure exited 6, reclaimed its scratch and preserved
that executable. Its 930 samples observed up to 47,795,251 scratch bytes.
Local evidence: `build/retained-builds-uatqzqer/receipt.json`.
### Windows compiler installation and cache

The pinned compiler installation in `build/toolchain` occupies 18,591,935
bytes: the 18,591,232-byte executable and its 703-byte setup receipt. This
scope excludes the separately installed Go bootstrap, MSVC and Windows SDK.

The pinned Fairy C source defines two per-user native object stores under
`%LOCALAPPDATA%/fairyc`. A read-only snapshot on 2026-11-23 measured:

| Store | Observed files | Observed bytes | Generation limit | Generation byte limit | Per-record limit |
| --- | ---: | ---: | ---: | ---: | ---: |
| `native-runtime-v1` | 64 | 1,192,452 | 64 | 64 MiB | 16 MiB |
| `native-unit-v1` | 2 | 2,898 | 2 | 4 MiB | 2 MiB |

The generated-unit store is used by the optimized MSVC path. Fairy C's
`internal/packagecache/disk.go` at pin `801c5d8c` evicts generations in
modification-time order until both thresholds hold, breaking ties by path.
Its sweep also checks temporary files against a 24-hour age limit. The snapshot
found zero temporary files in either store. The observed file lengths include
records from other Fairy C work by the same Windows user. The sweep thresholds
apply to retained generations.

Run `python -B tools/verify-native-cache-retention.py` to test the installed
compiler with a separate `LOCALAPPDATA` and scratch directory for each build.
The probe seeds synthetic generations for collection and checks the digest and
size of the fresh object record the compiler actually publishes. Both locked
builds produced a fixture that exited 77 with empty stdout and stderr.

| Build and cache | Seeded generations | Evicted oldest | Retained generations | Retained bytes |
| --- | ---: | ---: | ---: | ---: |
| Development runtime, count limit | 64 | 1 | 64 | 3,076 |
| /O2 runtime, byte limit | 5 (70 MiB) | 1 | 5 | 58,723,477 |
| /O2 generated unit, count limit | 3 | 2 | 2 | 1,418 |

Both runs removed a 48-hour-old temporary file, preserved a recent temporary
and an unowned file, and left no invocation scratch. The development build left
the generated-unit store unopened. The fixture measures collection and resulting
file lengths, with synthetic entries that are never linked. Shared prerequisite
footprint and broader project scratch and symbol peaks remain pending.
Local receipt: `build/native-cache-retention.json`.

## Configured byte transform on Windows (2026-11-22)

The [unframe project](../cli/configuration.md#validate-and-unwrap-a-binary-payload)
checks a version byte and emits the 4,098-byte payload. The rejected case
passes a different version with the same payload size and receives empty
output. Each benchmark invocation ran 41 fresh CLI processes per case.
Three invocations per profile used the same Windows host as above and the
development and /O2 executables from the restricted worker verification
receipt `build/restricted-worker/20261122T104554561349Z/receipt.json`.
All 984 processes exited 0, wrote no stderr, and produced the expected JSON
and output bytes.

| Process | Development median | Development p95 | /O2 median | /O2 p95 |
| --- | ---: | ---: | ---: | ---: |
| Check | 60.121–60.600 | 70.068–77.327 | 49.477–50.286 | 63.342–66.065 |
| Reject version | 62.462–63.695 | 72.734–77.684 | 52.472–52.963 | 60.624–63.624 |
| Transform | 62.409–63.499 | 75.136–76.232 | 48.990–51.111 | 58.942–63.068 |
| Isolated transform | 325.070–330.765 | 368.691–398.774 | 257.176–263.596 | 282.913–308.417 |

Times are milliseconds, measured from before process creation to receipt of
stdout/stderr and process exit. The OS cache remains warm. The isolated row
includes Windows isolation setup, child startup, IPC, guest execution, output
publication and reaping. Per-phase latency and process memory require separate
probes.

```powershell
python -B tools/bench-cli-unframe.py --exe build/browniec.exe
```

## One pending Machine slot per Instance

The retained runtime reserves one Machine slot through the same SDK allocator
used for existing single-slot compiler allocations. The native bridge checks
the empty vector's element size and alignment. Only the typed vector push can
initialize its slot. The pending memory planner charges that same single
stride when checking Instance quotas.

The Engine retains its existing rollback and terminal cleanup paths. The
native Engine fixture rejects each preparation allocation in turn, checks the
original input, event and accounting, and retries the same Instance. The C
allocation fixture checks stepping and teardown through the public ABI.

On Windows x64 with MSVC 14.52 /O2, `tools/bench-embed-reuse.c` ran 201
Instances per process, three processes per build. It reused the same
104-byte rule and alternated two one-byte inputs. The accounted Instance peak
fell from 160,545 to 147,721 bytes, a saving of 12,824 bytes (7.99%). Both
inputs kept their return values and consumed 380,332 Fuel in both builds.
This metric tracks Engine-accounted memory. Setup p95 varied across launches.
Local reports are in `build/v030-final/reuse-parent.txt` and
`build/v030-final/reuse-candidate.txt`.

## Compact pending call receipts

The [pending frame store](../../src/slice_result_frames.fy) groups the
byte-sized capture and view fields in parallel arrays. A prior descriptor
snapshot stores its generation and a presence bit because each lookup
compares the descriptor with its own slot. The runtime reconstructs a full
receipt at handoff. Generations and range bounds retain their native width.
The Engine charges the same stride returned by the native bridge and keeps
its existing preparation, allocation rollback and cleanup paths.

On Windows AMD64 with MSVC 14.52, the [C ABI benchmark](../../tools/bench-embed-reuse.c)
was compiled at `/O2` and linked to development DLLs. Each process ran 201
Instances. Three runs of the 45-byte empty-input rule produced the same
accounted peak within each build. A 176-byte rule with a call loop also ran
at quanta 1 and 64.

| Workload | Previous peak | Candidate peak | Reduction | Fuel in each build |
| --- | ---: | ---: | ---: | ---: |
| Empty-input scalar | 129,288 B | 123,656 B | 4.36% | 345,090 |
| Function-call loop | 172,368 B | 166,736 B | 3.27% | 5,850,394 |

Two additional alternating runs reproduced both empty-input peaks. Their
setup p95 ranged from 304 to 308 microseconds for the previous build and
308 to 360 for the candidate. These timings do not establish a setup speedup.
The 30% reduction target remains open. The runtime still retains its fixed
receipt banks.

## Pending frame storage from the verified call graph

During Program preparation, [the call plan](../../src/call_capture_plan.fy)
records which functions can call each other and computes an upper bound on
live frames from the entry. All call sites count, including dead ones. A
reachable cycle keeps the configured allocation. The
[pending Machine](../../src/slice_result_machine.fy) reserves the smaller of
the proven depth and configured limit, plus the existing extra row. Each row
occupies 1,096 bytes across the register, live-mask and static-word buffers.
Quota accounting uses that same size. The VM still enforces the configured
frame limit. The fixed receipt banks and Fuel schedule remain in place.

On Windows AMD64 with MSVC 14.52, the same `/O2` C client ran against
development DLLs before and after this change. Each of three alternating
launches per workload reused one Program for 201 Instances, alternating
quanta of 64 and 1.

| Workload | Previous Instance peak | New Instance peak | Fuel in both | Setup p95 across launches, before → after |
| --- | ---: | ---: | ---: | ---: |
| 176-byte rule with a call loop | 166,736 B | 134,952 B | 5,850,394 | 504–698 µs → 437–679 µs |
| 45-byte scalar rule | 123,656 B | 123,656 B | 345,090 | 518–995 µs → 512–908 µs |

The call loop saved 31,784 accounted bytes per Instance (19.06%). In the
Windows revision-2 control fixture, the Engine's baseline rose from 243,192
to 244,280 accounted bytes as compile scratch gained the call graph.
The table uses the repeat after local builds finished. Setup p95 ranges
overlapped. The native fixtures also check that a two-frame Program
uses the same peak under a larger quota, that a one-frame quota still traps,
and that allocation failure and cancellation unwind pending state.

## v0.46.0 reusable project worker start frame

`worker_project_wire::pack_reused_start` writes the batch tag into the
same reserved buffer as the configured start frame. The previous path
copied the complete start frame into a second buffer after serialization.
For the checked-in `examples/projects/configured-output` fixture, the
removed copy is 2,181 bytes per reused worker session. The worker still
receives the same 2,182-byte framed request. Hosted and pure frame checks
compare the entire request and its file-length table with the old encoding.

The default remains one worker per row. Both modes now use the same JSON
formatter for isolated compile and worker failures. The native report
checks compare v1 and v2 reports, first failure locations, and launch and
compile counts. They also cover 4,096-byte, empty, and short inputs in one
batch and a host reply override followed by the fallback fixture.

On Ubuntu 26.04.1 WSL2 AMD64 with Clang 21.1.8 optimized builds, the
workflow benchmark alternated v0.45.0 and v0.46.0 over three rounds of
20 samples per batch size. For the reused worker, the per-round p50
range was 4.89–6.57 ms before and 5.09–6.06 ms after for one row, and
17.12–21.29 ms before and 15.03–19.23 ms after for 16 rows. The timing
ranges overlap. Every run checked the expected output and worker counts.
Run `tools/bench-cli-workflows.py --exe EXE --samples 20
--isolated-project-batches --batch-rows 1 16` on each build to repeat
the comparison.

## Pending publication slot on Ubuntu

On 2026-12-12 the Linux AMD64 revision-2 SDK used one 72-byte result
slot per stepped Instance. The previous vector reserved eight slots.
The 40-byte staging header and output capacity are charged separately.

| Workload | v0.57.0 peak bytes | v0.58.0 peak bytes | Fuel in both builds |
| --- | ---: | ---: | ---: |
| Empty, return 77 | 123,656 | 123,152 | 345,090 |
| Call loop, return 120 | 134,952 | 134,448 | 5,850,394 |

The empty case remains 90,384 bytes above the 32 KiB target. These are
Engine-accounted peaks. Timing varied between runs. No latency gain is claimed.

Ubuntu 26.04.1 LTS, kernel 7.0.0-48-generic, GCC 15.2.0, Fairy C v0.39.0.
Built each SDK with `python3 -B tools/build-linux-c-sdk.py --profile development`.
Linked `tools/bench-embed-reuse.c` with GCC -O2 against each SDK and passed
`tools/runtime-policy/reference/policy.pure.json` and
`tools/runtime-policy/reference/run-base.json` with `--empty` and `--calls`.
Two runs of 201 Instances per workload and build gave identical memory and
Fuel readings. The call loop alternated quanta 64 and 1.

Library SHA-256 values for `libbrownie.so.2`:

- v0.57.0 (5300dcaa) `0089e87774890f167795727119bebdf42b27d1b500aff617601695defa1befa7`
- v0.58.0 `b79eb8763a1f51aa21ef5e6341c7ebc7aedde7796a125082dad509a71b4ce1a2`

A separate local SDK heap probe rejected the 72-byte allocation and observed
BC_ALLOCATION_ERROR with zero live-byte increase. After a one-unit yield,
a successful empty return retained 72 bytes, cancellation and divide-by-zero
retained zero extra bytes, and stepping made zero SDK heap requests. Engine
teardown left zero tracked bytes. The seven pending-memory arithmetic tests
passed in a focused native workspace. Windows and optimized SDK runs are pending.

## Reused project row input on Ubuntu

On 2026-12-12, Ubuntu 26.04.1 LTS AMD64 development builds processed
64 rows of 4,096 bytes each. The configured rule emits the first two
bytes and returns 77. The benchmark checks every row, output comparison,
summary, worker start and compile count. Each batch used one worker and
one observed compile. The worker still creates and destroys an Instance
for each row.

The parent now copies from the bounded file or stdin owner directly to
the broker reply. This removes one intermediate input snapshot per
nonempty row and a cumulative 256 KiB of redundant payload copies per
64-row batch. That count describes copy volume, not peak RSS.

| Parent observation, ms per batch | Before p50 / p95 | v0.61.0 p50 / p95 |
| --- | ---: | ---: |
| End to end, ordinary metrics | 110.504 / 142.606 | 100.670 / 132.444 |
| Start request packing | 0.015 / 0.022 | 0.016 / 0.022 |
| Worker startup through compile acknowledgement | 3.133 / 3.794 | 3.422 / 4.065 |
| Row input reads and packing | 2.212 / 2.920 | 0.825 / 1.160 |
| Row round trips including execution | 94.100 / 122.604 | 91.840 / 115.450 |

Each comparison used 30 paired launches with alternating order through
`measure_project_batches`. The first row compares v0.60.0 with v0.61.0.
The remaining rows compare a timing-enabled build before the copy change
with v0.61.0 using the same instrumentation. The worker round trip remains
the largest cost. Scheduling and process startup vary, so the end-to-end
difference cannot be attributed entirely to copying. These measurements
do not establish throughput for smaller inputs, release builds or Windows.

Reproduce each workload with the following commands. For phase summaries,
add `--batch-timings` on timing-enabled builds.

```sh
build/toolchain/fairyc build
python3 -B tools/bench-cli-workflows.py --exe build/browniec --isolated-project-batches --reuse-only --batch-rows 64 --batch-input-bytes 4096 --samples 30
python3 -B tools/verify-test-project-report.py build/browniec --batch-metrics
```

CLI SHA-256 identities in comparison order

- v0.60.0 at `f6eaecde` – `1375be16fac328746016e985c112c4cf2db74f1275db4a647ed49256068dffad`
- Instrumented before optimization – `55f3b48be6e80b87bd4dca65a56a8f876e612436e4c319e9a7a27c6e1105497e`
- v0.61.0 – `27cf28db24eae0f1efdce6d842b8c8cc4a139e6a020c4e3eaf88a8129b683438`

The focused report verifier passed file, stdin, empty input, oversize
rejection, replay, fail-fast, cancellation and deadline cases. A separate
native copy probe checked null, empty, full, oversize and short-capacity
boundaries. No full suite or Windows isolation run was performed.

## Checkout comparison on Ubuntu

The [C driver](../../tools/bench-rule-host.c) builds three stripped executables
from the same source. An empty host establishes the size baseline. Each real
host links just one engine. Both read the [same CSV](../../examples/coupon-checkout.csv)
and validate every return against it. The [Lua function](../../examples/comparison/coupon-checkout.lua)
uses integer floor division on nonnegative amounts to match the [Brownie
rule](../../examples/coupon-checkout.brc). A mismatch aborts collection.

Use an optimized Linux SDK from the [SDK builder](../embedding/linux-c-sdk.md),
Lua 5.4 headers and shared library, a C11 compiler, GNU strip and GNU time.
For the optional before/after comparison keep the older SDK in a separate
directory. All hosts use the new SDK's scalar run and Engine policy.

```sh
taskset -c 2 python3 -B tools/bench-rule-compare.py --sdk "$SDK" \
  --before "$PREVIOUS_SDK" --worker-exe build/browniec --samples 7 > comparison.json
```

Choose an available core. Omit `--before` for a two-engine comparison or
`--worker-exe` to skip process isolation. For unpacked Ubuntu development
headers, pass `--lua-include PATH/usr/include/lua5.4` and
`--extra-include PATH/usr/include/x86_64-linux-gnu`. Lua is only a benchmark
dependency. The command runs the selected native libraries and fixed fixtures
locally. Use trusted artifacts.

### Measurement boundaries

- Each fresh host reads files before timing, initializes one engine, prepares
  one rule and checks the first CSV row. Preparation covers Brownie compilation
  and verification or Lua text loading and evaluation of the function factory.
- After 100 warmups, 10,000 calls cycle through 15 rows. One monotonic clock
  interval covers the loop including result checks. Brownie creates a fresh
  Instance, steps in 64-unit quanta and destroys it. Lua resets its hook,
  pushes the argument, calls the retained function with `lua_pcall`, checks
  the signed i32 range and pops the result. This compares embedding costs.
- Both budgets use the number 256. Brownie Fuel and Lua VM instructions have
  different costs. Lua opens no standard libraries. After sampling the host
  checks absent `io`, `os` and `require` globals and interrupts a loop.
  These checks do not establish equivalent isolation or memory limits.
- Separate probes time 1,000 calls for p50 and p95 and another 1,000 Brownie
  calls for mean phase times. Clock overhead matters for very short calls.
  Linux `VmHWM` is sampled immediately after the timed loop, before probing.
  Brownie's peak accounting includes the reserved run budget. Lua's allocator
  tracks requested live bytes for its state. Neither is a process RSS metric.
- Added bytes include one shared object, source rule, required JSON files and
  the host size difference from the empty harness. Exclude CSV, SDK headers,
  symlinks, standard system libraries and build tools. ELF alignment may hide
  small changes in the host. A second estimate strips copies of both libraries.
- Cold coupon latency includes CLI and worker startup for 33,333 → 30,000.
  Worker reuse is measured separately via the existing configured byte project
  (two bytes, return 77). It validates every row and actual start/compile counts.
  GNU time reports the largest RSS observation across three additional runs,
  without summing concurrent processes.

### Scalar storage changes in v0.67.0

The initial profile put roughly two thirds of the Brownie SDK call in
Instance creation. [Invocation preparation](../../src/value_invocation.fy)
now leaves three slice-authority vectors empty for verified scalar entries.
The scalar driver checks their lengths and passes empty views on each resume.
No execution grants are cached. The original run JSON, Engine ceiling,
deadline, Fuel and reservation checks still run for every request.

An intermediate build with only this change took 2.733 s per 10,000 calls
against 1.884 s for v0.66.0 in a noisy seven-process comparison. That build
did not establish a speedup. Investigation then found every scalar Instance
initialized a 4,096-element register vector even for a leaf rule.

The final build also initializes 128 i64 registers when a verified scalar
body has zero call sites. That saves 3,968 zero initializations and 31,744
logical bytes of register storage per such Instance. The admission charge
stays conservative. [VM dispatch](../../src/vm_execution.fy) accepts the
short bank only at frame zero with no calls and no retained aggregate
context. It rejects any unexpected call instruction before accessing a child
frame. Programs with calls keep all 32 frames. The SDK regression in
[scalar_entry_host.c](../../tests/embed/scalar_entry_host.c) interleaves three
leaf Instances, then compares results, Fuel and accounting across quanta.

### Ubuntu results for v0.67.0

Measured 2026-12-12 on Ubuntu 26.04.1 AMD64, Intel Core i5-12450H,
CPU 2, default stack, GCC 15.2, Fairy C 0.57.0 with SDK 0.9.0 and
Ubuntu Lua 5.4.8-1build1. The Lua headers came from the matching unpacked
development package. The [raw report](measurements/checkout-0.67.0-ubuntu.json)
includes per-process samples, fixture and executable hashes, compiler flags
and both SDK receipts. The earlier SDK is v0.66.0 at `0e6f75cf`.
The current SDK is an optimized local build. Host order reversed on
alternate rounds. Except for peaks and sizes, entries are medians of seven
fresh processes per engine. All 210,000 timed results matched the CSV.
Each host rejected an intentionally wrong expectation in a separate process.

| In-process coupon workload | v0.66.0 | v0.67.0 | Lua 5.4.8 |
| --- | ---: | ---: | ---: |
| Initialize, µs | 172.680 | 167.673 | 14.438 |
| Prepare, µs | 509.442 | 502.993 | 33.379 |
| First call, µs | 254.722 | 77.449 | 1.212 |
| 10,000 calls, ms | 1751.119 | 285.392 | 1.051 |
| Mean per timed call, µs | 175.112 | 28.539 | 0.105 |
| Probe p50 / p95, µs | 171.141 / 181.647 | 29.055 / 29.576 | 0.119 / 0.135 |
| Maximum process high-water mark, bytes | 5,382,144 | 5,242,880 | 2,666,496 |
| Internal peak, bytes (different scopes) | 16,777,216 | 16,777,216 | 6,384 |
| Additional bytes as built | 3,902,307 | 3,901,995 | 273,928 |
| Additional bytes after stripping | 3,777,363 | 3,777,363 | 273,928 |

The combined change reduced median elapsed time by 83.7% on this workload.
Individual runs ranged from 1,703 to 1,818 ms before and 282 to 307 ms
after. The separate creation / step / destruction probes averaged
111.728 / 56.285 / 1.761 µs before and 21.255 / 6.265 / 1.784 µs after
(median of process means). Creation still dominates the SDK cost.
These observations cannot isolate the contribution of each storage change.
CPU frequency and background activity were uncontrolled.

Lua completed this small pure checkout loop about 271 times faster. Reusing
one Lua state and function has a much lower cost here than preparing an
independent policy-checked Brownie Instance for each call. Neither the timing
nor the memory comparison establishes parity of execution contracts. No
conclusion about binary workloads follows from the checkout benchmark.

| Separate CLI workload | Median ms | p95 ms | Peak RSS bytes |
| --- | ---: | ---: | ---: |
| Cold isolated coupon, one input | 1.730 | 2.317 | 4,366,336 |
| Byte project, one row, fresh worker | 3.679 | 4.155 | 7,237,632 |
| Byte project, 16 rows, 16 workers and compiles | 35.170 | 35.935 | 7,163,904 |
| Byte project, 16 rows, one worker and compile | 9.850 | 10.009 | 6,320,128 |

With only seven workflow samples the reported workflow p95 is the maximum.
The byte project comparison measures the existing reuse option. Reuse still
creates an Instance per row.

The locked CLI release build and `python3 -B tools/check-cli-contract.py
--exe build/browniec --test-i32-only` passed. The optimized SDK builder
(`python3 -B tools/build-linux-c-sdk.py`) passed its embedded commerce,
scalar, multi-frame, cancellation, deadline, byte-output and host cases.
No Windows execution, broad regression suite or release promotion was run.

## Compact scalar leaves on Ubuntu

On 2026-12-12 the optimized Linux SDK ran the same checkout cases in
**111.11 ms per 10,000 calls**, down 41.5% from 190.02 ms for the v0.67.0
SDK measured alongside it. Compare the two columns from this run. The older
285.39 ms observation came from a different session. CPU frequency and
background work were uncontrolled.

[Raw comparison and traces](measurements/checkout-0.68.0-ubuntu.json) ·
[Instrumented phase samples](measurements/checkout-0.68.0-phases.json)

| Checked C host workload | v0.67.0 | v0.68.0 | Lua 5.4.8 |
| --- | ---: | ---: | ---: |
| Median 10,000 calls, ms | 190.023 | 111.110 | 0.679 |
| Call probe p50 / p95, µs | 18.629 / 20.146 | 10.899 / 11.725 | 0.076 / 0.086 |
| Create / step / destroy, µs | 13.737 / 4.047 / 1.170 | 7.719 / 2.132 / 1.152 | — |
| Maximum process high-water mark, bytes | 5,242,880 | 5,197,824 | 2,666,496 |
| Incremental allocations per call | 12 | 5 | 0 |
| Incremental requested bytes per call | 268,888 | 14,232 | 0 |
| Incremental gettid calls per evaluation | 31 | 31 | 0 |

The 94.7% reduction in cumulative requested bytes is specific to this
fixture. Peak RSS fell by 45,056 bytes. The admission ceiling and reported
16 MiB accounting charge stayed fixed. Each evaluation still creates a
fresh Instance. Lua reused a single state and was about 164 times faster
in this run. See [measurement boundaries](#measurement-boundaries) for
the differences between the runtime contracts.

### Scope and reproduction

The scalar SDK now skips four aggregate state vectors and three call-stack
vectors for verified leaves. It initializes the verified register count.
[Eligibility](../../src/vm_execution.fy) admits only opcodes 1–32 excluding
CALL, with no array or record catalogs and no call sites. The bounded scan
runs during preparation. Unknown operations keep the general path. The
compact loop checks each deadline, debits one Fuel per instruction including
RETURN and preserves the cursor on yield. Both paths share checked scalar
operations. No API or instruction pricing changed.

Ubuntu 26.04.1 AMD64, Core i5-12450H, logical CPU 2, default stacks, GCC
15.2, Fairy C 0.57.0 and SDK 0.9.0. Use optimized SDK directories from
`python3 -B tools/build-linux-c-sdk.py`. The baseline library matches the
[previous measurement](measurements/checkout-0.67.0-ubuntu.json) by SHA-256.
The seven alternating rounds used the Lua headers and library described
above. For the new optional trace mode, install gprofng and strace.

```sh
taskset -c 2 python3 -B tools/bench-rule-compare.py --sdk "$SDK" \
  --before "$PREVIOUS_SDK" --samples 7 --trace-resources > comparison.json
python3 -B tools/build-linux-c-sdk.py --rule-phase-probe
```

After normal timings the driver builds separate trace hosts with 1 and 101
timed calls and identical fixed work. It subtracts whole-process gprofng
heap totals and strace gettid counts and divides by 100. Zero means no
incremental activity observed. Traced elapsed times are discarded.

The second command produces a standalone instrumented host, with markers
only in disposable source copies. From the printed artifacts directory run
the following command seven times to reproduce the phase samples.

```sh
taskset -c 2 ./rule-phase-probe sdk/examples/coupon-checkout.csv \
  sdk/examples/coupon-checkout.brc sdk/examples/policy-commerce.json \
  sdk/examples/run-scalar.json
```

Median of per-process means over 10,000 calls was 3,936 ns to parse and
validate the run configuration, 1,681 ns in `prepare_value_owner` and 399 ns
for scalar dispatch inside `drive_scalar`. These are selected intervals in a
separate instrumented executable. They include clock overhead and exclude
surrounding SDK work. They should not be summed to estimate normal latency.

### Focused verification

The [SDK differential fixture](../../tests/embed/scalar_entry_host.c) covers
seven rules, eight signed inputs, nine Fuel limits and three step quanta.
All 1,512 rows matched across versions, including result, trap, Fuel and
source spans. Run from the repository root with absolute SDK paths.

```sh
git show e1742dce:tests/embed/scalar_entry_host.c > build/leaf-068.c
cc -std=c11 -Wall -Wextra -Werror -I"$PREVIOUS_SDK/include" build/leaf-068.c \
  -L"$PREVIOUS_SDK" -lbrownie -o build/leaf-check
cp tools/runtime-policy/reference/policy.pure.json build/policy.json
(cd build && LD_LIBRARY_PATH="$PREVIOUS_SDK" ./leaf-check --leaf-vectors > old-leaves.txt)
(cd build && LD_LIBRARY_PATH="$SDK" ./leaf-check --leaf-vectors > new-leaves.txt)
cmp build/old-leaves.txt build/new-leaves.txt
```

The SDK checks passed the exact Fuel boundary, interleaved resume, i64
limits, multi-frame calls, quota rollback, stale handles, cancellation,
deadline, typed replies and staged output. The locked CLI release build,
`check-cli-contract.py --test-i32-only`, i32/i64 batch frames,
`check-cli-examples.py` with branches, array reads, mutable slices and the
fixed ledger corpus, and `verify-buffer-output.py` passed. No full regression
suite, Windows execution, new release archive or promotion was performed.

## Prepared scalar runs on Ubuntu

The [first comparison](measurements/checkout-0.69.0-initial.json) varied
substantially across seven rounds. The v0.68.0 and prepared v0.69.0 medians
were 336.44 and 195.02 ms. A [repeat with identical settings](measurements/checkout-0.69.0-ubuntu.json)
gave the following medians. Compare paths within a run. The host clock and
load varied enough to rule out absolute comparisons with earlier reports.

| In-process coupon rule | v0.68.0 | v0.69.0 JSON per call | v0.69.0 prepared | Lua 5.4 |
| --- | ---: | ---: | ---: | ---: |
| Prepare once, µs | 567.61 | 551.21 | 597.98 | 39.05 |
| 10,000 checked calls, ms | 195.86 | 182.56 | 113.06 | 1.23 |
| Create probe, ns | 13,993 | 12,418 | 5,515 | — |
| Step probe, ns | 3,842 | 3,675 | 3,804 | — |
| Destroy probe, ns | 2,023 | 1,958 | 2,026 | — |
| Allocations per call | 5 | 5 | 3 | 0 |
| Requested bytes per call | 14,232 | 14,232 | 14,208 | 0 |
| Linux gettid calls per evaluation | 31 | 31 | 31 | 0 |

Preparation includes compilation and, for the prepared host, configuration
binding. Each timed call still creates, steps and destroys one Instance.
Separate probes and resource traces do not contribute to batch time.
The prepared path cut batch time by 42.3% against v0.68.0 and 38.1% against
the current per-call JSON path. It still took about 92 times as long as Lua
and missed the 70 ms target. Most requested bytes and all 31 thread identity
lookups remain. The workload excludes worker isolation and process startup.

The SDK stores one parsed configuration per opted-in Program. At publication,
`publish_values_inner` records the fixed reservation and `value_program::seal`
classifies compact scalar leaves by scanning at most 256 instruction headers.
The conservative memory reservation still applies to compact execution.
See [configuration lifetime](../embedding/scalar-entry.md#prepared-scalar-runs).

### Reproduction and checks

Ubuntu 26.04.1 AMD64, GCC 15.2, CPU 2, locked release CLI and Linux C SDK.
Use the Lua include options above for unpacked headers. First run the differential commands above with v0.68.0 as
the previous SDK. The v0.68.0 client loads either library. The current test
client links directly to the new query and requires v0.69.0.

```sh
taskset -c 2 python3 -B tools/bench-rule-compare.py --sdk "$SDK" \
  --before "$PREVIOUS_SDK" --samples 7 --prepared --trace-resources > comparison.json
cc -std=c11 -Wall -Wextra -Werror -I"$SDK/include" tests/embed/scalar_entry_host.c \
  -L"$SDK" -lbrownie -o build/run-check
(cd build && LD_LIBRARY_PATH="$SDK" ./run-check --prepared-vectors > prepared.txt)
cmp build/old-leaves.txt build/prepared.txt
```

The 1,512 rows matched v0.68.0 in both modes, including trap locations and
Fuel. The scalar host checked buffer reuse, invalid binding, duplicate and
stale tokens, Engine and type mismatches, independent deadlines, cancellation,
i64 limits and Program release with a live Instance. The SDK host checks,
commerce example, optional table discovery (14 current, 13 previous),
CLI test-i32 contract and Buffer output checks passed. Windows, full regression
and release packaging remain untested for this change.

## Linux thread identity reuse

Each in-process coupon evaluation used to issue 31 `gettid` system calls
across registry operations and Engine admission and completion. The
[Linux coordinator](../../native/linux-abi-thread-identity.inc) now reads
the kernel ID when assigning a thread lifetime under the registry mutex.
Guard exit checks the cached identity and lock ownership. The
[Engine bridge](../../native/runtime-engine/bridge.inc) also checks the
thread lifetime before finishing the admitted operation. Registry locking,
Program tokens, Instance allocation, step semantics and quotas are unchanged.

The first admission registers a child callback before publishing an identity.
The callback updates a process marker after a normal `fork()`. A copied
thread identity then fails the marker check and the next admission assigns a
fresh lifetime. See [Linux host constraints](../embedding/linux-sdk-package.md)
for unsupported fork scenarios.

### Measurement protocol

Ubuntu 26.04.1 AMD64, GCC 15.2, optimized Linux SDKs, CPU 2. The
[raw comparison](measurements/checkout-0.70.0-ubuntu.json) records library
and host hashes, measurements and separate allocation and syscall traces.
`beforePrepared` and `prepared` run the same C host with the v0.69.0
and v0.70.0 scalar run tables respectively. `before` and `brownie` submit
the configuration JSON on each call. Each process checks the 15-row CSV,
warms up, then times 10,000 evaluations. Reported times are medians of seven
rounds with alternating run order. Isolated worker time is excluded.

```sh
taskset -c 2 python3 -B tools/bench-rule-compare.py --sdk "$SDK" \
  --before "$PREVIOUS_SDK" --prepared --before-prepared \
  --samples 7 --trace-resources > comparison.json
```

Use the Lua include options above when running with unpacked headers.

| Coupon checkout | v0.69 JSON | v0.70 JSON | v0.69 prepared | v0.70 prepared | Lua 5.4 |
| --- | ---: | ---: | ---: | ---: | ---: |
| Prepare once, µs | 381.22 | 390.52 | 383.32 | 392.90 | 31.58 |
| 10,000 calls, ms | 103.43 | 79.75 | 63.41 | 37.52 | 0.729 |
| Create probe, ns | 7,118 | 6,044 | 3,077 | 2,069 | — |
| Step probe, ns | 2,104 | 1,384 | 2,110 | 1,354 | — |
| Destroy probe, ns | 1,118 | 361 | 1,130 | 357 | — |
| Allocations per call | 5 | 5 | 3 | 3 | 0 |
| Requested bytes per call | 14,232 | 14,232 | 14,208 | 14,208 | 0 |
| Additional gettid calls per evaluation | 31 | 0 | 31 | 0 | 0 |

The v0.70 prepared batch took 40.8% less time and the per-call JSON batch
took 22.9% less time. For both v0.70 hosts, strace counted one `gettid`
for the entire process at both one and 101 evaluations. The prepared path
still took 51.5 times as long as Lua. Allocation volume remained unchanged.
Compare only within this run. Even the previous version's prepared median
was below 70 ms on this occasion and the new samples ranged from 37.35 to
56.24 ms. These results do not establish an absolute latency guarantee.

### Linux verification

The [standalone coordinator test](../../tests/native/linux_abi_identity.c)
passed with both blocking and try-lock admission. It covers 10,000 repeated
entries, recursion, invalid release, a fork child and 16 successive threads.
The [SDK test](../../tests/embed/linux_sdk_host.c) rejected inherited and
foreign handles and completed the parent's pending host request. The optimized
Linux SDK passed its host suite. The exported symbol names and versions from
`nm -D --defined-only` matched v0.69.0.

```sh
cc -std=c11 -D_GNU_SOURCE -Wall -Wextra -Werror -pthread -Inative \
  tests/native/linux_abi_identity.c -o build/identity
build/identity
python3 -B tools/build-linux-c-sdk.py
python3 -B tools/check-cli-contract.py --exe build/browniec --test-i32-only
python3 -B tools/verify-buffer-output.py build/browniec
```

Both `--leaf-vectors` and `--prepared-vectors` returned the same 1,512
rows per mode against v0.69.0 and v0.70.0 using the scalar host above.
The locked release CLI passed the focused contract and Buffer checks
(SHA-256 `704eb2301fe5dbdc76c71cf2f8cf89a9b8a338bd804382c2e22490c801f91737`).
No Windows execution, full regression suite or release packaging was performed.

## Single-slot invocation storage on Ubuntu

The [Engine](../../src/runtime_engine.fy) publishes one Invocation per value
Output and rejects any other live count in `drive_value_inner`. Previously
`prepare_value_owner` used the standard vector's initial capacity of eight.
The [shared native projector](../../native/windows-value-invocation.c) now
checks the empty descriptor, element width and alignment, then requests one
element through the Engine's existing `reserve_single_slot` allocator. Fairy
still owns the vector, including cleanup on preparation failure. The previous
[admission charge](../../src/value_invocation.fy) remains conservative, so
this optimization does not increase guest heap limits.

The [SDK](../../native/runtime-engine/preview.inc) can keep one cleared
scalar Instance control block per Engine. Successful destruction drops the
VM state and retires the public handle before clearing the block. A later
scalar create takes exclusive ownership and publishes a fresh handle.
Concurrent live Instances still use separate storage. Failed creation frees
the block and refunds its charge. Idle storage remains charged until reuse,
another control reservation or Engine teardown. A new compile or configuration
reservation first evicts the spare so it cannot exclude that request.
Registers, Fuel, deadline and terminal events are fresh for each evaluation.

### Coupon measurements

[Raw samples and resource traces](measurements/checkout-0.71.0-ubuntu.json)
cover the same command as v0.70 above with the optimized v0.71.0 and
v0.70.0 Linux SDKs. Ubuntu 26.04.1 AMD64, GCC 15.2, CPU 2, seven rounds
in alternating order. The host checks 10,000 in-process evaluations per
round after warmup. Resource counts subtract the one-call trace from the
101-call trace and divide by 100. This excludes the first control allocation.
Requested bytes measure allocation traffic, not resident memory.

| Coupon checkout | v0.70 JSON | v0.71 JSON | v0.70 prepared | v0.71 prepared | Lua 5.4 |
| --- | ---: | ---: | ---: | ---: | ---: |
| Prepare once, µs | 417.98 | 429.62 | 421.65 | 461.79 | 29.91 |
| 10,000 calls, ms | 99.16 | 99.38 | 48.19 | 47.46 | 0.885 |
| Allocations per call | 5 | 4 | 3 | 2 | 0 |
| Requested bytes per call | 14,232 | 1,968 | 14,208 | 1,944 | 0 |
| Additional gettid calls per evaluation | 0 | 0 | 0 | 0 | 0 |

The prepared path requested 86.3% fewer bytes per evaluation. Seven unused
1,688-byte slots and one 448-byte SDK control block account for the 12,264
bytes saved. Two allocations remain for the Invocation and register bank.
Maximum process RSS for the prepared host rose from 5,271,552 to 5,332,992
bytes. The prepared median fell 1.5%, while per-call JSON took 0.2% longer.
The sample ranges overlap, so these timings provide little evidence of a
repeatable speedup. The prepared batch still took 53.6 times as long as Lua.

### Verification of ownership and reuse

The [scalar host](../../tests/embed/scalar_entry_host.c) tests cancellation
followed by reuse, rejection of stale handles, overlapping live Instances,
overflow, malformed configuration with a spare available, and recovery.
The optimized Linux SDK host suite passed, including quota rollback, typed
replies, i64 results, staged compilation and the commerce example. Public
symbol names and versions matched v0.70.0. Both vector modes matched all
1,512 rows against v0.70.0, including result, trap, Fuel and diagnostic spans.

```sh
python3 -B tools/build-linux-c-sdk.py
python3 -B tools/check-cli-contract.py --exe build/browniec --test-i32-only
python3 -B tools/verify-buffer-output.py build/browniec
# From the new SDK build's sdk-checks directory, using absolute SDK paths
for mode in leaf prepared; do
  LD_LIBRARY_PATH="$PREVIOUS_SDK" ./scalar-entry-host --"$mode"-vectors > "old-$mode.txt"
  LD_LIBRARY_PATH="$SDK" ./scalar-entry-host --"$mode"-vectors > "new-$mode.txt"
  cmp "old-$mode.txt" "new-$mode.txt"
done
```

The locked release CLI passed the focused contract and Buffer checks
(SHA-256 `62a752c6c890b97f8317a35af33ed4eadd3fd4eaa021e35071ab59c62291af7d`).
Windows execution, full regression and release packaging remain unverified.

## Synchronous scalar evaluation on Ubuntu

The [new query](../embedding/scalar-entry.md#synchronous-scalar-evaluation)
uses the existing prepared configuration. One Program admission spans
evaluation and delivery of a terminal event. The host avoids public Instance
registration, lookup and destruction. This API is synchronous and cannot
yield to a scheduler or accept cancellation during evaluation.

In [runtime_engine.fy](../../src/runtime_engine.fy),
`prepare_policy_value_inner` checks the selected entry, policy, live Instance
limit, payload accounting and deadline. Eligible rules reserve and release the
normal payload budget around execution. In
[value_invocation.fy](../../src/value_invocation.fy), `evaluate_leaf` uses
128 stack registers and the existing `vm_execution::run_leaf` loop in groups
of up to 4,096 instructions. Fuel and deadline checks continue across groups.
The two paths share event and source-span conversion. Rules with calls or
other unsupported leaf shapes use an internal Instance and can allocate.
Scalar results have no byte payload, so the SDK also skips output lookup
when a resumable scalar Instance returns.

### In-process coupon rule

[Raw comparison and traces](measurements/checkout-0.72.0-ubuntu.json) from
Ubuntu 26.04.1 AMD64, GCC 15.2, CPU 2 and optimized Linux SDKs. Seven rounds
alternated execution order. Each process checked the CSV results, with 100
warmup evaluations before timing 10,000 calls. The driver also required
each implementation to reject an incorrect expected result. The worker
and process startup are outside the measured batch.

| Path | Prepare once, µs | 10,000 calls, ms | Allocations per call | Requested bytes per call |
| --- | ---: | ---: | ---: | ---: |
| v0.71 JSON per call | 358.25 | 76.58 | 4 | 1,968 |
| v0.72 JSON per call | 358.64 | 78.58 | 4 | 1,968 |
| v0.71 prepared Instance | 367.93 | 36.74 | 2 | 1,944 |
| v0.72 prepared Instance | 378.90 | 36.59 | 2 | 1,944 |
| v0.72 synchronous prepared | 367.17 | 9.17 | 0 | 0 |
| Lua 5.4 | 26.22 | 0.691 | 0 | 0 |

The new API reduced median time by 75.0% against v0.71 prepared execution.
The batch still took 13.3 times as long as Lua. Upgrading alone left the
resumable prepared median within 0.4% and increased the JSON median by 2.6%.
The synchronous batch ranged from 9.04 to 9.67 ms. Separate one-call and
101-call traces each counted 34 allocations totaling 4,819,844 bytes in the
whole process. The measured incremental cost was zero for this rule. The
configured accounting peak remained 16 MiB.

```sh
taskset -c 2 python3 -B tools/bench-rule-compare.py --sdk "$SDK" \
  --before "$PREVIOUS_SDK" --prepared --before-prepared --sync \
  --samples 7 --trace-resources > comparison.json
```

### Verification

The [scalar host](../../tests/embed/scalar_entry_host.c) checked stale tokens,
wrong Engine and width, i64 minimum, four live Instances exhausting the
64 MiB budget, quota recovery, an 8,192 Fuel loop and a 10 ms deadline.
The 1,512 prepared vectors compared synchronous and resumable events including
traps, Fuel, peak charge and source spans. Both vector modes matched v0.71
output. Use each SDK's own host because the new host links the new symbol.

```sh
python3 -B tools/build-linux-c-sdk.py
python3 -B tools/check-cli-contract.py --exe build/browniec --test-i32-only
python3 -B tools/verify-buffer-output.py build/browniec
for mode in leaf prepared; do
  (cd "$PREVIOUS_SDK/../sdk-checks" && ./scalar-entry-host --"$mode"-vectors) > "build/old-$mode.txt"
  (cd "$SDK/../sdk-checks" && ./scalar-entry-host --"$mode"-vectors) > "build/new-$mode.txt"
  cmp "build/old-$mode.txt" "build/new-$mode.txt"
done
```

The SDK suite including the commerce host passed. Discovery reported 15
optional tables on v0.72 and 14 on v0.71. The locked release CLI passed the
focused CLI and Buffer checks (SHA-256
`dedbeeebd6be55096db76c657ed27613598d00a9dc94329cdd207fdaaa84398e`).
Windows execution, full regression and release packaging remain unverified.

## Ordered scalar batches on Ubuntu

The [batch query](../embedding/scalar-entry.md#ordered-scalar-batches)
keeps a single Program admission across 1–64 inputs. For eligible scalar
leaves, [prepare_policy_value_inner](../../src/runtime_engine.fy) checks
the immutable rule, run policy and live limits once. One payload reservation
covers sequential evaluation. Each row still starts with fresh scratch,
Fuel and a deadline. The existing VM checks the clock and debits Fuel for
each instruction. The [bridge](../../native/runtime-engine/bridge.inc)
stages typed events in bounded private storage. The [SDK](../../native/runtime-engine/preview_scalar_entry.inc)
publishes compact results only after the group succeeds. Helper calls and
other non-leaves use v0.72 synchronous execution per row under the same
Program admission. No executed prefix is retried.

### Coupon benchmark

[Raw samples and traces](measurements/checkout-0.73.0-ubuntu.json) cover
Ubuntu 26.04.1 AMD64, GCC 15.2, optimized SDKs, CPU 2 and seven alternating
rounds. Each host checks the same 15-row CSV and rejects a deliberately
incorrect expectation. The timed loop checks 10,000 evaluations. The batch
host fills the input arrays and checks all results inside the timer. It
makes 156 calls of 64 rows and one of 16. First-call and percentile probes
use one row per call. Process startup and isolated workers are excluded.

```sh
taskset -c 2 python3 -B tools/bench-rule-compare.py --sdk "$SDK" \
  --before "$PREVIOUS_SDK" --sync --before-sync --batch-size 64 \
  --samples 7 --trace-resources > comparison.json
```

The first run showed substantial variation across all hosts. A
[repeat with the same settings](measurements/checkout-0.73.0-repeat.json)
had tighter ranges. Compare paths within each column.

| 10,000 checked inputs | First median, ms | Repeat median, ms |
| --- | ---: | ---: |
| v0.72 JSON per input | 137.430 | 78.620 |
| v0.73 JSON per input | 136.744 | 78.409 |
| v0.72 synchronous | 15.913 | 9.245 |
| v0.73 synchronous | 16.179 | 9.332 |
| v0.73 groups of up to 64 | 9.195 | 5.347 |
| Lua 5.4 | 1.161 | 0.694 |

Grouping cut median time by 42.2% against v0.72 synchronous calls in both
runs. The single-input API was 1.7% and 0.9% slower respectively. The grouped
workload took 7.9 and 7.7 times as long as Lua, which evaluates one input at
a time. These are throughput measurements for already available inputs and
exclude queueing. The new API does not make an individual request faster.
The coupon batch and both synchronous paths showed zero incremental heap
allocations and zero incremental thread ID queries per input. Rules that call
helpers can still allocate. Each row retained its 16 MiB accounting limit.

### Verification

The [scalar host](../../tests/embed/scalar_entry_host.c) checked empty,
oversized and full groups, capacity, token reuse, wrong Engine and width,
i64 extremes, live quota exhaustion, deadline recovery and mixed success
and trap results. In prepared mode the host compared batch rows against
synchronous and stepped events for 1,512 cases, including helper calls,
Fuel boundaries, accounting and source spans. Both vector outputs matched
v0.72. The commerce example and Linux SDK suite passed. Optional table
discovery reported 16 current and 15 previous queries.

```sh
python3 -B tools/build-linux-c-sdk.py
python3 -B tools/check-cli-contract.py --exe build/browniec --test-i32-only
python3 -B tools/verify-buffer-output.py build/browniec
for mode in leaf prepared; do
  (cd "$PREVIOUS_SDK/../sdk-checks" && ./scalar-entry-host --"$mode"-vectors) > "build/old-$mode.txt"
  (cd "$SDK/../sdk-checks" && ./scalar-entry-host --"$mode"-vectors) > "build/new-$mode.txt"
  cmp "build/old-$mode.txt" "build/new-$mode.txt"
done
```

The locked release CLI passed the focused contract and Buffer checks
(SHA-256 `d4f83bbe93df2243f981cea82d9e5ec277d5ccb30c48c40608a74632564efdbe`).
Windows execution, full regression and release packaging remain unverified.

## ABI 3 bulk evaluation on Ubuntu

2026-12-12, Ubuntu 26.04.1 AMD64, Core i5-12450H, GCC 15.2 -O2,
Fairy C v1.9.1, Lua 5.4.8. The [driver](../../tools/bench-rule-host.c)
loads a prepared coupon rule per process, cycles through the same 15 cases,
and checks every answer in the timed region. SDK input filling, worker startup,
joins and publication are timed. Preparation and isolated workers are excluded.
Lua evaluates one input per call with its existing instruction-count hook.
The SDK uses 256 Fuel per row and a one-second per-row deadline. Bulk has
a ten-second overall deadline and 16384-row windows. The bulk driver warms
one input, other modes warm 100. Single-lane modes ran on logical CPU 2.
Four lanes were allowed on CPUs 2, 0, 4 and 6 (distinct physical cores).
Seven samples per mode alternate forward and reverse order.

| Median elapsed time | [First run](measurements/checkout-1.2.0-dev.1-ubuntu.json) | [Repeat](measurements/checkout-1.2.0-dev.1-repeat.json) |
| --- | ---: | ---: |
| 1.1 synchronous, 10000 | 86.488 ms | 197.239 ms |
| 1.2 synchronous, 10000 | 7.804 ms | 19.450 ms |
| 1.1 groups of 64, 10000 | 94.135 ms | 174.680 ms |
| 1.2 groups of 64, 10000 | 6.904 ms | 17.117 ms |
| Lua 5.4, 10000 | 2.469 ms | 4.724 ms |
| 1.2 bulk, one lane, 100000 | 84.002 ms | 180.889 ms |
| 1.2 bulk, four lanes, 100000 | 34.467 ms | 87.788 ms |

The v1.1 comparison library was rebuilt at -O2 using the retained generated
transport and runtime from 3132e0d4 and the corresponding C sources. The
1.1 full path initializes 4096 register cells per row. This coupon qualifies
for the smaller 1.2 path. The two runs had substantial variation. Compare
within a column. Groups of 64 used 2.80 and 3.62 times the Lua elapsed time.
The four-lane speedups over one lane were 2.44 and 2.06. The intended 2.5x
minimum was not reached. These results do not predict workloads containing
calls or unproven loops, and cannot establish an improvement over historical
0.73 measurements on a different toolchain.

Use SDK directories containing the respective optimized libbrownie.so.3
files and Lua 5.4 headers. The 1.2 SDK supplies the build header.

```sh
python3 -B tools/bench-abi3.py --sdk "$SDK" --previous "$PREVIOUS_SDK" \
  --lua-include "$LUA_INCLUDE" --cpus 2,0,4,6 --samples 7
```

## ABI 3 prepared scalar execution on Ubuntu

2026-12-12, Ubuntu 26.04.1 AMD64, Core i5-12450H, default stacks,
GCC 15.2 -O2, Fairy C v1.9.1. Compare 1.11.0-dev.1 and 1.12.0-dev.1
using the same C driver, affinity, 15 coupon cases and timed regions as
the 1.2 protocol above. The additional helper workload moves the coupon
body to a function called by evaluate. It uses batches of 64 on both SDKs.
Each column is an independent set of 31 alternating samples. The JSON
records library and driver digests. Only compare times within a column.

```sh
python3 -B tools/bench-abi3.py --sdk "$SDK" --previous "$PREVIOUS_SDK" \
  --lua-include "$LUA_INCLUDE" --cpus 2,0,4,6 --samples 31 --helper
```

| Median time | [First run](measurements/checkout-1.12.0-dev.1-ubuntu.json) | [Repeat](measurements/checkout-1.12.0-dev.1-repeat.json) |
|---|---:|---:|
| Single, 10k, 1.11 → 1.12 | 2.449 → 1.896 ms | 2.431 → 1.891 ms |
| Groups of 64, 10k, 1.11 → 1.12 | 2.199 → 1.634 ms | 2.184 → 1.620 ms |
| Helper, 10k, 1.11 → 1.12 | 4.226 → 3.141 ms | 4.209 → 3.124 ms |
| Lua 5.4, 10k | 0.719 ms | 0.703 ms |
| Bulk 1.12, one lane, 100k | 17.936 ms | 17.953 ms |
| Bulk 1.12, four lanes, 100k | 7.520 ms | 7.580 ms |

Single evaluation took 22–23% less time and helper evaluation about 26%
less. The two other targets remain open. Groups of 64 took 2.27–2.31
times the Lua elapsed time against a goal of at most 2. Four lanes yielded
2.37–2.39x against a goal of 2.5x. This measures prepared execution only.
It excludes compilation, isolated workers and general language workloads.

The [separate tuner run](measurements/checkout-1.12.0-dev.1-tune.json)
cycled the same 15 input values for 100000 rows with affinity 2,0,4,6,
five samples, 2500000 total Fuel and 5000 ms per call. It recommended
four workers and 16384-row windows. This times native bulk calls only.
It excludes input preparation and result comparisons, so its times cannot
be substituted into the C driver table.

## Typed Worker checkout batches on Ubuntu, SDK 3.43.0

Ubuntu 26.04.1 LTS x86_64, Intel Core i5-12450H, headless Chrome
159.0.8154.112, 2026-12-21. Web build.json SHA-256 values were
`669cdeb08a875fea1fbe6cb3a545b7cbc8344f4b68c2fd4731961ccc31d47590`
(3.42.0) and
`bfc34ff388034c3409c2961286602011ffbfc3b4c0c580191cd1dda64ffcde45`
(3.43.0). With both local candidates built, run three times.

```sh
node tools/web/verify.cjs --typed-baseline build/v342/candidate/web \
  --sdk build/v343/candidate/native --web-dir build/v343/candidate/web
```

Each browser prepared the previous and current checkout sessions once in
that order. Preparation includes first load and is sensitive to cache state.
Each size used four warm-up pairs and 36 measured pairs with alternating
order. Times in ms below show previous → current. Single is p95 of means
over 100 ordinary tick calls per sample. Batch is p95 of one 1,000-row
tickMany per sample, switching from 1,000 requests to one with batch enabled
and a 1,000 ms tick deadline. The latter includes packing and result delivery.

| Run | Prepare | Single | Batch | Batch reduction |
| --- | --- | --- | --- | --- |
| 1 | 63.5 → 42.4 | 0.137 → 0.122 | 110.5 → 7.4 | 93.3% |
| 2 | 54.3 → 35.0 | 0.101 → 0.082 | 64.7 → 5.0 | 92.3% |
| 3 | 61.0 → 38.5 | 0.116 → 0.106 | 62.2 → 4.8 | 92.3% |

All three runs met the 30% reduction and 5% single regression thresholds.
Batching remains opt-in because it requires a whole-tick deadline.
Chrome verification checked 24,000 packed bytes for checkout and 13,000
for 1,000 five-byte ledger rows, the exact 1 MiB transfer cap and rejection
one byte above it. Caller buffers remain attached. Peak process memory and
individual single-call tail latency were not measured. These results cover
one Linux machine and browser, with no Windows or cross-browser claim.
