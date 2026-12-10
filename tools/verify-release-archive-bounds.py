"""Exercise release archive size checks using small fixtures."""

from gzip import compress
from importlib import import_module
from io import BytesIO
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch
from zipfile import ZIP_DEFLATED, ZipFile

import cli_package


cli = import_module("package-cli")
windows = import_module("package-windows")
linux = import_module("package-linux-c-sdk")
candidate = import_module("verify-release-candidate")


class ReleaseArchiveBounds(unittest.TestCase):
    def test_archive_file_size(self):
        with TemporaryDirectory() as directory, patch.object(cli_package, "ARCHIVE_FILE_LIMIT", 4):
            artifact = Path(directory) / "archive.zip"
            artifact.write_bytes(b"1234")
            self.assertEqual(cli_package.read_archive_snapshot(artifact), b"1234")
            artifact.write_bytes(b"12345")
            with self.assertRaisesRegex(ValueError, "archive.zip exceeds the 4-byte limit"):
                cli_package.read_archive_snapshot(artifact)

    def test_checksum_manifest_limit(self):
        with TemporaryDirectory() as directory:
            folder = Path(directory)
            (folder / cli_package.CHECKSUMS).write_bytes(b" " * 4097)
            with self.assertRaisesRegex(ValueError, "4096-byte limit"):
                candidate.read_snapshots(folder, {"archive.zip"})

    def test_metadata_limit_before_json_parsing(self):
        with patch.object(cli_package, "ARCHIVE_METADATA_LIMIT", 4):
            self.assertEqual(cli_package.archive_metadata(b"[12]"), [12])
            with self.assertRaisesRegex(ValueError, "metadata exceeds the 4-byte limit"):
                cli_package.archive_metadata(b"[123]")

    def test_zip_total_is_checked_before_any_member_read(self):
        archive = BytesIO()
        with ZipFile(archive, "w", ZIP_DEFLATED) as bundle:
            bundle.writestr(cli.BUILD_INFO, "1234")
            bundle.writestr("browniec.exe", "5678")
        with patch.object(cli_package, "ARCHIVE_CONTENT_LIMIT", 8), ZipFile(archive) as bundle:
            self.assertEqual(cli_package.checked_zip_names(bundle), [cli.BUILD_INFO, "browniec.exe"])
            self.assertEqual(cli_package.read_zip_member(bundle, cli.BUILD_INFO), b"1234")
        with patch.object(cli_package, "ARCHIVE_CONTENT_LIMIT", 7):
            with self.assertRaisesRegex(ValueError, "Expanded ZIP exceeds the 7-byte limit"):
                cli.read_verified(archive.getvalue(), "windows", "browniec.exe")
            with self.assertRaisesRegex(ValueError, "Expanded ZIP exceeds the 7-byte limit"):
                windows.unpack_verified(archive, None, {})

    def test_tar_budget_before_member_parsing(self):
        archive = compress(bytes(1024))
        with patch.object(linux, "ARCHIVE_CONTENT_LIMIT", 1024):
            with self.assertRaisesRegex(ValueError, "Unexpected Linux SDK archive entries"):
                linux.read_verified(archive)
        with patch.object(linux, "ARCHIVE_CONTENT_LIMIT", 1023):
            with self.assertRaisesRegex(ValueError, "Expanded Linux SDK archive exceeds the 1023-byte limit"):
                linux.read_verified(archive)


if __name__ == "__main__":
    unittest.main()
