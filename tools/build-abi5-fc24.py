"""Compatibility entry point for the original verification-kit invocation."""

import argparse
from importlib import import_module
from pathlib import Path


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("verification_sdk", type=Path)
    parser.add_argument("new_output", type=Path)
    args = parser.parse_args()
    kit = args.verification_sdk.resolve()
    out = args.new_output.resolve()
    if out.is_relative_to(kit) or out.exists():
        parser.error("Use a new directory outside the verification SDK")
    import_module("build-abi5").build(candidate=out, fairyc24=kit / "bin/fairyc")
    (out / "engine").symlink_to(".build/native/engine", target_is_directory=True)
    (out / "effects.json").symlink_to(".build/native/effects.json")
