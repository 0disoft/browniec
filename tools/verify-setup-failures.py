"""Exercise setup failures inside isolated local installation directories."""
from http.client import HTTPResponse, IncompleteRead
from importlib import import_module
import json
from pathlib import Path
import shutil
import socket
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

SETUP = import_module('setup-toolchain')
ROOT = Path(__file__).resolve().parents[1]


class InstallTests(unittest.TestCase):
    def setUp(self):
        work = TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name)
        for filename in ('toolchain.json', 'fairy.lock'):
            shutil.copyfile(ROOT / filename, self.root / filename)
        self.output = self.root / 'build/toolchain'
        self.output.mkdir(parents=True)
        target = SETUP.host_target()
        config = SETUP.load_config(self.root)
        self.compiler = self.output / config['platforms'][target]['executable']
        self.compiler.write_bytes(b'previous')

    def check_failure(self):
        self.assertEqual(self.compiler.read_bytes(), b'previous')
        receipt = json.loads((self.output / 'setup-receipt.json').read_bytes())
        self.assertEqual(receipt, {'status': 'failed'})

    def test_truncated_download(self):
        client, server = socket.socketpair()
        self.addCleanup(client.close)
        with server:
            server.sendall(b'HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n5\r\nab')
        response = HTTPResponse(client)
        self.addCleanup(response.close)
        response.begin()
        with patch.object(SETUP, 'urlopen', return_value=response):
            with self.assertRaisesRegex(SETUP.SetupError, 'Cannot acquire.*IncompleteRead') as caught:
                SETUP.setup(self.root, from_release=True)
        self.assertIsInstance(caught.exception.__cause__, IncompleteRead)
        self.check_failure()
        self.assertFalse(list(self.output.glob('.setup-*')))


if __name__ == '__main__':
    unittest.main()
