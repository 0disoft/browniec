"""Fixed cases and deterministic binary input checks for the order ledger example."""

from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass
import hashlib
import json
import os
from pathlib import Path
import random
import struct
import subprocess
from tempfile import TemporaryDirectory, TemporaryFile
from time import monotonic, sleep


EXAMPLE = 'examples/packet-ledger.brc'
CORPORA = ('fixed', 'quick', 'full')
SEED = 20261205
PER_MUTATION = 128
QUICK_PER_MUTATION = 4
TIMEOUT_SECONDS = 8
MAGIC = b'FB\x01'
RECORD = struct.Struct('<BBH')


@dataclass(frozen=True)
class Case:
    name: str
    data: bytes
    expected: int


def checksum(data):
    return data + bytes((sum(data) % 251,))


def packet(records, *, header=MAGIC, count=None):
    body = b''.join(RECORD.pack(*record) for record in records)
    return checksum(header + bytes((len(records) if count is None else count,)) + body)


def expected_value(data):
    """Decode the wire format with the Python standard library."""
    if len(data) > 261:
        return -2
    if len(data) < 5 or not data.startswith(MAGIC):
        return -1
    records = data[4:-1]
    if data[3] > 64 or len(records) != data[3] * RECORD.size:
        return -2
    if data[-1] != sum(data[:-1]) % 251:
        return -3
    last_id = total = 0
    for item_id, quantity, price in RECORD.iter_unpack(records):
        if item_id <= last_id:
            return -4
        if quantity == 0:
            return -5
        last_id = item_id
        total += quantity * price
    return total


def valid_records(rng, count):
    ids = sorted(rng.sample(range(1, 256), count))
    return [(item_id, rng.randrange(1, 256), rng.randrange(65536)) for item_id in ids]


def fixed_cases():
    single = [(1, 2, 3)]
    good = packet(single)
    full = packet([(item_id, 255, 65535) for item_id in range(1, 65)])
    cases = [
        Case('empty-input', b'', -1),
        Case('empty-ledger', packet([]), 0),
        Case('single-record', good, 6),
        Case('mixed-records', packet([(2, 3, 400), (7, 2, 1000), (255, 3, 258)]), 3974),
        Case('maximum-ledger', full, 1_069_531_200),
        Case('bad-magic', packet(single, header=b'XX\x01'), -1),
        Case('wrong-version', packet(single, header=b'FB\x02'), -1),
        Case('truncated', good[:-2], -2),
        Case('trailing-data', good + b'\x00', -2),
        Case('oversized-count', packet([], count=65), -2),
        Case('bad-checksum', good[:-1] + bytes((good[-1] ^ 1,)), -3),
        Case('duplicate-id', packet([(1, 1, 2), (1, 1, 3)]), -4),
        Case('descending-id', packet([(2, 1, 2), (1, 1, 3)]), -4),
        Case('zero-id', packet([(0, 1, 2)]), -4),
        Case('zero-quantity', packet([(1, 0, 2)]), -5),
        Case('physical-limit-plus-one', full + b'\x00', -2),
    ]
    rng = random.Random(SEED)
    for count in (2, 3, 7, 12, 24, 32, 48, 63):
        records = valid_records(rng, count)
        cases.append(Case(f'valid-{count}-records', packet(records),
                          sum(quantity * price for _, quantity, price in records)))
    for case in cases:
        if expected_value(case.data) != case.expected:
            raise AssertionError(f'Python decoder disagrees with fixture {case.name}')
    return cases


def replace_byte(data, position, value):
    return data[:position] + bytes((value,)) + data[position + 1:]


def truncate(data, rng):
    return data[:rng.randrange(len(data))]


def delete_interior(data, rng):
    start = rng.randrange(1, len(data) - 1)
    size = rng.randint(1, min(16, len(data) - 1 - start))
    return data[:start] + data[start + size:]


def flip_bit(data, rng):
    position = rng.randrange(len(data))
    return replace_byte(data, position, data[position] ^ (1 << rng.randrange(8)))


