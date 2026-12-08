"""Check the live Brownie C console through a native CLI executable."""

import argparse
from contextlib import contextmanager
import os
from pathlib import Path
from queue import Empty, Queue
import signal
import subprocess
import sys
from tempfile import TemporaryDirectory, TemporaryFile
from threading import Thread
from time import monotonic

ROOT = Path(__file__).resolve().parents[1]
GAME = ROOT / 'examples/take-stones.brc'
PROJECT = ROOT / 'examples/projects/interactive-stones/project.json'
INTRO = b'Take the last stone to win.\n'
PROMPT = b' left. Take 1-3 (0 quits): '
TIMEOUT = 8


class Conversation:
    def __init__(self, process, timeout):
        self.process = process
        self.output = Queue()
        self.deadline = monotonic() + timeout
        self.reader = Thread(target=self.read_stdout, daemon=True)
        self.reader.start()

    def read_stdout(self):
        while chunk := self.process.stdout.read(1):
            self.output.put(chunk)
        self.output.put(b'')

    def expect(self, expected):
        received = bytearray()
        try:
            for byte in expected:
                chunk = self.output.get(timeout=max(0, self.deadline - monotonic()))
                received.extend(chunk)
                assert chunk and chunk[0] == byte, (expected, received)
        except Empty as error:
            raise AssertionError((expected, received)) from error

    def send(self, content):
        self.process.stdin.write(content)
        self.process.stdin.flush()

    def finish(self, status=0):
        assert self.process.wait(timeout=max(0.01, self.deadline - monotonic())) == status
        self.reader.join(timeout=1)
        assert not self.reader.is_alive()
        assert self.output.get_nowait() == b'', 'Unexpected trailing stdout'


@contextmanager
def start(exe, source, *, group=False, timeout=TIMEOUT, options=()):
    flags = subprocess.CREATE_NEW_PROCESS_GROUP if group and os.name == 'nt' else 0
    args = (['console', 'run', '--project', PROJECT, *options] if source == PROJECT
            else ['run', source, *options, '--interactive'])
    with TemporaryFile() as diagnostics:
        with subprocess.Popen([exe, *args], stdin=subprocess.PIPE,
                              stdout=subprocess.PIPE, stderr=diagnostics, bufsize=0,
                              creationflags=flags) as process:
            session = Conversation(process, timeout)
            try:
                yield session, diagnostics
            finally:
                if process.poll() is None:
                    process.kill()
                process.wait(timeout=TIMEOUT)
                session.reader.join(timeout=1)


def read_diagnostics(stream):
    stream.seek(0)
    return stream.read()


def play(exe, first, reply, left, last, outcome, source=GAME):
    with start(exe, source) as (session, diagnostics):
        # Both prompts and the ending must arrive with the stdin writer open.
        session.expect(INTRO + b'7' + PROMPT)
        session.send(first)
        session.expect(b'Computer takes ' + reply + b'.\n' + left + PROMPT)
        session.send(last)
        session.expect(outcome)
        session.finish()
        assert read_diagnostics(diagnostics) == b''


def line_contract(exe, folder):
    echo = folder / 'echo.brc'
    echo.write_bytes(
        b'module main; import host::console as console; fn i32 main(){'
        b'let i32 prompt=console::write(b"line> ");'
        b'let Result<brownie::bytes::Buffer,u32> line=console::read_line();'
        b'return switch(line){case .ok(text):{console::write(ref text)}'
        b'case .err(code):{if(code==1){console::write(b"EOF")}else{console::write(b"LIMIT")}}};}'
    )
    utf8 = '가🙂'.encode()
    exact = b'a' * (256 - len(utf8)) + utf8
    for data, close, expected in (
        (exact + b'\r\n', False, exact),
        (b'a' * 257 + b'\n', False, b'LIMIT'),
        (b'a' * 255 + b'\r', True, b'a' * 255 + b'\r'),
        (b'\n', False, b''),
        (b'', True, b'EOF'),
    ):
        with start(exe, echo) as (session, diagnostics):
            session.expect(b'line> ')
            if data:
                session.send(data)
            if close:
                session.process.stdin.close()
            session.expect(expected)
            session.finish()
            assert read_diagnostics(diagnostics) == b''

    with start(exe, GAME) as (session, diagnostics):
        session.expect(INTRO + b'7' + PROMPT)
        for invalid in (b'8\n', b'2147483648\n', b'a' * 257 + b'\r\n'):
            session.send(invalid)
            session.expect(b'Choose an available count from 1 to 3.\n7' + PROMPT)
        session.process.stdin.close()
        session.expect(b'\nGoodbye.\n')
        session.finish()
        assert read_diagnostics(diagnostics) == b''


