# Brownie C SDK 2.0.0 on Linux AMD64

This development SDK targets trusted hosts evaluating pure integer and read-only
byte rules. Install it under its own prefix. The root CLI stays at 0.73 and
the [ABI 3 SDK](abi3.md) stays at 1.59.0.

## Build and verify

Follow [toolchain setup](../engineering/toolchain-setup.md#linux-amd64)
for Fairy C 2.88.0. Both builds print the build directory first.
The verifier uses GCC, Rust, Python jsonschema and referencing.

```sh
mkdir -p build
python3 -B tools/build-abi3.py --abi 3 --optimized >build/old.log
python3 -B tools/build-abi3.py --abi 4 --optimized >build/new.log
old="$(head -1 build/old.log)/sdk"
sdk="$(head -1 build/new.log)/sdk"
python3 -B tools/verify-abi3.py "$old"
/usr/bin/python3 -B tools/verify-abi4.py "$sdk" --previous "$old"
```

Check receipt.json for the target, version, ABI, compiler revision, Fairy
source digest and library SHA-256. Link with `-I"$sdk/include" -L"$sdk/lib"
-l:libbrownie.so.4` and make that library visible to the loader. The sole
function export is bc_get_api_v4. Pass revision 4 and sizeof(bc4_api), check
the status, returned size and feature bits. See the [C API](../../include/brownie_v4.h),
[host example and assertions](../../tests/embed/abi4.c) and
[Rust crate](../../bindings/rust-v4/src/lib.rs). The build shares private
Fairy compiler and VM code with ABI 3. The loader needs no ABI 3 library.

## Migrate and roll back

Keep the previous executable, original sources, project, deployment, policy
and run file together. From a directory with an existing pure project/1 or
project/2 and its relative source files, use a fresh name for each output.

```sh
cli="$sdk/bin/browniec-sdk"
"$cli" migrate old.json >candidate.json
"$cli" inspect candidate.json >deployment.json
"$cli" analyze candidate.json
"$cli" review candidate.json revised.json >review.json
```

Review compares two project/3 source snapshots. Inspect each candidate to
check compilation. Migration creates only a project. Recompute the budget,
review the new identity and issue a fresh policy and run request using the
[version 3 schemas](../../schemas/v3). For example, a policy for a proven
i32 rule can use the following shape. Replace the digest and workspace
with analyze output. Choose an approved generation, deadline and fuel bound.

```json
{
  "schema": "brownie.policy/3",
  "deployment_digest": "<64 lowercase hex characters>",
  "generation": 1,
  "capabilities": [],
  "require_proof": true,
  "limits": {"fuel": 1000, "deadline_ms": 500, "input_bytes": 4, "workspace_bytes": 65536}
}
```

For run.json use brownie.run/3, the same deployment_digest and generation,
and limits containing only fuel, deadline_ms and input_bytes, each within
policy. Pass a decimal integer or the path to a binary input file.

```sh
"$cli" run candidate.json --deployment deployment.json --policy policy.json --run run.json --input 29999
```

The native digest is the program_digest. It hashes the ASCII domain
`brownie.deployment/3|typed/1|pure|fuel/3|` followed by the prior framed
program digest in lowercase hex. File approvals separately bind the full
deployment using SHA-256 of sorted compact JSON. Only the trusted host can
issue approvals. The CLI creates a fresh domain per run. Persist revocations
in the host and restore them before admitting plans in a new domain.
For rollback, drain or cancel new invocations and direct traffic back to
the retained ABI 3 host after checking that its approval remains valid.
Never reuse policy files, handle values or fuel measurements across ABIs.

## Execution and limits

- Accept i32 to i32 and i64 to i64, including framed scalar projects
  (same member encoding as bc3_api.compile_project), and one read-only
  byte slice up to 1 MiB to i32. Single-source entry is main::evaluate.
  Supply signed little-endian integer buffers and zero reserved fields.
- Compile once, describe the signature and workspace, then analyze with
  NULL and zero capacity before allocating nodes. Follow node IDs, not
  array positions. BC4_NO_NODE is the missing edge. Reasons 0 through 3
  mean finite, cycle, proof limit and unsupported. Byte proofs are unknown.
  Strict approval requires a proven bound covered by the actual run.
- Fuel 3 charges one per scalar block plus operations (call 8, division
  and remainder 4, other operations 1 each). Blocks have at most 16
  instructions. Byte admission charges one per started 32 bytes plus two
  entry units in addition to the verified VM work. Byte operation prices
  retain the existing model. Fuel is capped at 16 million per row.
- The domain retains a revocation watermark per program digest even after
  recompilation. Routes start at epoch 1. Replacement checks epoch, domain,
  signature, proof requirements and increasing generation for the same
  program. Choose drain or revoke-old. Invocations pin the accepted plan.
- Execute borrows input until return. Submit snapshots input. Resume on
  any thread with one active driver. A yield or short buffer preserves the
  original deadline (up to 60 seconds). Byte execution schedules one whole
  row with internal stop checks. Cancel requests a stop. Resume to observe
  it or release the invocation after all active calls return.
- Batch accepts 1–64 rows with the same per-row limits. Host failure
  publishes no batch results. Guest traps publish metadata and leave
  the corresponding value buffer untouched. Release each owned handle once.
- The public proof buffer is variable length. The private compiler still
  has a 4096-byte source limit and 256 instruction slots. Workspace covers
  the invocation, VM bank, planned scratch and input copy. It excludes
  compiler storage, process memory, allocator overhead and host buffers.
  ABI 3 bulk scheduling and tuning remain available through the old SDK.
  No throughput improvement is assumed.
