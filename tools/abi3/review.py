"""Bounded, headerless decimal CSV cases and pairwise review reports."""
import re


def cases(data):
    rows = []
    for number, line in enumerate(data.decode('ascii').splitlines(), 1):
        parts = line.split(',')
        if len(parts) not in (1, 2) or not all(re.fullmatch(r'-?[0-9]{1,19}', p) for p in parts):
            raise ValueError(f'case {number}: expected input[,expected]')
        values = list(map(int, parts))
        if any(x < -(1 << 63) or x >= 1 << 63 for x in values):
            raise ValueError(f'case {number}: outside i64')
        rows.append((values[0], values[1] if len(values) == 2 else None))
        if number > 1024:
            raise ValueError('too many cases')
    if not rows:
        raise ValueError('empty case list')
    return rows


def compare(rows, old, new):
    if len(rows) != len(old) or len(rows) != len(new):
        raise ValueError('incomplete review')
    counts = dict(value_changes=0, new_errors=0, resolved_errors=0, changed_errors=0,
                  fuel_increases=0, fuel_decreases=0, candidate_mismatches=0)
    changes = []
    for index, ((x, expected), a, b) in enumerate(zip(rows, old, new), 1):
        flags = []
        if not a['error'] and b['error']:
            flags.append('new_errors')
        elif a['error'] and not b['error']:
            flags.append('resolved_errors')
        elif a['error'] != b['error'] or a['offset'] != b['offset']:
            flags.append('changed_errors')
        elif a['value'] != b['value']:
            flags.append('value_changes')
        delta = b['fuel_used'] - a['fuel_used']
        if delta:
            flags.append('fuel_increases' if delta > 0 else 'fuel_decreases')
        if expected is not None and b['value'] != expected:
            flags.append('candidate_mismatches')
        for key in flags:
            counts[key] += 1
        if flags:
            changes.append(dict(row=index, input=x, expected=expected, before=a, after=b,
                                fuel_delta=delta, reasons=flags))
    return dict(count=len(rows), changes=changes, **counts)
