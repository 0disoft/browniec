"""Check selected release identities and exercise the current native target."""

import argparse
from importlib import import_module
from io import BytesIO
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
import sys
import tomllib
from tempfile import TemporaryDirectory
from zipfile import ZipFile
from xml.etree import ElementTree
import traceback

from cli_package import (CHECKSUMS, LEGAL_FILES, checked_zip_names, read_zip_member, read_archive_snapshot, read_bounded, release_identity_from_files,
                         require_digest, sha256)
import release_features


ROOT = Path(__file__).resolve().parents[1]
cli = import_module("package-cli")
windows = import_module("package-windows")
linux = import_module("package-linux-c-sdk")
abi = import_module("verify-embed-compatibility")
contract = import_module("check-cli-contract")


def source_file(commit, path):
    return subprocess.check_output(["git", "show", f"{commit}:{path}"], cwd=ROOT, timeout=15)


def read_snapshots(directory, names, *, omitted=frozenset()):
    snapshots = {}
    with (directory / CHECKSUMS).open("rb") as stream:
        manifest = read_bounded(stream, 4096, CHECKSUMS).decode("ascii")
    seen = set()
    for row in manifest.splitlines():
        digest, name = row.split("  ", 1)
        require_digest(digest)
        if name not in (names | omitted) or name in seen:
            raise ValueError(f"Unexpected or duplicate release member: {name}")
        seen.add(name)
        if name in omitted:
            continue
        snapshot = read_archive_snapshot(directory / name)
        if sha256(snapshot) != digest:
            raise ValueError(f"Release checksum mismatch: {name}")
        snapshots[name] = snapshot
    if snapshots.keys() != names or seen not in (names, names | omitted):
        raise ValueError("The release checksum file must list the selected pair or all four native archives")
    return snapshots


def check_candidate(directory, work, commit, *, linux_only=False):
    def read(name):
        return source_file(commit, name)

    legal = {name: source_file(commit, name) for name in LEGAL_FILES}
    identities = {}
    names = {}
    for system, extension in (("windows", "zip"), ("linux", "tar.gz")):
        if linux_only and system == "windows":
            version = ".".join(map(str, source_version(commit)))
        else:
            identity = release_identity_from_files(read, commit, f"{system}/amd64")
            identities[system] = identity
            version = identity["version"]
        names[system] = (f"browniec-{version}-{system}-amd64-{commit[:8]}.zip",
                         f"browniec-{version}-{system}-amd64-sdk.{extension}")
    omitted = set(names.pop("windows")) if linux_only else set()
    snapshots = read_snapshots(directory, {name for pair in names.values() for name in pair}, omitted=omitted)

    products = {}
    for system, (cli_name, sdk_name) in names.items():
        target = f"{system}/amd64"
        exe = "browniec.exe" if system == "windows" else "browniec"
        files, info = cli.read_verified(snapshots[cli_name], system, exe)
        release_features.check_cli(info, read)
        discovery = release_features.enabled(info["version"])
        sdk = work / f"{system}-sdk"
        if system == "windows":
            windows.unpack_verified(BytesIO(snapshots[sdk_name]), sdk, {exe: files[exe]})
            sdk_info = json.loads((sdk / windows.SDK_INFO).read_bytes())
            sdk_legal = {name: (sdk / name).read_bytes() for name in LEGAL_FILES}
            if sdk_info["cliArchiveSha256"] != sha256(snapshots[cli_name]):
                raise ValueError("Windows SDK points to a different CLI archive")
            if discovery:
                if sdk_info["cli_features"] != info["features"]:
                    raise ValueError("Windows SDK advertises different features for its bundled CLI")
                release_features.check_sdk(sdk_info["features"], identities[system],
                                           installed_headers("windows", sdk), read)
        else:
            sdk_files = linux.read_verified(snapshots[sdk_name])
            receipt = json.loads(sdk_files[linux.RECEIPT])
            sdk_info = receipt["release"]
            if discovery:
                headers = {name: sdk_files[f"include/{name}"] for name in release_features.SDK_HEADERS}
                release_features.check_sdk(receipt["features"], identities[system], headers, read)
            sdk_legal = {name: sdk_files[name] for name in LEGAL_FILES}
        for metadata in (info, sdk_info):
            if any(metadata.get(key) != value for key, value in identities[system].items()):
                raise ValueError(f"{target} archive does not match the expected release source")
        if sdk_legal != legal or any(files.get(name) != data for name, data in legal.items()):
            raise ValueError(f"{target} archive carries different licensing text")
        products[system] = {"cli_sha256": info["executableSha256"],
                            "archives": {name: sha256(snapshots[name]) for name in (cli_name, sdk_name)}}
    print(f"PASS {len(snapshots)} archive checksums and source identities at {commit}", flush=True)
    return names, snapshots, products


