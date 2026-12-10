# Brownie C

**English** | [한국어](README.ko.md) | [Español](README.es.md) | [中文](README.zh.md) | [Français](README.fr.md) | [हिन्दी](README.hi.md)

Brownie C (`.brc`) is an embedded rule and byte-transformation language with a bounded bytecode VM implemented in Fairy C. Programs are statically checked before execution and run under an explicit `--fuel` operation budget without garbage collection, floating-point math, or ambient file and network access.

[Documentation](docs-site/src/content/docs/en/index.md) ·
[CLI Contract](docs/cli/command-contract.md) ·
[v0.39.0 Release Notes](docs/ops/releases/v0.39.0.md) ·
[Releases](https://github.com/0disoft/browniec/releases)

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

### Build and Run

Prerequisites: **Python 3.10+**, **Git**, **Go 1.27.4** (for compiler bootstrap), and a C toolchain (**MSVC + Windows SDK** on Windows x64, or **GCC** on Linux AMD64 / Ubuntu WSL). See [toolchain.json](toolchain.json) and [Toolchain Setup](docs/engineering/toolchain-setup.md) for the pinned Fairy C compiler (`v0.31.0`, SDK `stage0.89`).

**Windows (PowerShell):**

```powershell
python -B tools/setup-toolchain.py --from-source
./build/toolchain/fairyc.exe build --release --locked
./build/browniec.exe check examples/answer.brc --json
./build/browniec.exe run examples/answer.brc --json
```

**Linux AMD64 (shell):**

```sh
python3 -B tools/setup-toolchain.py --from-source
./build/toolchain/fairyc build --release --locked
./build/browniec run examples/answer.brc --json
```

Omit `--release` for a development build. Running `examples/answer.brc` exits with status `0` and prints a JSON result with `return_i32: 77`.

Play the included [take-stones game](examples/take-stones.brc) with the native
CLI and its [interactive console](docs/cli/interactive-console.md).

### Evaluate Rules and Examples

- **Single scalar rule & CSV test batch**:
  ```powershell
  ./build/browniec.exe eval-i32 examples/shipping-fee.brc 29999 --json
  ./build/browniec.exe eval-i32 examples/shipping-fee.brc 30000 --json
  ./build/browniec.exe test-i32 examples/shipping-fee.brc examples/shipping-fee.csv
  ```
  `eval-i32` returns `3000` and `0` respectively; `test-i32` compiles once and reports `test-i32: 2 cases passed`.
- **Binary order ledger (`examples/packet-ledger.brc`)**:
  ```powershell
  python -c "from pathlib import Path; Path('build/packet-ledger.bin').write_bytes(bytes.fromhex('464201010102030090'))"
  ./build/browniec.exe run examples/packet-ledger.brc --input build/packet-ledger.bin --fuel 16000000 --json-v2
  ```
  Validates a framed binary ledger with a mod-251 checksum and returns `return_i32: 6` (or `-1` to `-5` on malformed packets). See [regression commands](VALIDATION.md#binary-order-ledger-regression).

## CLI Commands

| Command | Purpose |
| --- | --- |
| `browniec check SOURCE` / `--project FILE` | Compile and verify syntax, types, and borrows without running guest code |
| `browniec run SOURCE` / `--project FILE` | Verify and run a program (`--input FILE\|--stdin`, `--fuel N`, `--isolated`) |
| `browniec eval-i32 SOURCE N` | Evaluate a pure `i32` `evaluate` rule (`--isolated` supported on Windows) |
| `browniec test-i32` / `test-project` | Run expected-result CSV/case batches with a single compilation |
| `browniec inspect` | Inspect `--ir`, `--limits`, `--capabilities`, or `--project-profiles` |
| `browniec catalog-hash` / `catalog-diff` | Compute catalog SHA-256 digests and audit host write permissions |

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
