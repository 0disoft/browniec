"""Check release notice validation with synthetic source files."""

import json
import unittest

from cli_package import release_identity_from_files


REVISION = "1" * 40
SDK_DIGEST = "fysrc1-sha256-" + "2" * 64
NOTICE = f"""The native Brownie C CLI and C SDK incorporate Fairy C runtime and SDK code from
`v1.2.3`, revision `{REVISION}`, and
SDK `1.0.0`. The incorporated code carries Apache-2.0.
See the pinned [Fairy C licensing declaration](https://github.com/0disoft/fairyc/blob/{REVISION}/LICENSING.md).
"""


class ReleaseNotices(unittest.TestCase):
    def setUp(self):
        pin = {
            "compiler": {"version": "v1.2.3", "revision": REVISION},
            "sdk": {"identity": "fairyc-sdk-stdlib/0", "version": "1.0.0", "sourceDigest": SDK_DIGEST},
            "source": {"repository": "https://github.com/0disoft/fairyc.git"},
            "platforms": {"windows/amd64": {"sha256": "3" * 64}},
        }
        lock = {"packages": [{"role": "standard-library", "sdkIdentity": "fairyc-sdk-stdlib/0",
                              "version": "1.0.0", "sourceDigest": SDK_DIGEST}]}
        transport = {"compilerRevision": REVISION, "runtimeInputs": [{"revision": REVISION}]}
        self.files = {"toolchain.json": json.dumps(pin).encode(),
                      "fairy.lock": json.dumps(lock).encode(),
                      "native/runtime-engine/transport.json": json.dumps(transport).encode(),
                      "THIRD_PARTY_NOTICES.md": NOTICE.encode()}
        self.set_version("0.43.0")

    def set_version(self, version):
        self.files["fairy.toml"] = f'[package]\nversion = "{version}"\n'.encode()
        self.files["src/cli_release.fy"] = f'pub fn ref u8[] version(){{return b"{version}";}}\n'.encode()

    def identity(self):
        return release_identity_from_files(self.files.__getitem__, "4" * 40, "windows/amd64")

    def test_matching_notice(self):
        self.assertEqual(self.identity()["sdk"]["version"], "1.0.0")

    def test_linux_compiler_override(self):
        revision = "6" * 40
        pin = json.loads(self.files["toolchain.json"])
        pin["platforms"]["linux/amd64"] = {
            "compiler": {"version": "v2.0.0", "revision": revision, "bundledSdkVersion": "2.0.0"},
            "sha256": "7" * 64,
        }
        self.files["toolchain.json"] = json.dumps(pin).encode()
        name = "native/runtime-engine/transport.json"
        transport = json.loads(self.files[name])
        transport["linuxCompilerRevision"] = revision
        self.files[name] = json.dumps(transport).encode()
        windows = NOTICE.replace("native Brownie", "native Windows Brownie")
        linux = windows.replace("Windows", "Linux").replace(REVISION, revision).replace("v1.2.3", "v2.0.0")
        self.files["THIRD_PARTY_NOTICES.md"] = (windows + linux).encode()
        self.assertEqual(self.identity()["compiler"]["revision"], REVISION)
        selected = release_identity_from_files(self.files.__getitem__, "4" * 40, "linux/amd64")
        self.assertEqual(selected["compiler"]["revision"], revision)
        self.assertEqual(selected["sdk"]["version"], "1.0.0")
        self.files["THIRD_PARTY_NOTICES.md"] = windows.encode()
        with self.assertRaisesRegex(ValueError, "THIRD_PARTY_NOTICES.md"):
            release_identity_from_files(self.files.__getitem__, "4" * 40, "linux/amd64")

    def test_stale_attribution_fields(self):
        for field in ("`v1.2.3`", f"`{REVISION}`", "SDK `1.0.0`", f"/{REVISION}/LICENSING.md"):
            with self.subTest(field=field):
                self.files["THIRD_PARTY_NOTICES.md"] = NOTICE.replace(field, "old").encode()
                with self.assertRaisesRegex(ValueError, "THIRD_PARTY_NOTICES.md"):
                    self.identity()

    def test_stale_lock_sdk(self):
        self.files["fairy.lock"] = self.files["fairy.lock"].replace(b"1.0.0", b"0.9.0")
        with self.assertRaisesRegex(ValueError, "does not match fairy.lock"):
            self.identity()

    def test_stale_embedded_runtime(self):
        filename = "native/runtime-engine/transport.json"
        transport = json.loads(self.files[filename])
        transport["runtimeInputs"].append({"revision": "5" * 40})
        self.files[filename] = json.dumps(transport).encode()
        with self.assertRaisesRegex(ValueError, "does not match the Engine runtime sources"):
            self.identity()

    def test_legacy_release_stays_verifiable(self):
        self.set_version("0.42.0")
        self.files["THIRD_PARTY_NOTICES.md"] = b"Historical notice"
        self.assertEqual(self.identity()["version"], "0.42.0")


if __name__ == "__main__":
    unittest.main()
