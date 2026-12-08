# Staged compilation for trusted C hosts

The Windows and Linux AMD64 C SDKs expose the optional
`bc_get_compile_session_api_v1` query. Load the symbol dynamically when
supporting earlier SDKs. Revision 1 supplies `begin`, `step`, and `cancel`
from [brownie_compile_session.h](../../include/brownie_compile_session.h).
An earlier elected Windows owner still serves ABI 2 and reports the extension
as unavailable. The synchronous `bc_compile` entry point retains its ABI 2
language and input contracts.

The first profile accepts one UTF-8 source of at most 4,096 bytes. It must
declare `module main;` and a single public i32 `main` function containing a
single return. The return may be a signed decimal literal or, with a
parameter spelled `ref u8[] data`, an expression of the form
`data[DECIMAL] as i32`. Ordinary whitespace and comments are allowed. The
existing compiler checks decimal ranges and types. Additional declarations,
calls, imports, and nested expression forms are outside this profile.

Call `begin` on the Engine owner thread. It snapshots the source and checks
profile eligibility, the Engine's compile policy and the selected entry
before returning a token. The caller can reuse the source storage on
return. There is one staged job per Engine. Keep the Engine and token together
and call `step` at times chosen by the host. Initialize the exact structure
sizes on the progress and diagnostic outputs.

`BC_COMPILE_PENDING` returns a zero Program handle. `BC_COMPILE_READY` transfers
one normal ABI 2 Program handle and consumes the token. A compilation failure
consumes it and returns `BC_COMPILE_FAILED`, a zero Program handle, and a
diagnostic. API-level errors such as an invalid handle or output structure
leave the progress output untouched. `cancel` consumes a live token and
returns its reservations. Step, cancel, Program release and Engine teardown
follow the existing owner-thread rules.

While a candidate is pending, the host can step Instances it already owns.
After a candidate publishes, use the new Program for subsequent requests
and release the host's old Program handle. An already-created Instance
keeps its Program pinned until its own teardown.

The profile admits one bounded lexical scan in addition to existing snapshot
and index work. Each step drives one Engine compile dispatch. The Engine
admits up to 4,096 logical metadata units per dispatch and uses separate
bounded copy and initialization chunks. Eligibility excludes arbitrary
synchronous child lowering. Allocator latency and scheduling remain
platform-specific.

## Multi-file byte-entry projects

Use the separate `bc_get_project_compile_session_api_v1` query to opt into
the trusted project profile. The table has the same step and cancel contracts.
Pass an array of `bc_source` rows and the module and function names of the
entry to `begin`. Names are copied along with the UTF-8 sources. Diagnostics
use the original row index and byte offsets. The C API opens no files.

The profile accepts up to 16 module files, 16,384 source bytes in total, and
4,096 bytes per file, further limited by the owning Engine policy. The
selected entry takes `ref u8[] data` and returns `i32`. Each file has one
public i32 function, with either no parameters or the same byte parameter,
and at most one qualified guest import written `import NAME as ALIAS;`.
Its single return can be a signed decimal of at most ten digits,
`data[DECIMAL] as i32` with the byte parameter, or `ALIAS::FUNCTION()`
calling a zero-argument helper. The usual module binding rules still apply.

The syntax gate excludes aggregate, host and nested operand lowering.
Source copying, syntax admission and indexing are bounded by the file and
byte ceilings during `begin`. Subsequent calls run the staged Engine with
the same metadata quantum as the single-source profile.

The SDK fixture exercises the full 16-file, 16,384-byte limit, rejects one
extra file or byte, cancels a candidate, reuses the input buffers and runs
a published project that calls across a module boundary.

The compiler still applies the Engine policy's Fuel and deadline. The padded
16 KiB example uses `100_000_000` compile Fuel to exercise the size limit.
After proof succeeds, the Program takes ownership of the retained source
buffer. Cancellation or compile failure releases it with the candidate.