def check_vsix(path, commit, work):
    snapshot = read_archive_snapshot(path)
    root = "editors/vscode/"
    package = json.loads(source_file(commit, root + "package.json"))
    version = ".".join(map(str, source_version(commit)))
    if package["version"] != version:
        raise ValueError("Editor version differs from the CLI")
    members = {"extension/package.json": "package.json", "extension/readme.md": "README.md",
               "extension/LICENSE.txt": "LICENSE", **{"extension/" + name: name for name in
                                                      ("extension.js", "positions.js", "checks.js")}}
    with ZipFile(BytesIO(snapshot)) as archive:
        expected = set(members) | {"extension.vsixmanifest", "[Content_Types].xml"}
        if sorted(checked_zip_names(archive)) != sorted(expected):
            raise ValueError("Unexpected VSIX contents")
        identity = ElementTree.fromstring(read_zip_member(archive, "extension.vsixmanifest")).find(".//{*}Identity")
        if identity is None or any(identity.get(key) != package[field] for key, field in
                                   (("Id", "name"), ("Publisher", "publisher"), ("Version", "version"))):
            raise ValueError("VSIX manifest does not match package.json")
        (work / "test").mkdir(parents=True)
        for member, name in members.items():
            data = read_zip_member(archive, member)
            if data != source_file(commit, root + name):
                raise ValueError(f"VSIX source mismatch: {name}")
            (work / name).write_bytes(data)
    (work / "test/unit.test.js").write_bytes(source_file(commit, root + "test/unit.test.js"))
    subprocess.run(["node", "--test", "test/unit.test.js"], cwd=work, check=True, timeout=60)
    return {"name": path.name, "version": version, "sha256": sha256(snapshot)}


def source_version(commit):
    manifest = tomllib.loads(source_file(commit, "fairy.toml").decode("utf-8"))
    return tuple(map(int, manifest["package"]["version"].split(".")))


def sdk_directory(system, sdk):
    return sdk / "embed" if system == "windows" else sdk


def installed_headers(system, sdk, *, older=False):
    paths = [(name, sdk_directory(system, sdk) / "include" / name) for name in release_features.SDK_HEADERS]
    return {name: path.read_bytes() for name, path in paths if not older or path.is_file()}


def sdk_library(system, sdk):
    return sdk_directory(system, sdk) / ("brownie-preview.dll" if system == "windows" else linux.LIBRARY)


def build_discovery_host(system, sdk, work):
    work.mkdir()
    tables = release_features.sdk_tables(installed_headers(system, sdk))
    (work / "discovery_queries.inc").write_text(
        "".join(f"BC_QUERY({symbol}, {revision}u, {kind});\n" for symbol, revision, kind in tables),
        encoding="ascii")
    source = ROOT / "tests/embed/discovery_host.c"
    include = sdk_directory(system, sdk) / "include"
    if system == "windows":
        cl, env, _ = abi.native.native_environment(subprocess.check_output)
        host = work / "discovery-host.exe"
        command = [cl, "/nologo", "/std:c11", "/MT", "/O2", "/W4", "/WX", f"/I{include}", f"/I{work}",
                   source, f"/Fo{host.with_suffix('.obj')}", f"/Fe{host}"]
    else:
        env = None
        host = work / "discovery-host"
        command = ["cc", "-std=c11", "-Wall", "-Wextra", "-Werror", "-I", include, "-I", work,
                   source, "-ldl", "-o", host]
    subprocess.run(command, cwd=work, env=env, check=True, timeout=60)
    return host


