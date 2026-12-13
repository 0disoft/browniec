"""Benchmark the trusted packet fixture on a single Linux CPU with GCC."""
import argparse
import hashlib
import json
import math
import os
from pathlib import Path
from statistics import median
import subprocess
import tempfile

CASES = ('valid', 'truncated', 'checksum', 'fuel', 'empty', 'constant')


def measure(sdk, directory, args, probe):
    exe = directory / ('probe' if probe else 'paired')
    cmd = ['gcc', '-std=c11', '-Wall', '-Wextra', '-Werror', '-O2', '-I', sdk/'include',
           Path(__file__).with_suffix('.c'), '-o', exe]
    if probe:
        cmd += ['-DBENCH_PROBE', '-pthread', *(sdk.parent/f'{name}.o' for name in
                ('transport', 'registry', 'runtime')),
                '-Wl,--gc-sections,--wrap=bc3_eval_bytes,--wrap=bc3_eval_serial,--wrap=malloc,--wrap=calloc,--wrap=free']
    else:
        cmd += ['-L', sdk/'lib', '-lbrownie']
    subprocess.run(cmd, check=True, timeout=60)
    pairs = 2 if probe else args.pairs
    run = subprocess.run([exe, str(args.rows), str(pairs), str(args.chunk_rows),
                          str(CASES.index(args.case))], cwd=sdk, text=True, stdout=subprocess.PIPE,
                         env=dict(os.environ, LD_LIBRARY_PATH=str(sdk/'lib')), check=True,
                         timeout=120*(pairs+1))
    lines = iter(run.stdout.splitlines())
    _, prepare, digest = next(lines).split()
    result = dict(prepare_ns=int(prepare), program_digest=digest)
    if probe:
        _, retained, peak = next(lines).split()
        result.update(retained_bytes=int(retained), prepare_peak_bytes=int(peak))
    # Skip a warm-up pair. Alternate AB / BA and keep the original pair order.
    next(lines)
    next(lines)
    samples = []
    for _ in range(pairs):
        pair = {}
        for _ in range(2):
            mode, elapsed, fuel, *metrics = next(lines).split()
            item = dict(ns=int(elapsed), fuel=int(fuel))
            if probe:
                vm, allocations, scratch = map(int, metrics)
                item.update(vm_ns=vm, allocations=allocations, extra_peak_bytes=scratch)
            pair[mode] = item
        samples.append(pair)
    return result, samples


def summarize(samples, mode, rows):
    elapsed = sorted(pair[mode]['ns'] for pair in samples)
    mid = median(elapsed)
    return dict(median_ns=mid, p95_ns=elapsed[math.ceil(0.95*len(elapsed))-1],
                ns_per_row=mid/rows, rows_per_second=rows*1e9/mid)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('sdk', type=Path)
    parser.add_argument('--rows', type=int, default=10000)
    parser.add_argument('--pairs', type=int, default=6)
    parser.add_argument('--chunk-rows', type=int, default=512)
    parser.add_argument('--case', choices=CASES, default='valid')
    parser.add_argument('--cpu', type=int, default=min(os.sched_getaffinity(0)))
    parser.add_argument('--probe', action='store_true', help='also profile sibling build objects')
    args = parser.parse_args()
    if not (1 <= args.rows <= 10000 and 2 <= args.pairs <= 30 and 1 <= args.chunk_rows <= 16384):
        parser.error('expected 1..10000 rows, 2..30 pairs and 1..16384 rows per chunk')
    if args.cpu not in os.sched_getaffinity(0):
        parser.error('CPU outside current affinity')
    sdk = args.sdk.resolve(strict=True)
    receipt = json.loads((sdk/'receipt.json').read_bytes())
    sha = hashlib.sha256((sdk/'lib/libbrownie.so.3').read_bytes()).hexdigest()
    if sha != receipt['librarySha256']:
        parser.error('SDK checksum mismatch')
    if args.probe and not all((sdk.parent/f'{n}.o').is_file() for n in ('transport','registry','runtime')):
        parser.error('--probe requires the original SDK build directory with sibling objects')
    os.sched_setaffinity(0, {args.cpu})
    with tempfile.TemporaryDirectory() as tmp:
        timing, samples = measure(sdk, Path(tmp), args, False)
        result = dict(timing, samples=samples)
        result.update(schema='browniec.byte-benchmark/1', version=receipt['version'],
                      library_sha256=sha, optimized=receipt['optimized'], cpu=args.cpu,
                      case=args.case, rows=args.rows, chunk_rows=args.chunk_rows,
                      single=summarize(samples,'single',args.rows), bulk=summarize(samples,'bulk',args.rows),
                      median_paired_ratio=median(x['bulk']['ns']/x['single']['ns'] for x in samples))
        if args.probe:
            metrics, measured = measure(sdk, Path(tmp), args, True)
            if metrics['program_digest'] != result['program_digest'] or any(
                    pair['single']['fuel'] != samples[0]['single']['fuel'] for pair in measured):
                parser.error('probe results differ from the shared library')
            result['probe'] = dict(metrics, samples=measured)
        print(json.dumps(result, indent=2))


if __name__ == '__main__':
    main()
