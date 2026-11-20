"""R06 ordinary floor book identity, pose, inaccessible origin and independent tail."""
from pathlib import Path
import math
import shutil

from .. import receipts
from .razor_restoration import MODS, audit_bridge

SUITE = 'floor-book'
PREFIX = '[FLOOR_BOOK] '
CASES = ('return-success', 'out-of-range')


def definitions():
    return {SUITE: dict(status='ready', clients=1, default_mods=list(MODS), cases=[
        dict(id=case, producer='fixture', capability='effect', kinds=['sp', 'mp'],
             modes=['toolkit'], languages=['EN']) for case in CASES])}


def validate(selection):
    options = selection.get('options', {})
    cases = selection.get('cases')
    if (type(cases) is not list or not cases or cases != [case for case in CASES if case in cases]
            or selection.get('kind') not in ('sp', 'mp') or selection.get('mode') != 'toolkit'
            or selection.get('clients') != 1 or type(selection.get('clients')) is not int
            or selection.get('languages') != ['EN'] or selection.get('mods') != MODS
            or options.get('world_template') or type(options.get('queue_editor_enabled', True)) is not bool
            or selection.get('kind') == 'mp' and options.get('mp_host') is not True):
        raise ValueError('Floor book requires fresh selected pack minus P4, ordered SP/menu Host cases and a boolean editor setting')


def sources(project, selection):
    root = Path(project) / 'tests/native_queue'
    return [*sorted((root / SUITE).rglob('*.lua')), *sorted((root / 'startup').rglob('*.lua')),
            root / 'health/shared/QueueHealthEvents.lua', root / 'support/QueuePreflight.lua',
            root / 'support/QueueEnergyPlacement.lua', Path(__file__), Path(receipts.__file__),
            Path(project) / 'tests/test_queue_floor_book.py', Path(__file__).with_name('razor_restoration.py'),
            Path(__file__).with_name('tv_controls.py')]


def stage(project, output, game, jdk, selection, locations, runtime):
    validate(selection)
    audit_bridge(locations)
    root = Path(project) / 'tests/native_queue'
    for role in runtime['roles'].values():
        lua = Path(role['cache']) / 'mods/ActionQueueTest/42/media/lua'
        for relative in ['startup/client/ZZStartup.lua', 'startup/server/ZZStartupServer.lua',
                         'health/shared/QueueHealthEvents.lua']:
            source = root / relative
            shutil.copy2(source, lua / source.parent.name / source.name)
    runtime.setdefault('fixture', {}).update(server_ready='[STARTUP_TEST] SERVER_READY',
        failure_markers=['[QUEUE_TEST] FAIL floor-book'], sandbox={'Zombies': 6, 'MinutesPerPage': 2.0})


def complete(selection, role, text):
    try:
        return role == 'client1' and receipts.records(text, PREFIX, 'COMPLETE') == [dict(case=case) for case in selection['cases']]
    except (ValueError, TypeError):
        return False


def finite(value):
    return type(value) in (int, float) and math.isfinite(value)


def snapshot_errors(row, ids, stage, authority=None):
    errors = []
    try:
        if row['case'] != ids['case'] or type(row['actor']) is not int or row['actor'] != ids['actor']:
            raise ValueError('exact actor/case differs')
        if authority is not None and row.get('authority') is not authority:
            raise ValueError('authority role differs')
        baseline = ids['baseline']
        if row['primary'] != baseline['primary'] or row['secondary'] != baseline['secondary']:
            raise ValueError('unrelated hands changed')
        if set(row['items']) != {'front', 'decoy', 'tail'}:
            raise ValueError('item namespace differs')
        for name, item in row['items'].items():
            spec = ids['items'][name]
            base = baseline['items'][name]
            if type(item['id']) is not int or item['id'] != spec['id'] or item['type'] != spec['type']:
                raise ValueError('exact item identity differs: ' + name)
            if any(item[key] != base[key] or type(item[key]) is not type(base[key])
                   for key in ('condition', 'favorite', 'count', 'total')):
                raise ValueError('item state changed: ' + name)
            if type(item['root']) is not bool:
                raise ValueError('nonboolean ownership')
            pose = item['pose']
            world = name == 'decoy' or name == 'front' and (stage == 'baseline' or stage == 'final' and ids['case'] == 'return-success')
            if item['root'] is world or world and pose != base['pose'] or not world and pose is not False:
                raise ValueError('floor identity/pose or inventory location differs: ' + name)
            if name == 'decoy':
                if item != base:
                    raise ValueError('same-type decoy changed')
            else:
                expected = spec['initial'] if stage in ('baseline', 'borrowed') else spec['total']
                if type(item['pages']) is not int or type(item['characterPages']) is not int:
                    raise ValueError('invalid page evidence')
                # The positive-progress observation may already have earned pages.
                if stage == 'borrowed':
                    if not spec['initial'] <= item['pages'] < spec['total'] or item['characterPages'] != item['pages']:
                        raise ValueError('borrowed book progress differs')
                elif item['pages'] != expected or item['characterPages'] != expected:
                    raise ValueError('reader did not finish exact book')
        position = row['position']
        if set(position) != {'x', 'y', 'z'} or not all(finite(value) for value in position.values()):
            raise ValueError('invalid actor position')
        if stage == 'final' and ids['case'] == 'out-of-range':
            origin = ids['placement']
            if position['z'] != origin['z'] or max(abs(position[key] - origin[key] - .5) for key in ('x', 'y')) < 4:
                raise ValueError('origin remained reachable')
    except (KeyError, TypeError, ValueError) as error:
        errors.append(str(error))
    return errors


