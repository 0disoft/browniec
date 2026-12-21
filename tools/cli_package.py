"""Archive and process helpers shared by the native CLI packaging tools."""

import ctypes
import errno
import hashlib
import json
import os
import re
import struct
import subprocess
import tomllib
from collections.abc import Callable
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZIP_DEFLATED, ZIP_STORED, ZipFile, ZipInfo

CHECKSUMS = "SHA256SUMS.txt"
LEGAL_FILES = {"LICENSE", "THIRD_PARTY_NOTICES.md"}
ARCHIVE_FILE_LIMIT = 32 * 1024 * 1024
ARCHIVE_CONTENT_LIMIT = 64 * 1024 * 1024
ARCHIVE_METADATA_LIMIT = 64 * 1024


def read_bounded(stream, limit, name):
    data = stream.read(limit + 1)
    if len(data) > limit:
        raise ValueError(f"{name} exceeds the {limit}-byte limit")
    return data


def read_archive_snapshot(path):
    with path.open("rb") as stream:
        return read_bounded(stream, ARCHIVE_FILE_LIMIT, path.name)


def checked_zip_names(archive):
    entries = archive.infolist()
    if sum(entry.file_size for entry in entries) > ARCHIVE_CONTENT_LIMIT:
        raise ValueError(f"Expanded ZIP exceeds the {ARCHIVE_CONTENT_LIMIT}-byte limit")
    if any(entry.compress_type not in (ZIP_STORED, ZIP_DEFLATED) for entry in entries):
        raise ValueError("Unexpected ZIP compression method")
    return [entry.filename for entry in entries]


def read_zip_member(archive, name):
    member = archive.getinfo(name)
    with archive.open(member) as stream:
        return read_bounded(stream, member.file_size, name)


def archive_metadata(data):
    if len(data) > ARCHIVE_METADATA_LIMIT:
        raise ValueError(f"Release archive metadata exceeds the {ARCHIVE_METADATA_LIMIT}-byte limit")
    return json.loads(data)


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def require_windows_x64(data, *, dll=False):
    if len(data) < 64 or data[:2] != b"MZ":
        raise ValueError("Expected a Windows PE image")
    offset = struct.unpack_from("<I", data, 0x3C)[0]
    if offset < 64 or offset + 26 > len(data) or data[offset:offset + 4] != b"PE\0\0":
        raise ValueError("Invalid Windows PE header")
    machine = struct.unpack_from("<H", data, offset + 4)[0]
    flags, magic = struct.unpack_from("<HH", data, offset + 22)
    if machine != 0x8664 or magic != 0x20B or bool(flags & 0x2000) != dll:
        raise ValueError("Unexpected Windows x64 PE image kind")


def checksums(files):
    return "".join(f"{sha256(data)}  {name}\n" for name, data in sorted(files.items())).encode("ascii")


def json_bytes(value):
    return (json.dumps(value, indent=2, sort_keys=True) + "\n").encode("ascii")


def release_identity(source, commit, target):
    return release_identity_from_files(lambda name: (source / name).read_bytes(), commit, target)


def require_fairy_notice(read, pin, lock_data, target):
    compiler = pin["platforms"][target].get("compiler", pin["compiler"])
    sdk = pin["sdk"]
    revision = compiler["revision"]
    sdk_packages = [package for package in json.loads(lock_data)["packages"]
                    if package["role"] == "standard-library"]
    if [(package["sdkIdentity"], package["version"], package["sourceDigest"])
            for package in sdk_packages] != [(sdk["identity"], sdk["version"], sdk["sourceDigest"])]:
        raise ValueError("The pinned Fairy C SDK does not match fairy.lock")
    transport = json.loads(read("native/runtime-engine/transport.json"))
    runtime_revision = transport["compilerRevision"]
    selected = transport.get("linuxCompilerRevision", runtime_revision) if target == "linux/amd64" else runtime_revision
    if (selected != revision
            or {entry["revision"] for entry in transport["runtimeInputs"]} != {runtime_revision}):
        raise ValueError("The pinned Fairy C revision does not match the Engine runtime sources")
    notice = " ".join(read("THIRD_PARTY_NOTICES.md").decode("utf-8").split())
    system = target.split("/")[0].capitalize() + " " if "linuxCompilerRevision" in transport else ""
    declaration = (f"The native {system}Brownie C CLI and C SDK incorporate Fairy C runtime and SDK code from "
                   f'`{compiler["version"]}`, revision `{revision}`, and SDK `{sdk["version"]}`.')
    bundled = compiler.get("bundledSdkVersion", sdk["version"])
    if bundled != sdk["version"]:
        declaration = (f"The native {system}Brownie C CLI and C SDK use Fairy C "
                       f'`{compiler["version"]}`, revision `{revision}`, with bundled SDK `{bundled}`. '
                       f'The project locks standard-library SDK `{sdk["version"]}`.')
    repository = pin["source"]["repository"].removesuffix(".git")
    license_link = f"[Fairy C licensing declaration]({repository}/blob/{revision}/LICENSING.md)"
    if declaration not in notice or license_link not in notice:
        raise ValueError("THIRD_PARTY_NOTICES.md must identify the pinned Fairy C compiler, SDK and license")


