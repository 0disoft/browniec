"""Linux trusted host for the pure scalar ABI 3 development SDK."""
import argparse
import ctypes as c
import hashlib
import json
import os
from pathlib import Path
import re
import stat
import sys

if __package__:
    from . import domains
else:
    import domains

U, H, I = c.c_uint32, c.c_uint64, c.c_int64
P = c.POINTER
F = c.CFUNCTYPE
DIGEST = r'[0-9a-f]{64}'
SOURCE = r'[A-Za-z0-9_-][A-Za-z0-9_.-]{0,235}\.brc'
MAX_FUEL, MAX_MS = 16_000_000, 60_000
MAX_BULK_ROWS = 16384


class Program(c.Structure):
    _fields_ = [('id', H), ('digest', c.c_char * 64)]


class Approval(c.Structure):
    _fields_ = [('digest', c.c_char * 64), ('generation', H), ('fuel', H), ('ms', H)]


class Event(c.Structure):
    _fields_ = [('value', I), ('fuel_used', H), ('offset', H), ('error', U), ('reserved', U)]


class API(c.Structure):
    _fields_ = [('revision', U), ('size', U),
                ('compile', F(U, c.c_char_p, H, U, P(Program), P(Event))),
                ('plan', F(U, H, P(Approval), H, H, P(H))),
                ('context', F(U, P(H))),
                ('eval', F(U, H, H, I, P(Event))),
                ('revoke', F(U, H)), ('release', F(U, H)),
                ('compile_project', F(U, c.c_char_p, H, U, P(Program), P(Event))),
                ('batch', F(U,H,H,P(I),H,P(Event),H)),
                ('begin', F(U,H,H,I)), ('step', F(U,H,U,P(Event))), ('cancel', F(U,H))]


class Cost(c.Structure):
    _fields_ = [('maximum_fuel', H), ('maximum_frames', H), ('status', U), ('reserved', U)]


class API11(c.Structure):
    _fields_ = [('base', API), ('analyze', F(U, H, H, P(Cost))),
                ('route', F(U, H, U, P(H))), ('replace', F(U, H, H, H, U, P(H)))]


def require(condition, message):
    if not condition:
        raise ValueError(message)


def checked(status):
    require(status == 0, f'ABI 3 status {status}')


def unique(items):
    result = dict(items)
    require(len(items) == len(result), 'duplicate JSON field')
    return result


def read(path, maximum=16384, directory=None):
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=directory)
    try:
        with os.fdopen(fd, 'rb', closefd=False) as stream:
            require(stat.S_ISREG(os.fstat(fd).st_mode), 'regular file required')
            data = stream.read(maximum + 1)
            require(0 < len(data) <= maximum, 'file size outside profile')
            return data
    finally:
        os.close(fd)


def parse(data: bytes, *, bulk: bool = False):
    # A deployment can contain a project, its sources array and one member.
    # Bulk accepts only a flat array of integers. Check both quotas before
    # the JSON decoder allocates containers, leaving syntax checks to it.
    depth_limit = 1 if bulk else 4
    depth = separators = 0
    quoted = escaped = False
    for byte in data:
        if quoted:
            if escaped:
                escaped = False
            elif byte == ord('\\'):
                escaped = True
            elif byte == ord('"'):
                quoted = False
        elif byte == ord('"'):
            quoted = True
        elif byte in b'[{':
            depth += 1
            require(depth <= depth_limit, 'JSON depth outside profile')
        elif byte in b']}':
            depth -= 1
            require(depth >= 0, 'invalid JSON nesting')
        elif bulk and byte == ord(','):
            separators += 1
            require(separators < MAX_BULK_ROWS, 'expected 1..16384 rows')
    return json.loads(data.decode('utf-8'), object_pairs_hook=unique)


def fields(obj, *names):
    require(type(obj) is dict and obj.keys() == set(names), f'expected fields {names}')


def string(value, pattern):
    require(type(value) is str and re.fullmatch(pattern, value), 'invalid string field')


def number(value, maximum):
    require(type(value) is int and 1 <= value <= maximum, 'integer outside profile')


def identity(obj):
    return hashlib.sha256(json.dumps(obj, sort_keys=True, separators=(',', ':')).encode()).hexdigest()


