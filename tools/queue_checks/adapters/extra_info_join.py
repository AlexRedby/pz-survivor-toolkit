"""Disposable two-client Host witness for ordinary ExtraInfo join delivery."""
from pathlib import Path
import json
import os
import re
import shutil
import zipfile
from .. import preparation_process

MODS = ['ZombieBuddy', 'PZToolkitJavaPatches']


def definitions():
    return {'extra-info-join': {'status': 'ready', 'clients': 2, 'default_mods': MODS,
            'cases': [{'id': 'ordinary-join', 'producer': 'fixture', 'capability': 'effect',
                       'kinds': ['mp'], 'languages': ['EN', 'RU'], 'modes': ['native']}]}}


def validate(selection):
    if (selection.get('cases') != ['ordinary-join'] or selection.get('kind') != 'mp'
            or selection.get('mode') != 'native' or selection.get('clients') != 2
            or selection.get('languages') != ['EN', 'RU']
            or not set(MODS) <= set(selection.get('mods', []))
            or selection.get('options', {}).get('mp_host') is not True
            or selection.get('options', {}).get('world_template')):
        raise ValueError('ExtraInfo join requires a fresh two-client native Host with ZombieBuddy and Java Patches')


def sources(project, selection):
    root = Path(project) / 'tests/native_queue'
    return sorted(path for path in (root / 'extra-info-join').rglob('*') if path.suffix in ('.java', '.lua')) + [
        root / 'startup/client/ZZStartup.lua', root / 'startup/server/ZZStartupServer.lua',
        root / 'health/shared/QueueHealthEvents.lua']


def stage(project, output, game, jdk, selection, locations, runtime):
    validate(selection)
    root = Path(project) / 'tests/native_queue'
    classes = Path(output) / 'extra-info-join/classes'
    classes.mkdir(parents=True)
    classpath = os.pathsep.join(str(Path(game) / name) for name in ('projectzomboid.jar', 'ZombieBuddy.jar'))
    preparation_process.run([str(Path(jdk) / 'bin/javac'), '--release', '25', '-cp',
        classpath, '-d', str(classes), str(root / 'extra-info-join/java/Main.java')],
        check=True, capture_output=True, text=True, timeout=60)
    jar = classes.parent / 'ExtraInfoJoinFixture.jar'
    with zipfile.ZipFile(jar, 'x', zipfile.ZIP_DEFLATED) as archive:
        for path in sorted((classes / 'net/alexredby/extrainfojoinfixture').glob('*.class')):
            archive.write(path, path.relative_to(classes).as_posix())
    runtime.setdefault('fixture', {}).update(mods=['ExtraInfoJoinFixture'], server_ready='[STARTUP_TEST] SERVER_READY')
    for role in runtime['roles'].values():
        cache = Path(role['cache'])
        (cache / 'extra-info-join-stand.txt').write_text('disposable-extra-info-join\n')
        lua = cache / 'mods/ActionQueueTest/42/media/lua'
        for side in ('client', 'server'):
            (lua / side).mkdir(parents=True, exist_ok=True)
            shutil.copytree(root / 'extra-info-join' / side, lua / side, dirs_exist_ok=True)
            name = 'ZZStartup.lua' if side == 'client' else 'ZZStartupServer.lua'
            shutil.copy2(root / 'startup' / side / name, lua / side / name)
        (lua / 'shared').mkdir(parents=True, exist_ok=True)
        shutil.copy2(root / 'health/shared/QueueHealthEvents.lua', lua / 'shared/QueueHealthEvents.lua')
        mod = cache / 'mods/ExtraInfoJoinFixture/42'
        (mod / 'media/java').mkdir(parents=True)
        (mod / 'mod.info').write_text('name=Disposable ExtraInfo join witness\nid=ExtraInfoJoinFixture\n'
            'versionMin=42.22\nrequire=\\ZombieBuddy\njavaPkgName=net.alexredby.extrainfojoinfixture\n'
            'javaJarFile=media/java/ExtraInfoJoinFixture.jar\n')
        shutil.copy2(jar, mod / 'media/java/ExtraInfoJoinFixture.jar')


def complete(selection, role, text):
    return role.startswith('client') and text.count('[EXTRA_INFO_JOIN] COMPLETE case=ordinary-join') == 1


def _json(text, marker):
    rows = re.findall(re.escape('[EXTRA_INFO_JOIN] ' + marker + ' ') + r'([^\r\n]+)', text)
    if len(rows) != 1:
        raise ValueError('Missing or duplicate ' + marker)
    return json.loads(rows[0])