def check_discovery(system, host, sdk, label):
    tables = release_features.sdk_tables(installed_headers(system, sdk, older=True), older=True)
    expected = [f"{symbol} {revision}".encode("ascii") for symbol, revision, _ in tables]
    result = subprocess.run([host, sdk_library(system, sdk)], cwd=host.parent,
                            env=cli.runtime_environment(host.parent), capture_output=True, timeout=30)
    if result.returncode or result.stderr or result.stdout.splitlines() != expected:
        raise ValueError(f"Installed optional ABI tables differ from {label} headers: {result}")
    print(f"PASS optional ABI discovery against {label}: {len(expected)} tables", flush=True)


def check_rollback(system, current, previous, host, work):
    active, restore = (work / name for name in ("active", "restore"))
    for (exe, sdk), destination in ((current, active), (previous, restore)):
        shutil.copytree(exe.parent, destination / "cli")
        shutil.copytree(sdk, destination / "sdk", symlinks=True)
    active.rename(work / "superseded")
    restore.rename(active)
    old_exe, old_sdk = previous
    if ((active / "cli" / old_exe.name).read_bytes() != old_exe.read_bytes()
            or sdk_library(system, active / "sdk").read_bytes() != sdk_library(system, old_sdk).read_bytes()):
        raise ValueError("Restored executable or library differs from the verified baseline")
    if system == "linux":
        alias = active / "sdk" / linux.LINK
        if not alias.is_symlink() or alias.readlink() != Path(linux.LIBRARY):
            raise ValueError("Restored Linux SDK linker alias differs from the verified baseline")
    cli.smoke(active / "cli", old_exe.name)
    check_discovery(system, host, active / "sdk", "restored baseline")
    print("PASS candidate installation rolled back to the previous CLI and SDK", flush=True)


def check_installed_scalar(system, sdk, work, version):
    if version < (0, 26, 0):
        return
    if system == "windows":
        sdk = sdk / "embed"
    header = sdk / "include/brownie_scalar_entry.h"
    markers = {b"BC_SCALAR_I64_ENTRY_REVISION", b"BC_SCALAR_PROJECT_COMPILE_SESSION_REVISION_V3"}
    if version >= (0, 28, 0):
        markers.add(b"BC_SCALAR_PROJECT_COMPILE_SESSION_REVISION_V4")
    declarations = header.read_bytes() if header.is_file() else b""
    if any(marker not in declarations for marker in markers):
        raise ValueError(f"Missing scalar API declarations in the installed SDK: {header}")

    work.mkdir()
    shutil.copyfile(abi.FIXTURES / "policy.pure.json", work / "policy.json")
    source = ROOT / "tests/embed/release_scalar_host.c"
    if system == "windows":
        cl, native_env, _ = abi.native.native_environment(subprocess.check_output)
        host = work / "scalar-host.exe"
        subprocess.run([cl, "/nologo", "/std:c11", "/MT", "/O2", "/W4", "/WX",
                        f"/I{sdk / 'include'}", source, f"/Fo{host.with_suffix('.obj')}", f"/Fe{host}",
                        "/link", sdk / "brownie-preview.lib"], cwd=work, env=native_env,
                       check=True, timeout=60)
        shutil.copyfile(sdk / "brownie-preview.dll", work / "brownie-preview.dll")
    else:
        host = work / "scalar-host"
        subprocess.run(["cc", "-std=c11", "-Wall", "-Wextra", "-Werror", "-pthread",
                        "-I", sdk / "include", source, sdk / linux.LIBRARY, "-Wl,-rpath," + str(sdk),
                        "-o", host], cwd=work, check=True, timeout=120)
    subprocess.run([host, *map(str, contract.I64_VECTORS)], cwd=work,
                   env=cli.runtime_environment(work), check=True, timeout=30)
    print(f"PASS installed i64 vectors and staged scalar tables from {sdk}", flush=True)


