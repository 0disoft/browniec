# Verified local SDK bundles in 3.40

Use a trusted Ubuntu AMD64 checkout and the [web toolchain](abi5-web.md).
All commands are local. There is no upload, public release or automatic
activation. The default builders still update build/sdk5, build/sdk5-reference
and build/web5 for development. The bundle commands leave those links alone.
The repository's ./brownie wrapper follows the development link.

## Stage and verify

Choose an unused directory. Run from the repository root.

```sh
candidate=build/candidates/3.40-01
python3 -B tools/abi5-bundle.py build "$candidate"
python3 -B tools/abi5-bundle.py verify "$candidate"
```

The build command runs the following individual builders. Use either the
wrapper or these commands. Keep .build for the staged engine checks.

```sh
python3 -B tools/build-abi5.py --candidate "$candidate"
python3 -B tools/build-abi5.py --reference --candidate "$candidate"
python3 -B tools/web/build.py --candidate "$candidate"
```

Verification checks the build contract, relocated SDK, Chrome and Linux
reference comparisons. The browser checks use explicit paths. To diagnose
a candidate without issuing an approval manifest, run individual checks.

```sh
python3 -B tools/web/verify-build.py --candidate "$candidate"
/usr/bin/python3 -B tools/verify-abi5.py "$candidate/native"
node tools/web/verify.cjs --sdk "$candidate/native" --web-dir "$candidate/web"
python3 -B tools/verify-abi5-reference.py "$candidate/native" "$candidate/reference" --web-dir "$candidate/web"
```

Only the complete verify command writes bundle.json. It invalidates the
previous result before starting, compares the payload before and after
the checks, and publishes the manifest by rename. A failure requires a
fresh verification. Review both SDK receipts, web build identity, file
hashes and modes, schema files, capabilities, unsupported profiles,
test summaries and verifier hashes. Freshness is based on content and
verification code. The UTC timestamp is informational. Keep the reviewed
manifest SHA-256 separately. A digest does not authenticate its issuer.
Use operator-owned directories, trusted inputs and one writer. The tool
uses advisory locks and makes no power-loss durability guarantee.

## Per-target evidence in 3.41

The additive target_declarations field contains the packaged brownie.targets/1
document. The target_verification field partitions every target's vector IDs
into verified, unsupported and unverified. Native supplies the observed
baseline. Reference, scalar, direct, worker and (since 3.44) typed-worker
must agree on every eligible
event. A missing event or comparison error aborts verification. Unsupported
means explicitly outside the declared interface or fixed source set.
Typed Worker checks both ordinary and packed calls against the same
events. Supplemental unsigned boundary checks do not change the 33 IDs.
Single-worker still has separate browser checks without full event
comparison. Its eligible vectors remain unverified.

The older capabilities.web_unsupported field still lists only direct
scalar exclusions. Older bundles without the two new fields have no
per-target evidence. Edit tools/abi5/spec/targets.json and run
`python3 -B tools/abi5/contracts.py --write` before rebuilding all parts.
The generator checks every parity profile and derives the C and JavaScript
type tables from ABI tags in contract.json.

## Explicit local switch

Supply the digest approved by the operator. Keep the installation root
separate from the candidate tree. The following examples assume the
operator has set REVIEWED_SHA256 and later PREVIOUS_SHA256 explicitly.

```sh
root=build/local-deployment
python3 -B tools/abi5-bundle.py activate "$candidate" --root "$root" --approve "$REVIEWED_SHA256"
python3 -B tools/abi5-bundle.py status --root "$root"
```

Activation validates the reviewed files and verifier fingerprint, copies
the native, reference and web payloads into a new directory under releases,
then checks the copy before replacing the single current symlink. Keep
published files immutable. Neither execution defaults nor performance
options are switched by this command. The reusable native workspace and
single-Worker movement remain opt-in.

Resolve current once when creating a session. Use that fixed path for the
native library, schemas, Worker entry points and JS imports. Serve the web
directory at a URL containing the session directory name. Never serve
successive module requests from the mutable current URL. Load one Linux
profile per process. Stop admitting work on the old session, drain or
cancel outstanding ticks, then close Workers and drop old plans. The
embedding host owns this lifecycle. A symlink switch cannot interrupt
already loaded code.

## Rollback

Review the previous entry returned by status and confirm its approved
digest. Rollback validates that historical payload against its saved
manifest, even if the current checkout has newer verifiers. It copies
the prior bundle to a fresh session directory and replaces current.
The displaced release becomes the next rollback target. All older
directories remain available to pinned sessions.

```sh
python3 -B tools/abi5-bundle.py rollback --root "$root" --approve "$PREVIOUS_SHA256"
```

Start a new process or Worker and approve the selected rules again using
the appropriate policy. Do not reuse handles or replay interrupted work.
An SDK rollback has no effect on external side effects.

## Rehearsal

```sh
python3 -B tools/verify-abi5-bundle.py "$candidate" --previous "$previous"
```

Use a trusted previously verified bundle. Omit --previous to rehearse
with two copies of the candidate. The test uses a temporary installation,
runs Chrome against switched and restored paths, and deliberately breaks
a Worker in a disposable copy. Its failed Chrome subprocess is expected.
No real installation is changed.

## Ubuntu rehearsal, 3.40.0

The staged 3.40.0 Linux AMD64 candidate passed 52 SDK checks, the
build contract, Chrome 159.0.8154.112 and all supported comparisons
(33 reference, 32 typed web, seven each for direct and Worker movement).
Typed web u64 remains unsupported. The verified manifest SHA-256 was
`6a42b2decedff016589edbaac9c605289ac165aef41480ad8e928e4a3539add6`.
A fresh run produces a new timestamp and digest.

A disposable rehearsal used the previous 3.39.0 payload with its
matching source and the path-aware verifiers. It switched to 3.40.0
and rolled back to a new 3.39.0 directory. Chrome approved new plans
on each switched path. Mixed files, a stale verification fingerprint,
pointer replacement failure and Worker startup failure all blocked
activation. Development links stayed unchanged. Long-running host
session draining and remote deployment were outside the rehearsal.