def project_data(name, source, bits):
    string(name, '[a-z0-9][a-z0-9-]{0,79}')
    string(source, SOURCE)
    require(type(bits) is int and bits in (32, 64), 'expected i32 or i64')
    return dict(schema='brownie.project/1', name=name, source=source,
                entry='main::evaluate', bits=bits, requires=[])


def project_snapshot(obj, fd):
    fields(obj, 'schema', 'name', 'sources', 'entry', 'bits', 'requires')
    require(obj['schema']=='brownie.project/1' and obj['requires']==[], 'pure project required')
    project_data(obj['name'], 'a.brc', obj['bits'])
    fields(obj['entry'], 'module', 'function')
    rows = obj['sources']
    require(type(rows) is list and 1 <= len(rows) <= 16, 'source count')
    identifier = r'[A-Za-z_][A-Za-z0-9_]*'
    module = identifier + r'(?:::' + identifier + ')*'
    scope, function = obj['entry']['module'], obj['entry']['function']
    string(scope, module)
    string(function, identifier)
    require(len(scope)<=128 and len(function)<=64, 'entry too long')
    data = bytearray([len(scope),len(function)]) + scope.encode() + function.encode()
    seen, paths, total = set(), set(), 0
    for row in rows:
        fields(row, 'module', 'path')
        name, path = row['module'], row['path']
        string(name, module)
        string(path, SOURCE)
        require(len(name)<=128 and name not in seen and path not in paths, 'invalid member')
        seen.add(name)
        paths.add(path)
        source = read(path, 4096, fd)
        total += len(source)
        require(total <= 4096, 'project too large')
        data.append(len(name))
        data.extend(len(source).to_bytes(2, 'little'))
        data.extend(name.encode())
        data.extend(source)
    require(scope in seen, 'missing entry')
    return bytes(data)


def snapshot(path, allow_deployment=False):
    # Pin the containing directory before reading either file. No subpaths.
    fd = os.open(path.parent, os.O_DIRECTORY | os.O_RDONLY | os.O_NOFOLLOW)
    try:
        obj = parse(read(path.name, directory=fd))
        descriptor = None
        if allow_deployment and type(obj) is dict and obj.get('schema') == domains.SCHEMA:
            descriptor = obj
            obj = obj.get('project')
        if type(obj) is dict and 'sources' in obj:
            data = project_snapshot(obj, fd)
        else:
            fields(obj, 'schema', 'name', 'source', 'entry', 'bits', 'requires')
            require(obj == project_data(obj['name'], obj['source'], obj['bits']), 'invalid project')
            data = read(obj['source'], 4096, fd)
        if descriptor is not None:
            require(descriptor == deployment(obj, data), 'deployment snapshot mismatch')
        return obj, data
    finally:
        os.close(fd)


def deployment(project, data):
    source = hashlib.sha256(data).hexdigest()
    domain = domains.prefix('sources' in project, project['bits'])
    digest = hashlib.sha256((domain + source).encode()).hexdigest()
    return dict(schema=domains.SCHEMA, project=project, source_digest=source,
                program_digest=digest, cost_model='brownie.' + domains.FUEL, verifier=domains.VERIFIER)


def authorize(dep, policy, run):
    require(type(policy) is dict, 'expected policy')
    optional = ['require_proof'] if 'require_proof' in policy else []
    fields(policy, 'schema', 'deployment_digest', 'generation', 'limits', 'capabilities', *optional)
    require(type(policy.get('require_proof', False)) is bool, 'invalid proof requirement')
    fields(run, 'schema', 'deployment_digest', 'generation', 'limits')
    require(policy['schema'] == 'brownie.policy/1' and run['schema'] == 'brownie.run/1'
            and policy['capabilities'] == [], 'pure scalar policy required')
    for obj in (policy, run):
        string(obj['deployment_digest'], DIGEST)
        require(obj['deployment_digest'] == identity(dep), 'deployment mismatch')
        number(obj['generation'], 2**64-1)
        fields(obj['limits'], 'fuel', 'deadline_ms')
        number(obj['limits']['fuel'], MAX_FUEL)
        number(obj['limits']['deadline_ms'], MAX_MS)
    require(policy['generation'] == run['generation'], 'stale authorization')
    require(all(run['limits'][k] <= v for k,v in policy['limits'].items()), 'policy exceeded')
    return Approval(dep['program_digest'].encode(), policy['generation'],
                    policy['limits']['fuel'], policy['limits']['deadline_ms'])


