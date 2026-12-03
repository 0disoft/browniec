"""Exercise standalone tagged values and legacy routing through a built CLI."""
import argparse
from hashlib import sha256
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--exe', type=Path, required=True)
    parser.add_argument('--receipt', type=Path, help='Write observed checks and guest source hashes as JSON')
    parser.add_argument('--isolated', action='store_true', help='Also run a Windows AppContainer worker')
    args = parser.parse_args()
    exe = args.exe.resolve(strict=True)
    checks = []
    typed = 'brownie.m2-tagged/1'
    version = json.loads(subprocess.check_output([str(exe), '--version', '--json']))
    assert version['standalone_wide_scalar_tags'] is True
    assert version['standalone_nested_scalar_tags'] is True
    assert all(version[key] for key in ['standalone_array_record_tags', 'standalone_owned_buffer', 'standalone_alloc_error'])
    with TemporaryDirectory() as directory:
        source = Path(directory) / 'main.brc'

        def invoke(command, flags, code, profile=None, value=None, error=None, stdin=None):
            args = [str(exe), command, str(source), *flags, '--json']
            result = subprocess.run(args, input=stdin, capture_output=True, timeout=30)
            assert result.returncode == code and not result.stderr, (args, result)
            report = json.loads(result.stdout)
            if profile is not None:
                assert report['profile'] == profile, report
            if value is not None:
                assert report['return_i32'] == value, report
            assert (report['error']['kind'] if report['error'] else None) == error, report
            recorded_flags = list(flags)
            data = stdin
            if '--input' in flags:
                i = flags.index('--input') + 1
                data = Path(flags[i]).read_bytes()
                recorded_flags[i] = 'input.bin'
            row = dict(sourceSha256=sha256(source.read_bytes()).hexdigest(), command=command,
                       flags=recorded_flags, exit=code, profile=report['profile'], value=value, error=error)
            if data is not None:
                row['inputSha256'] = sha256(data).hexdigest()
            checks.append(row)

        def accepted(program, value=42):
            source.write_bytes(('module main;' + program).encode())
            invoke('check', [], 0, typed)
            invoke('run', ['--fuel', '16000000'], 0, typed, value)
            invoke('inspect', ['--limits'], 0, typed)

        accepted('struct P{i32 x;}fn i32 read(ref P p){return p.x;}'
                 'fn i32 main(){let Option<P> o=.some(P{.x=42});switch(o){'
                 'case .some(p):{return read(ref p);}case .none:{return 0;}}}')
        accepted('fn i32 read(ref i32[2] a){return a[1];}'
                 'fn i32 main(){let Option<i32[2]> o=.some([0,42]);switch(o){'
                 'case .some(a):{return read(ref a);}case .none:{return 0;}}}')
        accepted('struct P{i32 x;}fn i32 read(ref P p){return p.x;}'
                 'fn i32 main(){let Option<P> o=.some(P{.x=40});switch(o){'
                 'case .some(p):{var P a=p;let i32 n=read(ref a);a.x=2;return n+a.x;}case .none:{return 0;}}}')
        accepted('fn i32 read(ref i32[2] a,ref i32[2] b){return a[0]+b[1];}'
                 'fn i32 main(){let Option<i32[2]> o=.some([40,2]);switch(o){'
                 'case .some(p):{var i32[2] a=p;return read(ref a,ref a);}case .none:{return 0;}}}')
        accepted('struct P{i32 x;}fn void add(ref mut P p){p.x+=2;}'
                 'fn void forward(ref mut P p){add(ref mut p);}'
                 'fn i32 main(){let Option<P> o=.some(P{.x=40});switch(o){'
                 'case .some(p):{var P a=p;forward(ref mut a);return a.x;}case .none:{return 0;}}}')
        accepted('fn i32 update(ref mut i32[2] a){a=[40,2];return a[0];}'
                 'fn i32 main(){let Option<i32[2]> o=.some([0,0]);switch(o){'
                 'case .some(p):{var i32[2] a=p;let i32 n=update(ref mut a);return n+a[1];}case .none:{return 0;}}}')
        accepted('struct P{i32 x;}struct Pair{P left;P right;}fn void edit(ref mut P p){p.x=42;}'
                 'fn i32 read(ref P p){return p.x;}fn i32 main(){'
                 'var Pair pair=Pair{.left=P{.x=0},.right=P{.x=2}};edit(ref mut (pair.left));'
                 'return read(ref ((pair.left)));}')
        accepted('fn void edit(ref mut i32 v){v=41;}fn i32 main(){var i32[2] a=[0,0];'
                 'var usize n=0;edit(ref mut (a[if(true){n+=1;n}else{0}]));'
                 'return if(n==1){a[1]+1}else{0};}')
        accepted('struct P{i32 x;}struct Pair{P left;P right;}fn i32 main(){'
                 'let Pair pair=Pair{.left=P{.x=42},.right=P{.x=0}};let ref P r=ref pair.left;return r.x;}')
        accepted('struct P{i32 x;}fn i32 main(){let P p=P{.x=42};'
                 'let ref i32 r=ref p.x;return r;}')
        accepted('struct P{i32 x;}struct Pair{P left;P right;}fn void add(ref mut i32 x){x+=1;}'
                 'fn i32 main(){var Pair p=Pair{.left=P{.x=39},.right=P{.x=7}};'
                 'if(true){let ref mut i32 r=ref mut (p.left.x);r+=2;add(ref mut r);}return p.left.x;}')
        accepted('struct P{i32 x;}fn ref i32 field(ref P p){return ref p.x;}'
                 'fn i32 main(){let P p=P{.x=42};let ref i32 r=field(ref p);return r;}')
        accepted('struct P{i32 x;}struct Pair{P left;P right;}'
                 'fn ref mut i32 field(ref mut Pair p){return ref mut p.left.x;}'
                 'fn i32 main(){var Pair p=Pair{.left=P{.x=40},.right=P{.x=7}};'
                 'if(true){let ref mut i32 r=field(ref mut p);r+=2;}return p.left.x;}')
        accepted('fn i32 main(){var i32[2] a=[40,2];'
                 'if(true){let ref mut i32 r=ref mut a[0];r+=2;}return a[0];}')
        accepted('struct P{i32 x;}struct Pair{P left;P right;}fn i32 main(){'
                 'var Pair pair=Pair{.left=P{.x=40},.right=P{.x=2}};'
                 'if(true){let ref mut P r=ref mut pair.left;r.x+=2;}return pair.left.x;}')
        accepted('struct P{i32 x;}struct Pair{P left;P right;}fn ref mut P id(ref mut P p){p.x=40;return ref mut p;}'
                 'fn void add(ref mut P p){p.x+=2;}fn i32 main(){var Pair p=Pair{.left=P{.x=0},.right=P{.x=1}};'
                 'if(true){let ref mut P r=id(ref mut p.left);add(ref mut r);}return p.left.x;}')
        accepted('struct P{i32 x;}struct Pair{P left;P right;}fn ref P left(ref Pair p){return ref p.left;}'
                 'fn i32 main(){let Pair p=Pair{.left=P{.x=42},.right=P{.x=1}};let ref P r=left(ref p);return r.x;}')
        accepted('struct P{i32 x;}struct Pair{P left;P right;}fn ref mut P left(ref mut Pair p){return ref mut p.left;}'
                 'fn i32 main(){var Pair p=Pair{.left=P{.x=40},.right=P{.x=1}};'
                 'if(true){let ref mut P r=left(ref mut p);r.x+=2;}return p.left.x;}')
        accepted('struct P{i32 x;}struct Pair{P left;P right;}'
                 'fn ref P pick(ref Pair p,bool right){if(right){return ref p.right;}return ref p.left;}'
                 'fn i32 main(){let Pair p=Pair{.left=P{.x=42},.right=P{.x=1}};let ref P r=pick(ref p,false);return r.x;}')
        accepted('struct Pair{i32 left;i32 right;}'
                 'fn ref mut i32 pick(ref mut Pair p,bool right){if(right){return ref mut p.right;}return ref mut p.left;}'
                 'fn i32 main(){var Pair p=Pair{.left=7,.right=39};'
                 'if(true){let ref mut i32 r=pick(ref mut p,true);r+=3;}return if(p.left==7){p.right}else{0};}')
        accepted('struct P{i32 x;}struct Pair{P left;P right;}'
                 'fn ref i32 choose(ref Pair p,bool right){if(right){return ref p.right.x;}return ref p.left.x;}'
                 'fn ref i32 forward(ref Pair p){return choose(ref p,true);}'
                 'fn i32 main(){let Pair p=Pair{.left=P{.x=7},.right=P{.x=42}};'
                 'let ref i32 r=forward(ref p);return r;}')
        accepted('struct P{i32 x;}struct Pair{P left;P right;}'
                 'fn ref mut i32 choose(ref mut Pair p,bool left){if(left){return ref mut p.left.x;}return ref mut p.right.x;}'
                 'fn i32 main(){var Pair p=Pair{.left=P{.x=39},.right=P{.x=7}};'
                 'if(true){let ref mut i32 r=choose(ref mut p,true);r+=3;}return p.left.x;}')
        record = 'struct P{i32 x;}struct Pair{P left;P right;}'
        fields = 'Pair{.left=P{.x=7},.right=P{.x=35}}'
        provider = 'fn ref i32 right(ref Pair p){return ref p.right.x;}'
        for left, expected in [('true', 7), ('false', 35)]:
            accepted(record + 'fn ref i32 pick(ref Pair p,bool left){'
                     'if(left){return ref p.left.x;}return right(ref p);}' + provider +
                     'fn i32 main(){let Pair p=' + fields + ';'
                     'return pick(ref p,' + left + ');}', expected)
        accepted(record + 'fn ref mut i32 right(ref mut Pair p){return ref mut p.right.x;}'
                 'fn ref mut i32 pick(ref mut Pair p,bool left){'
                 'if(left){return ref mut p.left.x;}return right(ref mut p);}'
                 'fn i32 main(){var Pair p=' + fields + ';'
                 'if(true){let ref mut i32 r=pick(ref mut p,false);r+=7;}return p.right.x;}')
        for formal, escape in [(',ref Pair q', ''), ('', 'let Pair q=' + fields + ';')]:
            source.write_bytes(('module main;' + record + provider +
                                'fn ref i32 pick(ref Pair p' + formal + ',bool left){'
                                'if(left){return ref p.left.x;}' + escape +
                                'return right(ref q);}fn i32 main(){return 0;}').encode())
            invoke('check', [], 3, error='type')
        accepted('struct Pair{i32 left;i32 right;}fn i32 main(){var Pair p=Pair{.left=39,.right=7};'
                 'if(true){let ref mut i32 r=if(p.right==7){ref mut p.left}else{ref mut p.right};r+=3;}'
                 'return if(p.right==7){p.left}else{0};}')
        accepted('struct P{i32 x;}struct Pair{P left;P right;}fn i32 main(){'
                 'let Pair p=Pair{.left=P{.x=7},.right=P{.x=42}};'
                 'let ref i32 r=if(p.left.x==42){ref p.left.x}else{ref p.right.x};return r;}')
        accepted('struct P{i32 x;}struct Pair{P left;P right;}fn i32 main(){'
                 'var Pair p=Pair{.left=P{.x=7},.right=P{.x=40}};let Option<i32> control=.none;'
                 'if(true){let ref mut i32 r=switch(control){'
                 'case .some(_):{ref mut p.left.x}case .none:{ref mut p.right.x}};r+=2;}'
                 'return if(p.left.x==7){p.right.x}else{0};}')
        accepted('fn i32 main(){var i32[2] a=[7,40];let Option<i32> o=.none;'
                 'if(true){let ref mut i32 r=switch(o){case .some(_):{ref mut a[0]}case .none:{ref mut a[1]}};r+=2;}'
                 'return if(a[0]==7){a[1]}else{0};}')
        accepted('struct P{i32 x;}fn i32 main(){let P p=P{.x=42};let ref P r=if(true){ref p}else{ref p};return r.x;}')
        accepted('struct P{i32 x;}struct Pair{P left;P right;}fn ref P pick(ref Pair p){return last(ref p);}'
                 'fn ref P last(ref Pair p){let ref P alias=ref p.right;return alias;}'
                 'fn i32 main(){let Pair p=Pair{.left=P{.x=1},.right=P{.x=42}};let ref P r=pick(ref p);return r.x;}')
        accepted('fn ref mut i32 pick(ref mut i32[2] a,usize i){return nth(ref mut a,i);}'
                 'fn ref mut i32 nth(ref mut i32[2] a,usize i){let ref mut i32 r=ref mut a[i];return r;}'
                 'fn i32 main(){var i32[2] a=[0,40];var usize i=0;'
                 'if(true){let ref mut i32 r=pick(ref mut a,if(true){i+=1;i}else{0});r+=2;}'
                 'return if(i==1){a[1]}else{0};}')
        source.write_bytes(b'module main;fn ref i32 nth(ref i32[2] a,usize i){return ref a[i];}'
                           b'fn i32 main(){let i32[2] a=[2,42];return nth(ref a,2);}')
        invoke('run', ['--fuel', '16000000'], 5, error='bounds')
        accepted('fn ref i32 nth(ref i32[2] a,usize i){return ref a[i];}'
                 'fn i32 main(){let i32[2] a=[2,42];let ref i32 r=nth(ref a,1);return r;}')
        accepted('fn ref mut i32 nth(ref mut i32[2] a,usize i){return ref mut a[i];}'
                 'fn i32 main(){var i32[2] a=[2,40];if(true){let ref mut i32 r=nth(ref mut a,1);r+=2;}return a[1];}')
        accepted('fn void add(ref mut i32 v){v+=2;}fn void pass(ref mut i32 v){add(ref mut v);}'
                 'fn i32 main(){var i32[2] a=[0,39];var usize n=0;'
                 'pass(ref mut a[if(true){n+=1;n}else{n}]);return if(n==1){a[1]+1}else{0};}')
        source.write_bytes(b'module main;fn i32 read(ref i32 v){return v;}'
                           b'fn i32 main(){let i32[1] a=[42];return read(ref a[1]);}')
        invoke('run', ['--fuel', '16000000'], 5, error='bounds')
        accepted('fn void edit(ref mut i32 v){v=40;}fn i32 read(ref i32 v){return v;}'
                 'fn i32 main(){var i32[2] a=[0,2];edit(ref mut a[0]);return read(ref a[0])+a[1];}')
        accepted('struct P{i32 x;}struct Pair{P left;P right;}fn ref P id(ref P p){return ref p;}'
                 'fn i32 main(){var Pair pair=Pair{.left=P{.x=40},.right=P{.x=0}};'
                 'if(true){let ref P r=id(ref pair.left);}'
                 'pair.right.x=42;return pair.right.x;}')
        accepted('struct P{i32 x;}struct Pair{P left;P right;}fn void edit(ref mut P p){p.x=40;}'
                 'fn i32 main(){var Pair pair=Pair{.left=P{.x=0},.right=P{.x=2}};'
                 'edit(ref mut pair.left);return pair.left.x+pair.right.x;}')
        accepted('struct P{i32 x;}struct Pair{P left;P right;}fn ref P id(ref P p){return ref p;}'
                 'fn i32 main(){var Pair pair=Pair{.left=P{.x=42},.right=P{.x=1}};'
                 'let ref P r=id(ref pair.left);return r.x;}')
        accepted('struct P{i32 x;}struct Pair{P left;P right;}fn i32 read(ref P p){return p.x;}'
                 'fn i32 main(){let Pair pair=Pair{.left=P{.x=42},.right=P{.x=1}};return read(ref pair.left);}')
        accepted('struct P{i32 x;}fn ref P pick(ref P a,ref P b){let Option<i32> o=.none;'
                 'switch(o){case .some(_):{return id(ref b);}case .none:{return id(ref b);}}}'
                 'fn ref P id(ref P p){return ref p;}fn i32 main(){let P a=P{.x=1};'
                 'let P b=P{.x=42};let ref P r=pick(ref a,ref b);return r.x;}')
        accepted('struct P{i32 x;}fn ref P pick(ref P a,ref P b){let ref P alias=id(ref b);'
                 'if(a.x==1){return alias;}return id(ref b);}fn ref P id(ref P p){return ref p;}'
                 'fn i32 main(){let P a=P{.x=1};let P b=P{.x=42};let ref P r=pick(ref a,ref b);return r.x;}')
        accepted('struct P{i32 x;}fn ref P pick(ref P left,ref P right){return id(ref right);}'
                 'fn ref P id(ref P p){return ref p;}fn i32 main(){let P a=P{.x=1};let P b=P{.x=42};'
                 'let ref P r=pick(ref a,ref b);return r.x;}')
        accepted('struct P{i32 x;}fn ref P pick(ref P left,ref P right){return ref right;}'
                 'fn ref P forward(ref P p){return pick(ref p,ref p);}'
                 'fn i32 main(){var P a=P{.x=42};'
                 'let ref P r=forward(ref a);return r.x;}')
        accepted('fn ref mut i32[2] edit(ref mut i32[2] p){return ref mut p;}'
                 'fn i32 main(){let Option<i32[2]> o=.none;var i32[2] a=[0,2];'
                 'if(true){let ref mut i32[2] r=edit(ref mut a);r[0]=40;}return a[0]+a[1];}')
        accepted('struct P{i32 x;}fn ref P id(ref P p){return ref p;}'
                 'fn i32 main(){let Option<P> o=.none;var P p=P{.x=42};'
                 'let ref P r=if(true){id(ref p)}else{id(ref p)};return r.x;}')
        for program, error in [
            ('fn void set(ref mut i32 a,ref i32 b){a=b;}fn i32 main(){'
             'var i32[2] a=[0,42];set(ref mut a[0],ref a[1]);return a[0];}', 'type'),
            ('struct P{i32 x;}fn i32 main(){var P p=P{.x=42};let ref mut i32 r=ref mut p.x;return p.x;}', 'type'),
            ('struct P{i32 x;}fn i32 main(){let P p=P{.x=42};let P q=P{.x=1};'
             'let ref i32 r=if(true){ref p.x}else{ref q.x};return r;}', 'type'),
            ('struct P{i32 x;}fn i32 main(){let P p=P{.x=42};'
             'let ref i32 r=if(true){let P q=P{.x=1};ref q.x}else{ref p.x};return r;}', 'type'),
            ('struct P{i32 x;}struct Pair{P left;P right;}fn ref i32 choose(ref Pair a,ref Pair b,bool right){'
             'if(right){return ref a.right.x;}return ref b.left.x;}fn i32 main(){return 0;}', 'type'),
            ('struct P{i32 x;}struct Pair{P left;P right;}fn ref i32 choose(ref Pair a,bool right){'
             'if(right){return ref a.right.x;}let Pair b=Pair{.left=P{.x=1},.right=P{.x=2}};'
             'return ref b.left.x;}fn i32 main(){return 0;}', 'type'),
            ('struct Pair{P left;P right;}fn ref P left(ref Pair p){if(p.left.x==0){return ref p.left;}'
             'let Pair local=Pair{.left=P{.x=42},.right=P{.x=1}};return ref local.left;}fn i32 main(){return 0;}', 'type'),
            ('struct Pair{P left;P right;}fn ref mut P id(ref mut P p){return ref mut p;}'
             'fn i32 main(){var Pair p=Pair{.left=P{.x=40},.right=P{.x=2}};'
             'let ref mut P r=id(ref mut p.left);return r.x+p.right.x;}', 'type'),
            ('struct Pair{P left;P right;}fn i32 main(){var Pair p=Pair{.left=P{.x=40},.right=P{.x=2}};'
             'let ref P r=ref p.left;p.right.x=0;return r.x;}', 'type'),
            ('fn i32 main(){var i32[2] a=[40,2];let ref mut i32 r=ref mut a[0];return r+a[1];}', 'type'),
            ('struct Pair{P left;P right;}fn void edit(ref mut P p,i32 n){p.x=n;}fn i32 main(){'
             'var Pair pair=Pair{.left=P{.x=1},.right=P{.x=2}};edit(ref mut pair.left,pair.right.x);return 0;}', 'type'),
            ('struct Pair{P left;P right;}fn ref P id(ref P p){return ref p;}fn i32 main(){'
             'var Pair pair=Pair{.left=P{.x=1},.right=P{.x=2}};let ref P r=id(ref pair.left);'
             'pair.right.x=3;return r.x;}', 'type'),
            ('struct Pair{P left;P right;}fn i32 read(ref P p,i32 n){return p.x+n;}'
             'fn i32 main(){var Pair pair=Pair{.left=P{.x=1},.right=P{.x=2}};'
             'return read(ref pair.left,if(true){pair.right.x=42;0}else{0});}', 'type'),
            ('fn ref P id(ref P p){return ref p;}fn i32 main(){let Option<P> o=.none;var P p=P{.x=42};'
             'let r=if(true){let P local=P{.x=0};id(ref local)}else{id(ref p)};return r.x;}', 'type'),
            ('fn ref P leak(ref P p){let P local=P{.x=0};return ref local;}fn i32 main(){let Option<P> o=.none;return 0;}', 'type'),
            ('fn ref P pick(ref P a,ref P b){if(a.x==0){return ref a;}return ref b;}fn i32 main(){let Option<P> o=.none;return 0;}', 'type'),
            ('fn ref P id(ref P p){return ref p;}fn i32 main(){let Option<P> o=.none;var P p=P{.x=0};let ref P r=id(ref p);p.x=42;return r.x;}', 'type'),
            ('fn ref mut P id(ref mut P p){return ref mut p;}fn i32 main(){let Option<P> o=.none;var P p=P{.x=0};let ref mut P r=id(ref mut p);return p.x;}', 'type'),
            ('fn void edit(ref mut P p){p.x=1;}fn i32 main(){let Option<P> o=.none;let P p=P{.x=0};edit(ref mut p);return 0;}', 'type'),
            ('fn void edit(ref mut P p,ref P q){p.x=q.x;}fn i32 main(){let Option<P> o=.none;var P p=P{.x=0};edit(ref mut p,ref p);return 0;}', 'type'),
            ('fn void edit(ref P p,ref mut P q){q.x=p.x;}fn i32 main(){let Option<P> o=.none;var P p=P{.x=0};edit(ref p,ref mut p);return 0;}', 'type'),
            ('fn i32 read(ref P a,i32 b){return a.x+b;}fn i32 main(){let Option<P> o=.none;'
             'var P a=P{.x=1};return read(ref a,if(true){a.x=42;0}else{0});}', 'type'),
            ('fn i32 read(ref P p){p.x=0;return p.x;}fn i32 main(){let Option<P> o=.none;return 0;}', 'type'),
            ('fn ref P leak(){let Option<P> o=.some(P{.x=1});switch(o){case .some(p):{return ref p;}case .none:{return ref P{.x=0};}}}fn i32 main(){return 0;}', 'type'),
            ('fn i32 read(ref P p){return p.x;}fn i32 main(){let Option<P> o=.some(P{.x=1});switch(o){case .some(p):{return read(p);}case .none:{return 0;}}}', 'syntax'),
        ]:
            source.write_bytes(('module main;struct P{i32 x;}' + program).encode())
            invoke('check', [], 3, error=error)
        source.write_bytes(b'module main;fn Result<i32[1],bool> choose(ref u8[] p){'
                           b'if(p.len==0){return .err(true);}return .ok([p[0] as i32]);}'
                           b'fn i32 main(ref u8[] p){switch(choose(ref p)){case .ok(a):{return a[0];}case .err(_):{return 77;}}}')
        invoke('check', ['--entry-input'], 0, typed)
        payload = Path(directory) / 'input.bin'
        for data, expected in [(b'', 77), (b'*', 42)]:
            payload.write_bytes(data)
            invoke('run', ['--input', str(payload), '--fuel', '16000000'], 0, typed, expected)
        invoke('run', ['--stdin', '--fuel', '16000000'], 0, typed, 255, stdin=b'\xff')
        invoke('run', ['--input', str(payload), '--fuel', '1'], 5, typed, error='fuel')
        if args.isolated:
            source.write_bytes(b'module main;struct P{i32 x;}fn i32 main(){let Option<P> o=.some(P{.x=42});'
                               b'switch(o){case .some(p):{return p.x;}case .none:{return 0;}}}')
            invoke('check', ['--isolated'], 0, typed)
            invoke('run', ['--isolated', '--fuel', '16000000'], 0, typed, 42)
            invoke('run', ['--isolated', '--fuel', '1'], 5, typed, error='fuel')
            source.write_bytes(b'module main;fn i32 main(){let Result<i64,bool> r=.err(true);return 0;}')
            invoke('check', ['--isolated'], 3, error='must_use_result')
        for scalar, literal in [('i64', '-9223372036854775808'), ('i64', '9223372036854775807'),
                                ('usize', '18446744073709551615'), ('u32', '4294967295'), ('u8', '255')]:
            accepted(f'fn Option<{scalar}> wrap({scalar} n){{return .some(n);}}'
                     f'fn i32 main(){{let o=wrap({literal});switch(o){{case .some(n):{{'
                     f'if(n=={literal}){{return 42;}}return 0;}}case .none:{{return 1;}}}}}}')
        accepted('fn Result<i64,bool> pass(Result<i64,bool> r){return r;}'
                 'fn i32 main(){let Result<i64,bool> r=.ok(9000000000);switch(pass(r)){'
                 'case .ok(n):{if(n==9000000000){return 42;}return 1;}case .err(_):{return 0;}}}')
        accepted('fn i32 main(){let Result<bool,u32> r=.err(4294967295);switch(r){'
                 'case .err(n):{if(n==4294967295){return 42;}return 1;}case .ok(_):{return 0;}}}')
        accepted('fn i32 unwrap(Option<i64> o){switch(o){case .none:{return 42;}case .some(_):{return 0;}}}'
                 'fn i32 main(){return unwrap(.none);}')
        accepted('fn Option<Result<i32,bool>> make(){return .some(.ok(42));}'
                 'fn i32 main(){let v=make();switch(v){case .some(r):{switch(r){'
                 'case .ok(n):{return n;}case .err(_):{return 1;}}}case .none:{return 2;}}}')
        accepted('fn i32 main(){let Result<bool,Option<i64>> v=.err(.some(9000000000));'
                 'switch(v){case .ok(_):{return 0;}case .err(o):{switch(o){case .none:{return 1;}'
                 'case .some(n):{if(n==9000000000){return 42;}return 2;}}}}}')
        accepted('fn i32 main(){let Option<Option<Option<Option<i32>>>> v=.none;'
                 'switch(v){case .none:{return 42;}case .some(_):{return 1;}}}')
        accepted('fn Option<i32[2]> make(){return .some([10,20]);}'
                 'fn i32 main(){switch(make()){case .none:{return 0;}case .some(a):{return a[1];}}}', 20)
        accepted('fn Option<bool[3]> make(){return .some([true;3]);}'
                 'fn i32 main(){switch(make()){case .none:{return 0;}case .some(a):{if(a[2]){return 42;}return 0;}}}')
        accepted('fn i32 main(){let Option<i32[2]> a=.none;switch(a){case .some(_):{return 1;}case .none:{return 42;}}}')
        invoke('run', ['--fuel', '1'], 5, typed, error='fuel')
        source.write_bytes(b'module main;fn i32 main(){let Option<i32[1]> v=.some([9]);'
                           b'switch(v){case .some(a):{return a[1];}case .none:{return 0;}}}')
        invoke('run', ['--fuel', '16000000'], 5, typed, error='bounds')

        accepted('fn Result<i32[2],bool> pass(Result<i32[2],bool> r){return r;}'
                 'fn i32 main(){let Result<i32[2],bool> r=.ok([10,20]);switch(pass(r)){'
                 'case .ok(a):{var b=a;b[0]+=12;return b[0]+a[1];}case .err(_):{return 0;}}}')
        accepted('fn Result<bool,i32[2]> make(){return .err([21;2]);}'
                 'fn i32 main(){switch(make()){case .ok(_):{return 0;}case .err(a):{'
                 'var b=a;b[0]=0;return a[0]+a[1];}}}')
        accepted('struct P{i32 x;i32 y;}fn Option<P> make(){return .some(P{.y=2,.x=40});}'
                 'fn i32 main(){switch(make()){case .none:{return 0;}case .some(a):{return a.x+a.y;}}}')
        accepted('struct Inner{i32 x;}struct Outer{Inner inner;bool flag;}'
                 'fn Result<bool,Outer> make(Outer p){return .err(p);}'
                 'fn i32 main(){let Outer o=Outer{.flag=true,.inner=Inner{.x=42}};'
                 'switch(make(o)){case .err(value):{return value.inner.x;}case .ok(_):{return 1;}}}')
        accepted('struct P{i32 x;}fn i32 main(){let Option<P> o=.some(P{.x=10});'
                 'switch(o){case .some(p):{var q=p;q.x=20;q.x+=12;return p.x+q.x;}case .none:{return 0;}}}')
        accepted('struct I{i32 x;}struct O{I i;}fn Result<O,bool> make(){return .ok(O{.i=I{.x=20}});}'
                 'fn i32 main(){switch(make()){case .ok(p):{var q=p;q.i.x+=22;return q.i.x;}case .err(_):{return 0;}}}')
        source.write_bytes(b'module main;struct P{i32 x;}fn i32 main(){let Option<P> o=.some(P{.x=1});'
                           b'switch(o){case .some(p):{p.x=3;return p.x;}case .none:{return 0;}}}')
        invoke('check', [], 3, error='type')
        source.write_bytes(b'module main;struct P{i32 x;}struct Q{i32 x;}fn Option<P> make(){return .some(Q{.x=42});}fn i32 main(){return 42;}')
        invoke('check', [], 3, error='type')
        for program, error in [
            ('let Option<i64> o=.some(true);', 'type'),
            ('let Option<i32[2]> o=.some([1]);', 'type'),
            ('let Option<i32[2]> o=.some([1,2,3]);', 'type'),
            ('let Option<i32[2]> o=.some([1,true]);', 'type'),
            ('let Result<i64,bool> r=.ok(12);', 'must_use_result'),
            ('let Result<Buffer,AllocError> r=.err(1);_ = r;', 'type'),
            ('let Option<Option<Option<Option<Option<i32>>>>> o=.none;', 'compile_limit'),
        ]:
            source.write_bytes(('module main;fn i32 main(){' + program + 'return 42;}').encode())
            invoke('check', [], 3, error=error)
            invoke('run', ['--fuel', '16000000'], 3, error=error)

        for declarations, body in [
            ('', 'let Result<i32[2],bool> r=.ok([1,2]);return 42;'),
            ('', 'var Result<i32[2],bool> r=.ok([1,2]);r=.err(true);_ = r;return 42;'),
            ('struct P{i32 x;}', 'let Result<bool,P> r=.err(P{.x=42});if(true){return 1;}_ = r;return 42;'),
            ('struct P{i32 x;}fn void unused(Result<P,bool> r){}', 'return 42;'),
        ]:
            source.write_bytes(('module main;' + declarations + 'fn i32 main(){' + body + '}').encode())
            invoke('check', [], 3, error='must_use_result')
            invoke('run', ['--fuel', '16000000'], 3, error='must_use_result')
        accepted('struct P{i32 x;}fn i32 main(){var Result<P,bool> r=.ok(P{.x=42});'
                 '_ = r;r=.err(false);if(r.is_ok){return 0;}return 42;}')

        accepted('fn Result<Buffer,AllocError> duplicate(Buffer src){return bytes::copy(ref src);}'
                 'fn i32 main(){var Buffer b=bytes::empty();_ = bytes::push(ref mut b,42);'
                 'switch(duplicate(b)){case .ok(c):{return bytes::read(ref c,0) as i32;}case .err(_):{return 0;}}}')
        accepted('fn Result<Buffer,AllocError> pass(Buffer b){return .ok(b);}'
                 'fn i32 main(){var Buffer b=bytes::empty();_ = b.push(42);'
                 'switch(pass(b)){case .ok(c):{return c.read(0) as i32;}case .err(_):{return 0;}}}')
        length = 'fn usize size(ref Buffer b){return bytes::len(ref b);}'
        read = ('fn i32 selected(ref Buffer b){var usize index=0;let u8 ch='
                'brownie::bytes::read(ref b,if(true){index+=1;index}else{index});'
                'return if(index==1){ch as i32}else{0};}')
        values = ('fn i32 main(){var Buffer b=bytes::empty();_ = bytes::push(ref mut b,0);'
                  '_ = bytes::push(ref mut b,42);')
        accepted(length + values + 'let ref u8[] shared=bytes::view(ref b);'
                 'let usize n=size(ref b);return if(n==2){shared[1] as i32}else{0};}')
        accepted(read + values + 'return selected(ref b);}')
        source.write_bytes(('module main;fn u8 last(ref Buffer b){return bytes::read(ref b,2);}' +
                            values + 'return last(ref b) as i32;}').encode())
        invoke('run', ['--fuel', '16000000'], 5, typed, error='bounds')
        for formal, builtin in [
            ('ref u8[] b', 'bytes::len(ref b)'),
            ('ref u8[] b', 'bytes::read(ref b,0)'),
            ('ref Buffer b', 'bytes::read(ref b,true)'),
            ('ref Buffer b', 'bytes::push(ref mut b,42)'),
        ]:
            source.write_bytes(('module main;fn i32 wrong(' + formal + '){'
                                '_ = ' + builtin + ';return 0;}fn i32 main(){return 0;}').encode())
            invoke('check', [], 3, error='type')
        accepted('fn ref u8[] view(ref Buffer b){return brownie::bytes::view(ref b);}'
                 'fn ref u8[] forward(ref Buffer b){return view(ref b);}'
                 'fn i32 main(){var Buffer b=bytes::empty();_ = bytes::push(ref mut b,42);'
                 'let ref u8[] v=forward(ref b);return v[0] as i32;}')
        accepted('fn ref u8[] view(ref Buffer b){return bytes::view(ref b);}'
                 'fn i32 main(){var Buffer b=bytes::empty();_ = bytes::push(ref mut b,42);'
                 'let ref u8[] v=view(ref b);let u8 saved=v[0];'
                 '_ = bytes::push(ref mut b,1);return if(bytes::len(ref b)==2){saved as i32}else{0};}')
        nested_buffer = 'fn i32 main(){var Buffer b=bytes::empty();_ = bytes::push(ref mut b,42);'
        accepted(nested_buffer +
                 'if(true){let ref u8[] v=bytes::view(ref b);let u8 n=v[0];'
                 '_ = bytes::push(ref mut b,n);}'
                 'return bytes::read(ref b,1) as i32;}')
        accepted(nested_buffer +
                 'if(false){let ref u8[] v=bytes::view(ref b);let u8 n=v[0];'
                 '_ = bytes::push(ref mut b,n);}else{let ref u8[] v=bytes::view(ref b);'
                 'let u8 n=v[0];_ = bytes::push(ref mut b,n);}return bytes::read(ref b,1) as i32;}')
        for after in ['let u8 n=v[0];', 'let u8 n=alias[0];']:
            alias = 'let ref u8[] alias=v;' if 'alias' in after else ''
            source.write_bytes(('module main;' + nested_buffer +
                                'if(true){let ref u8[] v=bytes::view(ref b);' + alias +
                                '_ = bytes::push(ref mut b,1);' + after + '}return 42;}').encode())
            invoke('check', [], 3, error='type')
        inherited = nested_buffer + 'let ref u8[] v=bytes::view(ref b);'
        accepted(inherited +
                 'if(true){let u8 n=v[0];_ = bytes::push(ref mut b,n);}'
                 'else{let u8 n=v[0];_ = bytes::push(ref mut b,n);}'
                 'return bytes::read(ref b,1) as i32;}')
        accepted(inherited +
                 'if(false){let u8 n=v[0];_ = bytes::push(ref mut b,n);}'
                 '_ = bytes::push(ref mut b,0);return bytes::read(ref b,0) as i32;}')
        accepted(inherited +
                 'if(v.len==1){_ = bytes::push(ref mut b,42);}'
                 'return bytes::read(ref b,1) as i32;}')
        accepted(inherited +
                 'let Option<bool> which=.some(true);switch(which){'
                 'case .some(_):{let u8 n=v[0];_ = bytes::push(ref mut b,n);}'
                 'case .none:{_ = bytes::push(ref mut b,0);}}'
                 'return bytes::read(ref b,1) as i32;}')
        accepted(inherited +
                 'if(true){let u8 n=v[0];_ = bytes::push(ref mut b,n);return n as i32;}'
                 'return v[0] as i32;}')
        accepted(inherited +
                 'let u8 n=v[0];if(true){_ = bytes::push(ref mut b,n);return n as i32;}'
                 'return v[0] as i32;}')
        accepted(inherited +
                 'while(v.len==1){if(true){let u8 n=v[0];_ = bytes::push(ref mut b,n);return n as i32;}}'
                 'return v[0] as i32;}')
        accepted(nested_buffer +
                 'var i32 i=0;while(i<2){let ref u8[] v=bytes::view(ref b);'
                 'if(i==0){let u8 n=v[0];_ = bytes::push(ref mut b,n);}'
                 'else{let u8 n=v[0];_ = bytes::push(ref mut b,n);}i+=1;}'
                 'return bytes::read(ref b,2) as i32;}')
        for remaining in [
            'if(true){let u8 n=v[0];_ = bytes::push(ref mut b,n);}return v[0] as i32;}',
            'while(v.len==1){let u8 n=v[0];_ = bytes::push(ref mut b,n);continue;}return 42;}',
            'var i32 i=0;while(i<2){if(i==0){let u8 n=v[0];_ = bytes::push(ref mut b,n);}i+=1;}return 42;}',
            'if(true){_ = v;_ = bytes::push(ref mut b,1);return 42;}return v[0] as i32;}',
        ]:
            source.write_bytes(('module main;' + inherited + remaining).encode())
            invoke('check', [], 3, error='type')
        accepted('fn i32 main(){var Buffer b=bytes::empty();_ = bytes::push(ref mut b,42);'
                 'let ref u8[] v=bytes::view(ref b);let i32 saved=if(true){v[0] as i32}else{0};'
                 'bytes::write(ref mut b,0,9);return if(bytes::read(ref b,0)==9){saved}else{0};}')
        for invalid in (
            'fn i32 main(){var Buffer b=bytes::empty();let ref u8[] v=bytes::view(ref b);'
            'var i32 i=0;while(i<2){i+=v.len as i32;_ = bytes::push(ref mut b,42);}return 42;}',
            'fn i32 main(){var Buffer b=bytes::empty();let ref u8[] v=bytes::view(ref b);'
            '_ = bytes::push(ref mut b,42);return if(true){v[0] as i32}else{0};}',
            'fn i32 main(){var Buffer b=bytes::empty();let ref u8[] v=bytes::view(ref b);'
            'let ref u8[] other=v;let usize saved=v.len;'
            '_ = bytes::push(ref mut b,42);return other.len as i32;}',
            'fn ref u8[] view(ref mut Buffer b){return bytes::view(ref b);}fn i32 main(){return 0;}',
            'fn ref u8[] view(ref Buffer b){return bytes::view(ref b);}'
            'fn i32 main(){var Buffer b=bytes::empty();let ref u8[] v=view(ref b);'
            '_ = bytes::push(ref mut b,42);return v[0] as i32;}',
            'fn ref u8[] view(ref Buffer b){return bytes::view(ref b);}'
            'fn i32 main(){let Buffer b=bytes::empty();let ref u8[] v=bytes::view(ref b);'
            'let ref u8[] w=view(ref v);return w[0] as i32;}',
        ):
            source.write_bytes(('module main;' + invalid).encode())
            invoke('check', [], 3, error='type')
        source.write_bytes(b'module main;fn i32 main(){var Buffer b=bytes::empty();'
                           b'let Result<usize,u8> r=bytes::reserve(ref mut b,64);_ = r;return 42;}')
        invoke('check', [], 3, error='type')
        source.write_bytes(b'module main;fn i32 main(){var Buffer b=bytes::empty();'
                           b'let Result<usize,AllocError> r=bytes::reserve(ref mut b,65537);_ = r;return 42;}')
        invoke('run', ['--fuel', '16000000'], 5, typed, error='array_limit')
        source.write_bytes(b'module main;fn void take(Buffer b){}fn i32 main(){let Buffer b=bytes::empty();take(b);take(b);return 42;}')
        invoke('check', [], 3, error='type')
        source.write_bytes(b'module main;/* fn Option<i64> f */fn i32 main(){'
                           b'let Result<i32,i32> unused=.err(0);return 42;}')
        invoke('run', [], 0, 'brownie.m1-scalar/1', 42)
    if args.receipt:
        args.receipt.parent.mkdir(parents=True, exist_ok=True)
        args.receipt.write_text(json.dumps(dict(exeSha256=sha256(exe.read_bytes()).hexdigest(),
                                                checks=checks), indent=2) + '\n', encoding='utf-8')
    distinct = len({row['sourceSha256'] for row in checks})
    print(f'PASS: {len(checks)} standalone tagged CLI checks on {distinct} sources')


if __name__ == '__main__':
    if not __debug__:
        raise SystemExit('Run without -O so contract assertions are checked.')
    main()