def case_errors(row, ids, authority, selection, diagnostics=None):
    errors = []
    try:
        if row['case'] != ids['case'] or row['ids'] != ids or row['server'] != authority:
            raise ValueError('prepared/authority receipt differs from published result')
        owned = ids['items']
        if set(owned) != {'front', 'decoy', 'tail'} or len({spec['id'] for spec in owned.values()}) != len(owned):
            raise ValueError('exact distinct input namespace missing')
        for name, spec in owned.items():
            if type(spec['id']) is not int or spec['type'] != ('Base.BookCooking1' if name == 'tail' else 'Base.BookCarpentry1'):
                raise ValueError('ordinary floor book types differ')
            if type(spec['total']) is not int or type(spec['initial']) is not int or spec['initial'] != (0 if name == 'decoy' else spec['total'] - 2):
                raise ValueError('native page baseline differs')
        for name in ('front', 'decoy'):
            pose = ids['baseline']['items'][name]['pose']
            if (set(pose) != {'x', 'y', 'z', 'offX', 'offY', 'offZ', 'rx', 'ry', 'rz', 'extended', 'ignoreRemove'}
                    or not all(finite(value) for key, value in pose.items() if key not in ('extended', 'ignoreRemove'))
                    or type(pose['extended']) is not bool or type(pose['ignoreRemove']) is not bool
                    or any(pose[key] != ids['placement'][key] for key in ('x', 'y', 'z'))):
                raise ValueError('initial exact floor pose missing')
        front = ids['baseline']['items']['front']; decoy = ids['baseline']['items']['decoy']
        if (front['pose'] == decoy['pose'] or front['favorite'] is not False
                or front['pose']['extended'] is not True or front['pose']['ignoreRemove'] is not False
                or decoy['pose']['extended'] is not False or decoy['pose']['ignoreRemove'] is not True
                or ids['case'] == 'return-success' and (front['pose']['rx'] != 23 or front['pose']['ry'] != 17 or front['pose']['offX'] != 0)):
            raise ValueError('floor decoy or favorite confounded native return')
        ev = row['evidence']
        if ev['producer'] != 'ISInventoryPaneContextMenu.readItem' or ev['queueIdle'] is not True or ev['callbacksUntouched'] is not True:
            raise ValueError('native producer or idle/callback boundary missing')
        errors += snapshot_errors(ids['baseline'], ids, 'baseline')
        errors += snapshot_errors(ev['before'], ids, 'baseline')
        errors += snapshot_errors(ev['borrowed']['snapshot'], ids, 'borrowed')
        errors += snapshot_errors(row['client'], ids, 'final', selection['kind'] == 'sp')
        errors += snapshot_errors(authority, ids, 'final', True)
        borrowed_authority = authority['borrowedAuthority']
        if borrowed_authority['authority'] is not True or not finite(borrowed_authority['at']):
            raise ValueError('authority pickup observation missing')
        errors += snapshot_errors(borrowed_authority['snapshot'], ids, 'borrowed')
        if ev['after'] != row['client']:
            raise ValueError('client final receipt changed')
        actions = ev['actions']
        refs = [action['ref'] for action in actions]
        if len(set(refs)) != len(refs):
            raise ValueError('duplicated native action receipt')
        roles = {}
        for action in actions:
            if action['role'] != 'command':
                if action['role'] in roles: raise ValueError('duplicated paid native role')
                roles[action['role']] = action
        required = {'pickup', 'front', 'tail'} | ({'walk'} if ids['case'] == 'out-of-range' else {'returned'})
        if not required <= roles.keys() or set(roles) - required - ({'returned'} if ids['case'] == 'out-of-range' else set()):
            raise ValueError('native action topology differs')
        for name in ('front', 'tail'):
            action = roles[name]
            if action['type'] != 'ISReadABook' or action['itemId'] != owned[name]['id'] or any(action[key] is not True for key in ('allocated', 'started', 'progress')):
                raise ValueError('native reader progress absent')
        if roles['pickup']['type'] != 'ISInventoryTransferAction' or roles['pickup']['itemId'] != owned['front']['id']:
            raise ValueError('native exact floor pickup absent')
        if any(type(action['token']) is not int or action['token'] <= 0 for action in actions):
            raise ValueError('opaque operation identity missing')
        if roles['tail']['token'] == roles['front']['token'] or ev['frontRef'] != roles['front']['ref'] or ev['tailRef'] != roles['tail']['ref']:
            raise ValueError('reader tail lost independence')
        boundary = ev['tailBoundary']
        before_tail = boundary['snapshot']['items']['front']
        final_front = row['client']['items']['front']
        if before_tail != final_front:
            # Stock SP perform may allocate the next Java action before the
            # same invocation calls complete. Check first observed execution.
            if ids['case'] != 'return-success' or before_tail != dict(final_front, root=True, pose=False):
                raise ValueError('independent tail lost exact front-book settlement')
            returned = roles['returned']; tail = roles['tail']
            physical = [value for value in diagnostics or []
                if value.get('case') == ids['case'] and value.get('role') == 'returned'
                and value.get('boundary') == 'finish' and value.get('phase') == 'complete'
                and value.get('succeeded') is True and value.get('ref') == returned['ref']
                and value.get('nativeRef') == returned['native'] and value.get('itemId') == owned['front']['id']
                and value.get('rootPresent') is False and value.get('worldPresent') is True
                and all(value.get(key) is True for key in ('actorSame', 'queueSame', 'sourceSame', 'destinationSame'))]
            completed = [value for value in returned.get('events', [])
                if value.get('boundary') == 'finish' and value.get('phase') == 'complete' and value.get('succeeded') is True]
            if (len(physical) != 1 or len(completed) != 1
                    or not all(finite(value) for value in (physical[0].get('at'), completed[0].get('at'), tail.get('startedAt')))
                    or not physical[0]['at'] <= completed[0]['at'] <= tail['startedAt']):
                raise ValueError('first observed native tail execution preceded exact physical floor placement')
        if boundary['snapshot']['items']['decoy'] != decoy:
            raise ValueError('tail boundary changed decoy')
        if ids['case'] == 'out-of-range':
            if 'returned' in roles and any(roles['returned'].get(key) is True for key in ('allocated', 'started', 'progress')):
                raise ValueError('unreachable origin admitted paid native return')
            walk = ev['walk']
            if walk['source'] != 'ISWalkToTimedAction:new/addAfter' or walk['after'] != roles['front']['ref'] or walk['ref'] != roles['walk']['ref'] or walk['duration'] != -1 or roles['walk']['started'] is not True:
                raise ValueError('paid native out-of-range walk missing')
            if not roles['front']['startedAt'] <= roles['walk']['startedAt'] <= roles['tail']['startedAt']:
                raise ValueError('walk/reader native order differs')
            debts = ev['debts']
            if debts and (len(debts) != 1 or debts[0]['itemId'] != owned['front']['id'] or debts[0]['state'] != 'blocked'):
                raise ValueError('retained floor book reported foreign or malformed debt')
        else:
            returned = roles['returned']
            if (returned['type'] != 'PZSurvivorToolkitReturnFloorBook' or returned['itemId'] != owned['front']['id']
                    or not finite(returned.get('duration')) or returned['duration'] <= 0
                    or returned['allocated'] is not True or not isinstance(returned.get('native'), str)
                    or not any(event.get('boundary') == 'finish' and event.get('succeeded') is True for event in returned.get('events', []))):
                raise ValueError('paid native floor placement missing')
            if ev['debts'] != [] or 'walk' in ev:
                raise ValueError('successful return created debt or unrequested walk')
        enabled = selection.get('options', {}).get('queue_editor_enabled', True)
        edits = ev['editor']
        if (not edits or edits[0]['boundary'] != 'before-producer' or edits[-1]['boundary'] != 'after-completion'
                or not any(value['boundary'] == 'native-admission' for value in edits)
                or any(value['option'] is not enabled or value['setting'] is not enabled for value in edits)):
            raise ValueError('editor setting boundary evidence differs')
    except (KeyError, TypeError, ValueError) as error:
        errors.append(str(error))
    return errors


