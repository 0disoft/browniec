"""Archive and process helpers shared by the native CLI packaging tools."""

from collections.abc import Callable
import ctypes
import errno
import hashlib
import json
import os
from pathlib import Path
import re
import struct
import subprocess
from tempfile import TemporaryDirectory
import tomllib
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo


CHECKSUMS = "SHA256SUMS.txt"
LEGAL_FILES = {"LICENSE", "THIRD_PARTY_NOTICES.md"}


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


def release_identity_from_files(read: Callable[[str], bytes], commit: str, target: str):
    pin = json.loads(read("toolchain.json"))
    version = tomllib.loads(read("fairy.toml").decode("utf-8"))["package"]["version"]
    if tuple(map(int, version.split("."))) >= (0, 14, 0):
        expected = f'pub fn ref u8[] version(){{return b"{version}";}}'.encode("ascii")
        if expected not in read("src/cli_release.fy").splitlines():
            raise ValueError("The CLI release version must match fairy.toml")
    return {
        "commit": commit,
        "version": version,
        "target": target,
        "lockSha256": sha256(read("fairy.lock")),
        "compiler": {**pin["compiler"], "sha256": pin["platforms"][target]["sha256"]},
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
