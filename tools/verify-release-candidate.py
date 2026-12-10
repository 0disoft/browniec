"""Check all four release identities and exercise the current native target."""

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

from cli_package import (CHECKSUMS, LEGAL_FILES, read_archive_snapshot, read_bounded, release_identity_from_files,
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


def read_snapshots(directory, names):
    snapshots = {}
    with (directory / CHECKSUMS).open("rb") as stream:
        manifest = read_bounded(stream, 4096, CHECKSUMS).decode("ascii")
    for row in manifest.splitlines():
        digest, name = row.split("  ", 1)
        require_digest(digest)
        if name not in names or name in snapshots:
            raise ValueError(f"Unexpected or duplicate release member: {name}")
        snapshot = read_archive_snapshot(directory / name)
        if sha256(snapshot) != digest:
            raise ValueError(f"Release checksum mismatch: {name}")
        snapshots[name] = snapshot
    if snapshots.keys() != names:
        raise ValueError("The release checksum file must list all four native archives")
    return snapshots


def check_candidate(directory, work, commit):
    def read(name):
        return source_file(commit, name)

    legal = {name: source_file(commit, name) for name in LEGAL_FILES}
    identities = {}
    names = {}
    for system, extension in (("windows", "zip"), ("linux", "tar.gz")):
        identity = release_identity_from_files(read, commit, f"{system}/amd64")
        identities[system] = identity
        version = identity["version"]
        names[system] = (f"browniec-{version}-{system}-amd64-{commit[:8]}.zip",
                         f"browniec-{version}-{system}-amd64-sdk.{extension}")
    snapshots = read_snapshots(directory, {name for pair in names.values() for name in pair})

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
    print(f"PASS all four archive checksums and source identities at {commit}", flush=True)
    return names, snapshots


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


def check_native(system, names, snapshots, work, adapter, commit):
    directory = work / "cli"
    exe = "browniec.exe" if system == "windows" else "browniec"
    cli.verify(snapshots[names[0]], directory, system, exe)
    sdk = work / f"{system}-sdk"

    def run(tool, *args, env=None):
        subprocess.run([sys.executable, "-B", ROOT / "tools" / tool, *args], cwd=ROOT,
                       env=env, check=True, timeout=600)

    if system == "windows":
        windows.smoke(sdk)
        windows.smoke_sdk(sdk / "embed")
        run("check-cli-contract.py", "--exe", directory / exe, "--adapter-exe", adapter.resolve(),
            env=os.environ | {"BROWNIE_CONTRACT_WORKER_TRACE": "1"})
        run("check-verifier-locations.py")
    else:
        linux.extract(snapshots[names[1]], sdk)
        linux.builder.verify_sdk("cc", work, sdk)
        worker_source = source_file(commit, "native/linux-input-worker.c")
        flags = ["--configured-isolation"] if b"bc_linux_project_worker_begin(" in worker_source else []
        run("verify-linux-cli.py", directory / exe, *flags)
    run("verify-console-scenarios.py", directory / exe)
    run("verify-interactive-cli.py", directory / exe)
    run("verify-trusted-project-profile.py", directory / exe)
    check_installed_scalar(system, sdk, work / "scalar-sdk", source_version(commit))
    print(f"PASS native CLI and revision-2 SDK checks from {names[0]}", flush=True)
    return directory / exe, sdk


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
    new_exe, new_sdk = current
    old_exe, old_sdk = previous
    check_cli_compatibility(old_exe, new_exe, work)
    products = {"previous": old_sdk, "candidate": new_sdk}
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


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path, help="directory containing the four archives and SHA256SUMS.txt")
    parser.add_argument("--source", required=True, help="candidate Git ref to compare with all four archives")
    parser.add_argument("--adapter-exe", type=Path, help="Windows quick-start adapter fixture built with MSVC")
    parser.add_argument("--previous", type=Path, help="directory containing the previous release and checksums")
    parser.add_argument("--previous-source", help="Git ref identifying the previous release")
    parser.add_argument("--baseline", action="append", nargs=2, default=[], metavar=("DIRECTORY", "SOURCE"),
                        help="compare with another four-archive baseline; repeat as needed")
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
    commit = resolve_ref(args.source)
    baselines = [(Path(directory).resolve(strict=True), resolve_ref(ref)) for directory, ref in args.baseline]
    if args.previous:
        baselines.insert(0, (args.previous.resolve(strict=True), resolve_ref(args.previous_source)))
    revisions = {baseline for _, baseline in baselines}
    if commit in revisions or len(revisions) != len(baselines):
        parser.error("Candidate and baseline archives must come from distinct Git commits")
    with TemporaryDirectory(prefix="browniec-release-check-") as temporary:
        work = Path(temporary)
        names, snapshots = check_candidate(args.directory, work, commit)
        current = check_native(system, names[system], snapshots, work, args.adapter_exe, commit)
        discovery_host = None
        if source_version(commit) >= (0, 39, 0):
            discovery_host = build_discovery_host(system, current[1], work / "discovery")
            check_discovery(system, discovery_host, current[1], "candidate")
            if system == "windows":
                metadata = json.loads((current[1] / windows.SDK_INFO).read_bytes())
                if release_features.live_cli(current[1] / "browniec.exe", cli.runtime_environment(current[1])) != metadata["cli_features"]:
                    raise ValueError("Bundled Windows CLI feature report differs from the SDK archive")
        for index, (directory, revision) in enumerate(baselines):
            prior = work / f"baseline-{index}"
            names, snapshots = check_candidate(directory, prior, revision)
            cli_name, sdk_name = names[system]
            exe_name = current[0].name
            cli.verify(snapshots[cli_name], prior / "cli", system, exe_name)
            prior_sdk = prior / f"{system}-sdk"
            if system == "linux":
                linux.extract(snapshots[sdk_name], prior_sdk)
            check_installed_scalar(system, prior_sdk, prior / "scalar-sdk", source_version(revision))
            previous = prior / "cli" / exe_name, prior_sdk
            check_compatibility(system, current, previous, prior / "compatibility")
            if discovery_host:
                check_discovery(system, discovery_host, prior_sdk, f"baseline {revision[:8]}")
                check_rollback(system, current, previous, discovery_host, prior / "rollback")


if __name__ == "__main__":
    main()
