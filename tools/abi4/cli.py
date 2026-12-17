#!/usr/bin/env python3
"""Trusted Linux host for the Brownie C 2.0 pure profile."""
import argparse
import ctypes as c
import hashlib
import json
import os
from pathlib import Path
import stat
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from abi3 import host

U, H, V, P, F = c.c_uint32, c.c_uint64, c.c_void_p, c.POINTER, c.CFUNCTYPE
TYPES = {'i32': 1, 'i64': 2, 'bytes': 3, 'record': 4}
MAX = 2**64-1
require = host.require


class Signature(c.Structure):
    _fields_ = [(key, U) for key in ('input', 'output', 'max_bytes', 'format')]


class Descriptor(c.Structure):
    _fields_ = [('signature', Signature), ('digest', c.c_char*64), ('workspace', H),
                ('cost_revision', U), ('compact', U)]


class Approval(c.Structure):
    _fields_ = [('digest', c.c_char*64), ('generation', H), ('fuel', H), ('ms', H),
                ('workspace', H), ('size', U), ('flags', U)]


class Limits(c.Structure):
    _fields_ = [('fuel', H), ('ms', H), ('size', U), ('reserved', U)]


class Value(c.Structure):
    _fields_ = [('type', U), ('reserved', U), ('data', V), ('size', H)]


class Buffer(c.Structure):
    _fields_ = [('data', V), ('capacity', H)]


class Result(c.Structure):
    _fields_ = [('fuel', H), ('offset', H), ('generation', H), ('size', H),
                ('error', U), ('type', U), ('state', U), ('reserved', U)]


class Report(c.Structure):
    _fields_ = [('fuel', H), ('count', H), ('events', Result*8)]


class Proof(c.Structure):
    _fields_ = [('fuel', H), ('frames', H), ('count', H), ('status', U),
                ('entry', U), ('reason', U), ('unresolved', U)]


class Node(c.Structure):
    _fields_ = [(key, H) for key in ('cost', 'offset', 'visits')] + [
        (key, U) for key in ('id', 'function_id', 'successor', 'callee')]


def node_id(value):
    return None if value == 0xffffffff else value


class Field(c.Structure):
    _fields_ = [('type', c.c_uint8), ('length', c.c_uint8), ('name', c.c_char*32)]


class API(c.Structure):
    _fields_ = [('revision', U), ('size', U), ('features', H), ('domain', F(U, P(V))),
                ('compile', F(U, P(Signature), V, H, P(V), P(Result))),
                ('describe', F(U, V, P(Descriptor))),
                ('analyze', F(U, V, H, P(Proof), P(Node), H)),
                ('approve', F(U, V, V, P(Approval), P(V))),
                ('revoke', V), ('route', V), ('replace', V),
                ('execute', F(U, V, P(Limits), Value, Buffer, P(Result))),
                ('submit', V), ('resume', V), ('cancel', V), ('release', F(U, V)), ('batch', V),
                ('layout', F(U, V, P(Field))),
                ('stream_open', F(U, V, P(Limits), P(V))),
                ('stream_feed', F(U, V, V, H, P(H), Buffer, P(Result))),
                ('stream_finish', F(U, V)),
                ('pipeline_open', F(U, P(V), P(Limits), H, P(V))),
                ('pipeline_execute', F(U, V, Value, Buffer, P(Report))),
                ('pipeline_feed', F(U, V, V, H, P(H), Buffer, P(Report)))]


def checked(status):
    require(status == 0, f'ABI 4 status {status}')


def load(path):
    return host.parse(host.read(path))


def migrate(old):
    binary = old['schema'] == 'brownie.project/2'
    multi = 'sources' in old
    kind = 'bytes' if binary else 'i'+str(old['bits'])
    inp = dict(type=kind)
    if binary:
        inp['max_length'] = old['input']['max_length']
    return dict(schema='brownie.project/3', name=old['name'], requires=[],
                format='project' if multi else 'source',
                entry=old['entry'] if multi else dict(module='main', function='evaluate'),
                sources=old['sources'] if multi else [dict(module='main', path=old['source'])],
                signature=dict(input=inp, output=dict(type='i32' if binary else kind)))


