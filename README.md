# Brownie C

**English** | [한국어](README.ko.md) | [Español](README.es.md) | [中文](README.zh.md) | [Français](README.fr.md) | [हिन्दी](README.hi.md)

Brownie C (`.brc`) lets applications embed rules for tasks such as calculating a discount or checking a binary record. A bounded bytecode VM written in Fairy C checks each program before execution and runs it under an explicit Fuel budget without garbage collection, floating-point math, or ambient I/O.

[4.9.0 SDK (ABI 6)](docs/embedding/abi6.md) ·
[3.70.0 Rule SDK (ABI 5)](docs/embedding/abi5.md) ·
[Language Guide](tools/abi5/spec/language.md) ·
[Grammar](tools/abi5/grammar.ebnf) ·
[Docs Site](docs-site/src/content/docs/en/index.md) ·
[Releases](https://github.com/0disoft/browniec/releases)

> [!WARNING]
> Do not use Brownie C for critical projects before `v7.7.0`.
> Once `v7.0.0` is released, all prior releases and downstream dependencies will be removed.

## Design Goals

Hosts should be able to embed rules safely and predict their cost. The host approves inputs and sets a Fuel budget. Rules run without garbage collection, floating-point operations, or direct access to external I/O.

We aim to keep the runtime small and ship only the artifacts each target needs. Verification covers the listed targets and workloads. Measure size and latency in your own application.

## Brownie C 4.9.0 (`ABI 6`, `Fuel 5`)

The isolated Linux AMD64 development SDK (`build/sdk6`, `libbrownie.so.6`, `libbc6frame.so`) exports `bc_get_api_v6` with C and Rust interfaces and the `./brownie4` CLI (`migrate`, `run`, `--version`). It links a private copy of Fairy C `v4.38.0` (`fairyc-language/24`), requires proofs on every path, runs single-rule units in caller-owned aligned session storage, and supports explicit `span` and optional `field` framing bounds (wire `4`).

The C policy API and CLI support up to 16 mandatory scalar rules. All must finish before publishing a decision or a set of values. A deny overrides an allow. (`bc_get_policy_v1`, `policy-check`, `policy-run`)

One approval binds validated packet fields and host facts to a policy graph. (`bc_get_frame_policy_v1`, `brownie.frame-policy/1`)

Tag tables support up to 256 u8 votes. Indexed approval verifies every off-key input before skipping a rule. (`bc_get_tag_table_v1`, `brownie.tag-table/1`)

The Linux C API and CLI can process split records with vector lanes for the reviewed `segments.brc` u16 sum. (`bc_get_segments_v1`, `--segment-size`)

The packet-access profile shares one decision contract across Linux C and Rust, the scalar reference and a Chrome Worker. Each target requires its own approval. (`bc_get_cross_v1`, `brownie.cross/1`)

`policy-review` replays two approvals on the same approved test data and reports the first difference without raw input values.

Wire 5 adds the [bounded packet profile](docs/embedding/abi6.md#bounded-packets-in-42) for tagged lists and status records.

Example framed rule (`examples/v4/frame.brc`):

```text
rule frame(body: bytes): i32 {
    return sum(i32, body)
}
```

Build, verify, and run from a configured Fairy C `v4.38.0` ABI 5 development environment:

```sh
source build/abi5-dev/env.sh
python3 -B tools/abi6/build.py
/usr/bin/python3 -B tools/abi6/verify.py
./brownie4 --version
```

See the [ABI 6 guide](docs/embedding/abi6.md) and [v4 examples](examples/v4) for `migrate`, `run`, framing arguments, and host session contracts.

## Rule Authoring & Multi-Rule SDK (`3.70.0`, `ABI 5`, `brownie.fuel/4`)

The Linux AMD64 rule SDK exposes `./brownie`, `libbrownie.so.5`, C and Rust (`brownie_embed`) bindings, seven JSON schemas, and the `brownie.fuel/4` cost model using [Fairy C `v4.38.0` and `fairyc-language/24`](tools/abi5/fc24/README.md).

- **Static Fuel & scalar ranges**: Explain path-sensitive Fuel bounds, specialize helper call contexts, enforce approved `i32`/`i64`/`u64` ranges, compare limit/budget pairs (`analyze --compare-limits`), and emit compact rule images.
- **Packed layouts & SIMD byte ops**: Define packed records with explicit `le`/`be` endianness and aggregate fields (`sum`, `min`, `max`, `count`, `find`) over bounded spans.
- **Pipelines, streams & batches**: Compose `2`–`8` approved rules into typed pipelines, stream framed rows with shared deadlines, reuse caller-owned VM workspaces, and evaluate up to `4,096` rows per batch.
- **Routes, comparison & telemetry**: Manage active/staged/previous snapshots with reapproved rollbacks (`BC5_EXT_ROUTE`), run corpus/sampled comparisons (`compare --corpus`, `BC5_EXT_SHADOW`), opt into execution counters (`BC5_EXT_TELEMETRY`), verify local bundles ([bundle workflow](docs/engineering/abi5-bundles.md)), and record/replay ticks (`tick-record`, `tick-replay`).
- **Experimental browser SDK**: Separate Ubuntu Wasm build for typed scalar, byte, and record rules, Worker recovery, ordered batches, and whole-tick deadlines ([web guide](docs/engineering/abi5-web.md)).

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

### Quickstart (`./brownie`, Linux AMD64)

```sh
python3 -B tools/build-abi5.py
./brownie check examples/v3/checkout.brc
./brownie analyze examples/v3/ledger.brc --explain
./brownie limits --json
```

Run `/usr/bin/python3 -B tools/verify-abi5.py build/sdk5` to verify the built SDK. See [examples/v3](examples/v3), the [language guide](tools/abi5/spec/language.md), and the [grammar](tools/abi5/grammar.ebnf).

### `brownie` CLI Commands

| Command | Purpose |
| --- | --- |
| `brownie init PROJECT [--template ...]` | Scaffold a rule project (`shipping`, `checkout`, or `ledger`) |
| `brownie prepare PROJECT [options]` | Compile and prepare a deployment directory with bounds, limits, and draft/issued policies |
| `brownie check PROJECT [--json]` | Compile and statically verify a v3 rule without executing it |
| `brownie run PROJECT --deployment ... --policy ... --run ... --input ...` | Execute an approved rule on a JSON scalar object or raw byte input |
| `brownie pipeline PROJECT --input ... [--stream [--batch-size N]]` | Run a multi-stage typed rule pipeline or framed pipeline stream |
| `brownie stream PROJECT --deployment ... --policy ... --run ... --input ...` | Stream framed rows with optional `--batch-size` |
| `brownie analyze PROJECT [--explain] [--compare-limits BEFORE AFTER]` | Compute Fuel upper bounds, explain cost paths, or compare limit pairs |
| `brownie inspect PROJECT [--layouts]` | Inspect compiled rule metadata and packed record layouts |
| `brownie fmt` / `brownie fix` / `brownie explain` | Format source, apply safe fixes, or explain diagnostic codes |
| `brownie diff OLD NEW` / `brownie compare OLD NEW --input ...` | Diff prepared metadata or compare execution results and Fuel deltas |
| `brownie compare OLD NEW --corpus FILE --format jsonl --strict-contract` | Compare deployments over a corpus and report strict route compatibility |
| `brownie preflight PREPARED --target typed-worker --json` | Check Worker compatibility without granting approval |
| `brownie tick-record TICK ACTIVE --inputs FILE` | Save a replay case using explicit inputs |
| `brownie tick-replay CASE ACTIVE CANDIDATE --inputs FILE --trace` | Locate the first difference, including intermediate results |
| `brownie tick-replay --suite SUITE ACTIVE CANDIDATE` | Evaluate required cases and allowed changes without switching sessions |
| `brownie migrate PROJECT` | Migrate project manifests |
| `brownie limits [--json]` | Show ABI 5 limits (`65,536` source bytes, `128` functions, `4,096` batch rows, `1,048,576` input bytes) and input types |

## Documentation

| Topic | Document |
| --- | --- |
| ABI 6 SDK & examples | [ABI 6 Guide](docs/embedding/abi6.md) · [v4 Examples](examples/v4) |
| ABI 5 SDK & language | [ABI 5 Guide](docs/embedding/abi5.md) · [Language Guide](tools/abi5/spec/language.md) · [Grammar](tools/abi5/grammar.ebnf) · [v3 Examples](examples/v3) |
| Bundles, browser & toolchain | [Local Bundles](docs/engineering/abi5-bundles.md) · [Browser SDK](docs/engineering/abi5-web.md) · [Fairy C `v4.38.0` Profile](tools/abi5/fc24/README.md) |
| Tutorial site | [docs-site](docs-site/src/content/docs/en/index.md) |
| Development & contributing | [DEVELOPMENT.md](DEVELOPMENT.md) · [CONTRIBUTING.md](CONTRIBUTING.md) |

## License

[Apache-2.0 WITH LLVM-exception](LICENSE) (`Copyright 2026 0disoft`) — see [LICENSE-LLVM-EXCEPTION](LICENSE-LLVM-EXCEPTION), [NOTICE](NOTICE), and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). The `editors/vscode` package retains `Apache-2.0`.
