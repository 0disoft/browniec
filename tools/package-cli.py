"""Build or verify a native Brownie C CLI release candidate."""

import argparse
import json
import platform
import re
import struct
import subprocess
import sys
from io import BytesIO
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZipFile

import packet_ledger
import release_features
from cli_package import (
    CHECKSUMS,
    LEGAL_FILES,
    archive_metadata,
    checked_zip_names,
    checksums,
    json_bytes,
    publish_archive,
    read_archive_snapshot,
    read_zip_member,
    release_identity,
    require_digest,
    require_identity,
    require_windows_x64,
    runtime_environment,
    sha256,
    write_archive,
)
from linux_native_lock import lock_release

ROOT = Path(__file__).resolve().parents[1]
BUILD_INFO = "BUILD-INFO.json"
LEGACY_SCHEMA = "browniec.cli-artifact/v1"
SCHEMA = "browniec.cli-artifact/v2"
BUILD = ("build", "--release", "--locked")
LINUX_BUILD = (*BUILD, "--compile-timeout-seconds", "300")
NATIVE_LOCK_COMPILERS = ("v1.9.1", "v1.14.1", "v1.19.2", "v1.29.2", "v2.88.0", "v2.88.1", "v2.95.0", "v2.102.0", "v3.19.0", "v3.29.0", "v3.30.0")
EXTENDED_COMPILERS = ("v0.57.0", *NATIVE_LOCK_COMPILERS)
EXAMPLES = {f"examples/{name}" for name in ("answer.brc", "packet-ledger.brc", "shipping-fee.brc", "shipping-fee.csv")}
SYSTEMS = {"win32": ("windows", "browniec.exe", "fairyc.exe"), "linux": ("linux", "browniec", "fairyc")}


def example_files(version):
    if tuple(map(int, version.split("."))) >= (0, 65, 0):
        return EXAMPLES | {"examples/coupon-checkout.brc", "examples/coupon-checkout.csv"}
    return EXAMPLES


def require_native_image(data, system):
    if system == "windows":
        require_windows_x64(data)
        return
    if len(data) < 64 or data[:7] != b"\x7fELF\x02\x01\x01":
        raise ValueError("Expected a 64-bit little-endian ELF image")
    kind, machine = struct.unpack_from("<HH", data, 16)
    if kind not in (2, 3) or machine != 62:
        raise ValueError("Expected a Linux AMD64 executable")


def build_command(linux_cc, *, extended=False):
    if linux_cc is None:
        return LINUX_BUILD if extended else BUILD
    return ("experimental", "build-workspace", "--target", "x86_64-linux-gnu", "--cc", linux_cc,
            "--profile", "optimized", "--output", "build/browniec", "--locked")


def build(source, compiler, info, exe_name, command):
    compiler_hash = sha256(compiler.read_bytes())
    if compiler_hash != info["compiler"]["sha256"]:
        raise ValueError(f"Fairy C compiler does not match the pin for {info['target']}")
    expected = info["lockSha256"]
    version = info["compiler"]["version"]
    if command in (BUILD, LINUX_BUILD) and (
        (info["target"] == "linux/amd64" and version in NATIVE_LOCK_COMPILERS)
        or (info["target"] == "windows/amd64" and version == "v3.30.0")
    ):
        # Native locks include host paths. Bind the extracted Git snapshot
        # to its own directory and preserve the committed source lock identity.
        info["nativeSha256"] = lock_release(compiler, source)
        expected = sha256((source / "fairy.lock").read_bytes())
    subprocess.run([compiler, *command], cwd=source, check=True, stdout=sys.stderr, timeout=900)
    if sha256((source / "fairy.lock").read_bytes()) != expected:
        raise ValueError("Locked build modified fairy.lock")
    info.update(build=list(command), executableSha256=sha256((source / "build" / exe_name).read_bytes()))


