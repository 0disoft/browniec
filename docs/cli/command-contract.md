# Command Contract

- Status: Experimental native scalar/aggregate/scalar-slice check/run/version; wider surfaces designed (2026-11-03)
- Repository type: cli-tool

## Surface and availability

| Command | Intended behavior | Current state |
| --- | --- | --- |
| browniec --version | Report experimental profile and delivery availability; full metadata planned | Implemented for the bounded M1/M2 feature subsets |
| browniec check SOURCE | Compile and verify without running guest code or host calls | Implemented for the bounded M1/M2 feature subsets |
| browniec check SOURCE --catalog FILE --policy FILE --run FILE | Verify typed host calls under explicit authority | Windows and Linux AMD64, single-source host dialect, text or JSON |
| browniec run SOURCE | Compile, verify, and run one selected source | Bounded M1/M2 feature subsets, with optional binary guest input on Windows and Linux AMD64 |
| browniec run SOURCE --interactive [--timeout-ms N] | Run trusted single-source code with live console input and output | Windows and Linux AMD64, text only, using the [built-in console](interactive-console.md) |
| browniec run SOURCE --catalog FILE --policy FILE --run FILE --host-replies FILE | Execute typed host calls with explicit authority and precomputed replies | Windows and Linux AMD64, single-source host dialect, text or JSON |
| browniec run SOURCE --catalog FILE --policy FILE --run FILE --host-adapter ID REVISION EXE | Execute typed host calls using an explicitly registered executable | Windows, one catalog route, text or JSON |
| browniec eval-i32 SOURCE N | Evaluate a scalar rule with one signed decimal i32 input | Implemented for `module main` sources with `fn i32 evaluate(i32 ...)` |
| browniec eval-i32 SOURCE N --isolated | Evaluate a scalar rule in a native restricted worker | Windows and Linux AMD64, signed i32 input and return |
| browniec test-i32 SOURCE CASES | Compare a scalar rule's results with a local file of input and expected value pairs | Windows and Linux AMD64, trusted source, one compile and verification per batch |
| browniec eval-i64 SOURCE N | Evaluate a pure rule with one signed decimal i64 input | Local or opt-in isolated worker on Windows and Linux AMD64 |
| browniec eval-i64 --project FILE N | Evaluate the named pure i64 entry in a project | Trusted local execution on Windows and Linux AMD64 |
| browniec test-i64 SOURCE CASES | Check up to 1,000 signed i64 input and expected pairs | Local or opt-in isolated workers on Windows and Linux AMD64 |
| browniec test-project PROJECT CASES --policy FILE --run FILE | Check project returns, runtime errors and emitted bytes in a local batch | Windows and Linux AMD64, trusted source and fixtures |
| browniec catalog-hash FILE | Print the canonical SHA-256 digest of a host catalog | One local catalog file, no guest or host execution |
| browniec host-fixture CATALOG TYPED_FILE | Convert typed host replies to the existing replay format | Validates the catalog and fixture, writes JSON to stdout |
| browniec catalog-diff OLD NEW --deny-new-write | Check for newly declared host writes | Windows and Linux AMD64, two local catalog files, no guest or host execution |
| browniec catalog-diff OLD NEW --json | Report canonical hashes and declaration changes | Windows and Linux AMD64, [catalog review](configuration.md#review-host-contract-changes) |
| browniec check --project FILE | Check an explicit source map and its named entry | Windows and Linux AMD64, zero-argument i32 entry, empty requirements |
| browniec run --project FILE [--input FILE or --stdin] | Run the checked named entry | Windows and Linux AMD64, zero-argument i32 entry or one shared-byte parameter with explicit input, empty requirements |
| browniec check --project FILE --catalog FILE --policy FILE --run FILE | Verify a project and its typed host imports | Windows and Linux AMD64, public i32 entry, text or JSON |
| browniec run --project FILE --catalog FILE --policy FILE --run FILE --host-replies FILE [--input FILE or --stdin] | Run a project with typed precomputed host replies | Windows and Linux AMD64, public i32 entry with zero arguments or one shared byte slice, text or JSON |
| browniec run --project FILE --catalog FILE --policy FILE --run FILE --host-adapter ID REVISION EXE | Run a project using an explicitly registered executable | Windows and Linux AMD64, one catalog route, existing project I/O and result formats |
| browniec check --project FILE --policy FILE --run FILE | Verify source, entry and grants under an explicit policy without running guest code | Windows and Linux AMD64, shared-byte i32 entry, text or JSON |
| browniec check --project FILE --policy FILE --run FILE --effective-config --json | Report the selected entry, admitted run limits and grant names after verification | Windows and Linux AMD64, trusted configured projects, stdout `browniec.effective-config/v1` on success |
| browniec run --project FILE --policy FILE --run FILE [--output FILE or --output-text FILE] | Run the checked entry under explicit policy | Windows and Linux AMD64, shared-byte i32 entry, JSON result required, optional binary input and binary or UTF-8 output file |
| browniec check SOURCE --isolated | Compile and verify in an AppContainer/Job worker | Windows, one source file with a zero-argument i32 entry |
| browniec run SOURCE --isolated | Compile, verify and execute in an AppContainer/Job worker | Windows, one source file with a zero-argument i32 entry |
| browniec check --project FILE --isolated | Compile and verify the selected project in an AppContainer/Job worker | Windows, zero-argument i32 entry, empty requirements |
| browniec run --project FILE --isolated | Execute the selected project in an AppContainer/Job worker | Windows, zero-argument i32 entry, empty requirements |
| browniec check --project FILE --isolated --policy FILE --run FILE | Verify the project under explicit policy in a worker | Windows, zero-argument or shared-byte i32 entry |
| browniec run --project FILE --isolated --policy FILE --run FILE [--input FILE or --stdin] [--output FILE or --output-text FILE] | Run under explicit policy and publish a validated result | Windows, JSON, optional binary input and granted binary or UTF-8 output |
| browniec run --project FILE --isolated --policy FILE --run FILE (--input FILE or --stdin) [--output FILE or --output-text FILE] | Run a shared-byte project entry under policy in a seccomp worker | Linux AMD64, JSON, explicit binary input and granted binary or UTF-8 output |
| browniec check --project FILE --catalog FILE --policy FILE --run FILE --isolated | Verify project host imports in the restricted worker | Windows, text or JSON |
| browniec run --project FILE --catalog FILE --policy FILE --run FILE --host-replies FILE --isolated | Execute with explicitly supplied host replies | Windows, text or JSON and optional binary input and granted output |
| browniec run --project FILE --isolation-profile configured-project-replay --catalog FILE --policy FILE --run FILE --host-replies FILE --json-v2 | Replay an explicit fixture in the common isolated worker | Windows and Linux AMD64, JSON and optional binary input and granted output |
| browniec run --project FILE --isolation-profile configured-project-16k --policy FILE --run FILE (--input FILE or --stdin) --json-v2 | Execute a staged byte rule in the common isolated worker | Windows and Linux AMD64, JSON, up to 16 KiB of source and explicit binary input |
| browniec run --project FILE --catalog FILE --policy FILE --run FILE --host-adapter ID REVISION EXE --isolated | Execute a configured isolated project with one parent-side adapter | Windows and Linux AMD64, text or JSON, optional binary input and granted output |
| browniec run --project FILE --catalog FILE --policy FILE --run FILE --host-adapter ID REVISION EXE --isolated | Execute with one registered parent-side process adapter | Windows, text or JSON and optional binary input and granted output |
| browniec inspect SOURCE --ir | Compile/verify and emit bounded private IR diagnostics without executing | Implemented for the same public M1/M2 admission as check; optional --json |
| browniec inspect SOURCE --limits --json | Report consumed and remaining compile capacity without executing | Implemented for the same public M1/M2 admission as check |
| browniec inspect --project-profiles --json | Report selectable trusted project profiles and their source limits | Windows and Linux AMD64 |
| browniec check SOURCE --buffer-output LIMIT [--compile-fuel N] [--entry-input] (--json or --json-v2) | Verify a Buffer entry | Trusted single file, Windows and Linux AMD64 |
| browniec run SOURCE --buffer-output LIMIT [--compile-fuel N] (--json or --json-v2) | Return bounded bytes as Base64, optionally reading a file or stdin | Trusted single file, Windows and Linux AMD64 |
| browniec check --project FILE --buffer-output LIMIT [--compile-fuel N] [--entry-input] (--json or --json-v2) | Verify a public Buffer entry with borrowed byte input | Trusted project, up to four files |
| browniec run --project FILE --buffer-output LIMIT (--input FILE or --stdin) [--compile-fuel N] [--fuel N] (--json or --json-v2) | Return bounded bytes as Base64 | Trusted project, up to four files |
| browniec run --project FILE --isolated --buffer-output LIMIT (--input FILE or --stdin) [--compile-fuel N] [--fuel N] (--json or --json-v2) | Compile and run a Buffer entry in a restricted worker | Linux AMD64, up to four files, empty requirements |
| browniec inspect --capabilities --json | Report CLI mode availability, Buffer limits and ordinary project ceilings | Windows and Linux AMD64 |
| browniec inspect --route -- COMMAND ARGUMENTS | Explain the route or option rejection before acquiring input | Windows and Linux AMD64, JSON |
| browniec worker | Broker-only restricted IPC endpoint | Windows, scalar protocol, no arguments |

The implemented grammar is `browniec check SOURCE [--json|--json-v2]` and
`browniec run SOURCE [--input FILE or --stdin] [--fuel N] [--json|--json-v2]`, `browniec inspect SOURCE --ir [--json]`,
`browniec inspect SOURCE --limits --json`, plus `--version [--json]` and `--help`.
Interactive runs use `browniec run SOURCE --interactive` and the console contract linked above.
Use `browniec console check SOURCE` for compile-only validation with the same
catalog, `browniec console test SOURCE INPUT EXPECTED` to check a scripted run,
or `browniec console run SOURCE [--timeout-ms N]` to play live. Replace SOURCE
with `--project FILE` for a console project. The `--interactive` flag also
works with `browniec run --project FILE`.

`browniec inspect --route -- COMMAND ARGUMENTS` accepts `check`, `run`,
`check-session`, `eval-i32`, `eval-i64`, `test-i32`, `test-i64`, and
`console check|test|run`. It uses the native option parser and reports the
selected route without opening a source, cases file, manifest, policy, input,
output, or adapter. For example:

```sh
browniec inspect --route -- run --project project.json --project-16k --stdin --json-v2
browniec inspect --route -- eval-i64 rule.brc 9007199254740993 --isolated
browniec inspect --route -- test-i64 rule.brc cases.csv --fuel 12000 --isolated
```

Stdout contains one `browniec.route/v1` JSON object regardless of the nested
command's output format. An accepted route has exit code 0 and reports the
platform, command, route, source kind, selected profiles, and source file and
byte ceilings. Project configuration can impose smaller limits. A rejected
route reports an error kind and a reason with exit code 2 for invalid syntax
or configuration options and 4 for an unavailable platform route. An error
tied to a single argument gives its one-based position after the command.
Errors concerning the whole command use JSON `null`. Acceptance confirms
the command's options. Scalar preflight checks option syntax, declared Fuel,
and the signed input to an eval command. Trusted evals report `evaluate`,
local scalar batches report `scalar-test`, and isolated i64 eval and batches report
`windows-scalar-worker` or `linux-scalar-worker`. The plain `--isolated` flag
is recorded as `"legacy"` in `isolation_profile`. File access, CSV contents
and batch Fuel validation, grant checks, and execution happen when the
command itself runs.

`browniec inspect --release --json` reports `browniec.release/v1` without
reading a project or running guest code. It includes the package version,
the same platform capabilities and project limits as the existing inspect
reports, the supported console commands, and the ABI revision of the
separately packaged trusted-host C SDK.
Release identity checks compare the compiled version declaration in
`src/cli_release.fy` with `fairy.toml`.

`browniec inspect --release --json-v2` reports `browniec.release/v2`.
It carries the same release fields and adds `package` and
`verified_runtimes`. The package records its ID, target, and sorted public
command names. Use the existing `capabilities` and `project_profiles` fields
for platform-specific options and input limits. `verified_runtimes` lists
tested environments. It makes no claim about a minimum supported OS version.
The query reports the CLI's package and the separate SDK's ABI revision
without inspecting an SDK installation.

Scalar evaluation uses `browniec eval-i32 SOURCE N [--isolated] [--fuel N] [--json|--json-v2]`.
Batch tests use `browniec test-i32 SOURCE CASES [--fuel N] [--json]`. Use 1–1,000
lines of `input,expected`, with signed decimal i32 values, no header and no blank
lines. Each row may use up to 32 bytes plus an LF or CRLF terminator. The
final terminator is optional. The case file is limited to 34,000 bytes.
The CLI validates the whole case file before compiling. Each row gets a fresh
VM and the same Fuel allowance as a single evaluation. The sum of the
row allowances must be at most 16,000,000. Text mode stops at the first mismatch.
[JSON mode](output-and-exit-codes.md#scalar-batch-json) collects mismatches
in input order. Both modes stop on a guest failure.

On Windows and Linux AMD64, check and run also accept `--project FILE` in place of `SOURCE`.
Fuel defaults to 256 and accepts 0..16000000; duplicate/unknown options are errors.

```sh
browniec run --project project.json --isolation-profile configured-project \
  --policy policy.json --run run.json --stdin --json-v2
```

This profile uses the same configured project worker on both platforms.
Provide explicit byte input through `--input FILE` or `--stdin`, and select a
JSON result format. The worker uses AppContainer on Windows and a
resource-limited seccomp child on Linux. Project requirements, policy grants
and entry binding use the same broker checks on both platforms. The broker
publishes output only after a successful worker exit and a validated result;
`--output` and `--output-text` keep their existing grant and sink rules.
The profile accepts only the configured project limits (16 sources and
4,096 bytes at most) and uses the manifest's entry. Existing `--isolated`
commands and catalog-backed execution keep their own options and profiles.

```sh
browniec run --project project.json --isolation-profile configured-project-replay \
  --policy policy.json --run run.json --catalog catalog.json \
  --host-replies replies.json --json-v2
```

`configured-project-replay` adds catalog-backed replay to the common
Windows and Linux AMD64 isolation route. The parent validates the fixture
against the catalog, checks declarations and grants, and matches each
worker call to a precomputed reply. The worker receives the typed reply
through its bounded host frame. File and stdin input are optional, and the
normal output grant and sink rules apply. A failed run, including a missing
match, leaves the output destination untouched. Select this profile with
`--host-replies`, a catalog, policy, run configuration and a JSON result
format. Its source limits are the same as `configured-project`.

```sh
browniec run --project project.json --isolation-profile configured-project-16k \
  --policy policy.json --run run.json --input payload.bin --json-v2
```

`configured-project-16k` uses AppContainer/Job on Windows AMD64 and a
resource-limited seccomp child on Linux AMD64. It accepts up to 16 UTF-8
members, up to 4,096 bytes in one member and 16,384 bytes in total. A smaller
policy source or module limit takes precedence. The public entry takes one
`ref u8[] data` parameter and returns `i32`. Supply `--input FILE` or `--stdin`,
including an explicit empty input if the entry accepts it. Each module uses
the staged byte-rule grammar with one public function, at most one import,
bounded scalar arithmetic, and qualified zero-argument calls in terminal
returns. The manifest requirements and the run requirements and grants must
be empty. Catalogs, adapters, output sinks, legacy isolation and other source
profile flags are usage errors in this mode.

The parent snapshots anchored files and the worker verifies their module
identities before beginning staged compilation. Compile Fuel, the compile
deadline, Engine storage limits, the native worker's memory cap and the
4 MiB transport quota still apply. `inspect --route` reports project profile
`isolated-16k` and the separate isolation selector.

Ordinary check and run support `--project-32` on both platforms. For example,
`browniec run --project project.json --project-32` accepts up to 32 sources.
The default loader ceiling is 16, and both profiles accept up to 4096 total
source bytes. The option supports `--entry-input`, `--source-manifest`, file
input and stdin in the commands that already accept them. Configured,
catalog-backed and isolated projects continue to use their existing profiles.

`browniec check --project project.json --project-16k` and the corresponding
`run` command accept up to 16 sources totaling 16,384 UTF-8 bytes on Windows
and Linux AMD64. Use this opt-in profile with trusted local source and an
empty `requires` list. It accepts `--entry-input`, `--source-manifest`, file
input and stdin under the ordinary command rules. It cannot be combined with
`--project-32`, configured authority, a host catalog or adapter, output
publication, or an isolated worker. Other compiler and VM limits still apply.

Run `browniec inspect --project-profiles --json` to see the profiles available
for ordinary trusted project check and run before supplying any files. The
single `browniec.project-profiles/v1` stdout object lists each profile's
`id`, selection `option` (JSON `null` for the default), `source_files` and
`total_source_bytes`. Configured and isolated commands retain their separate
contracts.

`browniec inspect --capabilities --json` takes no source or project and emits
one `browniec.capabilities/v1` object on stdout. `project.manifest_sources`
is the project format limit. `project.ordinary_sources` and
`project.ordinary_source_bytes` are the ordinary loader's source count and
total byte ceilings. `byte_input` reports availability of file and stdin input
by mode. `output` reports configured project file output and its grant
requirement. `host` reports reply fixtures and the platform's process adapter
availability. Linux reports process adapter support for trusted configured
projects, and Windows also supports a single source. `isolation` shows
support for `--isolated` and its input modes. `isolation.eval_i32`,
`isolation.eval_i64` and `isolation.test_i64` are available on both platforms.
`isolation.test_i32` is false.
`isolation.unavailable_reason` is `null` on both platforms. On Linux the
ordinary single-source route accepts `--input` or `--stdin`. Configured
project isolation accepts the same explicit input with `--policy` and
`--run`. See the [Linux worker contract](configuration.md#linux-amd64-input-worker).
The capability object includes `buffer_output` from v0.55.0 and
`project_buffer_output` from v0.59.0. Projects share the single-file
input, output, storage and compile limits. Both release reports carry
these members under `capabilities`, and the CLI archive records them under `features.capabilities` in `BUILD-INFO.json`.

```json
{
  "buffer_output": {
    "check": true, "run": true, "scope": "trusted-single-file",
    "option": "--buffer-output", "max_source_bytes": 4096,
    "max_input_bytes": 65536, "max_output_bytes": 65536,
    "max_storage_bytes": 1048576,
    "max_compile_fuel": 100000000, "max_compile_types": 64,
    "max_compile_depth": 128, "max_compile_working_bytes": 67108864,
    "compile_deadline_ms": 2000
  },
  "project_buffer_output": {
    "check": true, "run": true, "scope": "trusted-project",
    "input_required": true, "max_source_files": 4, "max_source_bytes": 4096,
    "isolated_run": true
  }
}
```

The example shows Linux AMD64. From v0.60.0, check
`project_buffer_output.isolated_run` separately from local support.
It is false on Windows. A successful isolated route probe returns
`linux-buffer-worker`. The probe does not start the worker.

The five compile limits were added in v0.57.0. Check for `max_compile_fuel`
before passing `--compile-fuel`. Read the flag for the requested command. An absent member means support
is unknown, including on v0.52–v0.54. Use `inspect --route -- check sample.brc
--buffer-output 0 --json-v2` to probe an older CLI without opening the file.
The output limit is inclusive from zero. Storage covers accounted values
including the publication copy. See [Buffer results](configuration.md#bounded-buffer-result).

The report describes the current CLI build's supported modes. A check or run
still verifies its source, supplied policy, grants, and runtime prerequisites.
Unconfigured run grants no guest host capability. SOURCE selects one local disk file with a
4096-byte UTF-8 source limit. The public language supports six scalar types,
fixed scalar arrays, nominal scalar/nested records, aggregate parameters/results,
shared/exclusive scalar slices, inline whole/ranged/temporary CALL borrows and
array/view UTF-8 checks. Exact grammar and limits remain narrower than the target
profile; the [complete audit](../product/04-remaining-work.md) lists every gap.

Version JSON reports incremental flags alongside the existing scalar/array/struct
profile identifiers. `core: true` advertises only the experimental native CLI.
The [retained reference profile](../engineering/public-program.md) admits immutable
byte/text literals, explicit text::bytes/equality and shared byte parameters/results.
General mutable/non-byte/Buffer/input results and host-visible reference tickets
remain unavailable.
[Configured project runs](configuration.md#configured-project-output) support
output emission, compile/run deadlines and console cancellation during execution. [Single-source host checks](configuration.md#single-source-host-check)
load an explicit catalog. [Single-source host runs](configuration.md#single-source-host-execution)
add precomputed replies, run deadlines and console cancellation. [Project host runs](configuration.md#project-host-execution)
apply the same reply contract to an anchored multi-module project.
[Process adapters](configuration.md#process-adapters) can supply
replies for one explicitly selected import in either run mode. General Buffer
delivery remains pending. Windows isolation supports [single files](configuration.md#restricted-single-file-execution)
and [projects](configuration.md#restricted-project-execution) with the documented configuration options.
Ordinary check/run use zero-argument i32
`main`. The separate eval-i32 command selects a single-i32 `evaluate` entry.
With explicit guest input, `run SOURCE` selects the public shared-byte `main`
entry in `module main`. On Linux, ordinary source and project input runs use a
trusted child process. See [Linux worker behavior](configuration.md#linux-amd64-input-worker).

### Signed 64-bit rules

Use a single source of at most 4 KiB with
`module main; fn i64 evaluate(i64 x) { return x; }`. The rule supports up to
eight immutable scalar locals, checked flat arithmetic, and one terminal
conditional. It admits no imports or host calls.

- `browniec eval-i64 SOURCE N [--isolated] [--fuel N] [--json|--json-v2]` accepts the full
  signed 64-bit decimal range. Text output writes `return_i64=N` to stderr.
  Both JSON flags select `browniec.scalar-result/v1`. A completed evaluation
  puts the exact decimal value in the string `return_i64`. An error carries
  a null result and a diagnostic kind and location.
- `browniec test-i64 SOURCE CASES [--fuel N] [--isolated]` accepts 1–1,000
  unquoted `input,expected` pairs with LF or CRLF lines. The default batch
  verifies the rule once and starts a fresh local invocation per row. With
  `--isolated`, the command reads the source once and sends that snapshot to
  a fresh scalar worker for each row. Each worker compiles the rule and
  finishes and is reaped before the next row. Worker deadlines apply per
  invocation. The batch validates all CSV rows and its total Fuel budget
  before reading the source. It stops at the first failure or mismatch. A
  mismatch returns 1 and reports the row, expected value and actual value.
  Isolated worker failures report the failing row and the corresponding
  scalar diagnostic, including a source byte offset when one is available.

### Evaluate an i64 project

Use `browniec eval-i64 --project FILE N [--fuel N] [--json|--json-v2]`.
`FILE` is a `brownie.project/0.3` manifest. Its `entry` names a public
`i64(i64)` function. Source member paths are relative to the manifest and
are read through the rooted project loader. Leave `requires` empty.

The staged C SDK v4 scalar profile bounds the project to four source files of
4,096 bytes each (16,384 total). Each module has one public function and may
have one private helper. Each function uses one i64 argument and returns i64.
One import per module, bounded scalar locals, checked arithmetic, a terminal
conditional and tail-position source returns that call a helper are admitted.
The call graph must be acyclic and can span up to eight guest frames.

The JSON and text result formats are shared with single-file evaluation.
Source locations on project errors include the member's relative path and
file-local byte offset. Compilation uses its own bounded work budget.
`--fuel` controls guest execution. The project command is for trusted local
source and rejects `--isolated`. Use
`browniec inspect --route -- eval-i64 --project FILE N` to check the route and
its source limits without opening files.

The 64-bit commands use the ordinary Fuel default and ceiling. Batch
admission also applies the existing total Fuel ceiling across all rows.

## Configured project tests

Run `browniec test-project PROJECT CASES --policy POLICY --run RUN` against a
configured project. Supply `--catalog CATALOG --host-replies RESPONSES` together
for a catalog-backed project. The normal policy, run configuration, project
loader and catalog hash checks apply. The command runs locally and uses
recorded replies for host calls.

`CASES` is a UTF-8 file of 1–64 tab-separated rows with a 65,536-byte maximum.
Use LF or CRLF, with no header or blank rows. Each row starts with `none`,
`file:PATH`, or `stdin`. Relative payload paths use the invoking directory as
their base. Only one row may consume stdin. The remaining two required
fields are `return` and a signed decimal i32, or `error` and the diagnostic
kind used by the CLI. A `return` row can add one field of lowercase hex bytes
to compare exact emitted output. An omitted field skips output comparison.
An empty field expects zero bytes.

For example, these rows use tabs between fields.

```text
file:payload.bin	return	77	00ff
stdin	return	77
file:empty.bin	error	bounds
```

`--cases-v2` selects the JSON form, with the same file and case limits.
Provide exactly one of `expect_return` (i32) and `expect_error` (CLI
diagnostic kind). `output_hex` is optional on a return case. A
catalog-backed case can name its own `host_replies` file or use the
batch-level `--host-replies` default. Relative payload and fixture paths
use the invoking directory. Each case runs with a fresh Instance using
the same compiled Program and policy. An unexpected replay miss includes
the case index, import ID and first differing argument of the closest
fixture row when the request can be decoded. The closest row shares the
longest matching argument prefix.

```json
{
  "schema": "brownie.test-project/2",
  "cases": [
    {"input": "none", "expect_return": 77, "host_replies": "basic.json"},
    {"input": "none", "expect_return": 78, "host_replies": "sample.json"}
  ]
}
```

Use [typed fixture authoring](configuration.md#author-typed-host-replies)
to generate the per-case replay files. The original TSV entry point continues
to use the batch-level reply file.

The command validates all rows, compiles once and uses a fresh instance with
the configured limits for each row. It reports the first mismatch with its
1-based row and, for byte output, the first differing byte offset starting at
zero. Input acquisition, compilation and setup failures use the existing
CLI error exit codes. A mismatch exits 1, and a passing batch exits 0 and
reports the number of cases on stderr. Guest output stays in memory for
comparison.

Add `--isolated` on Windows or Linux AMD64 to run each case in a new deployment
worker, using `configured-project` for byte input or `configured-project-replay`
for a catalog and recorded replies. The byte route requires `file:PATH` or
`stdin`; an empty file can represent zero bytes. The replay route also accepts
`none`. Both routes accept TSV and `--cases-v2`. The parent snapshots project
source once and reuses the encoded manifest, policy, run configuration,
catalog and source bytes within that batch. Each new worker receives a complete
request and compiles the snapshot under the policy for its case. A failed
comparison includes the worker's source location when provided.
The worker's startup, idle and session limits apply to each case. The batch
stops after the first mismatch, transport failure or cancellation and does not
publish guest output. Isolation uses recorded replies only.

With `--isolated --reuse-worker`, the parent starts one worker for the
batch. The worker compiles the fixed source, policy, run configuration and
catalog once. Each row prepares a fresh Instance with its own input, Fuel
and recorded replies. The parent compares a row before it opens the next
input or fixture. The batch uses one worker session and transport allowance.
This opt-in profile admits inputs and captured outputs up to 4,096 bytes
per row, subject to the configured limits. Catalog-backed reuse accepts
recorded replies. External process adapters use their existing routes.

### Test reports

Add `--report-json` to `test-project --isolated` to write newline-delimited JSON to
stdout instead of the text report. This works with the TSV and JSON case
formats and still stops at the first failure. Each record has schema
`browniec.test-project-report/v1`. A successful batch ends with a record
containing `passed`, the number of completed cases.

Case records have a 1-based `row`, a `stage`, `exit_code`, `error`, and
`location`. A passing case uses stage `pass` and has null error and location.
Failure stages are `cases`, `prepare`, `fixture`, `input`, `worker`, `compile`,
`result`, and `output`. A failure before a case has `row: null`. A located
worker error includes the source index and start and end byte offsets, or
an instruction index when available. An output mismatch adds `output_byte`.
The report carries diagnostic kinds and positions. Guest output and fixture
payloads stay in memory for comparison. CLI usage errors still use stderr.

Use `--report-json-v2` with either ordinary or isolated `test-project` for the
shared `browniec.test-project-report/v2` schema. The report format is independent
of `--cases-v2`. The two report flags are mutually exclusive. Records keep the
same row numbering, location fields and output mismatch offset as v1. A
compared result adds `observed`, containing `return_i32` and `error`; one is null.
This includes cases that pass by matching an expected runtime error. An
unexpected runtime error uses stage `run` and exit 1 when it is a comparison
failure. Worker transport failures use `worker`. A trusted cleanup failure uses
`cleanup`. Trusted compilation happens before the first row, so its failure
uses `row: null`; with isolation the worker compiles within its row. When no
other failure was reported, success ends in a `passed` record. Guest output and
fixture payloads are excluded from both reports.

Add `--batch-metrics` with `--isolated --report-json-v2` to write one JSON
record on standard error. Its schema is `browniec.test-project-batch-metrics/v1`.
The record gives the mode (`per_row` or `reused`), `worker_starts`,
`compiles_observed`, and `failure_stage` (null on success). A compile is counted
after the parent sees a worker result confirming it or receives the reused
worker's first row request. If a worker stops before acknowledging compilation,
the count can understate the compilations it started. The row and summary records
on standard output stay the same.

For phase timings in v0.61.0, replace `--batch-metrics` with
`--batch-timings` and include `--isolated --reuse-worker --report-json-v2`.
The single stderr record uses `browniec.test-project-batch-timings/v1`.
It includes the same counts and failure stage plus these parent clock
durations in 100 ns ticks.

| Field | Interval |
| --- | --- |
| `start_pack_ticks` | Encode the project start request |
| `startup_compile_ticks` | Invoke the broker through the first request for a row, including worker startup and compilation |
| `input_pack_ticks` | Sum of successful input reads and reply packing, including stdin waits |
| `row_roundtrip_ticks` | Sum from a prepared row reply to the next row request, including IPC, execution and any host callbacks |

Only finished intervals contribute. A failed compile can leave the startup
interval at zero. The fields exclude parent result checks and reporting,
so their sum is not total elapsed time. The ordinary metrics schema stays
unchanged.

To compare 1, 16, and 64 rows with local p50 and p95 timings, use
`tools/bench-cli-workflows.py --isolated-project-batches` with the locally built
executable. Use `--windows-rss` for the parent process peak working set on
Windows or `--linux-rss` with GNU time on Linux. Use `--reuse-only` to
skip per-row worker launches, `--batch-input-bytes N` to vary input from
2 to 4,096 bytes and `--batch-timings` for phase summaries in nanoseconds.

## Execution rules

check and run read bounded source snapshots and invoke the native Brownie frontend
directly. Neither may launch Go, MSVC, a C compiler, or another compiler child.
Worker mode reads framed IPC on inherited pipes after verifying AppContainer and
Job membership. It takes no arguments and rejects direct invocations.

Project members are explicit, root-relative paths. Glob expansion, ambient
policy/catalog lookup, absolute or parent member paths, alternate streams, device
names, duplicate canonical paths, and
case collisions are rejected. On Windows, the explicitly selected manifest and
its members are read through the same directory anchor. Linux anchors member
reads at the manifest's directory and rejects symlinks and multiple links to a
member. See the
[project configuration contract](configuration.md#project-selection).

## Failure and compatibility

Cancellation/publication below describe the target lifecycle; current availability
is stated above and in the [output contract](output-and-exit-codes.md).

Cancellation closes publication immediately. Preparation failure for isolated mode
must reject rather than fall back to an unrestricted process. External effects are
not replayed automatically. Guest i32 return data is separate from CLI exit status.

Changing command grammar, path resolution, output framing, exit codes, or delivery
availability requires updates to configuration.md, output-and-exit-codes.md, and
compatible consumer evidence.

Version JSON exposes `fuel_default` and `fuel_limit` from the same schedule as argument
validation. Existing lower budgets remain valid. See the
[public cost/limit contract](../engineering/public-fuel-limits.md) for the exact
price formulas, full-arity CALL rationale and verification scope.

IR inspection is read-only diagnostic output, not reloadable bytecode. It exposes
no new source/capability admission. See [the exact contract](../engineering/inspect-ir.md)
for output bounds, fields, source limits and verified Windows cases.

## Trusted project check session

`browniec check-session --project FILE [--cache-entries 1..4]` reads UTF-8 JSON
Lines from stdin and flushes one JSON response to stdout per request. EOF ends
the session successfully. Run this command with trusted local projects and
inputs. The manifest path is fixed at startup and each request uses the same
project loader as one-shot `check` with the selected profile.
`browniec inspect --route -- check-session --project FILE` validates the
invocation, including the optional cache flag, without opening the project
or reading stdin. It reports the `check-session` route and the limits of the
default request profile. Each session request can select another profile.

Each line is an object of at most 256 bytes before the line ending. `{}`
selects the ordinary profile. Optional `profile` values are `"ordinary"`,
`"expanded"`, and `"trusted-16k"`. The optional boolean `entry_input`
selects the same entry signature as one-shot `check --entry-input`. Unknown
or duplicate fields, invalid JSON, and overlong lines return a usage result.
A project failure also returns a response and the next line is still accepted.

Responses use `browniec.check-session/v1` with `exit_code`, the ordinary
`browniec.result/v2` check object in `result`, and `cache`. A `hit` reuses
a retained check result from this process. A `miss` checks a freshly loaded
snapshot. A `bypass` reports request or acquisition failure. A hit requires the
same profile, entry mode, manifest binding, and exact ordered member paths and
bytes. Each valid request reopens the manifest and source members. A failed
acquisition clears the cache. The default retains only the most recent result.
`--cache-entries N` retains up to `N` results and at most 64 KiB of owned
manifest and wide-source buffer capacity in total, in addition to the fixed
storage for the snapshot records. On either limit, the oldest inserted result
is evicted first. Deterministic check errors can be reused. Cache state is
private to the session and never written to disk.

Add `--policy FILE --run FILE` to select the configured
`browniec.check-session/v2` protocol. Each request is the empty object
`{}`. Its result uses the same configured project check as
`check --project FILE --policy FILE --run FILE --json-v2`. Route inspection
reports `check-session-configured` without opening the files. The policy
sets the effective source limits.

Every request opens and validates the manifest and configuration files,
checks authority and the entry, then acquires the members. A hit requires
identical manifest, policy, run configuration and ordered source bytes.
Configured entries share the same four-entry and 64 KiB limits, including
the configuration bytes retained for comparison. Successful checks can
be cached. Failures while compiling are reported on a miss, and an
acquisition or authority failure bypasses and clears the cache.
The session checks source only. It reads neither entry payloads nor host
fixtures and never runs a guest or adapter.
