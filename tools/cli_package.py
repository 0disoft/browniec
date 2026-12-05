"""Archive and process helpers shared by the native CLI packaging tools."""

import hashlib
import os
from pathlib import Path
import struct
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo


CHECKSUMS = "SHA256SUMS.txt"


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


def write_archive(archive, files, executable=None):
    with ZipFile(archive, "x") as bundle:
        for name, data in sorted(files.items()):
            member = ZipInfo(name)
            member.create_system = 0
            if name == executable:
                member.create_system = 3
                member.external_attr = 0o100755 << 16
            bundle.writestr(member, data, compress_type=ZIP_DEFLATED, compresslevel=9)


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
