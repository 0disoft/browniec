# Windows restricted worker launch

The private [launcher](../../native/restricted_worker.h) takes a trusted broker's
absolute executable and working directory, provisioned AppContainer SID, and
three distinct inheritable pipe endpoints for stdin, stdout, and stderr. Policy
supplies the Job commit and user CPU limits. The Job also limits active
processes to one and terminates its members when the last Job handle closes.

The launcher requests an AppContainer with zero capabilities, an explicit
handle list, and creation-time Job membership. It passes a bounded environment
allowlist for Windows profile and system directories. Windows can use those
entries to redirect AppContainer storage. The ordinary broker environment is
excluded. Before returning a suspended worker, the launcher confirms membership
in the specific Job and queries the primary token for AppContainer identity,
the expected SID, and zero capabilities. A setup failure leaves the worker
owner empty. Resuming consumes the primary-thread handle. Closing the Job
initiates termination, and the owner retains its process handle until exit.

## Private pipe setup

The [pipe owner](../../native/restricted_worker_pipes.h) creates three
one-directional byte channels with one instance and a 4096-byte buffer request
per channel. It uses a fresh system-generated 128-bit suffix for each name,
rejects remote connections, and applies a protected DACL with one ACE for the
broker's logon SID. The ACE excludes the right to create another instance.
The broker opens both ends before launch and confirms that each endpoint
reports the broker PID for its peer. Only the blocking child endpoints are
marked inheritable. The broker endpoints support overlapped I/O.

Setup publishes all six handles together. Failed setup closes the handles
already opened. No I/O is pending at publication. After suspended launch,
the broker closes its copies of the child endpoints and retains its own
endpoints until it has reaped any pending I/O.

## Session frame headers

Each pipe owner generates a separate 128-bit session nonce when it opens the
endpoints. The broker sends it in an empty HELLO on the inherited stdin; the
worker echoes it in an empty READY on stdout. Each direction starts at sequence
1, then uses the next sequence for each accepted frame. Receivers also check
the expected kind and correlation ID for the current phase.

The [header codec](../../native/restricted_worker_frame.h) uses a fixed 48-byte
header. All numbers are little endian.

| Byte offset | Size | Field |
| --- | ---: | --- |
| 0 | 4 | Magic `BCWK` |
| 4 | 2 | Protocol revision, currently 1 |
| 6 | 2 | Message kind |
| 8 | 4 | Payload length |
| 12 | 4 | Reserved, must be zero |
| 16 | 8 | Directional sequence |
| 24 | 8 | Correlation ID |
| 32 | 16 | Session nonce |

Preflight checks the complete header and caller's per-message ceiling before
any payload read. It also caps a single header and body at 4 MiB combined.
The body must match the declared length. Session-wide budget accounting and
byte-stream EOF and trailing-data checks belong to the transport and broker.

The native fixture exercised HELLO, READY, START and RESULT on the inherited
pipes in development and /O2, with a HELLO split into two writes. It checked all
48 one-bit READY header mutations and all 48 truncated header lengths, plus
duplicate sequences, crossed correlations and size boundaries. Both profiles
retained zero net warm-launch handles. The RESULT stays fixture data.
Local receipt: `build/restricted-worker/20261121T152949567319Z/receipt.json`.

## Bounded pipe stream

The [RX and TX cursors](../../native/restricted_worker_stream.h) offer a
48-byte header window and then body windows of at most 4096 bytes. RX clamps
the phase limit to the caller's buffer capacity. A rejected header exposes
zero body bytes for reading. The cursor returns a frame only after the entire
declared body arrives. RX distinguishes EOF before a header from truncation
inside a header or body. TX keeps the header and body in separate windows and
preserves its position across short writes.

Development and /O2 verify the real AppContainer exchange and stdout EOF with
these cursors. The same fixture checks a 4097-byte body, one-byte-short storage
and body, a seven-byte header followed by EOF, and zero-byte progress in cursor
tests. Session-wide limits and the decision to publish remain broker concerns.
Local receipt: `build/restricted-worker/20261121T153306970209Z/receipt.json`.

## Result publication gate

The [gate](../../native/restricted_worker_gate.h) starts after START. It
borrows an immutable candidate only after receiving a complete RESULT and
passing the payload validator. It releases the candidate to its caller once,
after the broker observes stdout EOF and exit code 0 on the signaled process.
The publication deadline is exclusive, sampled on the same monotonic clock
as cancellation and failure observations. A duplicate RESULT, early EOF,
trailing byte, bad payload, nonzero exit, cancellation, or expiry discards
the candidate. Later events preserve the first terminal cause.

The native AppContainer fixture checked withheld delivery after a complete
RESULT, delivery after actual EOF and exit 0, and rejection of a complete
RESULT after Job CPU termination. Deterministic gate cases cover ordering,
validation, cancellation and the exact deadline tick. Both profiles had zero
net warm-launch handles. The fixture's validator accepts one byte; the
production worker still needs strict result schema validation.
Local receipt: `build/restricted-worker/20261121T153623372644Z/receipt.json`.

## Overlapped I/O lease

The [I/O owner](../../native/restricted_worker_io.h) submits one read or write
of at most 4096 bytes with a private event. While the operation is pending,
the owner retains its `OVERLAPPED` storage and borrows the pipe and buffer.
Only polling a terminal Windows completion releases that borrow. The owner
rejects both a second submission and an event close before collection.

The native fixture observed a pending read, then cancellation and a collected
`ERROR_OPERATION_ABORTED`. A second read completed before the cancellation
request and still held its lease until collection. The real AppContainer
exchange also uses this owner. Both profiles returned to the warm handle
count. Local receipt: `build/restricted-worker/20261121T153823462884Z/receipt.json`.

## Serialized broker session

The [Windows broker](../../native/restricted_worker_broker.h) owns the verified
worker, private endpoints and overlapped I/O leases. It sends HELLO, accepts
READY, sends START, accepts a complete RESULT, probes stdout for EOF and
observes process exit. Each step submits or collects at most one operation
or polls the process. The gate releases a validated result only after these
steps and while the session deadline remains live.

Admission reserves five 48-byte headers, the START bytes, the caller's
RESULT ceiling and a one-byte trailing probe before opening handles. The
borrowed request and result storage stays reserved through teardown. Close
on an unfinished session records cancellation or expiry and retains the owner
through both completion collection and process exit.

The initial Windows development and /O2 runs verified five AppContainer sessions. Clean completion
delivers once. An early RESULT and a trailing stdout byte fail the protocol.
Cancellation and expiry reap an outstanding read. The initial wire limit was
195 bytes for a one-byte request and reply. Reserving CANCEL raised that
limit to 243 bytes. Warm handle delta is zero. The fixture validates one-byte
results. Production payload schemas and host exchange remain integration work.
Local receipt: `build/restricted-worker/20261121T154216262890Z/receipt.json`.

### Shared admission budget

Sessions under one serialized owner reserve one slot, the broker's control
size plus both borrowed spans, the child Job's commit ceiling, and the wire
envelope before opening handles. Each dimension checks available capacity
before any counter is changed. Reaping still occupies all four reservations.
Closing after both process exit and I/O collection returns the exact charges.
These are admission reservations; process and kernel overhead are outside
the measured parent charge.

Windows development and /O2 ran two overlapping AppContainer sessions with
one read pending. The second session was rejected at each exhausted slot or
one-byte-short aggregate limit, admitted when all four limits fit, and reaped
without returning the first session's charge. Startup rollback restored the
same counters, all reservations returned to zero, and warm handle delta was
zero. Local receipt: `build/restricted-worker/20261121T154433211461Z/receipt.json`.

Each session with a deferred adapter also reserves one slot from the shared
adapter ceiling before opening handles. The route keeps the slot across
sequential calls and through reaping. In the cancellation and expiry cases,
the worker had exited while the adapter still held its request. With room
for two sessions in all other dimensions, the one-slot adapter ceiling
rejected a second deferred session before launch. The same budget admitted
it after cleanup and returned to zero on close. Windows development and
/O2 each passed all three deferred adapter cases with zero net handles.
All 459 input hashes matched.
Local receipt: `build/restricted-worker/20261122T024426011213Z/receipt.json`.

The same admission budget caps overlapped I/O owners. A worker reserves two
slots for the normal transfer and the cancellation write. A process-backed
route reserves one more for the adapter's serial pipe operations. Each
slot covers the completion event and its outstanding operation through
collection. Two overlapping workers fit at four slots and fail admission
at three. A process-backed run fits at three and fails at two, before
either broker event opens. Both checks passed in Windows development and
/O2, with zero net handles and all 459 input hashes matched.
Local receipt: `build/restricted-worker/20261122T025308849465Z/receipt.json`.

The concurrent reaping test keeps two AppContainer READY reads outstanding
and settles cancellation on one session and phase expiry on the other.
Windows signals both cancelled I/O operations while their owners still
hold the leases. With room for a third session in the other dimensions,
the four-slot I/O ceiling denies it until one completion is collected and
its worker is reaped. The replacement then starts while the first lease
is still held. Completion readiness is represented by one event per lease,
so an uncollected notification consumes the same reserved slot. Windows
development and /O2 each passed the native case with zero net handles and
all 28 fixture input hashes matched.
Local receipt: `build/restricted-worker/20261122T025725864286Z/receipt.json`.

The process-backed reaping test runs two catalog workers and two real
adapters under the same broker and adapter budgets. Both adapters hold
their slots after sending a response header. The first worker is cancelled
and the second expires with neither reply published. Collecting the expired
worker and its adapter returns only their reservations. The cancelled
worker still owns one adapter slot until its own close completes. Windows
development and /O2 each passed with zero net handles and all 459 input
hashes matched.
Local receipt: `build/restricted-worker/20261122T025952686363Z/receipt.json`.

Process-backed sessions also reserve the peak adapter launch heap: the
process owner with its frame buffer, the NUL-terminated UTF-16 executable
path, and the Windows process attribute list. The same Windows sizing
query is used for the reservation and the attribute list allocation.
One launch reservation covers the serial adapter slot and stays charged
through reaping. Route setup allocations and kernel overhead are outside
this charge. Both Windows profiles rejected a parent limit one byte
short and an overflowing charge before launch. The exact limit admitted
the session, and the concurrent case returned the two charges independently.
All 459 input hashes matched, with zero net handles in both profiles.
Local receipt: `build/restricted-worker/20261122T030843004759Z/receipt.json`.

Every broker session also reserves the Windows attribute list used to
launch its AppContainer worker. Admission and launch use the same sizing
query for the security capabilities, inherited handles, and Job attributes.
The reservation is held through session close. Windows development and
/O2 each denied admission one byte below the combined parent charge before
opening handles, admitted the exact charge, and returned it on close. Both
profiles reported zero net handles, and all 459 input hashes matched.
Local receipt: `build/restricted-worker/20261122T031730614162Z/receipt.json`.

The parent now initializes the process route in caller-owned storage,
removing one route heap allocation per process-backed invocation. The
broker charges the route, its codec state, and peak adapter launch heap
together through close. Both Windows profiles rejected admission at one
byte below the combined parent reservation and accepted the exact limit.
Each passed ten process-command cases and concurrent adapter collection
with zero net handles. All 460 restricted-worker input hashes matched.
Local receipt: `build/restricted-worker/20261122T032731075176Z/receipt.json`.
The standalone adapter verification passed eight process cases, three
launch rejections, and one aggregate case per profile.
Local receipt: `build/host-adapter-process/20261122T033031874368Z/receipt.json`.