def install_native(system, names, snapshots, work):
    directory = work / "cli"
    exe = "browniec.exe" if system == "windows" else "browniec"
    info = cli.unpack_verified(snapshots[names[0]], directory, system, exe)
    sdk = work / f"{system}-sdk"
    if system == "linux":
        linux.extract(snapshots[names[1]], sdk)
    return (directory / exe, sdk), info


def run_native(tool, *args, trace=False):
    env = {key: value for key, value in os.environ.items() if key.upper() not in (
        "BROWNIE_CONTRACT_WORKER_TRACE", "BROWNIE_WORKER_DIAGNOSTICS", "BROWNIE_WORKER_STARTUP_TIMING")}
    if trace:
        env["BROWNIE_CONTRACT_WORKER_TRACE"] = "1"
    subprocess.run([sys.executable, "-B", ROOT / "tools" / tool, *args], cwd=ROOT,
                   env=env, check=True, timeout=600)


def check_native_cli(system, exe, info, adapter, commit):
    cli.verify_installed(exe.parent, exe.name, info)
    if system == "windows":
        run_native("check-cli-contract.py", "--exe", exe, "--adapter-exe", adapter.resolve())
        run_native("check-verifier-locations.py")
    else:
        worker_source = source_file(commit, "native/linux-input-worker.c")
        flags = ["--configured-isolation"] if b"bc_linux_project_worker_begin(" in worker_source else []
        run_native("verify-linux-cli.py", exe, *flags)
    run_native("verify-console-scenarios.py", exe)
    run_native("verify-interactive-cli.py", exe)
    run_native("verify-trusted-project-profile.py", exe)
    if source_version(commit) >= (0, 48, 0):
        run_native("verify-isolated-project-16k.py", exe)
    if source_version(commit) >= (0, 40, 0):
        flags = ["--batch-metrics"] if source_version(commit) >= (0, 61, 0) else []
        run_native("verify-test-project-report.py", exe, *flags)
    if source_version(commit) >= (0, 63, 0):
        run_native("check-cli-contract.py", "--exe", exe, "--catalog-diff-only")


def check_native_sdk(system, sdk, work, commit):
    if system == "windows":
        windows.smoke(sdk)
        windows.smoke_sdk(sdk / "embed")
    else:
        linux.builder.verify_sdk("cc", work, sdk)
    check_installed_scalar(system, sdk, work / "scalar-sdk", source_version(commit))


def check_candidate_discovery(system, sdk, work):
    host = build_discovery_host(system, sdk, work)
    check_discovery(system, host, sdk, "candidate")
    if system == "windows":
        metadata = json.loads((sdk / windows.SDK_INFO).read_bytes())
        if release_features.live_cli(sdk / "browniec.exe", cli.runtime_environment(sdk)) != metadata["cli_features"]:
            raise ValueError("Bundled Windows CLI feature report differs from the SDK archive")
    return host


def check_capabilities(previous, candidate, field):
    if isinstance(previous, dict) and isinstance(candidate, dict) and previous.keys() <= candidate.keys():
        for name, value in previous.items():
            check_capabilities(value, candidate[name], f"{field}.{name}")
        return
    if type(previous) is type(candidate) and (previous == candidate or previous is False and candidate is True):
        return
    if field == "capabilities.isolation.unavailable_reason" and candidate is None and isinstance(previous, str):
        return
    raise ValueError(f"Existing CLI capability changed at {field}: {previous!r} to {candidate!r}")