def _players(players):
    if not isinstance(players, dict) or set(players) != {'client1', 'client2'}:
        raise ValueError('Missing or foreign join actor')
    for name, row in players.items():
        if (not isinstance(row, dict) or set(row) != {'name', 'id', 'role', 'endurance', 'ammo'}
                or row['name'] != name or type(row['id']) is not int or row['id'] < 0
                or row['role'] != 'queue_join_' + name
                or row['endurance'] is not (name == 'client1') or row['ammo'] is not (name == 'client2')):
            raise ValueError('Native join identity or nondefault flags differ')
    if players['client1']['id'] == players['client2']['id']:
        raise ValueError('Join actor identities overlap')
    return players


def _events(text):
    rows = []
    for match in re.finditer(r'\[EXTRA_INFO_JOIN\] EVENT ([^\r\n]+)', text):
        fields = dict(piece.split('=', 1) for piece in match[1].split())
        fields['seq'], fields['id'] = int(fields['seq']), int(fields['id'])
        rows.append(fields)
    if not rows or [row['seq'] for row in rows] != list(range(1, len(rows) + 1)):
        raise ValueError('Join packet sequence is missing, duplicated or out of order')
    return rows


def _native_snapshot(rows, expected):
    own_rows = [row for row in rows if row['id'] == expected['id']]
    events = {}
    for event in ('CONNECTED', 'EXTRA_PARSED', 'EXTRA_VALIDATED', 'EXTRA_APPLIED'):
        matches = [row for row in own_rows if row['event'] == event]
        if len(matches) != 1:
            raise ValueError('Missing or duplicate native ' + event + ' for ' + expected['name'])
        events[event] = matches[0]
    connected = events['CONNECTED']
    if connected.get('registered') != 'true' or connected['name'] != expected['name']:
        raise ValueError('ConnectedPacket did not register the expected native actor')
    if [row['seq'] for row in events.values()] != sorted(row['seq'] for row in events.values()):
        raise ValueError('ExtraInfo preceded registered ConnectedPacket for ' + expected['name'])
    for event in ('EXTRA_PARSED', 'EXTRA_VALIDATED', 'EXTRA_APPLIED'):
        row = events[event]
        if row.get('forced') != 'true' or row['name'] != expected['name']:
            raise ValueError('Join snapshot was not forced for the expected actor')
        for field in ('role', 'endurance', 'ammo'):
            value = str(expected[field]).lower()
            if row.get(field) != value:
                raise ValueError('Native ExtraInfo payload differs: ' + expected['name'] + ' ' + field)
            if event == 'EXTRA_APPLIED' and row.get('actual' + field.capitalize()) != value:
                raise ValueError('Native applied state differs: ' + expected['name'] + ' ' + field)
    if events['EXTRA_VALIDATED'].get('consistent') != 'true':
        raise ValueError('Native join snapshot was rejected')


def verify(root, selection, catalog):
    issues, observations, events = [], {}, {}
    try:
        root = Path(root)
        server = (root / 'server-launch.log').read_text(errors='replace')
        players = _players(_json(server, 'AUTHORITY')['players'])
        seeds = [row for row in _events(server) if row['event'] == 'SEEDED']
        if len(seeds) != 2 or {row['name'] for row in seeds} != set(players):
            raise ValueError('Missing, duplicate or foreign pre-join seeding')
        for row in seeds:
            expected = players[row['name']]
            if (row['id'] != expected['id'] or row.get('role') != str(expected['role'])
                    or row['endurance'] != str(expected['endurance']).lower()
                    or row['ammo'] != str(expected['ammo']).lower()):
                raise ValueError('Pre-join authority seed differs')
        for actor in ('client1', 'client2'):
            text = (root / (actor + '-launch.log')).read_text(errors='replace')
            observation = _json(text, 'OBSERVED')
            if observation != {'actor': actor, 'players': players} or not complete(selection, actor, text):
                raise ValueError(actor + ': joined replicas differ from authoritative actors')
            observations[actor] = observation
            rows = _events(text)
            events[actor] = rows
            if any(row['event'] == 'SEEDED' or row.get('resolved') == 'false' or row.get('consistent') == 'false' for row in rows):
                raise ValueError(actor + ': unresolved, rejected or locally seeded join packet')
            for expected in players.values():
                _native_snapshot(rows, expected)
            if '[QUEUE_TEST] FAIL ' in text:
                raise ValueError(actor + ': native fixture failed')
        if '[QUEUE_TEST] FAIL ' in server:
            raise ValueError('Native authority fixture failed')
    except (OSError, ValueError, KeyError, TypeError) as error:
        issues.append(str(error))
    return {'issues': issues, 'outcomes': [{'actor': actor, 'case': 'ordinary-join',
            'status': 'failed' if issues else 'passed', 'reason': '; '.join(issues),
            'outcome': observations.get(actor)} for actor in ('client1', 'client2')],
            'evidence': {'packet_events': events, 'limits': [
                'Disposable actors receive a fresh native role with only their tested power; flags are seeded before join only.']}}
