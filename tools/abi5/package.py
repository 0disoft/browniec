import shutil
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def package(sdk):
    (sdk / "include").mkdir()
    shutil.copy(ROOT / "include/brownie_v5.h", sdk / "include")
    shutil.copy(ROOT / "include/brownie_engine_v1.h", sdk / "include")
    (sdk / "bin").mkdir()
    shutil.copy(ROOT / "tools/abi5/cli.py", sdk / "bin/brownie")
    shutil.copy(ROOT / "tools/abi5/tick_replay.py", sdk / "bin")
    shutil.copy(ROOT / "tools/abi5/tick_suite.py", sdk / "bin")
    shutil.copy(ROOT / "tools/abi5/worker_snapshot.py", sdk / "bin")
    shutil.copytree(ROOT / "examples/v3", sdk / "examples")
    shutil.copy(ROOT / "tests/fixtures/sprite_batch_v2.json", sdk / "examples")
    shutil.copy(ROOT / "tools/web/worker-example.mjs", sdk / "examples")
    for suffix in ("ts", "mts"):
        for module in ("typed-client", "typed-replay"):
            shutil.copy(ROOT / f"tools/web/{module}.d.ts", sdk / f"examples/{module}.d.{suffix}")
    shutil.copytree(ROOT / "schemas/v4", sdk / "schemas/v4")
    shutil.copytree(ROOT / "schemas/v5", sdk / "schemas/v5")
    for name in ("LICENSE", "LICENSE-LLVM-EXCEPTION", "NOTICE", "THIRD_PARTY_NOTICES.md"):
        shutil.copyfile(ROOT / name, sdk / name)
    shutil.copytree(
        ROOT / "bindings/rust-v5",
        sdk / "bindings/rust-v5",
        ignore=shutil.ignore_patterns("target"),
    )
    shutil.copy(ROOT / "tools/abi5/grammar.ebnf", sdk)
    shutil.copy(ROOT / "tools/abi5/benchmark.py", sdk)
    shutil.copytree(ROOT / "tools/abi5/spec", sdk / "spec")
    shutil.copy(sdk / "grammar.ebnf", sdk / "spec")
    shutil.copytree(sdk / "examples", sdk / "spec/examples")
    shutil.copyfile(ROOT / "docs/embedding/abi5.md", sdk / "README.md")
    shutil.copy(ROOT / "tests/embed/abi5.c", sdk)
    shutil.copy(ROOT / "tests/embed/abi5_engine.c", sdk)
    shutil.copy(ROOT / "tests/embed/abi5_bulk.c", sdk)
    shutil.copy(ROOT / "tests/embed/abi5_dispatch.c", sdk)
    shutil.copy(ROOT / "tests/embed/abi5_batch.c", sdk)
    shutil.copy(ROOT / "tests/embed/abi5_composition.c", sdk)
    shutil.copy(ROOT / "tests/embed/abi5_route.c", sdk)
    shutil.copy(ROOT / "tests/embed/abi5_extensions.c", sdk)
    shutil.copy(ROOT / "tests/embed/abi5_proof.c", sdk)
    shutil.copy(ROOT / "tests/embed/abi5_images.c", sdk)
    (sdk / "lib/libbrownie.so").symlink_to("libbrownie.so.5")
