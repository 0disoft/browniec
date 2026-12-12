"""Compare optimized scalar SDKs and Lua 5.4 with the same coupon driver."""
import argparse
from hashlib import sha256
import json
import os
from pathlib import Path
from statistics import median
import subprocess
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]


def digest(path):
    return sha256(path.read_bytes()).hexdigest()


def measure(args, work):
    cpus = list(map(int, args.cpus.split(',')))
    if len(set(cpus)) != 4 or not set(cpus).issubset(os.sched_getaffinity(0)):
        raise ValueError('select four available CPUs, preferably different physical cores')
    source = ROOT/'tools/bench-rule-host.c'
    current = args.sdk.resolve(strict=True)
    previous = args.previous.resolve(strict=True)
    hosts = {}
    for name, flags in [('single', []), ('batch64', ['-DBC_BATCH=64']),
                        ('bulk1', ['-DBC_BATCH=100000', '-DBC_TRACE_CALLS=100000', '-DBC_LANES=1']),
                        ('bulk4', ['-DBC_BATCH=100000', '-DBC_TRACE_CALLS=100000', '-DBC_LANES=4']),
                        ('lua', [])]:
        exe = work/name
        cmd = ['gcc', '-std=c11', '-O2', '-Wall', '-Wextra', '-Werror', source, '-o', exe]
        if name == 'lua':
            cmd.extend(['-DLUA', '-I'+str(args.lua_include.resolve()), '-I'+str(args.lua_include.resolve().parent/'x86_64-linux-gnu'), '-l:liblua5.4.so.0'])
        else:
            cmd.extend(['-DBC_ABI3', '-I'+str(current/'include'), *flags,
                        '-L'+str(current), '-l:libbrownie.so.3'])
        subprocess.run(cmd, check=True)
        if name in ('single','batch64'):
            hosts['before_'+name] = (exe,previous)
        hosts[name] = (exe,current)
    if args.helper:
        # Run the same cases through a real call so the full VM is exercised.
        helper = work/'helper.brc'
        coupon = (ROOT/'examples/coupon-checkout.brc').read_text()
        helper.write_text(coupon.replace('fn i32 evaluate(', 'fn i32 checkout(')
                          + '\nfn i32 evaluate(i32 x){return checkout(x);}\n')
        hosts['before_helper'] = hosts['before_batch64']
        hosts['helper'] = hosts['batch64']
    samples = {k: [] for k in hosts}
    for i in range(args.samples):
        names = list(hosts)
        if i%2:
            names.reverse()
        for name in names:
            exe, sdk = hosts[name]
            affinity = args.cpus if name=='bulk4' else str(cpus[0])
            rule = 'examples/comparison/coupon-checkout.lua' if name=='lua' else 'examples/coupon-checkout.brc'
            if name.endswith('helper'):
                rule = str(work/'helper.brc')
            output = subprocess.check_output(['taskset','-c',affinity,exe,'examples/coupon-checkout.csv',
                                              rule,'-','-'],cwd=ROOT,timeout=30,
                                             env={**os.environ,'LD_LIBRARY_PATH':str(sdk)})
            sample = json.loads(output)
            samples[name].append(sample['totalNs'])
    return dict(cpus=cpus, samples=args.samples, driver_sha256=digest(source),
                current_sha256=digest(current/'libbrownie.so.3'),
                previous_sha256=digest(previous/'libbrownie.so.3'),
                clock='CLOCK_MONOTONIC', compiler=subprocess.check_output(
                    ['gcc','--version'],text=True).splitlines()[0],
                measurements={name:dict(inputs=100000 if name.startswith('bulk') else 10000,
                                        median_ns=median(ns),samples_ns=ns)
                              for name,ns in samples.items()})


if __name__ == '__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--sdk',type=Path,required=True)
    parser.add_argument('--previous',type=Path,required=True)
    parser.add_argument('--lua-include',type=Path,required=True)
    parser.add_argument('--cpus',required=True)
    parser.add_argument('--helper', action='store_true', help='also benchmark a coupon helper call in groups of 64')
    parser.add_argument('--samples',type=int,default=7,choices=range(1,32))
    with TemporaryDirectory() as tmp:
        print(json.dumps(measure(parser.parse_args(),Path(tmp)),indent=2))
