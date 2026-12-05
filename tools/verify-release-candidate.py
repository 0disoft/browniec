"""Check all four release identities and exercise the current native target."""

import argparse
from importlib import import_module
from io import BytesIO
import json
from pathlib import Path
import platform
import subprocess
import sys
from tempfile import TemporaryDirectory
import tomllib

from cli_package import CHECKSUMS, LEGAL_FILES, require_digest, sha256


ROOT = Path(__file__).resolve().parents[1]
cli = import_module("package-cli")
windows = import_module("package-windows")
linux = import_module("package-linux-c-sdk")


def source_file(commit, path):
    return subprocess.check_output(["git", "show", f"{commit}:{path}"], cwd=ROOT, timeout=15)


def read_snapshots(directory, names):
    snapshots = {}
    for row in (directory / CHECKSUMS).read_text(encoding="ascii").splitlines():
        digest, name = row.split("  ", 1)
        require_digest(digest)
        if name not in names or name in snapshots:
            raise ValueError(f"Unexpected or duplicate release member: {name}")
        snapshot = (directory / name).read_bytes()
        if sha256(snapshot) != digest:
            raise ValueError(f"Release checksum mismatch: {name}")
        snapshots[name] = snapshot
    if snapshots.keys() != names:
        raise ValueError("The release checksum file must list all four native archives")
    return snapshots


def check_candidate(directory, work, commit):
    pin = json.loads(source_file(commit, "toolchain.json"))
    manifest = tomllib.loads(source_file(commit, "fairy.toml").decode("utf-8"))
    version = manifest["package"]["version"]
    lock = sha256(source_file(commit, "fairy.lock"))
    legal = {name: source_file(commit, name) for name in LEGAL_FILES}
    names = {system: (f"browniec-{version}-{system}-amd64-{commit[:8]}.zip",
                      f"browniec-{version}-{system}-amd64-sdk.{extension}")
             for system, extension in (("windows", "zip"), ("linux", "tar.gz"))}
    snapshots = read_snapshots(directory, {name for pair in names.values() for name in pair})

    for system, (cli_name, sdk_name) in names.items():
        target = f"{system}/amd64"
        exe = "browniec.exe" if system == "windows" else "browniec"
        files, info = cli.read_verified(snapshots[cli_name], system, exe)
        sdk = work / f"{system}-sdk"
        if system == "windows":
            windows.unpack_verified(BytesIO(snapshots[sdk_name]), sdk, {exe: files[exe]})
            sdk_info = json.loads((sdk / windows.SDK_INFO).read_bytes())
            sdk_legal = {name: (sdk / name).read_bytes() for name in LEGAL_FILES}
            if sdk_info["cliArchiveSha256"] != sha256(snapshots[cli_name]):
                raise ValueError("Windows SDK points to a different CLI archive")
        else:
            sdk_files = linux.read_verified(snapshots[sdk_name])
            sdk_info = json.loads(sdk_files[linux.RECEIPT])["release"]
            sdk_legal = {name: sdk_files[name] for name in LEGAL_FILES}
        identity = {"version": version, "commit": commit, "target": target, "lockSha256": lock,
                    "compiler": {**pin["compiler"], "sha256": pin["platforms"][target]["sha256"]},
                    "sdk": pin["sdk"]}
        for metadata in (info, sdk_info):
            if any(metadata.get(key) != value for key, value in identity.items()):
                raise ValueError(f"{target} archive does not match the expected release source")
        if sdk_legal != legal or any(files.get(name) != data for name, data in legal.items()):
            raise ValueError(f"{target} archive carries different licensing text")
    print(f"PASS all four archive checksums and source identities at {commit}", flush=True)
    return names, snapshots


def check_native(system, names, snapshots, work, adapter, commit):
    directory = work / "cli"
    exe = "browniec.exe" if system == "windows" else "browniec"
    cli.verify(snapshots[names[0]], directory, system, exe)
    sdk = work / f"{system}-sdk"

    def run(tool, *args):
        subprocess.run([sys.executable, "-B", ROOT / "tools" / tool, *args], cwd=ROOT,
                       check=True, timeout=600)

    if system == "windows":
        windows.smoke(sdk)
        windows.smoke_sdk(sdk / "embed")
        run("check-cli-contract.py", "--exe", directory / exe, "--adapter-exe", adapter.resolve())
        run("check-verifier-locations.py")
    else:
        linux.extract(snapshots[names[1]], sdk)
        linux.builder.verify_sdk("cc", work, sdk)
        worker_source = source_file(commit, "native/linux-input-worker.c")
        flags = ["--configured-isolation"] if b"bc_linux_project_worker_begin(" in worker_source else []
        run("verify-linux-cli.py", directory / exe, *flags)
    print(f"PASS native CLI and revision-2 SDK checks from {names[0]}", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path, help="directory containing the four archives and SHA256SUMS.txt")
    parser.add_argument("--source", required=True, help="candidate Git ref to compare with all four archives")
    parser.add_argument("--adapter-exe", type=Path, help="Windows quick-start adapter fixture built with MSVC")
    args = parser.parse_args()
    if sys.platform not in cli.SYSTEMS or platform.machine().lower() not in ("amd64", "x86_64"):
        parser.error("a native Windows or Linux AMD64 host is required")
    system = cli.SYSTEMS[sys.platform][0]
    if (system == "windows") != bool(args.adapter_exe):
        parser.error("--adapter-exe is required on Windows and only used on Windows")
    if args.adapter_exe and not args.adapter_exe.is_file():
        parser.error("--adapter-exe must name a built fixture")
    commit = subprocess.check_output(
        ["git", "rev-parse", "--verify", "--end-of-options", f"{args.source}^{{commit}}"],
        cwd=ROOT, text=True, timeout=15,
    ).strip()
    with TemporaryDirectory(prefix="browniec-release-check-") as temporary:
        work = Path(temporary)
        names, snapshots = check_candidate(args.directory, work, commit)
        check_native(system, names[system], snapshots, work, args.adapter_exe, commit)


if __name__ == "__main__":
    main()
