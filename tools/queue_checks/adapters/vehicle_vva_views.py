"""Correlate native driver actions with independent remote VVA render tracks."""
from pathlib import Path
import math
import re

MARKER = '[VEHICLE_DIAGNOSTICS] '
ACTIONS = [('DoorFrontLeft', 'true'), ('DoorFrontLeft', 'false'),
           ('EngineDoor', 'true'), ('EngineDoor', 'false')]


def _rows(text, kind):
    return [dict(re.findall(r'(\w+)=([^ ]+)', line)) for line in
            re.findall(re.escape(MARKER + kind + ' ') + r'([^\r\n]+)', text)]


def _geometry(text):
    values = {}
    counters = {}
    for item in text.split(';'):
        if '=' in item:
            key, value = item.split('=', 1)
            counters[key] = int(value)
            continue
        key, valid, scale, size = item.split(':')
        dimensions = None if size == 'unavailable' else tuple(float(value) for value in size.split(','))
        scale = float(scale)
        finite_bounds = dimensions is None or (
            len(dimensions) == 3 and all(math.isfinite(x) for x in dimensions)
            and sum(x*x for x in dimensions) > 1e-6)
        if valid != 'true' or not finite_bounds or not math.isfinite(scale) or scale <= 0 or key in values:
            raise ValueError('invalid native model geometry')
        values[key] = (scale, dimensions)
    if ('body' not in values or counters.get('wheels') != 4 or counters.get('windows', 0) < 1
            or len([key for key in values if key.startswith('Tire')]) != 4
            or 'Windshield' not in values):
        raise ValueError('body, wheels or windshield missing')
    return values, counters


