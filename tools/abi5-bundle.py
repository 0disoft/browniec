"""Stage, verify or explicitly switch a local Brownie SDK bundle."""

import argparse
import json
import subprocess
from pathlib import Path

from abi5 import bundle


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="action", required=True)
    for name in ("build", "verify", "activate", "status", "rollback"):
        command = commands.add_parser(name)
        if name in ("build", "verify", "activate"):
            command.add_argument("candidate", type=Path)
        if name == "build":
            command.add_argument("--fairy-kit", type=Path,
                                 help="build the language 24 bundle with the pinned v4.43 Linux kit")
        if name in ("activate", "rollback", "status"):
            command.add_argument("--root", type=Path, required=True)
        if name in ("activate", "rollback"):
            command.add_argument("--approve", required=True, metavar="MANIFEST_SHA256")
    args = parser.parse_args()
    try:
        if args.action == "build":
            result = bundle.build(args.candidate.resolve(), args.fairy_kit)
        elif args.action == "verify":
            result = bundle.verify(args.candidate.resolve(strict=True))
        elif args.action == "status":
            result = bundle.current(args.root.resolve())
        else:
            candidate = (
                args.candidate.resolve(strict=True)
                if args.action == "activate"
                else None
            )
            result = bundle.switch(args.root.resolve(), args.approve, candidate)
        print(json.dumps(result, indent=2))
    except (
        OSError,
        ValueError,
        KeyError,
        TypeError,
        subprocess.SubprocessError,
    ) as exc:
        parser.error(str(exc))


if __name__ == "__main__":
    main()
