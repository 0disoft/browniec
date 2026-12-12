#!/usr/bin/python3 -I
"""Manage a trusted Brownie C SDK and pure projects on Linux AMD64."""
import argparse
import hashlib
import json
from pathlib import Path
import platform
import sys

SDK = Path(__file__).resolve().parents[1]
sys.dont_write_bytecode = True
sys.path.insert(0, str(SDK))

import host
import migrate

LIBRARY = SDK/'lib/libbrownie.so.3'
TEMPLATES = {'packet': 'packet-evaluate.brc', 'coupon': 'coupon-checkout.brc', 'shipping': 'shipping-fee.brc'}


def doctor():
    receipt = host.parse(host.read(SDK/'receipt.json'))
    host.require(isinstance(receipt, dict) and receipt.get('abiRevision') == 3,
                 'expected ABI 3 SDK receipt')
    host.require(platform.system() == 'Linux' and platform.machine() == 'x86_64'
                 and receipt.get('target') == 'x86_64-linux-gnu', 'expected Linux AMD64')
    for name in ('include/brownie_v3.h', 'lib/pkgconfig/brownie.pc',
                 'lib/cmake/Brownie/BrownieConfig.cmake', 'bindings/rust-v3/Cargo.toml',
                 *(f'schemas/{s}.schema.json' for s in ('project', 'deployment', 'policy', 'run', 'review')),
                 *(f'schemas/v2/{s}.schema.json' for s in ('project', 'deployment', 'policy', 'run')),
                 'examples/abi3-commerce.c',
                 *(f'examples/{s}' for s in TEMPLATES.values())):
        host.require((SDK/name).is_file(), f'missing SDK file: {name}')
    digest = hashlib.sha256(LIBRARY.read_bytes()).hexdigest()
    host.require(digest == receipt.get('librarySha256'), 'library checksum mismatch')
    host.require(LIBRARY.samefile(SDK/'libbrownie.so.3') and LIBRARY.samefile(SDK/'lib/libbrownie.so'),
                 'inconsistent SDK library links')
    lib, table = host.load_api(LIBRARY, adaptive=True)
    return dict(status='ok', version=receipt['version'], abiRevision=table.previous.previous.previous.previous.previous.previous.base.revision,
                library=str(LIBRARY), target=receipt['target'], librarySha256=digest)


def init(template, directory):
    name = TEMPLATES[template]
    source = host.read(SDK/'examples'/name, 4096)
    if template == 'packet':
        project = host.byte_project('packet', name, 261)
        frame = b'FB' + bytes([1, 1, 1, 2, 21, 0])
        packet = frame + bytes([sum(frame) % 251])
        rows = [packet, frame, frame + bytes([packet[-1] ^ 1]), b'']
        samples = [('packet.bin', packet),
                   ('packets.bin', b''.join(len(row).to_bytes(4, 'little') + row for row in rows))]
    else:
        project = host.project_data('scalar', name, 32)
        samples = [('inputs.json', b'[29999, 30000, 33334]\n')]
    directory.mkdir(mode=0o700)
    for filename, data in ((name, source), *samples,
                           ('project.json', (json.dumps(project, indent=2)+'\n').encode())):
        with (directory/filename).open('xb') as stream:
            stream.write(data)
    return dict(project=str(directory/'project.json'), template=template)


def main():
    parser = argparse.ArgumentParser(prog='browniec-sdk', description=__doc__)
    commands = parser.add_subparsers(dest='command', required=True)
    commands.add_parser('doctor', help='verify the installed library, ABI and SDK files')
    new = commands.add_parser('init', help='create an unapproved project in a new directory')
    new.add_argument('template', choices=sorted(TEMPLATES))
    new.add_argument('directory', nargs='?', type=Path)
    convert = commands.add_parser('migrate', help='print a candidate manifest without approvals')
    convert.add_argument('source', type=Path)
    convert.add_argument('--bits', type=int, choices=(32, 64), required=True)
    host.add_commands(commands, LIBRARY)
    args = parser.parse_args()
    try:
        if args.command == 'doctor':
            result = doctor()
        elif args.command == 'init':
            result = init(args.template, args.directory or Path(args.template))
        elif args.command == 'migrate':
            result = migrate.convert(args.source, args.bits)
        else:
            return host.execute(args)
        print(json.dumps(result, indent=2))
        return 0
    except (ValueError, OSError, RecursionError, AttributeError, KeyError) as exc:
        if getattr(args, 'diagnostics', False):
            print(exc, file=sys.stderr)
            return 2
        parser.error(str(exc))


if __name__ == '__main__':
    sys.exit(main())