def check_cli_compatibility(previous, candidate, work):
    answer = ROOT / "examples/answer.brc"
    fee = ROOT / "examples/shipping-fee.brc"
    byte_rule = work / "bytes.brc"
    byte_rule.write_bytes(b"module main; pub fn i32 main(ref u8[] b){return b[0] as i32;}")
    data = work / "input.bin"
    data.write_bytes(b"M")
    missing = work / "missing.json"
    cases = [
        (["check", answer], None),
        (["check", byte_rule, "--entry-input"], None),
        (["run", answer], None),
        (["run", byte_rule, "--input", data], None),
        (["run", byte_rule, "--stdin"], b"M"),
        (["run", byte_rule, "--stdin"], b""),
        (["eval-i32", fee, "1"], None),
        (["eval-i32", fee, "bad"], None),
        (["run", "--project", missing], None),
    ]

    def run(exe, arguments, payload):
        result = subprocess.run([exe, *arguments], input=payload, capture_output=True,
                                cwd=work, env=cli.runtime_environment(work), timeout=30)
        return result.returncode, result.stdout, result.stderr

    for arguments, payload in cases:
        for schema in ("--json", "--json-v2"):
            flags = [*arguments, schema]
            before = run(previous, flags, payload)
            after = run(candidate, flags, payload)
            if before != after:
                raise ValueError(f"CLI result changed for {flags}: {before!r} to {after!r}")
    flags = ["test-i32", fee, ROOT / "examples/shipping-fee.csv"]
    if run(previous, flags, None) != run(candidate, flags, None):
        raise ValueError("The test-i32 report or exit status changed")
    for report, flags in (("capabilities", ["inspect", "--capabilities", "--json"]),
                          ("version", ["--version", "--json"])):
        before = run(previous, flags, None)
        after = run(candidate, flags, None)
        if before[0] or before[2] or after[0] or after[2]:
            raise ValueError(f"CLI {report} query failed")
        check_capabilities(json.loads(before[1]), json.loads(after[1]), report)
    print(f"PASS {2 * len(cases) + 1} legacy CLI invocations, capabilities and version features", flush=True)


def check_linux_abi(products, work):
    symbols = {name: set(subprocess.check_output(
        ["nm", "-D", "--defined-only", "-j", sdk / linux.LIBRARY], timeout=30).splitlines())
        for name, sdk in products.items()}
    previous = symbols["previous"]
    candidate = symbols["candidate"]
    if b"bc_get_abi_info_v2@@BROWNIE_2" not in previous or not previous <= candidate:
        raise ValueError(f"Candidate lost revision-2 ELF export names: {symbols}")
    print(f"PASS preserved named ELF exports ({len(previous)} previous, {len(candidate)} candidate)", flush=True)
    for linked, sdk in products.items():
        host = work / f"{linked}-host"
        subprocess.run(["cc", "-std=c11", "-Wall", "-Wextra", "-Werror", "-pthread",
                        "-I", sdk / "include", abi.HOST, sdk / linux.LIBRARY, "-o", host],
                       check=True, timeout=120)
        for loaded, runtime in products.items():
            env = {"PATH": os.defpath, "LC_ALL": "C", "LD_LIBRARY_PATH": str(runtime)}
            dependencies = subprocess.check_output(["ldd", host], cwd=work, env=env, timeout=30)
            selected = [line.split(b"=>", 1)[1].lstrip() for line in dependencies.splitlines()
                        if line.lstrip().startswith(linux.LIBRARY.encode("ascii") + b" =>")]
            if len(selected) != 1 or not selected[0].startswith(os.fsencode(runtime / linux.LIBRARY) + b" ("):
                raise ValueError(f"Could not resolve {loaded} SDK: {dependencies!r}")
            result = subprocess.run([host], cwd=work, env=env, capture_output=True, timeout=30)
            if result.returncode or result.stderr or result.stdout.splitlines() != [b"PASS ABI revision 2: 77"]:
                raise ValueError(f"{linked} host could not run on {loaded} shared library: {result}")
            print(f"PASS {linked} host on {loaded} shared library: 77", flush=True)


def check_compatibility(system, current, previous, work):
    work.mkdir()
    products = {"previous": previous[1], "candidate": current[1]}
    if system == "windows":
        abi.verify_installed(work, {name: path / "embed" for name, path in products.items()},
                             {"runs": []}, allow_added_exports=True)
    else:
        shutil.copyfile(abi.FIXTURES / "policy.pure.json", work / "policy.json")
        shutil.copyfile(abi.FIXTURES / "run-base.json", work / "run.json")
        check_linux_abi(products, work)


