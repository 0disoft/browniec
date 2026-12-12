"""Produce a candidate manifest only. Never transfer grants or Fuel values."""
import argparse
import json
from pathlib import Path
import sys

from host import fields, parse, project_data, project_snapshot, read, require
import os


def convert(path, bits):
    if path.suffix == '.brc':
        read(path, 4096)
        return project_data('scalar', path.name, bits)
    fd = os.open(path.parent, os.O_DIRECTORY | os.O_RDONLY | os.O_NOFOLLOW)
    try:
        obj = parse(read(path.name, directory=fd))
        fields(obj, 'schema', 'name', 'entry', 'sources', 'requires')
        require(obj['schema']=='brownie.project/0.3' and obj['requires']==[],
                'expected pure project/0.3, cannot migrate capabilities')
        candidate = dict(obj, schema='brownie.project/1', bits=bits)
        project_snapshot(candidate, fd)
        return candidate
    finally:
        os.close(fd)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source', type=Path)
    parser.add_argument('--bits', type=int, choices=[32,64], required=True)
    args = parser.parse_args()
    try:
        print(json.dumps(convert(args.source, args.bits), indent=2))
        print('Candidate only. Inspect with ABI 3, review Fuel 2 and issue a fresh policy.', file=sys.stderr)
    except (ValueError, OSError, RecursionError) as exc:
        parser.error(str(exc))
