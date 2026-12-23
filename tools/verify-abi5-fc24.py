"""Check the integrated migration contract and reject changes on a disposable copy."""

import argparse
import json
import shutil
import tempfile
from pathlib import Path

from abi5 import bundle
from abi5.fc24.integrated import verify_contract


def verify(candidate):
    with tempfile.TemporaryDirectory() as tmp:
        copy = Path(tmp) / "copy"
        shutil.copytree(candidate, copy, symlinks=True)
        verify_contract(copy)
        for name in (
            ".build/native/engine/src/vm.fy",
            ".build/adapter-engine/src/vm.fy",
            ".build/native/engine/fairy.lock",
            ".build/native/engine/host/host.c",
            ".build/adapter-engine/fairy.lock",
            ".build/reference/fc5.o",
            "web/scalar.wasm",
            "web/fairyc.wasm",
            "web/web-build.json",
            "reference/lib/libbrownie.so.5",
        ):
            path = copy / name
            if path.resolve() != path or not path.is_file():
                raise ValueError(f"unsafe test fixture: {path}")
            original = path.read_bytes()
            path.write_bytes(original + b" ")
            try:
                verify_contract(copy)
            except ValueError:
                print("PASS rejected changed", name)
            else:
                raise AssertionError(name)
            path.write_bytes(original)
        verify_contract(copy)
        record = copy / "web/build.json"
        data = bundle.read(record)
        if record.resolve() != record:
            raise ValueError("unexpected manifest link")
        record.write_text(json.dumps(dict(data, verificationOnly=True)))
        try:
            bundle.describe(copy)
        except ValueError as error:
            if "verification-only" not in str(error):
                raise
            print("PASS rejected verification-only combination")
        else:
            raise AssertionError("accepted rehearsal SDK")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("candidate", type=Path)
    verify(parser.parse_args().candidate)
