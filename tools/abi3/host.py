"""Linux trusted host for the pure ABI 3 development SDK."""
import argparse
import ctypes as c
import hashlib
import json
import os
from pathlib import Path
import re
import stat
import sys
import time
from statistics import median

if __package__:
    from . import domains, review
else:
    import domains, review

U, H, I = c.c_uint32, c.c_uint64, c.c_int64
P = c.POINTER
F = c.CFUNCTYPE
DIGEST = r'[0-9a-f]{64}'
SOURCE = r'[A-Za-z0-9_-][A-Za-z0-9_.-]{0,235}\.brc'
MAX_FUEL, MAX_MS = 16_000_000, 60_000
MAX_BULK_ROWS = 16384
MAX_PAYLOAD = 64 * 1024 * 1024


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


def read(path, maximum=16384, directory=None, *, allow_empty=False):
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=directory)
    try:
        with os.fdopen(fd, 'rb', closefd=False) as stream:
            require(stat.S_ISREG(os.fstat(fd).st_mode), 'regular file required')
            data = stream.read(maximum + 1)
            require((allow_empty or data) and len(data) <= maximum, 'file size outside profile')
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


def byte_project(name, source, limit):
    project_data(name, source, 32)
    number(limit, 1048576)
    return dict(schema='brownie.project/2', name=name, source=source, entry='main::evaluate',
                input=dict(type='bytes', max_length=limit), output=dict(type='i32'), requires=[])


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
        if allow_deployment and type(obj) is dict and obj.get('schema') in (domains.SCHEMA, domains.BYTE_SCHEMA):
            descriptor = obj
            obj = obj.get('project')
        if type(obj) is dict and obj.get('schema') == 'brownie.project/2':
            fields(obj, 'schema', 'name', 'source', 'entry', 'input', 'output', 'requires')
            fields(obj['input'], 'type', 'max_length')
            require(obj == byte_project(obj['name'], obj['source'], obj['input']['max_length']),
                    'invalid byte project')
            data = read(obj['source'], 4096, fd)
        elif type(obj) is dict and 'sources' in obj:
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
    if project.get('schema') == 'brownie.project/2':
        frame = project['input']['max_length'].to_bytes(4, 'little')
        digest = hashlib.sha256(domains.BYTE_PREFIX.encode() + frame + source.encode()).hexdigest()
        return dict(schema=domains.BYTE_SCHEMA, project=project, source_digest=source,
                    program_digest=digest, cost_model='brownie.' + domains.BYTE_FUEL,
                    verifier=domains.BYTE_VERIFIER)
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
    binary = dep['schema'] == domains.BYTE_SCHEMA
    version = 2 if binary else 1
    require(policy['schema'] == f'brownie.policy/{version}' and run['schema'] == f'brownie.run/{version}'
            and policy['capabilities'] == [], 'matching pure policy required')
    for obj in (policy, run):
        string(obj['deployment_digest'], DIGEST)
        require(obj['deployment_digest'] == identity(dep), 'deployment mismatch')
        number(obj['generation'], 2**64-1)
        if binary:
            fields(obj['limits'], 'fuel', 'deadline_ms', 'input_bytes')
            number(obj['limits']['input_bytes'], dep['project']['input']['max_length'])
        else:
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


def input_rows(path, bound):
    values = parse(read(path, 512 * 1024), bulk=True)
    require(type(values) is list and 1 <= len(values) <= MAX_BULK_ROWS, 'expected 1..16384 rows')
    require(all(type(x) is int and -bound <= x < bound for x in values), 'input out of range')
    return values


def bulk_request(args, bound, strict):
    values = input_rows(args.inputs, bound)
    return (I * len(values))(*values), bulk_limits(args, len(values), strict)


