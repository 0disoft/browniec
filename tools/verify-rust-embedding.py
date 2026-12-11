"""Check ABI 2, catalog and measured project sessions from Rust."""

import argparse
import os
from pathlib import Path
import subprocess


ROOT = Path(__file__).resolve().parent.parent
CRATE = ROOT / 'bindings/rust/Cargo.toml'
BASE = 'PASS revision 2: 77, output 4100, cancellation'
CATALOG = 'PASS catalog project: 77, reply correlation, explicit and drop cancellation, diagnostic'
ABSENT = 'PASS catalog project: extension absent'


def verify(cargo, target, paths, fixtures, without_project=None):
    settings = ['--manifest-path', CRATE, '--target-dir', target, '--locked', '--offline']
    subprocess.run([cargo, 'test', *settings], cwd=ROOT, check=True, timeout=240)
    subprocess.run([cargo, 'build', *settings, '--release', '--examples'],
                   cwd=ROOT, check=True, timeout=240)
    host = target / 'release/examples' / ('host.exe' if os.name == 'nt' else 'host')
    for mode, library, expected in paths:
        # Every launch loads only the SDK specified by its full path.
        run = subprocess.run([host, library, fixtures], cwd=target, capture_output=True,
                             encoding='utf-8', timeout=30)
        if run.returncode or run.stderr or run.stdout.splitlines() != [BASE, expected]:
            raise RuntimeError(f'{mode} Rust embedding failed ({library}): {run}')
        for result in run.stdout.splitlines():
            print(f'{mode}: {result}', flush=True)


    project = target / 'release/examples' / ('project.exe' if os.name == 'nt' else 'project')
    checks = [(paths[-1][1], 'PASS project v3: 77 during compile, 88 after publish, cancellation, diagnostic')]
    if without_project is not None:
        checks.append((without_project, 'PASS project v3: extension absent, original 77'))
    for library, expected in checks:
        run = subprocess.run([project, library, fixtures], cwd=target, capture_output=True,
                             encoding='utf-8', timeout=30)
        if run.returncode or run.stderr or run.stdout.splitlines() != [expected]:
            raise RuntimeError(f'Rust project session failed ({library}): {run}')
        print(expected, flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--previous', type=Path, required=True, help='ABI 2 SDK without staged catalog compilation')
    parser.add_argument('--candidate', type=Path, required=True, help='ABI 2 SDK with staged catalog and project v3 compilation')
    parser.add_argument('--without-project', type=Path, help='optional ABI 2 SDK missing the project v3 export')
    parser.add_argument('--fixtures', type=Path, required=True, help='SDK examples directory used for both launches')
    parser.add_argument('--target-dir', type=Path, default=ROOT / 'build/rust-embedding')
    parser.add_argument('--cargo', default='cargo')
    args = parser.parse_args()
    paths = [('previous', args.previous.resolve(strict=True), ABSENT),
             ('candidate', args.candidate.resolve(strict=True), CATALOG)]
    baseline = args.without_project.resolve(strict=True) if args.without_project else None
    verify(args.cargo, args.target_dir.resolve(), paths, args.fixtures.resolve(strict=True), baseline)


if __name__ == '__main__':
    main()
