"""Exercise setup failures inside isolated local installation directories."""
from contextlib import redirect_stderr
from io import StringIO
from http.client import HTTPResponse, IncompleteRead
from importlib import import_module
import json
from pathlib import Path
import shutil
import socket
import sys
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

    def test_cleanup_failure_retains_original_cli_error(self):
        errors = StringIO()
        with (patch.object(SETUP, '__file__', str(self.root/'tools/setup-toolchain.py')),
              patch.object(sys, 'argv', ['setup-toolchain.py', '--from-release']),
              patch.object(SETUP, 'urlopen', side_effect=ConnectionResetError('transfer interrupted')),
              patch.object(SETUP, 'remove_scratch', side_effect=PermissionError('cleanup denied')),
              redirect_stderr(errors), self.assertRaises(SystemExit) as exit_status):
            SETUP.main()
        self.assertEqual(exit_status.exception.code, 1)
        self.assertIn('transfer interrupted', errors.getvalue())
        self.assertIn('cleanup denied', errors.getvalue())
        self.check_failure()

    def test_failure_receipt_error_is_also_preserved(self):
        write = SETUP.write_receipt

        def write_initial_only(path, data):
            if data['status'] == 'failed':
                raise OSError('receipt unavailable')
            write(path, data)

        with (patch.object(SETUP, 'urlopen', side_effect=ConnectionResetError('connection lost')),
              patch.object(SETUP, 'write_receipt', side_effect=write_initial_only),
              patch.object(SETUP, 'remove_scratch', side_effect=PermissionError('cleanup denied')),
              self.assertRaises(SETUP.SetupError) as caught):
            SETUP.setup(self.root, from_release=True)
        for reason in ('connection lost', 'receipt unavailable', 'cleanup denied'):
            self.assertIn(reason, str(caught.exception))
        self.assertEqual(self.compiler.read_bytes(), b'previous')


if __name__ == '__main__':
    unittest.main()