def corrupt_bytes(data, rng):
    changed = bytearray(data)
    for position in rng.sample(range(len(data)), rng.randint(2, min(12, len(data)))):
        changed[position] ^= rng.randint(1, 255)
    return bytes(changed)


def alter_length(data, rng):
    mode = rng.randrange(3)
    if mode == 0:
        return replace_byte(data, 3, data[3] ^ rng.randint(1, 255))
    addition = rng.randbytes(rng.randint(1, 64))
    position = len(data) if mode == 1 else rng.randrange(4, len(data))
    return data[:position] + addition + data[position:]


def corrupt_checksum(data, rng):
    return replace_byte(data, len(data) - 1, data[-1] ^ rng.randint(1, 255))


def corrupt_and_rechecksum(data, rng):
    mode = rng.randrange(4)
    offset = 4 + RECORD.size * rng.randrange(1, data[3])
    if mode == 0:
        changed = replace_byte(data, offset, 0)
    elif mode == 1:
        changed = replace_byte(data, offset, data[offset - RECORD.size])
    elif mode == 2:
        changed = replace_byte(data, offset + 1, 0)
    else:
        changed = replace_byte(data, offset + 2, data[offset + 2] ^ rng.randint(1, 255))
    return checksum(changed[:-1])


def noise(_data, rng):
    raw = rng.randbytes(rng.randint(0, 384))
    return MAGIC + raw if rng.getrandbits(1) else raw


MUTATIONS = {
    'truncated-prefix': truncate,
    'interior-deletion': delete_interior,
    'single-bit-flip': flip_bit,
    'multi-byte-corruption': corrupt_bytes,
    'wrong-length': alter_length,
    'checksum-corruption': corrupt_checksum,
    'corruption-with-new-checksum': corrupt_and_rechecksum,
    'raw-noise': noise,
}


def randomized_cases(per_mutation):
    rng = random.Random(SEED)
    seen = set()
    cases = []
    for family, mutate in MUTATIONS.items():
        unique = 0
        for _ in range(PER_MUTATION * 10):
            count = rng.choice((2, 3, 8, 15, 16, 32, 63, 64, rng.randint(2, 64)))
            original = packet(valid_records(rng, count))
            data = mutate(original, rng)
            if data == original or data in seen:
                continue
            seen.add(data)
            unique += 1
            if unique <= per_mutation:
                cases.append(Case(f'{family}/{unique}', data, expected_value(data)))
            # Advance through the full family so quick uses the same packets.
            if unique == PER_MUTATION:
                break
        else:
            raise AssertionError(f'Could not generate {PER_MUTATION} unique cases for {family}')
    rng.shuffle(cases)
    return cases


def run_split_stdin(argv, chunks, stdout, stderr, *, cwd=None, env=None):
    deadline = monotonic() + TIMEOUT_SECONDS
    early_close = False
    with subprocess.Popen(argv, stdin=subprocess.PIPE, stdout=stdout, stderr=stderr, cwd=cwd, env=env) as proc:
        try:
            try:
                with proc.stdin as pipe:
                    for index, chunk in enumerate(chunks):
                        if index:
                            sleep(min(0.05, max(0, deadline - monotonic())))
                        if monotonic() >= deadline:
                            raise subprocess.TimeoutExpired(argv, TIMEOUT_SECONDS)
                        # These fixed payloads fit in the pipe while the reader starts.
                        pipe.write(chunk)
                        pipe.flush()
            except BrokenPipeError:
                early_close = True
            return proc.wait(timeout=max(0, deadline - monotonic())), early_close
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()
            raise


def check_result(argv, expected, label, stdin=None, *, chunks=None):
    early_close = False
    with TemporaryFile() as stdout, TemporaryFile() as stderr:
        try:
            if chunks is not None:
                code, early_close = run_split_stdin(argv, chunks, stdout, stderr)
            else:
                code = subprocess.run(
                    argv, input=stdin, stdin=subprocess.DEVNULL if stdin is None else None,
                    stdout=stdout, stderr=stderr, timeout=TIMEOUT_SECONDS,
                ).returncode
        except subprocess.TimeoutExpired as exc:
            raise AssertionError(f'{label} timed out after {TIMEOUT_SECONDS}s') from exc
        except OSError as exc:
            raise AssertionError(f'{label} failed to launch {argv[0]}: {exc}') from exc
        stdout.seek(0)
        stderr.seek(0)
        raw, error = stdout.read(4096), stderr.read(4096)
    validate_result(argv, expected, label, code, raw, error, early_close=early_close)


