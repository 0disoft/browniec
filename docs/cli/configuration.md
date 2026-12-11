# CLI Configuration

- Status: Windows and Linux AMD64 support explicit source, project, binary input, policy and run files.
- Default host capability: deny

## Explicit inputs

The proposed CLI obtains configuration only from command flags and explicitly named
project, run, policy, catalog, source, and input files. It does not discover project
files, policies, catalogs, or credentials by walking from the source directory.

The trusted policy is a ceiling. A project or run may narrow its limits and grants
but cannot raise the ceiling. Declared requirements do not grant capability. The
accepted relation is reachable requirements within declared requirements within
run grants within the policy ceiling.

## Precedence

Policy supplies hard ceilings and default-deny host behavior. The explicit project
supplies source identity and entry selection. Run configuration and flags supply a
bounded restriction for one invocation. A requested grant that is absent or exceeds
the ceiling fails; it is never silently dropped or expanded.

Missing required values fail. Empty values are invalid unless a documented field
allows empty bytes. Unknown fields, duplicate keys, invalid UTF-8, excess depth,
excess bytes, and values outside schema bounds are rejected during bounded input.

For check, run and eval-i32, choose a single output format. Text is the default,
`--json` selects result v1, and `--json-v2` selects result v2.

The positional input to eval-i32 is a signed decimal integer from
-2147483648 to 2147483647. Invalid input is rejected before the source is opened.
It uses the same Fuel option and defaults as run.

## Bounded Buffer result

`check SOURCE --buffer-output LIMIT [--compile-fuel N] [--entry-input] (--json|--json-v2)`
verifies a trusted local single-file program with a `Buffer` return.
`run SOURCE --buffer-output LIMIT [--compile-fuel N] (--json|--json-v2)` runs it. Use
`fn Buffer main()` for a zero-argument entry or `fn Buffer main(ref u8[] input)`
with `--input FILE` or `--stdin`. The check flag `--entry-input` validates
the borrowed-input signature without reading input.

Since v0.59.0, replace `SOURCE` with `--project FILE` for a trusted local
manifest with an empty `requires` list. Its named public entry must have
the signature `pub fn Buffer encode(ref u8[] payload)`, with the function
name chosen by the manifest. Project checks infer the input requirement.
Runs require `--input FILE` or `--stdin`, even for an empty payload.
The project may contain up to four files totaling 4,096 source bytes.
Compilation charges module binding and verification to the same budget
before reading the payload.

