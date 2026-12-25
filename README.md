# Brownie C

**English** | [한국어](README.ko.md) | [Español](README.es.md) | [中文](README.zh.md) | [Français](README.fr.md) | [हिन्दी](README.hi.md)

Brownie C (`.brc`) lets applications embed rules for tasks such as calculating a discount or checking a binary record. A bounded bytecode VM written in Fairy C checks each program before execution.

[4.1.0 development SDK (ABI 6)](docs/embedding/abi6.md) ·
[3.70.0 SDK Guide (ABI 5)](docs/embedding/abi5.md) ·
[Verified local bundles and rollback](docs/engineering/abi5-bundles.md) ·
[Language Guide](tools/abi5/spec/language.md) ·
[Grammar](tools/abi5/grammar.ebnf) ·
[Docs Site](docs-site/src/content/docs/en/index.md) ·
[Releases](https://github.com/0disoft/browniec/releases)

> [!WARNING]
> Do not use Brownie C for critical projects before `v7.7.0`.
> Once `v7.0.0` is released, all prior releases and downstream dependencies will be removed.

## Design Goals

Hosts should be able to embed rules safely and predict their cost. The host approves inputs and sets a Fuel budget. Rules run without garbage collection, floating-point operations or direct access to external I/O.

We aim to keep the runtime small and ship only the artifacts each target needs. Verification covers the listed targets and workloads. Measure size and latency in your own application.

## Development SDK · Brownie C 4.1.0 (ABI 6)

On Linux AMD64, the isolated **[Brownie C 4.1.0 development SDK (`ABI 6`, `Fuel 5`)](docs/embedding/abi6.md)** exports `bc_get_api_v6` via `build/sdk6` (`libbrownie.so.6`, `libbc6frame.so`) and the `./brownie4` CLI (`migrate`, `run`, `--version`). It links a private copy of the reviewed Fairy C `4.38.0` (`fairyc-language/24`) scalar engine, requires proofs on every path, and adds explicit `span` and optional `field` framing bounds (`examples/v4/frame.brc`). Existing ABI 5 programs and `./brownie` remain separate.

```sh
source build/abi5-dev/env.sh
python3 -B tools/abi6/build.py
/usr/bin/python3 -B tools/abi6/verify.py
./brownie4 --version
```

## Retained Development Baseline · Brownie C 3.70.0 (ABI 5)

These instructions follow `HEAD`. The latest published Git tag is **[`v3.50.0`](https://github.com/0disoft/browniec/tree/v3.50.0)** ([release notes](docs/ops/releases/v3.50.0.md)); older tag [v0.42.0](https://github.com/0disoft/browniec/tree/v0.42.0) predates ABI 5.

The retained Linux AMD64 **Brownie C 3.70.0 rule SDK (`ABI 5`, `brownie.fuel/4`)** is exposed via `./brownie` and `libbrownie.so.5` with C and Rust bindings. Configured ABI 5 development workspaces use [Fairy C v4.38.0 and language 24](tools/abi5/fc24/README.md); the separate historical root `toolchain.json` lock stays on Fairy C `v3.30.0` (`language 21`).

- **[Worker ranges](docs/engineering/abi5-web.md#wide-endpoints)** — Worker range policies support `i32`, `i64` and `u64`.
- **[3.47–3.50](docs/embedding/abi5.md#rust-multi-plan-ticks-in-347)** — Rust supports multi-plan ticks. Trace intermediate differences, review replay suites and probe a new session before switching.
- **[3.46](docs/engineering/abi5-tick-workspace.md)** — The trial missed the 10% p95 target. The original VM remains in use.
- **[3.41–3.45](docs/embedding/abi5.md#execution-targets-in-341)** — Check target compatibility before approval. Typed batches preserve order and support `u64` values.
- **[3.37–3.40](docs/engineering/abi5-bundles.md)** — Reuse tick storage, submit movement in one Worker request, replay selected ticks offline and roll back verified bundles.
- **[3.33–3.36 · Experimental browser SDK](docs/engineering/abi5-web.md)** — Shared cases compare native, reference and browser results and Fuel. Typed Workers support scalar, byte and record inputs, recovery and whole-tick deadlines.
- [Compare input limits and proof coverage for two Fuel budgets (3.32)](docs/embedding/abi5.md#compare-input-limits-and-fuel-in-332) · `analyze --compare-limits`
- [Fixed-width arithmetic and Fuel (3.27)](docs/embedding/abi5.md#fixed-width-arithmetic-and-fuel-in-327) preserve 64-bit values and proof bounds independently of index width.
- [Fixed-width instructions (3.26)](docs/embedding/abi5.md#fixed-width-instructions-in-326) keep proof operands and VM registers in separate words.
- [Fixed-width VM events (3.25)](docs/embedding/abi5.md#fixed-width-events-in-325) preserve 64-bit results across two 32-bit words.
- [Scalar reference build (3.24)](docs/embedding/abi5.md#scalar-reference-profile-in-324) for single-owner execution without x86 lane codecs or pthreads.
- [Game ticks (3.23)](docs/embedding/abi5.md#game-ticks-in-323) share one Fuel budget and publish results only after every rule returns.
- [Engine adapter (3.22)](docs/embedding/abi5.md#engine-adapter-in-322) with integer handles, proven replacement and byte-buffer events.
- [Native game rule example (3.21)](docs/embedding/abi5.md#native-movement-rule-in-321) with reusable approval, overflow handling and tick timing.
- **Sampled comparison (3.20)**: Deliver active results first and compare selected requests against a staged candidate with a separate deadline. [Host API](docs/embedding/abi5.md#sampled-deployment-comparison-in-320)
- **Packet processing (3.19)**: Streams can borrow complete frames during a feed. Eight-byte records support vectorized i32le field sums. [Measurements](docs/embedding/abi5.md#contiguous-frames-and-packed-sums-in-319)
- **Pipeline streams (3.18)**: Process framed rows through one retained pipeline with a shared deadline and per-stage results. [SDK](docs/embedding/abi5.md#pipeline-streams-in-318)
- **Scalar entry (3.17)**: Decode scalar inputs once into the VM workspace and reuse them for range checks. [Local CPU measurements](docs/embedding/abi5.md#scalar-entry-in-317)
- **Corpus comparison (3.16)**: Compare two approved deployments over JSONL or framed packets and review differences, host rejections and Fuel changes. [CLI](docs/embedding/abi5.md#compare-a-corpus-in-316)
- **Rule routes & deployment comparison (3.14)**: Stage, publish, and reapprove rollbacks for rule snapshots, and run `diff` / `compare` across prepared deployments ([details](docs/embedding/abi5.md#rule-routes-and-deployment-comparison-in-314)).
- **Native pipelines & resumable streams (3.13)**: Execute typed 2–8 stage pipelines and resumable framed streams with optional shared deadlines (3.8) ([details](docs/embedding/abi5.md#native-pipelines-and-resumable-streams-in-313)).
- **Packed records & SIMD byte ops (3.12)**: Inspect packed layouts (`le`/`be`) and aggregate typed record fields (`sum`, `min`, `max`, `count`, `find`) ([details](docs/embedding/abi5.md#record-field-operations-in-312)).
- **Reusable workspaces & ordered batches (3.7, 3.11)**: Reuse caller-owned VM scratch and batch buffers to evaluate up to `4,096` rows per call ([details](docs/embedding/abi5.md#reusable-execution-workspace-in-311)).
- **Static Fuel bounds & compact images (3.5, 3.6, 3.10)**: Explain path-sensitive Fuel bounds, specialize helper call contexts, enforce approved scalar ranges, and emit compact rule images ([details](docs/embedding/abi5.md#call-contexts-and-scalar-ranges-in-310)).
- **Contract discovery & optional telemetry (3.9, 3.14)**: Query SDK limits and input types with `./brownie limits --json`, and opt into per-plan/stage execution counters (`BC5_EXT_TELEMETRY`).

Example rule (`examples/v3/checkout.brc`):

```text
rule checkout(subtotal: i64, member: bool, coupon: i64): i64 {
    if subtotal < 0 {
        fail InvalidSubtotal
    }
    if coupon < 0 {
        fail InvalidCoupon
    }
    var total := subtotal
    if member && subtotal >= 30000 {
        if coupon > subtotal {
            total = 0
        } else {
            total -= coupon
        }
    }
    if total < 30000 {
        total += 3000
    }
    return total
}
```

### Quickstart (ABI 5 / Linux AMD64)

For a trusted local 3.70.0 consumer archive, verify its SHA-256 against
your approved copy and extract it into a fresh versioned directory.
The [handoff guide](docs/engineering/abi5-370-handoff.md) covers archive
creation, supported calls and rollback to 3.60.0.

```sh
archive=build/v370-stage10/brownie-3.70.0.tar.gz
prefix=build/v370-stage10/install/3.70.0
mkdir -p "$(dirname "$prefix")"
mkdir "$prefix" && tar -xzf "$archive" -C "$prefix" || exit 1
sdk="$prefix/native"
"$sdk/bin/brownie" check "$sdk/examples/checkout.brc"
"$sdk/bin/brownie" analyze "$sdk/examples/ledger.brc" --explain
"$sdk/bin/brownie" limits --json
```

With the [ABI 5 development profile](tools/abi5/fc24/README.md) enabled, the following build refreshes native, reference and web together. Without this profile the existing language 21 workflow remains available.

```sh
python3 -B tools/build-abi5.py
./brownie check examples/v3/checkout.brc
./brownie analyze examples/v3/ledger.brc --explain
./brownie limits --json
```

See [examples/v3](examples/v3), the [compact language guide](tools/abi5/spec/language.md), [grammar](tools/abi5/grammar.ebnf), and [ABI 5 verification commands](docs/embedding/abi5.md#build-and-verify-in-the-repository). Run `/usr/bin/python3 -B tools/verify-abi5.py build/sdk5` to verify the built SDK.

### `brownie` CLI Commands (ABI 5)

| Command | Purpose |
| --- | --- |
| `brownie init PROJECT [--template ...]` | Scaffold a rule project (`shipping`, `checkout`, or `ledger`) |
| `brownie prepare PROJECT [options]` | Compile and prepare a deployment directory with bounds, limits, and draft/issued policies |
| `brownie check PROJECT [--json]` | Compile and statically verify a v3 rule without executing it |
| `brownie run PROJECT --deployment ... --policy ... --run ... --input ...` | Execute an approved rule on a JSON scalar or raw byte input |
| `brownie pipeline PROJECT --input ...` | Run a multi-stage typed rule pipeline |
| `brownie stream PROJECT --deployment ... --policy ... --run ... --input ...` | Stream framed rows with optional `--batch-size` |
| `brownie analyze PROJECT [--explain] [--input-bytes N] [--ranges ...]` | Compute structural Fuel upper bounds and explain cost paths |
| `brownie inspect PROJECT [--layouts]` | Inspect compiled rule metadata and packed record layouts |
| `brownie fmt` / `brownie fix` / `brownie explain` | Format source, apply safe fixes, or explain diagnostic codes |
| `brownie diff OLD NEW` / `brownie compare OLD NEW --input ...` | Diff prepared deployment metadata or compare execution results and Fuel deltas |
| `brownie preflight PREPARED --target typed-worker --json` | Check Worker compatibility without granting approval |
| `brownie analyze PROJECT --compare-limits BEFORE AFTER` | Compare input limits, Fuel bounds and budgets |
| `brownie compare OLD NEW --corpus FILE --format jsonl --strict-contract` | Compare results and Fuel across a corpus and report strict route compatibility |
| `brownie tick-record TICK ACTIVE --inputs FILE` | Save a replay case using explicit inputs |
| `brownie tick-replay CASE ACTIVE CANDIDATE --inputs FILE --trace` | Locate the first difference, including intermediate results |
| `brownie tick-replay --suite SUITE ACTIVE CANDIDATE` | Evaluate required cases and allowed changes without switching sessions |
| `brownie migrate PROJECT` | Migrate older project manifests |
| `brownie limits [--json]` | Show ABI 5 limits (`65,536` source bytes, `128` functions, `4,096` batch rows, `1,048,576` input bytes) and input types |

## Previous SDKs (ABI 4 / ABI 3)

- **[Linux AMD64 SDK 2.5.0 (ABI 4)](docs/embedding/abi4.md)**: Connects up to eight [rules in a pipeline](docs/embedding/abi4.md#rule-pipelines-in-25), supports [framed streams](docs/embedding/abi4.md#framed-streams-in-24), proves Fuel bounds for [supported byte rules](docs/embedding/abi4.md#byte-rule-proofs-in-22), and accepts named records with up to eight integer fields. See [single-worker measurements](docs/embedding/abi4.md#single-worker-execution-in-23) and the [checkout example](examples/record-checkout.brc). Keep the ABI 3 SDK for rollback and reapprove migrated projects before running them.
- **[Linux AMD64 development SDK 1.59.0 (ABI 3)](docs/embedding/abi3.md#relocatable-sdk)**: Provides `browniec-sdk`, CMake, pkg-config, and Rust for single and batched integer and read-only byte rules. [Packet benchmark](docs/embedding/abi3.md#prepared-byte-calls-and-benchmarking-in-115) · [Automatic scheduling and tuning](docs/embedding/abi3.md#adaptive-byte-batches-in-119)

## Legacy CLI and Language (`browniec` 0.73 / ABI 2)

> [!NOTE]
> The root `fairy.toml` manifest, older examples (`examples/*.brc`), and the `browniec` CLI stay on the legacy `brownie.safe/0.3` / `0.73` line (separate from `brownie` 3.70.0 / ABI 5). The [docs site](docs-site/src/content/docs/en/index.md) covers both the 3.70.0 (ABI 5) track and legacy chapters.

### At a Glance

- **Static checks before execution**: Type mismatches, missing `switch` cases, and conflicting `ref` / `ref mut` slice borrows are rejected before the VM runs.
- **Deterministic `--fuel` metering**: Every VM operation consumes Fuel (default `256`, max `16,000,000`), stopping infinite loops cleanly; integer overflow, division by zero, and out-of-bounds accesses also trap cleanly.
- **Contained VM boundary**: Bytecode is generated only in memory from source—there is no JIT, external bytecode loading, GC, floating-point type, raw pointer (`ptr`), or ambient OS I/O.
- **Isolated execution and host policies**: Supports `--isolated` execution (Windows AppContainer/Job workers or Linux child workers) and explicit policy/catalog grants for structured host access.
- **Embeddable C SDK (revision 2)**: Separate [Windows](docs/embedding/windows-c-sdk.md) and [Linux](docs/embedding/linux-c-sdk.md) C SDK packages for trusted native host applications.

Legacy example (`examples/shipping-fee.brc`):

```c
module main;

fn i32 evaluate(i32 order_total) {
    if (order_total < 30000) {
        return 3000;
    }
    return 0;
}
```

### Quickstart (Legacy `browniec` Releases)

Download the CLI ZIP for Windows AMD64 or Linux AMD64 and the matching
`SHA256SUMS.txt` into the same directory. The ZIP includes the answer and shipping-fee
examples used here. The CLI runs with the platform's system libraries. [Download releases](https://github.com/0disoft/browniec/releases)

#### Windows AMD64

```powershell
$archives = @(Get-Item .\browniec-*-windows-amd64-????????.zip -ErrorAction SilentlyContinue)
if ($archives.Count -ne 1) { throw 'Keep one Windows CLI ZIP in this folder' }
$archive = $archives[0]
$expected = @(Get-Content .\SHA256SUMS.txt | Where-Object { $_ -like "*  $($archive.Name)" })
if ($expected.Count -ne 1 -or (Get-FileHash $archive.FullName -Algorithm SHA256).Hash -ne ($expected[0] -split '  ', 2)[0]) {
    throw 'CLI ZIP checksum mismatch'
}
Expand-Archive -LiteralPath $archive.FullName -DestinationPath .\browniec-cli -ErrorAction Stop
Set-Location .\browniec-cli -ErrorAction Stop
.\browniec.exe check examples/answer.brc --json
.\browniec.exe run examples/answer.brc --json
.\browniec.exe eval-i32 examples/shipping-fee.brc 29999 --json
```

#### Linux AMD64

The Linux commands use SHA-256 verification and ZIP extraction tools
(`sha256sum` and `unzip`).

```sh
set -- browniec-*-linux-amd64-????????.zip
if [ "$#" -eq 1 ] && [ -f "$1" ]; then
    awk -v archive="$1" '$2 == archive' SHA256SUMS.txt | sha256sum --check &&
        unzip "$1" -d browniec-cli &&
        cd browniec-cli &&
        ./browniec check examples/answer.brc --json &&
        ./browniec run examples/answer.brc --json &&
        ./browniec eval-i32 examples/shipping-fee.brc 29999 --json
else
    printf '%s\n' 'Keep one Linux CLI ZIP in this folder' >&2
fi
```

A successful check reports `status: "checked"`. The answer returns `77` and
the shipping fee returns `3000`. Use the C SDK archive for C embedding.
[Windows C SDK](docs/embedding/windows-c-sdk.md) · [Linux C SDK](docs/embedding/linux-c-sdk.md)

### Build from source

The build guide covers toolchain setup, locked builds, and development
commands. [Development guide](DEVELOPMENT.md)

Play the included [take-stones game](examples/take-stones.brc) with the native
CLI and its [interactive console](docs/cli/interactive-console.md).

### Run checkout and ledger rules in one C host

The [Linux SDK commerce example](docs/embedding/linux-c-sdk.md#commerce-host)
runs shipping and coupon CSVs, validates binary records and demonstrates
overflow, Fuel exhaustion and a denied file capability. It uses one in-process
Engine. The granted control uses an in-memory reply.

### Evaluate Legacy Rules and Examples

These additional examples use a source checkout and its built `browniec` CLI.

- **Single scalar rule & CSV test batch**:
  ```powershell
  ./build/browniec.exe eval-i32 examples/shipping-fee.brc 29999 --json
  ./build/browniec.exe eval-i32 examples/shipping-fee.brc 30000 --json
  ./build/browniec.exe test-i32 examples/shipping-fee.brc examples/shipping-fee.csv
  ```
  `eval-i32` returns `3000` and `0` respectively; `test-i32` compiles once and reports `test-i32: 2 cases passed`.
- **Coupon and shipping thresholds on Linux**:
  ```sh
  ./build/browniec test-i32 examples/coupon-checkout.brc examples/coupon-checkout.csv --json
  ```
  The [coupon rule](examples/coupon-checkout.brc) returns `-1` for negative inputs.
  Orders of 30,000 or more receive 10% off, rounded down and capped at 10,000.
  Shipping costs 3,000 when the discounted subtotal is below 30,000.
  This makes 33,332 cost 32,999 and 33,333 cost 30,000. The
  [15 shared cases](examples/coupon-checkout.csv) cover both sides of this drop,
  the discount cap and signed i32 limits. See the [JSON report](docs/cli/output-and-exit-codes.md#scalar-batch-json).
- **Binary order ledger (`examples/packet-ledger.brc`)**:
  ```powershell
  python -c "from pathlib import Path; Path('build/packet-ledger.bin').write_bytes(bytes.fromhex('464201010102030090'))"
  ./build/browniec.exe run examples/packet-ledger.brc --input build/packet-ledger.bin --fuel 16000000 --json-v2
  ```
  Validates a framed binary ledger with a mod-251 checksum and returns `return_i32: 6` (or `-1` to `-5` on malformed packets). See [regression commands](VALIDATION.md#binary-order-ledger-regression).

### Measure a prepared checkout rule

The [Ubuntu comparison](docs/engineering/03-performance-budget.md#checkout-comparison-on-ubuntu)
uses the same C harness and checkout CSV for Brownie C and Lua 5.4.
It separates rule preparation, 10,000 checked calls, process memory and added
deployment bytes. CLI worker timings have their own workload and report.

The Linux SDK can [evaluate a prepared rule in batches](docs/embedding/scalar-entry.md#ordered-scalar-batches)
of up to 64 i32 or i64 inputs. See the [v0.73 Ubuntu measurements](docs/engineering/03-performance-budget.md#ordered-scalar-batches-on-ubuntu)
for the cost of preparation and 10,000 coupon evaluations.

### Legacy `browniec` CLI Commands

| Command | Purpose |
| --- | --- |
| `browniec check SOURCE` / `--project FILE` | Compile and verify syntax, types, and borrows without running guest code |
| `browniec run SOURCE` / `--project FILE` | Verify and run a program (`--input FILE\|--stdin`, `--fuel N`, `--isolated`) |
| `browniec eval-i32 SOURCE N` | Evaluate a pure `i32` `evaluate` rule (`--isolated` supported on Windows) |
| `browniec test-i32` / `test-project` | Run expected-result CSV/case batches with a single compilation |
| `browniec inspect` | Inspect `--ir`, `--limits`, `--capabilities`, or `--project-profiles` |
| `browniec catalog-hash` / `catalog-diff` | Compute catalog SHA-256 digests, [review contract changes](docs/cli/configuration.md#review-host-contract-changes) and audit host writes |

Pass `--json` (`browniec.result/v1`) or `--json-v2` (`browniec.result/v2`) for machine-readable output. Single-file CLI inputs allow up to `4,096` UTF-8 bytes; ordinary projects accept `16` sources by default (`32` with `--project-32`) within the same `4,096`-byte source budget. See [CLI Contract](docs/cli/command-contract.md) and [Configuration](docs/cli/configuration.md).

### Legacy Language Profile and Delivery Boundary

The `brownie.safe/0.3` profile targets application validation, byte codecs, and rule evaluation:

- **Included**: `bool`, `u8`, `i32`, `i64`, `u32`, `usize`; scalar arrays (`1..4096` elements); bounded acyclic plain `struct`s; `ref` / `ref mut` borrows and text/byte views; `Option` / `Result` with `?`; checked arithmetic.
- **Excluded**: user-defined `resource`s, generics, arbitrary enums, raw pointers, FFI, JIT, dynamic strings, maps, closures, threads, and guest GC.

| Surface | Intended Role | Current Status |
| --- | --- | --- |
| `core` | Source compiler & bounded VM CLI | Active experimental subsets (`i32`/`i64`/`u8`/`u32`/`usize`/`bool`, arrays, plain structs, slices, `?`, `--project`, `eval-i32`) |
| `restricted` | Isolated worker + broker | Windows AppContainer/Job workers for scalar rules, single-file sources, and configured projects; Linux worker routes for byte inputs and configured projects |
| `embed` | Native host embedding via C ABI | Revision 2 C SDK packages on Windows and Linux ([Windows](docs/embedding/windows-c-sdk.md), [Linux](docs/embedding/linux-c-sdk.md)); Linux AMD64 ABI 3/4/5/6 SDKs for newer rule lines |

Ordinary CLI runs are for **trusted local source** only; untrusted source requires an OS-isolated worker (`--isolated`). Passing a VM check does not validate the business truth of a rule or the safety of external host adapters.

## Documentation

| Topic | Document |
| --- | --- |
| Current development SDKs | [4.1.0 ABI 6 Guide](docs/embedding/abi6.md) · [v4 Examples](examples/v4) · [3.70.0 ABI 5 Guide](docs/embedding/abi5.md) · [Language Guide](tools/abi5/spec/language.md) · [Grammar](tools/abi5/grammar.ebnf) · [v3 Examples](examples/v3) |
| Previous SDKs | [ABI 4 Guide](docs/embedding/abi4.md) · [ABI 3 Guide](docs/embedding/abi3.md) |
| Tutorial site & release notes | [docs-site](docs-site/src/content/docs/en/index.md) · [v3.50.0 Notes](docs/ops/releases/v3.50.0.md) · [v0.39.0 (legacy)](docs/ops/releases/v0.39.0.md) |
| Architecture & trust boundaries | [ARCHITECTURE.md](ARCHITECTURE.md) · [Product Specification](docs/product/02-spec.md) · [Design Baseline](docs/design-baseline.md) |
| Legacy CLI & embedding contracts | [Command Contract](docs/cli/command-contract.md) · [Output & Exit Codes](docs/cli/output-and-exit-codes.md) · [Linux CLI Notes](docs/engineering/linux-native-cli.md) |
| Engineering index & status | [docs/README.md](docs/README.md) · [Roadmap](docs/product/01-roadmap.md) · [Remaining Work](docs/product/04-remaining-work.md) |
| Development & validation | [DEVELOPMENT.md](DEVELOPMENT.md) · [VALIDATION.md](VALIDATION.md) · [M0 Probes](probes/m0/README.md) · [CONTRIBUTING.md](CONTRIBUTING.md) |

## License

[Apache-2.0 WITH LLVM-exception](LICENSE) (`Copyright 2026 0disoft`) — see [LICENSE-LLVM-EXCEPTION](LICENSE-LLVM-EXCEPTION), [NOTICE](NOTICE), and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). The `editors/vscode` package retains `Apache-2.0`.