def byte_inputs(args, limit):
    number(args.total_input_bytes, MAX_PAYLOAD)
    data = memoryview(read(args.inputs, args.total_input_bytes + 4 * MAX_BULK_ROWS))
    offsets = [0]
    payload = bytearray()
    pos = 0
    while pos < len(data):
        require(len(offsets) <= MAX_BULK_ROWS, 'too many records')
        require(pos + 4 <= len(data), 'truncated record length')
        size = int.from_bytes(data[pos:pos+4], 'little')
        pos += 4
        require(size <= limit and size <= len(data)-pos, 'invalid record length')
        require(len(payload) + size <= args.total_input_bytes, 'input budget exceeded')
        payload.extend(data[pos:pos+size])
        pos += size
        offsets.append(len(payload))
    return offsets, bytes(payload)


def byte_request(args, limit):
    if args.workers is None:
        args.workers = 16 if args.auto else 1
    offsets, payload = byte_inputs(args, limit)
    limits = bulk_limits(args, len(offsets)-1, False)
    if args.reference:
        limits.flags |= 2
    return (U * len(offsets))(*offsets), limits, bytes(payload)


def bulk_limits(args, count, strict):
    number(args.total_fuel, 2**64-1)
    number(args.deadline_ms, MAX_MS)
    number(args.workers, 16)
    number(args.chunk_rows, 16384)
    number(args.workspace_bytes, 2**64-1)
    number(args.output_bytes, 2**64-1)
    require(count <= args.output_bytes // c.sizeof(Event), 'bulk output budget exceeded')
    return Limits(args.total_fuel, args.deadline_ms, args.workspace_bytes,
                    args.output_bytes, args.workers, args.chunk_rows, int(strict), 0)


def bulk_result(api, ctx, plan, request, dep, generation, automatic=False):
    binary = dep['schema'] == domains.BYTE_SCHEMA
    inputs, limits = request[:2]
    count = len(inputs)-1 if binary else len(inputs)
    rows = (Event * count)()
    progress = Progress()
    if automatic:
        auto = AutoProgress()
        payload = request[2]
        status = api.bulk_bytes_auto(ctx, plan, payload, len(payload), inputs, count, c.byref(limits),
                                     rows, count, c.byref(auto))
        progress = auto.progress
    elif binary:
        payload = request[2]
        status = api.bulk_bytes(ctx, plan, payload, len(payload), inputs, count, c.byref(limits),
                                rows, count, c.byref(progress))
    else:
        status = api.bulk(ctx, plan, inputs, count, c.byref(limits), rows, count, c.byref(progress))
    require(status == 0 or progress.completed > 0, f'ABI 3 status {status}')
    result = dict(schema='browniec.byte-bulk-result/1' if binary else 'browniec.bulk-result/1',
                deployment_digest=identity(dep),
                generation=generation, status=status, requested=count,
                completed=progress.completed, workers=progress.workers,
                fast=bool(progress.fast), workspace_bytes=progress.workspace_bytes,
                fuel_reserved=progress.fuel_reserved, fuel_used=progress.fuel_used,
                rows=[dict(value=None if e.error else e.value, error=e.error,
                           offset=e.offset if e.error else None, fuel_used=e.fuel_used)
                      for e in rows[:progress.completed]])
    if automatic:
        result.update(automatic=True, chunk_rows=auto.chunk_rows)
    return result


def tune(api, ctx, plan, args, dep, report, strict, run):
    """Time complete native bulk calls only. Never publish a setting or partial result."""
    binary = args.command == 'tune-bytes'
    if binary:
        ends, seed_bytes = byte_inputs(args, run['limits']['input_bytes'])
        input_count = len(ends)-1
    else:
        bound = 1 << (dep['project']['bits']-1)
        seed = input_rows(args.inputs, bound)
        input_count = len(seed)
    n = input_count if args.rows is None else args.rows
    number(n, 1 << 20)
    number(args.max_workers, 16)
    number(args.workspace_bytes, 2**64-1)
    number(args.output_bytes, 2**64-1)
    number(args.total_fuel, 2**64-1)
    number(args.deadline_ms, MAX_MS)
    require(n*c.sizeof(Event) <= args.output_bytes, 'tune output budget exceeded')
    per_row = report['maximum_fuel'] if report['status'] == 'proven' else report['budget']
    require(n*per_row <= args.total_fuel, 'tune Fuel budget exceeded')
    flags = int(strict)
    if binary:
        cycles, tail = divmod(n, input_count)
        length = cycles*len(seed_bytes) + ends[tail]
        require(length <= args.total_input_bytes, 'expanded input budget exceeded')
        payload = seed_bytes*cycles + seed_bytes[:ends[tail]]
        offsets = (U*(n+1))()
        for i in range(1, n+1):
            q, r = divmod(i, input_count)
            offsets[i] = q*len(seed_bytes) + ends[r]
        if args.reference:
            flags |= 2
        invoke_bulk = api.previous.previous.bulk_bytes
        params = (ctx, plan, payload, length, offsets, n)
    else:
        values = (I*n)(*(seed[i % input_count] for i in range(n)))
        invoke_bulk = api.bulk
        params = (ctx, plan, values, n)
    output = (Event*n)()
    available = len(os.sched_getaffinity(0))
    cap = min(args.max_workers, available, n)
    baseline = None
    if binary:
        # The one-shot native choice is also a candidate. It can discover a
        # usable publication window smaller than every fixed trial width.
        auto = AutoProgress()
        caps = Limits(args.total_fuel, args.deadline_ms, args.workspace_bytes,
                      args.output_bytes, cap, 16384, flags, 0)
        checked(api.bulk_bytes_auto(*params, c.byref(caps), output, n, c.byref(auto)))
        require(auto.progress.completed == n, 'incomplete auto sample')
        require(not any(row.error == 30 for row in output), 'tuning row deadline reached')
        baseline = hashlib.sha256(output).digest()
        widths = sorted({min(n, width) for width in (64, 512, 4096, 16384, auto.chunk_rows)})
    else:
        widths = sorted({min(n, width) for width in (1024, 4096, 16384)})
    candidates = [(workers, width) for width in widths
                  for workers in sorted({1, 2, 4, 8, cap}) if workers <= min(cap, width)]
    if binary:
        choice = auto.progress.workers, auto.chunk_rows
        if choice not in candidates:
            candidates.append(choice)
    timings = {}
    # Warm up each candidate and discover native workspace/affinity reductions.
    # Only retry an effective configuration as such, never time a duplicate.
    for sample in range(args.samples+1):
        for workers, width in candidates[::(-1 if sample % 2 else 1)]:
            limits = Limits(args.total_fuel, args.deadline_ms, args.workspace_bytes,
                            args.output_bytes, workers, width, flags, 0)
            progress = Progress()
            start = time.perf_counter_ns()
            status = invoke_bulk(*params, c.byref(limits), output, n, c.byref(progress))
            elapsed = time.perf_counter_ns()-start
            if not sample and status == 3 and not progress.completed:  # BC3_LIMIT
                continue
            checked(status)
            require(progress.completed == n, 'incomplete tuning sample')
            digest = hashlib.sha256(output).digest()
            if baseline is None:
                require(not any(row.error == 30 for row in output), 'tuning row deadline reached')
                baseline = digest
            require(digest == baseline, 'tuning results differ')
            key = progress.workers, width
            if not sample:
                timings[key] = dict(workers=key[0], chunk_rows=width, samples_ns=[],
                                    workspace_bytes=progress.workspace_bytes,
                                    fuel_used=progress.fuel_used, fast=bool(progress.fast))
            else:
                require(key == (workers, width), 'worker availability changed during tuning')
                timings[key]['samples_ns'].append(elapsed)
        if not sample:
            candidates = list(timings)
            require(candidates, 'no tested window fits the available resources')
    results = list(timings.values())
    for result in results:
        result['median_ns'] = median(result['samples_ns'])
    winner = min(results, key=lambda item: (item['median_ns'], item['workers'], item['chunk_rows']))
    result = dict(schema='browniec.tuning/1', deployment_digest=identity(dep), rows=n,
                input_count=input_count, available_cpus=available, cost=report,
                recommended=dict(workers=winner['workers'], chunk_rows=winner['chunk_rows']),
                candidates=results)
    if binary:
        result.update(schema='browniec.byte-tuning/1', generation=run['generation'],
                      input_bytes=length, mean_record_bytes=length/n,
                      execution_path='compact' if auto.progress.fast else 'general',
                      automatic=dict(workers=auto.progress.workers, chunk_rows=auto.chunk_rows))
    return result


class Block(c.Structure):
    _fields_ = [(key, H) for key in ('cost', 'offset', 'function_id', 'successor', 'callee', 'visits')]


class Trace(c.Structure):
    _fields_ = [('blocks', Block * 256), ('entry', H), ('reason', H), ('unresolved', H)]


class Diagnostic(c.Structure):
    _fields_ = [('name', c.c_char_p), ('message', c.c_char_p), ('line', H), ('byte_column', H),
                ('stage', U), ('error', U)]


class API111(c.Structure):
    _fields_ = [('previous', API12), ('explain', F(U, H, P(Trace))),
                ('describe', F(U, U, P(Event), c.c_char_p, H, P(Diagnostic)))]


def source_parts(project, data):
    if 'sources' not in project:
        return [(project['source'], data)]
    pos = 2 + data[0] + data[1]
    parts = []
    for member in project['sources']:
        length = int.from_bytes(data[pos+1:pos+3], 'little')
        pos += 3 + data[pos]
        parts.append((member['path'], data[pos:pos+length]))
        pos += length
    return parts


def locate(parts, offset):
    for path, source in parts:
        if offset < len(source):
            break
        offset -= len(source)
    else:
        if offset:
            return None
        path, source = parts[-1]
        offset = len(source)
    return dict(file=path, line=source.count(b'\n', 0, offset)+1,
                byte_column=offset-source.rfind(b'\n', 0, offset))


def describe(table, event, parts, stage):
    d = Diagnostic()
    source = b''.join(chunk for _, chunk in parts)
    checked(table.describe(stage, c.byref(event), source, len(source), c.byref(d)))
    return dict(stage=('compile', 'execute')[stage], error=d.error, name=d.name.decode(),
                message=d.message.decode(), offset=event.offset, fuel_used=event.fuel_used,
                location=locate(parts, event.offset) if d.line else None)


def explain(table, program, parts, maximum):
    trace = Trace()
    checked(table.explain(program.id, c.byref(trace)))
    blocks = []
    functions = {}
    for pc, b in enumerate(trace.blocks):
        if not b.cost:
            continue
        contribution = b.cost * b.visits
        functions[b.function_id] = functions.get(b.function_id, 0) + contribution
        blocks.append(dict(pc=pc, function_id=b.function_id, offset=b.offset,
                           location=locate(parts, b.offset), fuel=b.cost, visits=b.visits,
                           contribution=contribution,
                           successor=b.successor if b.visits and b.successor < 256 else None,
                           callee=b.callee if b.visits and b.callee < 256 else None))
    require(sum(functions.values()) == (maximum or 0), 'inconsistent proof witness')
    # Preorder the witness, visiting a shared callee once. Its visits field
    # preserves the full multiplicity without expanding the call tree.
    path, seen, stack = [], set(), [trace.entry] if maximum else []
    while stack:
        pc = stack.pop()
        if pc < 256 and pc not in seen:
            seen.add(pc)
            path.append(pc)
            stack.extend((trace.blocks[pc].successor, trace.blocks[pc].callee))
    return dict(entry_pc=trace.entry, block_count=len(blocks), blocks=blocks,
                critical_path=path,
                function_fuel=functions if maximum else None,
                unknown_reason=(None, 'cycle', 'proof_limit')[trace.reason],
                unresolved_pc=trace.unresolved if trace.reason else None)


def review_policy(args):
    obj = parse(read(args.review_policy))
    fields(obj, 'schema', 'previous', 'candidate', 'fuel', 'deadline_ms')
    require(obj['schema'] == 'brownie.review/1', 'expected review-only policy')
    for key in ('previous', 'candidate'):
        string(obj[key], DIGEST)
    number(obj['fuel'], MAX_FUEL)
    number(obj['deadline_ms'], MAX_MS)
    rows = review.cases(read(args.cases, 65536))
    require(len(rows)*obj['fuel'] <= MAX_FUEL, 'review exceeds per-program Fuel ceiling')
    return obj, rows


def run_review(full, p, dep, session, side):
    policy, rows = session
    require(identity(dep) == policy[side], 'review deployment mismatch')
    fuel, ms = policy['fuel'], policy['deadline_ms']
    n = len(rows)
    values = (I*n)(*(x for x, _ in rows))
    limits = Limits(n*fuel, ms, 1 << 20, n*c.sizeof(Event), 1, n, 0, 0)
    approval = Approval(p.digest, 1, fuel, ms)
    api = full.previous.base
    plan, ctx = H(), H()
    try:
        checked(api.plan(p.id, c.byref(approval), fuel, ms, c.byref(plan)))
        checked(api.context(c.byref(ctx)))
        result = bulk_result(full, ctx, plan, (values, limits), dep, 1)
        checked(result['status'])
        require(not any(row['error'] == 30 for row in result['rows']), 'review timed out')
        return result['rows']
    finally:
        for handle in (ctx.value, plan.value):
            if handle:
                checked(api.release(handle))


class API113(c.Structure):
    _fields_ = [('previous', API111),
                ('compile_bytes', F(U, c.c_char_p, H, U, P(Program), P(Event))),
                ('eval_bytes', F(U, H, H, c.c_char_p, H, P(Event)))]


class API114(c.Structure):
    _fields_ = [('previous', API113),
                ('bulk_bytes', F(U, H, H, c.c_char_p, H, P(U), H, P(Limits), P(Event), H, P(Progress)))]


class API118(c.Structure):
    _fields_ = [('previous', API114), ('byte_path', F(U, H, P(U)))]


class AutoProgress(c.Structure):
    _fields_ = [('progress', Progress), ('chunk_rows', U), ('reserved', U)]


class API119(c.Structure):
    _fields_ = [('previous', API118),
                ('bulk_bytes_auto', F(U, H, H, c.c_char_p, H, P(U), H, P(Limits), P(Event), H, P(AutoProgress)))]


def load_api(library, details=False, binary=False, records=False, paths=False, adaptive=False):
    lib = c.CDLL(str(library.resolve(strict=True)))
    full = API119() if adaptive else API118() if paths else API114() if records else API113() if binary else API111() if details else API12()
    api = c.cast(c.byref(full), P(API)).contents
    lib.bc_get_api_v3.argtypes = [U, H, P(API)]
    lib.bc_get_api_v3.restype = U
    checked(lib.bc_get_api_v3(3, c.sizeof(full), c.byref(api)))
    require(api.size == c.sizeof(full) and api.revision == 3, 'table mismatch')
    return lib, full


def invoke(args, path, session=None, side=None):
    project, data = snapshot(path, args.command in ('analyze', 'diff'))
    dep = deployment(project, data)
    binary = dep['schema'] == domains.BYTE_SCHEMA
    if binary:
        require(args.command in ('inspect', 'analyze', 'eval-bytes', 'bulk-bytes', 'tune-bytes') and not getattr(args, 'explain', False),
                'byte rules support inspect, analyze without --explain, eval-bytes, bulk-bytes and tune-bytes')
    else:
        require(args.command not in ('eval-bytes', 'bulk-bytes', 'tune-bytes'), 'byte project required')
    if args.command in ('eval', 'eval-bytes', 'bulk', 'bulk-bytes', 'tune', 'tune-bytes'):
        # The policy comes from the trusted operator, never from the manifest.
        run = parse(read(args.run))
        policy = parse(read(args.policy))
        approval = authorize(dep, policy, run)
        require(identity(parse(read(args.deployment))) == run['deployment_digest'],
                'deployment contents changed')
        if args.command == 'bulk-bytes':
            request = byte_request(args, run['limits']['input_bytes'])
        elif args.command == 'eval-bytes':
            payload = read(args.input, run['limits']['input_bytes'], allow_empty=True)
        elif not binary:
            bound = 1 << (project['bits'] - 1)
        if args.command == 'bulk':
            request = bulk_request(args, bound, policy.get('require_proof', False))
        elif args.command == 'eval':
            require(-bound <= args.input < bound, 'input out of range')
    detailed = getattr(args, 'explain', False) or args.diagnostics
    automatic = args.command == 'bulk-bytes' and args.auto
    adaptive = automatic or args.command == 'tune-bytes'
    records = args.command == 'bulk-bytes'
    paths = adaptive or (binary and args.command == 'analyze')
    lib, native = load_api(args.library, detailed, binary, records or paths, paths, adaptive)
    selected = native.previous if adaptive else native
    negotiated = selected.previous if paths else selected
    requested = negotiated.previous if records or paths else negotiated
    table = requested.previous if binary else requested
    full = table.previous if detailed or binary else table
    parts = source_parts(project, data) if detailed else []
    extension = full.previous
    api = extension.base
    p, event, plan, ctx = Program(), Event(), H(), H()
    compile_source = api.compile_project if 'sources' in project else api.compile
    if binary:
        status = requested.compile_bytes(data, len(data), project['input']['max_length'], c.byref(p), c.byref(event))
    else:
        status = compile_source(data, len(data), project['bits'], c.byref(p), c.byref(event))
    if status and args.diagnostics and event.error:
        fault = describe(table, event, parts, 0)
        if 'sources' in project and event.offset == 0:
            # A framed project error may carry an absent legacy offset.
            fault['location'] = None
        raise ValueError(json.dumps(fault))
    require(not status, f'compile failed {status}, diagnostic {event.error} at {event.offset}')
    try:
        require(p.digest.decode() == dep['program_digest'], 'compiler identity mismatch')
        if args.command in ('analyze', 'diff'):
            cost = dict(schema='browniec.cost/1', deployment_digest=identity(dep),
                        entry=project['entry'], requires=project['requires'],
                        source_digest=dep['source_digest'], cost_model=dep['cost_model'],
                        **analyze(extension, p, args.fuel))
            if binary:
                path_id = U()
                checked(selected.byte_path(p.id, c.byref(path_id)))
                require(path_id.value in (0, 1), 'unknown byte execution path')
                cost.update(schema='browniec.cost/2', input=project['input'], output=project['output'],
                            execution_path=('general', 'compact')[path_id.value])
            else:
                cost['bits'] = project['bits']
            if getattr(args, 'explain', False):
                cost['explanation'] = explain(table, p, parts, cost['maximum_fuel'])
            if session is not None:
                cost['rows'] = run_review(full, p, dep, session, side)
            return cost
        if args.command == 'inspect':
            print('deployment_digest=' + identity(dep), file=sys.stderr)
            return dep
        if policy.get('require_proof') or args.command in ('tune', 'tune-bytes'):
            report = analyze(extension, p, run['limits']['fuel'])
        if policy.get('require_proof'):
            require(report['status'] == 'proven', 'required Fuel proof: ' + report['status'])
        checked(api.plan(p.id, c.byref(approval), run['limits']['fuel'],
                         run['limits']['deadline_ms'], c.byref(plan)))
        checked(api.context(c.byref(ctx)))
        if args.command in ('tune', 'tune-bytes'):
            return tune(native if binary else full, ctx, plan, args, dep, report, policy.get('require_proof', False), run)
        if args.command in ('bulk', 'bulk-bytes'):
            executor = native if automatic else negotiated if records else full
            result = bulk_result(executor, ctx, plan, request, dep, run['generation'], automatic)
            if args.diagnostics:
                for row in result['rows']:
                    if row['error']:
                        fault = Event(0, row['fuel_used'], row['offset'], row['error'], 0)
                        row['diagnostic'] = describe(table, fault, parts, 1)
            return result
        if binary:
            checked(requested.eval_bytes(ctx, plan, payload, len(payload), c.byref(event)))
        else:
            checked(api.eval(ctx, plan, args.input, c.byref(event)))
        result = dict(schema='browniec.scalar-result/1', deployment_digest=identity(dep),
                    generation=run['generation'], fuel_used=event.fuel_used,
                    value=None if event.error else event.value, error=event.error,
                    offset=event.offset if event.error else None)
        if binary:
            result.update(schema='browniec.byte-result/1', input_bytes=len(payload))
        if args.diagnostics and event.error:
            result['diagnostic'] = describe(table, event, parts, 1)
        return result
    finally:
        for handle in (ctx.value, plan.value, p.id):
            if handle:
                checked(api.release(handle))


def add_commands(commands, library=None):
    for cmd in ('inspect', 'eval', 'eval-bytes', 'analyze', 'diff', 'bulk', 'bulk-bytes', 'tune', 'tune-bytes'):
        sub = commands.add_parser(cmd)
        sub.add_argument('--library', required=library is None, default=library, type=Path)
        sub.add_argument('project', type=Path)
        sub.add_argument('--diagnostics', action='store_true', help='include named source diagnostics')
        if cmd == 'analyze':
            sub.add_argument('--explain', action='store_true', help='include block and function Fuel')
        if cmd in ('analyze', 'diff'):
            sub.add_argument('--fuel', type=int, default=MAX_FUEL)
        if cmd == 'diff':
            sub.add_argument('candidate', type=Path)
            sub.add_argument('--cases', type=Path, help='headerless CSV input[,expected]')
            sub.add_argument('--review-policy', type=Path, help='trusted brownie.review/1 JSON')
        if cmd in ('eval', 'eval-bytes', 'bulk', 'bulk-bytes', 'tune', 'tune-bytes'):
            for option in ('deployment', 'policy', 'run'):
                sub.add_argument('--' + option, required=True, type=Path)
        if cmd == 'eval-bytes':
            sub.add_argument('input', type=Path)
        if cmd == 'eval':
            sub.add_argument('input', type=int)
        if cmd in ('bulk', 'bulk-bytes', 'tune', 'tune-bytes'):
            if cmd in ('bulk-bytes', 'tune-bytes'):
                sub.add_argument('inputs', type=Path, help='records prefixed with little-endian u32 lengths')
                sub.add_argument('--total-input-bytes', type=int, required=True)
                sub.add_argument('--reference', action='store_true', help='force the general byte VM')
            else:
                sub.add_argument('inputs', type=Path, help='JSON array of signed integers')
            sub.add_argument('--total-fuel', type=int, required=True, help='aggregate Fuel per bulk call')
            sub.add_argument('--deadline-ms', type=int, required=True, help='deadline per bulk call')
            sub.add_argument('--workspace-bytes', type=int, default=64*1024*1024)
            sub.add_argument('--output-bytes', type=int, default=(32 << 20 if cmd in ('tune', 'tune-bytes') else 512*1024))
        if cmd in ('bulk', 'bulk-bytes'):
            if cmd == 'bulk-bytes':
                sub.add_argument('--auto', action='store_true', help='select workers and window within supplied ceilings')
            sub.add_argument('--workers', type=int, default=None if cmd == 'bulk-bytes' else 1)
            sub.add_argument('--chunk-rows', type=int, default=4096)
        if cmd in ('tune', 'tune-bytes'):
            sub.add_argument('--rows', type=int, required=cmd == 'tune', help='cycle inputs to this row count')
            sub.add_argument('--max-workers', type=int, default=16)
            sub.add_argument('--samples', type=int, choices=(3, 5, 7), default=3)


def execute(args):
    if args.command == 'diff':
        require(bool(args.cases) == bool(args.review_policy), 'pair --cases with --review-policy')
        session = review_policy(args) if args.cases else None
        old = invoke(args, args.project, session, 'previous')
        new = invoke(args, args.candidate, session, 'candidate')
        result = difference(old, new)
        if session:
            result['cases'] = review.compare(session[1], old['rows'], new['rows'])
            result['cases']['fuel_per_row'] = session[0]['fuel']
    else:
        result = invoke(args, args.project)
    print(json.dumps(result, indent=2))
    if args.command in ('bulk', 'bulk-bytes'):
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
