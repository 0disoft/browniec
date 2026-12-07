"""Exercise interrupted and competing publication of a finished archive."""

from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
from time import monotonic, sleep
from unittest.mock import patch

from cli_package import publish_archive


def wait_for_marker(marker, writer=None):
    deadline = monotonic() + 10
    while not marker.exists():
        if (writer is not None and writer.poll() is not None) or monotonic() >= deadline:
            raise RuntimeError(f'The publication test did not reach {marker.name}')
        sleep(0.01)


def paused_write(destination, resume=None):
    write_bytes = Path.write_bytes

    def pause(staged, data):
        write_bytes(staged, data[:1] if resume is None else data)
        destination.with_suffix(".ready").touch()
        if resume is None:
            sleep(30)
            raise TimeoutError("The publication test did not stop its writer")
        wait_for_marker(resume)
        return len(data)

    with patch.object(Path, "write_bytes", pause):
        publish_archive(destination, b"first archive")


def verify(destination):
    with subprocess.Popen([sys.executable, "-B", __file__, str(destination)]) as writer:
        try:
            wait_for_marker(destination.with_suffix(".ready"), writer)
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


def verify_competing_publishers(destination):
    resume = destination.with_suffix(".resume")
    args = [sys.executable, "-B", __file__, str(destination), str(resume)]
    with subprocess.Popen(args) as writer:
        try:
            wait_for_marker(destination.with_suffix(".ready"), writer)
            assert not destination.exists()
            winner = b"winning archive"
            publish_archive(destination, winner)
            resume.touch()
            assert writer.wait(timeout=5) == 0, "The staged competitor did not reject the occupied name"
            assert destination.read_bytes() == winner
        finally:
            if writer.poll() is None:
                writer.kill()
                writer.wait(timeout=5)


if __name__ == "__main__":
    if len(sys.argv) == 2:
        paused_write(Path(sys.argv[1]))
    elif len(sys.argv) == 3:
        try:
            paused_write(Path(sys.argv[1]), Path(sys.argv[2]))
        except FileExistsError:
            pass
        else:
            raise AssertionError("The staged competitor did not report FileExistsError")
    else:
        with TemporaryDirectory(prefix="browniec-archive-test-") as directory:
            verify(Path(directory) / "candidate.zip")
            verify_competing_publishers(Path(directory) / "race.zip")
        print("PASS: interrupted write, clean retry, and concurrent and sequential no-replace publication")