def release_identity_from_files(read: Callable[[str], bytes], commit: str, target: str):
    pin = json.loads(read("toolchain.json"))
    version = tomllib.loads(read("fairy.toml").decode("utf-8"))["package"]["version"]
    version_tuple = tuple(map(int, version.split(".")))
    if version_tuple >= (0, 14, 0):
        expected = f'pub fn ref u8[] version(){{return b"{version}";}}'.encode("ascii")
        if expected not in read("src/cli_release.fy").splitlines():
            raise ValueError("The CLI release version must match fairy.toml")
    lock_data = read("fairy.lock")
    if version_tuple >= (0, 43, 0):
        require_fairy_notice(read, pin, lock_data, target)
    platform = pin["platforms"][target]
    return {
        "commit": commit,
        "version": version,
        "target": target,
        "lockSha256": sha256(lock_data),
        "compiler": {**platform.get("compiler", pin["compiler"]), "sha256": platform["sha256"]},
        "sdk": pin["sdk"],
    }


def checked_release_source(source, target):
    def git(*args):
        return subprocess.check_output(["git", *args], cwd=source, text=True).strip()

    if git("status", "--porcelain", "--untracked-files=normal"):
        raise ValueError("The SDK release requires a clean Git checkout")
    return release_identity(source, git("rev-parse", "HEAD"), target)


def require_digest(value):
    if not isinstance(value, str) or not re.fullmatch(r"[a-f0-9]{64}", value):
        raise ValueError("Expected a lowercase SHA-256 digest")


def require_identity(info, target):
    if info["target"] != target or not re.fullmatch(r"[a-f0-9]{40}", info["commit"]):
        raise ValueError("Unexpected release target or source commit")
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", info["version"]):
        raise ValueError("Expected a final Brownie C release version")
    sdk_digest = info["sdk"]["sourceDigest"]
    if not sdk_digest.startswith("fysrc1-sha256-"):
        raise ValueError("Unexpected Fairy SDK digest format")
    for value in (info["lockSha256"], info["compiler"]["sha256"], sdk_digest.removeprefix("fysrc1-sha256-")):
        require_digest(value)


def write_archive(archive, files, executable=None):
    with ZipFile(archive, "x") as bundle:
        for name, data in sorted(files.items()):
            member = ZipInfo(name)
            member.create_system = 0
            if name == executable:
                member.create_system = 3
                member.external_attr = 0o100755 << 16
            bundle.writestr(member, data, compress_type=ZIP_DEFLATED, compresslevel=9)


def publish_archive(destination: Path, snapshot: bytes) -> None:
    with TemporaryDirectory(prefix=".browniec-archive-", dir=destination.parent) as temporary:
        staged = Path(temporary) / destination.name
        staged.write_bytes(snapshot)
        if os.name == "nt":
            staged.rename(destination)
            return

        # Linux rename() can replace an existing candidate. Use the no-replace
        # operation when available, including on filesystems without hard links.
        rename = getattr(ctypes.CDLL(None, use_errno=True), "renameat2", None)
        if rename is not None:
            rename.argtypes = (ctypes.c_int, ctypes.c_char_p, ctypes.c_int, ctypes.c_char_p, ctypes.c_uint)
            rename.restype = ctypes.c_int
            current_directory, no_replace = -100, 1  # AT_FDCWD, RENAME_NOREPLACE
            if rename(current_directory, os.fsencode(staged),
                      current_directory, os.fsencode(destination), no_replace) == 0:
                return
            error = ctypes.get_errno()
            if error not in (errno.ENOSYS, errno.EINVAL, errno.EOPNOTSUPP):
                raise OSError(error, os.strerror(error), destination)
        os.link(staged, destination)


def runtime_environment(directory):
    if os.name != "nt":
        return {"PATH": "/nonexistent", "LC_ALL": "C", "TMPDIR": str(directory)}
    windows = Path(os.environ["SystemRoot"])
    return {
        "SystemRoot": str(windows),
        "WINDIR": str(windows),
        "PATH": os.pathsep.join(map(str, (windows / "System32", windows))),
        "TEMP": str(directory),
        "TMP": str(directory),
    }