def record_snapshot(project, fd):
    sig = project['signature']
    host.fields(sig, 'input', 'output', 'fields')
    host.fields(sig['output'], 'type')
    output = sig['output']['type']
    host.string(output, 'i32|i64')
    fields = sig['fields']
    require(type(fields) is list and 1 <= len(fields) <= 8, 'expected 1..8 record fields')
    names = set()
    width = 0
    for item in fields:
        host.string(item, '[A-Za-z_][A-Za-z0-9_]{0,31}:i(32|64)')
        name, kind = item.split(':')
        require(name not in names, 'duplicate record field')
        names.add(name)
        width += 4 if kind == 'i32' else 8
    rows = project['sources']
    require(type(rows) is list and len(rows) == 1, 'record requires one source')
    host.fields(rows[0], 'module', 'path')
    source = rows[0]['path']
    expected = migrate(host.project_data(project['name'], source, 32))
    expected['signature'] = sig
    require(project == expected, 'record entry mismatch')
    data = host.read(source, 4096, fd)
    sha = hashlib.sha256(data).hexdigest()
    prefix = 'brownie.record/1|packed-le|main::evaluate|pure|fuel/3|'
    artifact = hashlib.sha256((prefix + sha).encode()).hexdigest()
    digest = hashlib.sha256(('brownie.deployment/3|typed/1|pure|fuel/3|' + artifact).encode()).hexdigest()
    dep = dict(schema='brownie.deployment/3', project=project, source_digest=sha,
               program_digest=digest, cost_model='brownie.fuel/3', verifier='typed/1')
    return dep, data, Signature(4, TYPES[output], width, 1)


def record_row(fields, path):
    row = load(path)
    host.fields(row, *(item.split(':')[0] for item in fields))
    data = bytearray()
    for item in fields:
        name, kind = item.split(':')
        require(type(row[name]) is int, 'expected signed integer')
        data.extend(row[name].to_bytes(4 if kind == 'i32' else 8, 'little', signed=True))
    return bytes(data)


def snapshot(path):
    fd = os.open(path.parent, os.O_DIRECTORY | os.O_NOFOLLOW | os.O_RDONLY)
    try:
        project = host.parse(host.read(path.name, directory=fd))
        host.fields(project, 'schema', 'name', 'requires', 'entry', 'sources', 'signature', 'format')
        require(project['schema'] == 'brownie.project/3' and project['requires'] == [], 'pure project/3 required')
        sig = project['signature']
        require(type(sig) is dict, 'invalid signature')
        if sig.get('input') == dict(type='record'):
            return record_snapshot(project, fd)
        host.fields(sig, 'input', 'output')
        require(type(sig['input']) is dict, 'invalid input')
        kind = sig['input'].get('type')
        host.string(kind, 'i32|i64|bytes')
        binary = kind == 'bytes'
        bits = 64 if kind == 'i64' else 32
        single = project['format'] == 'source'
        if single:
            rows = project['sources']
            require(type(rows) is list and len(rows) == 1 and type(rows[0]) is dict, 'single source required')
            source = rows[0].get('path')
            if binary:
                limit = sig['input'].get('max_length')
                old = host.byte_project(project['name'], source, limit)
            else:
                limit = bits//8
                old = host.project_data(project['name'], source, bits)
            data = host.read(source, 4096, fd)
        else:
            require(not binary, 'byte projects require one source')
            old = dict(schema='brownie.project/1', name=project['name'], requires=[],
                       entry=project['entry'], sources=project['sources'], bits=bits)
            data = host.project_snapshot(old, fd)
            limit = bits//8
        require(project == migrate(old), 'signature, entry or source mismatch')
    finally:
        os.close(fd)
    inner = host.deployment(old, data)
    digest = hashlib.sha256(b'brownie.deployment/3|typed/1|pure|fuel/3|' +
                            inner['program_digest'].encode()).hexdigest()
    dep = dict(schema='brownie.deployment/3', project=project, source_digest=inner['source_digest'],
               program_digest=digest, cost_model='brownie.fuel/3', verifier='typed/1')
    return dep, data, Signature(TYPES[kind], TYPES['i'+str(bits)], limit, 1 if single else 2)


def authorize(dep, sig, policy, run):
    host.fields(policy, 'schema', 'deployment_digest', 'generation', 'limits', 'capabilities', 'require_proof')
    host.fields(run, 'schema', 'deployment_digest', 'generation', 'limits')
    require(policy['capabilities'] == [] and type(policy['require_proof']) is bool, 'invalid policy')
    for name, obj in [('policy', policy), ('run', run)]:
        require(obj['schema'] == f'brownie.{name}/3' and obj['deployment_digest'] == host.identity(dep),
                'deployment mismatch')
        host.number(obj['generation'], MAX)
        lim = obj['limits']
        host.fields(lim, 'fuel', 'deadline_ms', 'input_bytes', *(['workspace_bytes'] if name=='policy' else []))
        host.number(lim['fuel'], host.MAX_FUEL)
        host.number(lim['deadline_ms'], host.MAX_MS)
        host.number(lim['input_bytes'], sig.max_bytes)
    a, b = policy['limits'], run['limits']
    host.number(a['workspace_bytes'], MAX)
    require(policy['generation'] == run['generation'] and all(b[k] <= a[k] for k in b), 'policy exceeded')
    return (Approval(dep['program_digest'].encode(), policy['generation'], a['fuel'], a['deadline_ms'],
                     a['workspace_bytes'], a['input_bytes'], 2*policy['require_proof']),
            Limits(b['fuel'], b['deadline_ms'], b['input_bytes'], 0))