def resolve_ref(ref):
    return subprocess.check_output(
        ["git", "rev-parse", "--verify", "--end-of-options", f"{ref}^{{commit}}"],
        cwd=ROOT, text=True, timeout=15,
    ).strip()


class ReleaseChecks:
    def __init__(self, commit, system, *, linux_only=False):
        self.linux_only = linux_only
        self.receipt = {
            "schema": "browniec.release-check/v1", "source": commit,
            "runner": {"target": f"{system}/amd64", "os": platform.platform(), "python": platform.python_version()},
            "artifacts": {}, "stages": {},
        }

        if linux_only:
            self.receipt["scope"] = "linux-only"

    def run(self, name, check, *, after=()):
        stages = self.receipt["stages"]
        blocked = [stage for stage in after if stages[stage]["status"] != "pass"]
        if blocked:
            stages[name] = {"status": "blocked", "requires": blocked}
            print(f"BLOCKED {name} (requires {', '.join(blocked)})", file=sys.stderr, flush=True)
            return None
        print(f"CHECK {name}", flush=True)
        try:
            result = check()
        except Exception as error:
            failure = {"status": "fail", "type": type(error).__name__, "message": str(error)}
            if isinstance(error, subprocess.CalledProcessError):
                failure["returncode"] = error.returncode
            stages[name] = failure
            print(f"FAIL {name}", file=sys.stderr, flush=True)
            traceback.print_exception(error)
            return None
        stages[name] = {"status": "pass"}
        print(f"PASS {name}", flush=True)
        return result

    def artifacts(self, directory, work, commit, system, expected_cli=None):
        names, snapshots, products = check_candidate(directory, work, commit, linux_only=self.linux_only)
        self.receipt["artifacts"][commit] = products
        if expected_cli is not None:
            products[system]["tested_cli_sha256"] = expected_cli
            if products[system]["cli_sha256"] != expected_cli:
                raise ValueError(f"Packaged {system} CLI differs from expected tested SHA-256 {expected_cli}")
        return names[system], snapshots

    def finish(self, destination):
        passed = all(stage["status"] == "pass" for stage in self.receipt["stages"].values())
        self.receipt["status"] = "pass" if passed else "fail"
        if destination is not None:
            destination.write_text(json.dumps(self.receipt, indent=2) + "\n", encoding="utf-8", newline="\n")
        return 0 if passed else 1


