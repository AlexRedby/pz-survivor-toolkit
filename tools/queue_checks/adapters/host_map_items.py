"""Join client map-add costs to unambiguous server item writes on one Host drive."""
from bisect import bisect_right
from collections import Counter
import csv
import re


_MARKER = '[HOST_DRIVE] MAP_ITEMS '


def _records(cache, side, log):
    path = cache / f'host-map-{side}.tsv'
    status = re.findall(re.escape(_MARKER) + r'rows=(\d+) errors=0 houses=(\d+)\s*$', log, re.M)
    if log.count(_MARKER) != 1 or len(status) != 1 or path.is_symlink() or not path.is_file():
        raise ValueError('Missing or incomplete map item trace on ' + side)
    size, houses = map(int, status[0])
    if not size or (side == 'client' and houses):
        raise ValueError('No map item observations or incorrect role on ' + side)
    packets = []
    kinds = ('write', 'trashed') if side == 'server' else ('parse', 'process')
    last = count = 0
    with path.open(newline='') as stream:
        for count, row in enumerate(csv.DictReader(stream, delimiter='\t'), 1):
            if None in row or None in row.values():
                raise ValueError('Malformed map item row')
            stage = row['stage']
            a, b, cpu, parent = (int(row[k]) for k in ('start_ns', 'end_ns', 'cpu_ns', 'parent'))
            coords = tuple(int(row[k]) for k in ('x', 'y', 'z'))
            if b < a or cpu < 0:
                raise ValueError('Invalid map item interval')
            if stage == 'neighbour':
                if side != 'client' or not packets or parent != packets[-1]['row']:
                    raise ValueError('Orphan map neighbour calculation')
                p = packets[-1]
                if not p['tail'] <= a <= b <= p['end'] or p['nested'] + cpu > p['cpu']:
                    raise ValueError('Overlapping or inconsistent map neighbour calculation')
                p['nested'] += cpu
                p['tail'] = b
                p['roots'].append(coords)
                continue
            if stage not in kinds or parent or a < last or not row['kind'] or (stage == 'trashed' and not houses):
                raise ValueError('Invalid map packet phase or role')
            key = (int(row['id']), row['type'], row['kind'], coords)
            packets.append(dict(row=count, stage=stage, start=a, end=b, cpu=cpu, key=key, nested=0, tail=a, roots=[]))
            last = b
    if count != size:
        raise ValueError('Incomplete map packet trace')
    return packets, houses


def verify(cache, options, client_log, server_log):
    if not options.get('map_item_probe'):
        if _MARKER in client_log or _MARKER in server_log:
            raise ValueError('Unrequested map diagnostics')
        return None
    sent, houses = _records(cache, 'server', server_log)
    received, _ = _records(cache, 'client', client_log)
    # No time-based join. Repeated keys and non-inventory objects do not
    # establish a unique producer even when their coordinates agree.
    writes = Counter(p['key'] for p in sent)
    reads = Counter(p['key'] for p in received if p['stage'] == 'parse')
    sources = {p['key']: p['stage'] for p in sent if writes[p['key']] == reads[p['key']] == 1
               and p['key'][1] and p['key'][3] != (0, 0, 0)}
    if len(received) % 2:
        raise ValueError('Missing map placement')
    for parsed, placed in zip(received[::2], received[1::2]):
        if (parsed['stage'], placed['stage']) != ('parse', 'process') or parsed['key'] != placed['key']:
            raise ValueError('Map placement does not match parsed object')
    motion = cache / 'host-drive-client.csv'
    stages = cache / 'host-stages-client.csv'
    if any(p.is_symlink() or not p.is_file() for p in (motion, stages)):
        raise ValueError('Missing owned client map timings')
    with motion.open(newline='') as stream:
        frames = [r for r in csv.DictReader(stream) if r['phase'] == '2' and r['channel'] == 'game']
    if not frames:
        raise ValueError('Missing driving frames')
    lo, hi = int(frames[0]['start_ns']), int(frames[-1]['end_ns'])
    with stages.open(newline='') as stream:
        network = [(int(r['start_ns']), int(r['end_ns']), int(r['cpu_ns']))
                   for r in csv.DictReader(stream) if r['stage'] == 'network']
    starts = [row[0] for row in network]
    if any(s < previous[1] for s, previous in zip(starts[1:], network)):
        raise ValueError('Overlapping network windows')
    frame_starts = [int(g['start_ns']) for g in frames]
    groups = {}
    for packet, placement in zip(received[::2], received[1::2]):
        a, b = packet['start'], placement['end']
        if b <= lo or a >= hi:
            continue
        i = bisect_right(starts, a) - 1
        if i < 0 or not lo <= starts[i] <= a <= b <= network[i][1] <= hi:
            raise ValueError('Map item outside moving network update')
        if i not in groups:
            j = bisect_right(frame_starts, starts[i]) - 1
            g = frames[j]
            cpu = int(g['cpu_end_ns']) - int(g['cpu_start_ns'])
            if j < 0 or network[i][1] > int(g['end_ns']) or network[i][2] > cpu:
                raise ValueError('Map update outside driving frame')
            groups[i] = Counter(), set(), dict(
                frame_start_ns=frame_starts[j], frame_end_ns=int(g['end_ns']), frame_cpu_ns=cpu,
                start_ns=starts[i], end_ns=network[i][1], network_cpu_ns=network[i][2])
        costs, distinct, _ = groups[i]
        costs['packets'] += 1
        costs['unlocated'] += packet['key'][3] == (0, 0, 0)
        costs['roots'] += len(packet['roots'])
        distinct.update(packet['roots'])
        costs['parse_cpu_ns'] += packet['cpu']
        costs['process_cpu_ns'] += placement['cpu']
        costs['parse_neighbour_ns'] += packet['nested']
        costs['process_neighbour_ns'] += placement['nested']
        if costs['parse_cpu_ns'] + costs['process_cpu_ns'] > network[i][2]:
            raise ValueError('Map item CPU exceeds network update')
        source = sources.get(packet['key'])
        if source:
            costs['matched'] += 1
            costs['matched_with_roots'] += bool(packet['roots'])
            costs['trashed'] += source == 'trashed'
            if source == 'trashed':
                costs['trashed_cpu_ns'] += packet['cpu'] + placement['cpu']
                costs['trashed_neighbour_ns'] += packet['nested'] + placement['nested']
    totals = Counter()
    for costs, _, _ in groups.values():
        totals.update(costs)
    if not totals['matched_with_roots']:
        raise ValueError('No matched moving items with neighbour evidence')

    def describe(group):
        costs, distinct, window = group
        return dict(costs, distinct_roots=len(distinct), **window)

    peak = max(groups.values(), key=lambda g: g[0]['parse_cpu_ns'] + g[0]['process_cpu_ns'])
    story = max((group for group in groups.values() if group[0]['trashed']),
                key=lambda g: g[0]['trashed_cpu_ns'], default=None)
    return dict(houses=houses, moving=dict(totals), peak=describe(peak),
                trash_peak=describe(story) if story else None)