def row_result(result, out):
    return dict(error=result.error, offset=result.offset, generation=result.generation,
                fuel_used=result.fuel, value=None if result.error else
                int.from_bytes(out.raw[:result.size], 'little', signed=True))


def stream_rows(api, plan, limits, path):
    if limits is None:
        stream, feed, event_type, decode = plan, api.pipeline_feed, Report, pipeline_result
    else:
        stream, feed, event_type, decode = V(), api.stream_feed, Result, row_result
        checked(api.stream_open(plan, c.byref(limits), c.byref(stream)))
    index = 0
    try:
        fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
        try:
            require(stat.S_ISREG(os.fstat(fd).st_mode), 'regular file required')
            while chunk := os.read(fd, 65536):
                data = c.create_string_buffer(chunk)
                at = 0
                while at < len(chunk):
                    consumed, result, out = H(), event_type(), c.create_string_buffer(8)
                    code = feed(stream, c.addressof(data)+at, len(chunk)-at,
                                           c.byref(consumed), Buffer(c.addressof(out), 8), c.byref(result))
                    require(code in (0, 12), f'frame {index}: ABI 4 status {code}')
                    require(0 < consumed.value <= len(chunk)-at, 'invalid stream progress')
                    at += consumed.value
                    if code == 0:
                        print(json.dumps(dict(index=index, **decode(result, out))), flush=True)
                        index += 1
        finally:
            os.close(fd)
        code = api.stream_finish(stream)
        require(code != 13, f'truncated frame {index}')
        checked(code)
    finally:
        if limits is not None:
            api.release(stream)


def compile_image(api, prog, dep, data, sig):
    result, desc = Result(), Descriptor()
    status = api.compile(c.byref(sig), data, len(data), c.byref(prog), c.byref(result))
    require(not status, f'compile status {status}, error {result.error} at {result.offset}')
    checked(api.describe(prog, c.byref(desc)))
    require(desc.digest.decode() == dep['program_digest'] and desc.cost_revision == 3, 'identity mismatch')
    if sig.input == 4:
        fields = (Field*8)()
        checked(api.layout(prog, fields))
        actual = [f.name.decode() + (':i32' if f.type == 1 else ':i64') for f in fields if f.type]
        require(actual == dep['project']['signature']['fields'], 'record layout mismatch')
    return desc


def input_row(dep, sig, limits, path):
    if sig.input == 4:
        row = record_row(dep['project']['signature']['fields'], path)
    elif sig.input == 3:
        row = host.read(path, limits.size, allow_empty=True)
    else:
        row = int(path).to_bytes(sig.max_bytes, 'little', signed=True)
    return row


def pipeline_result(report, out):
    events = report.events[:report.count]
    last = events[-1]
    return dict(value=row_result(last, out)['value'], fuel_used=report.fuel,
                failed_stage=report.count-1 if last.error else None,
                stages=[dict(generation=e.generation, error=e.error, offset=e.offset,
                             fuel_used=e.fuel) for e in events])


def pipeline(args, api):
    manifest = load(args.project)
    host.fields(manifest, 'schema', 'stages')
    stages = manifest['stages']
    require(manifest['schema'] == 'brownie.pipeline/1' and type(stages) is list
            and 2 <= len(stages) <= 8, 'expected a pipeline of 2..8 stages')
    domain, chain = V(), V()
    owned = [domain]
    plans = (V*len(stages))()
    limits = (Limits*len(stages))()
    try:
        checked(api.domain(c.byref(domain)))
        for i, stage in enumerate(stages):
            host.fields(stage, 'project', 'deployment', 'policy', 'run')
            for name in stage.values():
                host.string(name, r'[A-Za-z0-9_-][A-Za-z0-9_.-]{0,235}\.json')
            files = {k: args.project.parent / v for k, v in stage.items()}
            dep, data, sig = snapshot(files['project'])
            require(load(files['deployment']) == dep, f'stage {i}: stale deployment')
            approval, limits[i] = authorize(dep, sig, load(files['policy']), load(files['run']))
            prog, plan = V(), V()
            owned.extend((prog, plan))
            compile_image(api, prog, dep, data, sig)
            checked(api.approve(domain, prog, c.byref(approval), c.byref(plan)))
            plans[i] = plan.value
            if i == 0:
                first = dep, sig
        owned.append(chain)
        require(sum(l.fuel for l in limits) <= host.MAX_FUEL, 'pipeline fuel exceeds 16000000')
        checked(api.pipeline_open(plans, limits, len(stages), c.byref(chain)))
        if args.framed:
            return stream_rows(api, chain, None, args.input)
        dep, sig = first
        row = input_row(dep, sig, limits[0], args.input)
        buf, out, report = c.create_string_buffer(row), c.create_string_buffer(8), Report()
        checked(api.pipeline_execute(chain, Value(sig.input, 0, c.addressof(buf), len(row)),
                                     Buffer(c.addressof(out), 8), c.byref(report)))
        return pipeline_result(report, out)
    finally:
        for handle in reversed(owned):
            if handle.value:
                api.release(handle)


