"""Correlate a disposable SP pickup's native streaming, render and lighting evidence."""
import json
import re
from pathlib import Path

MARKER = '[VEHICLE_LIGHTS] '
VIEWS = ('removed-side', 'retained-side', 'beam')


def verify_reload(root, text):
    root = Path(root)
    issues, captures = [], []
    observations = []
    for line in text.splitlines():
        if MARKER not in line:
            continue
        label, separator, payload = line.split(MARKER, 1)[1].partition(' probe=')
        if separator and label.split()[0] in ('PICKUP_BASELINE', 'PICKUP_STREAM', 'PICKUP_VIEW'):
            observations.append((label, payload))
    expected = ['before', *['before-' + view for view in VIEWS], 'depart', 'away', 'return',
                *['after-' + view for view in VIEWS]]
    stages = []
    sql = None
    for label, payload in observations:
        try:
            row = json.loads(payload)
            fields = dict(re.findall(r'(\w+)=([^ ]+)', label))
            identifier = int(fields['sql'])
            if sql is None:
                sql = identifier
            if identifier != sql or row['sql'] != sql or sql < 0:
                raise ValueError('persistent pickup ID changed')
            if label.startswith('PICKUP_STREAM away '):
                stages.append('away')
                if (not all(row.get(key) is True for key in ('unloaded', 'squareAbsent', 'chunkAbsent',
                                                              'cellAbsent', 'witnessedUnload'))
                        or row.get('dbLoaded') is not False):
                    raise ValueError('original pickup or chunk remained loaded')
                continue
            stage = row['stage']
            stages.append(stage)
            returning = stage == 'return' or stage.startswith('after-')
            if (row['identity'] is not True or row['dbLoaded'] is not True
                    or row['witnessedUnload'] is not returning or row['sameInstance'] is not (not returning)):
                raise ValueError('missing the original or freshly reloaded vehicle')
            if stage == 'before' and (not row['geometryReady'] or not row['lampsReady']):
                raise ValueError('initial pickup models or headlights were not ready for comparison')
            if label.startswith('PICKUP_VIEW '):
                ghosts = [part['part'] for part in row['panels'] if part['ghost']]
                if ghosts:
                    issues.append(stage + ' renders uninstalled parts: ' + ', '.join(ghosts))
                elif not row['geometryReady']:
                    issues.append(stage + ' has missing, unsettled or displaced model geometry')
                if not row['lampsReady']:
                    issues.append(stage + ' lacks usable registered headlight cones')
                name = fields['state'] + '-' + fields['view']
                shot = 'vehicle-pickup-reload-' + name + '.png'
                if (name != stage or fields['shot'] != shot or fields['engine'] != 'true'
                        or fields['headlights'] != 'true' or fields['unoccupied'] != 'true'
                        or fields['inspectionLights'] != ('false' if fields['view'] == 'beam' else 'true')
                        or not (root / 'client1/Screenshots' / shot).is_file()):
                    raise ValueError('missing matching screenshot, lighting or vehicle state')
                captures.append(shot)
        except (ValueError, KeyError, TypeError) as error:
            issues.append(f'Invalid pickup observation {label}: {error}')
    if stages != expected or len(captures) != 2 * len(VIEWS):
        issues.append('Missing ordered before, unloaded, reloaded and after observations')
    markers = ('PICKUP_PARTS removed=WindowFrontLeft,DoorFrontLeft retained=WindowFrontRight,DoorFrontRight,EngineDoor open=DoorFrontRight,EngineDoor ',
               f'PICKUP_RELOADED sql={sql} engine=true headlights=true unoccupied=true logical=true',
               f'PICKUP_SCENARIO_RECORDED sql={sql} verdict=external-verifier before=true after=true',
               'RESTORED queueDrained=true settings=true ownedVehicleRemoved=true position=true', 'COMPLETE pickup-reload')
    if any(text.count(MARKER + marker) != 1 for marker in markers) or MARKER + 'FAIL ' in text:
        issues.append('Missing pickup panel setup, persistence or fixture cleanup')
    return {'issues': issues, 'outcomes': [{'actor': 'client1', 'case': 'pickup-reload',
            'status': 'failed' if issues else 'captured', 'reason': '; '.join(issues)}],
            'evidence': {'sql': sql, 'stages': stages, 'screenshots': captures,
                         'limits': ['Review the matched inspection views and the road lit only by the headlights.']}}
