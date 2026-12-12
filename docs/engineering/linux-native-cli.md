# Linux AMD64 native CLI

## v0.51.0 ARM64 groundwork

The Linux worker selects the seccomp audit architecture at compile time for
AMD64 and little-endian, LP64 ARM64. The syscall and descriptor rules are shared.
Unsupported ABIs fail the native C build. The existing
[`linux_input_worker_host.c`](../../tests/native/linux_input_worker_host.c)
gate passed at `-O0` and `-O2` on both AMD64 and ARM64. It covers allowed
results, seccomp denial, broker deadlines, malformed results and child reaping.

For the ARM64 run, Ubuntu 26.04.1 WSL2 hosted GCC 15.2.0 and QEMU 10.2.1
using TCG. The guest used the Debian `6.12.117+deb13-arm64` kernel and
Ubuntu glibc 2.43. The worker gate ran as UID 65534 with no new privileges
in a guest with no network interface. From the repository root, with the
Ubuntu ARM64 cross toolchain and sysroot installed, build each gate using:

```sh
for opt in 0 2; do
    aarch64-linux-gnu-gcc -std=c11 -Wall -Wextra -Werror -I. -O"$opt" \
        tests/native/linux_input_worker_host.c -o "build/worker-arm64-O$opt"
done
```

Run both resulting ELFs on an ARM64 Linux kernel. A userspace-only emulator
does not verify the kernel's seccomp behavior.

Full ARM64 delivery is blocked on the Fairy C target. The pinned v0.39.0
source (`f08bfdbc64378eb7de3378a2d11851bd709fa4fe`) was bootstrapped as an
ARM64 executable with Go 1.27.1 and ran in the guest with SDK 0.9.0 and
`modified: false`. The following command on the Brownie workspace stops
before invoking GCC:

```sh
fairyc experimental build-workspace --target aarch64-linux-gnu --cc gcc \
    --profile low --output build/browniec-arm64 --locked
# ARM64 preview supports generated C inputs only and cannot use fairy.linux.json
```

Fairy C's `internal/cli/workspace_native.go` must admit the Linux companion
manifest, including its private functions and source inputs. Separately,
`experimental emit-workspace-c --target aarch64-linux-gnu --locked` on the
engine project staged by `tools/embed_sdk_build.py::prepare_engine` stops
at `std::vec::commit_raw`. The target must admit and link the existing SDK
vector operations, including `fy_private_vector_commit_push_v0` (see Fairy C's
`internal/cbackend/vector_runtime.go`). The CLI also needs the Linux companion
symbols admitted through the target's native support linkage.

The vector failure also reproduces in a standalone Fairy C workspace after
`fairyc check`. Locked C emission succeeds for AMD64 and fails for ARM64:

```fairy
module main;
import std::vec as vec;
fn i32 main() {
    var vec::Vec<i32> values = vec::empty<i32>();
    return switch (vec::push<i32>(ref mut values, 7)) {
        case .ok(_): { 7 }
        case .err(_): { 2 }
    };
}
```

Once a compiler candidate addresses both paths, build and run the CLI and
ABI revision 2 SDK on a physical ARM64 host. Validate allow/deny and reaping
with `tools/verify-linux-cli.py --configured-isolation` and the native gate,
then verify the SDK clients, exported symbols, ELF machine and archive
identity before adding ARM64 to the public toolchain and release matrix.

## v0.45.0 isolated i32 rules

`eval-i32 SOURCE N --isolated` uses the scalar broker already used by
`eval-i64`. The parent snapshots up to 4096 source bytes and sends the
signed argument and Fuel to the seccomp child. The child uses the i32
compiler and VM. The broker waits for EOF and clean exit before returning
the result for i32 schema, value and location validation in the CLI.

