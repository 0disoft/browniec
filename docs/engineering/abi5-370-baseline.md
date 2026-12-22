# 3.70.0 pre-migration baseline · Ubuntu AMD64

The compatibility anchor is the existing 3.70.0 SDK. The
[handoff](abi5-370-handoff.md) records its support limits and two consumer
archives. The separate recovery kit preserves the source snapshots, installed
compiler, full SDKs, test evidence and build dependencies. Store this private
kit separately from any checkout and compare the checksum against this
document before extracting it. The adjacent checksum file detects corruption
but is not an independent trust anchor.

## Identity

| Item | Value |
|---|---|
| Brownie C | `b2e7fdd0c3393e1787552c59dcda6bde8f2bd185` |
| Fairy C 3.30.0 | `2359bd86574a09bbcdf7eb06ede4ccc4f3b08fbf` |
| Contracts | ABI 5, rule 3, Fuel 4, Fairy language 21, SDK 2.0.0 |
| Compiler SHA-256 | `cd888f38697a4fcdb2036b4bb9fcc4af411915a45df8ebfa9752ac2796432099` |
| Frozen manifest SHA-256 | `18fb8d9d05ae6b35952a56c02c40e9ac2152bfa031a0aa034e7eb15b1c250979` |
| Recovery kit SHA-256 | `633034aaef620506d523df8ae8e383705e87ebb7dadd239ff9881293e24848cd` |

The SDK manifest pins 286 entries under native, reference and web, including
modes and link targets. The kit also retains the staged engines, emitted C,
bindings, runtime, original 3.60 rollback payload, the two consumer archives,
Playwright, a local Go module proxy, Emscripten and LLVM packages, and
the exact Frames test module. No machines or user profiles are included.
The two Git packs contain just the selected commits and trees.

## Restore into a new directory

Use Bash in the directory holding the archive and sidecar. Compare the
reported hash with the table before extracting. Choose unused paths.

```bash
set -e
name=Brownie-C-v3.70.0-baseline-linux-amd64
sha256sum -c "$name.tar.gz.sha256"
sha256sum "$name.tar.gz"
mkdir -m 700 recovery
tar -xzpf "$name.tar.gz" -C recovery
kit="$PWD/recovery/$name"
out="$HOME/brownie-370-restored"
bash "$kit/restore.sh" "$out"
cd "$out/browniec"
bash "$kit/verify.sh"
bash "$kit/rebuild.sh"
```

Use a normal local filesystem with at least 8 GiB free. Check the user's
temporary space quota separately. The first full checkout in a quota-limited
temporary directory exhausted that quota. Restoring on the home volume
worked. Use paths without spaces. The kit README and evidence/host.txt
list prerequisites. Host GCC, Python, Rust, Go, Node, TypeScript, Chrome,
system libraries and standard Unix tools remain external. The compiler
executable is pinned. The recorded Go version for the web adapter differs
from the compiler bootstrap version specified by toolchain.json.

## Evidence and comparison rules

See the [migration contract register](abi5-370-contracts.md) for the ABI, schemas and bindings.

See the [phase benchmarks](abi5-370-benchmarks.md) for paired comparisons and profiling.

- The [native baseline](abi5-370-native-baseline.csv) preserves 880 pairs
  in 22 conditions with LF line endings. The kit keeps the original CSV and
  both raw text files. The two columns time byte-identical Linux native
  libraries, including the same CPU dispatch. The reference SDK lacks the
  stream extension. These measurements do not estimate compiler speedup.
- Build [scalar](../../tools/bench-abi5-scalars.c) and
  [packet](../../tools/bench-abi5-packets.c) drivers with GCC -O2 and
  the installed headers. Use CPU 2 and thread CPU time. The scalar keys
  encode rule, range flag and batch flag, with 4,096 rows per block.
  Packet keys encode workload and input bytes. Each driver discards
  four warm-up pairs and records 40 alternating pairs per condition.
- Keep the [browser timing samples](abi5-370-measurements.json) separate.
  On restoration compare contract outcomes and supported vectors, never
  require identical timings, temporary paths or verification timestamps.
- The final commit added three lines linking the handoff after the native
  and reference SDKs were packaged. The kit records this difference in
  prepackage.patch. Its rebuild script applies the documentation delta only
  to a disposable source export and checks the input against the frozen
  guide before building. Source commits and generated artifacts stay intact.

## Recovery observations

On Ubuntu 26.04.1 AMD64 the first archive extraction with an ordinary 022
umask changed the permissions of 279 SDK files. Inventory validation
rejected that copy even though all file hashes matched. Use GNU tar with
`-p` in a private directory to preserve the approved metadata.

A new source build also inherits the host creation mask. The kit compares
all regular file hashes, executable flags and symbolic link targets before
applying the original group and other read/write bits in a separate
package. It preserves the raw rebuild and checks the final inventory
against the original verified manifest. No rebuilt binary is substituted
from the preserved SDK.

The restored suite reproduced 58 native checks, 24 browser snapshot cases
and nine typed recordings. Native reference and typed browser parity,
rejected candidate activation, the 3.60 handoff and rollback, and the
Frames CPU batch fixture passed. These checks ran on the same Ubuntu host
in a fresh filesystem tree. They do not certify another operating system,
an independent machine or a new compiler.

The final archive passed checksum verification and a clean restore of
both source trees and all 286 SDK entries. The rebuilt files matched
the baseline bytes, executable bits and links. Packaging restored group
and other read/write bits on 281 files, after which all 286 entries
matched exactly. The original compiler was reused, not bootstrapped.
