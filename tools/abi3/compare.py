"""Compare ABI 3 against the ABI 2 scalar host's --prepared-vectors output."""
import argparse
import ctypes as c
import hashlib
from pathlib import Path
import re

from host import API, API11, analyze, Program, Approval, H, U, P, I, Event, checked, require


def compare(lib, previous):
    fixture = Path(__file__).resolve().parents[2]/'tests/embed/scalar_entry_host.c'
    code = fixture.read_text().split('static void leaf_vectors(', 1)[1]
    body = code.split('static const char *const rules[] = {', 1)[1].split('\n    };',1)[0]
    rules = [re.sub(r'"\s*"', '', part.strip()[1:-1]).encode() for part in re.split(r',\s*\n',body)]
    inputs = (-(2**31), -7, -1, 0, 1, 5, 9, 2**31-1)
    require(len(rules)==7 and 'INT32_MIN, -7, -1, 0, 1, 5, 9, INT32_MAX' in code, 'fixture changed')
    rows = {}
    for line in previous.read_text().splitlines():
        i,j,f,q,kind,value,trap,used,src,start,end=map(int,line.split())
        require((i,j,f,q) not in rows and kind in (3,4), 'invalid baseline')
        rows[i,j,f,q]=(value,trap,used,start)
    require(len(rows)==1512, 'incomplete baseline')
    extension=API11()
    api=extension.base
    lib.bc_get_api_v3.argtypes=[U,H,P(API)]
    lib.bc_get_api_v3.restype=U
    checked(lib.bc_get_api_v3(3,c.sizeof(extension),c.byref(api)))
    require(api.size==c.sizeof(extension),"ABI 3 cost extension required")
    ctx=H()
    checked(api.context(c.byref(ctx)))
    changed, outcomes = 0,0
    for i,rule in enumerate(rules):
        p,event=Program(),Event()
        checked(api.compile(rule,len(rule),32,c.byref(p),c.byref(event)))
        a=Approval(p.digest,1,256,1000)
        for step in range(9):
            fuel=2**step
            proof=analyze(extension,p,fuel)
            require((proof['status']=='unknown')==(i==5), 'unexpected proof coverage')
            plan=H()
            checked(api.plan(p.id,c.byref(a),fuel,1000,c.byref(plan)))
            values=(I*len(inputs))(*inputs)
            rows_out=(Event*len(inputs))()
            checked(api.batch(ctx,plan,values,len(inputs),rows_out,len(inputs)))
            for j,x in enumerate(inputs):
                checked(api.eval(ctx,plan,x,c.byref(event)))
                now=(event.value,event.error,event.fuel_used,event.offset)
                if proof['status']!='unknown':
                    require(event.fuel_used<=proof['maximum_fuel'],'underestimated Fuel')
                    require(proof['status']!='proven' or event.error!=8,'proof admitted underfunded execution')
                require(bytes(rows_out[j])==bytes(event),'batch mismatch')
                for quantum in (1,8,64):
                    checked(api.begin(ctx,plan,x))
                    terminal=Event()
                    for _ in range(fuel+1):
                        status=api.step(ctx,quantum,c.byref(terminal))
                        if status!=10:
                            checked(status)
                            break
                        require(not any(bytes(terminal)),'published before terminal')
                    else:
                        raise RuntimeError('step bound exceeded')
                    require(bytes(terminal)==bytes(event),'step mismatch')
                old=rows[i,j,fuel,1]
                require(all(rows[i,j,fuel,q]==old for q in (8,64)), 'inconsistent old quantum')
                require(event.fuel_used<=fuel,'overcharge')
                if now[:2]!=old[:2]:
                    require((i,x,fuel,old[1],now[1],now[2]) in
                            {(1,0,2,7,8,0),(2,2**31-1,2,6,8,0)},
                            f'{i}/{x}/{fuel}: {now} vs {old}')
                    print(f"rule {i}, input {x}, Fuel {fuel}: {old} -> {now}")
                    outcomes+=1
                if now!=old:
                    require(now[1] or old[1] or i==6, f'unexpected success difference {now} vs {old}')
                    changed+=1
            checked(api.release(plan))
        checked(api.release(p.id))
    checked(api.release(ctx))
    require(outcomes==2, "expected both Fuel 2 boundary changes")
    print('Baseline SHA-256',hashlib.sha256(previous.read_bytes()).hexdigest())
    print(f'504 distinct inputs and budgets, {changed} different records, {outcomes} different outcomes')


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('library',type=Path)
    parser.add_argument('baseline',type=Path)
    args=parser.parse_args()
    compare(c.CDLL(str(args.library.resolve(strict=True))),args.baseline)
