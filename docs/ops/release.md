# Release

- Status: Draft

See the [3.50.0 release notes](releases/v3.50.0.md) for the ABI 5 candidate, migration steps and verification limits.

## Contract

Promote a known artifact through a deliberate release sequence and report what was actually published, activated, and verified.

Project-wide decisions: docs/ops/00-operational-contract.md

## v0.38.0 verified Linux AMD64 configurations

| Runtime | Kernel | glibc | Page size | Verified packages |
| --- | --- | --- | --- | --- |
| Debian 13.8 guest on QEMU/KVM, ext4 | `6.12.121+deb13-cloud-amd64` | 2.41 | 4 KiB | Installed CLI with configured isolation and prelinked C SDK examples |
| Ubuntu 26.04.1 on WSL2, ext4 | `6.18.58.1-microsoft-standard-WSL2` | 2.43 | 4 KiB | Installed CLI with configured isolation, SDK build and ABI comparison |

Debian is the lowest glibc version verified for the v0.38.0 candidates.
Claims for earlier kernels or glibc releases require their own runtime
evidence. See the [Linux CLI notes](../engineering/linux-native-cli.md#v0380-independent-linux-guest).

## v0.4.0 distribution scope

The source release and four native distributions are in scope: the CLI and C
ABI revision 2 SDK for Windows AMD64 and Linux AMD64. The Windows baseline is
Windows 11 x64. The Linux baseline is Ubuntu 26.04.1 WSL2 on AMD64 with glibc
2.43 and 4 KiB pages. Linux project opens and the single-source sandbox use
the kernel and filesystem features described in the
[Linux CLI notes](../engineering/linux-native-cli.md). Native distributions
remain scoped to the tested runtime environments.

The owner approved `Apache-2.0 WITH LLVM-exception` (`Copyright 2026 0disoft`)
for project-owned Brownie C material (with `editors/vscode` remaining
`Apache-2.0`). New source and SDK distributions carry the root
[license](../../LICENSE), [LLVM exception](../../LICENSE-LLVM-EXCEPTION),
[notice](../../NOTICE), and
[third-party notices](../../THIRD_PARTY_NOTICES.md), which identify the Fairy C
runtime and SDK incorporated into the binaries. Earlier published CLI archives
retain the `LICENSE` and `THIRD_PARTY_NOTICES.md` file list recorded at release
time.

For v0.43.0 and later, release packaging checks that the Fairy C version,
revision, SDK, and upstream license link in the notices match the selected
source. The shared release identity also checks the locked SDK and the Engine
runtime source revisions against the pin. Keep the notices current when
adopting a new Fairy C toolchain.

## v0.4.0 publication plan

The reviewed remote `main` base is `3365b832b5804c8a3fd7be747269362194fa7730`.
Publish the contiguous local `main` range in one regular fast-forward, through
the verification and publication-plan commits. The range is 17 commits from
that base. The native artifacts come from
`71a60466b7b6167b0deac6143cf731be14394d13`, 15 commits from the same base.
Point `v0.4.0` at that tested source commit. The two later commits document
evidence and publication operations on `main`.

1. Confirm the remote base, fast-forward ancestry, and availability of the
   tag and release name. At rehearsal, `main` had no protecting rules and
   `v0.4.0` was available. Review any change before publishing.
2. After publication is authorized, advance `main` once and verify its remote
   SHA. The range changes README and native CLI inputs watched by
   `windows-quickstart.yml`. Allow that one automatic Windows quick-start run
   and require a successful result for the published `main` SHA. Use the
   [local archive verification](../evidence/v0.4.0-native-release.md) for the
   two SDKs and Linux CLI. Manual dispatch and a separate release workflow are
   unnecessary for this plan.
3. After the Windows run succeeds, create and verify the tag at the tested
   source SHA. Publish the [release notes](releases/v0.4.0.md), the four already
   tested archives and their `SHA256SUMS.txt`. Review each archive against that
   manifest before upload and verify the downloaded release assets afterward.

If the run fails, the remote base changes, or a candidate digest differs, stop
promotion and resolve the discrepancy before creating the release. The local
prep stops with the candidates and evidence. Public refs and release assets
advance only when publication is authorized.

## Local pre-publication check

Run this from the checkout that will drive the publication on each target OS.
Both invocations check four archive checksums, the tagged source identity, and
the licensing files. Verification limits the checksum manifest to 4 KiB,
archive metadata to 64 KiB, and each archive to 32 MiB on disk and 64 MiB
after decompression.
The host-specific checks run the extracted CLI contract
and revision-2 SDK examples. Windows also builds the internal verifier fixture
from the current checkout with the pinned compiler. Build the process adapter
with MSVC as in Windows quick start before invoking the check.
The native checks exercise the common configured worker, live and scripted
console projects, and the 16 KiB trusted project profile on the extracted CLI.

```powershell
python -B tools/verify-release-candidate.py dist/candidate --source HEAD --adapter-exe build/adapter-fixture.exe
```

```sh
python3 -B tools/verify-release-candidate.py dist/candidate --source HEAD
```

Use the candidate commit as `--source` before the release tag exists.
Pass `--expected-cli-sha256` with the executable digest from the native test log
to verify that the packaged CLI for that host matches the tested executable.
Use `--receipt build/release-check.json` to retain the commit, host, verified
archive and executable digests, and the result of each gate. The verifier runs
the ordinary CLI contract without worker tracing. A separate worker lifecycle
gate exercises configured execution, fixture replay and cancellation, with
native tracing on Windows. Each gate runs once. A failed gate blocks its
dependents, while independent gates still run. A failed or blocked gate makes
the overall verification fail.

For a later candidate, pass the previous release directory with its original
`SHA256SUMS.txt` and the previous Git tag. The gate verifies the provenance of
both releases before comparing the extracted artifacts on the native host.

```powershell
python -B tools/verify-release-candidate.py dist/candidate --source HEAD `
  --previous dist/v0.4.0 --previous-source v0.4.0 --adapter-exe build/adapter-fixture.exe
```

```sh
python3 -B tools/verify-release-candidate.py dist/candidate --source HEAD \
  --previous dist/v0.4.0 --previous-source v0.4.0
```

The comparison covers v1 and v2 CLI success and error results, file and
standard input, both CLI feature reports, and named C exports. It
builds consumers against both SDKs and runs each against both runtime
libraries. Running it on Windows and Linux covers both shipped targets.
Linux needs `cc`, `nm` and `ldd` for the ABI comparison.

### Two-platform promotion check

For v0.53.0, download the four native v0.42.0 archives and their original
`SHA256SUMS.txt` from GitHub Releases. Assemble the Windows and Linux CLI and
C SDK candidates from the same source commit, then create one
`SHA256SUMS.txt` for the four candidate archives.

Run the pre-publication check on each native AMD64 host with
`--previous dist/v0.42.0 --previous-source v0.42.0`. Use `--receipt` to
save each result. Starting with v0.53.0, both native checks also run the
bounded Buffer return contract against the installed CLI, including file
and stdin input, both JSON envelopes, and failures without output.

Pass the two local receipts and the same archives to the promotion check.

```text
python -B tools/verify-release-promotion.py dist/candidate --source HEAD --previous dist/v0.42.0 --previous-source v0.42.0 --windows-receipt build/release-windows.json --linux-receipt build/release-linux.json
```

The check reads back the archive provenance and checksums for both releases.
Both receipts must identify those exact artifacts and report passing native
CLI, SDK, worker, discovery, rollback and compatibility checks. Keep the
receipts alongside the candidate checksums for local review before publication.

### Package features and rollback

Starting with 0.39.0, a CLI ZIP's `BUILD-INFO.json` has a `features` record.
The record matches `browniec inspect --release --json-v2` after extraction.
It contains the package target, public commands, project profile caps and
verified runtime environments. The Windows SDK adds `features` and a copy of
its bundled CLI's `cli_features` in `embed/SDK-BUILD-INFO.json`. The Linux SDK
stores `features` in `receipt.json`. Both SDK feature records use
`browniec.sdk-features/v1` and list optional revisioned query symbols declared
by the packaged headers. Older archives remain eligible as baselines.

The gate resolves each optional query in the installed library and calls it
with the candidate header's revision and table size. Size or revision mismatch
must be rejected, and a missing old symbol is treated as an unavailable
feature. With a baseline, the gate restores the verified old CLI and SDK in
a temporary installation and runs the old CLI samples and SDK discovery again.
Keep the original baseline archives with their checksums to perform the same
rollback on an installation.

### Linux runtime checks without a compiler

On the build host, compile the published SDK example against the extracted
archive. Use a build environment whose C runtime is compatible with the
target. Leave the example's runtime library search path unset so the
verifier can load `libbrownie.so.2` from the archive under test.

```sh
cc -std=c11 -Wall -Wextra -Werror -I"$sdk/include" "$sdk/examples/sdk-host.c" \
  -L"$sdk" -lbrownie -o sdk-host
```

On the Linux AMD64 runtime, use the candidate source's tools, both archives,
their expected SHA-256 hashes and the prelinked example. Python 3.11 or
later runs the verifier. The SDK verifier checks the archive and runs the
byte-output and typed host-reply cases against its extracted library.

```sh
python3 -B tools/package-cli.py --verify "$cli_archive" --sha256 "$cli_sha256"
python3 -B tools/package-linux-c-sdk.py --verify "$sdk_archive" \
  --sha256 "$sdk_sha256" --runtime-host ./sdk-host
python3 -B tools/verify-linux-cli.py "$installed_cli" --configured-isolation
```

The final command uses an executable installed from the CLI archive with
its recorded executable mode. Run it in the target filesystem environment
to exercise project file admission, worker execution, cancellation and
cleanup. The ABI comparison above still covers both directions of
host and library compatibility.

For the v0.29 Windows and Linux AMD64 release check, pass both local
compatibility baselines using repeatable `--baseline DIRECTORY SOURCE`
arguments. The existing `--previous` and `--previous-source` pair remains
available. The verifier checks all four archive identities for each baseline.
Then, on the native platform, it runs the installed CLI and compiles hosts
with each SDK, running the common ABI against both libraries in both directions.

```text
--baseline dist/v0.26.0 <v0.26.0-commit> --baseline dist/v0.28.0 <v0.28.0-commit>
```

The installed `eval-i64 --isolated` and C SDK checks share the signed
64-bit minimum, maximum, and a value above the exact JSON integer range.
The installed C host queries the single-file i64 table and scalar project v3,
and requires and exercises scalar project v4 beginning with v0.28.0.
Windows worker diagnostics report deadline phases separately from the
command result, including startup, response, and shutdown.

Measure the extracted candidate before publishing. Use a quiet AMD64 host
and keep the platform, candidate hash, fixture hashes, sample count and p95
from the JSON output alongside the candidate's checksums.

```powershell
python -B tools/bench-cli-workflows.py --exe PATH/browniec.exe --configured-isolated --host-replay --windows-rss
python -B tools/bench-cli-workflows.py --exe PATH/browniec.exe --isolated-project-batches --batch-rows 1 16 --windows-rss
```

```sh
python3 -B tools/bench-cli-workflows.py --exe PATH/browniec --configured-isolated --host-replay --linux-rss
python3 -B tools/bench-cli-workflows.py --exe PATH/browniec --isolated-project-batches --batch-rows 1 16 --linux-rss
```

The benchmark checks each result, including the configured worker's output
bytes and the host replay's returned value. The host project check measures
end-to-end preparation. Host fixture execution and isolated replay also include
parent startup, source admission, compilation, and result validation. To time
compile, Instance preparation, and execution separately, use the C ABI phase
probe. [Workload baseline and phase probe](../evidence/v0.44.0-workflow-baseline.md)

The batch benchmark checks every row and the worker and compile counts. Use
the same case sizes and sample count when comparing two candidates. Windows
memory samples cover the CLI parent's peak working set. Linux uses GNU time's
maximum RSS. These process peaks are sampled separately from latency.

## Local source publication scope

The Linux integration checkpoint `02c15e9c` is 77 linear commits ahead
of the recorded `origin/main` at `edce335a`. The split below is useful for
reviewing the commit history before considering a source publication.

| Local range | Commits | Contents |
| --- | ---: | --- |
| `edce335a..9c80a789` | 65 | Standalone values and Buffer views, projected borrows and results, CLI diagnostics, Engine and C ABI behavior, Windows worker and parity tests |
| `9c80a789..dd261b9f` | 8 | Fairy C preview.5, SDK stage0.88, decoder, installer and matching locks and runtime transports |
| `dd261b9f..02c15e9c` | 4 | Linux build, file snapshots, native input worker, configured output and verification |

An isolated bare repository advanced `refs/heads/main` from `edce335a` to
`02c15e9c` by fast-forward using local objects. A temporary index loaded
with `edce335a` rejected the Linux-only diff at the lock, CLI input paths
and toolchain files. The same diff applied cleanly at `dd261b9f`. The Linux
build depends on the shipped SDK and locked source, the same-build Engine
bridge, and the public CLI worker and input contracts established earlier
in the stack.

For one source publication, use the complete contiguous `main` range from
the remote base through the reviewed public-pin tip. The Clang and isolation
evidence at `dce48f3f` can travel with that history. If publication is scoped
to Linux alone, prepare and verify a separate backport with its dependencies.
Keep unreleased Fairy C compiler candidates on their rehearsal branches
until an exact public revision and compiler hashes are available. The
fast-forward rehearsal checks Git ancestry and scope. Artifact packaging
and publication follow their own release decisions.

## Native CLI release candidates

Run the packager once on each supported AMD64 build host with its pinned
Fairy C compiler installed. It builds a Git snapshot with
`fairyc build --release --locked`. On Linux with Fairy C v3.30.0, GCC records
native header paths. The default packager allows 300 seconds for GCC compilation.
It checks the extracted source
lock and generates native profiles for that temporary directory. It rejects
any source graph change and records the snapshot's release fingerprint as
`nativeSha256` alongside the original commit's `lockSha256`. The selected
command and platform compiler identity are recorded in `BUILD-INFO.json`.
Brownie pins Fairy C v3.30.0 for Linux and Windows AMD64. Before packaging, verify the
[release native lock](../engineering/toolchain-setup.md#linux-amd64)
on the build host. Windows commands below require a compatible compiler.
`--commit` defaults to `HEAD`.

```powershell
python -B tools/package-cli.py --build --output-dir dist
```

```sh
python3 -B tools/package-cli.py --build --output-dir dist
```

`--compiler PATH` selects another installation of the same pinned compiler.
On Linux, `--linux-cc clang` selects the explicit optimized Clang backend.
The ZIP contains one native executable, the answer and order-ledger examples,
the shipping-rule source and CSV, the licensing files, and `SHA256SUMS.txt`.
From v0.65.0 the ZIP also includes the coupon rule and its CSV.
`BUILD-INFO.json`
records the Brownie version and Git commit, target, locked release command,
executable and lock hashes, Fairy C version/revision and compiler hash, and
SDK identity. It is the machine-readable artifact identity. The existing CLI
`--version` and `--version --json` keep their command contracts.

Record the ZIP digest printed on stdout alongside the candidate. On a host
of the matching target, verify the archive with the recorded digest:

```text
python -B tools/package-cli.py --verify ZIP --sha256 DIGEST
```

The verifier checks the archive digest, member names and digests, native
executable type, and the build record. It runs the extracted executable from
a temporary directory outside the checkout with a system-only Windows PATH
or an empty Linux search path. The smoke runs the answer rule, the order
ledger through a file and piped stdin, and the shipping-rule batch. Python
is used by the packager and verifier. Users of the extracted CLI only need
their OS runtime. On Linux, use an extractor that restores the executable
mode, or run `chmod +x browniec` after extraction. Linux support is scoped
to the verified AMD64 runtime environment. See [Linux native CLI](../engineering/linux-native-cli.md)
for the filesystem and kernel dependencies of project modes.

Before promotion, use the recorded checksum to select the exact executable
and exercise its examples on the target runtime. Record the OS and native
runtime version with the result. Publishing is a separate promotion step.

## v0.4.0 SDK release candidates

Check out the same clean source commit used for the CLI candidates. For Windows,
the SDK links with MSVC's reproducible image option so the DLL and import
library can be compared across builds. In that checkout,
assemble from the checksummed Windows CLI ZIP and the optimized build receipt.

```powershell
python -B tools/build-embed-preview.py --profile optimized --release-source
python -B tools/package-windows.py --cli-archive CLI_ZIP --sha256 CLI_DIGEST --embed PROFILE_DIR --sdk --output SDK_ZIP
python -B tools/package-windows.py --verify SDK_ZIP --sha256 SDK_DIGEST
```

The optimized profile directory is under the artifacts directory printed by the
builder. `embed/SDK-BUILD-INFO.json` records the source, toolchain, and header,
DLL, import-library and bundled CLI digests. The verifier also accepts the
previous SDK archive layout for old/new consumer comparisons.

On Linux, `SDK_DIR` is the `sdk` subdirectory printed by the builder.

```sh
python3 -B tools/build-linux-c-sdk.py --release-source --fairyc-repository ../fairyc
python3 -B tools/package-linux-c-sdk.py --sdk SDK_DIR --output SDK_TAR_GZ
python3 -B tools/package-linux-c-sdk.py --verify SDK_TAR_GZ --sha256 SDK_DIGEST
```

From v0.66.0 the Linux SDK requires the [commerce host](../embedding/linux-c-sdk.md#commerce-host), its rules, cases and configurations. Older archives retain their original file lists.

Linux assembly is repeatable for the same SDK build. The tarball preserves the
linker symlink and includes the receipt, licensing files, examples, and file
checksums. Both SDK verifiers link and run the extracted examples with a native
C compiler. Using the package at runtime only requires the OS support described
above and a built host client.

## Local Windows candidate with optional embedding preview

Build the locked Windows release first. Assemble a candidate from that binary:

```powershell
python -B tools/package-windows.py --exe build/browniec.exe --output build/browniec-windows-x64.zip
```

The ZIP contains the x64 executable, `examples/answer.brc`, and
`SHA256SUMS.txt`. The assembler reads back the archived files, checks each
digest, and runs `check` and `run` from a fresh extraction. Both commands
must exit 0 with empty stderr, and the run must return 77. The subprocesses
receive only Windows system directories on PATH. The assembler prints the
ZIP SHA-256 after the checks pass.

For a two-file deployment rehearsal, copy `browniec.exe` and a trusted
single-file rule to a fresh directory. The archive's example can be copied as
`app.brc`. In PowerShell on the target machine, run:

```powershell
.\browniec.exe check .\app.brc --json
.\browniec.exe run .\app.brc --json
```

Check that both commands exit 0 with empty stderr and that the run emits one
JSON object containing `return_i32: 77`. Record the exact ZIP digest and byte
length and time the first run on the target machine.

The local rehearsal on `f179c086` extracted a 3,568,640-byte /O2 executable
from a 1,523,063-byte ZIP. The two-file run returned 77 in 159.8 ms from
launch through output capture and process exit, with a system-only PATH.
Local receipt: `build/cli-two-file-5h8g1gl8/receipt.json`. A disconnected
Windows VM without developer tools remains a separate verification target.

To include the embedding preview, pass `--embed` with a profile directory
produced by `python -B tools/build-embed-preview.py`. The candidate adds the DLL,
MSVC import library and the exact header copies used to compile the DLL and
its C host. The assembler checks all four files against the build receipt
and runs the profile's C host against the extracted DLL with the same
system-only PATH. Rebuild older profiles to get a receipt with all four
hashes. The host and its test configurations stay outside the ZIP.

Add `--sdk` to ship and test the public revision-2 C examples and guide.
See the [Windows C SDK](../embedding/windows-c-sdk.md).

This checks local execution on the packaging machine. Clean-machine
verification and the license/dependency notices are separate delivery
requirements. Candidate assembly uploads nothing.

## Verify an existing candidate

Use the ZIP digest recorded at candidate assembly or in the approved release
record. Verify the candidate before selecting it for promotion or rollback:

```powershell
python -B tools/package-windows.py --verify $candidateZip --sha256 $recordedZipSha256
```

Verification checks the exact ZIP digest, the expected member names and each
member digest. It runs the same quickstart from a fresh temporary extraction
and leaves the ZIP untouched. For candidates with embedding, pass the matching
build profile directory via `--embed` to verify and run its C host. The
profile receipt must match the DLL, import library and both headers in the ZIP.
Without the profile directory, verification covers the embedded files'
integrity and the DLL architecture.

Keep each candidate in its own directory and record its source revision, ZIP
digest, and whether it contains the embedding preview. The CLI delivery unit
includes the executable, example and checksum manifest. The embedding preview
adds one DLL, its matching import library and both headers as a single payload.
Keep the previous verified ZIP and its record until the updated candidate
passes the consumer's smoke checks. To restore the previous version, verify
that ZIP with its recorded digest, extract it to a fresh directory, and point
the consumer to the previous executable or matching set of embedding files.
For embedding, stop processes using the current DLL before switching the set.

The local Windows rehearsal verified the new optimized candidate and then the
previous one. Each ZIP passed the CLI quickstart and its matching embedding C
host, and both ZIP digests were unchanged by verification. A CLI-only ZIP also
passed. Six rejection cases covered the wrong ZIP digest, wrong or absent
embedding payload, changed member content, duplicate members and unexpected
members. Evidence: `build/package-recheck-blwf0uqu/receipt.json`.

## Check embedding consumer compatibility

Run the same revision-2 C consumer against both recorded Windows x64 ZIPs:

```powershell
python -B tools/verify-embed-compatibility.py `
  --previous $previousZip --previous-sha256 $previousSha256 `
  --candidate $candidateZip --candidate-sha256 $candidateSha256
```

The check verifies each ZIP digest and member manifest. It compiles one
consumer with the headers and import library from each ZIP. Each executable
then runs unchanged against both DLLs in fresh processes with a system-only
PATH and the same policy and run configuration. All four combinations must
accept the revision-2 layouts, compile and run the rule, return 77, and release
the Instance and Engine. The local optimized ZIP rehearsal passed all four
combinations, including the previous consumer on the candidate DLL and the
candidate consumer on the previous DLL. Evidence:
`build/embed-compatibility-5dxjf8b0/receipt.json`.

Use the application's own compatibility checks before switching a consumer
that uses other features or a different configuration. The scalar rehearsal
covers process restart with fresh handles and that fixture's policy and run
configuration.

## Other delivery targets

For other delivery targets, define promotion authority, the tested compatibility
scope, verification and stop conditions before publication. Define activation,
observation and recovery procedures for releases that operate a service.
See the [validation guide](../../VALIDATION.md) for project-wide evidence.

## Ubuntu candidate without Windows artifacts

Build the Linux CLI and optimized C SDK from the same clean commit using
the commands above. Place the ZIP and SDK tarball in a new candidate
directory. The native checksum file covers these two archives. Package
the editor from the same commit with VSCE and keep its digest in the
receipt. For the previous release use the published Linux pair and its
original checksum file. Verify the downloaded checksum file separately.

```sh
(cd candidate && sha256sum browniec-*-linux-amd64-*.zip browniec-*-linux-amd64-sdk.tar.gz > SHA256SUMS.txt)
(cd editors/vscode && vsce package --no-dependencies --out ../../candidate/brownie-c-0.73.0.vsix)
python3 -B tools/verify-release-candidate.py candidate --source HEAD --linux-only \
  --vsix candidate/brownie-c-0.73.0.vsix --previous previous --previous-source v0.42.0 \
  --receipt ubuntu-check.json
```

The Linux-only check accepts the exact native pair or the four expected
names in the checksum file. Only Linux archives are opened and recorded.
The optional VSIX check compares packaged files with Git and runs the
Node unit tests against those files. It does not launch VS Code.
The receipt records the scope, commit, SHA-256 digests and stage results.
For promotion, preserve the exact Linux archives and run the standard
four-archive verifier on both systems. A Linux-only receipt lacks the
Windows artifact identities required for promotion.