def verify_views(root, *, reload=True):
    """Return issues/evidence; missing remote animation does not discard other views.

    This is composed by the diagnostics Host adapter, not an independently
    launchable suite. ``reload=False`` only verifies the pre-departure stage.
    """
    root = Path(root)
    logs = {role: (root / f'{role}-launch.log').read_text(errors='replace')
            if (root / f'{role}-launch.log').is_file() else ''
            for role in ('client1', 'client2', 'server')}
    issues = []
    ready = _rows(logs['server'], 'VVA_READY')
    vehicle = ready[0].get('id') if len(ready) == 1 else None
    if (vehicle is None or ready[0].get('driver') == ready[0].get('peer')
            or ready[0].get('model') != 'VVA_Vehicles_Pickup'):
        issues.append('Missing exact VVA pickup and distinct Host driver/observer authority')
    authority = _rows(logs['server'], 'VVA_AUTHORITY')
    actions = _rows(logs['client1'], 'VVA_ACTION')
    remote = _rows(logs['client2'], 'VVA_REMOTE')
    for name, rows in (('authority', authority), ('native driver actions', actions), ('remote observations', remote)):
        expected = [(str(i), part, opened) for i, (part, opened) in enumerate(ACTIONS, 1)]
        if ([(r.get('index'), r.get('part'), r.get('open')) for r in rows] != expected
                or any(r.get('id') != vehicle for r in rows)):
            issues.append('Missing ordered VVA ' + name)
    if ready and any(row.get('actor') != ready[0].get('driver') for row in authority):
        issues.append('VVA actions were completed by another authority actor')
    for index, row in enumerate(actions, 1):
        expected = 'ISOpenVehicleDoor' if index % 2 else 'ISCloseVehicleDoor'
        if row.get('native') != expected:
            issues.append('VVA driver did not use the normal native door action')
            break
    samples = _rows(logs['client2'], 'VVA_SAMPLE')
    for index, (part, opened) in enumerate(ACTIONS, 1):
        matching = [r for r in remote if r.get('index') == str(index)]
        observations = [r for r in samples if r.get('index') == str(index) and r.get('id') == vehicle
                        and r.get('part') == part and r.get('playing') == 'true' and r.get('ready') == 'true'
                        and r.get('transition') == 'true']
        try:
            times = {float(r['time']) for r in observations
                     if 0 < float(r['time']) < float(r['duration'])}
            motion = len(times) >= 2 and max(times)-min(times) > .001
        except (KeyError, ValueError):
            motion = False
        if len(matching) != 1 or matching[0].get('motion') != 'true' or not motion:
            issues.append(f'Remote VVA animation did not progress: {part} open={opened}')
        if len(matching) != 1 or matching[0].get('settled') != 'true':
            issues.append(f'Remote VVA model did not settle at the authoritative endpoint: {part} open={opened}')
        shot = f'vehicle-vva-settled-{index}.png'
        if not (root / 'client2/Screenshots' / shot).is_file():
            issues.append('Missing VVA settled observer screenshot: ' + shot)
        if motion and not (root / 'client2/Screenshots' / f'vehicle-vva-animation-{index}.png').is_file():
            issues.append('Missing VVA active observer screenshot')
    stripped = _rows(logs['server'], 'VVA_STRIPPED')
    handoff = _rows(logs['server'], 'VVA_HANDOFF')
    if (len(stripped) != 1 or stripped[0].get('id') != vehicle
            or stripped[0].get('parts') != 'WindowFrontLeft,WindowFrontRight,EngineDoor,DoorFrontLeft,DoorFrontRight'
            or len(handoff) != 1 or handoff[0].get('id') != vehicle or handoff[0].get('driverSeated') != 'false'):
        issues.append('Missing authoritative physical panel removal and unseated handoff')
    for role in ('client1', 'client2'):
        completed = _rows(logs[role], 'VVA_COMPLETE')
        if len(completed) != 1 or completed[0].get('actor') != role or completed[0].get('id') != vehicle:
            issues.append('Missing VVA visual-phase completion for ' + role)
    view_rows = {role: _rows(logs[role], 'VVA_VIEW') for role in ('client1', 'client2')}
    baseline = None
    expected_views = [('client2', state, view) for state in ('before', 'after') for view in ('cabin', 'engine')]
    if reload:
        expected_views += [(role, 'reload', view) for role in ('client1', 'client2') for view in ('cabin', 'engine')]
    for role, state, view in expected_views:
        selected = [r for r in view_rows[role] if r.get('state') == state and r.get('view') == view]
        if len(selected) != 1:
            issues.append(f'Missing unique VVA {state} {view} view from {role}')
            continue
        row = selected[0]
        shot = f'vehicle-vva-{state}-{view}.png'
        try:
            geometry, counters = _geometry(row['geometry'])
            if baseline is None:
                baseline = geometry
            valid = (row.get('id') == vehicle and row.get('actor') == role
                     and row.get('removed') == ('false' if state == 'before' else 'true')
                     and row.get('inspectionLights') == 'true' and float(row['ambient']) >= .5
                     and float(row['daylight']) >= .5 and row.get('shot') == shot
                     and counters.get('panels', -1) == (5 if state == 'before' else 0)
                     and baseline == geometry)
        except (ValueError, KeyError):
            valid = False
        if not valid:
            issues.append(f'Invalid retained VVA mesh geometry, lighting or removed panels: {role} {state} {view}')
        if not (root / role / 'Screenshots' / shot).is_file():
            issues.append('Missing VVA inspection screenshot: ' + role + '/' + shot)
    if any(MARKER + 'FAIL vva' in text for text in logs.values()):
        issues.append('VVA fixture reported an execution failure')
    return {'issues': issues, 'evidence': {'vehicle': vehicle, 'authority': authority, 'remote': remote,
            'views': view_rows, 'limits': [
                'Animation samples read the joining client live native model tracks; fixture never starts an observer animation.',
                'Model and GPU buffer readiness, scale and available mesh bounds cover the body, tires and retained glass; visual inspection covers deformed bones, clipping and interior detail.',
                'Panel removal is an authoritative fixture operation, not a mechanics-uninstall UI test.']}}