def smoke(directory, exe_name):
    def invoke(args, *, payload=None, stderr=b""):
        result = subprocess.run([directory / exe_name, *args], cwd=directory,
                                env=runtime_environment(directory), input=payload,
                                capture_output=True, check=False, timeout=15)
        if result.returncode or result.stderr != stderr:
            raise ValueError(f"Packaged CLI failed: {result}")
        return result.stdout

    answer = json.loads(invoke(["run", "examples/answer.brc", "--json"]))
    if answer != {"schema": "browniec.result/v1", "profile": "brownie.m1-scalar/1",
                  "command": "run", "status": "completed", "return_i32": 77, "error": None}:
        raise ValueError(f"Unexpected packaged answer: {answer}")

    record = next(case for case in packet_ledger.fixed_cases() if case.name == "single-record")
    packet = record.data
    (directory / "packet.bin").write_bytes(packet)
    args = ["run", "examples/packet-ledger.brc", "--fuel", "16000000", "--json"]
    for flags, payload in ((["--input", "packet.bin"], None), (["--stdin"], packet)):
        ledger = json.loads(invoke([*args, *flags], payload=payload))
        if ledger.get("status") != "completed" or ledger.get("return_i32") != record.expected or ledger.get("error") is not None:
            raise ValueError(f"Unexpected packaged ledger result: {ledger}")
    if invoke(["test-i32", "examples/shipping-fee.brc", "examples/shipping-fee.csv"],
              stderr=b"test-i32: 2 cases passed\n"):
        raise ValueError("Packaged test-i32 unexpectedly wrote stdout")

    csv = "examples/coupon-checkout.csv"
    if (directory / csv).is_file():
        report = json.loads(invoke(["test-i32", "examples/coupon-checkout.brc", csv, "--json"]))
        count = len((directory / csv).read_bytes().splitlines())
        if report.get("passed") != count or report.get("failed") != 0:
            raise ValueError(f"Unexpected packaged coupon result: {report}")


def read_verified(snapshot, system, exe_name):
    names = {exe_name, BUILD_INFO}
    with ZipFile(BytesIO(snapshot)) as archive:
        entries = checked_zip_names(archive)
        info = archive_metadata(read_zip_member(archive, BUILD_INFO))
        commands = [list(BUILD)]
        if info["schema"] == SCHEMA:
            names |= LEGAL_FILES
            require_identity(info, f"{system}/amd64")
            release_features.check_cli(info)
            names |= example_files(info["version"])
            if system == "windows" and info["compiler"]["version"] == "v3.30.0":
                require_digest(info.get("nativeSha256"))
            if system == "linux":
                if info["compiler"]["version"] in EXTENDED_COMPILERS:
                    commands.append(list(LINUX_BUILD))
                if info["compiler"]["version"] in NATIVE_LOCK_COMPILERS and info["build"] in (list(BUILD), list(LINUX_BUILD)):
                    require_digest(info.get("nativeSha256"))
                commands.extend(list(build_command(cc)) for cc in ("gcc", "clang"))
        elif info["schema"] != LEGACY_SCHEMA:
            raise ValueError("Unknown CLI archive schema")
        else:
            names |= EXAMPLES
        if len(entries) != len(names) + 1 or set(entries) != names | {CHECKSUMS}:
            raise ValueError("Unexpected CLI ZIP entries")
        files = {name: read_zip_member(archive, name) for name in names}
        if read_zip_member(archive, CHECKSUMS) != checksums(files):
            raise ValueError("CLI ZIP file checksum mismatch")
        if system == "linux" and archive.getinfo(exe_name).external_attr >> 16 != 0o100755:
            raise ValueError("CLI ZIP does not record the executable mode")
    if (info["target"] != f"{system}/amd64" or info["build"] not in commands
            or info["executableSha256"] != sha256(files[exe_name])):
        raise ValueError("CLI ZIP build information does not match the candidate")
    require_native_image(files[exe_name], system)
    return files, info


def unpack_verified(snapshot, directory, system, exe_name):
    files, info = read_verified(snapshot, system, exe_name)
    for name, data in files.items():
        path = directory / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
    if system == "linux":
        (directory / exe_name).chmod(0o755)
    return info


def verify_installed(directory, exe_name, info):
    smoke(directory, exe_name)
    if (info["schema"] == SCHEMA and release_features.enabled(info["version"])
            and release_features.live_cli(directory / exe_name, runtime_environment(directory)) != info["features"]):
        raise ValueError("Installed CLI feature report differs from the archive")


def verify(snapshot, directory, system, exe_name):
    info = unpack_verified(snapshot, directory, system, exe_name)
    verify_installed(directory, exe_name, info)
    return info


