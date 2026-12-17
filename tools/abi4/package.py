from pathlib import Path
import shutil

ROOT = Path(__file__).resolve().parents[2]


def package(sdk, version):
    lib = sdk/'lib'
    lib.mkdir()
    (sdk/'libbrownie.so.4').rename(lib/'libbrownie.so.4')
    (lib/'libbrownie.so').symlink_to('libbrownie.so.4')
    (sdk/'libbrownie.so.4').symlink_to('lib/libbrownie.so.4')
    shutil.copyfile(ROOT/'include/brownie_v4.h', sdk/'include/brownie_v4.h')
    shutil.copyfile(ROOT/'LICENSE', sdk/'LICENSE')
    guide = (ROOT/'docs/embedding/abi4.md').read_text()
    (sdk/'README.md').write_text(guide.replace('../../', '').replace(
        '](abi3.md)', '](https://github.com/0disoft/browniec/blob/main/docs/embedding/abi3.md)').replace(
        '](../engineering/', '](https://github.com/0disoft/browniec/blob/main/docs/engineering/'))
    (sdk/'tests/embed').mkdir(parents=True)
    shutil.copyfile(ROOT/'tests/embed/abi4.c', sdk/'tests/embed/abi4.c')
    shutil.copyfile(ROOT/'THIRD_PARTY_NOTICES.md', sdk/'THIRD_PARTY_NOTICES.md')
    shutil.copytree(ROOT/'schemas/v3', sdk/'schemas/v3')
    shutil.copytree(ROOT/'bindings/rust-v4', sdk/'bindings/rust-v4',
                    ignore=shutil.ignore_patterns('target'))
    (sdk/'bin').mkdir()
    shutil.copy(ROOT/'tools/abi4/cli.py', sdk/'bin/browniec-sdk')
    (sdk/'abi3').mkdir()
    (sdk/"abi3/__init__.py").touch()
    for name in ('host', 'domains', 'review'):
        shutil.copy(ROOT/f'tools/abi3/{name}.py', sdk/f'abi3/{name}.py')
    (sdk/'examples').mkdir()
    for name in ('record-checkout.brc', 'record-checkout.json', 'byte-sum.brc', 'byte-sum.json',
                 'checkout-total.brc', 'checkout-total.json', 'checkout-pipeline.json'):
        shutil.copyfile(ROOT/'examples'/name, sdk/'examples'/name)
    for name in ('shipping-fee', 'coupon-checkout', 'packet-ledger'):
        data = (ROOT/f'examples/{name}.brc').read_text()
        (sdk/f'examples/{name}.brc').write_text(data.replace('pub fn i32 main(', 'pub fn i32 evaluate('))
    (lib/'pkgconfig').mkdir()
    (lib/'pkgconfig/brownie4.pc').write_text(
        'prefix=${pcfiledir}/../..\nName: Brownie C\nDescription: Typed rule SDK\n'
        f'Version: {version}\nLibs: -L${{prefix}}/lib -l:libbrownie.so.4\nCflags: -I${{prefix}}/include\n')