On Ubuntu 26.04.1 WSL2 AMD64 (kernel `6.18.58.1-microsoft-standard-WSL2`,
glibc 2.43), Fairy C v0.39.0 and Clang 21.1.8 built locked development and
optimized CLIs. Both passed `tools/verify-linux-cli.py EXE
--configured-isolation` and the v0.44.0 CLI comparison. The i32 cases cover
signed bounds, overflow and its source offset, Fuel, host import rejection,
SIGINT, the five-second deadline and unexpected child exit. The last three
cases also confirm that the worker has been reaped. The standalone native
worker gate passed with Clang `-O0` and `-O2`.

## v0.38.0 independent Linux guest

The Linux AMD64 CLI and SDK archives from `aa83b265` passed on Debian
13.8 with kernel `6.12.121+deb13-cloud-amd64`, glibc 2.41, 4 KiB pages
and ext4. QEMU 10.2.1 used KVM and booted the cloud image's own kernel
and initrd directly. The VM had no network interface other than loopback,
and the checks ran as UID 65534 with no new privileges. Python 3.13.5
ran the verifiers. There was no C compiler, Go or Fairy C in the guest.

The installed CLI passed the complete configured-isolation gate, including
file and stdin input, rooted project files, configured and batched workers,
host reply replay, process adapters, cancellation and worker cleanup.
The SDK archive passed the prelinked byte-output and typed host-reply
examples. The SDK verifier also rejected an executable that exited
successfully without reporting either SDK result.

On the first candidate, glibc 2.41 seeded its allocator during the
isolated scalar worker's first allocation. The already-installed seccomp
filter killed that `getrandom` syscall and the CLI reported `worker_io`.
Worker setup now performs and releases an allocation under its resource
limits and before the filter is installed. The filter still disallows
the syscall during guest work.