def check_baseline(checks, system, directory, revision, work, current, discovers, discovery_host):
    label = f"baseline.{revision[:8]}"
    archive = f"{label}.archives"
    installation = f"{label}.install"
    dependencies = ("candidate.install", installation)
    bundle = checks.run(archive, lambda: checks.artifacts(directory, work, revision, system))
    installed = checks.run(installation, lambda: install_native(system, *bundle, work), after=(archive,))
    previous, info = installed if installed is not None else (None, None)
    checks.run(f"{label}.cli", lambda: cli.verify_installed(previous[0].parent, previous[0].name, info),
               after=(installation,))
    checks.run(f"{label}.sdk", lambda: check_installed_scalar(system, previous[1], work / "scalar-sdk",
                                                              source_version(revision)), after=(installation,))

    def compare_cli():
        directory = work / "cli-compatibility"
        directory.mkdir()
        check_cli_compatibility(previous[0], current[0], directory)

    checks.run(f"{label}.cli-compatibility", compare_cli, after=dependencies)
    checks.run(f"{label}.c-abi", lambda: check_compatibility(system, current, previous, work / "abi-compatibility"),
               after=dependencies)
    if discovers:
        checks.run(f"{label}.discovery",
                   lambda: check_discovery(system, discovery_host, previous[1], f"baseline {revision[:8]}"),
                   after=("candidate.discovery", installation))
        checks.run(f"{label}.rollback",
                   lambda: check_rollback(system, current, previous, discovery_host, work / "rollback"),
                   after=(*dependencies, "candidate.discovery"))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path, help="directory containing native archives and SHA256SUMS.txt")
    parser.add_argument("--source", required=True, help="candidate Git ref to compare with the selected archives")
    parser.add_argument("--linux-only", action="store_true", help="check only Linux archives, insufficient for promotion")
    parser.add_argument("--vsix", type=Path, help="verify the packaged editor against the candidate commit and run its Node tests")
    parser.add_argument("--adapter-exe", type=Path, help="Windows quick-start adapter fixture built with MSVC")
    parser.add_argument("--previous", type=Path, help="directory containing the previous release and checksums")
    parser.add_argument("--previous-source", help="Git ref identifying the previous release")
    parser.add_argument("--baseline", action="append", nargs=2, default=[], metavar=("DIRECTORY", "SOURCE"),
                        help="compare with another four-archive baseline; repeat as needed")
    parser.add_argument("--expected-cli-sha256", help="SHA-256 of the tested CLI on this native target")
    parser.add_argument("--receipt", type=Path, help="write the release verification stages and artifact identities as JSON")
    args = parser.parse_args()
    if bool(args.previous) != bool(args.previous_source):
        parser.error("--previous and --previous-source must be provided together")
    if sys.platform not in cli.SYSTEMS or platform.machine().lower() not in ("amd64", "x86_64"):
        parser.error("a native Windows or Linux AMD64 host is required")
    system = cli.SYSTEMS[sys.platform][0]
    if (system == "windows") != bool(args.adapter_exe):
        parser.error("--adapter-exe is required on Windows and only used on Windows")
    if args.adapter_exe and not args.adapter_exe.is_file():
        parser.error("--adapter-exe must name a built fixture")
    if args.expected_cli_sha256 is not None:
        try:
            require_digest(args.expected_cli_sha256)
        except ValueError as error:
            parser.error(str(error))
    commit = resolve_ref(args.source)
    baselines = [(Path(directory).resolve(strict=True), resolve_ref(ref)) for directory, ref in args.baseline]
    if args.previous:
        baselines.insert(0, (args.previous.resolve(strict=True), resolve_ref(args.previous_source)))
    revisions = {baseline for _, baseline in baselines}
    if commit in revisions or len(revisions) != len(baselines):
        parser.error("Candidate and baseline archives must come from distinct Git commits")
    if args.linux_only and system != "linux":
        parser.error("--linux-only requires a Linux AMD64 host")
    checks = ReleaseChecks(commit, system, linux_only=args.linux_only)
    discovers = source_version(commit) >= (0, 39, 0)
    with TemporaryDirectory(prefix="browniec-release-check-") as temporary:
        work = Path(temporary)
        if args.vsix:
            checks.receipt["vsix"] = checks.run("candidate.vsix", lambda: check_vsix(args.vsix, commit, work / "vsix"))
        bundle = checks.run("candidate.archives", lambda: checks.artifacts(args.directory, work, commit, system,
                                                                           args.expected_cli_sha256))
        installed = checks.run("candidate.install", lambda: install_native(system, *bundle, work),
                               after=("candidate.archives",))
        current, info = installed if installed is not None else (None, None)
        native = ("candidate.install",)
        checks.run("candidate.cli", lambda: check_native_cli(system, current[0], info, args.adapter_exe, commit),
                   after=native)
        checks.run("candidate.sdk", lambda: check_native_sdk(system, current[1], work, commit), after=native)
        if source_version(commit) >= (0, 53, 0):
            checks.run("candidate.buffer-output",
                       lambda: run_native("verify-buffer-output.py", current[0]), after=native)
        discovery_host = None
        if discovers:
            checks.run("candidate.worker-lifecycle", lambda: run_native(
                "check-cli-contract.py", "--exe", current[0], "--worker-lifecycle-only", trace=system == "windows"),
                       after=native)
            discovery_host = checks.run("candidate.discovery",
                                        lambda: check_candidate_discovery(system, current[1], work / "discovery"),
                                        after=native)
        for index, (directory, revision) in enumerate(baselines):
            check_baseline(checks, system, directory, revision, work / f"baseline-{index}", current,
                           discovers, discovery_host)
    return checks.finish(args.receipt)


if __name__ == "__main__":
    sys.exit(main())
