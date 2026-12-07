"""Exercise interrupted and competing publication of a finished archive."""

from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
from time import monotonic, sleep
from unittest.mock import patch

from cli_package import publish_archive


def interruptible_write(destination):
    write_bytes = Path.write_bytes

    def pause(staged, data):
        write_bytes(staged, data[:1])
        destination.with_suffix(".ready").touch()
        sleep(30)
        raise TimeoutError("The publication test did not stop its writer")

    with patch.object(Path, "write_bytes", pause):
        publish_archive(destination, b"interrupted archive")


def verify(destination):
    with subprocess.Popen([sys.executable, "-B", __file__, str(destination)]) as writer:
        try:
            ready = destination.with_suffix(".ready")
            deadline = monotonic() + 10
            while not ready.exists():
                if writer.poll() is not None or monotonic() >= deadline:
                    raise RuntimeError("The publication test did not reach the interrupted write")
                sleep(0.01)
            assert not destination.exists()
        finally:
            if writer.poll() is None:
                writer.kill()
            writer.wait(timeout=5)

    assert not destination.exists()
    snapshot = b"complete candidate"
    publish_archive(destination, snapshot)
    try:
        publish_archive(destination, b"competing candidate")
    except FileExistsError:
        pass
    else:
        raise AssertionError("The publisher replaced an existing archive")
    assert destination.read_bytes() == snapshot


if __name__ == "__main__":
    if len(sys.argv) == 2:
        interruptible_write(Path(sys.argv[1]))
    else:
        with TemporaryDirectory(prefix="browniec-archive-test-") as directory:
            verify(Path(directory) / "candidate.zip")
        print("PASS: interrupted write, clean retry and no replacement of an existing archive")
