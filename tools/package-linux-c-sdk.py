"""Assemble or verify a Linux AMD64 C SDK release archive."""

import argparse
from gzip import GzipFile
from importlib import import_module
from io import BytesIO
import json
import os
from pathlib import Path
import platform
import struct
import subprocess
import tarfile
from tempfile import TemporaryDirectory

from cli_package import (ARCHIVE_CONTENT_LIMIT, ARCHIVE_FILE_LIMIT, CHECKSUMS, LEGAL_FILES, archive_metadata,
                         checked_release_source, checksums, publish_archive, read_archive_snapshot, read_bounded,
                         require_digest, require_identity, runtime_environment, sha256)
import release_features


builder = import_module("build-linux-c-sdk")
LIBRARY = "libbrownie.so.2"
LINK = "libbrownie.so"
HEADER = "include/brownie.h"
SESSION_HEADER = "include/brownie_compile_session.h"
SCALAR_HEADER = "include/brownie_scalar_entry.h"
README = "README.md"
RECEIPT = "receipt.json"
SESSION_FILES = {SESSION_HEADER, "examples/policy-staged.json", "examples/run-staged.json"}
SDK_FILES = SESSION_FILES | {SCALAR_HEADER, LIBRARY, HEADER, RECEIPT, *(f"examples/{name}" for name in (
    "sdk-host.c", "policy-output.json", "run-output.json", "policy-host.json", "run-host.json"))}
FILES = SDK_FILES | LEGAL_FILES | {README}
COMMERCE = {f"examples/{name}" for name in builder.COMMERCE_FILES}


def has_commerce(release):
    return tuple(map(int, release["version"].split("."))) >= (0, 66, 0)


def require_receipt(files, *, require_features=True):
    receipt = archive_metadata(files[RECEIPT])
    release = receipt["release"]
    require_identity(release, "linux/amd64")
    if (receipt["target"] != builder.TARGET or receipt["profile"] != "optimized" or receipt["abiRevision"] != 2
            or receipt["compilerSha256"] != release["compiler"]["sha256"]
            or receipt["compilerRevision"] != release["compiler"]["revision"]
            or receipt["librarySha256"] != sha256(files[LIBRARY])
            or receipt["headerSha256"] != sha256(files[HEADER])
            or receipt.get("scalarHeaderSha256") != (sha256(files[SCALAR_HEADER]) if SCALAR_HEADER in files else None)
            or receipt.get("sessionHeaderSha256") != (sha256(files[SESSION_HEADER]) if SESSION_HEADER in files else None)):
        raise ValueError("Linux SDK build receipt does not match the archive")
    elf = files[LIBRARY]
    if len(elf) < 64 or elf[:7] != b"\x7fELF\x02\x01\x01" or struct.unpack_from("<HH", elf, 16) != (3, 62):
        raise ValueError("Expected a Linux AMD64 shared object")
    if require_features and release_features.enabled(release["version"]):
        headers = {name: files["include/" + name] for name in release_features.SDK_HEADERS}
        release_features.check_sdk(receipt["features"], release, headers)
    return release


def assemble(sdk):
    if (sdk / LINK).readlink() != Path(LIBRARY):
        raise ValueError("Unexpected Linux SDK link target")
    files = {name: (sdk / name).read_bytes() for name in SDK_FILES}
    files.update({name: (builder.ROOT / name).read_bytes() for name in LEGAL_FILES})
    files[README] = (builder.ROOT / "docs/embedding/linux-sdk-package.md").read_bytes()
    release = require_receipt(files, require_features=False)
    if release != checked_release_source(builder.ROOT, "linux/amd64"):
        raise ValueError("Linux SDK must come from the selected clean release source")
    if has_commerce(release):
        files.update({name: (sdk / name).read_bytes() for name in COMMERCE})
    if release_features.enabled(release["version"]):
        receipt = json.loads(files[RECEIPT])
        headers = {name: files["include/" + name] for name in release_features.SDK_HEADERS}
        read = lambda name: (builder.ROOT / name).read_bytes()
        runtimes = release_features.verified_runtimes(read, release["target"])
        receipt["features"] = release_features.sdk_report(release, headers, runtimes)
        files[RECEIPT] = (json.dumps(receipt, indent=2) + "\n").encode("utf-8")
    files[CHECKSUMS] = checksums(files)
    output = BytesIO()
    with GzipFile(fileobj=output, mode="wb", mtime=0) as compressed:
        with tarfile.open(fileobj=compressed, mode="w", format=tarfile.USTAR_FORMAT) as archive:
            for name in sorted(files):
                member = tarfile.TarInfo(name)
                member.mode = 0o644
                member.size = len(files[name])
                archive.addfile(member, BytesIO(files[name]))
            link = tarfile.TarInfo(LINK)
            link.type = tarfile.SYMTYPE
            link.linkname = LIBRARY
            link.mode = 0o777
            archive.addfile(link)
    return output.getvalue()


