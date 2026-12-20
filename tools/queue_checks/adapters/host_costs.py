"""Validate optional client property scopes and nested key-search costs."""
from collections import Counter
import csv
import re


_MARKER = '[HOST_DRIVE] COSTS '
_SCOPES = ('other', 'collision', 'path', 'vision')
_KEYS = ('zombie_key_attempt', 'zombie_key_check', 'zombie_nearest_building')
_FIELDS = ('edges', 'calls', 'repeats', 'dirty_repeats', 'changed', 'dirty_after',
           'first_ns', 'repeat_ns', 'clock_ns')


def _stages(path):
    if path.is_symlink() or not path.is_file():
        raise ValueError('Missing cost probe stages')
    parents = dict(zip(_KEYS, ('zombie_packet', *_KEYS[:-1])))
    key_cpu, key_counts, loads = Counter(), Counter(), []
    active = []
    packet_end = None
    with path.open(newline='') as stream:
        for record in csv.DictReader(stream):
            name = record['stage']
            if name not in (*_KEYS, 'zombie_packet', 'zombie_fresh', 'zombie_reuse', 'chunk_main_load'):
                continue
            start, end, cpu = (int(record[k]) for k in ('start_ns', 'end_ns', 'cpu_ns'))
            if start > end or cpu < 0:
                raise ValueError('Invalid cost interval')
            if name == 'chunk_main_load':
                loads.append((start, end))
                continue
            # Stages arrive in entry order. Closing a parent also closes
            # every descendant, even when two packets share a timestamp.
            if name == 'zombie_packet':
                if packet_end is not None and start < packet_end:
                    raise ValueError('Overlapping zombie packets')
                packet_end = end
                active.clear()
            else:
                parent = parents.get(name, 'zombie_packet')
                while active and active[-1][0] != parent:
                    active.pop()
                if not active or not active[-1][1] <= start <= end <= active[-1][2]:
                    raise ValueError('Cost interval outside ' + parent)
                _, _, limit, remaining = active[-1]
                if cpu > remaining:
                    raise ValueError('Invalid nested cost CPU')
                active[-1] = (parent, end, limit, remaining - cpu)
            if name in _KEYS:
                key_cpu[name] += cpu
                key_counts[name] += 1
            active.append((name, start, end, cpu))
    return loads, dict(key_cpu), dict(key_counts)


def verify(cache, options, client_log, server_log):
    requested = options.get('cost_probe', False)
    path = cache / 'host-rebuilds.csv'
    if _MARKER in server_log or (not requested and (_MARKER in client_log or path.exists())):
        raise ValueError('Unexpected cost probe')
    if not requested:
        return None
    status = re.findall(re.escape(_MARKER) + r'loads=(\d+)\s*$', client_log, re.M)
    if len(status) != 1 or client_log.count(_MARKER) != 1 or path.is_symlink() or not path.is_file():
        raise ValueError('Missing client cost probe')
    loads, cpu, keys = _stages(cache / 'host-stages-client.csv')
    if not loads or len(loads) != int(status[0]) or not all(k in keys for k in _KEYS):
        raise ValueError('Incomplete chunk or building-key observations')
    modes = Counter()
    counted = {name: Counter() for name in _SCOPES}
    timed = {name: Counter() for name in _SCOPES}
    with path.open(newline='') as stream:
        rows = csv.DictReader(stream)
        if rows.fieldnames != ['load', 'mode', 'scope', *_FIELDS]:
            raise ValueError('Invalid rebuild schema')
        for index, (start, end) in enumerate(loads):
            mode, elapsed = None, 0
            for name in _SCOPES:
                row = next(rows, None)
                if (not row or None in row or None in row.values() or row['scope'] != name
                        or int(row['load']) != index or row['mode'] not in ('0', '1', '2')):
                    raise ValueError('Incomplete rebuild scopes')
                if mode is None:
                    mode = int(row['mode'])
                    modes[mode] += 1
                values = {k: int(row[k]) for k in _FIELDS}
                calls, repeats = values['calls'], values['repeats']
                clock = values['clock_ns']
                total = values['first_ns'] + values['repeat_ns']
                if (mode != int(row['mode']) or min(values.values()) < 0 or repeats > calls
                        or max(values['changed'], values['dirty_repeats']) > repeats
                        or values['dirty_after'] > calls or (not repeats and values['repeat_ns'])
                        or (calls == repeats and values['first_ns']) or (not calls and clock)
                        or (name == 'other' and values['edges']) or (name != 'other' and calls and not values['edges'])
                        or (mode == 0 and any(values.values())) or (mode != 2 and total + clock)):
                    raise ValueError('Inconsistent rebuild counters')
                elapsed += total + clock
                if mode == 1:
                    counted[name].update(values)
                elif mode == 2:
                    timed[name].update(values)
            if elapsed > end - start:
                raise ValueError('Rebuilds outside native load')
        if next(rows, None) is not None:
            raise ValueError('Extra rebuild rows')
    if (len(modes) != 3 or not all(group[k]['edges'] for group in (counted, timed) for k in _SCOPES[1:])
            or not any(t['first_ns'] for t in timed.values())):
        raise ValueError('Missing measured rebuilds or comparison loads')
    return dict(reference=modes[0], counted=modes[1], timed=modes[2],
                counted_scopes={k: dict(v) for k, v in counted.items()},
                timed_scopes={k: dict(v) for k, v in timed.items()}, key_cpu_ns=cpu, key_calls=keys)
