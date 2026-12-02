"""Correlate owned native driving with real client/server diagnostics recordings."""
from pathlib import Path
import math
import re

MARKER = '[VEHICLE_DIAGNOSTICS] '
EVENTS = ['begin', 'active', 'closed', 'forward', 'forward-stopped', 'reverse',
          'reverse-stopped', 'reopen-active', 'off', 'complete']
SHOTS = ['vehicle-diagnostics-drive-' + name + '.png'
         for name in ('active', 'forward', 'reverse', 'off')]
NUMBER = r'[-+]?\d+(?:\.\d+)?(?:[eE][-+]?\d+)?'
DRIVE = re.compile(re.escape(MARKER) + r'DRIVE t=(\d+) event=(\S+) vehicle=(-?\d+) '
                   r'driver=(-?\d+) pos=(' + NUMBER + '),(' + NUMBER + r') speed=('
                   + NUMBER + r') gear=(\S+)')
TRACE = re.compile(r'^\[VEHICLE_SYNC\] t=(\d+) side=(\w+) event=(\w+) vehicle=(-?\d+) '
                   r'local=(-?\d+) driver=(-?\d+) owner=(-?\d+) auth=(\S+) pos=('
                   + NUMBER + '),(' + NUMBER + '),(' + NUMBER + r') (.*)$', re.M)
PACKET = re.compile(r'(?:^| )sample=(' + NUMBER + '),(' + NUMBER + r')(?: |$)')


def _span(points):
    return max((math.dist(a, b) for a in points for b in points), default=0)


def _read(path):
    return path.read_text(errors='replace') if path.is_file() and not path.is_symlink() else ''


def verify(root):
    """Return {'issues': list[str], 'evidence': dict}; caller adds its case outcome."""
    root = Path(root)
    text = _read(root / 'client1-launch.log')
    issues, evidence = [], {'screenshots': SHOTS, 'trace_paths': {}, 'motion': {}, 'packets': {}}
    rows = [dict(t=int(m[1]), event=m[2], vehicle=int(m[3]), driver=int(m[4]),
                 pos=(float(m[5]), float(m[6])), speed=float(m[7]), gear=m[8])
            for m in DRIVE.finditer(text)]
    evidence['driver_markers'] = rows
    if [r['event'] for r in rows] != EVENTS:
        issues.append('Missing ordered diagnostics driving, closure and acknowledged stop markers')
    for name in SHOTS:
        if not (root / 'client1/Screenshots' / name).is_file():
            issues.append('Missing diagnostics driving screenshot: ' + name)
    if len(rows) != len(EVENTS) or [r['event'] for r in rows] != EVENTS:
        return {'issues': issues, 'evidence': evidence}
    stages = {r['event']: r for r in rows}
    vehicle, driver = rows[0]['vehicle'], rows[0]['driver']
    if (driver < 0 or any(r['vehicle'] != vehicle or r['driver'] != driver for r in rows)
            or any(a['t'] > b['t'] for a, b in zip(rows, rows[1:]))
            or any(not math.isfinite(n) for r in rows for n in (*r['pos'], r['speed']))):
        issues.append('Inconsistent native diagnostics driver, vehicle or timestamp observations')
    legs = [('forward', 'closed', 'forward'), ('reverse', 'forward-stopped', 'reverse')]
    for leg, start, end in legs:
        a, b = stages[start], stages[end]
        distance = math.dist(a['pos'], b['pos'])
        evidence['motion'][leg] = {'distance': distance, 'speed': b['speed'], 'gear': b['gear']}
        if distance < 2 or abs(b['speed']) < 1 or (b['gear'] == 'R') != (leg == 'reverse'):
            issues.append('Missing native ' + leg + ' displacement and transmission evidence')
    if any(abs(stages[name]['speed']) > .1 for name in ('forward-stopped', 'reverse-stopped', 'complete')):
        issues.append('Diagnostics driving did not brake and remain stopped')
    traces = {}
    for side in ('client', 'server'):
        path = root / 'client1/Logs/PZToolkitVehicleTrace' / side / 'vehicle-sync.log'
        evidence['trace_paths'][side] = str(path)
        recorded = re.findall(re.escape(MARKER + 'DRIVE_PATH ' + side + '=') + r'([^\r\n]+)', text)
        if recorded != [str(path)]:
            issues.append('Incorrect isolated driving ' + side + ' trace path')
        trace = _read(path)
        if not trace:
            issues.append('Missing real driving ' + side + ' trace file')
        sessions = [(int(t), state) for t, state in re.findall(
            r'^\[VEHICLE_SYNC\] t=(\d+) event=session state=(active|off)\s*$', trace, re.M)
                    if stages['begin']['t'] <= int(t) <= stages['complete']['t']]
        if ([state for _, state in sessions] != ['active', 'off']
                or sessions and not (sessions[0][0] <= stages['active']['t']
                                     and stages['reopen-active']['t'] <= sessions[-1][0] <= stages['off']['t'])
                or not trace.rstrip().endswith('event=session state=off')):
            issues.append('Missing acknowledged driving ' + side + ' recording start/stop')
        parsed = []
        for m in TRACE.finditer(trace):
            time = int(m[1])
            if not (stages['active']['t'] <= time <= stages['off']['t']):
                continue
            if m[2] != side or int(m[4]) != vehicle or int(m[6]) != driver:
                continue
            sample = PACKET.search(m[12])
            parsed.append(dict(t=time, event=m[3], local=int(m[5]), owner=int(m[7]), auth=m[8],
                               pos=(float(m[9]), float(m[10])), detail=m[12],
                               sample=(float(sample[1]), float(sample[2])) if sample else None))
        traces[side] = parsed
        evidence['packets'][side] = {'events': sorted({r['event'] for r in parsed})}
        if not any(r['event'] == 'state' for r in parsed):
            issues.append('Missing occupied driving ' + side + ' state observations')
    for leg, start, end in legs:
        low, high = stages[start]['t'], stages[end]['t']
        sends = [r for r in traces['client'] if r['event'] == 'send' and r['sample']
                 and r['owner'] == driver and r['local'] == driver and low <= r['t'] <= high]
        receives = [r for r in traces['server'] if r['event'] == 'receiveServer' and r['sample']
                    and r['owner'] == driver and 'allowed=true' in r['detail'].split()
                    and low <= r['t'] <= high]
        spans = {side: _span([r['sample'] for r in packets])
                 for side, packets in [('client', sends), ('server', receives)]}
        pairs = [(sent, got) for sent in sends for got in receives
                 if abs(sent['t'] - got['t']) <= 2500 and math.dist(sent['sample'], got['sample']) <= 3]
        evidence['packets'][leg] = {'sample_spans': spans, 'correlated': bool(pairs),
                                   'client': sends, 'server': receives}
        if not pairs or any(span < 1 for span in spans.values()):
            issues.append('Missing moving, authorized and correlated ' + leg + ' client/server physics packets')
    return {'issues': issues, 'evidence': evidence}
