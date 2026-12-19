# Brownie C

**English** | [한국어](README.ko.md) | [Español](README.es.md) | [中文](README.zh.md) | [Français](README.fr.md) | [हिन्दी](README.hi.md)

Brownie C (`.brc`) is an embedded rule and byte-transformation language with a bounded bytecode VM implemented in Fairy C. Programs are statically checked before execution and run under an explicit `--fuel` operation budget without garbage collection, floating-point math, or ambient file and network access.

[Documentation](docs-site/src/content/docs/en/index.md) ·
[CLI Contract](docs/cli/command-contract.md) ·
[v0.39.0 Release Notes](docs/ops/releases/v0.39.0.md) ·
[Releases](https://github.com/0disoft/browniec/releases)

[Brownie C 3.14.0 rule SDK (ABI 5)](docs/embedding/abi5.md) supports named scalar inputs in C and Rust. [Switch rule generations and compare prepared deployments](docs/embedding/abi5.md#rule-routes-and-deployment-comparison-in-314). [Run native pipelines and resume framed streams](docs/embedding/abi5.md#native-pipelines-and-resumable-streams-in-313). [Aggregate record fields and inspect layouts](docs/embedding/abi5.md#record-field-operations-in-312). [Reuse VM scratch and batch buffers](docs/embedding/abi5.md#reusable-execution-workspace-in-311). [Analyze helper calls and approve scalar ranges](docs/embedding/abi5.md#call-contexts-and-scalar-ranges-in-310). Use `./brownie limits --json` to inspect SDK limits and input types. Use [shared deadlines](docs/embedding/abi5.md#shared-deadlines-and-batched-streams-in-38) for streams and [ordered batches](docs/embedding/abi5.md#ordered-batches-in-37) to evaluate up to 4096 rows per call. [Compact images](docs/embedding/abi5.md#compact-images-in-36) store only the instructions and constants each rule uses. Start with [init and prepare](docs/embedding/abi5.md#project-setup-and-review-in-34). The SDK includes [a compact language guide](tools/abi5/spec/language.md), JSON diagnostics, fmt, fix and an offline generation benchmark. It supports packed records, SIMD byte operations and structural Fuel bounds. Try `./brownie analyze examples/v3/ledger.brc --explain` after building. See the [ledger rule](examples/v3/ledger.brc). Build with `python3 -B tools/build-abi5.py` and run `./brownie check examples/v3/checkout.brc`. See the [grammar](tools/abi5/grammar.ebnf) and [v3 examples](examples/v3). Older examples and the original Fairy manifest use the legacy language.

[Linux AMD64 SDK 2.5.0 (ABI 4)](docs/embedding/abi4.md) connects up to eight [rules in a pipeline](docs/embedding/abi4.md#rule-pipelines-in-25), supports [framed streams](docs/embedding/abi4.md#framed-streams-in-24), proves Fuel bounds for [supported byte rules](docs/embedding/abi4.md#byte-rule-proofs-in-22), and accepts named records with up to eight integer fields. See [single-worker measurements](docs/embedding/abi4.md#single-worker-execution-in-23) and the [checkout example](examples/record-checkout.brc). Keep the ABI 3 SDK for rollback. Reapprove migrated projects before running them.

[Linux AMD64 development SDK 1.59.0 (ABI 3)](docs/embedding/abi3.md#relocatable-sdk) provides `browniec-sdk`, CMake, pkg-config and Rust for single and batched integer and read-only byte rules. The root CLI and SDK 2 stay on 0.73. [Packet benchmark](docs/embedding/abi3.md#prepared-byte-calls-and-benchmarking-in-115) · [Automatic scheduling and tuning](docs/embedding/abi3.md#adaptive-byte-batches-in-119)

## At a Glance

- **Static checks before execution**: Type mismatches, missing `switch` cases, and conflicting `ref` / `ref mut` slice borrows are rejected before the VM runs.
- **Deterministic `--fuel` metering**: Every VM operation consumes Fuel (default `256`, max `16,000,000`), stopping infinite loops cleanly; integer overflow, division by zero, and out-of-bounds accesses also trap cleanly.
- **Contained VM boundary**: Bytecode is generated only in memory from source—there is no JIT, external bytecode loading, GC, floating-point type, raw pointer (`ptr`), or ambient OS I/O.
- **Isolated execution and host policies**: Supports `--isolated` execution (Windows AppContainer/Job workers or Linux child workers) and explicit policy/catalog grants for structured host access.
- **Embeddable C SDK (revision 2)**: Separate [Windows](docs/embedding/windows-c-sdk.md) and [Linux](docs/embedding/linux-c-sdk.md) C SDK packages for trusted native host applications.

Example rule (`examples/shipping-fee.brc`):

```c
module main;

fn i32 evaluate(i32 order_total) {
    if (order_total < 30000) {
        return 3000;
    }
    return 0;
}
```

## Quickstart

Download the CLI ZIP for Windows AMD64 or Linux AMD64 and the matching
`SHA256SUMS.txt` into the same directory. The ZIP includes the answer and shipping-fee
examples used here. The CLI runs with the platform's system libraries. [Download the latest release](https://github.com/0disoft/browniec/releases/latest)

### Windows AMD64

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

### Linux AMD64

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

### Evaluate Rules and Examples

These additional examples use a source checkout and its built CLI.

- **Single scalar rule & CSV test batch**:
  ```powershell
  ./build/browniec.exe eval-i32 examples/shipping-fee.brc 29999 --json
  ./build/browniec.exe eval-i32 examples/shipping-fee.brc 30000 --json
  ./build/browniec.exe test-i32 examples/shipping-fee.brc examples/shipping-fee.csv
  ```
  `eval-i32` returns `3000` and `0` respectively; `test-i32` compiles once and reports `test-i32: 2 cases passed`.
- **Coupon and shipping thresholds on Linux**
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

## CLI Commands

| Command | Purpose |
| --- | --- |
| `browniec check SOURCE` / `--project FILE` | Compile and verify syntax, types, and borrows without running guest code |
| `browniec run SOURCE` / `--project FILE` | Verify and run a program (`--input FILE\|--stdin`, `--fuel N`, `--isolated`) |
| `browniec eval-i32 SOURCE N` | Evaluate a pure `i32` `evaluate` rule (`--isolated` supported on Windows) |
| `browniec test-i32` / `test-project` | Run expected-result CSV/case batches with a single compilation |
| `browniec inspect` | Inspect `--ir`, `--limits`, `--capabilities`, or `--project-profiles` |
| `browniec catalog-hash` / `catalog-diff` | Compute catalog SHA-256 digests, [review contract changes](docs/cli/configuration.md#review-host-contract-changes) and audit host writes |

Pass `--json` (`browniec.result/v1`) or `--json-v2` (`browniec.result/v2`) for machine-readable output. Single-file CLI inputs allow up to `4,096` UTF-8 bytes; ordinary projects accept `16` sources by default (`32` with `--project-32`) within the same `4,096`-byte source budget. See [CLI Contract](docs/cli/command-contract.md) and [Configuration](docs/cli/configuration.md).

## Language Profile and Delivery Boundary

The `brownie.safe/0.3` profile targets application validation, byte codecs, and rule evaluation:

- **Included**: `bool`, `u8`, `i32`, `i64`, `u32`, `usize`; scalar arrays (`1..4096` elements); bounded acyclic plain `struct`s; `ref` / `ref mut` borrows and text/byte views; `Option` / `Result` with `?`; checked arithmetic.
- **Excluded**: user-defined `resource`s, generics, arbitrary enums, raw pointers, FFI, JIT, dynamic strings, maps, closures, threads, and guest GC.

| Surface | Intended Role | Current Status |
| --- | --- | --- |
| `core` | Source compiler & bounded VM CLI | Active experimental subsets (`i32`/`i64`/`u8`/`u32`/`usize`/`bool`, arrays, plain structs, slices, `?`, `--project`, `eval-i32`) |
| `restricted` | Isolated worker + broker | Windows AppContainer/Job workers for scalar rules, single-file sources, and configured projects; Linux worker routes for byte inputs and configured projects |
| `embed` | Native host embedding via C ABI | Separate revision 2 C SDK packages for trusted native hosts on Windows and Linux ([Windows guide](docs/embedding/windows-c-sdk.md), [Linux guide](docs/embedding/linux-c-sdk.md)) |

Ordinary CLI runs are for **trusted local source** only; untrusted source requires an OS-isolated worker (`--isolated`). Passing a VM check does not validate the business truth of a rule or the safety of external host adapters.

## Documentation

| Topic | Document |
| --- | --- |
| User guide & language tour | [docs-site](docs-site/src/content/docs/en/index.md) · [v0.39.0 Release Notes](docs/ops/releases/v0.39.0.md) |
| Architecture & trust boundaries | [ARCHITECTURE.md](ARCHITECTURE.md) · [Product Specification](docs/product/02-spec.md) · [Design Baseline](docs/design-baseline.md) |
| CLI & embedding contracts | [Command Contract](docs/cli/command-contract.md) · [Output & Exit Codes](docs/cli/output-and-exit-codes.md) · [Linux CLI Notes](docs/engineering/linux-native-cli.md) |
| Engineering index & status | [docs/README.md](docs/README.md) · [Roadmap](docs/product/01-roadmap.md) · [Remaining Work](docs/product/04-remaining-work.md) |
| Development & validation | [DEVELOPMENT.md](DEVELOPMENT.md) · [VALIDATION.md](VALIDATION.md) · [M0 Probes](probes/m0/README.md) · [CONTRIBUTING.md](CONTRIBUTING.md) |

## License

[Apache-2.0](LICENSE) — see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for third-party notices.
