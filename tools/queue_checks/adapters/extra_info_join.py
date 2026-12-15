"""Disposable two-client Host witness for native ConnectedPacket join delivery."""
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
            'versionMin=42.23\nrequire=\\ZombieBuddy\njavaPkgName=net.alexredby.extrainfojoinfixture\n'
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
        if (not isinstance(row, dict) or set(row) != {'name', 'id', 'role', 'endurance', 'ammo', 'god', 'noclip'}
                or row['name'] != name or type(row['id']) is not int or row['id'] < 0
                or row['role'] != 'queue_join_' + name
                or row['endurance'] is not (name == 'client1') or row['ammo'] is not (name == 'client2')
                or row['god'] is not (name == 'client1') or row['noclip'] is not (name == 'client2')):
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


def _native_snapshots(rows, players, actor, writes=()):
    for row in rows:
        expected = players.get(row['name'])
        if not expected or any(row[key] != expected[key] for key in ('id', 'role')):
            raise ValueError(actor + ': ConnectedPacket identity or role differs')
        for field in ('endurance', 'ammo', 'god', 'noclip'):
            if row.get(field) != str(expected[field]).lower():
                raise ValueError(f"{actor}: {row['event']} {row['name']} {field} differs")
    for name in players:
        own = [row for row in rows if row['name'] == name]
        if actor == 'server':
            replies = [row['reply'] for row in own[1:]]
            if (not own or own[0]['event'] != 'SEEDED'
                    or any(row['event'] != 'WRITTEN' for row in own[1:])
                    or sorted(replies) not in (['false', 'true'], ['false', 'false', 'true'])):
                raise ValueError(name + ': expected a seed before local and remote ConnectedPacket writes')
        else:
            expected_events = ['CONNECTED', 'VALIDATED']
            if name != actor and sum(row['name'] == name and row.get('reply') == 'false' for row in writes) == 2:
                expected_events.append('REPLAY')
            if [row['event'] for row in own] != expected_events:
                raise ValueError(f'{actor}: missing, duplicate or out-of-order ConnectedPacket for {name}')
            if (any(row['registered'] != 'true' or row['remote'] != str(name != actor).lower() for row in own)
                    or any(row['consistent'] != 'true' for row in own[1:])):
                raise ValueError(f'{actor}: incorrect native registration or rejected ConnectedPacket for {name}')


def verify(root, selection, catalog):
    issues, observations, events = [], {}, {}
    try:
        root = Path(root)
        server = (root / 'server-launch.log').read_text(errors='replace')
        players = _players(_json(server, 'AUTHORITY')['players'])
        events['server'] = _events(server)
        _native_snapshots(events['server'], players, 'server')
        for actor in ('client1', 'client2'):
            text = (root / (actor + '-launch.log')).read_text(errors='replace')
            observation = _json(text, 'OBSERVED')
            _players(observation['players'])
            if observation != {'actor': actor, 'players': players} or not complete(selection, actor, text):
                raise ValueError(actor + ': joined replicas differ from authoritative actors')
            observations[actor] = observation
            events[actor] = _events(text)
            _native_snapshots(events[actor], players, actor, events['server'])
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
                'Only the disposable server seeds roles, cheats and extra flags before the first native join send.']}}
