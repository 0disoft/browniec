"""Compare prepared, single-worker byte batches from two trusted Linux SDKs."""
import argparse
from contextlib import ExitStack
import ctypes as c
from hashlib import sha256
import json
import os
from pathlib import Path
from statistics import median
from time import perf_counter_ns

from host import (API, API119, Approval, Event, F, H, Limits, P, Program, Progress, U,
                  checked, load_api, require)


class PolicyAPI(c.Structure):
    _fields_ = [('previous', API119),
                ('bulk_bytes_policy', F(U, H, H, c.c_char_p, H, P(U), H, P(Limits),
                                        U, P(Event), H, P(Progress)))]


FUEL = 2_000_000
PACKET_SHA = '339639e014f0d890fd1a0ebf2e6ee5744ef532690265660521717fcf19c4a271'
PREFIX = b'module main;pub fn i32 evaluate(ref u8[] x){'
ORDERED = (PREFIX + b'var usize pos=0;var u8 prev=0;var i32 s=0;let usize n=x.len;'
           b'while(pos<n){let u8 k=x[pos];if(k<=prev){return -1;}prev=k;'
           b's=s+(x[pos+1] as i32);pos=pos+2;}return s;}')
WEIGHTED = (PREFIX + b'var usize pos=0;var u8 prev=0;var i32 s=0;let i32 factor=-7;'
            b'for(var usize i=0;i<128;i=i+1){let u8 k=x[pos];if(k<prev){return -1;}'
            b'let i32 q=x[pos+1] as i32;s=s+q*factor;prev=k;pos=pos+2;}return s;}')
COUNTED = (b'module main;fn i32 accumulate(ref u8[] x,usize n){'
           b'var usize pos=1;var u8 prev=0;var i32 s=7;'
           b'for(var usize i=0;i<n;i=i+1){let u8 k=x[pos];if(k<=prev){return -4;}'
           b'let i32 q=x[pos+1] as i32;if(q==0){return -5;}'
           b'let i32 w=(x[pos+2] as i32)+256*(x[pos+3] as i32);'
           b's=s+q*w;prev=k;pos=pos+4;}return s;}'
           b'pub fn i32 evaluate(ref u8[] x){return accumulate(ref x,x[0] as usize)+3;}')
ARITH = (PREFIX + b'var i32 v=x[0] as i32;for(var i32 i=0;i<32;i=i+1){'
         b'v=(v*3+i)%251;}return v;}')


def packet(i, count):
    body = b'FB' + bytes([1, count]) + b''.join(
        bytes([j+1, 2, i % 80+1, 0]) for j in range(count))
    return body + bytes([sum(body) % 251])


def fixtures(source):
    yield 'short', 'empty', source, [b''] * 2048
    yield 'short', 'truncated', source, [packet(i, 1)[:-1] for i in range(2048)]
    for index, name in enumerate(('magic-0', 'magic-1', 'version', 'count')):
        invalid = []
        for i in range(2048):
            body = bytearray(packet(i, 1)[:-1])
            body[index] = 65 if index == 3 else 0
            invalid.append(bytes(body) + bytes([sum(body) % 251]))
        yield 'short', name, source, invalid
    for count in (0, 1, 2):
        yield 'small', f'{5+4*count}B', source, [packet(i, count) for i in range(2048)]
    # A failed checksum skips the record helper. Keep its short-call
    # overhead visible separately from the 261-byte scan.
    short = [packet(i, 1) for i in range(2048)]
    yield 'small', 'checksum-error-9B', source, [r[:-1] + bytes([r[-1] ^ 1]) for r in short]
    yield 'small', 'fixed-9B', source, [packet(0, 1)] * 2048
    yield 'small', 'mixed', source, [packet(i, i % 3) for i in range(2048)]
    yield 'small', 'zero-call', COUNTED, [bytes(1)] * 2048
    yield 'small', 'mixed-call', COUNTED, [bytes(1), bytes([1, 1, 3, 2, 1])] * 1024
    yield 'small', 'one-pair', ORDERED, [bytes([1, i % 256]) for i in range(2048)]
    rows = [packet(i, 64) for i in range(512)]
    yield 'large', '261B', source, rows
    yield 'large', 'checksum-error', source, [r[:-1] + bytes([r[-1] ^ 1]) for r in rows]
    for name, bound in [('length', b'x.len'), ('register', b'end')]:
        init = b'let usize end=x.len;' if name == 'register' else b''
        rule = (PREFIX + init + b'var i32 s=0;for(var usize i=0;i<' + bound +
                b';i=i+1){s=s+(x[i] as i32);}return s;}')
        yield 'large', 'sum-' + name, rule, rows
        if name == 'register':
            for length in range(3, 17):
                yield 'small', f'sum-{length}B', rule, [bytes(range(length))] * 2048
    pairs = [bytes([1, *range(1, 256)])] * 512
    yield 'records', 'ordered', ORDERED, pairs
    yield 'records', 'weighted', WEIGHTED, pairs
    for index in (0, 31, 63):
        invalid = []
        for row in rows:
            body = bytearray(row[:-1])
            body[4+4*index] = 0
            invalid.append(bytes(body) + bytes([sum(body) % 251]))
        yield 'records', f'bad-id-{index}', source, invalid
    yield 'controls', 'arithmetic', ARITH, [bytes([i % 256]) for i in range(2048)]
    yield 'controls', 'constant', PREFIX + b'return 42;}', [b''] * 2048
    yield 'controls', 'length-leaf', PREFIX + b'if(x.len<2){return -27;}return 19;}', [b'a', b'ab'] * 1024
    yield 'controls', 'byte-leaf', PREFIX + b'if(x[1]==42){return -27;}return 19;}', [b'a*', b'ab'] * 1024