def analyze(extension, program, budget):
    number(budget, MAX_FUEL)
    cost = Cost()
    checked(extension.analyze(program.id, budget, c.byref(cost)))
    require(cost.status <= 2, 'unsupported proof status')
    return dict(status=('unknown', 'proven', 'exceeds')[cost.status], budget=budget,
                maximum_fuel=cost.maximum_fuel or None, maximum_frames=cost.maximum_frames or None,
                maximum_host_calls=0)


def difference(old, new):
    keys = ('entry', 'bits', 'source_digest', 'maximum_fuel', 'maximum_frames',
            'maximum_host_calls', 'requires', 'status', 'deployment_digest')
    changes = {k: dict(before=old[k], after=new[k]) for k in keys if old[k] != new[k]}
    before, after = old['maximum_fuel'], new['maximum_fuel']
    return dict(schema='browniec.deployment-diff/1', changes=changes,
                previous=old['deployment_digest'], candidate=new['deployment_digest'],
                budget=new['budget'], candidate_status=new['status'],
                proof_lost=before is not None and after is None,
                cost_increased=None if before is None or after is None else after > before,
                reapproval_required=bool(changes) or new['status'] != 'proven')


class Limits(c.Structure):
    _fields_ = [('total_fuel', H), ('deadline_ms', H), ('workspace_bytes', H),
                ('output_bytes', H), ('workers', U), ('chunk_rows', U),
                ('flags', U), ('reserved', U)]


class Progress(c.Structure):
    _fields_ = [('completed', H), ('fuel_reserved', H), ('fuel_used', H),
                ('workspace_bytes', H), ('workers', U), ('fast', U)]


class API12(c.Structure):
    _fields_ = [('previous', API11),
                ('bulk', F(U, H, H, P(I), H, P(Limits), P(Event), H, P(Progress)))]