def invoke(args):
    if args.command == 'migrate':
        old, _ = host.snapshot(args.project)
        return migrate(old)
    if args.command == 'review':
        return dict(schema='brownie.review/3', previous=snapshot(args.project)[0],
                    candidate=snapshot(args.candidate)[0])
    lib = c.CDLL(str(ROOT/'lib/libbrownie.so.4'))
    api = API()
    lib.bc_get_api_v4.argtypes = [U, H, P(API)]
    checked(lib.bc_get_api_v4(4, c.sizeof(api), c.byref(api)))
    require(api.revision == 4 and api.size == c.sizeof(api), 'ABI mismatch')
    if args.command == 'pipeline':
        return pipeline(args, api)
    dep, data, sig = snapshot(args.project)
    prog, domain, plan = V(), V(), V()
    result = Result()
    try:
        desc = compile_image(api, prog, dep, data, sig)
        if args.command == 'inspect':
            return dep
        if args.command == 'analyze':
            host.number(args.fuel, host.MAX_FUEL)
            proof = Proof()
            checked(api.analyze(prog, args.fuel, c.byref(proof), None, 0))
            report = dict(deployment_digest=host.identity(dep), maximum_fuel=proof.fuel or None,
                          proof=['unknown', 'proven', 'exceeds'][proof.status], nodes=proof.count,
                          workspace_bytes=desc.workspace, compact=bool(desc.compact))
            if args.trace:
                nodes = (Node*proof.count)()
                checked(api.analyze(prog, args.fuel, c.byref(proof), nodes, len(nodes)))
                report.update(reason=['finite', 'cycle', 'proof_limit', 'unsupported'][proof.reason],
                              maximum_frames=proof.frames or None, entry=node_id(proof.entry),
                              unresolved=node_id(proof.unresolved),
                              trace=[dict(id=n.id, cost=n.cost, offset=n.offset, visits=n.visits,
                                          function_id=n.function_id, successor=node_id(n.successor),
                                          callee=node_id(n.callee)) for n in nodes])
            return report
        require(load(args.deployment) == dep, 'stale deployment')
        approval, limits = authorize(dep, sig, load(args.policy), load(args.run))
        checked(api.domain(c.byref(domain)))
        checked(api.approve(domain, prog, c.byref(approval), c.byref(plan)))
        if args.command == 'stream':
            return stream_rows(api, plan, limits, args.input)
        row = input_row(dep, sig, limits, args.input)
        buf = c.create_string_buffer(row)
        out = c.create_string_buffer(8)
        checked(api.execute(plan, c.byref(limits), Value(sig.input, 0, c.addressof(buf), len(row)),
                            Buffer(c.addressof(out), 8), c.byref(result)))
        return row_result(result, out)
    finally:
        for h in (plan, domain, prog):
            if h.value:
                api.release(h)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest='command', required=True)
    for name in ('migrate', 'inspect', 'analyze', 'review', 'run', 'stream', 'pipeline'):
        cmd = commands.add_parser(name)
        cmd.add_argument('project', type=Path)
        if name == 'pipeline':
            cmd.add_argument('--input', required=True)
            cmd.add_argument('--framed', action='store_true')
        if name == 'analyze':
            cmd.add_argument('--fuel', type=int, default=host.MAX_FUEL)
            cmd.add_argument('--trace', action='store_true')
        if name == 'review':
            cmd.add_argument('candidate', type=Path)
        if name in ('run', 'stream'):
            for arg in ('deployment', 'policy', 'run'):
                cmd.add_argument('--'+arg, type=Path, required=True)
            cmd.add_argument('--input', required=True)
    try:
        result = invoke(parser.parse_args())
        if result is not None:
            print(json.dumps(result, indent=2))
    except (OSError, ValueError, OverflowError, RecursionError) as exc:
        parser.error(str(exc))


if __name__ == '__main__':
    main()