def prepare(stack, table, source):
    api = table.previous.previous.previous.previous.base
    program, ctx, plan = Program(), H(), H()
    checked(table.previous.compile_bytes(source, len(source), 261, c.byref(program), c.byref(Event())))
    stack.callback(lambda: checked(api.release(program.id)))
    checked(api.context(c.byref(ctx)))
    stack.callback(lambda: checked(api.release(ctx)))
    approval = Approval(program.digest, 1, FUEL, 2000)
    checked(api.plan(program.id, c.byref(approval), FUEL, 2000, c.byref(plan)))
    stack.callback(lambda: checked(api.release(plan)))
    return table.bulk_bytes, ctx, plan, program.digest


def compare(tables, source, rows, cycles, chunk, policies, name):
    count = len(rows)
    data = b''.join(rows)
    offsets = (U * (count+1))()
    for i, row in enumerate(rows):
        offsets[i+1] = offsets[i] + len(row)
    limits = Limits(count*FUEL, 60000, 64 << 20, count*c.sizeof(Event), 1, chunk, 0, 0)
    results = {}
    ns_per_row = {}
    expected = None
    with ExitStack() as stack:
        runs = [prepare(stack, table, source) for table in tables]
        require(runs[0][3] == runs[1][3], 'different program digests')
        for order in ('ABBA', 'BAAB'):
            ratios = []
            samples = {side: [] for side in ('A', 'B')}
            for cycle in range(cycles+2):
                times = {'A': 0, 'B': 0}
                for side in order:
                    bulk, ctx, plan, _ = runs[0 if side == 'A' else 1]
                    out, progress = (Event * count)(), Progress()
                    params = (ctx, plan, data, len(data), offsets, count, c.byref(limits))
                    policy_api, interval = policies[side]
                    if policy_api is not None:
                        bulk = policy_api.bulk_bytes_policy
                        params = (*params, interval)
                    start = perf_counter_ns()
                    status = bulk(*params, out, count, c.byref(progress))
                    times[side] += perf_counter_ns()-start
                    checked(status)
                    require(progress.completed == count and progress.workers == 1 and progress.fast,
                            'incomplete or noncompact batch')
                    actual = bytes(out), progress.fuel_used
                    if expected is None:
                        require(all(not event.error for event in out), 'unexpected VM error')
                        if name in ('empty', 'magic-0', 'magic-1', 'version', 'truncated', 'count'):
                            code = -2 if name in ('truncated', 'count') else -1
                            require(all(event.value == code for event in out), 'incorrect header rejection')
                        if name in ('length-leaf', 'byte-leaf'):
                            require(all(event.value == (19 if i % 2 else -27) for i, event in enumerate(out)),
                                    'incorrect guarded return')
                        if name == 'constant':
                            require(all(event.value == 42 for event in out), 'incorrect constant return')
                        if name == 'fixed-9B':
                            require(all(event.value == 2 for event in out), 'incorrect fixed packet total')
                        if name in ('5B', '9B', '13B', '261B', 'mixed'):
                            require(all(event.value == row[3]*2*(i % 80+1) for i, (event, row)
                                        in enumerate(zip(out, rows, strict=True))), 'incorrect packet total')
                        if name in ('zero-call', 'mixed-call'):
                            require(all(event.value == (784 if row[0] else 10)
                                        for event, row in zip(out, rows, strict=True)),
                                    'incorrect result after record call')
                        if name == 'one-pair':
                            require(all(event.value == i % 256 for i, event in enumerate(out)),
                                    'incorrect single pair')
                        if name.startswith('bad-id-'):
                            require(all(event.value == -4 for event in out), 'expected key rejection')
                        if name in ('ordered', 'weighted'):
                            factor = -7 if name == 'weighted' else 1
                            require(all(event.value == 128*128*factor for event in out), 'incorrect record sum')
                        if name in ('checksum-error', 'checksum-error-9B'):
                            require(all(event.value == -3 for event in out), 'expected checksum rejection')
                        if name.startswith('sum-'):
                            require(all(event.value == sum(row) for event, row in zip(out, rows, strict=True)),
                                    'incorrect byte sum')
                        expected = actual
                    require(actual == expected, 'event or Fuel mismatch')
                if cycle >= 2:
                    ratios.append(times['A']/times['B'])
                    for side in samples:
                        samples[side].append(times[side]/(2*count))
            results[order] = median(ratios)
            ns_per_row[order] = {side: median(values) for side, values in samples.items()}
    return results, ns_per_row


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('baseline', type=Path)
    parser.add_argument('candidate', type=Path)
    parser.add_argument('--cycles', type=int, default=20)
    parser.add_argument('--cpu', type=int, default=min(os.sched_getaffinity(0)))
    parser.add_argument('--chunk-rows', type=int, default=2048)
    parser.add_argument('--row-limit', type=int, help='limit each fixture to its first N rows')
    parser.add_argument('--baseline-policy', type=int, choices=(16, 64, 256),
                        help='use the optional 1.44 deadline policy on A')
    parser.add_argument('--candidate-policy', type=int, choices=(16, 64, 256),
                        help='use the optional 1.44 deadline policy on B only')
    parser.add_argument('--reverse-load', action='store_true',
                        help='load B before A without changing timing order or ratio direction')
    args = parser.parse_args()
    if not (5 <= args.cycles <= 100 and 1 <= args.chunk_rows <= 16384):
        parser.error('expected 5..100 cycles and 1..16384 rows per window')
    if args.row_limit is not None and args.row_limit < 1:
        parser.error('expected a positive row limit')
    os.sched_setaffinity(0, {args.cpu})
    source = (args.baseline/'examples/packet-evaluate.brc').read_bytes()
    require(sha256(source).hexdigest() == PACKET_SHA, 'unexpected packet fixture')
    builds, apis, cases = [], [], []
    sdks = [args.baseline, args.candidate]
    for sdk in reversed(sdks) if args.reverse_load else sdks:
        lib = sdk/'lib/libbrownie.so.3'
        receipt = json.loads((sdk/'receipt.json').read_bytes())
        digest = sha256(lib.read_bytes()).hexdigest()
        require(receipt['optimized'] and receipt['librarySha256'] == digest, 'invalid optimized SDK')
        builds.append(dict(version=receipt['version'], sha256=digest))
        apis.append(load_api(lib, records=True))
    if args.reverse_load:
        builds.reverse()
        apis.reverse()
    policies = {}
    for side, (lib, _), mode in zip('AB', apis, (args.baseline_policy, args.candidate_policy), strict=True):
        table = None
        if mode is not None:
            table = PolicyAPI()
            base = c.cast(c.byref(table), P(API))
            checked(lib.bc_get_api_v3(3, c.sizeof(table), base))
            require(base.contents.size == c.sizeof(table), f'{side} lacks the 1.44 table')
        policies[side] = table, mode
    for group, name, rule, rows in fixtures(source):
        if args.row_limit is not None:
            rows = rows[:args.row_limit]
        ratios, ns_per_row = compare([api for _, api in apis], rule, rows, args.cycles,
                                     args.chunk_rows, policies, name)
        cases.append(dict(group=group, name=name, ratios=ratios, ns_per_row=ns_per_row,
                          warning=max(ratios.values()) < 0.99, regression=max(ratios.values()) < 0.98))
    print(json.dumps(dict(builds=builds, cpu=args.cpu, cycles=args.cycles,
                          baseline_policy=args.baseline_policy, candidate_policy=args.candidate_policy,
                          reverse_load=args.reverse_load, row_limit=args.row_limit,
                          chunk_rows=args.chunk_rows, cases=cases), indent=2))
    if any(case['regression'] for case in cases):
        raise SystemExit(1)


if __name__ == '__main__':
    main()
