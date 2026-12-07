import errno
import os
from pathlib import Path
import sys
import time


def main():
    inherited = int(os.environ["BC_ADAPTER_TEST_FD"])
    try:
        os.fstat(inherited)
    except OSError as e:
        if e.errno != errno.EBADF:
            raise
    else:
        return 10

    request = sys.stdin.buffer.read()
    payload = bytes((1, 0, 3, 0, 0, 0, 4, 0, 0, 0, 41, 0, 0, 0))
    if (len(request) != 64 + len(payload) or request[:5] != b"BCA1\x00"
            or int.from_bytes(request[28:32], "little") != len(payload) or request[64:] != payload):
        return 11
    with Path(os.environ["BC_ADAPTER_TEST_LOG"]).open("a", encoding="ascii") as log:
        log.write(f"{os.getpid()}\n")

    mode = os.environ["BC_ADAPTER_TEST_MODE"]
    reply = bytearray(request[:64])
    answer = bytes((3, 0, 0, 0, 4, 0, 0, 0, 42, 0, 0, 0))
    reply[4] = 1
    reply[28:32] = (4097 if mode == "oversized" else len(answer)).to_bytes(4, "little")
    if mode == "binding":
        reply[32] ^= 1
    if mode == "correlation":
        reply[8] ^= 1

    reply.extend(answer)
    if mode in {"slow", "cancel"}:
        sys.stdout.buffer.write(reply[:65])
        sys.stdout.buffer.flush()
        time.sleep(20)
    elif mode == "short":
        sys.stdout.buffer.write(reply[:-1])
    elif mode == "duplicate":
        sys.stdout.buffer.write(reply * 2)
    else:
        # Exercise independent header and body reception.
        sys.stdout.buffer.write(reply[:64])
        sys.stdout.buffer.flush()
        sys.stdout.buffer.write(reply[64:])
    return 12 if mode == "nonzero" else 0


if __name__ == "__main__":
    sys.exit(main())
