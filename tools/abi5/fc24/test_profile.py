"""Offline rejection tests for the isolated host SDK assembler."""

import hashlib
import json
import subprocess
import sys
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

from companions import stage


class BuildSelectionTests(unittest.TestCase):
    def reject(self, reason, *args):
        builder = Path(__file__).resolve().parents[2] / "build-abi5.py"
        with TemporaryDirectory() as tmp:
            fake = Path(tmp) / "fairyc"
            fake.write_bytes(b"not the approved compiler")
            result = subprocess.run(
                [sys.executable, "-B", builder, "--fairyc24", fake, *args],
                cwd=tmp, capture_output=True, text=True, timeout=20,
            )
            self.assertNotEqual(result.returncode, 0)
            self.assertIn(reason, result.stderr)
            self.assertFalse((Path(tmp) / "out/native/receipt.json").exists())

    def test_no_live_switch(self):
        self.reject("--fairyc24 requires --candidate")

    def test_no_implicit_reference_fallback(self):
        self.reject("excludes --reference", "--reference", "--candidate", "out")

    def test_compiler_pin_before_execution(self):
        self.reject("Expected the pinned Fairy C", "--candidate", "out")


class ProfileTests(unittest.TestCase):
    def setUp(self):
        work = TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name)
        self.pair = self.root / "pair"
        self.pair.mkdir()
        self.report = self.pair / "pair.json"
        lib = self.root / "native/lib/libbrownie.so.5"
        lib.parent.mkdir(parents=True)
        lib.write_bytes(b"native test fixture")
        self.receipt = dict(abiRevision=5, version="3.70.0", compilerRevision="candidate",
                            sourceDigest="reviewed", target="x86_64-linux-gnu",
                            librarySha256=hashlib.sha256(lib.read_bytes()).hexdigest())
        (self.root / "native/receipt.json").write_text(json.dumps(self.receipt))

    def assemble(self, files, **changes):
        report = dict(schema="fairyc.brownie-pair-run/v1", files=files,
                      receipts=dict(native=self.receipt, reference={**self.receipt, **changes}))
        self.report.write_text(json.dumps(report))
        stage(self.root, self.pair, hashlib.sha256(self.report.read_bytes()).hexdigest())

    def test_wrong_pin(self):
        self.report.write_bytes(b"{}")
        with self.assertRaisesRegex(ValueError, "Unexpected paired report"):
            stage(self.root, self.pair, "0" * 64)

    def test_mixed_engine(self):
        with self.assertRaisesRegex(ValueError, "Different reference sourceDigest"):
            self.assemble({}, sourceDigest="different")

    def test_damaged_companion_cannot_publish(self):
        path = self.pair / "candidate/web/scalar.wasm"
        path.parent.mkdir(parents=True)
        path.write_bytes(b"changed")
        with self.assertRaisesRegex(ValueError, "Changed companion file"):
            self.assemble({"web/scalar.wasm": {"sha256": "0" * 64}})
        self.assertFalse((self.root / "web").exists())
        self.assertFalse((self.root / "reference").exists())

    def test_existing_sdk_preserved(self):
        (self.root / "web").mkdir()
        with self.assertRaises(FileExistsError):
            self.assemble({})
        self.assertTrue((self.root / "web").is_dir())


if __name__ == "__main__":
    unittest.main()