def read_verified(snapshot):
    if len(snapshot) > ARCHIVE_FILE_LIMIT:
        raise ValueError(f"Linux SDK archive exceeds the {ARCHIVE_FILE_LIMIT}-byte limit")
    with GzipFile(fileobj=BytesIO(snapshot)) as compressed:
        expanded = read_bounded(compressed, ARCHIVE_CONTENT_LIMIT, "Expanded Linux SDK archive")
    names = FILES | {CHECKSUMS, LINK}
    known = names | COMMERCE
    actual = set()
    with tarfile.open(fileobj=BytesIO(expanded), mode="r:") as archive:
        files = {}
        for member in archive:
            if member.name not in known or member.name in actual:
                raise ValueError("Unexpected Linux SDK archive entries")
            actual.add(member.name)
            if member.name == LINK:
                if not member.issym() or member.linkname != LIBRARY or member.size:
                    raise ValueError("Unexpected Linux SDK link target")
            else:
                if (member.type != tarfile.REGTYPE or member.mode != 0o644
                        or not 0 <= member.size <= len(expanded) - member.offset_data):
                    raise ValueError(f"Unexpected Linux SDK file type, mode or size: {member.name}")
                with archive.extractfile(member) as stream:
                    files[member.name] = stream.read()
    legacy = (names, names - {SCALAR_HEADER}, names - {SCALAR_HEADER} - SESSION_FILES)
    if actual != known and actual not in legacy:
        raise ValueError("Unexpected Linux SDK archive entries")
    if files.pop(CHECKSUMS) != checksums(files):
        raise ValueError("Linux SDK file checksum mismatch")
    release = require_receipt(files)
    if has_commerce(release) != (actual == known):
        raise ValueError("Linux SDK example set does not match the release version")
    return files


def extract(snapshot, installed):
    files = read_verified(snapshot)
    for name, data in files.items():
        path = installed / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
    (installed / LINK).symlink_to(LIBRARY)


def verify_runtime_host(host, sdk):
    environment = runtime_environment(sdk) | {"LD_LIBRARY_PATH": str(sdk)}
    for mode, expected in (("bytes", b"PASS bytes: 77 (41 00)\n"), ("host", b"PASS host: 77\n")):
        result = subprocess.run([host, mode], cwd=sdk, env=environment, capture_output=True, timeout=30)
        if (result.returncode, result.stdout, result.stderr) != (0, expected, b""):
            raise ValueError(f"Packaged SDK runtime example failed ({mode}): {result}")
        print(expected.decode("ascii"), end="")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--sdk", type=Path, help="SDK directory from a --release-source build")
    mode.add_argument("--verify", type=Path, metavar="TAR.GZ")
    parser.add_argument("--output", type=Path)
    parser.add_argument("--sha256")
    parser.add_argument("--cc", help="C compiler for extracted SDK smoke tests (defaults to CC or cc)")
    parser.add_argument("--runtime-host", type=Path, metavar="EXE",
                        help="verify the installed archive with a prelinked sdk-host example and no compiler")
    args = parser.parse_args()
    if platform.system() != "Linux" or platform.machine() != "x86_64":
        parser.error("Linux AMD64 is required")
    if args.runtime_host and (not args.verify or args.cc):
        parser.error("--runtime-host requires --verify and cannot be combined with --cc")
    if args.verify:
        if args.output or not args.sha256:
            parser.error("--verify requires --sha256 and takes no --output")
        digest = args.sha256.lower()
        require_digest(digest)
        snapshot = read_archive_snapshot(args.verify)
        if sha256(snapshot) != digest:
            raise ValueError("Linux SDK archive differs from the expected SHA-256")
    else:
        if not args.output or args.sha256 or args.output.exists():
            parser.error("--sdk requires a new --output and takes no --sha256")
        snapshot = assemble(args.sdk)

    with TemporaryDirectory(prefix="browniec-linux-sdk-") as temporary:
        work = Path(temporary)
        installed = work / "sdk"
        extract(snapshot, installed)
        if args.runtime_host:
            verify_runtime_host(args.runtime_host.resolve(strict=True), installed)
        else:
            compiler = args.cc if args.cc is not None else os.environ.get("CC", "cc")
            builder.verify_sdk(compiler, work, installed)
    destination = args.verify or args.output
    if args.sdk:
        destination.parent.mkdir(parents=True, exist_ok=True)
        publish_archive(destination, snapshot)
    print(f"{sha256(snapshot)}  {destination}")


if __name__ == "__main__":
    main()