def assemble(directory, compiler, revision, system, exe_name, linux_cc):
    commit = subprocess.check_output(["git", "rev-parse", "--verify", "--end-of-options", f"{revision}^{{commit}}"],
                                     cwd=ROOT, text=True).strip()
    source_archive = directory / "source.zip"
    subprocess.run(["git", "archive", "--format=zip", "-o", source_archive, commit], cwd=ROOT, check=True)
    source = directory / "source"
    with ZipFile(source_archive) as archive:
        archive.extractall(source)
    legal = {name for name in LEGAL_FILES if (source / name).is_file()}
    if legal != LEGAL_FILES and (legal or linux_cc):
        raise ValueError("The selected source is missing release licensing files")
    schema = SCHEMA if legal else LEGACY_SCHEMA
    identity = release_identity(source, commit, f"{system}/amd64")
    info = {"schema": schema, **identity}
    files = {name: (source / name).read_bytes() for name in example_files(info["version"]) | legal}
    # GCC needs more than the original shared 60-second partition deadline.
    extended = system == "linux" and identity["compiler"]["version"] in EXTENDED_COMPILERS
    build(source, compiler, info, exe_name, build_command(linux_cc, extended=extended))
    executable = source / "build" / exe_name
    if schema == SCHEMA and release_features.enabled(info["version"]):
        info["features"] = release_features.live_cli(executable, runtime_environment(executable.parent))
        release_features.check_cli(info, lambda name: (source / name).read_bytes())
    files[exe_name] = executable.read_bytes()
    files[BUILD_INFO] = json_bytes(info)
    candidate = directory / "candidate.zip"
    write_archive(candidate, {**files, CHECKSUMS: checksums(files)}, exe_name if system == "linux" else None)
    return read_archive_snapshot(candidate)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--build", action="store_true", help="compile and package a pinned Git commit")
    mode.add_argument("--verify", type=Path, metavar="ZIP", help="verify and smoke-test an existing ZIP")
    parser.add_argument("--compiler", type=Path, help="override the compiler path, still checked against the pin")
    parser.add_argument("--commit", help="source Git commit or ref (default: HEAD)")
    parser.add_argument("--output-dir", type=Path, help="local candidate destination (default: dist)")
    parser.add_argument("--linux-cc", choices=("gcc", "clang"), help="select the native Linux backend")
    parser.add_argument("--sha256", help="expected archive checksum when verifying")
    args = parser.parse_args()
    if sys.platform not in SYSTEMS or platform.machine().lower() not in ("amd64", "x86_64"):
        parser.error("a native Windows or Linux AMD64 host is required")
    if args.verify and (args.compiler or args.commit or args.output_dir or not re.fullmatch(r"[0-9a-fA-F]{64}", args.sha256 or "")):
        parser.error("--verify requires --sha256 and takes no build options")
    if args.build and args.sha256:
        parser.error("--sha256 is only used with --verify")
    if args.linux_cc and (not args.build or sys.platform != "linux"):
        parser.error("--linux-cc requires --build on Linux")

    system, exe_name, compiler_name = SYSTEMS[sys.platform]
    with TemporaryDirectory(prefix="browniec-release-") as temporary:
        directory = Path(temporary)
        if args.build:
            compiler = args.compiler or ROOT / "build" / "toolchain" / compiler_name
            snapshot = assemble(directory, compiler.resolve(strict=True), args.commit or "HEAD", system, exe_name,
                                args.linux_cc)
        else:
            snapshot = read_archive_snapshot(args.verify)
            if sha256(snapshot) != args.sha256.lower():
                raise ValueError("CLI ZIP differs from the expected SHA-256")
        info = verify(snapshot, directory / "installed", system, exe_name)
        if args.build:
            output = args.output_dir or ROOT / "dist"
            output.mkdir(parents=True, exist_ok=True)
            name = f"browniec-{info['version']}-{system}-amd64-{info['commit'][:8]}.zip"
            archive = output / name
            publish_archive(archive, snapshot)
        else:
            archive = args.verify
    print("PASS: installed CLI answer, ledger file and stdin, and shipping-rule batch", file=sys.stderr)
    print(f"{sha256(snapshot)}  {archive}")


if __name__ == "__main__":
    main()