The [release guide](../ops/release.md#v0380-verified-linux-amd64-configurations)
records the verified combinations and compiler-free commands. The
[validation record](../../VALIDATION.md#v0380-linux-amd64-runtime-coverage)
identifies the exact archives and the ABI checks.

## v0.4.0 independent Linux guest

The released AMD64 CLI and SDK passed on Ubuntu 24.04.5 LTS userspace with
its `6.8.0-155-generic` x86-64 kernel, glibc 2.39 and 4 KiB pages. QEMU 8.2.2
used KVM, a separate guest kernel, an Ubuntu root filesystem in an initramfs,
and `-nic none`. The checks ran as UID 65534 with no new privileges. Their
working directory was on guest tmpfs. The Ubuntu root filesystem image digest
was `sha256:168a88cc61bdd95c8f871e3903d4e0a525e340c2b28a70dadd6d1503ecc7c391`.

The [v0.4.0 native release evidence](../evidence/v0.4.0-native-release.md)
records the archive digests. The CLI ran the answer, a byte-input project,
and the isolated single-source byte entry from a regular file and stdin. All
returned 77. The unsupported isolated invocation returned exit 4 and
`unavailable`. The SDK linker symlink was preserved, and the prelinked C host
ran the byte-output and typed host-reply examples against the released
`libbrownie.so.2`. Both returned 77. The guest had no C compiler or Python.

The full CLI suite and SDK host lifecycle regressions were also run on
Ubuntu 26.04.1 WSL2. The independent guest establishes a second runtime point
for the stated cases. Other distributions, earlier kernels and glibc, native
installation and filesystems beyond the tested guest fixtures need their own
evidence.

## Build and runtime integration

The Brownie build targets Ubuntu on WSL. It uses an explicit
[Linux application manifest](../../fairy.linux.json), SDK stage0.89, and
the same Fairy source and lock as Windows. The
[public Fairy C v0.31.0 pin](toolchain-setup.md#fairy-c-v0310-source-bootstrap)
supplies same-build support for the Linux C companion. The preview.5
diagnostic and Clang checks below record the historical baseline.
The native Engine uses BOOTTIME ticks and a per-thread identity on Linux.
The generated Fairy declarations and the C bridge come from the same build.

### Optimized build deadline

On Ubuntu 26.04.1 WSL2 with Clang 21.1.8 and glibc 2.43, the `v0.15.0`
source bootstrap built the locked optimized CLI on ext4. The complete build
took 75.49 seconds, including work outside the C toolchain deadline. This
run used the same cache directory as the distribution probe. The earlier
build with the official `v0.15.0` distribution completed with an empty cache
in 83.25 seconds. The source-built CLI passed
`verify-linux-cli.py --configured-isolation` and `verify-interactive-cli.py`.

With Fairy C `v0.9.0`, a development build from WSL ext4 and the complete
configured-isolation CLI gate passed on Ubuntu 26.04.1 WSL2 with Clang
21.1.8. The same development build on `/mnt/c` reached the driver's shared
60-second deadline. The first optimized attempt on ext4 also reached that
deadline. The probe measured 30.00 seconds of C compilation and linking
for the successful development build and 59.25 seconds to the last logged
event for the optimized attempt.

The optimized CLI following the worker and conditional replacement changes
also passed the complete configured-isolation gate. An isolated diagnostic
compiler with a 180-second partition deadline populated ccache 4.12.3. The
public `v0.9.0` compiler then built with 31 direct cache hits out of 31
cacheable calls and 2.37 seconds of C compilation and linking. The
diagnostic and public-pin artifacts were byte-identical, with SHA-256
`e98885420c1789995c6403950f476fea7d32f1c0a20a223fa84fec907cb18a6f`.
The optimized cold build still depends on the host completing the full C
compile and link within the public compiler's 60-second deadline.

For the v0.12 Engine initialization work, the locked development CLI and
the Linux C SDK passed on Ubuntu 26.04.1 WSL2 with Clang 21.1.8. Two cold
optimized builds hit the same shared deadline in partitions 15 and 16.
The isolated 180-second diagnostic compiler populated a fresh ccache with
33 cacheable compiles. The pinned Fairy C v0.9.0 then built with 33 direct
hits and used 1.67 seconds for C compilation and linking. Both optimized
executables had SHA-256
`ad5a7536dfdf40cdc36cea0183264a1d3936579a94e271045d0f46c626cff681`.
The development and pinned optimized CLIs passed `verify-linux-cli.py
--configured-isolation`, `verify-interactive-cli.py`, and the 19 legacy CLI
comparisons against the released v0.10.0 executable. The development SDK
preserved all 12 versioned exports and returned 77 in all four old and
new host/library combinations.

At Brownie C `3e402e17`, the pinned Fairy C `v0.1.0-preview.6` built an
optimized CLI using Clang 21.1.8 on Ubuntu 26.04.1 WSL2
(`6.18.58.1-microsoft-standard-WSL2`, glibc 2.43). The complete CLI
regression including configured project isolation passed. The compiler
driver handled 28 translation units and one link, with four compiler
workers. The repeated generated header was 1,563,649 bytes.

| Same locked Brownie source and Clang flags | Entire build | C compile and link span | Result |
| --- | ---: | ---: | --- |
| Pinned Fairy C, 12 CPUs available | 62.84 s | 35.37 s | Success |
| Pinned Fairy C, one CPU available, four workers | 84.63 s | 57.47 s to last logged event | Shared 60 s deadline, exit 6 |
| Diagnostic Fairy C, one CPU available, four workers | 155.91 s | 129.68 s | Success |

The release pin applies one deadline in Fairy C
`internal/cdriver/linux_partition_build.go::buildLinuxPartitions` for
writing C inputs, compiling all partitions and linking. Frontend lowering
and emission precede it. On one CPU, four compile calls started without
returning before the deadline and the link never started. The driver named
`part_12.c` in this run, while earlier failures named later partitions. A
source archive of Fairy C `740fa587` built in isolation with only this
partition deadline and its diagnostic changed to 180 seconds completed
all 28 compiles and the link on the same single CPU. Its ELF was byte
identical to the successful pinned build. Both artifacts passed
`verify-linux-cli.py --configured-isolation`. Their SHA-256 was
`26b012a65950c9dc80b9bca3b981748ca8b9206b2669c083b97d9eab98a36bc8`.
GCC 15.2 on the same WSL host also hit the pinned shared deadline
with 12 CPUs available. The diagnostic driver completed that build in
177.27 seconds, including 122.72 seconds for C compilation and linking,
and passed the same configured-isolation CLI regression.
The timeout experiment uses a diagnostic compiler. Release packaging
continues to use the public compiler pin.

Capture per-partition start times, exits and exact C arguments with the
probe. Time to the last logged event can be shorter than the cancellation
deadline because canceled compilers do not write exit records.

```sh
python3 -B tools/probe-linux-native-build.py --fairyc ./build/toolchain/fairyc \
    --cc clang --profile optimized --report build/opt-probe
python3 -B tools/verify-linux-cli.py build/opt-probe/browniec --configured-isolation
GOMAXPROCS=4 taskset -c 0 python3 -B tools/probe-linux-native-build.py \
    --fairyc ./build/toolchain/fairyc --cc clang --profile optimized --report build/opt-probe-one-cpu
```

To compare a cold build with immediate cache reuse, run the same pinned
compiler in the same checkout and environment with a fresh private cache.
Give each run a separate report directory and use the same cache directory.

```sh
python3 -B tools/probe-linux-native-build.py --fairyc ./build/toolchain/fairyc \
    --cc clang --profile optimized --cache cold --cache-dir build/probe-cache --report build/probe-cold
python3 -B tools/probe-linux-native-build.py --fairyc ./build/toolchain/fairyc \
    --cc clang --profile optimized --cache warm --cache-dir build/probe-cache --report build/probe-warm
```

Compare executable hashes, partition preprocess and compile counts, link
time and total wall time. The time before the first wrapped partition call
also contains compiler startup and build setup. Preprocessing and compilation
can overlap, so their wall spans cannot be added. A cold failure can leave an
incomplete cache. Keep both statuses in the build record.

## Input and worker lifecycle

The Linux native reader snapshots regular files and bounds pipe input by
length and deadline. An anchored project opens relative members with
`openat2`, stays within the directory and mount, and rejects symlinks and
multiple links to a member. Project collection requires Linux 5.6 or newer.
The manifest is read through the same open directory descriptor. Configured
file output uses an unnamed temporary inode and publishes from its open
descriptor without replacing an existing destination. That file sink
requires a filesystem with `O_TMPFILE` support.

Ordinary runs with `--input` or `--stdin` finish compilation and acquisition
before forking. The child inherits both immutable snapshots. The file is
closed before launch. The child runs the same retained or tagged Fairy VM
used by the CLI and sends only the bounded scalar result over a socketpair.
The broker checks EOF and successful `waitpid` before parsing and rendering
the result. It uses a parent-only `pidfd_open` exit notification once a
result reaches EOF. If the notification is unavailable, the broker keeps
the timed `waitpid` loop. `SIGINT` stops publication, terminates and reaps
the child. A parent-death signal terminates the child if its parent disappears. This path
executes trusted local programs with the parent's operating-system identity.
Linux supports `browniec run SOURCE --isolated --input FILE` and the
equivalent `--stdin` form for single-source byte entries. Source compilation
and input acquisition happen in the parent. The worker closes inherited file
descriptors apart from the result socket and enables no-new-privileges and an
AMD64 seccomp allowlist before executing guest IR. The allowlist covers
anonymous memory, the clock, process and thread IDs, process exit and the result
socket. Filesystem, process creation and new network sockets are denied.

The worker limits address space to 256 MiB, CPU time to two seconds before the
soft limit and three before the hard limit, and broker wall time to five
seconds from launch. A tighter inherited process limit still applies. Setup
requires Linux `close_range` and seccomp filter support and fails closed with
`unavailable`. An incomplete result or abnormal exit returns `worker_io`.
Expiry of the broker deadline returns `deadline`. The result becomes visible
only after EOF and clean child exit. Direct Linux `worker` and
unsupported isolated profiles return unavailable. Ordinary configured
project execution and precomputed host replies use the in-process Engine.

Explicit policy-configured projects can use the same isolated transport with
a non-tagged shared-byte i32 entry and explicit file or pipe input. The parent
does the anchored compile before acquiring input. The child compiles the
same immutable source and policy snapshots in a fresh Engine after seccomp
setup, preserving Engine thread ownership across the fork. The result frame
uses the project wire's original source offsets and permitted output lengths.
Only the parent may publish, after frame validation, EOF and a clean reap.

The configured worker applies the tighter of the policy and the native
address-space limit, with a procfs check of inherited mappings. Startup
readiness, result inactivity and post-EOF shutdown have separate policy
limits inside the session deadline. The single-threaded worker's CPU
allowance also caps its wall time. Guest execution uses the configured
Engine limits. The five-second native ceiling still applies.

The configured process-adapter route uses the same parent validation and
project worker implementation as Windows. It forks with a frozen project
request after policy and import authorization. A private socket carries
revision-1 BCWK frames with per-session identity, consecutive sequence and
correlation, and a bounded result. Only the brokered worker may receive on
that socket. The parent checks the frame and the selected import before
starting the adapter. Its reservation includes worst-case worker and
adapter wire bytes, and the parent checks the adapter reply header before
reading the body. It accepts the response only after exact EOF and exit 0,
reaps the adapter, and closes the worker session on failure. The worker's
result is published only after the response frame, clean exit and original
source ranges are validated.

Ubuntu WSL AMD64 with Clang 21.1.8 ran the locked low-profile CLI through
`tools/verify-linux-cli.py --configured-isolation`. The adapter cases cover
both result schemas, file and pipe input, policy and revision rejection,
malformed or duplicate replies, nonzero adapter exit, deadline,
cancellation, process reap and unpublished output. Windows AMD64 MSVC
optimized passed the shared capability check and the existing direct and
AppContainer adapter cases.

Run `python3 -B tools/verify-linux-cli.py EXE --configured-isolation` to
require this route and its capability flag alongside the existing Linux
checks. The release verifier selects the checks for the archived source
revision, including the original v0.4.0 artifacts.

## Historical preview.5 build dependency

Stock preview.5 `check --locked` accepts a private C import, but
`build --locked` exits 6 while linking because the Linux application path
does not attach a project C source. The following fixture reproduces the
failure with one Fairy module. Use this `fairy.toml`.

```toml
schema = "fairyc.manifest/v1"
[package]
uid = "browniec.native-probe"
name = "native-probe"
version = "0.1.0"
language = "fairyc-language/20"
source = "src"
```

```fairy
module main;
unsafe extern C fn i32 probe();
fn i32 answer(){return 77;}
fn i32 main(){return unsafe{probe()};}
```

Put the module in `src/main.fy` and create `fairy.linux.json` with
`schema` set to `fairyc.linux-build/v1`, `sources` set to
`["native/probe.c"]`, and `privateFunctions` set to `["main::answer"]`.
Use this `native/probe.c`.

```c
#define FY_PROJECT_PRIVATE_BINDINGS
#include "fy_bootstrap.h"
int32_t probe(void){return fy_private_fn_6d61696e3a3a616e73776572() == 77 ? 0 : 1;}
```

Run `fairyc check` to create the lock and `fairyc build --locked` to
reproduce the stock linker's `undefined reference to probe`. The
downstream Brownie patch introduced in `214eb9bd` selects the
explicit C companion, keeps the C-only Fairy root reachable, and exposes
its function and aggregate aliases in the build-local header. With the
patch, the same locked build completes and `./build/native-probe` exits 0.
Fairy C `69f28e1b` adds those Linux application build functions upstream.

The patched Linux compiler uses the public `v0.1.0-preview.5` tag at
`9badc9a67728c26e872546e2c624e20b4b524586`. Go 1.27.1 with the
[pinned flags](../../toolchain.json) reproduced the same compiler from source
on Ubuntu WSL and in a Windows-to-Linux bootstrap. The compiler SHA-256 is
`55f2c894c6c9b801d58d337eb7096f11179e872741da506ff6a8ee6496673c35`.

## Native checks

These commands provision the compiler, verify the root lock, build the ELF,
and exercise the real public CLI.

```sh
python3 -B tools/setup-toolchain.py --from-source
./build/toolchain/fairyc check --locked
./build/toolchain/fairyc build --release --locked
(cd probes/m0 && ../../build/toolchain/fairyc check --locked)
python3 -B tools/verify-linux-cli.py ./build/browniec
gcc -std=c11 -Wall -Wextra -Werror -I. tests/native/linux_input_worker_host.c -o build/linux-worker-gate
./build/linux-worker-gate
```

Ubuntu WSL x86-64 with GCC 15.2 passed the development and release builds.
The release verification exercised files and redirected stdin, a 1 MiB
payload and one-byte overrun, compile-first diagnostics, path and link
rejections, deadline, worker startup failure, cancellation and forced child
exit, configured output with no replacement, and precomputed host replies.
The native gate fixture covered empty and oversized results and a candidate
followed by nonzero process exit. Both worker tests confirmed child cleanup.
The release verification also passed with an empty executable search path.
The sampled ELF SHA-256 was
`ccc0fbf093f84b5bfe382aa43ecd7f5b51588a51680119eeeb1ae05f8b64f9b0`.
The root lock SHA-256 was
`fe2f159960bb122e91e745e871e96f45443d47657593a73d295e8fb4ad2c1781`.

On Windows, `fairyc.exe build --locked` and the root and M0 locked checks
passed. A focused run from `tools/check-cli-contract.py` verified source
and project inputs, project limits and the host-reply hash diagnostics.
The native CLI also returned 77 through an AppContainer worker and rejected
incompatible input flags and direct worker invocation. The version JSON
matched the previous Windows release byte for byte. The sampled PE SHA-256
was `d4b77da0bda4f1fcbec8658db8669c1be46fd9ccac4751484e34439161d9984b`.
This Windows verification covered the affected development routes.

### Clang and an isolated runtime filesystem

At `02c15e9c`, a Git archive was extracted to a fresh Linux filesystem
directory. Ubuntu 26.04.1 on WSL2 used Clang 21.1.8 and its extracted shared
libraries, with a fresh home, cache and temporary directory. A hash-checked
`setup-toolchain.py --compiler-file` provisioned Fairy C. The root and M0
locks passed `check --locked` with the hashes recorded above.

```sh
for profile in low optimized; do
    ./build/toolchain/fairyc experimental build-workspace \
        --target x86_64-linux-gnu --cc clang --profile "$profile" --locked \
        --output "build/browniec-$profile"
    env -i PATH=/nonexistent /usr/bin/python3 -B tools/verify-linux-cli.py "./build/browniec-$profile"
done
clang -std=c11 -Wall -Wextra -Werror -I. -O0 tests/native/linux_input_worker_host.c -o build/gate-low
clang -std=c11 -Wall -Wextra -Werror -I. -O2 tests/native/linux_input_worker_host.c -o build/gate-optimized
./build/gate-low && ./build/gate-optimized
```

Both CLI and worker test runs passed. The sampled low and optimized ELF
SHA-256 values are `ceb858b62831158acdee88e47c3a74b18b6550a0b1da5637d4e2de78044e2653`
and `c7223861ae13a3a313f53719be6129fbbee92ee2cd5e2a7a2248801d16bfd4b1`.
Both binaries declare `libc.so.6` as their only `DT_NEEDED` library.

The optimized ELF ran under Bubblewrap 0.11.1 in a separate read-only root
containing only the ELF, two fixtures, the ELF loader and glibc 2.43. The
command used private namespaces and an empty runtime search path.

```sh
bwrap --unshare-all --die-with-parent --new-session --clearenv \
    --ro-bind "$minimal_root" / --proc /proc --dev /dev --setenv PATH /unavailable \
    --chdir / -- /bin/browniec run /fixtures/input.brc \
    --input /fixtures/value.bin --fuel 16000000 --json-v2
```

The worker returned `255` for the two-byte file `00 ff`. A missing file
reported `input_io` and exited `7`. This smoke covers deployment of the ELF
and clean runtime execution on the tested WSL kernel and glibc. Independent
distributions, older glibc, a distribution package and full Windows matrices
remain outside these checks.

## Public preview.6 Clang verification

Brownie commit `ee2fe115c408764f72df0b4713ebc8b13bf4db36` was extracted
from a Git archive into a fresh Linux filesystem directory. There was no
adjacent Fairy C checkout. With a fresh home and Go module cache,
`python3 -B tools/setup-toolchain.py --from-source` verified the public
`v0.1.0-preview.6` tag at `740fa587075c1714bee5744090096bf511bb49c5`
and reproduced the pinned Linux compiler SHA-256
`38c3c9570d49a89668ffeb866f7f675bc9832be73f0e635cdd47078061e04548`.
The compiler reported SDK stage0.88 and `modified: false`. Both `check
--locked` and `check` passed at the root and in `probes/m0`. The manifest
and both locks retained their SHA-256 values.

The host was Ubuntu 26.04.1 LTS on WSL2
(`6.18.58.1-microsoft-standard-WSL2`), with Ubuntu Clang 21.1.8 and glibc
2.43. The [commands above](#clang-and-an-isolated-runtime-filesystem) passed
`verify-linux-cli.py` for both the `low` (development) and `optimized`
(release) ELFs. The native worker gate passed at `-O0` and `-O2`. Both
ELFs reproduced the corresponding preview.5 hashes above. Their only
`DT_NEEDED` dependency was `libc.so.6`.

Bubblewrap 0.11.1 ran the optimized ELF in a read-only root containing
only the binary, system ELF loader, glibc and two fixtures. With private
namespaces and an empty tool search path, the input worker returned 255
for `00 ff`. A missing file reported `input_io` and exited 7. This
covers clean runtime execution using the tested kernel and glibc.
Other distributions, older glibc and distribution packages remain unverified.


## Isolated project batch request packing

The parent keeps one request frame in `cli_test_project::isolated_rows`.
`worker_project_wire::pack_case` uses the regular project encoder for the
first case. Later cases replace the input tag, length and bytes. The broker
still sends a complete frame to a new worker, which validates and compiles
under the original per-case limits.

A Windows AMD64 MSVC release request-packing probe compared
`worker_project_wire::pack` and `pack_case` directly on 10,000 requests,
using one source member, a three-byte case payload and 48,000 bytes of
whitespace in each of the manifest, policy and run documents. The median
of five loops was 91.19 ms with full packing and 1.95 ms with reuse,
measured with `QueryUnbiasedInterruptTime`. The probe excludes process
startup, transport, worker compilation and guest execution. In a separate
64-case CLI run with a 145,962-byte invariant body, the new path avoids
9,195,606 bytes of repeated parent-side serialization. The same bytes
still cross worker transport.

Three alternating 64-case runs of the v0.24 and v0.25 Clang optimized
binaries on Ubuntu 26.04.1 WSL2 yielded 1.04 s and 1.02 s median wall
times for the padded fixture, with overlapping ranges. A single Windows
16-case batch per build showed median startup around 0.59 to 0.81 s per
worker across the regular and padded fixtures. These wall times do not
isolate packing from startup, transport, compilation or guest execution.

The native `worker_project_wire` regression compares the complete frames and
source-length tables for ordinary and hosted requests, including absent,
empty, growing and shrinking inputs. The Windows isolated batch checks in
`tools/check-cli-contract.py` and Linux
`tools/verify-linux-cli.py --configured-isolation` exercise the actual
broker, per-case replies, first failure and cleanup.
