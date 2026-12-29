"""Verify the world-device slot race at a single stock authority invocation."""
import json
import os
from pathlib import Path
import re
import shutil
import zipfile

from .. import preparation_process, report
from ..placement import validate as validate_placement

CASE = 'tv-post-encode-replace'
MOD = 'WorldDeviceSlotProbe'
PREFIX = '[ENCODED_WORLD_DEVICE] '
LIMITS = [
    'Isolated menu Host and ordinary native TV volume; only the selected fixture object is replaced.',
    'The observer performs normal object removal and placement at authority handler entry and observes its exit.',
    'This diagnostic does not establish a protocol fix or authorize any additional pending queue edits.',
]


def sources(root):
    return sorted(path for path in (root / 'device-target-loss/encoded').rglob('*') if path.suffix in ('.java', '.lua'))


def stage(root, output, game, jdk, runtime):
    source = root / 'device-target-loss/encoded'
    classes = Path(output) / 'world-device-slot/classes'
    classes.mkdir(parents=True)
    classpath = os.pathsep.join(str(Path(game) / filename) for filename in ('projectzomboid.jar', 'ZombieBuddy.jar'))
    preparation_process.run([str(Path(jdk) / 'bin/javac'), '--release', '25', '-cp', classpath, '-d', str(classes),
                             str(source / 'java/WorldDeviceSlot.java')],
                            check=True, capture_output=True, text=True, timeout=60)
    compiled = sorted(classes.rglob('*.class'))
    if not compiled:
        raise ValueError('World-device slot observer produced no classes')
    jar = classes.parent / (MOD + '.jar')
    with zipfile.ZipFile(jar, 'x', zipfile.ZIP_DEFLATED) as archive:
        for path in compiled:
            archive.write(path, path.relative_to(classes).as_posix())
    runtime['fixture']['mods'].append(MOD)
    for role in runtime['roles'].values():
        mods = Path(role['cache']) / 'mods'
        layer = mods / MOD / '42'
        (layer / 'media/java').mkdir(parents=True)
        (layer / 'mod.info').write_text('name=Disposable world-device slot observer\nid=' + MOD
                                       + '\nversionMin=42.23\nrequire=\\ZombieBuddy\n'
                                       'javaPkgName=org.pzsurvivortoolkit.worlddevicefixture\n'
                                       'javaJarFile=media/java/' + jar.name + '\n')
        shutil.copy2(jar, layer / 'media/java' / jar.name)
        lua = mods / 'ActionQueueTest/42/media/lua'
        (lua / 'client/ZZDeviceTargetLoss.lua').unlink()
        (lua / 'server/ZZDeviceTargetLossServer.lua').unlink()
        for side in ('client', 'server', 'shared'):
            for path in (source / side).glob('*.lua'):
                shutil.copy2(path, lua / side / path.name)


def complete(role, text):
    return role == 'client1' and text.count(PREFIX + 'COMPLETE') == 1


def markers(text, marker):
    return [json.loads(match.group(1)) for match in
            re.finditer(re.escape(PREFIX + marker + ' ') + r'([^\n]+)', text)]


def one(text, marker):
    values = markers(text, marker)
    if len(values) != 1 or not isinstance(values[0], dict):
        raise ValueError('Expected one fixture ' + marker + ' receipt')
    return values[0]


def require(condition, detail):
    if not condition:
        raise ValueError(detail)


def check_receipts(client, authority, mode):
    rows = [r for r in report.events(client) if r.get('suite') == 'device-target-loss' and r.get('event') == 'case']
    require(len(rows) == 1, 'Expected one client case receipt')
    row = rows[0]
    require(row.get('id') == CASE and row.get('kind') == 'mp' and row.get('mode') == mode
            and row.get('actor') == 'client1' and row.get('status') == 'captured'
            and row.get('queueEnabled') is (mode == 'toolkit') and row.get('clientCleanup') is True,
            'Client case identity, queue mode or cleanup differs')
    prepared = one(authority, 'PREPARED')
    spec = prepared['spec']
    origin = spec['origin']
    validate_placement(row.get('clientPlacement'), origin, 'local', centered=True)
    validate_placement(prepared.get('placement'), origin, 'replica', centered=True)
    key, index, pages = spec['key'], spec['index'], spec['bookPages']
    require(prepared == row.get('prepared') and isinstance(key, str)
            and re.fullmatch(r'encoded-world-device:[0-9]+', key) and type(index) is int and index > 0
            and type(spec['bookId']) is int and spec['bookId'] > 0 and type(pages) is int and pages > 2
            and spec['target'] == dict(origin, x=origin['x'] - 1)
            and spec['control'] == dict(origin, x=origin['x'] + 1)
            and spec['generator'] == dict(origin, y=origin['y'] + 1), 'Fixture identity/topology differs')
    require(markers(authority, 'ARMED') == [dict(key=key, swapped=swap) for swap in (False, True)],
            'Expected separate ordered no-swap and match-slot observer arms')
    receipts = [dict(key=key, index=index, sameReceiver=True, swapped=swap, intact=True, originalVolume=.25,
                     replacementVolume=.75 if swap else .125, controlVolume=.5, originalIndex=-1 if swap else index,
                     replacementIndex=index if swap else -1) for swap in (False, True)]
    require(markers(authority, 'RECEIVED') == markers(client, 'CLIENT_RECEIVED') == receipts
            == [row.get('baseline'), row.get('race')], 'Different-object slot reuse was not observed on receiver exit')
    require(one(client, 'CLIENT_EFFECT') == dict(key=key, index=index, replicaVolume=.75, controlVolume=.5,
                                                senderVolume=.75, differentReplica=True, nativeCallbacks=True,
                                                independentBook=True, bookPages=pages),
            'Replacement/untouched TV replication or independent native reading differs')
    require(one(authority, 'CLEANED') == row.get('cleanup') ==
            dict(key=key, devicesRemoved=True, bookRemoved=True, bookPages=pages),
            'Exact fixture cleanup or authoritative independent reading differs')
    require(complete('client1', client), 'Missing unique encoded fixture completion')


def verify(root, selection):
    issues = []
    try:
        client = (Path(root) / 'client1-launch.log').read_text(errors='replace')
        authority = (Path(root) / 'server-launch.log').read_text(errors='replace')
        check_receipts(client, authority, selection['mode'])
    except (OSError, ValueError, TypeError, KeyError) as error:
        issues.append(str(error))
    return dict(issues=issues, outcomes=[dict(actor='client1', case=CASE, status='failed' if issues else 'captured',
        reason='; '.join(issues), outcome=dict(baselineCaptured=not issues, slotReuseObserved=not issues))],
        evidence=dict(limits=LIMITS))
