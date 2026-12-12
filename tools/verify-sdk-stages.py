"""Exercise Linux SDK command failures without touching installed artifacts."""
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
import time
import unittest

from embed_sdk_build import linux_stage


class StageTests(unittest.TestCase):
    def test_binary_and_exit_status(self):
        command = [sys.executable, '-c', 'import os; os.write(1, bytes([0,255,10]))']
        self.assertEqual(linux_stage('bytes', command, stdout=subprocess.PIPE, timeout=5),
                         bytes([0, 255, 10]))
        with self.assertRaises(subprocess.CalledProcessError) as failure:
            linux_stage('compile', [sys.executable, '-c', 'raise SystemExit(7)'], timeout=5)
        self.assertEqual(failure.exception.returncode, 7)

    def test_stalled_subprocess(self):
        with TemporaryDirectory() as work:
            child = """from pathlib import Path
import time
Path('ready').touch()
for _ in range(500):
    if Path('resume').exists():
        Path('survived').touch()
        break
    time.sleep(0.02)
"""
            parent = """import subprocess, sys
subprocess.run([sys.executable, '-c', sys.argv[1]], check=True)
"""
            with self.assertRaisesRegex(RuntimeError, 'fixture timed out after 2 seconds'):
                linux_stage('fixture', [sys.executable, '-c', parent, child],
                            timeout=2, cwd=work, stdout=subprocess.PIPE)
            self.assertTrue((Path(work)/'ready').exists())
            (Path(work)/'resume').touch()
            time.sleep(0.3)
            self.assertFalse((Path(work)/'survived').exists())


if __name__ == '__main__':
    unittest.main()