def bulk_request(args, bound, strict):
    values = parse(read(args.inputs, 512 * 1024), bulk=True)
    require(type(values) is list and 1 <= len(values) <= MAX_BULK_ROWS, 'expected 1..16384 rows')
    require(all(type(x) is int and -bound <= x < bound for x in values), 'input out of range')
    number(args.total_fuel, 2**64-1)
    number(args.deadline_ms, MAX_MS)
    number(args.workers, 16)
    number(args.chunk_rows, 16384)
    number(args.workspace_bytes, 2**64-1)
    number(args.output_bytes, 2**64-1)
    require(len(values) <= args.output_bytes // c.sizeof(Event), 'bulk output budget exceeded')
    limits = Limits(args.total_fuel, args.deadline_ms, args.workspace_bytes,
                    args.output_bytes, args.workers, args.chunk_rows, int(strict), 0)
    return (I * len(values))(*values), limits


def bulk_result(api, ctx, plan, request, dep, generation):
    inputs, limits = request
    rows = (Event * len(inputs))()
    progress = Progress()
    status = api.bulk(ctx, plan, inputs, len(inputs), c.byref(limits),
                      rows, len(rows), c.byref(progress))
    require(status == 0 or progress.completed > 0, f'ABI 3 status {status}')
    return dict(schema='browniec.bulk-result/1', deployment_digest=identity(dep),
                generation=generation, status=status, requested=len(inputs),
                completed=progress.completed, workers=progress.workers,
                fast=bool(progress.fast), workspace_bytes=progress.workspace_bytes,
                fuel_reserved=progress.fuel_reserved, fuel_used=progress.fuel_used,
                rows=[dict(value=None if e.error else e.value, error=e.error,
                           offset=e.offset if e.error else None, fuel_used=e.fuel_used)
                      for e in rows[:progress.completed]])


def load_api(library):
    lib = c.CDLL(str(library.resolve(strict=True)))
    full = API12()
    extension = full.previous
    api = extension.base
    lib.bc_get_api_v3.argtypes = [U, H, P(API)]
    lib.bc_get_api_v3.restype = U
    checked(lib.bc_get_api_v3(3, c.sizeof(full), c.byref(api)))
    require(api.size == c.sizeof(full) and api.revision == 3, 'table mismatch')
    return lib, full


def invoke(args, path):
    project, data = snapshot(path, args.command in ('analyze', 'diff'))
    dep = deployment(project, data)
    if args.command in ('eval', 'bulk'):
        # The policy comes from the trusted operator, never from the manifest.
        run = parse(read(args.run))
        policy = parse(read(args.policy))
        approval = authorize(dep, policy, run)
        require(identity(parse(read(args.deployment))) == run['deployment_digest'],
                'deployment contents changed')
        bound = 1 << (project['bits'] - 1)
        if args.command == 'bulk':
            request = bulk_request(args, bound, policy.get('require_proof', False))
        else:
            require(-bound <= args.input < bound, 'input out of range')
    lib, full = load_api(args.library)
    extension = full.previous
    api = extension.base
    p, event, plan, ctx = Program(), Event(), H(), H()
    compile_source = api.compile_project if 'sources' in project else api.compile
    status = compile_source(data, len(data), project['bits'], c.byref(p), c.byref(event))
    require(not status, f'compile failed {status}, diagnostic {event.error} at {event.offset}')
    try:
        require(p.digest.decode() == dep['program_digest'], 'compiler identity mismatch')
        if args.command in ('analyze', 'diff'):
            return dict(schema='browniec.cost/1', deployment_digest=identity(dep),
                        entry=project['entry'], bits=project['bits'], requires=project['requires'],
                        source_digest=dep['source_digest'], cost_model=dep['cost_model'],
                        **analyze(extension, p, args.fuel))
        if args.command == 'inspect':
            print('deployment_digest=' + identity(dep), file=sys.stderr)
            return dep
        if policy.get('require_proof'):
            report = analyze(extension, p, run['limits']['fuel'])
            require(report['status'] == 'proven', 'required Fuel proof: ' + report['status'])
        checked(api.plan(p.id, c.byref(approval), run['limits']['fuel'],
                         run['limits']['deadline_ms'], c.byref(plan)))
        checked(api.context(c.byref(ctx)))
        if args.command == 'bulk':
            return bulk_result(full, ctx, plan, request, dep, run['generation'])
        checked(api.eval(ctx, plan, args.input, c.byref(event)))
        return dict(schema='browniec.scalar-result/1', deployment_digest=identity(dep),
                    generation=run['generation'], fuel_used=event.fuel_used,
                    value=None if event.error else event.value, error=event.error,
                    offset=event.offset if event.error else None)
    finally:
        for handle in (ctx.value, plan.value, p.id):
            if handle:
                checked(api.release(handle))


def add_commands(commands, library=None):
    for cmd in ('inspect', 'eval', 'analyze', 'diff', 'bulk'):
        sub = commands.add_parser(cmd)
        sub.add_argument('--library', required=library is None, default=library, type=Path)
        sub.add_argument('project', type=Path)
        if cmd in ('analyze', 'diff'):
            sub.add_argument('--fuel', type=int, default=MAX_FUEL)
        if cmd == 'diff':
            sub.add_argument('candidate', type=Path)
        if cmd in ('eval', 'bulk'):
            for option in ('deployment', 'policy', 'run'):
                sub.add_argument('--' + option, required=True, type=Path)
        if cmd == 'eval':
            sub.add_argument('input', type=int)
        if cmd == 'bulk':
            sub.add_argument('inputs', type=Path, help='JSON array of signed integers')
            sub.add_argument('--total-fuel', type=int, required=True)
            sub.add_argument('--deadline-ms', type=int, required=True)
            sub.add_argument('--workers', type=int, default=1)
            sub.add_argument('--chunk-rows', type=int, default=4096)
            sub.add_argument('--workspace-bytes', type=int, default=64*1024*1024)
            sub.add_argument('--output-bytes', type=int, default=512*1024)


def execute(args):
    result = invoke(args, args.project)
    if args.command == 'diff':
        result = difference(result, invoke(args, args.candidate))
    print(json.dumps(result, indent=2))
    if args.command == 'bulk':
        if result['status']:
            return 4
        return 3 if any(row['error'] for row in result['rows']) else 0
    return 3 if result.get('error') else 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest='command', required=True)
    add_commands(commands)
    args = parser.parse_args()
    try:
        return execute(args)
    except (ValueError, OSError, RecursionError, AttributeError) as exc:
        print(exc, file=sys.stderr)
        return 2


if __name__ == '__main__':
    sys.exit(main())