The shared budget now accounts for the buffer sizes requested when opening
Windows named pipes. One worker reserves 24,576 bytes for three pipe
instances. A process adapter adds 32,768 bytes for its two instances, for
a combined reservation of 57,344 bytes. The broker holds the reservation
through I/O collection and process reaping. These values sum the requested
sizes. Windows can round or grow the actual kernel buffers.
[CreateNamedPipeW documentation](https://learn.microsoft.com/en-us/windows/win32/api/namedpipeapi/nf-namedpipeapi-createnamedpipew)

Both Windows profiles denied admission one byte below the pipe buffer
reservation and admitted at the exact limit. With two worker reservations
still held, a third was denied even when the other quotas had room.
Closing one worker made its reservation available to the replacement.
All 460 input hashes matched, with zero net handles in both profiles.
Local receipt: `build/restricted-worker/20261122T033733298329Z/receipt.json`.

The broker also reserves guest-facing host payload allowances by direction.
Each allowance multiplies the per-frame payload capacity by the maximum
number of calls. The request and reply allowances have independent shared
ceilings and stay reserved through close. Frame headers and process adapter
traffic remain covered by the total wire reservation.

Windows development and /O2 each denied admission one byte below either
directional ceiling before opening handles or dispatching a call. Two
process-backed sessions fit at exactly 72 request bytes and 52 reply bytes.
The shared budget returned only the expired session's reservation when it
closed, then returned to zero when the cancelled session closed. Both
profiles reported zero net handles, and all 460 input hashes matched.
Local receipt: `build/restricted-worker/20261122T034629076307Z/receipt.json`.

### Parent handle reservations

A worker reserves 12 parent handle slots for its two I/O events, six pipe
endpoints, Job, process, thread and verification token. A process-backed route
adds nine slots for its own event, Job, pipe endpoints, NUL endpoint, process
and thread. This sums each owner's launch peak conservatively. Image staging
and handles opened internally by Windows APIs are outside this reservation.

The broker denies admission before opening handles when the shared ceiling
cannot cover the new reservation. It holds all slots through cancellation,
expiry, I/O collection and reaping. Windows development and /O2 admitted
two workers at 24 slots and two process-backed sessions at 42 slots. Each
one-slot-short case was rejected, and a third worker remained denied while
two signaled reads awaited collection. Reaping one session released only its
own reservation. Both profiles reported zero net handles and matched all
460 inputs. Local receipt:
`build/restricted-worker/20261122T080458759008Z/receipt.json`.

### Broker-owned host staging

A host exchange can borrow two disjoint caller buffers or request one
broker-owned allocation split into separate request and reply spans. The
broker reserves both spans before allocating them, and releases the allocation
only after it collects the last I/O and reaps the worker and adapter. Project
host routes use the broker-owned form.

Windows development and /O2 verified distinct buffers for two simultaneous
process-backed sessions, denial one byte below the parent memory reservation,
and cleanup after launch failure and session reaping. Both profiles reported
zero net handles. Local receipt:
`build/restricted-worker/20261122T082314651150Z/receipt.json`.

### Synchronous reply context reservation

A catalog-backed worker with host calls enabled borrows one parent replay
context through the broker session. The parent charges the native context
size, the allocated catalog and run string capacities, and the reply byte
and row backing capacities. The byte and row charges use capacity even
when only part of the backing is initialized. The same parent memory
ceiling covers host staging and the deferred process route. Close returns
the charge after the broker releases the borrowed context.

Windows development and /O2 each verified 11 native host broker cases with
the added context charge. An exact ceiling admitted the session, one byte
less denied it before launch, and reaping returned the reservation after
success, cancellation and expiry. Each profile also passed 47 catalog and
20 process-adapter cases with zero net handles. Local receipt:
`build/restricted-worker/20261122T102756639677Z/receipt.json`.

### Result validator context reservation

The parent memory budget includes the immutable result validator context.
Scalar sessions reserve 16 bytes for the context on Windows x64. Project
sessions reserve 40 bytes for the context and the borrowed source-length
span, which is two bytes per selected source. The reservation stays in the
shared parent ledger until the session is reaped.

Both native Windows profiles admitted the exact ceiling and rejected one byte
less before opening worker handles. A size of `SIZE_MAX` was rejected without
reserving memory. The concurrent worker tests retained both reservations
while their completed reads awaited collection and refunded each reservation
after reaping. In both profiles the locked CLI also passed the scalar worker,
119 configured project, 47 catalog and 20 process-adapter command cases.
Both profiles reported zero net handles and all 465 inputs matched. Local
receipt: `build/restricted-worker/20261122T131722025776Z/receipt.json`.

### Restricted adapter Job commit

Private process-backed routes reserve a 64 MiB adapter Job commit ceiling
in addition to the worker Job ceiling. The adapter configures that limit
before starting the trusted executable. A route dispatches sequentially, so
one adapter ceiling covers all of its calls. The combined charge stays
reserved through process exit and I/O collection. Public host-process routes
keep their existing Job configuration.

Windows development and /O2 verified the Job limit from the child and
observed Windows reject a commit request that exceeded the remaining
allowance. A 128 MiB worker plus its adapter reserved 192 MiB. Two
overlapping sessions fit at exactly 384 MiB and the second was denied one
byte below that limit before launch. Closing the expired session refunded
192 MiB while the cancelled session held its reservation until reaping.
Both profiles reported zero net handles, and all 460 input hashes matched.
Local receipt: `build/restricted-worker/20261122T040236759030Z/receipt.json`.

### Phase deadlines

The broker starts the startup window before opening handles and requires
READY by its end. After READY it starts an idle window and renews it only
when a pipe transfer makes progress or stdout reaches clean EOF. No phase
window extends the absolute session deadline. The broker samples Windows
interrupt time before processing a completion or accepting process exit.
Close records expiry if that phase window already elapsed and preserves an
earlier terminal cause.

Windows development and /O2 verify separately expiring startup before
READY and idle after START. Both cases hold an outstanding read when the
phase expires, while the overall session deadline is still live. Reaping
returns the reservation with zero net warm handles in each profile.
Local receipt: `build/restricted-worker/20261121T154634779864Z/receipt.json`.

The private parent settles explicit cancellation through the broker before
teardown. One monotonic sample chooses cancellation or an already expired
phase, and the parent reports that latched outcome. The native fixture checks
cancellation on an actual pending pipe read both before and after the startup
deadline. The earlier cancellation survives a later expiry during cleanup.
Development and /O2 passed those cases and the parent publication checks.
Local receipt: `build/restricted-worker/20261121T162851207548Z/receipt.json`.

### Stops during managed publication cleanup

The managed parent treats a validated, reaped worker RESULT as a candidate
until it finishes staging cleanup. It checks the absolute session deadline
and console cancellation before and after closing the staged image,
directory and profile. Cleanup still runs when a stop is already observed.
An earlier stop takes precedence over a later expiry, and a cleanup failure
prevents publication. The caller-visible result length is assigned only
after successful cleanup and the final stop check.

Windows development and /O2 each staged and reclaimed real AppContainer
resources in four cases with controlled stop observations. Both profiles
accepted uninterrupted completion, rejected cancellation and expiry observed
after cleanup, and retained cancellation first observed before cleanup.
Both broker suites reported zero net handles. Local receipt:
`build/restricted-worker/20261122T101629091877Z/receipt.json`.

### Graceful cancellation

Cancellation freezes the result gate immediately. If START is in flight,
the broker finishes that frame before sending an empty CANCEL with the next
TX sequence. The cancellation write uses a separate overlapped lease so the
broker can retain an already pending stdout read. With START sent, the broker
drains at most one correctly framed RESULT and probes for EOF without calling
the result validator or delivering output. A second frame, malformed framing
or non-boundary EOF ends the drain. Before START, the broker can stop directly.

The grace window starts when the owner requests shutdown and applies only to
cleanup. When it expires, the broker terminates the Job with `ERROR_TIMEOUT`
and reaps the process and both I/O leases. The cancellation or expiry already
recorded by the gate remains the session outcome.

Windows development and /O2 ran two additional real AppContainer cases. A
4,097-byte START survived cancellation after the header. The worker verified
the complete payload and separate CANCEL, sent a late RESULT and exited
normally. The broker drained the byte without calling the validator or
publishing. A second worker received CANCEL, stayed blocked, and was forcibly
terminated after a 300 ms grace window. Both cases refunded their exact
reservations and the full fixture reported zero net warm handles.
Local receipt: `build/restricted-worker/20261121T155129609214Z/receipt.json`.

### Scalar RESULT payload

The private [Fairy codec](../../src/worker_scalar_result.fy) caps JSON RESULT
payloads at 256 bytes. Every object requires schema
`browniec.worker-result/v1` and a status. A checked result has those two
fields. A completed run adds a decimal `return_i32` in signed 32-bit range.
An error adds `kind`, `location` and `offset`. Source positions can point
to EOF, verifier instruction indices must be below the supplied instruction
ceiling, and an absent position has offset zero. The parent supplies the
expected operation and ceilings. Field names are matched after JSON escape
decoding. Duplicate, unknown, missing, nested or trailing content is rejected
before a typed outcome is returned.

The same codec creates the payload from the typed outcome. This schema is an
internal scalar transport contract shared by the worker and the parent's
publication validator. Projects, output bytes and host exchange need their
own integrated payloads.

The focused native case passed Windows development and /O2 with the same
root sources and lock in a test checkout containing only that case. Native
test loading with the full test tree reports `E4503` at
`tests/m2/struct_function_ir.fy:28`. The same error was reproduced from the
preceding commit with the existing CLI locations case selected. Local
reports: `build/worker-result-thda5j4j/development.stdout`,
`build/worker-result-thda5j4j/release.stdout` and
`build/worker-result-btngpe_b/development.stderr`.

### Scalar source in the actual worker

The Windows CLI image contains a broker-only one-shot worker entry. The
[Windows shim](../../native/windows-scalar-worker.c) checks Job membership,
the AppContainer token and byte-pipe client endpoints from the same server
process before accepting HELLO. It validates the START header and length
before reading the body. START holds one operation byte (0 check, 1 run),
four little-endian Fuel bytes, and up to 4096 original source bytes. Check
requires zero Fuel and run uses the existing CLI Fuel ceiling.

The [Fairy command](../../src/worker_scalar_command.fy) compiles only inside
the admitted worker. Check verifies the Program without running it. Run uses
the existing VM and sends a typed RESULT for guest success or failure. The
worker emits its frames exclusively on the inherited stdout pipe.

The locked development and /O2 CLI images each ran four actual sessions
through the native broker: check, `examples/answer.brc` returning 77,
zero-Fuel failure, and invalid UTF-8 with source offset 0. The fixture
validates the expected payload and publishes only after EOF and exit 0.
Direct use of the worker entry from the ordinary process returned 4 and
produced zero stdout and stderr bytes. Warm handle delta remained zero.
The native check accepts the images with
`python -B tools/verify-restricted-worker.py --scalar-images build/restricted-scalar-images`.
The directory contains `development/browniec.exe` and `release/browniec.exe`
from `fairyc build --locked` and `fairyc build --release --locked`.
Local receipt: `build/restricted-worker/20261121T161049790834Z/receipt.json`.

The broker passes each session's immutable expectation to its result
validator. The expectation is bound at admission and remains borrowed until
close. The fixture no longer needs shared mutable validation state. An
additional native case received a complete run result under a check
expectation and rejected it before publication. Both profiles passed all
five scalar sessions with zero net warm handles.
Local receipt: `build/restricted-worker/20261121T161323928124Z/receipt.json`.

### Broker-only scalar command

The scalar broker launches `browniec worker`. The command takes no arguments
and reaches the scalar frontend only after the existing Windows confinement,
pipe and frame checks succeed. Project workers still use their own protocol
and launch route.

The locked Windows development and /O2 images passed five scalar broker
sessions per profile, including the managed run returning 77. Direct shell
invocations with and without a source argument returned exit 4 with empty
stdout and stderr. Both profiles reported zero net handles. Local receipt:
`build/restricted-worker/20261122T083142144577Z/receipt.json`.

### Scalar parent publication

The [Windows parent bridge](../../native/windows-scalar-broker.c) launches its
own image with an explicitly supplied AppContainer profile. The private
parent path expects the caller to provision that profile and grant image
read/execute. It uses a 128 MiB Job commit ceiling and a 2 s user CPU ceiling
for scalar verification. The parent snapshots the source from the selected
disk file; the child gets the original bytes over START.

The gate calls the [Fairy validator](../../src/worker_scalar_broker.fy) on the
complete result using the parent's operation and source size. The validator
borrows at most 256 bytes and invokes the same strict codec as the worker.
After EOF and a successful child exit, the parent reads the typed result and
uses the existing CLI formatter. A profile or transport failure cannot fall
back to local compilation. This route is private pending profile/image
provisioning and broader policy, source and host integration.

Locked Windows development and /O2 passed check, run returning 77,
invalid UTF-8 producing a lexical error at byte 0, and invalid profile
producing unavailable. Each invocation returned exactly one expected CLI
result. The first ordinary parent launch added one handle to each fixture
process; the remaining success and failure launches showed zero handle
growth. Local receipt: `build/restricted-worker/20261121T162302104825Z/receipt.json`.

### Scalar source acquisition

The scalar parent uses the project manifest's anchored Windows file reader
to snapshot an explicitly selected source before staging an image. The reader
opens the leaf relative to its directory, requires a regular single-link
file on a fixed NTFS volume, and checks identity and size through EOF.
Only the source bytes travel to the worker, which validates and compiles them.

Locked development and /O2 each returned 77 from a 4096-byte snapshot and
rejected 4097 bytes with a compile-limit location at byte 4096. Both rejected
a hard link and its original name, an alternate stream, a device name, and
a directory with exit 7. Staging was empty after the checks and the native
broker suites reported zero net handles. Local receipt:
`build/restricted-worker/20261122T084233248178Z/receipt.json`.

### Managed scalar worker setup

The private `--internal-scalar-broker check|run SOURCE` route provisions a
fresh zero-capability AppContainer profile with a 128-bit random name. It
stages a copy of the running CLI in a new directory under the Windows temp
root. The [stage owner](../../native/restricted_worker_stage.c) caps the copy
at 64 MiB and uses a 16 KiB transfer window. The directory and image use
protected DACLs for the current user, SYSTEM and the specific worker SID.
The worker gets read and execute rights. The original image's ACL is untouched.

The broker uses the staged directory as the worker's working directory and
keeps the image pinned through process reaping. It attempts deletion of the
image, directory and profile after reaping, including on setup or execution
failure. A successful worker result is delivered only after cleanup succeeds.
Abrupt termination of the parent can leave its uniquely named stage and
profile behind. The public single-file scalar option uses this managed setup.

Locked Windows development and /O2 each returned 77 with exit 0 and empty
stderr using a fresh staging root. Both returned unavailable with exit 4 when
the root was absent. Native checks inspected the protected image DACL, rejected
deletion while the image was pinned, verified profile-name reuse after
cleanup and removed the partial image after a rejected empty input image.
Local receipt: `build/restricted-worker/20261121T163857490321Z/receipt.json`.

### Public scalar isolation

Windows `check SOURCE --isolated` and `run SOURCE --isolated` select the
managed scalar broker. The worker identifies retained syntax and denies it,
compiles the scalar source, and rejects array and record programs before
execution. The parent applies the requested CLI format to the broker result.
Run passes the selected Fuel through START. Version JSON adds
`restricted_scalar: true` for this single-file route.

The locked development and /O2 images passed 11 public checks each, including
a check in JSON v1, a run returning 77 in JSON v2 and text, zero Fuel,
invalid UTF-8, duplicate options, unsupported input and aggregate and retained
sources. A missing Windows staging directory returned exit 4 without a guest
result. Both broker suites reported zero net handles. The /O2 CLI contract
also verified the text and JSON output channels against all four language
tables. Local receipt: `build/restricted-worker/20261122T085247354244Z/receipt.json`.

### Isolated single-file aggregates

The single-file worker admits the existing fixed-array and plain-record
compiler profiles, including ordinary mutable slices. It uses the same
verification and VM paths as an ordinary run and charges the same arena
preparation and execution Fuel. The RESULT adds one profile byte before the
existing scalar JSON payload and retains the 256-byte frame limit. The parent
validates the profile and payload before rendering the result in the requested
format. The project wire format is unchanged. Retained byte/text admission is
a separate path.

The Windows development and /O2 runs each matched 12 ordinary CLI outcomes
across array read, array copy, mutable slices and records. Each example was
checked in JSON v1, ran in JSON v2, and returned the same Fuel diagnostic at
256 Fuel. The broker had zero net handles in each profile. The selected codec
tests also passed two native groups per profile, including rejection of an
out-of-range profile, truncation, and a checked result in a run. Local receipts:
`build/restricted-worker/20261122T095251734346Z/receipt.json` and
`build/worker-aggregate-codec/{development,release}/receipt.json`.

### Isolated single-file byte and text views

The worker uses the public retained-source compiler and verified image path
for byte/text literals and shared-byte return syntax. The image keeps the
ordinary metadata and byte limits. A check finishes after admission. A run
uses the existing retained-reference VM with the selected Fuel. The worker
keeps retained and ordinary compiler state in separate native call frames.
The broker accepts reference profile 8 under the existing 256-byte RESULT
limit and applies the same publication gate and public diagnostic rendering.

The Windows development and /O2 runs each matched 12 ordinary CLI outcomes.
Byte and UTF-8 literals and a shared view returned from a function backed by
a 4096-byte array returned the expected values. Insufficient Fuel, an
out-of-bounds trap and a return of a local borrow preserved the ordinary
diagnostics. Both broker suites reported zero net handles. Local receipt:
`build/restricted-worker/20261122T100529046885Z/receipt.json`.

### Isolated i32 rule evaluation

Windows `eval-i32 SOURCE N --isolated` validates the decimal i32 before
acquiring the source. The parent extends the single-file START header for
operation 2 with four little-endian bytes for the signed argument. The
worker verifies the operation and enforces the same 4096-byte source
ceiling before using the ordinary eval compiler and VM. The broker accepts
only the scalar profile for this operation and renders the standard
eval text, JSON v1, or JSON v2 result after the publication gate.

Windows development and /O2 each matched nine ordinary eval outcomes:
the shipping threshold, signed i32 extrema, three malformed arguments,
Fuel exhaustion and invalid UTF-8 source. Both broker profiles had zero
net handles. The same /O2 binary passed the public CLI output table and
contract checks. Local receipt:
`build/restricted-worker/20261122T104554561349Z/receipt.json`.

### Stops during managed staging

The managed broker samples the same session deadline and console cancellation
before provisioning, before creating the stage, between every 16 KiB read
and write, and before admitting the worker. A stop ends the copy and keeps
its cause through cleanup. The staged file, directory and profile are released
without launching the worker or publishing a result. A synchronous Windows
call in progress can return before the next checkpoint observes the stop.

Windows development and /O2 verified expiry just after profile provisioning.
Injected cancellation and expiry between the first and second copy chunks
each left exactly 16 KiB before cleanup removed the partial stage. Both
profiles passed the managed broker and AppContainer cases with zero net
handles and 460 matching inputs. Local receipt:
`build/restricted-worker/20261122T081411659532Z/receipt.json`.

### Project source snapshots and entry selection

The private `--internal-project-broker check|run MANIFEST` route uses the
anchored collector to read the manifest and its declared source files. The
parent rejects nonempty requirements before reading any source member. It
passes only the selected bytes to the AppContainer, which reparses the
manifest, rebuilds the snapshot, binds each module against its manifest row
and compiles the manifest's named public entry. The worker opens no project
files.

Project START uses operation 2 (check) or 3 (run), four little-endian Fuel
bytes, a little-endian 32-bit manifest length, the original manifest, and one
little-endian 16-bit length per manifest source row followed by each member's
bytes in that order. Limits are 65,536 manifest bytes, 16 source members and
4,096 aggregate source bytes, for at most 69,673 request bytes. The worker
checks that the declared member sizes cover exactly the bytes received.

Project RESULT prefixes the existing scalar JSON payload with the profile,
source index and little-endian span end. The broker validates the operation
and original per-file boundaries before publication. The parent uses those
same source bytes to render the JSON v2 diagnostic, including the path, line
and byte column. Project setup and RESULT publication use the same managed
stage, deadline and completion gate as the scalar route.

Locked Windows development and /O2 each checked and ran the two-module hello
example using a START body over 4 KiB, returning 42 on run. An error in
`src/math.brc` retained the same byte range, path and line as the ordinary
project check. Both profiles denied an ungranted requirement before reading
a missing member, rejected direct worker entry outside AppContainer, and
dropped two malformed member length tables without a RESULT. The managed
staging directory was empty after each profile. Local receipt:
`build/restricted-worker/20261121T164903771680Z/receipt.json`.

### Public project isolation

Windows `check --project FILE --isolated` and `run --project FILE --isolated`
use the managed project worker for zero-argument i32 entries with empty
requirements. The parent anchors the project files and applies the chosen
text or JSON format to the validated worker result. A project with requirements
is rejected before member acquisition.

Windows development and /O2 passed six additional public command checks each.
The example returned 42, zero Fuel returned exit 5, and isolation setup failure
returned exit 4. A second-member diagnostic matched ordinary project check,
and a denied requirement prevented opening a missing member. The native
broker had zero net handles in each profile. The /O2 CLI contract also checked
the documented output channels and schemas. Local receipt:
`build/restricted-worker/20261122T090218714377Z/receipt.json`.

### Project policy and worker limits

The private project broker accepts an explicit `POLICY RUN` pair after
`MANIFEST`. The parent parses the standard policy and run schemas and checks
the run against the policy ceiling. The run's module and function must match
the manifest. The no-host route requires empty manifest requirements, run
requirements and run grants. It checks these alongside the module count
before reading members.

The parent narrows member count and total source bytes to the policy's
compile limits and the native snapshot limits. START carries the requested
run Fuel, bounded by the current VM ceiling. The parent projects the
policy's Job memory and user CPU ceilings, one-process limit, transport
ceiling, startup and idle windows, shutdown grace and absolute session
deadline into the existing broker. The deadline starts before managed
staging. Job limits and result gating remain under the parent's control.
### Configured project isolation

Project `check/run --isolated` accepts explicit policy and run files. The
broker resolves those files and optional binary input by the CLI's parsed
argument positions. It sends the bounded snapshots to the worker, which applies
Engine policy and its run Fuel. Granted output is published as Base64 only after
the existing broker result gate accepts the frame and cleanup succeeds.

Windows development and /O2 passed 119 configured project checks each,
including eight through the public command. Those checked explicit policy
and Fuel limits, file input, exact output capacity, one-byte-short denial
and a guest trap after emit. The trap and denial published no guest value
or output. Both broker suites reported zero net handles, and the /O2 CLI
contract matched the four language output tables. Local receipt:
`build/restricted-worker/20261122T091134375789Z/receipt.json`.

### Engine policy inside the worker

Configured START uses operation 4 (check) or 5 (run). Two additional
little-endian 32-bit lengths follow the original START prefix. The
original manifest, policy and run bytes follow in that order, followed by
the existing member length table and member bytes. Each document is
bounded to 65,536 bytes, for a maximum START of 200,753 bytes. The parent
sends the same policy and run snapshots that it admitted.

The worker reparses the snapshots and checks the policy ceiling, entry,
empty capability grants and effective Fuel. It creates a policy-owned
Engine, compiles the selected entry with the bounded output-capable
compiler and checks the retained Program's emit requirement against the
admitted grant. The worker uses the configured Engine for compile working
memory, Program and Instance memory, supported VM limits, Fuel and the
separate compile and execution deadlines. It advances the Instance in
quanta of at most 4,096 units and destroys it before releasing the Program
and delivering a result. The configured path reports the reference
profile used by this Engine.

During module binding, the Engine checks aggregate lexical tokens excluding
per-file EOF, declared functions, and declared record types against policy.
After proof and before publishing the Program, it checks the verified
image's instruction count, function count and registers per function
using the same image check as the host compiler. The native token cap
including EOF still applies to the ordinary module index.

The configured worker also applies the policy depth ceiling to nested
parentheses, brackets and braces inside declaration bodies. The module index
counts lexer tokens during its existing scan, starting inside the declaration's
outer braces. Comment and literal contents do not count. The first excess
opener produces a source-local `compile_limit`. The existing parser still
validates delimiter pairing and enforces its own grammar limits.

[Scalar expression depth](#scalar-expression-depth),
[statement control depth](#statement-control-depth), and
[aggregate expression depth](#aggregate-expression-depth) apply during
lowering. The policy also covers [nominal record depth](#nominal-record-depth),
[signature type depth](#signature-type-depth), and [local type depth](#local-type-depth).
[Scalar and nominal type quota](#scalar-and-nominal-type-quota) also
checks the image before publication, including [array types](#array-type-quota)
and [view types](#view-type-quota). [Host signature types](#host-signature-type-quota)
come from the verified import set.

The nesting follow-up passed twenty configured project cases per Windows
profile. A nested block and parenthesized value returned 42 at depth two,
with a sibling block and a delimiter-bearing comment in the same body. The
depth-one check returned exit 3 with the half-open span of the excess opener
in the second module. Local receipt:
`build/restricted-worker/20261121T172355590261Z/receipt.json`.

Locked Windows development and /O2 each passed eleven configured project
cases. The two-module project returned 42. The new cases reject a compile
working budget equal to the source bytes, a one-byte execution memory
budget, and an execution deadline shorter than a long-running loop. The
execution deadline case uses an independent ten-second broker session.
When Fuel runs out during Engine preparation, the diagnostic has no source
location. Local receipt: `build/restricted-worker/20261121T170631218424Z/receipt.json`.

The compiler-limit follow-up passed eighteen configured project cases per
Windows profile. The two-file fixture ran at exactly 44 lexical tokens and
two functions. It failed at 43 tokens or one function. A second fixture
ran with two declared records and failed with a one-record ceiling or a
one-register-per-function ceiling. A check with a one-instruction ceiling
also failed. Every policy rejection returned `compile_limit` with exit 3.
Local receipt: `build/restricted-worker/20261121T171541509700Z/receipt.json`.

Locked Windows development and /O2 each passed eight configured project
cases. The two-module project returned 42 at its exact source-byte limit;
one byte less and one module less were denied. Fuel exhaustion retained
the source location. A run above the policy ceiling, a mismatched entry
and a nonempty grant were denied. A one-millisecond session expired
without publishing a guest result. The temp staging root was empty after
every case. Local receipt:
`build/restricted-worker/20261121T165734114642Z/receipt.json`.

### Isolated project stdin

Configured isolated projects accept redirected stdin through the existing
bounded Windows input reader. Its input phase uses the selected run deadline.
An input error, expiry or console cancellation returns before staging the
worker image. Normal EOF supplies the exact captured bytes to the worker.

Windows development and /O2 CLI checks passed normal EOF with binary output,
deadline with an open pipe, and CTRL+BREAK with the writer still open. The
stopped runs published neither guest value nor output. Both native broker
suites passed with zero net handles. Local receipt: `build/restricted-worker/20261122T092042629699Z/receipt.json`.

### Configured binary input

The private broker accepts `--internal-project-broker run MANIFEST POLICY
RUN INPUT`. The parent opens the explicit file under the lower of the run's
input and memory ceilings and the 1 MiB input cap. START operation 6 adds
a little-endian u32 input length at byte 17. The payload follows the last
source member. The maximum START is 1,249,333 bytes. After native framing
admits the message, the worker allocates the announced size and reads that
exact body. It validates the input length separately from the source
directory, compiles the named public entry, and binds a policy-checked
input snapshot to the Instance. A shared-byte run requires an explicit
file, which can contain zero bytes. A scalar run rejects an input file.
Check accepts either supported signature without opening an input file.
Result publication still requires the existing broker gate.

Windows development and /O2 each passed 29 configured project cases. A
file of 8,193 bytes passed at that limit and failed with `input_limit` one
byte below it. A 1 MiB file returned the unsigned final byte, and an empty
file took the empty-input branch. The matrix also checks entry/input
mismatches, check-only behavior, the input Program's instruction ceiling
and a clean staging directory after every case. Local receipt:
`build/restricted-worker/20261121T173313253515Z/receipt.json`.

### Isolated project file output

A configured isolated project can direct granted output to a binary or UTF-8
file after the broker has accepted the result and reaped the worker. The
parent reuses the local CLI publisher, including UTF-8 validation, staged
writes and a no-replace rename. The worker receives no destination path.

Windows development and /O2 verified exact binary and UTF-8 content, rejection
of invalid UTF-8, preservation of an existing destination and a trap after
emit with no file publication. Two concurrent runs against the same destination
produced one complete file and exit codes 0 and 7. Both broker suites passed
with zero net handles. Local receipt: `build/restricted-worker/20261122T093120686431Z/receipt.json`.

### Isolated project host routes

An isolated project check can use an explicit catalog with its policy and run
configuration. A run can additionally select a reply fixture or a process
adapter. The parent checks the manifest requirements against the run before
collecting project members. The worker compiles against the admitted catalog.
The parent retains the reply fixture or the adapter route and validates the
request and response before returning the response to the worker.

The configured transport reserves space for the declared number and size of
host exchanges. The isolated CLI contract fixture exercises one call with
14 request bytes and 12 response bytes. The unrestricted CLI checks retain
the existing limits and include a 4,097-byte input case.

Windows development and /O2 each passed 47 catalog and 20 process-adapter
cases, including public catalog check and reply replay, a public process run,
and rejection of incompatible adapter revisions and invalid replies. Both
broker suites had zero net handles. Local receipt:
`build/restricted-worker/20261122T094123698229Z/receipt.json`.

### Configured sealed output

The configured project can declare `brownie.output.emit`. The policy must
permit it and the run must declare and grant it. The worker checks the
retained Program's emit requirement before execution. A completed run with
output authority sends a RESULT envelope containing marker 128, a little-endian
u16 metadata length, the existing project RESULT metadata, and the sealed
binary bytes. Unprivileged runs and failed results use the existing metadata
format. The parent permits the envelope only for a successful run with an
admitted grant and bounds its byte tail to the run's output ceiling.

The native broker receives into the caller-owned buffer and retains it through
I/O completion, clean process exit, stdout EOF and staging cleanup. The parent
renders `output_b64` only after the broker returns success. No guest bytes
are copied by the native broker during handoff.

Windows development and /O2 each passed 36 configured project cases. The
output cases verify run and manifest authority, a check with no output,
an exact 8,193-byte round trip, rejection one byte below the output size,
a trap after emit with no published bytes, and a zero-argument emit.
Local receipt: `build/restricted-worker/20261121T174415853814Z/receipt.json`.

The focused native codec tests passed in both Windows profiles. They reject
unwrapped success on a granted run, an output envelope on check or without
a grant, a truncated metadata envelope, and a payload over the requested
limit. A granted run accepts an empty envelope at a zero-byte ceiling and
preserves output-limit diagnostics without output. Local reports:
`build/worker-output-frame-i0pip5nv/development.stdout` and
`build/worker-output-frame-i0pip5nv/release.stdout`.

### Broker host exchange

An opted-in session borrows one request span and one reply span, reusing
them for sequential calls. Admission reserves both spans once and reserves
two header and payload ceilings per allowed call against the wire budget.
The read cursor accepts a RESULT or the next HOST_REQUEST. It checks the
directional sequence, session nonce, next correlation ID and request ceiling
before selecting the request span. It dispatches only a complete, nonempty
request to the bounded parent callback. The reply echoes the correlation
and consumes the next parent sequence. RESULT keeps correlation zero and
still requires clean EOF and exit before publication.

Cancellation finishes an already-started reply before sending CANCEL at the
next parent sequence. The broker can drain a request already in flight
without dispatching it, then accepts only a terminal frame during that drain.
Both request and reply spans remain reserved through reaping. This is
native transport; the AppContainer fixture uses a bounded byte callback.
Brownie catalog and VM host requests still need integration.

Development and /O2 each passed seven AppContainer cases: two successive
calls, wrong correlation, oversized request, call quota exhausted, callback
rejection, cancellation before a request body is processed, and cancellation
after a reply header is sent. Both cancellation cases receive a late RESULT
without publishing it. Local receipt:
`build/restricted-worker/20261121T175242080375Z/receipt.json`.

### Host transfer expiry

The native fixture sets the phase deadline to the current monotonic tick
after the request header has been read or the reply header has been sent.
With expiry first, a subsequent cancel preserves expiry. With cancellation
first, a subsequent expiry preserves cancellation.

The AppContainer child checks the CANCEL sequence. When a reply header
has already been sent, it also verifies the complete reply body before
accepting CANCEL. The broker dispatches zero callbacks during the request
case and one in the reply case. It drains the late RESULT without
validation or publication and holds the reservation through reaping.

Windows development and /O2 passed all 11 host broker cases. The fixture
reported zero net handles in both profiles. All 456 input hashes matched.
Local receipt: `build/restricted-worker/20261122T013254720219Z/receipt.json`.

### Project worker host exchange

The native project worker keeps the inherited input pipe after consuming
START. It sends a nonempty HOST_REQUEST at the next worker sequence, then
waits for a matching HOST_REPLY or CANCEL at the next broker sequence.
The reply header must match the nonce, sequence, correlation and buffer
ceiling before the worker reads the body. The function reports a reply
length only after receiving every byte. CANCEL has a separate outcome and
prevents another host call. A failed transfer closes the RESULT path.

The fixture uses the production worker functions for two successive calls
and for CANCEL while awaiting the first reply. The cancelled call retains
the caller's length sentinel and cannot be repeated. The broker drains
the late RESULT and preserves cancellation. All nine native host cases
passed in Windows development and /O2. Local receipt:
`build/restricted-worker/20261121T175501251899Z/receipt.json`.

The locked Brownie executable also built in both profiles using the
root-qualified native headers required by Fairy C's generated bridge.
Each profile passed the nine native host cases and the five managed and
36 configured project cases using the freshly built executable. Local
receipt: `build/restricted-worker/20261121T180147737119Z/receipt.json`.

### Deferred host adapters

The broker can drive an opted-in adapter through bounded begin, poll and
close operations. It starts each complete request once and passes the
phase deadline. It queues the reply only after the adapter finishes
cleanup and the phase remains live. Cancellation or expiry stops adapter
polls and sends CANCEL without publishing any staged reply. Worker and
pipe cleanup can continue while the adapter still holds its request.
The broker refunds its reservation only after all three owners finish.

Windows development and /O2 passed three AppContainer cases with a
controlled adapter: two successful replies, cancellation while pending,
and expiry while a ready reply awaited adapter cleanup. Both stop cases
drained a late RESULT without validating or publishing it and retained
the exact reservation after worker exit. Zero net handles remained.
All 23 input hashes matched. Local receipt: `build/restricted-worker/20261122T014859499793Z/receipt.json`.

### Broker-owned process adapters

The deferred broker can drive a Windows adapter slot using a trusted
executable path and a catalog codec. Complete guest requests are encoded
before launch. A response header must pass the codec before the process
transport reads its body, and the whole frame is decoded only after clean
EOF and child exit. Closing the broker also closes the slot. The slot
retains its live charge until its process and pending I/O are collected.

The native harness runs an actual catalog guest and a separate adapter
executable. Windows development and /O2 each passed two successful calls
with result 77 and output before, cancellation and expiry with a partial
reply, and rejection of a mismatched correlation. Both profiles reported
zero net handles. The harness uses a fixture codec. The production
restricted command still requires its catalog-backed route configuration.

All 458 verification input hashes matched.
Local receipt: `build/restricted-worker/20261122T020001685415Z/receipt.json`.

### Restricted process adapter command

The private parent command accepts one or more triples of catalog import
ID, revision, and trusted Windows executable. An optional input file
follows the last triple.

`browniec --internal-project-process-broker run PROJECT POLICY RUN CATALOG ID REVISION EXE [ID REVISION EXE ...] [INPUT]`

The parent loads the shared catalog and run configuration, checks the
revision and declared grant, and matches manifest authority before
launching the confined guest. No executable path is passed to the guest.
The parent validates the received import ID and typed arguments before
starting an adapter. The BCA1 frame binds a random nonzero run ID, the
broker request correlation and the catalog digest. Both header and typed
body are checked before a reply becomes eligible for guest delivery.
The broker checks the combined guest and adapter wire allowance before
launch and owns the adapter until its I/O and process are collected.

The command remains private. It uses the existing staged output and
JSON v2 publication gate. Public CLI selection and further shared adapter
resource accounting remain open.

Windows development and /O2 each passed seven command cases and 43
reply-table cases. The command cases cover two successful calls, revision
and import rejection, relative path rejection, a crossed response, missing
grant, and expiry during a partial reply. All 459 input hashes matched.
Local receipt: `build/restricted-worker/20261122T021820510226Z/receipt.json`.

The optional input file also passed in both profiles. A 14-byte binary input
at the configured limit was emitted byte for byte with result 77 after two
adapter calls. A 13-byte limit returned `input_limit` with exit 5 and no
published result or output. The staging directory was empty after both runs.
All 459 verification input hashes matched.
Local receipt: `build/restricted-worker/20261122T022321308639Z/receipt.json`.

The native broker now charges the adapter transport envelope to the same
session and shared wire budget as the guest transport. For the two-call
fixture this adds 310 bytes, including two adapter headers, the bounded
request and reply, and an EOF probe per call. Both Windows profiles reject
either wire ceiling one byte below the combined charge before opening I/O,
admit the exact charge, and refund after worker and adapter collection.
All 459 input hashes matched, with zero net handles in both profiles.
Local receipt: `build/restricted-worker/20261122T023158358295Z/receipt.json`.

The private command also passed console cancellation in both Windows
profiles. The fixture writes a partial adapter reply and signals its PID.
The driver observes the adapter live, sends CTRL_BREAK to the CLI process
group, and checks exit 5 with a cancelled diagnostic, no result or output,
an exited adapter, and an empty staging directory. Both profiles passed
all ten command cases and matched all 459 verification input hashes.
Local receipt: `build/restricted-worker/20261122T023548867526Z/receipt.json`.

#### Multiple process routes

The public `run --project FILE --isolated` command accepts repeated
`--host-adapter ID REVISION EXE` on Windows and Linux AMD64. The parent
registers up to 64 routes by catalog ID, rejects duplicate IDs,
and checks each registered revision and capability grant. The broker
selects a route from the import ID in a complete request and validates its
typed payload before launching the selected executable. The active route
and correlation bind both reply checks. Registration order has no effect
on dispatch, and an unregistered import fails the session.

The previous process and its I/O are collected before the worker receives
its reply. The next call can then use the same native slot. The parent
reservation includes the route table, retained route and path storage,
and the largest launch heap across registered paths. The slot's Job,
pipe buffers, I/O event, and session-wide launch and wire allowances are
shared across calls. Both brokers preflight the same aggregate framing and
payload allowance for multiple registrations. The Linux single-registration
path retains its existing fixed worker-framing charge.

Windows development and /O2 each passed 17 private command cases. Two
distinct adapter images returned 77 together, including with a 14-byte
binary input. Reversing registration order preserved dispatch. Duplicate,
unregistered, wrong-revision and relative-path registrations or requests
failed, and a crossed import ID on the second reply prevented output
publication. The full worker fixture reported zero net handles in each
profile. All 460 verification input hashes matched.
Local receipt: `build/restricted-worker/20261122T041751972209Z/receipt.json`.

### Catalog guest host transfer stops

A cancelled Engine Instance reports a run error with no source location.
The private worker result codec accepts that error for runs with offset zero.
Previously the worker rejected its own cancelled outcome and exited 4 before
the broker could drain the terminal frame.

The test launches the locked Brownie worker and runs a catalog-backed
program that stages output and requests two typed host calls. It settles
cancellation or an injected phase expiry just after the first request or
reply header. In all four cases it checks the first cause, exact dispatch
count, the drained cancelled frame with no output envelope, clean process
exit, and refund after reaping. The parent result validator is never called.

Windows development and /O2 each passed all four catalog stops. All
456 input hashes matched. The native fixture reported zero net handles.
Local receipt: `build/restricted-worker/20261122T014353196118Z/receipt.json`.

## Catalog-backed project execution

The internal project host broker accepts an explicit catalog and, for run, a
digest-bound table of typed replies. The broker sends the catalog in START
with the exact policy, run configuration and project snapshot. The reply
table stays in the parent. The worker verifies manifest requirements, run
grants and Engine policy before it retains a Program. Host project admission
uses the same source, token, declaration, delimiter and IR ceilings as the
configured project path.

The worker steps its Instance until it needs a host reply. It copies the
pending request, claims it once and sends the four-byte import ID followed
by the typed payload. The parent resolves the import in its explicit catalog,
checks the capability against its own declaration and grant, and matches the
exact request bytes in the prevalidated table. A reply is a one-byte kind
followed by its typed payload. The worker submits it to the originating
Instance with the original Engine request ID after IPC correlation and
complete frame receipt. Engine validation and the existing sealed output
path govern guest resumption and publication.

The private adapter caps each payload at 4096 bytes in addition to the run
policy. The broker reserves both staging spans and the worst-case wire bytes
for the configured call count. The current adapter serves explicit in-memory
replies. The process-backed successor is described above. Public restricted
project admission is still open.

Locked Windows development and /O2 builds each passed eleven catalog
project cases, including two calls yielding 77, explicit input, successful
output publication, and no output on a missing lookup or quota failure. Both
profiles also passed nine native host transport cases, five managed project
cases, and 36 configured project cases. Native fixtures cover correlation and
cancellation while transferring a request or reply. Local receipt:
`build/restricted-worker/20261121T181726030809Z/receipt.json`.

## Project index Fuel

The configured worker starts indexing with the policy's compile Fuel.
It prepays one unit for each byte of a member before scanning the member,
then charges one unit before each lexer advance, including EOF. Members
share one balance. A deficit returns a source-local compile limit before
the next scan and prevents the Index from being retained. Both Engine paths apply this budget during indexing.

The indexing checkpoint in Windows development and /O2 admitted the
index of the two-file hello project at 179 units (133 bytes plus 44 tokens and two EOF advances) and rejected
178 at the second file. Both rejected a one-unit compile budget on the
catalog-backed path. The complete focused run passed 38 configured cases,
12 catalog project cases, five managed project cases and nine native host
transport cases per profile. Local receipt:
`build/restricted-worker/20261121T182525039194Z/receipt.json`.

## Project lowering and proof Fuel

The output-capable worker passes the index's unspent compile Fuel to its
source preparation, literal and signature passes, body lowering and
independent output proof. Each dispatch prepays the existing 4,096-unit
metadata batch allowance. Exhaustion returns `compile_limit` before the next
dispatch. The same policy balance applies to zero-argument and shared-byte
input entries.

The two-file hello project needs 179 units for indexing and 863 prepaid
batches for the following stages. Both Windows development and /O2 return
42 at 3,535,027 and reject 3,535,026 without a guest result. A budget of
179 finishes indexing and fails at the first source preparation dispatch.
Both profiles pass 40 configured project cases, 12 catalog project cases,
five managed project cases and nine native host transport cases. Local
receipt: `build/restricted-worker/20261121T183550192986Z/receipt.json`.

The charges at this checkpoint covered the staged compiler dispatches and
output proof. [Execution scratch preparation](#execution-scratch-preparation-fuel)
now uses the same balance.

### Catalog-backed lowering Fuel

The catalog-backed worker uses the same unspent index balance during host
binding, source collection, signature scanning, body lowering and candidate
finalization. The budget prepays each existing dispatch or synchronous
top-level lowering step. Host binding and raw body lowering also check the
compile deadline at these boundaries.

The two-call catalog fixture needs 255 indexing units and 401 prepaid
4,096-unit batches. Both Windows development and /O2 return 77 and publish
the expected bytes at 1,642,751 units. At 1,642,750, both return `compile_limit`
without a guest result or output. Each profile passed 14 catalog project
cases, 40 configured project cases, five managed project cases and nine
native host transport cases. Local receipt: `build/restricted-worker/20261121T184432127814Z/receipt.json`.

### Catalog-backed proof Fuel

The independent catalog verifier continues with the balance left after
lowering. It prepays catalog digest binding, type metadata, opcode checks,
CFG metadata, each function and instruction in the CFG pass, and final
capability validation before allocating the retained Program. Verification
checks the compile deadline at the same boundaries. The explicit IR charges
use the existing 4,096-unit compile batch allowance.

The two-call fixture spends 28 additional batches in verification. With
only the 1,642,751 units needed by indexing and lowering, check returns
`compile_limit` in verification. Windows development and /O2 both check and
run at 1,757,439 units, yielding 77 and the expected output on run.
At 1,757,438, run returns `compile_limit` with no guest result or output.
Each profile passes 16 catalog project cases, 40 configured project cases,
five managed project cases and nine native host transport cases.
Local receipt: `build/restricted-worker/20261121T185334424916Z/receipt.json`.

Two existing host-proof cases also pass in an isolated /O2 fixture. Root
test discovery reached the unrelated general specialization limit in
`tests/m2/struct_copy.fy` before it could run those selected cases.

### Execution scratch preparation Fuel

After independent output proof, configured projects prepay one compile Fuel
unit per instruction in each list or place requirement scan. Programs
without list operands skip the list scan. Aggregate places skip the ordinary
place scan when they determine the storage format. Scratch sizing reuses
the verified plans, removing a second pass through each selected scan.
The deadline remains active during planning and before retention.

The two-file hello project adds eight units for two scans of its four
instructions. Windows development and /O2 return 42 with 3,535,035 units
and fail with `compile_limit` at 3,535,034. At the previous proof boundary
of 3,535,027, check also fails during preparation before retaining a Program.
Both failures yield no guest result or output. Each profile passes 41
configured, 16 catalog and five managed project cases plus nine native host
transport cases. Local receipt:
`build/restricted-worker/20261121T190335773644Z/receipt.json`.

### Call-capture preparation Fuel

The configured output compiler charges one unit for each instruction,
argument, binding marker and creator lookup entry visited when building
the immutable capture plan. Each visit checks the compile deadline before
charging or reading the next entry. A failure discards the plan before
retention. The trusted unmetered callers use the same recipe logic.

The two-file hello fixture adds four instruction visits after scratch
planning. Windows development and /O2 return 42 at 3,535,039 units and
return `compile_limit` at 3,535,038. Check also fails at the previous scratch
boundary of 3,535,035. Failures yield no guest result or output. Both
profiles pass 42 configured, 16 catalog and five managed project cases
plus nine native host transport cases. Local receipt:
`build/restricted-worker/20261121T191130662101Z/receipt.json`.

A focused Windows /O2 fixture executes the nested capture regression from
`tests/m2/call_capture_live.fy`. A balance of 12 fails inside the first
creator lookup, 29 fails on the last instruction, and 30 produces the same
two-END recipe as the unmetered path. An expired deadline leaves all 30
units available. This fixture uses the production Windows clock shim.

### Project indexing deadline

The configured ordinary and catalog-backed snapshot routes pass their
existing absolute compile deadline into manifest path and header matching,
index construction, and import binding. The staged scanner checks the same
clock between its bounded continuations and before committing the token.
The index also checks immediately before allocation and before returning
its owner. Expiration returns the existing deadline diagnostic with no
source location. Index Fuel charges keep the same accounting.

Windows development and /O2 each pass 42 configured, 16 catalog and five
managed project cases plus nine native host transport cases on the real
monotonic clock. The development lexer fixture passes all three native
groups. An isolated /O2 index fixture runs seven index tests and uses a
controlled monotonic clock to expire inside a block comment and at the
last check before returning an index. Both ordinary and host indexing
return a deadline error at those boundaries, and an interrupted token
leaves the caller's lexer state untouched. The configured worker matrix
does not force a particular index phase to time out. Local worker receipt:
`build/restricted-worker/20261121T192158299111Z/receipt.json`.

### Scalar expression depth

The index carries the effective scalar expression depth into the signature
table. Recursive expression and operand lowering and staged scalar frames
check it at semantic depth transitions. The native depth ceiling is 32.
Unconfigured indexes use that native ceiling, and signed-minimum literal
handling keeps its existing precedence at the ceiling.

Two nested unary operators require depth two even without nested delimiters.
In both Windows profiles the ordinary fixture returns 42 at depth two and
reports the operand location in the second file at depth one. The catalog
fixture returns 77 and seals its output at depth two. At depth one it
returns `compile_limit` with neither a guest result nor sealed output.
Each profile passes 44 configured, 18 catalog and five managed project
cases plus nine native host transport cases. Local receipt: `build/restricted-worker/20261121T193124257651Z/receipt.json`.

The native test command cannot link the runtime clock companion. A focused
Windows /O2 executable with the production clock shim runs the three
existing unary regressions, including 32/33 boundaries and signed minima.

### Statement control depth

The indexed semantic depth limit also governs control frames and block
entry in the raw and staged compilers. This includes the structural
nesting of else-if clauses even when their blocks are lexical siblings.
Unconfigured compilation uses the native depth ceiling of 32.

The three-clause fixture returns 42 in the ordinary worker and 77 with
sealed output in the catalog worker at depth three. At depth two, the
ordinary check reports `compile_limit` at the third block opener in
`src/math.brc`. The catalog run fails with the same error kind and no
guest result or output. Windows development and /O2 each pass 46
configured, 20 catalog and five managed project cases plus nine native
host transport cases. Local receipt: `build/restricted-worker/20261121T194032051119Z/receipt.json`.

An isolated Windows /O2 executable with the production clock shim
passes five existing control regressions, including raw/staged IR
parity, exact diagnostic offsets and the native 32/33 boundary.

### Aggregate expression depth

Grouped array and record lowering uses the indexed semantic depth limit
when entering the operand and adding groups to its enclosing expression
depth. The staged array projection and conditional arm paths use the same
limit. Unconfigured compilation retains the compiler's native ceiling of
32.

A grouped array length and a grouped record field each occur beneath two
unary operators. Both fixtures returned 42 at depth two before this
change. Both Windows worker profiles now accept them at depth three and
reject them at depth two, with `compile_limit` at the group's opening
parenthesis in the second source and no guest result. Each profile passes
50 configured, 20 catalog and five managed project cases plus nine native
host transport cases. Local receipt: `build/restricted-worker/20261121T195339017629Z/receipt.json`.

A separate /O2 aggregate test executable exited with assertion status 134
on both the previous and current sources. That executable supplies no
additional evidence for the native aggregate 32/33 boundary.

### Nominal record depth

Indexed project lowering passes the effective compile depth into record layout
validation. A record with scalar fields has depth one. Each nominal field can
add one level above its child's computed depth. The native limit of 16 still
caps the configured depth. The existing memoized walk checks the limit while
laying out each node, including unused declarations, with no second catalog
traversal. Layout errors point to the record whose layout exceeds the limit.

The previous Windows development and /O2 images both ran the two-level record
fixture at depth one and returned 42. Both rebuilt profiles accept the same
project at depth two and reject it at one with `compile_limit` at `Outer` in
`src/math.brc`. The catalog path also accepts at two, returns 77 and seals its
output, then rejects at one without a guest result or output. Each profile
passes 52 configured, 22 catalog and five managed project cases plus nine
native host transport cases. All 455 receipt input hashes matched.
Local receipt: `build/restricted-worker/20261121T201053673711Z/receipt.json`.

### Signature type depth

The indexed signature scan applies `compile.depth` before recording compound
return and parameter annotations. The admitted shallow Option, Result,
scalar array, and slice each have one layer around a scalar leaf, for depth
two. Catalog-specific Result returns go through the same depth gate after
parsing their success and error types. Plain scalar and nominal names are
leaves. A depth denial points to the first byte of the annotation.

The preceding /O2 image ran each of the Option return, Result return and
array parameter fixtures at depth one and returned 42. Both rebuilt Windows
profiles admit them at two and reject them at one with `compile_limit`.
The shared-byte entry also rejects at one in both worker routes, with the
ordinary check pointing to `ref` in the entry source. Each profile passed
59 configured, 23 catalog and five managed project cases plus nine native
host transport cases. All 455 receipt input hashes matched.
Local receipt: `build/restricted-worker/20261121T201938837937Z/receipt.json`.

### Local type depth

The staged and synchronous lowering paths apply `compile.depth` to explicitly
typed locals before evaluating their initializers. Option, Result, scalar
arrays and reference views require depth two. A denial points to the first
byte of the annotation. Nominal record names use the existing layout check,
and inferred locals have no type syntax to check.

The preceding /O2 image ran all four ordinary local fixtures at depth one
and returned 42. Both rebuilt Windows profiles accept the ordinary Option,
Result, scalar array and static byte reference fixtures at two and reject
them at one. A catalog-backed local Result likewise returns 77 and seals
its output at two, and fails without either at one. Each profile passed
67 configured, 25 catalog and five managed project cases plus nine native
host transport cases. All 455 receipt input hashes matched.
Local receipt: `build/restricted-worker/20261121T202938733353Z/receipt.json`.

### Scalar and nominal type quota

The image admission check includes the distinct scalar and wrapper tags in
registers and ordinary return metadata, the scalar leaves of those wrappers
and of declared record fields, and each nominal record declaration. A
catalog Result counts its exact success type and its u32 error type. Void
and opaque pair markers are metadata. Reference return metadata suppresses
the scalar placeholder in the underlying IR.

For this subset the maximum is 52 identities, so policies at or above that
bound skip the scan. Smaller policies visit at most 128 register tags, 16
returns and 512 record fields, using a fixed 143-entry seen table and no
heap allocation. The check does not add a compile Fuel debit. The array and view extensions
below count additional image metadata. The host extension also counts the
verified signatures of used imports.

Both Windows profiles accept one type across the original two modules.
Two records sharing an i32 field require three identities. An ordinary
`Result<i32,bool>` also requires three, including both payload types. Both
fixtures reject at two, a quota at which the preceding /O2 image returned
42. The saved catalog Result fixture uses four identities including the
branch predicate and rejects at three without a result or sealed output.
Each profile passed 71 configured, 26 catalog and five managed project
cases plus nine native host transport cases. All 456 receipt input hashes
matched. Local receipt: `build/restricted-worker/20261121T204100875891Z/receipt.json`.

### Array type quota

Each distinct array element tag and length contributes one identity. Array
bindings with different mutability, function owners or allocation sites
share an identity when their element and length match. The scalar element
joins the same deduplicated tag set as scalar registers and record fields.
With 16 possible array sites the scan makes at most 120 pair comparisons
and allocates no heap storage.

The two same-shaped arrays and i32 require two identities. A different length,
a bool array and its bool element raise the total to five. Both Windows worker
profiles return 42 at the exact limits and reject one less with
`compile_limit`. The previous /O2 image returned 42 at both lower limits.
Each profile passed 75 configured, 26 catalog and five managed project cases
plus nine native host transport cases. All 456 receipt input hashes matched.
Local receipt: `build/restricted-worker/20261121T204937694281Z/receipt.json`.

### View type quota

Shared and exclusive slices have distinct type identities per scalar element.
Input and literal byte views share the same `ref u8[]` identity and u8 leaf.
Static text views use a separate `ref str` identity. The check reuses verified
static kinds and resolves up to 16 slice sites using existing IR metadata.
Repeated origins and allocation sites share identities without heap allocation.

Both Windows profiles admit two static byte views at a quota of three, byte
and text views at four, and shared and exclusive i32 slice views at five
including the lowered usize bounds. All three fail one below the exact
quota. An input view and a literal byte view together fit three identities,
as does a catalog worker's shared-byte entry. At two, neither worker
publishes a result or output. Each profile passed 83 configured, 27 catalog
and five managed project cases plus nine native host transport cases.
All 456 receipt input hashes matched.
Local receipt: `build/restricted-worker/20261121T210210736772Z/receipt.json`.

### Host signature type quota

The catalog-backed compiler combines its image types with the parameter and
Result identities of each import in the verifier's required-import mask.
An implicit Result still contributes the wrapper and u32 error type after
lowering projects it to its success value. Repeated calls and saved Results
share their type identities. Unused catalog rows do not spend the quota.
The check walks at most 64 imports with at most 32 parameters each and
runs before Engine publication. It shares the image scan's fixed storage
and currently adds no compile Fuel debit.

The two scalar calls to the same import fit three identities and fail at
two. Adding an unused import with distinct parameter and result types
preserves the three-type limit. The shared-byte entry fits five identities,
including u8 and its view, and fails at four with no guest result or output.
Both Windows profiles passed 83 configured, 29 catalog and five managed
project cases plus nine native host transport cases. All 456 receipt input
hashes matched.
Local receipt: `build/restricted-worker/20261121T211242201356Z/receipt.json`.

### Project compile cancellation

Configured and catalog-backed project workers probe the private input pipe at
existing compile deadline checkpoints. During that scope, a complete CANCEL
must match the session nonce, sequence, zero correlation and empty body. An
incomplete header does not block a checkpoint. The first observed stop is
latched and the probe is removed before Instance preparation. A local compile
deadline observed first keeps its existing diagnostic. A valid CANCEL unwinds
the compile and closes the worker stream without a RESULT. A broken pipe or
invalid frame fails the transport. The broker continues to own the terminal
outcome and the worker reaping window.

The native fixture queues START and CANCEL together in one pipe write before
the first compiler probe. It checks EOF and a clean exit on the configured and
catalog routes, plus EOF and exit 4 for a mismatched nonce. The checks observe
the real confined worker's stream, including absence of both RESULT and
HOST_REQUEST. Gaps between existing checkpoints still rely on the
broker's Job shutdown window.

Windows development and /O2 each passed all three compile-stop cases, 83
configured, 29 catalog and five managed project cases, and nine native host
transport cases. All 456 input hashes matched, with zero net repeat handle
change. Local receipt: `build/restricted-worker/20261121T212429068756Z/receipt.json`.

The policy-free managed project route also opens the same probe before
snapshot binding and closes it before VM execution. Its existing compiler
checkpoints can observe CANCEL even with no local deadline configured.
Windows development and /O2 passed four compile-stop cases each, including
the queued CANCEL on this managed route. Both also passed 86 configured, 32
catalog and five managed project cases, with all 456 input hashes matching.
Local receipt: `build/restricted-worker/20261121T220501954469Z/receipt.json`.

### Output authority preparation Fuel

Once independent proof succeeds, the selected output Program walks the
reachable instruction graph to determine whether its entry can emit. The
worklist follows both conditional edges and called functions, visits an
instruction at most once, and stops at the first emit. Each visit checks the
compile deadline and spends one compile Fuel unit before reading the opcode.
The verified Program retains the flag beside its input flag, so Engine
authority binding and entry queries read the cached result in constant time.

The two-member scalar project visits four instructions. Exactly four units
after the capture plan allow the compile and run to return 42. Three units
reject compilation. Windows development and /O2 each passed 84 configured, 29
catalog and five managed project cases, plus all three compile-stop cases.
All 456 receipt input hashes matched.
Local receipt: `build/restricted-worker/20261121T213249516074Z/receipt.json`.

### Catalog output authority retention

The catalog verifier records the presence of EMIT while checking each opcode
under its existing compile Fuel charge. The immutable Program stores that flag
with the required import mask. Compile authority, the worker's entry query,
and each new Instance then read the same flag without rescanning the image.
The catalog rule covers every verified instruction, including instructions
outside the selected entry's reachable graph. Each Instance still checks its
own grants.

With the host import granted and the output grant absent, `check` returns
`unavailable`. With both grants, the two-call project still fits 1,757,439
compile Fuel and returns 77 with the sealed output. Windows development and
/O2 each passed 84 configured, 30 catalog and five managed project cases.
All 456 receipt input hashes matched.
Local receipt: `build/restricted-worker/20261121T214058194194Z/receipt.json`.

### Catalog type quota Fuel

After proof, the catalog compiler prepays one 4,096-unit batch when the
configured type limit requires an explicit count. The scan visits at most 128
registers, 16 return types, 17 view positions, 64 import rows and 2,112 entries
in their signatures. Catalog proof excludes array and record layouts. The
compiler checks its deadline before and after the scan, then publishes the
Program only if the count fits. A limit at or above the conservative type
ceiling bypasses the scan and spends zero Fuel at this stage.

With a three-type quota, the two-call project fits 1,761,535 compile Fuel
and returns 77 with sealed output. At 1,761,534, compilation fails before
guest execution or output publication. Windows development and /O2 each
passed 84 configured, 32 catalog and five managed project cases. All 456
receipt input hashes matched.
Local receipt: `build/restricted-worker/20261121T214911975597Z/receipt.json`.

### Configured type quota Fuel

The configured project compiler uses the same 4,096-unit batch for a type
limit that needs an explicit count. Both scalar and shared-byte entry paths
check this after independent proof and before retaining the Program. The scan
covers verified registers, function returns, record fields, array identities
and view sites. It checks the compile deadline before and after the batch.
The conservative upper bound still allows a sufficiently high type limit to
skip the count with zero Fuel debit.

With a one-type quota, the two-module project returns 42 at 3,539,139
compile Fuel. At 3,539,138 the compiler rejects the project before execution.
Both Windows profiles passed 86 configured, 32 catalog and five managed
project cases. All 456 input hashes matched.
Local receipt: `build/restricted-worker/20261121T215712277486Z/receipt.json`.

### Literal image preparation Fuel

Configured project compilation prepays the two 16-row catalog checks
before independent image proof. Freezing the literal image also charges one
unit per literal row, one per validated UTF-8 byte, and one per copied byte.
Each UTF-8 window contains at most 259 bytes, extending a 256-byte cut to
include the rest of a scalar. The copy uses one exact allocation for up to
4,096 bytes. Fuel admission precedes the copy, and compile stop checks
surround the copy and separate the validation windows.

A 260-byte text literal crosses the first cut with a four-byte scalar
beginning at byte 255. The image admission needs 553 additional units.
At 4,781,108 units the fixture returns 77 and emits all 260 original bytes.
At 4,781,107 it returns `compile_limit` with no guest result or output.
Windows development and /O2 each passed 88 configured, 32 catalog, five
managed project and four compile-stop cases. All 456 input hashes matched.
Local receipt: `build/restricted-worker/20261121T221556387417Z/receipt.json`.

### Declaration and return child Fuel

The configured scalar and shared-input compiler pass the same Fuel balance
and deadline into the staged statement and return children. Each semantic
advance spends one unit and checks for a stop before resuming the lexer,
type annotation, expression, binding, or return cleanup. A stop is checked
again before handing the child result back to its enclosing body.
The private staged Engine also checks its deadline inside these children.
Synchronous fallback operands and other child kinds still have their
existing outer checkpoints.

The two-module example spends 151 units on these advances and fits
3,535,226 units in total. With a typed `let` and an arithmetic initializer,
the corresponding fixture spends 208 units on semantic advances and
returns 42 at 3,944,920. At 3,944,919 it fails compilation. Windows
development and /O2 each passed 90 configured, 32 catalog, five managed
project and four compile-stop cases. All 456 receipt input hashes matched.
Local receipt: `build/restricted-worker/20261121T222511913063Z/receipt.json`.

### Control expression Fuel

The `if`, `while` and `for` conditions and the `switch` scrutinee use the
same compile deadline and Fuel balance as the enclosing body. Each Pratt
advance checks the deadline and spends one unit. The enclosing body checks
for a stop again before using the completed expression. Operand helpers
that still perform synchronous work retain their outer checkpoints.

The fixture combines both loop forms, a short-circuit `if`, and an
`Option<i32>` switch. Its four control expressions spend 242 units on Pratt
advances. The full project returns 42 at 9,069,751 units and fails compilation
at 9,069,750. Windows development and /O2 each passed 92 configured, 32
catalog, five managed project and four compile-stop cases. All 456 input
hashes matched.
Local receipt: `build/restricted-worker/20261121T223314171490Z/receipt.json`.

### Scalar assignment and for-post Fuel

Configured compilation passes the deadline and Fuel balance into scalar
assignment right-hand sides, including augmented assignments and grouped
scalar targets. Before emitting the assignment, the compiler checks for a
stop again. For a staged for-post clause it also charges one unit at the
start of each pass. The validation pass prepays one unit per discarded
register and instruction byte before rewinding the temporary IR. A dead
post is still subject to validation and rewind, while re-emission occurs
only when the body falls through or continues.

The control-expression fixture also executes an augmented assignment in a
while body and validates and re-emits another one in a for-post clause.
Together these add 42 Pratt advances, two post-pass units, and 35 rewind
units for three registers and four instructions. The project returns 42 at
9,069,830 compile Fuel. At 9,069,829 it fails compilation with no result or
output. Windows development and /O2 each passed 92 configured, 32 catalog,
five managed project and four compile-stop cases. All 456 input hashes matched.
Local receipt: `build/restricted-worker/20261121T224259752447Z/receipt.json`.

### Place assignment operand Fuel

Array and mutable slice index expressions and scalar assignment right-hand
sides for array elements, slice elements and record fields use the enclosing
compile deadline and Fuel. Grouped destinations use the same operand path.
Each Pratt advance spends one unit, and the compiler checks for a stop before
using the completed operand. Place selection and the old value of a compound
assignment still precede right-hand side lowering. Whole aggregate assignments
and synchronous operand helpers retain their existing outer checkpoints.

The configured-project fixture writes plain and grouped array elements and
record fields, and writes through a mutable slice. Its eight assignment
operands add 245 charged Pratt advances. The project returns 42 at 10,233,116
compile Fuel. At 10,233,115 it fails compilation with no result or output.
Windows development and /O2 each passed 94 configured, 32 catalog, five
managed project and four compile-stop cases. All 456 input hashes matched.
Local receipt: `build/restricted-worker/20261121T225243809492Z/receipt.json`.

### Array literal assignment Fuel

Bare and grouped array literal replacements charge one unit per bounded
classification or Pratt advance. The classifier and scalar operands check
the compile deadline before advancing. List stores prepay two units per
element before the existing validation and copy passes in the dense operand
pool. Repeated stores evaluate a single filler. Named array copies, array
call results and whole-record assignments retain their existing outer
checkpoints.

A configured-project fixture performs a bare list replacement, a grouped
list replacement and a repeated fill. The new work adds 494 units to the
previous balance. At 8,459,525 compile Fuel the project returns 42. At
8,459,524 it fails compilation without publishing a result or output.
Windows development and /O2 each passed 96 configured, 32 catalog, five
managed project and four compile-stop cases. All 456 input hashes matched.
Local receipt: `build/restricted-worker/20261121T230144734151Z/receipt.json`.

### Record constructor assignment Fuel

Whole-record and subrecord assignments pass the same compile Fuel balance
and deadline into constructor lowering. Each leaf-count, initializer,
scalar Pratt or final register-copy advance costs one unit. Grouped
constructor operands and nested constructor arguments share that balance.
The selected destination stays staged until all fields validate and the
final register sequence is ready. Record path resolution, aggregate call
arguments and existing-owner staging still have their outer checkpoints.

The configured fixture replaces a record with a nested constructor and
then replaces its grouped child using the previously stored value. These
operations add 576 units to the previous balance. At 8,693,155 compile
Fuel the project returns 42. At 8,693,154 it fails compilation without
publishing a result or output.
Windows development and /O2 each passed 98 configured, 32 catalog, five
managed project and four compile-stop cases. All 456 input hashes matched.
Local receipt: `build/restricted-worker/20261121T231043943879Z/receipt.json`.

### Record assignment path Fuel

Plain and grouped record destinations and record-value projections in
assignment RHSs debit one unit for each existing path continuation advance.
Field-name scanning, token scanning and preceding subrecord leaf counts
share the enclosing compile balance and deadline. The surrounding compile
discards staged instructions on a stop. Scalar fallback reads and
conditional record operands still keep their existing outer checkpoints.

The scalar place fixture adds 167 advances for its plain and grouped record
destinations and returns 42 at 10,233,283 compile Fuel. The extended
constructor fixture also copies a subrecord through a grouped RHS path. Its
three target and source paths add 274 units, for a total of 9,688,828, and
the fixture returns 42. One less unit in either fixture reports
compile_limit with no result or output.
Windows development and /O2 each passed 98 configured, 32 catalog, five
managed project and four compile-stop cases. All 456 input hashes matched.
Local receipt: `build/restricted-worker/20261121T231847899946Z/receipt.json`.

### Aggregate assignment call Fuel

Calls returning arrays or records into assignment expressions use the
enclosing compile Fuel and deadline in the captured-call continuation.
Each continuation and scalar argument Pratt advance costs one unit. Bare
and grouped call results share this path. A final stop check precedes
returning the staged result to the assignment. Synchronous acquisition
of aggregate and reference arguments retains its outer checkpoints.

The fixture makes a bare and a grouped array-returning call, then a
record-returning call with a captured array and a scalar argument. It adds
224 units to the prior balance. At 12,055,864 compile Fuel it returns 42.
At 12,055,863 it reports compile_limit with no result or output.
Windows development and /O2 each passed 100 configured, 32 catalog, five
managed project and four compile-stop cases. All 456 input hashes matched.
Local receipt: `build/restricted-worker/20261121T232653115707Z/receipt.json`.

### Aggregate call argument preparation Fuel

Captured calls in array and record assignments pass their compile deadline
and balance into argument preparation. Record constructors and nested
aggregate-returning calls use the same balance. Array literal classification,
repeat lowering, range endpoint continuations and scalar Pratt advances spend
one unit per advance. List operands also prepay validation and copying into
the dense IR pool at two units per cell. Static reference expressions and
owner capture helpers retain their outer checkpoints.

The fixture passes a record constructor, a list, a repeat and a slice with
two computed endpoints into an array-returning assignment call. The added
preparation costs 344 units. It returns 42 at 11,138,372 compile Fuel and
reports compile_limit without publishing a result or output at 11,138,371.
Windows development and /O2 each passed 102 configured, 32 catalog, five
managed project and four compile-stop cases. All 456 input hashes matched.
Local receipt: `build/restricted-worker/20261121T233514619868Z/receipt.json`.

### Existing-owner argument Fuel

The immutable aggregate argument shortcut meters local lookup and token
scanning, including grouped names. Mutable array and record snapshots debit
each clone transition before declaring the anonymous capture. Constructor and
grouped array operands also check the deadline and spend Fuel in the bounded
local table lookup. The token continuation prices one unit per advance in
its source profile. The legacy scanner for sources over 4096 bytes charges
one unit at entry.

The fixture passes a grouped immutable array and existing mutable array and
record values to an array-returning assignment. It spends 40 additional
units and returns 42 at 9,819,047 compile Fuel. At 9,819,046 it reports
compile_limit without a result or output. Existing record assignment,
aggregate call and aggregate actual fixtures spend 10, 13 and eight
additional units, respectively.
Windows development and /O2 each passed 104 configured, 32 catalog, five
managed project and four compile-stop cases. All 456 input hashes matched.
Local receipt: `build/restricted-worker/20261121T234437448177Z/receipt.json`.

### Large-source token Fuel

Metered token reads now advance the same bounded scanner when the backing
source exceeds 4096 bytes. Each dispatch spends one Fuel unit and checks
the compile deadline. Successful scans commit the final token state.
Fuel or deadline exhaustion leaves the caller's input state intact. Syntax
errors still expose the same state and byte offsets as the raw scanner.
The project source admission and unscoped literal-size rules are preserved.

The focused fixture compares raw and staged identifiers, comments, error
locations and scoped literal handling in an 8193-byte source. An input
with 8192 spaces followed by a semicolon needs 514 Fuel. At 513 it fails
with the original token state intact. An expired deadline spends zero Fuel
and also preserves that state.

Run python -B tools/verify-lexer-work.py for the five focused groups in
Windows development and /O2. Its isolated build links the production clock
companion so the fixture exercises the metered entry point. Both profiles
passed and recorded their input hashes under build/lexer-work/.

### Configured output statement Fuel

The configured output statement spends the enclosing compile Fuel and
checks its deadline while consuming the call prefix and delimiters, in
the slice endpoint continuation, and before emitting output IR. Each
token or operand continuation advances on the same compile balance.
Static view construction and catalog output operand lowering retain
their existing outer checks.

A local byte array with computed range endpoints emits C and returns 77
at 5,005,871 compile Fuel, up 111 units: 14 for the statement and 97
for the slice and operands. A static byte view emits its original UTF-8
payload at 4,781,217 compile Fuel, up 14 units. One unit less rejects
each fixture with compile_limit and no guest result or output.

Windows development and /O2 each passed 106 configured, 32 catalog,
five managed project and four compile-stop cases. All 456 input hashes
matched. Local receipt: `build/restricted-worker/20261122T001044778738Z/receipt.json`.

### Catalog output statement Fuel

The catalog project's control dispatcher passes compile Fuel and its
deadline into statements and statement blocks, including statement-style
Result arms. Catalog emit consumes the call tokens against that budget
and checks it before creating the byte-literal placeholder and emit IR.
Named byte arguments use the existing bounded local-name lookup. Legacy
value-expression arms keep their existing outer checks.

The literal fixture emits before and returns 77 at 1,757,456 compile
Fuel. A byte input borrowed in a nested block does the same at 1,892,647
compile Fuel. Each takes 17 more units than before. One unit less
returns compile_limit without publishing a result or output.

Windows development and /O2 each passed 106 configured, 34 catalog,
five managed project and four compile-stop cases. All 456 verification
input hashes matched. Local receipt: `build/restricted-worker/20261122T002345974063Z/receipt.json`.

### Static view operand Fuel

Configured output and budgeted reference arguments pass the enclosing
deadline and Fuel into static view lowering. Literal row scans, lexical
name scans, grouping, text conversion, range lookahead and both computed
range endpoints use the same allowance. The range lookahead observes
tokens and leaves endpoint evaluation to the lowering pass. Returned
view calls forward the budget into captured-call lowering.

The grouped text conversion and computed static range fixture emits C
and returns 77 at 4,571,669 compile Fuel, up 128 units. The fixture
emitting a named static view uses 4,781,225, up eight units. One unit
less rejects each fixture with compile_limit and publishes neither
the result nor the output.

Windows development and /O2 each passed 108 configured, 34 catalog,
five managed and four compile-stop cases. All 456 input hashes matched.
Local receipt: `build/restricted-worker/20261122T003344751722Z/receipt.json`.

### Value expression arm Fuel

Budgeted expression lowering passes the enclosing deadline and Fuel
through staged if and switch expressions. The same balance pays for
conditional and arm continuations, nested statement dispatch, scalar
heads and tails, switch pattern tokens, and aggregate tail lowering.
The legacy catalog value-expression driver retains its outer checks.

The grouped if fixture updates a local in one arm and passes its value
to an Option switch expression. It returns 42 at 6,968,977 compile Fuel,
up 477 units. One unit less returns compile_limit with no guest result
or output.

Windows development and /O2 each passed 110 configured, 34 catalog,
five managed and four compile-stop cases. All 456 input hashes matched.
Local receipt: `build/restricted-worker/20261122T004301011863Z/receipt.json`.

### Catalog value expression Fuel

Catalog scalar declarations and returns pass their compile deadline and
Fuel into raw expression lowering. Grouped if expressions and switch
expressions reuse that balance through arm classification, grouped
tokens, scalar tails, nested statements and reverse lexical cleanup.
Both direct and saved host Result switches meter their patterns and
binding lookup. Host invocation argument lowering retains its existing
checkpoints.

The fixture combines a saved Result in an if arm with a direct host
Result switch in the return expression. At 3,232,708 compile Fuel it
returns 77 and emits before. This is 487 units more than the previous
compiler. At 3,232,707 it returns compile_limit and publishes neither
the result nor the output.

Windows development and /O2 each passed 110 configured, 36 catalog,
five managed and four compile-stop cases. All 456 input hashes matched.
Local receipt: `build/restricted-worker/20261122T005326875171Z/receipt.json`.

### Catalog host invocation Fuel

Call resolution, qualified name tokens, argument separators, scalar
expression reads, byte operands and the register packing loop share the
enclosing compile Fuel and deadline. Each binary search probe and argument
packing visit is charged before accessing or emitting the corresponding entry.

The two-call scalar project returns 77 and emits before at 1,757,522
compile Fuel, up 54 units. The grouped Result fixture does so at 3,232,763
units, up 55. At one unit below either limit the broker reports compile_limit
and publishes neither result nor output.

Windows development and /O2 each passed 110 configured, 36 catalog,
five managed and four compile-stop cases. All 456 input hashes matched.
Local receipt: `build/restricted-worker/20261122T010359723763Z/receipt.json`.

### Catalog host statement switch Fuel

Direct and saved host Result switches now meter the statement form's
scrutinee, delimiters, pattern tokens, arm entry, and binding lookup.
Nested catalog blocks also check the deadline and charge dispatch for
each statement and the token advances at the block boundaries.

One fixture switches on a saved Result to assign a local, then switches
directly on the second host call. It returns 77 for the successful reply
and 0 for a typed guest error, both with the sealed output before. The
success threshold is 3,121,840 compile Fuel, up 141 units. At 3,121,839
the broker returns compile_limit with no guest result or output.

Windows development and /O2 each passed 110 configured, 39 catalog,
five managed and four compile-stop cases. All 456 input hashes matched.
Local receipt: `build/restricted-worker/20261122T011236301734Z/receipt.json`.

### Catalog host index token Fuel

The host call index uses the enclosing compile budget for its initial
token, regular advances, and speculative qualified-name scans.
An expired deadline or exhausted budget during speculation stops index
preparation before it can fall back to ordinary scanning.

The scalar fixture with a 192-byte comment inside a qualified host call
returns 77 and emits before at 1,819,336 compile Fuel, up 164 units.
One unit less returns compile_limit and publishes neither result nor output.

Windows development and /O2 each passed 110 configured, 41 catalog,
five managed and four compile-stop cases. All 456 input hashes matched.
Local receipt: `build/restricted-worker/20261122T012019812286Z/receipt.json`.

### Catalog host binding Fuel

Host call index preparation checks the compile deadline and charges the
shared Fuel for each indexed import, alias candidate and catalog candidate.
Spelling comparison checks at most 64 bytes per charged chunk. Absolute
paths with trivia reuse metered token advances to match the canonical scope.

A fixture calls the same import through a 64-byte alias and an absolute path
with a comment. It returns 77 and emits before at 1,794,758 compile Fuel,
up 44 units. At 1,794,757 it returns compile_limit with no result or output.

Windows development and /O2 each passed 110 configured, 43 catalog,
five managed and four compile-stop cases. All 456 input hashes matched.
Local receipt: `build/restricted-worker/20261122T012924043548Z/receipt.json`.

### Catalog signature preparation Fuel

Catalog lowering charges one unit per signature row and one per parameter
before copying the corresponding metadata. Each charge also checks for a
compile stop. The scratch table becomes available to later lowering only
after all rows complete. The preparation stage charges at most 2,112 units
for 64 signatures with 32 parameters each. The one-import, one-parameter
fixture uses two units, down from the previous 4,096-unit batch.

Windows development and /O2 both ran the two-call project at 1,753,616
compile Fuel and returned 77 with sealed output. One unit less returned
`compile_limit` with no result or output. Both profiles passed 43 catalog,
110 configured, and 17 process-command cases with zero net handles.
All 460 verification input hashes matched.
Local receipt: `build/restricted-worker/20261122T042756517801Z/receipt.json`.

### Type quota scan Fuel

When the configured type limit requires an explicit count, both project
compilers charge one unit and check the compile stop before visiting each
register, function return, record layout or field, array row or comparison,
view slot, import row, and used import parameter. They keep the existing
distinct-type rules and the zero-charge fast path above the conservative
upper bound.

The configured two-module example needed 36 units for this scan. It
returned 42 at 3,535,262 total compile Fuel. The one-import catalog example
needed 27 units and returned 77 with sealed output at 1,753,643 total
compile Fuel. One unit less in either case returned `compile_limit`
without guest result or output. Windows development and /O2 each passed
110 configured, 43 catalog, and 17 process-command cases with zero net
handles. All 460 verification input hashes matched.
Local receipt: `build/restricted-worker/20261122T043706149659Z/receipt.json`.

### Configured Program retention Fuel

Configured scalar and shared-byte project compilation now prepays one
unit for reserving the retained slot and one unit per 64-byte block of
each fixed-width copy. The native layout query supplies the widths of the
source snapshot and the stored Program, including its preparation
metadata. The compiler checks for a stop before allocation and after
each ownership operation. If a stop occurs, the unpublished owner is
discarded.

The Windows x64 reservation costs 382 Fuel: one slot reservation, 137
blocks for the source snapshot copy, and 244 blocks for the stored Program
copy. The two-module example returned 42 at 3,535,608 total compile Fuel.
At 3,535,607 it returned `compile_limit` without guest result or output.
Windows development and /O2 each passed 110 configured, 43 catalog, and
17 process-command cases with zero net handles. All 460 verification
input hashes matched.
Local receipt: `build/restricted-worker/20261122T044713062925Z/receipt.json`.

### Catalog Program retention Fuel

The catalog-backed worker prepays three retained allocations and one unit
per 64-byte block of each entry name and the verified IR. The native layout
query supplies the fixed IR width. Compilation checks for a stop before
allocating and after each ownership operation, dropping unpublished owners
if compilation stops.

On Windows x64, `app::start` spends 204 units for retention: three
allocations, two name blocks and 199 IR blocks. The two-call example
returned 77 and sealed its output at 1,753,820 compile Fuel. At 1,753,819 it
returned `compile_limit` without a guest result or output. Windows
development and /O2 each passed 110 configured, 43 catalog and 17
process-command cases with zero net handles. All 460 input hashes matched.
Local receipt: `build/restricted-worker/20261122T050715605576Z/receipt.json`.

### Catalog Engine publication

Final Engine admission transfers the incoming host Program vector directly
into the registry. The bridge restores a valid empty vector to the caller
after entering the owner's admission guard. On denial the transferred vector
is dropped without publishing a Program. The ledger uses the transferred
vector's actual capacity.

Publication now uses one vector allocation instead of two and prepays
120 compile Fuel on Windows x64: one slot allocation, 118 blocks for the
host owner copy into that slot, and one Engine registry entry. Both Windows
development and /O2 returned 77 with sealed output at 1,753,940 compile Fuel
and 162,097 retained Program bytes. One unit less on either boundary returned
`compile_limit` without a guest result or output. Both profiles passed 110
configured, 44 catalog and 17 process-command cases with zero net handles.
All 460 input hashes matched.
Local receipt: `build/restricted-worker/20261122T051821271447Z/receipt.json`.

### Project binding Fuel

Configured and catalog-backed worker sessions share the compile Fuel and
deadline from project path matching through source indexing, header matching
and public entry lookup. Each path comparison, header comparison, and module
or symbol candidate costs one Fuel and checks the deadline. Lowering reuses the
selected symbol and remaining balance. The two-source tests spend seven
additional units: three path comparisons, two header comparisons, one module
candidate and one symbol candidate.

The configured project returned 42 at 3,535,615 compile Fuel. The catalog
project passed admission at 1,753,947. One unit below each boundary returned
`compile_limit` without guest output. A budget that stops at the entry's final
symbol reports the original `start` span in `src/main.brc`.
Development and /O2 each passed 111 configured, 44 catalog and 17 process
command cases with zero net handles and 460 matching input hashes.
Local receipt: `build/restricted-worker/20261122T063532582920Z/receipt.json`.

### Entry cost preparation Fuel

After list and place preparation, configured output Programs reserve one
compile Fuel unit for the verified entry header and two per formal for the
record and array cost scans. The deadline check precedes the charge, and
insufficient compile Fuel stops preparation before the scans and before
retention. The cached guest execution price is unchanged.

The zero-argument configured fixtures use one additional compile Fuel unit.
For the shared-byte `unframe` entry, both Windows profiles returned 1 and
sealed the input body at 4,494,400 compile Fuel, three more than the previous
optimized build. At 4,494,399 each returned `compile_limit` without output.
Both profiles passed 119 configured project, 47 catalog and 20 process
command cases with zero net handles. Local receipts:
`build/restricted-worker/20261122T134311521381Z/receipt.json` and
`build/entry-plan-fuel-4jtc9xfc/receipt.json`.

## Windows verification

Run `python -B tools/verify-restricted-worker.py`. The development and optimized
x64 fixtures use the default 1 MiB reserve and 4 KiB commit stack. They create
temporary zero-capability profiles and grant read/execute to the fixture EXE.
They inspect the suspended Job's one-process, 128 MiB commit, and 500 ms user
CPU limits, reject an ordinary SID and a noninheritable pipe, and reap a
suspended worker without resuming it.

The resumed fixture verifies denial of a parent-readable file and an unrelated
inheritable event handle. It confirms that a marker environment variable is
absent, exchanges bytes over approved pipe endpoints, fails a 128 MiB commit
attempt, and is terminated by Windows after reaching its user CPU limit. Both
profiles observed three additional process handles during cold initialization
and zero net change across the repeat launch and its cleanup.

Local receipt: `build/restricted-worker/20261121T152043609866Z/receipt.json`.

The named-pipe follow-up ran the same native AppContainer fixture in both
profiles. It inspected each live pipe's single logon-SID ACE, one-instance
limit, connecting PID, and inheritance flags. The child exchanged bytes over
all three pipes and the repeat launch again had zero net handle growth.
Local receipt: `build/restricted-worker/20261121T152431466055Z/receipt.json`.

Broader Engine policy enforcement, broker phases and aggregate budgets are
still required for the broader restricted CLI.

### Startup and adapter deadline diagnostics

Set `BROWNIE_WORKER_DIAGNOSTICS=1` for the Windows CLI to record the worker
stage, broker phase, elapsed milliseconds, Win32 status and available child
exit status on stderr. The configured-project check's `--deadline-probe`
option exercises tracing with a 1 ms startup limit on a temporary policy.
It compares the JSON with and without tracing.

One configured-project run with the normal policy logged `stage=launch`
after 4,549 ms with Win32 `ERROR_TIMEOUT` (1460). The broker checks its
startup deadline after AppContainer process preparation and before resuming
the child. A subsequent run passed with the same policy.

Run `python tools/verify-runtime-engine.py --profile all --adapter-diagnostics`
to include native host-adapter stop details in the receipt. In a development
run the 1,000 ms Engine request expired with the adapter in `SEND`. The OS
still reported the child as active. The adapter had transferred 0 of 78 bytes
and had no pending I/O. The stop occurred before the first request write.
The same development executable passed on rerun, and the optimized profile
passed with the same limits. Local receipts:
`build/runtime-engine/20261203T043513105650Z/receipt.json` and
`build/runtime-engine/20261203T043732158101Z/receipt.json`.

### Startup phase timings

`BROWNIE_WORKER_STARTUP_TIMING=1` reports pipe and event preparation, the full
suspended-process preparation, its `CreateProcessW` call, and the wait after
resume for the worker's `READY` frame. Times are in microseconds. The `resumed`
and `ready` fields identify which checkpoints the broker observed. The
`prepared` and `reaped` fields confirm successful suspended-process creation
and completion of broker cleanup. Deadline
diagnostics include the same timings if the broker was reached. The
configured-project check's `--startup-metrics` option also verifies that
enabling the report preserves the normal JSON result.

On Windows x64 the configured project returned 42 under its normal policy.
Pipe and event setup took 198 µs, `CreateProcessW` took 472,823 µs, and the
worker's `READY` arrived 27,172 µs after resume. The temporary 1 ms startup
probe spent 211 µs on pipe and event setup and 465,365 µs in `CreateProcessW`.
The child was still suspended when the broker observed expiry. Both runs kept
identical JSON with and without tracing.

The Engine harness's `--adapter-diagnostics` records pipe setup,
`CreateProcessW`, the wait for the entire request write and the wait for the
reply header. The last two intervals accrue up to the stop when their
checkpoint is missing. The `sent` and `header_ready` flags distinguish
completed intervals from such partial observations.

The development Engine hit its real 1,000 ms request deadline while the
adapter was still in `SEND`. Pipe setup took 852 µs and `CreateProcessW`
took 2,774,267 µs. The child was active when the Engine stopped the adapter,
and the request had transferred zero bytes. The detailed observation is in
`build/runtime-engine/20261203T051347535277Z/receipt.json`. Re-running the
same executable with the same limits passed. Its successful round trip
spent 5,960 µs in `CreateProcessW` and 35,224 µs waiting for the reply header.
The optimized profile passed with 54,794 µs in `CreateProcessW` and 38,285 µs
waiting for the reply header. Its local receipt is
`build/runtime-engine/20261203T051545678466Z/receipt.json`.