def validate_result(argv, expected, label, code, raw, error, *, early_close=False):
    if code:
        crash = (code & 0xC0000000) == 0xC0000000 if os.name == 'nt' else code < 0
        failure = 'crash' if crash else 'nonzero exit'
        raise AssertionError(f'{label} {failure} ({code}): stdout={raw!r}, stderr={error!r}')
    if early_close:
        raise AssertionError(f'{label} closed stdin before all chunks were sent')
    if error or not raw.endswith(b'\n') or len(raw.splitlines()) != 1:
        raise AssertionError(f'{label} unexpected output: stdout={raw!r}, stderr={error!r}')
    try:
        report = json.loads(raw)
    except (UnicodeError, ValueError) as exc:
        raise AssertionError(f'{label} invalid JSON result: {raw!r}') from exc
    wanted = {
        'schema': 'browniec.result/v2', 'profile': 'brownie.m2-reference/1',
        'command': argv[1], 'status': 'checked' if expected is None else 'completed',
        'return_i32': expected, 'error': None,
    }
    if report != wanted or type(report['return_i32']) is not type(expected):
        raise AssertionError(f'{label} expected {wanted}, got {report}')


def check_split_stdin(command):
    data = packet([(2, 3, 400), (7, 2, 1000)])
    header, first, second, last = data[:4], data[4:8], data[8:-1], data[-1:]
    cases = (
        ('complete', (header[:2], header[2:], first, second, last), 3200),
        ('short header', (header[:2], header[2:3]), -1),
        ('short record', (header, first, second[:2]), -2),
        ('missing checksum', (header, first, second), -2),
    )
    for name, chunks, expected in cases:
        check_result([*command, '--stdin'], expected, f'split stdin {name}', chunks=chunks)
    print(f'PASS {EXAMPLE}: {len(cases)} split stdin results', flush=True)


def verify(exe, source, corpus):
    started = monotonic()
    fixed = fixed_cases()
    per_mutation = {'fixed': 0, 'quick': QUICK_PER_MUTATION, 'full': PER_MUTATION}[corpus]
    generated = randomized_cases(per_mutation) if per_mutation else []
    cases = [*fixed, *generated]
    check_result([exe, 'check', source, '--entry-input', '--json-v2'], None, 'entry check')
    command = [exe, 'run', source, '--fuel', '16000000', '--json-v2']
    print(f'{EXAMPLE}: {len(fixed)} fixed + {len(generated)} generated (seed {SEED}), '
          f'CLI SHA-256 {hashlib.sha256(exe.read_bytes()).hexdigest()}', flush=True)
    check_split_stdin(command)
    with TemporaryDirectory(prefix='brownie-packet-ledger-') as folder:
        def exercise(index_and_case):
            index, case = index_and_case
            path = Path(folder) / f'{index}.bin'
            path.write_bytes(case.data)
            check_result([*command, '--input', path], case.expected, f'{case.name} file')
            check_result([*command, '--stdin'], case.expected, f'{case.name} stdin', case.data)

        with ThreadPoolExecutor(max_workers=4) as pool:
            try:
                for count, _ in enumerate(pool.map(exercise, enumerate(cases)), 1):
                    if count % 128 == 0:
                        print(f'{count}/{len(cases)} packet cases passed', flush=True)
            except Exception:
                pool.shutdown(cancel_futures=True)
                raise

    outcomes = Counter(case.expected if case.expected < 0 else 'accepted' for case in generated)
    print(f'PASS {EXAMPLE}: {2 * len(cases)} run results (file and stdin) '
          f'in {monotonic() - started:.1f}s')
    if outcomes:
        print(f'Generated outcomes: {dict(outcomes)}')
