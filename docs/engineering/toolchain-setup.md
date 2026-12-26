# Toolchain Setup

## Linux AMD64

For current Linux ABI 5 development use the [v4.43.0 profile](../../tools/abi5/fc24/README.md).
The following setup applies to the historical root and legacy builds.

Legacy Linux and Windows AMD64 builds use [Fairy C v3.30.0](https://github.com/0disoft/fairyc/releases/tag/v3.30.0),
revision `2359bd86574a09bbcdf7eb06ede4ccc4f3b08fbf`. The platform entries
in `toolchain.json` pin each archive and compiler executable separately.
Brownie manifests select language 21, standard library 2.0.0 and runtime
ABI 0. Fairy C's new console default (language 23 and SDK 2.2.0) uses
different source syntax and does not apply to these workspaces.
The archive is unsigned. Setup checks archive and executable SHA-256 values
against the repository pins. See the [build commands](../../DEVELOPMENT.md#current-reality).

[Language 21](https://github.com/0disoft/fairyc/blob/2359bd86574a09bbcdf7eb06ede4ccc4f3b08fbf/docs/adr/0577-language-21-ownership-and-explicit-locks.md)
requires explicit pointer contracts. File and directory handles pass directly
into resources whose cleanup consumes non-null handles. The std::bytes
initialize, append and reserve declarations mirror the SDK's `@ffi_unchecked`
contracts for identical link names. The native layout checks still apply.

Fresh SDK workspaces generate their own source lock with `fairyc lock` before
locked C emission. The Linux SDK checks the Engine SDK identity and all five
runtime source digests against the pinned compiler revision. The registry
transport remains byte-identical. Source locks use `fairyc.lock/v2`. Stable
locked CLI builds additionally verify GCC, native inputs and link dependencies
against a profile-specific native digest. The compiler's native lock command
builds both build and run variants. On a cold cache, if partition compilation
reaches the command's time limit, rerun the same lock command to reuse
completed partitions. Keep the resulting native checks enabled for builds.

### v3.30.0 AMD64 release

Both published archives matched their SHA-256 files and all nine inner
digests, including NOTICE and LICENSE-LLVM-EXCEPTION. The tag matches the
web candidate revision. All seven runtime inputs in the transport
contract matched the tagged source. The private web adapter and browser
example sources were unchanged from 3.29.0. The locked Linux CLI build
returned 77 for the answer example. On Ubuntu AMD64,
`fairyc prepare --all --dry-run --json` matched the source, release
and release-run entries. Only the two untracked development profiles
were missing. The tracked lock was unchanged.

### v3.29.0 Linux release

The release reports `v3.29.0` via `--release-version` and
`v1.29.3-0.20261221123834-4c6664aa4aee` as its Go module version.
The Linux archive SHA-256 is
`700da8547dd4b7bf39ea70d8173ae583ee9ba532e1028270ef4c2b031e41ec52`.
The compiler SHA-256 is
`63cc9ffe7d32e4868dd71570ca5dc9e6a97deb240477c79502f4929726a07f07`.

The public tag resolves to the revision above. Both NOTICE and
LICENSE-LLVM-EXCEPTION are present in the checked Linux archive.
Fresh installations download the release by default. Use `--from-release`
to reinstall. For `--from-source`, setup verifies the release tag against
the pinned revision and exposes only the `v1.29.2` module base tag to
Go 1.27.1 in the isolated checkout. Windows keeps its previous compiler.

Ubuntu AMD64 comparison with v3.19.0 used the same Brownie 3.50.0
ABI 5 engine. The compiler grew from 25,374,880 to 25,493,664 bytes.
The native (554,656 bytes) and reference (802,200 bytes) shared libraries
each matched their previous builds byte for byte. All 17 provisioning,
three installation failure and eight release notice checks passed.

The paired [tick benchmark](../../tests/embed/abi5_tick_bench.c) ran five
times on CPU 2 with `-O2 -DPAIR_SDK` and the old library as `BC5_BASELINE`.
Full arena comparisons and Fuel checks passed for same-plan, alternating
and stop cases at 1, 100, 1,000 and 4,096 rows. Across those 12 cases the
median paired p95 change ranged from −0.44% to +1.21% (+0.00%, −0.44%,
+0.00% at one row and −0.15%, +1.03%, +0.05% at 1,000 rows respectively).
Concurrent compilation and identical library bytes make these fluctuations
unsuitable as evidence for a speedup or slowdown.

The scalar (811,755 bytes) and movement (811,970 bytes) Wasm modules also
matched byte for byte. The web package now ships the checked
`engine-profile.json` alongside the archive build record. Verification
passed 57 ABI 5 checks and 113 supported comparisons across five runners
with zero differences. External C, Rust and Chrome consumers passed, including
Worker cancellation, recovery and atomic stop. The 3.40.0 upgrade and
rollback drill replayed value 7 with Fuel 5 without changing live links.

The root CLI passed `fairyc check --locked` and
`fairyc build --release --locked --compile-timeout-seconds 300`.
The built executable returned 77 for `examples/answer.brc`. Both
`prepare --all` and `prepare --release` dry runs timed out compiling
partitions. The separate release-run digest was not independently
confirmed. The tracked lock remains unchanged.

### v3.19.0 Ubuntu adoption (2026-12-21)

Ubuntu AMD64 verification on 2026-12-21 covered 17 provisioning cases
and three installation failure cases. Go 1.27.1 reproduced the candidate
compiler byte for byte. The Brownie 3.27.0 native and scalar-reference
ABI 5 libraries each matched their v2.102.0 builds. Both the ABI 5 suite
and the native/reference comparison passed.

After a partition timeout, `fairyc prepare --all --dry-run --json`
matched the root source and both release profiles. The two development
profiles remain outside the tracked lock.

### v2.102.0 Ubuntu adoption (2026-12-21)

The official Linux AMD64 archive matched SHA-256
`a11b2672f8db5aee30eb0078fa3391ff8e7e3e7214a98d2462cf211b2248306b`.
The executable matched the bundled manifest and repository SHA-256
`9e7c7050c7fe695e9b33b5b83d79ef25fddf3c705ff0a5f77d3d4e845cbf7492`.
All 17 provisioning cases passed. An isolated source build from the
release revision using Go 1.27.1 reproduced the binary byte for byte.
A fresh `setup-toolchain.py --from-release` installation also matched.
The project-owned Linux runtime and SDK use Apache-2.0 WITH LLVM-exception.

The Brownie 3.20.0 ABI 5 SDK passed tools/verify-abi5.py on Ubuntu
AMD64, including the Rust binding, route sampling and 200 reference
tasks. The shared library matched the v2.95.0 build byte for byte
(SHA-256
`a997229f8f220c96be019c9fffdc46aece9ecd581a58953b4888d8d17e62c55a`).
All seven example identities and 1,621 execution events matched.
The existing C route host passed with the new library. The unpacked
archive matched the verified SDK.

The root CLI passed `fairyc check --locked` for 430 files.
`fairyc prepare --all --dry-run --json` reported matching source,
release and release-run profiles. Its proposed additions were only
the two development profiles, which remain outside the release lock.
Release preparation returned unchanged. The tracked fairy.lock is intact.

### v2.95.0 Ubuntu adoption (2026-12-20)

The official Linux AMD64 archive matched SHA-256
`65642fac26cd4ffaa5e06027e788ddad2ecbeef379650904cf8d42d8f8b6872d`.
The executable matched the bundled manifest and the repository pin
`acf4c168ef29a99185aeefd99e67ead21f2ea5eecc0fd05985af19daa3963880`.
An isolated Go 1.27.1 source build reproduced the binary byte for byte.
All 17 provisioning cases passed.

The Brownie 3.14.0 ABI 5 SDK passed tools/verify-abi5.py, including the
Rust binding and 200 reference tasks. The library matched the v2.88.1
build (SHA-256
`69b1499a03a3dd8a47ee2a96cb280d549e6bb3d885d98127a4257eaa37b4570c`).
Seven example identities and 1,621 execution events matched across builds.
The extracted SDK archive matched the verified SDK directory.

The root CLI passed `fairyc check --locked` with 430 source files.
The all-profile dry run timed out during GCC partition compilation.
After two release preparation timeouts, `fairyc prepare --release --json`
reused completed partitions and reported matching source, release and
release-run identities. No change to `fairy.lock` was needed.
The locked release build passed and its CLI returned 77 for
`examples/answer.brc`. Development profiles and Windows remain unverified.

### v2.88.1 Ubuntu adoption (2026-12-18)

The public Linux AMD64 archive matched the release SHA-256
`3c29a651e6bcd0abb92ee20d16fed5f00fc9b42ce17b55ac493f5db1277b01f8`.
The binary and isolated Go 1.27.1 rebuild matched
`573f626cdc1157de9bbe62d95a6764fdd9bcc60eaee48cc0ce36eb165eca7e18`.
All 17 provisioning checks passed. Source bootstrap needs the v2.88.1
and v1.29.2 tags. Verification used a separate bare repository with
the release tag resolved from the upstream remote.

The ABI 5 SDK 3.3.0 build used the release commit, including the pinned
runtime sources. Its shared library matched the previous build byte for
byte (SHA-256
`b7e51d0504565a83d01f5a4e2ab59db839358f83c25e5cc835a9bb52afc5e54e`).
The extracted archive passed tools/verify-abi5.py including the native
dispatch traces, Rust binding, CLI and 200 reference tasks.

The root CLI lock was already stale under v2.88.0 after five source files
changed in SDK 2.1.0. The all-profile dry run timed out in GCC. Reusing
completed partitions, the third `fairyc prepare --release --json` attempt
refreshed source identity and only the release and release-run profiles.
The locked check passed for 430 files. The locked release build and
locked release run both returned 77 for examples/answer.brc. Development
profiles and Windows builds were not validated.

### v2.88.0 Ubuntu adoption (2026-12-18)

The Linux AMD64 download matched the published checksum
`fe11872ad61ee9a7f0626aea3077f1645a8913b937eecae111a9b186a8347b7c`.
The installed compiler and the isolated Go 1.27.1 rebuild matched
`adb0e084c7ecca720168bb0f5f94cb73ca8101cbc3eca6ec264c8f183e864a7a`.
All 17 provisioning checks passed. The standard library digest and
five Linux runtime input digests stayed unchanged. Windows remains
pinned to v0.39.0.

The root locked check passed on 430 files. The combined native
preview hit the partition compile timeout. Run the two previews
separately with a stable build cache if this occurs. Use
`fairyc prepare --dry-run --json` for development and
`fairyc prepare --release --dry-run --json` for release. Only
`fairyc prepare --release --json` was applied. It refreshed the
tracked release and release-run hashes without changing source identity.
The development preview confirmed two untracked profiles. A second
release preview after the update hit the link timeout. Both tracked
profiles were verified directly with locked build and run commands.
The locked run returned 77 for the answer example.

The locked release CLI built with a 600-second compile timeout,
returned 77 for the answer example and passed the configured isolation
verifier. Its SHA-256 matched the previous CLI. The ABI 2 development
host suite passed. The optimized ABI 3 SDK 1.59.0 library also matched
the previous build byte for byte (SHA-256
`98721dd61978895b8e70a9fb4c5f5919e7c111cd3a56a877793eb59a46ae7164`).
The relocated SDK, ABI 3 verifier, Python type checks and seven Rust
checks passed. Against the original 1.59.0 archive, 504 scalar cases,
1,560 byte events, deployment identity and batch output matched.
The historical 1.59 performance measurements used Fairy C v1.29.2.

### v1.29.2 Ubuntu adoption (2026-12-14)

Ubuntu 26.04.1 AMD64, GCC 15.2 and Go 1.27.1. The Linux archive matched
the public download byte for byte. Its SHA-256 was
`25a7bf815bd07e7c37352d6a73fadc98963104124721f59d8f361e236815650b`.
The installed executable and isolated rebuild both matched
`70366932f2389123846fa300b1bbeec47bab1b2a6520fae44ebee78a4e53e687`.
All 17 provisioning cases passed. The SDK source digest and five runtime
input hashes were unchanged. The Windows pin remains at v0.39.0.

After one partition timeout, `fairyc prepare --all --dry-run --json`
reported matching sources, two missing development profiles and two
changed release profiles. `fairyc prepare --release --json` updated only
the tracked release and release-run entries. The locked release build
with a 300-second compile timeout produced CLI SHA-256
`3e857e237d2f01c6fb34cb0791e9126a1757302c80785c76e10325f55cc90a70`.
The answer example returned 77. The default CLI verifier expected
unconfigured isolation. Running `tools/verify-linux-cli.py` with
`--configured-isolation` for this build passed.

The root `fairyc check --locked` passed on 430 files. The separate M0
project still declares language 20. Its locked check failed on both
v1.19.2 and v1.29.2, which require language 21. No M0 migration or
Windows build was performed.

`python3 -B tools/build-linux-c-sdk.py --profile development` passed the
ABI 2 host suite. `python3 -B tools/build-abi3.py --optimized` rebuilt
Brownie C SDK 1.38.0. The library SHA-256 was
`06cea4365d6347a481f7c78eb5cc756cd9948d6318490173945bbe355b2a4dc0`.
The relocated SDK, ABI 3 verifier, type checks, six Rust tests and
compile-fail doctest passed. Against the v1.19.2 build of the same SDK,
504 scalar comparisons, 1,560 byte events and the example deployment
and batch output agreed. The original 1.38 performance measurements
remain scoped to the earlier compiler.

### v1.19.2 Ubuntu adoption (2026-12-13)

Ubuntu 26.04.1 AMD64, GCC 15.2, Go 1.27.1. The official release archive
matched SHA-256
`87949ccc457fef7d5fb81a9401294060d145084d9f45be333d1003c0a11579ae`.
All seven archive checksums passed. The installed compiler matched
`bae781f0f2671587552c2fcf6d19346735da9d76a571780439b5d20652a25dcc`.
The 17 cases in `tools/verify-toolchain.py` included an identical isolated
source rebuild. The six release notice checks passed. The CLI packaging
helper generated a native release lock and built a temporary project
with that lock.

The root locked check covered 430 files with the existing lock. The
locked release build (300-second compile timeout) produced CLI SHA-256
`48f1a6f7da8c8f532c872dacf92b1b13d7cfcb6057d5e952f88440db54912dcd`.
The answer example returned 77. The test-i32 contract and configured
Linux isolation checks passed, as did the development ABI 2 host suite.

`python3 -B tools/build-abi3.py --optimized` produced SDK 1.19.0 with the
new compiler revision in its receipt. The library was byte-identical to
the v1.14.1 build (SHA-256
`9ba7d03ba1482c403ef8e2e3eb0a26c4aede61a45056088a4cb90af0a13e15a8`).
Run `tools/verify-abi3.py` on the original SDK build directory because the
heap probe links sibling object files. That suite passed. The extracted
archive matched the SDK tree and passed doctor, six Rust tests and one
compile-fail doctest. These results cover Linux AMD64 only.

### v1.14.1 Ubuntu adoption (2026-12-12)

Ubuntu 26.04.1 AMD64, GCC 15.2, default stacks. Release archive SHA-256
`c9c6f967aa24d6e30c79659e02a64542fa528edc134f10374276e97a3f371976`
and executable SHA-256
`c8e39fa8747355a2edb67e049faddfaddb6557ce893a1dd5259cf8575ff3dc72`
matched the pin. With Go 1.27.1, `python3 -B tools/verify-toolchain.py`
passed 17 cases including a byte-identical compiler rebuild. The six
release notice tests passed. The Linux packaging helper produced and
verified a native release lock on a temporary project.

The root locked check covered 430 source files. After two partition
timeouts, `python3 -B tools/linux_native_lock.py` completed with the same
source and native lock bytes. The locked release CLI built with
`--compile-timeout-seconds 300` had SHA-256
`ee32a9ee9f82e8d8f12877600bb1c2be5a7ef6461e8ae886f5589c19d5ff25db`.
It returned 77 for the answer example and passed
`check-cli-contract.py --exe build/browniec --test-i32-only` and
`verify-linux-cli.py build/browniec --configured-isolation`.

The development ABI 2 host suite passed
via `python3 -B tools/build-linux-c-sdk.py --profile development`.
The optimized ABI 3 build from `python3 -B tools/build-abi3.py --optimized`
matched the v1.9.1-built 1.12.0-dev.1 library byte for byte (SHA-256
`fa9f4daf355648c88e735cd097b4d3a0257fd9e055fc667d2d087dd764575e07`).
`tools/verify-abi3.py`, the 504-case comparison with the two expected
Fuel 2 changes, four Rust tests and one compile-fail doctest passed.
These results cover Linux AMD64 only.

### v1.9.1 Ubuntu migration evidence (2026-12-12)

Ubuntu 26.04.1 AMD64, GCC 15.2, default stacks. The official release
archive matched SHA-256
`6143c25c407098fa78bececda308a9aa0e6064b858e6f9ac3820b6e7f04e3584`.
Every included checksum passed. The installed compiler matched
`d12d432cec6eaea0fdf58a2c53085ea66653fd86e9acca28e604348abee05487`.
With Go 1.27.1 on PATH, `python3 -B tools/verify-toolchain.py` passed
17 cases including a byte-identical source rebuild. The six release notice
tests passed. A small temporary project exercised the packaging helper's
native lock and locked release build. No Brownie archive was produced.

The migration plan identified 124 raw-pointer declarations in the CLI
sources. The final locked check passed with 430 source files and 7,120 MIR
functions. The SDK uses the same language and standard library in its own
workspace. The final development SDK passed the Linux host suite and all
1,512 prepared vector rows matched the v0.73.0 baseline. The final library
SHA-256 was `f3061e6b9f4779d433913407dc32c99b978fdf6e04bbf57adcc89eeebedb36d6`.
An optimized SDK passed before the final route and path retention annotations.
Only the development SDK was rebuilt after that change. Windows, the full
regression suite and release packaging were outside this check.

The first isolated project report returned `unavailable`. A syscall trace
showed `SIGSYS` at `getpid` in `bc_abi_guard_enter` during the first Engine
bind. The Linux worker now permits reading its own process ID alongside its
thread ID. The GCC -O2 native worker fixture checked both calls after
isolation and continued to reject opening `/dev/null`.

The final locked release CLI reported Brownie C 0.73.0 and returned 77 for
`examples/answer.brc`. Its SHA-256 was
`1d96321709ed94816046165e1c0df0f365f617fc7fddbac4c5fe486e65ab3510`.
The following focused checks passed, including isolated batch reports,
worker reuse, cancellation, deadline cleanup and file denial.

```sh
python3 -B tools/linux_native_lock.py
build/toolchain/fairyc build --release --locked --compile-timeout-seconds 300
gcc -std=c11 -Wall -Wextra -Werror -I. -O2 tests/native/linux_input_worker_host.c -o build/linux-worker-gate
build/linux-worker-gate
python3 -B tools/check-cli-contract.py --exe build/browniec --test-i32-only
python3 -B tools/verify-buffer-output.py build/browniec
python3 -B tools/verify-test-project-report.py build/browniec --batch-metrics
python3 -B tools/build-linux-c-sdk.py --profile development
```

The CLI contract functions `check_common_isolation`, `check_isolated_replay`
and `check_isolated_test_project` also passed with a temporary fixture root.
These results do not establish Windows isolation or full broker ordering coverage.

## Windows release build

Use Visual Studio 2022 17.11 or newer with x64 MSVC and the Windows SDK.
Fairy C 3.30.0 binds the release profile to the runner's tool paths and
dependencies. From a clean checkout, run the same steps as Windows CI.

```powershell
python -B tools/setup-toolchain.py
python -B tools/linux_native_lock.py
./build/toolchain/fairyc.exe build --release --locked
```

The shared helper checks the committed source graph before generating
the host profile and verifies that other platforms' locks remain intact.
Keep the generated MSVC entries local. The verifier fixture has different
source files, so it prepares its own source and native locks.

### Private Windows application bindings

Applications with declared C sources can list up to 64 distinct root-package
`module::function` names in the Windows build manifest's `privateFunctions`.
The compiler retains those functions and their reachable dependencies,
including when all callers are in C. Missing or unsupported names stop the build.
The staged `fy_project.h` exposes a function alias for each requested name and
aliases for emitted root-package aggregate types when the C input defines
`FY_PROJECT_PRIVATE_BINDINGS`. Alias suffixes are hexadecimal UTF-8 spellings,
giving stable source-level names across numeric generated-symbol changes.
The declarations and layouts come from the same build. This is a build-local
bridge for trusted native sources.

`python -B tools/verify-windows-private-bindings.py` builds and runs a C-only
call into a Fairy resource reader in both Windows profiles. It inserts another
reachable function between builds and checks missing and duplicate names.

Run these commands in the Brownie checkout with Python and the native C
toolchain installed.

    python -B tools/setup-toolchain.py
    ./build/toolchain/fairyc.exe build --release --locked
    ./build/browniec.exe run examples/answer.brc --json

On Linux AMD64, use `python3` and omit the `.exe` suffix on both binaries.
A first install downloads the GitHub release, verifies the pinned archive
SHA-256 and copies only the compiler. Use `--from-release` to replace an
older installed compiler or `--compiler-file` with the matching official
executable. Every path verifies the executable SHA-256 before running it,
then checks `--release-version`, revision, bundled SDK, language and runtime.

For an independent source build, run `--from-source` with Git and Go 1.27.1
on PATH. Setup verifies the public tag against the pinned commit and builds
that detached source with the distribution linker flags. It uses the
Windows release's original base tag and the Linux release's verified public tag
to reproduce Go's embedded version metadata. Both routes validate against
the same executable hashes as the official archives. Git fetches have a
three-minute deadline and the Go build has a 15-minute deadline.

If recording a successful installation fails, setup restores the previous
compiler or removes the candidate from a first install. If restoration fails,
the error reports where setup kept the previous compiler for recovery.

### Earlier Ubuntu v0.57.0 upgrade (2026-12-12)

On Ubuntu 26.04.1 AMD64 the official compiler SHA-256 was
`a4fd30b5febc814c896ebf44097447c37a2c92774d4626e7f982fbccce7322a4`.
The release archive digest is pinned in `toolchain.json`. With Go 1.27.1
on PATH, `python3 -B tools/verify-toolchain.py` passed 17 cases including
a source rebuild with an identical digest. GCC 15.2 built the locked
release CLI using `--compile-timeout-seconds 300`. The CLI SHA-256 was
`fca722ca10b119bfbe4da832d2c158e3fd0b09eb32329f5aee78219738398615`.

The following CLI checks passed on that executable.

```sh
python3 -B tools/verify-linux-cli.py build/browniec --configured-isolation
python3 -B tools/verify-buffer-output.py build/browniec
python3 -B tools/verify-test-project-report.py build/browniec --batch-metrics
python3 -B tools/check-cli-contract.py --exe build/browniec --catalog-diff-only
```

The development C SDK passed `python3 -B tools/build-linux-c-sdk.py
--profile development --fairyc-repository ../fairyc` and the two Rust
examples against its shared library (SHA-256
`b5dd003349bcbb7eac4265f5d783b40e3fdc362e392908a7d09565cdd2e3fac5`).
The emitted Engine C, binding header and registry C matched the earlier
v0.39.0 build byte for byte with the same Brownie sources and SDK pin.
The Windows compiler and previously assembled archives were unchanged.

### Historical stage0.87 Windows release build (2026-11-19)

The unpatched preview.2 compiler emitted one 22,658,625-byte MSVC unit with
2,198 functions. That unit exceeded the 60-second command deadline, and the
2 MiB partition build timed out on the eighth unit. The stage0.87 patch used
512 KiB partitions, backported generic syntax accounting, and worked with the
retained dispatcher changes to return handling and bulk-work startup.
The patched compiler SHA-256 was
`3296563ea496fdb28d5800b9af402fa768648dc6b9aac564050c4aac3c9f1f01`.
The patch SHA-256 was
`9f98c01caa7e16fc4b1b8b4f21297c05f8a92dc9d719f8b93f4a4ba882d21998`.

The official release build passed in 191.1 seconds with 46 generated units
(maximum 524,218 bytes, plus a 670,726-byte shared header). The answer example
returned 77 with exit 0, one JSON line and empty stderr. The same binary passed
72 public Program checks; the compiler passed 13 provisioning cases. See the
[Windows release evidence](../evidence/windows-release-build-20261119.json).

## Isolated stage0.88 Windows candidate

The [candidate patch](../../tools/fairyc-windows-stage088.patch) applies to
Fairy C `005e26473062e8195f1369531c1dc21aff598320`. During this check the default
bootstrap used the stage0.87 patch. The two generic materialization budget
changes are already upstream. The candidate keeps explicit Windows application
roots, same-build C aliases, and 512 KiB function-boundary partitions for
applications requesting those roots.

The [private-binding verifier](../../tools/verify-windows-private-bindings.py)
contains a minimal reproducer. Its Windows manifest lists `main::decode` in
`privateFunctions`. A C companion includes `fy_project.h` and calls that
function with a borrowed Fairy resource. An unmodified candidate passes
`check` and exits 6 on `build --release --locked` with
`unknown Windows build field privateFunctions`. The patched compiler builds
and runs the reproducer in both profiles, preserves its aliases after symbol
renumbering, and rejects absent and duplicate roots.

A compiler replacement for the patch needs to validate and retain C-only
roots, emit their functions and aggregate layouts under
`FY_PROJECT_PRIVATE_BINDINGS`, and compile the declared companions against
that generated header. The Windows application driver also needs bounded
partition inputs for the Brownie release build. The C companion uses private
resource layouts from its own application build.

Go 1.27.1 with CGO disabled, `-mod=readonly -trimpath -buildvcs=true`, and
an LF checkout produced the candidate compiler. The patched Windows compiler
SHA-256 is `a91e7675b3cf4b67a8a0f4f0d61615287a5cbde432ce074f94b0a8315bbb9aeb`.
It passed Brownie's `check --locked` and `build --release --locked` at
`9c80a789`. The answer example returned 77. The stage0.88 lock used the SDK
source digest `fysrc1-sha256-ee0156e041827bbb4ef33ffb7a64096a432b2c61772d7376ef943bbf963e7121`.

### Host reply catalog hashes

The [Brownie decoder overlay](../../tools/browniec-stage088-host-replies.patch)
was tested in a disposable Brownie checkout and integrated into
`src/cli_host_replies.fy` with the preview.5 pin.

Each call to `std::bytes::decode_lower_hex` handles eight characters, then
Brownie compares that four-byte word before visiting the next. An earlier
valid but mismatched word reports the beginning of the JSON hash value. A
malformed character within the word reports its actual source byte. Request
and reply payload decoding follows its existing path. The
[CLI contract test](../../tools/check-cli-contract.py) exercises the real
`--host-replies` route, successful execution, and six hash diagnostic cases in
JSON v1 and v2.

### Candidate lock and Linux source checks

Two Windows builds reproduced the same stage0.88 candidate compiler hash.
An unpatched Linux/AMD64 build of the same commit with the same Go recipe
produced SHA-256
`86eaf92f0610705c61b9012551000e0416f0bf6998ce454479d7d762edaa8132`.
Running it under WSL verified the Windows-generated stage0.88 lock with
`check --locked`. A fresh Linux `check` reproduced the lock byte for byte,
both before and after the decoder overlay.

| Isolated root lock | SHA-256 |
| --- | --- |
| Brownie at `9c80a789` with stage0.88 | `aaec1268f43d9854abb73aa10dbdbd5eb2b512ffb64b98c97c58968d7a07169c` |
| Stage0.88 with the Brownie decoder overlay | `13bde59e0b985b12f23e87d8572ff439ccd2a3a674717b3ffbc83eb0e7cef3de` |

The then-pinned stage0.87 Linux compiler also reproduced its executable
hash and passed the M0 locked check. It reported the existing Windows root
lock as stale. In a disposable Linux copy, generating a root lock with that
compiler allowed `check --locked` to pass. The candidate verification covers
Linux source and lock validation. Native Linux CLI, file and worker integration
are outside this transition.

## Untagged stage0.88 candidate at 9badc9a6

The exact source revision is `9badc9a67728c26e872546e2c624e20b4b524586`.
The stage0.88 Windows patch applies unchanged. Go 1.27.1 bootstrapped both
compilers from shallow checkouts with LF sources and CGO disabled. Isolated
`setup-toolchain.py --compiler-file` runs accepted the candidate revision,
SDK and compiler hash on both hosts.

| Candidate artifact | SHA-256 |
| --- | --- |
| Windows patched compiler | `982f435609d76f6df07a8fd4642c2744c84c06a64dceb2a610f68590a7cc69bf` |
| Linux compiler | `4a46899cf4d1cf551cea2e8dd32189e668faffdc45ed99e3421a5a58880329ef` |
| Root lock with decoder overlay | `13bde59e0b985b12f23e87d8572ff439ccd2a3a674717b3ffbc83eb0e7cef3de` |
| M0 lock | `a8d4c7f6815d29cef0500a4d10cfc51f3f754ac7bec6baff899dadf0381ac110` |

Windows `build --release --locked` passed. The CLI returned 77 for the valid
`--host-replies` fixture and reproduced all six hash diagnostics in JSON v1
and v2. The executable matched the prior Windows candidate byte for byte. On
WSL, both projects passed `check --locked` and a fresh `check` preserved the
Windows-generated lock bytes.

The isolated pin draft includes the decoder, active Windows patch, toolchain
metadata, both locks, and the Engine and registry transport pins. The Engine
candidate has 64 typed bindings and 79 layouts matching the existing roles and
representations. Its generated C has a new hash. The registry generated C
retains its current hash, so its draft updates the compiler identity metadata.
These checks cover transport generation and comparison.

For promotion, verify that the public tag resolves to the selected commit,
use the tag in the compiler metadata, and rebuild both platform compilers to
record the tagged identities. Recheck the SDK and locks and bind the reviewed
Engine and registry transports to the resulting Windows compiler hash. The
hashes above identify the untagged candidate.

## Stage0.88 adoption from the public preview.5 tag

The [public Fairy C tag](https://github.com/0disoft/fairyc/releases/tag/v0.1.0-preview.5)
peels to `9badc9a67728c26e872546e2c624e20b4b524586`. Fresh builds from the public
repository reproduced both compiler binaries byte for byte against the local
tag rehearsal. Brownie adopted the pin, decoder and both locks in `1e99385b`.
The [Linux verification](linux-native-cli.md) records the downstream patch
and the application build checks performed on the public preview.5 pin.

### Source recipe

Use the [source bootstrap](../../tools/setup-toolchain.py) with Go 1.27.1 and
one fresh, LF checkout per platform. Fetch the exact revision and the named
tag into each shallow checkout, peel the tag to the pinned commit, and check
out that commit detached. Use the normal tag fetch path with `localVersionTag`
omitted. For Windows, verify and apply the
[stage0.88 patch](../../tools/fairyc-windows-stage088.patch) to the index
with `git apply --index --whitespace=error`. Build Linux from the clean tag.

Set `GOOS` to `windows` or `linux`, with `GOARCH=amd64`, `GOAMD64=v1`,
`CGO_ENABLED=0`, `GOENV=off`, `GOWORK=off`, `GOTOOLCHAIN=local`, and empty
`GOFLAGS` and `GOEXPERIMENT`. Build the compiler with the command below.

```sh
go build -mod=readonly -trimpath -buildvcs=true -o <output> ./cmd/fairyc
```

The patched Windows compiler reports `v0.1.0-preview.5+dirty`. The Linux
compiler reports `v0.1.0-preview.5`. Both use SDK `0.0.0-stage0.88`, language
`fairyc-language/20`, and runtime ABI `fairyc-runtime/0`. The SDK source
identity in the root lock is
`fysrc1-sha256-ee0156e041827bbb4ef33ffb7a64096a432b2c61772d7376ef943bbf963e7121`.

| Verified artifact | SHA-256 |
| --- | --- |
| Windows/AMD64 patched compiler | `e99ec6a1bf30bcf45561bb09da9c96db6f94e92b6b3a3119819810b528d98f97` |
| Linux/AMD64 compiler before the native application patch | `8483c179530a85895689a459a080e4b7052e3ec4de2fab0a9900774bbc53a2be` |
| Windows source patch | `c8a158768e2bf7f0725b07d1e65d5a166efb01310511fbf05f96af9e1b62498c` |
| Brownie root lock | `13bde59e0b985b12f23e87d8572ff439ccd2a3a674717b3ffbc83eb0e7cef3de` |
| Brownie M0 lock | `a8d4c7f6815d29cef0500a4d10cfc51f3f754ac7bec6baff899dadf0381ac110` |

### Brownie verification

On Windows, the normal source installer on `main` reproduced the compiler
and both the root and M0 passed `check --locked`. The 13 provisioning checks
passed. A separate source-selection check verified that an adjacent clone
missing the tag uses the configured HTTPS source and an explicitly selected
untagged checkout is rejected. The tagged rehearsal's
`build --release --locked` passed, and the release CLI was reused for the
focused regression after verifying its inputs and executable hash. The
`--host-replies` fixture returned 77, and all six hash diagnostics kept
their error precedence and byte offsets in JSON v1 and v2.

The Linux/AMD64 compiler was cross-built with Go on Windows and installed
under Ubuntu on WSL. Both the root and M0 projects from `main` passed
`check --locked`. In the tagged rehearsal, a fresh `check` reproduced both
Windows locks byte for byte. This covers Linux source and lock verification.

Engine generation matched the untagged stage0.88 review for the generated
C, its 64 typed bindings and 79 layouts, and the input digests. ABI registry
generation reproduced its existing C hash. The transport fingerprints are
bound to the tagged Windows compiler hash in the promotion diff.

The eight-file promotion diff was rehearsed in local commit `6dd5d13e` on
`candidate/fairy-preview5`. `preview5-promotion.patch` applied cleanly to
`19152363` and has SHA-256
`57904d05ec8a200c81191890a08a2cb7486241998f51d79539c7be559e569095`.

## Fairy C v0.31.0 source bootstrap

The [public Fairy C v0.31.0 tag](https://github.com/0disoft/fairyc/releases/tag/v0.31.0)
resolves to `ceff56af9a4cb5f4dc87e194a6474c0e8e56ccf4`. The Brownie
bootstrap uses Go 1.27.4, `CGO_ENABLED=0`, `GOAMD64=v1`, and
`-mod=readonly -trimpath -buildvcs=true`. Both binaries report that revision,
compiler v0.31.0, SDK `0.0.0-stage0.89`, and `modified: false`.
These checksums identify the source-built executables.

| Compiler | SHA-256 |
| --- | --- |
| Windows AMD64 | `a7be91134f305d5bc5f0b9062bee49762a27ec8034c61aef00eff9e39bdaca47` |
| Linux AMD64 | `a15bf1265ce55749154b00285124e5eaaad9de1286852d13226204e60ea06136` |

Both hosts accepted the previous stage0.88 locks before generating the new
locks. The regenerated root and M0 locks matched across hosts and passed
`check --locked`. The pinned SDK digest for the root, which uses
`std::vec`, is
`fysrc1-sha256-f836d252883081cd0c2ba832ee6113214895724c2d3df905cce3c37af028bb52`.
M0 uses the core SDK digest
`fysrc1-sha256-d48a993e6343050416ad172108afff68086b1c67d84258e5bb83007e8bfe2199`.
The SDK identity remains `fairyc-sdk-stdlib/0`, language revision
`fairyc-language/20`, and runtime ABI `fairyc-runtime/0`.

Both AMD64 hosts installed the pinned compiler and built locked development
and optimized native CLIs. The Windows MSVC builds passed the upstream
`privateFunctions` test. The Windows optimized CLI passed
`tools/check-cli-contract.py` and the Ubuntu WSL Clang optimized CLI passed
`tools/verify-linux-cli.py --configured-isolation`, including host replies and
worker checks. Each optimized CLI passed 2,096 packet-ledger file and stdin
runs and four split-stdin checks using `tools/check-cli-examples.py`.
Both development CLIs passed the focused host-reply checks and the quick
ledger corpus. Both optimized CLIs matched the exit status, stdout and
stderr of the v0.30.0 CLI for 106 scalar invocations.

`tools/review-runtime-engine-transport.py` checked all 64 bindings and 81
layout types. The regenerated declarations change compiler-generated local
argument names while preserving symbols, parameter types and layouts. The
registry's generated C matched the previous toolchain byte for byte on both
targets. `tools/build-abi-registry.py --profile all` passed the Windows
development and optimized registry checks.

The Windows C SDK passed `tools/build-embed-preview.py --profile all`.
The Brownie C v0.30.0 and candidate C hosts each passed all 77 ABI checks
against both DLLs. The candidate preserved all 45 named DLL exports and the
four installed public headers byte for byte.

On Ubuntu WSL 26.04.1 (glibc 2.43), `tools/build-linux-c-sdk.py` passed
with GCC 15.2 in the development profile and Clang 21.1.8 in the optimized
profile. Each build preserved the three installed headers and 34 named ELF
exports. The v0.30.0 and candidate C hosts passed all 77 ABI checks in each
host/library combination against both candidate profiles.

## Fairy C v0.29.0 source bootstrap

The [public Fairy C v0.29.0 tag](https://github.com/0disoft/fairyc/releases/tag/v0.29.0)
points to `29feeed3f3894ab3b4695902813150f735308b3b`. Brownie's public-tag
source recipe uses Go 1.27.4, `CGO_ENABLED=0`, `GOAMD64=v1`, and
`-mod=readonly -trimpath -buildvcs=true`. Both binaries report that revision,
`compiler: v0.29.0`, and `modified: false`. The upstream archives use a
different build recipe.

| Source-build compiler | SHA-256 |
| --- | --- |
| Windows/AMD64 | `02a6cada154e8e887984abe63275ae5d02fccbfd53c9f02bf340302ce288cd63` |
| Linux/AMD64 | `40a5789466a7559b29df7629fcde9cbe376acddd49a73d77ebfaabe8a73fbe4f` |

`verify-toolchain.py` passed all 12 provisioning cases on each host.
Root and M0 locked checks retain the existing lock bytes, SDK stage0.88,
language revision 20 and Fairy runtime ABI 0. The ABI registry generated C
is byte-identical for both targets. The Windows Engine transport review
retains its 64 binding roles, 81 layout roles and runtime input byte hashes.
The generated symbol numbers and Engine transport digest changed. The review
also refreshed the input hashes for the current Brownie sources.

Windows 11 with MSVC 14.52.37025 built both locked CLI profiles and both
C SDK profiles. The optimized CLI passed `check-cli-contract.py` with the
adapter fixture, plus the console, interactive, and trusted project checks.
The development CLI passed the legacy comparison and isolated i64 checks.
Its configured host project check still hits the same default-stack overflow
as the byte-identical previous development executable. The optimized check
passes. The ABI registry passed in both Windows profiles.

Ubuntu 26.04.1 WSL2 (glibc 2.43) built both locked CLI profiles with Clang
21.1.8. Both passed `verify-linux-cli.py --configured-isolation`. The native
worker gate passed at `-O0` and `-O2`. The optimized CLI also passed the
console, interactive, and trusted project checks. The first uncached
optimized build hit the native driver deadline. A retry using an isolated
copy of the existing object cache compiled eight cache misses and linked.
A second, uncached build completed in 52.9 seconds. Both outputs matched the
previous optimized Linux executable byte for byte.

The Linux C SDK passed its development checks with GCC 15.2 and its optimized
checks with Clang 21.1.8. On each OS the optimized build matched 19 existing
CLI invocations and the capability reports against each of the v0.28.0 and
v0.29.0 local release candidates. Their SDK headers matched byte for byte.
All four combinations of old/new host and library returned 77 for each
baseline on each OS. The exported ABI 2 symbol counts stayed at 45 for the
Windows DLL and 34 for the Linux shared library. The installed i64 and
staged scalar tables passed on both systems.

## Fairy C v0.15.0 source bootstrap

Earlier Brownie revisions pinned the [public v0.15.0 tag](https://github.com/0disoft/fairyc/releases/tag/v0.15.0)
at `090f3ad60e7370c79f41b4618071201392c3287b`. On Windows and Linux AMD64,
`python -B tools/setup-toolchain.py --from-source` builds with Go 1.27.4,
`CGO_ENABLED=0`, `GOAMD64=v1`, and `-mod=readonly -trimpath -buildvcs=true`.
The verified source builds report `compiler: v0.15.0` and `modified: false`.
The upstream release archives use a different build recipe and identify the
package version with `--release-version`.

| Source-build compiler | SHA-256 |
| --- | --- |
| Windows/AMD64 | `60d132a662bf83d55b9010ccc67bb470616ae9e6f18416e894715b0b8db4e330` |
| Linux/AMD64 | `3ef9888b8bdcd2a59be2ba7938ec4ccb51a0a323a9ad90b14443ff7947198fe1` |

`fairyc check --locked` passed at the root and in `probes/m0` on both hosts.
The locks retained their original bytes, SDK `0.0.0-stage0.88`, language
`fairyc-language/20`, and runtime ABI `fairyc-runtime/0`. The regenerated
Engine and ABI registry C sources differed only in the declaration of the
private mutable-slice typedef. The 64 Engine binding declarations, 81 reviewed
layouts, and pinned runtime source digests matched the previous compiler.

The optimized Windows CLI passed `check-cli-contract.py` and
`verify-interactive-cli.py --long-wait` with MSVC 14.52.37025. On WSL2,
the optimized Clang CLI passed the configured-isolation and interactive
checks. The Windows and Linux development C SDKs preserved ABI revision 2,
with identical public headers and exports on each platform. All four old
and new host/library combinations returned 77 on each platform. The Windows
ABI registry passed in development and optimized profiles. The development
Engine suite passed from the repository's normal build directory after an
initial adapter assertion failure in the nested staging checkout. The same
staged Engine binary also passed when rerun from a shorter directory.

## Fairy C v0.9.0 source bootstrap

Earlier Brownie revisions pinned the [public v0.9.0 tag](https://github.com/0disoft/fairyc/releases/tag/v0.9.0)
at `abbc8637afc9783a1f8d173459c81456c633048f`. The source recipe uses
Go 1.27.4, `CGO_ENABLED=0`, `GOAMD64=v1`, and
`-mod=readonly -trimpath -buildvcs=true` in the installer's isolated checkout.
The compiler must report `compiler: v0.9.0`, `modified: false`, SDK
`fairyc-sdk-stdlib/0` version `0.0.0-stage0.88`, language `fairyc-language/20`,
and runtime ABI `fairyc-runtime/0`. The official archives use a separate
build recipe and report a Go pseudo-version on the `compiler:` line. The
installer authenticates the Brownie source-build binaries by digest and
identity.

| Source-build compiler | SHA-256 |
| --- | --- |
| Windows/AMD64 | `760078dae29e7fb817896daaedf69b5d4cb14d6583a9f41e760a7c876e52e735` |
| Linux/AMD64 | `42cbe1b3ede00ca86d79c17ea2f82457c0f8bbb5e279ffd7e99d15e62463c4b0` |

`python -B tools/setup-toolchain.py --from-source` replaced an older
installation. `fairyc check --locked` passed at the root and in `probes/m0`
on both hosts. The SDK content digest and dependency locks carry forward.
The SDK build validates Fairy C runtime source digests against the pinned
revision before compiling the C ABI transport.
The Windows Engine transport re-emitted byte for byte. The Windows and Linux
ABI registry output matched the recorded transport digests, and both C SDK
development suites passed at ABI revision 2.

## Historical public preview.6 source bootstrap

The [public Fairy C release](https://github.com/0disoft/fairyc/releases/tag/v0.1.0-preview.6)
tags commit `740fa587075c1714bee5744090096bf511bb49c5`. Upstream provides
Windows same-build private calls (`4b381437`), Linux C companions
(`69f28e1b`), and Linux directory compatibility (`740fa587`). Brownie
builds both platforms directly from the tagged source.

The Brownie source recipe uses Go 1.27.1, `CGO_ENABLED=0`, `GOAMD64=v1`,
and `-mod=readonly -trimpath -buildvcs=true` in a shallow LF checkout.
Both binaries report `v0.1.0-preview.6` and `modified: false` with SDK
`fairyc-sdk-stdlib/0` version `0.0.0-stage0.88`, language
`fairyc-language/20`, and runtime ABI `fairyc-runtime/0`. The release ZIP
uses a separate build recipe. The hashes below identify the Brownie builds.

| Artifact | SHA-256 |
| --- | --- |
| Windows/AMD64 compiler | `3e2e556e79fe2e35fd4279c070a8fbafa48db0c17665794daa599ffb9760caa8` |
| Linux/AMD64 compiler | `38c3c9570d49a89668ffeb866f7f675bc9832be73f0e635cdd47078061e04548` |
| Brownie root lock | `fe2f159960bb122e91e745e871e96f45443d47657593a73d295e8fb4ad2c1781` |
| Brownie M0 lock | `a8d4c7f6815d29cef0500a4d10cfc51f3f754ac7bec6baff899dadf0381ac110` |

The root lock's SDK source digest is
`fysrc1-sha256-ee0156e041827bbb4ef33ffb7a64096a432b2c61772d7376ef943bbf963e7121`.
On each host, provision with `python -B tools/setup-toolchain.py --from-source`
and run `check --locked` and `check` at the root and in `probes/m0`. For
installer contract tests, run `python -B tools/verify-toolchain.py
--source-repository <tagged-fairyc-checkout>`. Native development and release
builds use `fairyc build --locked` and `fairyc build --release --locked`.

Both hosts passed all 12 installer cases. Their root and M0 locks
reproduced byte for byte. Windows development and release binaries
passed source and project input, host replies, the AppContainer route,
and the application C binding checks. The Engine and ABI registry
development harnesses also passed. Regenerating the Engine transport
with the tagged compiler reproduced the reviewed C, 64 bindings, and
79 layouts. The ABI registry's generated C also matched its reviewed
digest. On Ubuntu WSL2, both GCC profiles passed
`python3 -B tools/verify-linux-cli.py`, and the standalone worker
result gate passed at `-O0` and `-O2`.

The untagged source rehearsal used a different Go module version and is
recorded in Brownie commit `df1cdd01`. For the public pin bootstrap, a
separate Go module cache ensured that previous metadata for that commit
could not affect the tagged builds.

## Historical Windows preview.2 adoption (2026-11-16)

This adoption used compiler v0.1.0-preview.2 at
801c5d8caa64d19aab8925763d6bf07f65f26418 with SDK 0.0.0-stage0.87.
The SDK public version, language /20 and runtime ABI /0 are unchanged.
The executable SHA-256 is
7665c8203ae9ed8397b013770fc53e57eb37d1f3d4c236bcd77983e570bad836.
This is a local preview candidate, not a published GitHub release. Import it with:

    python -B tools/setup-toolchain.py --compiler-file ../fairyc/.cache/starter-smoke-C8Fn38/extracted/fairyc.exe

The manifest records the matching ZIP checksum and the actual Go 1.27.1 recipe:
-mod=readonly, -trimpath, and -ldflags=-s -w. Isolated source bootstrap fetches
the exact commit and local preview.2 tag, checks that the tag resolves to that
commit, and reproduces the executable checksum. The two embedded C inputs
internal/cstdlib/stage0_linux_directory.c and stage0_linux_directory_paths.c
retain the distribution checkout's CRLF. Only the isolated bootstrap checkout
receives this normalization. Git renormalization must leave its index identical
to the pinned commit and its status clean; no original Fairy C files are edited.
Earlier LF-only reconstruction attempts differed and are excluded from passes.

The root lock's SDK source digest is now
fysrc1-sha256-9358b8ed205e6dc34dd58b7639b070a94b0aabd7a9636381b6d6bbb4b9d2897b.
The M0 dependency selection produces an unchanged lock and passes locked check;
it does not import the same SDK module closure as the root. Neither result is an
SDK version bump. The old compiler and setup metadata remain under
build/toolchain-preview2-adoption/previous for rollback.

Linux retains its prior compiler identity, SDK digest, recipe, executable hash
and cross-build-only status as platform overrides. These are historical pins,
not preview.2 artifacts or new Linux verification. Setup uses the selected host's
identity and still rejects an SDK/lock mismatch; the retained Linux pin cannot
silently adopt the new Windows root lock. A separate Linux adoption is required.

Windows verification passed twelve provisioning cases, including file import,
reuse, rejection before execution, host-specific identity rejection, exact source
reproduction and environment sanitation. Root check and locked check pass with
375 sources / 4096 MIR functions. A fresh development Brownie CLI build returns
77 in a tool-free runtime environment. One focused root-append native group
passes in each development/release profile, covering 240 original-preflight
comparisons per profile over sixteen roots, growth, both source vector orders,
leases and rejection boundaries. Native mirrors use ten unchanged production
modules plus the unchanged test fixture; this is not the full runtime suite.

No Brownie production/test source, screen or keyboard input test, Linux build,
full release gate, remote tag, push or deployment is part of this adoption.
See the [Windows evidence](../evidence/toolchain-preview2-windows-20261116.json).

## Historical adoption (2026-10-31)

- Status: completed-with-known-baseline-failure; toolchain adoption and focused verification are complete

`toolchain.json` is the reviewed compiler manifest and the authority for current
hashes. It records compiler revision
`eb274643bfcfe746617121ddc6f130b018978b53`
(`v0.0.0-20261031093456-eb274643bfcf`) with SDK `0.0.0-stage0.87`. Language
`fairyc-language/20` and runtime ABI `fairyc-runtime/0` are unchanged.

`toolchain.json`, `fairy.lock`, and `probes/m0/fairy.lock` were adopted together
in commit `465e380`. The compiler, SDK, root lock, and M0 lock form one reviewed
state; mixing metadata from different states is a setup error.

The repository Python 3.10+ setup script provisions only the selected host compiler
under `build/toolchain`. It does not install Go or Git system-wide, rewrite the
manifest, install dependencies into the Brownie checkout, or modify the fairyc
source checkout.

## Adopted artifacts

The `browniec.toolchain/v2` manifest records the source recipe and one executable
per host.

| Host | Artifact | SHA-256 | Result |
| --- | --- | --- | --- |
| Windows AMD64 | `build/toolchain/fairyc.exe` | `9651623adbb6e05e0f948b826431853df310050387c955aee77ac0b12a81ab7a` | Installed; exact-source reproduction and 11 provisioning cases passed |
| Linux AMD64 | `build/toolchain-upgrade/fairyc` | `619511bb8f98f5bd9ec543cfb33f6367de15fc2389d41b27506790234f4f93d6` | Windows cross-build completed; ELF64/x86-64 and embedded Go metadata verified |

`build/toolchain/fairyc` is only the selected Linux-host setup output and is not
installed here. The retained Windows-built Linux artifact is
`build/toolchain-upgrade/fairyc`.

The SDK source digest is
`fysrc1-sha256-c531e88e52b684a34cf9688eda19e5cafcc5788e7a4bbf7e5121e86874a7246a`.
Its identity, version, language, runtime ABI, and digest agree with both locks.

## Executed installation

The Windows compiler was installed with this Python command:

```text
python -B tools/setup-toolchain.py --compiler-file build/toolchain-upgrade/fairyc.exe
```

The PowerShell setup wrapper was not run. Setup checked the full hash and compiler
identity before replacing the cache.

Go 1.27.1 with `CGO_ENABLED=0` completed isolated exact-source builds on Windows
and Linux using `-mod=readonly`, `-trimpath`, and `-buildvcs=true`. Windows source
reproduction matched the manifest identity and hash. Linux is cross-build and
static verification only: no native Linux test or Brownie CLI run was performed.

## Validation and M0

All 11 Windows provisioning tests passed, including exact isolated Windows source
reproduction, import and reuse, rejection before execution, host selection,
unsupported-host rejection, and sanitized child environments. Setup wrote
`build/toolchain/setup-receipt.json` and removed only its isolated scratch tree.

`probes/m0/fairy.lock` moved with the main lock. The M0 source and `fairyc check
--locked` checks passed with 17 sources and 203 MIR. M0 runtime was not tested.
No Brownie `.fy` source file was edited for this adoption, and no automatic toolchain
updater was added. The eventual major-track update preference is unchanged.

## Final verification

| Check | Development | Release |
| --- | --- | --- |
| Native Brownie tests | 9/9 passed | 9/9 passed |
| Full M1 CLI | `arm-depth-mixed-10` baseline failure, excluded | 1,969 passed |
| Five M2 CLI matrices | 526 passed | 526 passed |
| CLI total | 526 M2 passes; no M1 pass total | 2,495 passed |

The development M2 counts are `array-call-reads` 106, `struct-call-reads` 102,
`slice-parameter-source` 74, `alias` 120, and `sub` 124. Release uses the same
526 M2 cases: 1,969 M1 cases plus 526 M2 cases gives 2,495 passing CLI cases.
The development M1 failure is excluded from every pass total and is not a waiver.

The ignored orchestrator `python -B build/toolchain-upgrade/verify.py` built both
profiles and ran the matrices. The native runs were two direct commands per profile,
not the existing combined harness selections:

```text
build/toolchain/fairyc.exe test --native --capture-output --json --locked --file tests/m2/slice_frame_vm.fy
build/toolchain/fairyc.exe test --native --capture-output --json --locked --file tests/m2/mixed_call_vm.fy
build/toolchain/fairyc.exe test --native --capture-output --json --locked --release --file tests/m2/slice_frame_vm.fy
build/toolchain/fairyc.exe test --native --capture-output --json --locked --release --file tests/m2/mixed_call_vm.fy
```

These commands cover four `slice_frame_vm` groups and five `mixed_call_vm` groups,
nine groups per profile. During source-cache recovery, the immediately preceding
validated native reports were reused because tracked inputs and compiler were
unchanged. The release CLI commands were:

```text
python -B tools/check-m1-cli.py --exe build/toolchain-upgrade/release/browniec.exe --profile release
python -B tools/check-m2-array-call-reads.py --exe build/toolchain-upgrade/release/browniec.exe --profile release
python -B tools/check-m2-struct-call-reads.py --exe build/toolchain-upgrade/release/browniec.exe --profile release
python -B tools/check-m2-array-slice-parameter-source.py --exe build/toolchain-upgrade/release/browniec.exe --profile release
python -B tools/check-m2-array-slice-alias.py --exe build/toolchain-upgrade/release/browniec.exe --profile release
python -B tools/check-m2-array-slice-sub.py --exe build/toolchain-upgrade/release/browniec.exe --profile release
```

Development repeats the five M2 commands with the development executable and
profile. Its full M1 run aborted at `arm-depth-mixed-10` with Windows exit
`0xC00000FD` (`3221225725`, stack overflow).

## Known baseline failure

The retained old image and rebuilt `eb274643bfcf` image both reproduced the same
failure. The old Brownie hash
`6c434257a03f997c7ca5ff2a1c1f5c5a702f070cd023a68ecd4912c952a7e9ca` matches the
[committed prior slice-frame evidence](../evidence/m2-array-slice-frame-vm-windows-20261031.json),
which identifies compiler `4ce1264273be`. All 80 Brownie `src/*.fy` files match
the current bytes; the 87-source check includes those 80 files plus seven SDK files.

The upgraded development image was also run with
`build\toolchain-upgrade\development\browniec.exe check build\m1\development\arm-depth-mixed-10.brc --json`.
It returned `3221225725` with no guest VM execution, isolating the failure to the
frontend parser path. `build/toolchain-upgrade/known-stack-failure.json` records the
exact source, old and rebuilt image hashes, both exits, the 80-file match, and
`checkOnly`. Exact old and rebuilt image hashes also live in the final evidence
instead of this document, because a fresh native rebuild changed the new image PE
hash while the compiler executable hash stayed identical.

The Brownie parser behavior was not changed by this adoption. No parser source
edit was made here. The later [parser stack containment](m1-parser-stack.md)
fixes the reproduced failures and records successful development/release CLI
checks separately. The adoption evidence retains its original result.

## Evidence

[Final Windows adoption record](../evidence/toolchain-upgrade-windows-20261031.json)
has status `completed-with-known-baseline-failure` and records the successful
builds, provisioning, M0 checks, native results, CLI counts, and known baseline
failure.

Historical references:
[2026-10-24 provisioning](../evidence/toolchain-windows-20261024.json) and
[2026-10-25 Linux cross-build](../evidence/toolchain-linux-cross-build-20261025.json).
They describe earlier toolchain states and do not provide evidence for this revision.
