"""An ordinary menu Host client polls one controlled, initially distant refrigerator."""
from pathlib import Path
import shutil
from .. import receipts
from . import fridge_trial

SUITE = 'fridge-sweep'
CASE = 'cooler'
MARKER = '[FRIDGE_SWEEP] '
STEPS = ['armed', 'auto-off', 'on', 'off', 'repair', 'restored']


def definitions():
    return {SUITE: {'status': 'ready', 'clients': 1, 'default_mods': ['NicksTurnOffFridges'],
                    'cases': [{'id': CASE, 'producer': 'fixture', 'capability': 'effect',
                               'kinds': ['mp'], 'languages': ['EN'], 'modes': ['toolkit']}],
                    'limits': ['One disposable Host. Teleported approaches and an empty native cooler.',
                               'Tests container temperature, lamp and overlay state. No food ageing or visual parity claim.']}}


def environment(selection, role, cache):
    return fridge_trial.environment(selection, role)


def validate(selection):
    fridge_trial.environment(selection, 'client1')
    opts = selection['options']
    if (selection['cases'] != [CASE] or selection['kind'] != 'mp' or selection['mode'] != 'toolkit'
            or selection['clients'] != 1 or selection['languages'] != ['EN']
            or 'NicksTurnOffFridges' not in selection['mods'] or opts.get('mp_host') is not True
            or opts.get('world_template') or opts.get('seed_run')):
        raise ValueError('Fridge sweep needs a fresh menu Host with NicksTurnOffFridges')


def sources(project, selection):
    root = Path(project) / 'tests/native_queue'
    return [Path(fridge_trial.__file__), *sorted((root / SUITE).rglob('*.lua')), *sorted((root / 'startup').rglob('*.lua')),
            root / 'health/shared/QueueHealthEvents.lua']


def stage(project, output, game, jdk, selection, locations, runtime):
    validate(selection)
    root = Path(project) / 'tests/native_queue'
    for name, role in runtime['roles'].items():
        role.setdefault('env', {}).update(environment(selection, name, role['cache']))
        lua = Path(role['cache']) / 'mods/ActionQueueTest/42/media/lua'
        for path in ('startup/client/ZZStartup.lua', 'startup/server/ZZStartupServer.lua',
                     'health/shared/QueueHealthEvents.lua'):
            shutil.copy2(root / path, lua / Path(path).parent.name)
    runtime['fixture'] = {'server_ready': '[STARTUP_TEST] SERVER_READY',
                          'failure_markers': [MARKER + 'FAIL '],
                          'sandbox': {'Zombies': 6, 'AllowExteriorGenerator': True}}


def complete(selection, role, text):
    return text.count(MARKER + 'COMPLETE ') == 1


def check(text, role):
    expected = ['STATE'] * 6
    if role == 'client':
        expected.insert(4, 'AWAY')
    else:
        expected.insert(1, 'RECEIVED')
    expected.append('COMPLETE')
    events = [line.partition(MARKER)[2].split(' ', 1)[0] for line in text.splitlines() if MARKER in line]
    if events != expected:
        raise ValueError(role + ' missing or unordered fridge observations')
    done, = receipts.records(text, MARKER, 'COMPLETE')
    token = done['token']
    if not token or done['role'] != role:
        raise ValueError('Invalid completion')
    if role == 'client':
        away, = receipts.records(text, MARKER, 'AWAY')
        if away['role'] != role or away['token'] != token or away['distance'] <= 15 or away['cleared'] is not True:
            raise ValueError('Overlay loss must occur outside the polling window')
    else:
        received, = receipts.records(text, MARKER, 'RECEIVED')
        if (received['role'] != role or received['token'] != token or received['requests'] != 1
                or received['empty'] is not True):
            raise ValueError('Invalid native autoeval receipt')
    rows = receipts.records(text, MARKER, 'STATE')
    if [r['step'] for r in rows] != STEPS or len({r['index'] for r in rows}) != 1:
        raise ValueError('Cooler steps or object identity differ')
    for r in rows:
        step = r['step']
        off = step in ('auto-off', 'off', 'repair')
        temp = r['temperature']
        if (r['role'] != role or r['token'] != token or r['index'] < 0
                or r['sprite'] != 'appliances_refrigeration_01_40'
                or r['empty'] is not True or r['freezer'] != ('freezeroff' if off else 'freezer')
                or r['auto'] is not (step in ('armed', 'auto-off'))
                or r['kind'] != ('fridgeoff' if off else 'fridge') or type(temp) not in (int, float)
                or not (temp == 1 if off else r['powered'] is True and 0 < temp < 1)):
            raise ValueError(role + ' cooler state differs at ' + step)
        if role == 'server':
            if r['requests'] != (0 if step == 'armed' else 1):
                raise ValueError('Missing or premature native autoeval')
        elif (r['suppressed'] is not off or (r['distance'] <= 15 if step == 'armed' else r['distance'] > 2)
              or (off and r['radius'] != 0)
              or (step in ('on', 'restored') and (r['radius'] <= 0 or r['active'] is not True))):
            raise ValueError('Client lamp, overlay or approach differs at ' + step)
    return rows


def verify(root, selection, catalog):
    issues, evidence = [], {}
    try:
        server = (Path(root) / 'server-launch.log').read_text(errors='replace')
        client = (Path(root) / 'client1-launch.log').read_text(errors='replace')
        trial = fridge_trial.verify(root, selection, client, server)
        if trial:
            evidence['fridge_trial'] = trial
        evidence['server'] = check(server, 'server')
        evidence['client'] = check(client, 'client')
        for a, b in zip(evidence['server'], evidence['client']):
            if any(a[k] != b[k] for k in ('token', 'index', 'kind', 'auto', 'temperature')):
                raise ValueError('Client and authority disagree at ' + a['step'])
    except (OSError, KeyError, ValueError, TypeError) as error:
        issues.append(str(error))
    return {'issues': issues, 'evidence': evidence, 'outcomes': [
        {'actor': 'client1', 'case': CASE, 'status': 'failed' if issues else 'passed', 'reason': ', '.join(issues)}]}
