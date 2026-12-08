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
