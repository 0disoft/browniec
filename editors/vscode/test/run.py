"""Run the extension inside a local VS Code instance with isolated settings."""

import argparse
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory


EXTENSION = Path(__file__).resolve().parents[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--code', type=Path, required=True, help='Path to the VS Code desktop executable')
    parser.add_argument('--browniec', type=Path, required=True, help='Path to the native Brownie C CLI')
    options = parser.parse_args()
    code = options.code.resolve(strict=True)
    compiler = options.browniec.resolve(strict=True)
    with TemporaryDirectory(prefix='brownie-editor-') as directory:
        root = Path(directory)
        workspace, user, extensions, portable = (root / name for name in ('workspace', 'user', 'extensions', 'portable'))
        for folder in (workspace, user, extensions, portable):
            folder.mkdir()
        receipt = root / 'result.txt'
        launch = [code, '--disable-extensions', '--skip-welcome', '--skip-release-notes',
                  '--disable-workspace-trust', '--disable-gpu', '--user-data-dir', user,
                  '--extensions-dir', extensions, workspace, f'--extensionDevelopmentPath={EXTENSION}',
                  f'--extensionTestsPath={EXTENSION / "test" / "editor.js"}']
        env = os.environ | {'VSCODE_PORTABLE': str(portable), 'BROWNIE_EDITOR_TEST_CLI': str(compiler),
                            'BROWNIE_EDITOR_TEST_RECEIPT': str(receipt)}
        subprocess.run(launch, env=env, check=True, timeout=90)
        print(receipt.read_text(encoding='utf-8').strip())


if __name__ == '__main__':
    main()