def typed_errors(exe, folder):
    source = folder / 'typed-errors.brc'
    source.write_bytes(
        b'module main; import host::console as console; fn i32 main(){'
        b'let Result<i32,u32> input=console::read_i32();'
        b'let Result<i32,u32> output=console::write(b"\\xff");'
        b'if(output.is_ok){return console::write(b"invalid UTF-8 accepted");}'
        b'return switch(input){case .ok(n):{'
        b'if(n==-2147483648 || n==2147483647){console::write(b"boundary")}else{console::write(b"other")}}'
        b'case .err(code):{if(code==4){console::write(b"invalid integer")}else{console::write(b"other")}}};}'
    )
    for data, expected in ((b'-2147483648\n', b'boundary'), (b'2147483647\n', b'boundary'),
                           (b'2147483648\n', b'invalid integer'), (b'+1\n', b'invalid integer')):
        completed = subprocess.run([exe, 'run', source, '--interactive'], input=data,
                                   capture_output=True, timeout=TIMEOUT)
        assert (completed.returncode, completed.stdout, completed.stderr) == (0, expected, b''), completed


def closed_output(exe, folder):
    source = folder / 'closed-output.brc'
    source.write_bytes(
        b'module main; import host::console as console; fn i32 main(){'
        b'let i32 ready=console::read_i32();'
        b'let Result<i32,u32> output=console::write(b"closed");'
        b'return switch(output){case .err(code):{if(code==3){0}else{console::read_i32()}}'
        b'case .ok(_):{console::read_i32()}};}'
    )
    with subprocess.Popen([exe, 'run', source, '--interactive'], stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, stderr=subprocess.PIPE) as process:
        try:
            process.stdout.close()
            process.stdin.write(b'1\n')
            process.stdin.close()
            status = process.wait(timeout=TIMEOUT)
            assert status == 0 and not process.stderr.read(), status
        finally:
            if process.poll() is None:
                process.kill()
                process.wait(timeout=TIMEOUT)


def cancellation(exe, source):
    with start(exe, source, group=True) as (session, diagnostics):
        session.expect(INTRO + b'7' + PROMPT)
        interrupt = signal.CTRL_BREAK_EVENT if os.name == 'nt' else signal.SIGINT
        session.process.send_signal(interrupt)
        session.finish(5)
        assert b'cancelled' in read_diagnostics(diagnostics)


def explicit_timeout(exe, source):
    with start(exe, source, options=('--timeout-ms', '2000')) as (session, diagnostics):
        session.expect(INTRO + b'7' + PROMPT)
        session.send(b'3')
        session.finish(5)
        assert b'deadline' in read_diagnostics(diagnostics)
    with start(exe, source, options=('--timeout-ms', '4294967295')) as (session, diagnostics):
        session.expect(INTRO + b'7' + PROMPT)
        session.send(b'0\n')
        session.expect(b'\nGoodbye.\n')
        session.finish()
        assert read_diagnostics(diagnostics) == b''


def wait_past_old_deadline(exe):
    wait = 61
    with start(exe, PROJECT, timeout=wait + TIMEOUT) as (session, diagnostics):
        session.expect(INTRO + b'7' + PROMPT)
        session.send(b'3\n')
        session.expect(b'Computer takes 1.\n3' + PROMPT)
        session.send(b'3')
        try:
            unexpected = session.output.get(timeout=wait)
        except Empty:
            assert session.process.poll() is None
        else:
            raise AssertionError(('Output before Enter', unexpected))
        session.send(b'\r\n')
        session.expect(b'You win!\n')
        session.finish()
        assert read_diagnostics(diagnostics) == b''