def verify(root, selection, catalog):
    issues = []
    try:
        client = (Path(root) / 'client1-launch.log').read_text(errors='replace')
        authority = (Path(root) / ('server-launch.log' if selection['kind'] == 'mp' else 'client1-launch.log')).read_text(errors='replace')
        prepared = receipts.records(authority, PREFIX, 'PREPARED')
        verified = receipts.records(authority, PREFIX, 'VERIFIED')
        rows = receipts.records(client, PREFIX, 'CASE')
        if not complete(selection, 'client1', client) or any([value['case'] for value in values] != selection['cases'] for values in (prepared, verified, rows)):
            raise ValueError('missing/duplicated/reordered native case receipts')
        if selection['kind'] == 'mp' and (receipts.records(client, PREFIX, 'PREPARED') or receipts.records(client, PREFIX, 'VERIFIED')):
            raise ValueError('client asserted authority evidence')
        diagnostics = receipts.records(client, PREFIX, 'DIAGNOSTIC')
        for row, ids, server in zip(rows, prepared, verified):
            issues += [ids['case'] + ': ' + issue for issue in case_errors(row, ids, server, selection, diagnostics)]
    except (OSError, KeyError, TypeError, ValueError) as error:
        issues.append(str(error))
    return dict(issues=issues, outcomes=[dict(actor='client1', case=case, status='failed' if issues else 'passed', reason='; '.join(issues)) for case in selection['cases']])
