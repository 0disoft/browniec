"""Verify private resumable body control and exact compiler lowering outcomes."""
import importlib.util
import json
from pathlib import Path
import sys
ROOT = Path(__file__).resolve().parent.parent
sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location('body_source_bottom', ROOT / 'tools/verify-value-bottom.py')
bottom = importlib.util.module_from_spec(spec)
spec.loader.exec_module(bottom)
bottom.DESCRIPTION = __doc__
bottom.WINDOWS_COMPANION = True
bottom.EXTRA_INPUTS = {'tools/verify-body-source-work.py'}
if __name__ == '__main__':
    bottom.runner.MODULES = {'body_source_work': None, 'body_lowering': None}
    groups = sorted(bottom.runner.discover(max_groups=None))
    if '--discover' in sys.argv:
        print(json.dumps(groups, indent=2))
    else:
        for start in range(0, len(groups), 30):
            bottom.MODULES = {}
            for identity in groups[start:start+30]:
                module, name = identity.split('::')[-2:]
                bottom.MODULES.setdefault(module, []).append(name)
            bottom.DIRECTORY = f'build/body-source-work/batch-{start//30+1}'
            bottom.main()