def preflight(exe, missing):
    for command, options in (
        ('check', ['--interactive']),
        ('run', ['--interactive', '--interactive']),
        ('run', ['--interactive', '--stdin']),
        ('run', ['--interactive', '--input', missing]),
        ('run', ['--interactive', '--fuel', '100']),
        ('run', ['--interactive', '--isolated']),
        ('run', ['--interactive', '--json']),
        ('run', ['--interactive', '--json-v2']),
        ('run', ['--interactive', '--catalog', missing]),
        ('run', ['--interactive', '--policy', missing, '--run', missing]),
        ('run', ['--interactive', '--host-replies', missing]),
        ('run', ['--interactive', '--output', missing]),
        ('run', ['--timeout-ms', '10']),
        ('run', ['--interactive', '--timeout-ms']),
        ('run', ['--interactive', '--timeout-ms', '0']),
        ('run', ['--interactive', '--timeout-ms', '-1']),
        ('run', ['--interactive', '--timeout-ms', '1.5']),
        ('run', ['--interactive', '--timeout-ms', '4294967296']),
        ('run', ['--interactive', '--timeout-ms', '1', '--timeout-ms', '2']),
    ):
        result = subprocess.run([exe, command, missing, *options], stdin=subprocess.DEVNULL,
                                capture_output=True, timeout=TIMEOUT)
        assert result.returncode == 2, (command, options, result)
    result = subprocess.run([exe, 'run', '--project', missing, '--interactive', '--project-16k'],
                            stdin=subprocess.DEVNULL, capture_output=True, timeout=TIMEOUT)
    assert result.returncode == 2, result
    result = subprocess.run([exe, 'run', GAME], input=b'3\n3\n',
                            capture_output=True, timeout=TIMEOUT)
    assert result.returncode != 0 and not result.stdout and b'7 left' not in result.stderr, result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('executable', type=Path)
    parser.add_argument('--cancel-child', action='store_true', help=argparse.SUPPRESS)
    parser.add_argument('--long-wait', action='store_true',
                        help='wait past the former 60-second limit before sending Enter')
    options = parser.parse_args()
    exe = options.executable.resolve(strict=True)
    if options.cancel_child:
        for source in (GAME, PROJECT):
            cancellation(exe, source)
        return

    play(exe, b'3\r\n', b'1', b'3', b'3\n', b'You win!\n')
    play(exe, b'3\r\n', b'1', b'3', b'3\n', b'You win!\n', PROJECT)
    play(exe, b'1\n', b'2', b'4', b'1\n', b'Computer takes 3.\nComputer wins!\n')
    with TemporaryDirectory(prefix='brownie-console-') as temp:
        folder = Path(temp)
        line_contract(exe, folder)
        typed_errors(exe, folder)
        closed_output(exe, folder)
        preflight(exe, folder / 'missing')
    if os.name == 'nt':
        # A private console prevents Ctrl+Break reaching the test runner.
        startup = subprocess.STARTUPINFO()
        startup.dwFlags = subprocess.STARTF_USESHOWWINDOW
        startup.wShowWindow = subprocess.SW_HIDE
        subprocess.run([sys.executable, '-B', __file__, exe, '--cancel-child'], startupinfo=startup,
                       creationflags=subprocess.CREATE_NEW_CONSOLE, check=True, timeout=TIMEOUT + 5)
    else:
        for source in (GAME, PROJECT):
            cancellation(exe, source)
    for source in (GAME, PROJECT):
        explicit_timeout(exe, source)
    print('PASS live prompts, game endings, typed I/O, EOF, closed output, cancellation and explicit timeout')
    if options.long_wait:
        wait_past_old_deadline(exe)
        print('PASS Enter completes a line after 61 seconds of waiting')


if __name__ == '__main__':
    main()