`LIMIT` is a decimal byte count from 0 to 65,536. Source is limited to
4,096 bytes, input and each guest Buffer to 65,536 bytes, and accounted value
storage to 1 MiB per invocation. The tagged VM includes the publication copy
in quota and Fuel checks. Use `--fuel 16000000` for the packet example.
The selector rejects expanded project profiles, interactive, policy and host options
before opening the source. [Result format](output-and-exit-codes.md#bounded-buffer-results)

```sh
browniec check examples/packet-frame.brc --buffer-output 65536 --entry-input --json
browniec run examples/packet-frame.brc --buffer-output 65536 --stdin --fuel 16000000 --json
browniec check --project examples/projects/packet-frame/project.json --buffer-output 0 --json-v2
printf abc | browniec run --project examples/projects/packet-frame/project.json --buffer-output 7 --stdin --fuel 16000000 --json-v2
```

On Linux AMD64 since v0.60.0, use `--isolated` with a project run to
compile, verify and execute the same entry in a restricted worker.
The parent captures the manifest, sources and bounded input before
starting the worker. This consumes stdin even if compilation fails.
Only a validated completion from a successfully exited worker can publish
output. An unavailable worker fails with exit 4. No local retry occurs.
The worker has a 256 MiB address space ceiling and a five-second session
limit. The four-file and byte limits above still apply. This option does
not extend to Buffer checks, individual source files or host calls.

```sh
printf abc | browniec run --project examples/projects/packet-frame/project.json --isolated --buffer-output 7 --stdin --fuel 16000000 --json-v2
```

Starting with v0.57.0, both commands accept `--compile-fuel N` with
`--buffer-output`. The default and maximum are 100,000,000 units. Zero
selects an empty budget. A single balance covers source bytes, signature
scanning, lowering, type counting, verification and Program retention.
Execution uses its own `--fuel` balance. Compile Fuel exhaustion reports
`compile_limit` (exit 3). Local runs compile before reading file or stdin payloads.
The compiler also applies a depth ceiling of 128, 64 distinct types,
64 MiB of metered lowering workspace and a 2,000 ms cooperative deadline.
Workspace exhaustion and expiry report `memory_limit` and `deadline`
respectively (exit 5). These failures omit `output_b64`.

The example puts the four bytes `42 43 00 01` before the input. For an empty
input stream the Base64 output is `QkMAAQ==`. A framing rule can reserve or
append with the existing `Result<usize,AllocError>` operations and choose
how to handle allocator errors.

## Paths and secrets

Policy, catalog, and source paths require explicit selection. Path traversal,
absolute or UNC project members, alternate data streams, device names, and filesystem
case collisions are rejected by design. Configuration must not contain credentials;
host adapters own their external authorization.

## Effective configuration

Diagnostics may report selected source names, limits, and policy identities. They
must not expose secret values or unrelated file contents. A future effective-config
output is diagnostic only and does not authorize execution.

SOURCE selects one UTF-8 code file up to 4,096 bytes with a zero-argument
i32 `main`. Run-only `--fuel` defaults to 256 and accepts 0..16000000.
Effective-config reporting remains pending.

Configured project runs enforce
compile and execution deadlines and support console cancellation while executing. See the
[complete remaining-work audit](../product/04-remaining-work.md) before treating any
target configuration field or reference-package schema as accepted by this CLI.
The Windows broker's scalar `worker` endpoint takes no command-line arguments.
Its source snapshot, operation and Fuel arrive over the inherited protocol pipes.

Version JSON exposes `fuel_default` and `fuel_limit` from the same schedule as argument
validation. Existing lower budgets remain valid. See the
[public cost/limit contract](../engineering/public-fuel-limits.md) for the exact
price formulas, full-arity CALL rationale and verification scope.

The [retained public path](../engineering/public-program.md) admits byte/text and
shared-byte result source with its canonical Fuel schedule. Native [source
snapshots](../engineering/module-sources.md) now own explicit identities and original
bytes.

The [native project input primitives](../engineering/project-input.md) now supply
bounded JSON tokens and canonical spelling checks. The [typed native project format](project-format.md) now admits a complete owning
source map, entry and declared requirements.

## Restricted single-file execution

On Windows, use an AppContainer/Job worker to check or run a single source
file with a zero-argument i32 entry. Supported profiles cover scalars, fixed
arrays, plain records and retained byte/text views:

    browniec check SOURCE --isolated --json-v2
    browniec run SOURCE --isolated --fuel 256 --json

The parent snapshots up to 4096 bytes from an explicit regular local NTFS file.
The worker compiles and verifies the snapshot. Run also executes it with the
selected Fuel. Text, JSON v1 and JSON v2 preserve the ordinary result contract,
including the selected profile and its Fuel costs. File or stdin input and
host or policy combinations are unavailable here.

On Windows and Linux AMD64, use `browniec eval-i32 SOURCE N --isolated` for a
pure i32 rule or `browniec eval-i64 SOURCE N --isolated` for a pure i64 rule.
The parent snapshots the source and starts the native worker. The broker
publishes only after a validated result, clean EOF, process exit and cleanup.
The same result formats and Fuel controls apply as in ordinary evaluation.
Linux uses a resource-limited seccomp worker with a five-second wall limit.
An isolation setup failure returns exit 4. Discover each scalar route in
`inspect --capabilities --json` under `isolation`. The version JSON field
`restricted_scalar` continues to describe Windows single-file check/run isolation.

## Restricted project execution

On Windows, a project with an explicit zero-argument i32 entry and an empty
requirements list can run in a managed AppContainer/Job worker:

    browniec check --project FILE --isolated --json-v2
    browniec run --project FILE --isolated --fuel 256 --json

The parent anchors the manifest and member reads at the selected directory.
The worker compiles the snapshots and returns source-local diagnostics.
Text, JSON v1 and JSON v2 use the ordinary project result contract. The worker
uses the selected Fuel when running. If worker setup fails, the command
returns exit 4.

A project can also supply explicit policy and run files:

    browniec check --project FILE --isolated --policy POLICY --run RUN --json-v2
    browniec run --project FILE --isolated --policy POLICY --run RUN --input INPUT --json

Configured runs require JSON and take Fuel from the run file. Use a binary file
or redirected stdin for an entry with a shared-byte parameter. A pipe must send
EOF within the run file's deadline for the input phase. Timeout or cancellation
during input ends the command before the worker starts. The worker applies the
policy and run configuration and can emit bytes when explicitly granted the
output capability. Successful output is included as Base64 in the JSON result
unless a file sink is selected. Use `--output FILE` for raw bytes or
`--output-text FILE` to require valid UTF-8. The parent publishes the sealed
file after accepting the result and reaping the worker. An existing destination
is preserved.

For a larger input-only project, select `--isolation-profile configured-project-16k`
instead of `--isolated`. It uses the same policy and run files and requires
explicit byte input and a JSON result. Keep the manifest requirements and run
requirements and grants empty. The source ceiling is 16 KiB across at most 16
members, with at most 4 KiB per member. The worker uses the staged byte-rule
grammar and honors any narrower policy limits. See the
[command contract](command-contract.md#surface-and-availability) for the route and
source profile names.

For projects with host imports, add `--catalog FILE` to select an explicit
catalog. A run additionally selects `--host-replies FILE` or registers
executables with `--host-adapter ID REVISION EXE`. Isolated project runs
accept repeated registrations with distinct import IDs. The parent checks
the project requirements against the run configuration before opening members and checks adapter
grants before dispatch. The selected adapter executable runs in a separate
Job in the trusted parent context. It owns any external effects it performs.

## Single-source host check

`check SOURCE --catalog FILE --policy FILE --run FILE` compiles
and verifies the host dialect for the `main::main` entry. It accepts text and
both JSON output formats. All three configuration paths must be given explicitly.
Policy and run files are read first, followed by a catalog of up to 16 KiB using
`brownie.catalog/1`. The Engine binds the retained Program to the SHA-256 digest
of the parsed catalog. Each referenced capability must be declared by the run,
granted to it, and allowed by policy. The check releases the Program without
creating an Instance or invoking an adapter.

The current host compiler enforces its native dialect bounds and the policy's
source byte, lexical token (excluding EOF), function, instruction, per-function
register and compile deadline limits. The token limit is checked during catalog
binding before signature and body lowering. Function, instruction and register
limits are checked before Program retention. Full compile work accounting remains pending. See the
[host compiler contract](../engineering/host-exchange.md#scalar-host-calls-from-source).

## Single-source host execution

Run trusted local source with explicit policy, run, catalog and reply files.

    browniec run SOURCE --catalog CATALOG --policy POLICY --run RUN --host-replies REPLIES --json

This mode uses the catalog-backed `main::main` entry and the run file's Fuel,
memory, host quotas and deadline. It also accepts text and JSON v2. The source
input flags and `--fuel` are unavailable in this mode. Console interruption
cancels the owning Instance at a runtime checkpoint.

The reply file is one UTF-8 JSON object with schema `brownie.host-replies/1`,
`catalog_sha256` (the 64 lowercase hexadecimal digits of the [canonical catalog
digest](../engineering/host-catalog.md#exact-canonical-identity)) and a
`replies` array. Each row contains exactly four fields:

| Field | Value |
| --- | --- |
| `import_id` | Numeric import ID in the selected catalog |
| `request_hex` | Complete typed request encoded as lowercase hexadecimal |
| `kind` | `0` for success, `1` for the guest's `u32` error arm, `2` for a fatal reply |
| `reply_hex` | Typed reply encoded as lowercase hexadecimal, empty for kind `2` |

For an import with ID 0 that takes i32 41 and returns i32 42, a row is
`{"import_id":0,"request_hex":"0100030000000400000029000000","kind":0,"reply_hex":"03000000040000002a000000"}`.
See the [typed wire format](../engineering/host-wire.md) for the field encoding.
The file fits in 65,536 bytes and at most 64 rows. Each wire message fits in 4,096
bytes. Hex strings use literal ASCII digits without escapes. Duplicate
`(import_id, request_hex)` pairs, invalid typed payloads and digest mismatches
fail before execution. Missing matches fail at the suspended request. A later
guest call with the same exact request can use the same row. Only an explicit
file supplies replies, and policy still controls whether the guest may call the
import. This adapter serves precomputed data from memory and causes no external
I/O when the guest calls an import.

Windows development and /O2 passed the CLI contract. It checks return values
77 and -7, text and both JSON formats, exact-match rejection, malformed and
duplicate rows, catalog binding, authority and Fuel. The owning Engine
regression passed both profiles with zero live SDK allocations after teardown.

## Author typed host replies

```sh
browniec host-fixture catalog.json typed-replies.json > replies.json
```

The command reads a `brownie.host-replies.typed/1` object and writes a
validated `brownie.host-replies/1` fixture with the canonical catalog digest.
Parameter types and the success result type come from the catalog's import
ID. Use JSON booleans, decimal integers in the declared type's range, and
arrays of integers from 0 to 255 for byte arguments and Buffer replies.
For `usize`, the converter reads the full unsigned 64-bit decimal value.
Each reply uses one arm: `ok` with a typed value, `err` with a `u32`, or
`fatal` with `true`. Requests with no parameters use an empty array.

```json
{
  "schema": "brownie.host-replies.typed/1",
  "replies": [
    {"import_id": 0, "request": [41], "reply": {"ok": 42}}
  ]
}
```

The input and generated fixture each fit in 65,536 bytes. The typed input
also has an 8,192-token JSON parser limit. The generated
file uses the usual 64-row and 4,096-byte message limits and is accepted by
`--host-replies` in a run or a project test.

<a id="windows-process-adapters"></a>

## Process adapters

Select each trusted adapter executable by its catalog import and revision.
A source or trusted project run accepts one registration:

    browniec run SOURCE --catalog CATALOG --policy POLICY --run RUN --host-adapter ID REVISION EXE --json
    browniec run --project FILE --catalog CATALOG --policy POLICY --run RUN --host-adapter ID REVISION EXE --json

On Windows and Linux AMD64, an isolated project run accepts up to 64
registrations. Repeat the flag for each import the parent should serve:

    browniec run --project FILE --isolated --catalog CATALOG --policy POLICY --run RUN --host-adapter 0 v1 EXE0 --host-adapter 1 v2 EXE1 --json

`ID` is a decimal catalog import ID from 0 through 63. `REVISION` must exactly
match the selected import's `adapter_revision`. Windows accepts an absolute
drive path for source and project runs. Linux AMD64 accepts an absolute path
for configured project runs. The Linux path requires a kernel with
`close_range` support (Linux 5.9 or later). It starts the executable directly
with stdin and stdout connected to the transport and stderr sent to
`/dev/null`. The adapter runs with host authority and receives the [BCA1 frame](../engineering/host-exchange.md#detached-adapter-frames)
on stdin. It writes a single reply to stdout and exits with code 0. A run
admits one child at a time and starts a fresh child for each request. The
parent selects the registered executable by import ID, reaps it before
returning the reply to the worker, and fails if an import is unregistered.
Registration order has no effect on dispatch. Duplicate IDs, mismatched
revisions, and registrations without their matching capability grant are
rejected before any adapter starts.

The catalog, policy, run configuration and grants still control admission.
`--host-adapter` and `--host-replies` are mutually exclusive. Project input and
output options and both JSON schemas work through the same host run path.
Cancellation, expiry or invalid replies stop dispatch. Brownie C discards
unpublished guest output. External effects may already have occurred.
The parent sends each claimed request once. On Linux it accepts a complete
reply only after EOF and exit status zero, then cleans up the process group and
reaps the adapter. The isolated worker receives frozen project and input
snapshots. The parent keeps the executable paths and validates each request
and reply against the matching catalog import. All registrations share the
run's host-call ceiling and the worker's transport budget. The broker admits
the worst-case framing and payload bytes for all calls before launching the
worker. The existing 4 KiB source ceiling applies. This route accepts scalar
entries and shared-byte entries with file or pipe input.

Locked Windows development and /O2 builds passed
`tools/check-cli-contract.py --exe EXE --adapter-exe FIXTURE` with the
native adapter fixture. The checks cover source and project result 77,
JSON v1 and v2, conflicting options, revision, grants, relative path
rejection, a crossed request ID, and a deadline during reply receipt. The
same runs also passed the existing precomputed-reply contract.
The [Windows quick-start workflow](../../.github/workflows/windows-quickstart.yml)
compiles the adapter fixture once in its full check scope and passes it to
the CLI contract checker alongside the existing locked release binary.
The local Engine receipt is
`build/runtime-engine/20261120T155908271691Z/receipt.json`.
The Linux CLI suite, `tools/verify-linux-cli.py EXE --configured-isolation`,
covers both JSON versions, binding, reply size, exact EOF, child exit failure,
descriptor isolation, cancellation, deadlines, and reaping.

## Host catalog digest

Use `browniec catalog-hash FILE` to obtain the canonical SHA-256 for the
`catalog_sha256` field in a host reply table. It uses the catalog parser and
the canonical binary serialization. JSON whitespace and object key order
leave the digest unchanged. The command reads only the catalog and prints
the lowercase digest to stdout.

## Host catalog write changes

Run `browniec catalog-diff OLD NEW --deny-new-write` on Windows or Linux before
deploying a catalog. Both files use the strict [host catalog format](../engineering/host-catalog.md).
New write declarations and read-to-write transitions are compared by decoded
qualified name. Whitespace, JSON escapes and reassigned import IDs do not
affect this check. It reads only the two catalogs and starts no guest or host
code. Runtime grants are outside this comparison.

Use the [catalog review workflow example](../../examples/ci/catalog-review.yml)
to check proposed catalog changes in GitHub pull requests. Copy it into the
consumer repository's Actions workflows and set `CATALOG_PATH` to the tracked
catalog. It compares the exact event base and head snapshots and verifies
the pinned Brownie C archive before running the check. A missing snapshot,
invalid catalog, or any other command failure fails the check.

No new writes returns exit `0`. A new write or a read-to-write change returns
exit `4` and lists the qualified names on standard output. For an enforced
gate, require the job with repository rules and protect the workflow and
its CLI pin with review. Review runtime grants separately.

## Review host contract changes

Since v0.63.0, run `catalog-diff OLD NEW --json` to review all declaration
changes. Keep `--deny-new-write` as a separate enforcement step. A changed
capability on an existing write can require review even when the gate passes.
Neither command starts a guest, grants authority or invokes an adapter.

Try the [catalog review example](../../examples/catalog-review) from the
repository root with a locally built CLI.

```sh
example=examples/catalog-review
build/browniec catalog-diff "$example/before.json" "$example/after.json" --json
build/browniec catalog-diff "$example/before.json" "$example/after.json" --deny-new-write
build/browniec host-fixture "$example/after.json" "$example/typed-replies.json"
```

Here `host::example::check` remains a read. Its adapter revision changes
from `v1` to `v2`, so the report gives `["adapter_revision"]` and
`new_write_count` is zero. The two digests differ. A reply table bound
to the earlier digest is rejected. After reviewing the adapter contract,
regenerate replies and compare their `catalog_sha256` with `new_sha256`.
For signature or ID changes, review the typed request, result and import
ID first. A matching digest alone cannot verify adapter behavior.

See the [JSON fields and exit codes](output-and-exit-codes.md#catalog-diff-json).

## Single-source guest input

`run SOURCE --input FILE` and `run SOURCE --stdin` select
`pub fn i32 main(ref u8[] data)` in `module main`. Compilation verifies that entry
before opening guest input. It uses the same binary reader, 1 MiB limit and Fuel
schedule as ordinary project input below, including the 30-second deadline for
a redirected byte pipe to reach EOF. Source diagnostics report offsets in
`SOURCE`. The input options are mutually exclusive and available only on `run`.

## Project selection

Use `browniec check --project FILE [--entry-input] [--json|--json-v2]` or
`browniec run --project FILE [--input FILE|--stdin] [--fuel N] [--json|--json-v2]`. The manifest
may be selected by an absolute local path or a path relative to the working
directory. Its parent is the project root. The manifest and declared sources
share a local NTFS anchor on Windows and an open directory descriptor on Linux.
The manifest limit is 65,536
bytes. The current compiler reads at most 16 declared files and 4,096 source
bytes in total. The manifest selects a public, zero-argument i32 entry.

Without policy and run files, the current run profile permits only an empty requirements array. Any declared
requirement is rejected before project members are opened. Project execution
uses the ordinary Fuel option and result formats.

Use `--entry-input` on an ordinary project check to compile and verify a
public `i32(ref u8[])` entry. Check returns immediately after compilation
without opening guest input or executing the VM. Configured and isolated
project checks accept their existing option sets.

To record the source files verified by a project check, use
`browniec check --project FILE --source-manifest --json`. The
`browniec.source-manifest/v1` result lists each module, relative path and
lowercase SHA-256 digest of the original file bytes, sorted by relative path
in byte order. The report uses the compiled Program's immutable source
snapshot. It can also be combined with `--entry-input`. A failed check
emits the ordinary JSON v1 diagnostic and no source list.

Select one of `--input FILE` or `--stdin` on project run to use a public
`i32(ref u8[])` entry. Select a local file by its absolute path or a path
relative to the process working directory. On Windows and Linux, `--stdin` accepts a
redirected disk file or synchronous byte pipe. Input is acquired after project
compilation. An ordinary project allows 30 seconds for a redirected pipe to
reach EOF. Ctrl+C or Ctrl+Break on a Windows console cancels that wait. The
reader accepts 0 through 1,048,576 raw
bytes, including NUL and invalid UTF-8. The VM borrows an immutable snapshot.
Use `--fuel 16000000` when trying input programs because input metadata alone
needs 32,768 Fuel. With neither input option the project entry takes zero arguments.

## Linux AMD64 input worker

Ordinary source and project runs with `--input FILE` or `--stdin` acquire
one bounded byte snapshot after compilation. A trusted Linux child inherits
the compiled program and snapshot. The parent validates the bounded response,
waits for socket EOF and successful child exit, then renders the result.
`SIGINT` cancels the pending run and reaps the child. The
[output contract](output-and-exit-codes.md#process-exits) defines the failure exits.
Use trusted local source and files on the ordinary route. Single-source byte
entries can also use `--isolated` with explicit file or stdin input.

Configured shared-byte projects have a Linux AMD64 isolation route.

    browniec run --project FILE --isolated --policy FILE --run FILE \
      (--input FILE | --stdin) [--output FILE | --output-text FILE] --json-v2

The parent admits the project and policy before acquiring the payload. The
child recompiles the inherited immutable source snapshot in a fresh Engine
and runs after seccomp setup. The parent validates the response and waits
for the child to exit successfully before exposing the result or writing
the requested output file. The usual output grant and file-sink rules apply.
Cancellation, deadlines, traps and worker failure publish no output.

This route requires `close_range`, seccomp filters and procfs to check the
child's initial address space against the policy. Configured isolated checks,
tagged entries, host catalogs, reply fixtures and process-backed host adapters
remain unavailable on Linux. The Windows worker command is Windows-only.

## Project host execution

Windows and Linux projects can use the same catalog and precomputed reply format as
[single-source runs](#single-source-host-execution). The project selects a
public i32 entry with zero arguments or one shared byte slice. It may call guest
helpers across modules and use typed host imports inside those helpers. A byte
slice entry can pass that immutable input directly to a catalog parameter of
type `ref u8[]`.

    browniec check --project FILE --catalog FILE --policy FILE --run FILE
    browniec run --project FILE --catalog FILE --policy FILE --run FILE --host-replies FILE [--input FILE|--stdin] [--output FILE|--output-text FILE] --json

The manifest and run configuration must select the same entry and declare the
same set of capabilities. The Engine checks that relation and the run's grants
against its policy before collecting source members from the manifest's directory
anchor. Each source module resolves its own host aliases against the explicit
catalog. The normal guest module visibility rules still apply. The retaining
verifier checks the catalog digest and grants for every compiled host call.

Check accepts text and both result schemas without creating an Instance or
reading a reply file. Run accepts the same output formats and requires a reply
file or an [explicit process adapter](#process-adapters). The policy
bounds source bytes, modules, tokens, nesting depth, functions, types,
instructions and registers per function within the host dialect's native
limits. The compile deadline starts before collecting source members. The
same deadline and compile Fuel balance cover project binding, indexing,
lowering, verification and Program publication.

Supply `--input FILE` or `--stdin` to a shared byte
slice entry, or omit both for empty input. Zero-argument entries reject either
input flag. The CLI acquires input after compilation. Instance admission checks
the input length and charges the retained copy and temporary Snapshot overlap.
The copy is synchronous and capped at 1 MiB. Host requests still use their own
wire limits, Fuel and reply-file bounds.

A project may declare and receive the `brownie.output.emit` capability alongside
its host capabilities. The host dialect accepts `output::emit(ref data)` for a
byte binding and `output::emit(b"...")` for a byte literal. Emitting programs
require a JSON result format and may select the same binary or UTF-8 file sink as
[configured project output](#configured-project-output). Output is staged across
host calls, charged to the run memory and Fuel limits, and exposed only after
successful return. Each step copies at most 4096 output bytes. The detached
result retains the exchange backing until the caller drops it.

The Windows development and /O2 CLI checks compile and run a two-module
project, producing 77 through a typed host response. They also cover reused
alias names across modules, qualified host calls, private guest helpers,
original member diagnostics, authority denial before source collection, and
exact binary input in requests from files, stdin and empty input. The same
checks cover 4098 output bytes emitted across a host call, all three sinks,
and no publication when the output quota or reply lookup fails. The owning
Engine regression passed both profiles with zero live SDK allocations. Its
receipt is `build/runtime-engine/20261120T172032317781Z/receipt.json`.

## Configured project output

Supply both `--policy FILE` and `--run FILE` to `run --project`.
Choose `--json` or `--json-v2` to receive the result. Fuel comes from the
run configuration. The configured command rejects an additional `--fuel` flag.

Policy and run files are explicitly selected disk files up to 65,536 bytes
each. The run selects the same entry and requirements as the manifest and can
only narrow the policy ceiling. The configured entry takes a single shared
byte slice. Pick `--input FILE` or `--stdin` for binary input. Omitting both
supplies an empty snapshot. The input limit is the smaller of the configured
input and memory limits, capped at 1 MiB. Read completes before guest execution
starts, after project compilation and authority checks. In configured and
catalog-backed projects, a redirected pipe has its own `limits.deadline_ms`
budget from the start of input. Guest execution gets a fresh deadline. A pipe
cancelled or expired before EOF exits 5 with `cancelled` or `deadline` before
guest execution or output publication. Redirected disk reads stay synchronous.

Use `check --project FILE --policy FILE --run FILE [--json|--json-v2]` to
validate the same policy, grant, entry and source under the compile deadline.
The deadline starts before source collection. The configured compile Fuel
balance covers project binding, indexing, lowering, verification and Program
retention. The Engine also checks source, module, token, depth, function, type,
instruction and register limits before publishing the Program.
Check accepts text and both JSON formats. It opens no guest input, creates no
Instance and executes no guest code. `--fuel`, `--input` and `--stdin` are run-only.

For a trusted, non-catalog project, add `--effective-config --json` to that
check. After successful verification, stdout contains one
`browniec.effective-config/v1` object with `command: "check"`,
`status: "checked"`, the selected `entry` (`module` and `function`),
`limits` (`fuel`, `input_bytes`, `memory_bytes` and `deadline_ms`), and
the `grants` array. These are the admitted run limits, including the CLI
input ceiling. Instance memory accounting still applies at run time.
The time field is a duration in milliseconds. On failure, the command keeps
the existing exit code and `browniec.result/v1` diagnostic. This check
does not create an Instance, read guest input or publish a guest output file.

The only configured guest capability in this command is `brownie.output.emit`.
A project that calls it must declare it, the run must grant it, and the policy
must allow it. By default a successful emit is published as `output_b64`.
With `--output FILE`, a configured run with the emit grant creates a new disk
file and writes the exact sealed bytes there, including an empty result. The
JSON result still goes to stdout with `return_i32` and omits `output_b64`.
Choose `--output-text FILE` instead to validate the entire sealed result as
UTF-8 before creating the file. Valid text is written byte for byte, preserving
line endings. Invalid UTF-8 reports `output_encoding` and exits 7 without opening
the destination. The two file options are mutually exclusive.
Use an explicit local path. After successful execution and sealing, the CLI
writes and flushes a temporary sibling. It closes the writing handle before
renaming the sealed file into place. The rename is atomic and refuses to
replace an existing destination. A sink failure reports `output_io` and exits
7. A short write or close failure leaves the final path unpublished. The CLI
requests removal of the temporary file on failure.

During configured execution on a Windows console, Ctrl+C or Ctrl+Break requests
cancellation. The Engine samples the request between steps and preserves any
already committed terminal result. A cancelled run exits 5 with `cancelled`
and discards staged output. The console handler is registered after compilation
and before input acquisition.

From the repository root on Windows, run the checked-in example:

```powershell
$project = 'examples/projects/configured-output'
./build/browniec.exe run --project "$project/project.json" --policy "$project/policy.json" --run "$project/run.json" --input "$project/app.brc" --json-v2
```

The command returns 77 in `return_i32` and encodes the exact bytes passed to
the entry in `output_b64`.

### Validate and unwrap a binary payload

The [unframe example](../../examples/projects/configured-output/unframe.brc)
accepts a leading version byte of 1 followed by a nonempty payload. It emits
just the payload and returns 1. An empty input, a missing payload or a different
version returns 0 with empty output. Both results have process exit code 0,
so check `return_i32` when deciding whether to accept the payload.

```powershell
$project = 'examples/projects/configured-output'
$inputFile = Join-Path $env:TEMP ('brownie-frame-' + [guid]::NewGuid() + '.bin')
[IO.File]::WriteAllBytes($inputFile, [byte[]](1, 0, 255, 10))
./build/browniec.exe run --project "$project/unframe.json" --policy "$project/policy.json" --run "$project/run.json" --input $inputFile --json-v2
Remove-Item -LiteralPath $inputFile
```

The successful result has `return_i32: 1` and `output_b64: "AP8K"`,
which decodes to `00 FF 0A`.

`inspect SOURCE --ir [--json]` uses the same explicit source selection and public
admission as check. `--ir` is required once; Fuel and guest-input options do not
apply. It never executes the Program or loads policy/catalog/grants. See
[IR inspection](../engineering/inspect-ir.md).
