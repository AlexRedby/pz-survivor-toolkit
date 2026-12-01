"""Qualify stock battery effects and exact borrowed-item settlement before a native tail."""
from math import isclose, isfinite
from pathlib import Path
from .. import placement, receipts

PREFIX = '[VEHICLE_PART_RESTORATION] '


def check_case(seed, authority, evidence, kind, expected_outcome='undamaged-failure'):
    issues = []
    case = seed['case']
    failed = case == 'install-failed-host'
    install = case == 'install-bag' or failed
    part = 'EngineDoor' if failed else 'Battery'
    item_type = 'Base.EngineDoor1' if failed else 'Base.CarBattery1'
    tool_type = 'Base.Wrench' if failed else 'Base.Screwdriver'
    ground = case == 'uninstall-ground'
    nearby = case == 'uninstall-nearby'
    source = 'nearby' if nearby else 'bag'
    if case not in ('uninstall-bag', 'install-bag', 'uninstall-ground', 'uninstall-nearby', 'install-failed-host'):
        issues.append('Unknown native battery case')
    if (ground or nearby) and (seed['toGround'] is not ground or seed['toolSource'] != source):
        issues.append('Wrong ground or nearby tool fixture')
    before, after = seed['baseline'], evidence['after']
    tail = evidence['tailStart']['snapshot']
    body = evidence['body']
    callback = 'uninstallToGround' if ground else 'onInstallPart' if install else 'onUninstallPart'
    native_type = 'PZSTUninstallToGround' if ground else 'ISInstallVehiclePart' if install else 'ISUninstallVehiclePart'
    battery_id, tool_id = seed['batteryId'], seed['toolId']
    if seed['install'] is not install or evidence['producer'] != callback:
        issues.append('Wrong stock battery callback')
    menu = dict(callback=callback, enabled=True, part=part, playerNum=0, pzstCategory=False, pzstKey=False,
                itemId=battery_id if install else False)
    if ground:
        menu.update(pzstCategory='vehicle', pzstKey='uninstallGround')
    if evidence['menu'] != menu:
        issues.append('Exact enabled Mechanics menu option absent')
    placement.validate(seed['placementProof'], seed['placement'], 'replica' if kind == 'mp' else 'local', centered=True)
    placement.validate(evidence['clientPlacement'], seed['placement'], 'local', centered=True)
    if authority != dict(after, authority=True) or evidence['authority'] != authority:
        issues.append('Exact battery/items differ from independent authority readback')
    if not all(evidence[key] is True for key in ('editor', 'noP4', 'bodyProgress', 'tailProgress', 'independentTail')):
        issues.append('Actual native body, editor or independent reader progress absent')
    if (type(evidence['bodyOwner']) is not int or type(evidence['tailOwner']) is not int
            or evidence['bodyOwner'] <= 0 or evidence['tailOwner'] <= 0
            or evidence['bodyOwner'] == evidence['tailOwner'] or body['owner'] != evidence['bodyOwner']):
        issues.append('Native body and independent tail need distinct stable owners')
    work_time = 300 if failed else 100
    nominal = work_time - seed['mechanicsLevel'] * (work_time / 15)
    if failed:
        if (kind != 'mp' or seed['failedAttempt'] is not True or seed['part'] != part
                or seed['workTime'] != 300 or seed['mechanicsLevel'] != 1
                or seed['failurePerks'] != 'Mechanics:3' or seed['basicMechanics'] is not True
                or seed['successChance'] != 50 or seed['damageChance'] != 50
                or type(seed['attempt']) is not int or not 1 <= seed['attempt'] <= 24
                or seed['maxAttempts'] != 24 or evidence['attempt'] != seed['attempt']
                or expected_outcome not in ('installed', 'damaged-failure', 'undamaged-failure')):
            issues.append('Missing bounded real stock hood trial setup')
        if (after['nativeOutcome'] != expected_outcome or after['decidedAttempt'] != seed['attempt']
                or after['successChance'] != 50 or after['damageChance'] != 50):
            issues.append('Stock hood authority outcome or exact trial differs')
        results = evidence['mechanicResults']
        if (not isinstance(results, list) or len(results) != 1 or not isinstance(results[0], dict)
                or type(results[0].get('beforeTail')) is not bool
                or results[0] != dict(attempt=seed['attempt'], playerNum=0,
                                     success=expected_outcome == 'installed',
                                     bodyType=native_type, bodyOwner=evidence['bodyOwner'],
                                     bodyProgress=True, beforeTail=results[0]['beforeTail'])):
            issues.append('Exact stock mechanic completion result is absent or mismatched')
    if (ground or nearby or failed) and evidence['ownerBeforeTail'] != evidence['bodyOwner']:
        issues.append('Native body owner was not established before independent reader submission')
    native_actions = [row for row in evidence['actions'] if row['type'] in (
        'ISInstallVehiclePart', 'ISUninstallVehiclePart', 'PZSTUninstallToGround')]
    if any(row['type'] != native_type for row in native_actions):
        issues.append('Foreign native battery body queued')
    if (len(native_actions) != 1 or not isclose(native_actions[0]['duration'], nominal)
            or native_actions[0]['owner'] != evidence['bodyOwner']
            or native_actions[0]['itemId'] != (battery_id if install else False)):
        issues.append('Selected native battery body or nominal duration differs')
    if (body['type'] != native_type or not isfinite(body['duration']) or body['duration'] <= 1
            or body['vehicleId'] != seed['vehicleId'] or body['part'] != part
            or body['itemId'] != (battery_id if install else False)
            or body['toolId'] != tool_id or body['toolSource'] != 'root' or body['primary'] != tool_id
            or body['secondary'] not in ((False, seed['oldSecondaryId']) if kind == 'mp' else (seed['oldSecondaryId'],))):
        issues.append('Actual native battery body, screwdriver or hand preparation differs')
    if evidence['tailStart']['nativeBodies'] != 1:
        issues.append('Expected one native battery body before the independent tail')
    # The server closes the hood in native complete(). The client can begin its
    # next action before that door packet arrives. Both final readbacks must agree.
    hood_steps = ('ISOpenVehicleDoor', native_type, 'ISCloseVehicleDoor')
    expected_hood = (native_type,) if failed else hood_steps
    if tuple(row['type'] for row in evidence['actions'] if row['type'] in hood_steps) != expected_hood:
        issues.append('The stock hood sequence must bracket the selected part action')
    if before['hoodOpen'] or after['hoodOpen'] or (kind == 'sp' and tail['hoodOpen']):
        issues.append('The native hood did not close')
    for snapshot in (before, tail, after):
        if (snapshot['case'] != seed['case'] or snapshot['vehicleId'] != seed['vehicleId']
                or snapshot['script'] != 'Base.CarNormal' or snapshot['part'] != part
                or snapshot['engine'] or snapshot['driverDoorUnlocked'] is not True or snapshot['bagId'] != seed['bagId']
                or not snapshot['bagWorn'] or snapshot['batteryId'] != battery_id
                or snapshot['batteryTotalCount'] != 1
                or any(snapshot[key] != before[key] for key in ('batteryType', 'batteryCharge'))
                or (not failed or expected_outcome != 'damaged-failure') and snapshot['batteryCondition'] != before['batteryCondition']):
            issues.append('Exact battery, parked car or worn source bag changed')
        if (snapshot['primary'], snapshot['secondary']) != (seed['oldPrimaryId'], seed['oldSecondaryId']):
            issues.append('Original grip not restored before the independent tail')
        if nearby and snapshot['storage'] != seed['storage']:
            issues.append('Exact nearby source container changed')
    if before['batteryType'] != item_type:
        issues.append('Expected exact stock standard-car part item')
    if failed and expected_outcome == 'damaged-failure':
        loss = before['batteryCondition'] - after['batteryCondition']
        if not 5 <= loss <= 9 or tail['batteryCondition'] != after['batteryCondition']:
            issues.append('Stock damaged trial did not retain its exact native damage')
    expected_before = ('bag', False, 1) if install else ('vehicle', battery_id, 0)
    if tuple(before[key] for key in ('batterySource', 'partItemId', 'batteryInventoryCount')) != expected_before:
        issues.append('Battery was not seeded in the exact source location')
    if failed and expected_outcome != 'installed':
        expected_after = ('root', False, 1)
    elif install:
        expected_after = ('vehicle', battery_id, 0)
    elif ground:
        expected_after = ('ground', False, 0)
    else:
        expected_after = ('root', False, 1)
    for snapshot in (tail, after):
        if tuple(snapshot[key] for key in ('batterySource', 'partItemId', 'batteryInventoryCount')) != expected_after:
            issues.append('Exact battery was not installed/removed before the independent tail')
    if ground:
        if before['batteryWorld'] is not False or before['batteryWorldCount'] != 0:
            issues.append('Ground output existed before native uninstall')
        for snapshot in (tail, after):
            world = snapshot['batteryWorld']
            if (not isinstance(world, dict) or set(world) != {'x', 'y', 'z', 'index'}
                    or any(type(world[key]) is not int for key in ('x', 'y', 'z', 'index'))
                    or world['index'] < 0 or snapshot['batteryWorldCount'] != 1
                    or any(world[key] != body['square'][key] for key in ('x', 'y', 'z'))):
                issues.append('Exact removed battery is not once on the owned actor square')
        if tail['batteryWorld'] != after['batteryWorld']:
            issues.append('Exact battery ground identity changed after the independent tail')
    if nearby:
        storage = seed['storage']
        if (not isinstance(storage, dict) or set(storage) != {'x', 'y', 'z', 'index', 'containerIndex', 'type'}
                or any(type(storage[key]) is not int for key in ('x', 'y', 'z', 'index', 'containerIndex'))
                or storage['index'] < 0 or storage['containerIndex'] != 0 or storage['type'] != 'shelves'
                or storage['z'] != seed['placement']['z']
                or max(abs(storage[key] - seed['placement'][key]) for key in ('x', 'y')) > 1):
            issues.append('Nearby tool lacks an exact adjacent external source')
    initial = {row['id']: row for row in before['items']}
    if set(initial) != set(seed['itemIds']) or len(initial) != len(before['items']):
        issues.append('Seed item IDs missing or duplicated')
    for snapshot in (before, tail, after):
        current = {row['id']: row for row in snapshot['items']}
        if set(current) != set(initial) or len(current) != len(snapshot['items']):
            issues.append('Exact screwdriver, grip or reader identities changed')
            continue
        for item_id, old in initial.items():
            row = current[item_id]
            original_source = source if item_id == tool_id else 'root'
            if (row['count'] != 1 or row['container'] != original_source or old['container'] != original_source
                    or any(row[key] != old[key] for key in ('type', 'condition'))):
                issues.append('Borrowed tool or original item did not settle exactly once before the tail')
    if initial[tool_id]['type'] != tool_type:
        issues.append('Wrong borrowed stock tool')
    book = initial[seed['bookId']]
    final_book = next(row for row in after['items'] if row['id'] == seed['bookId'])
    if (book['type'] != 'Base.BookMechanic1' or book['totalPages'] - book['pages'] != 1
            or final_book['pages'] != final_book['totalPages']):
        issues.append('Independent native reader did not complete its final page')
    tool_prep = [row for row in evidence['actions'] if row['type'] in ('ISInventoryTransferAction', 'ISEquipWeaponAction')
                 and row['itemId'] == tool_id]
    sequence = [(row['type'], row.get('source'), row.get('destination'), row.get('primary')) for row in tool_prep]
    expected_prep = [('ISInventoryTransferAction', source, 'root', False),
                     ('ISEquipWeaponAction', False, False, True)]
    expected_prep.append(('ISInventoryTransferAction', 'root', source, False))
    if sequence != expected_prep:
        issues.append('Exact screwdriver pickup, native primary equip or exact source return differs')
    battery_transfers = [row for row in evidence['actions'] if row['type'] == 'ISInventoryTransferAction'
                         and row['itemId'] == battery_id]
    if [(row['source'], row['destination']) for row in battery_transfers] != ([('bag', 'root')] if install else []):
        issues.append('Battery pickup or consumed-item return differs')
    if kind == 'sp' and not any(row['phase'] == 'complete' and row['succeeded'] is True for row in evidence['boundaries']):
        issues.append('Native SP battery completion absent')
    return issues


def check_trials(prepared, authorities, evidence, attempts, kind):
    """Accept only ordered real native attempts preceding the decisive failure."""
    issues = []
    count = len(prepared)
    if not 1 <= count <= 24 or len(authorities) != count or len(attempts) != count - 1:
        return ['Bounded hood trial receipts missing or duplicated']
    if ([row['attempt'] for row in prepared] != list(range(1, count + 1))
            or [row['decidedAttempt'] for row in authorities] != list(range(1, count + 1))
            or [row['attempt'] for row in attempts] != list(range(1, count))):
        issues.append('Real hood trials are not contiguous and ordered')
    if (len({row['batteryId'] for row in prepared}) != 1
            or len({row['vehicleId'] for row in prepared}) != 1):
        issues.append('Real hood trials replaced the exact stock input or car')
    for index, trial in enumerate(attempts):
        if (trial['case'] != 'install-failed-host' or trial['prepared'] != prepared[index]
                or trial['authority'] != authorities[index]):
            issues.append('Retry differs from independent preparation or authority receipt')
        outcome = trial['authority']['nativeOutcome']
        if outcome not in ('installed', 'damaged-failure'):
            issues.append('A decisive undamaged failure was discarded or a retry outcome invented')
            continue
        issues.extend(f"trial {index + 1}: {problem}" for problem in check_case(
            prepared[index], authorities[index], trial['evidence'], kind, outcome))
    issues.extend(check_case(prepared[-1], authorities[-1], evidence, kind))
    return issues


def verify(root, selection, catalog):
    cases, issues, outcomes, streams = selection['cases'], [], [], {}
    try:
        client = (Path(root) / 'client1-launch.log').read_text(errors='replace')
        authority = (Path(root) / 'server-launch.log').read_text(errors='replace') if selection['kind'] == 'mp' else client
        if receipts.records(client, PREFIX, 'COMPLETE') != [dict(cases=cases)]:
            issues.append('Completion absent or duplicated')
        if '[QUEUE_TEST] FAIL vehicle-part-restoration' in client + authority:
            issues.append('Native battery fixture failed')
        for event, log in [('PREPARED', authority), ('AUTHORITY', authority), ('EVIDENCE', client), ('ATTEMPT', client), ('MECHANIC_RESULT', client)]:
            streams[event] = receipts.records(log, PREFIX, event)
        expanded = [case for case in cases for _ in range(
            sum(row.get('case') == case for row in streams['PREPARED']) if case == 'install-failed-host' else 1)]
        for event in ('PREPARED', 'AUTHORITY', 'EVIDENCE'):
            expected = cases if event == 'EVIDENCE' else expanded
            if [row.get('case') for row in streams[event]] != expected:
                issues.append(f'{event} cases missing, duplicated or out of order')
        if (streams['ATTEMPT'] and 'install-failed-host' not in cases
                or any(row.get('case') != 'install-failed-host' for row in streams['ATTEMPT'])):
            issues.append('Foreign native hood retry receipt')
        trial_evidence = [row['evidence'] for row in streams['ATTEMPT']]
        trial_evidence.extend(row for row in streams['EVIDENCE'] if row.get('case') == 'install-failed-host')
        expected_results = [dict(case='install-failed-host', result=result)
                            for row in trial_evidence for result in row['mechanicResults']]
        if streams['MECHANIC_RESULT'] != expected_results:
            issues.append('Raw stock mechanic results differ from the ordered native trials')
    except (OSError, ValueError, TypeError, KeyError, AttributeError) as error:
        issues.append(f'Cannot read native battery evidence: {error}')
    prepared = streams.get('PREPARED', [])
    if cases[:2] == ['uninstall-bag', 'install-bag'] and len(prepared) >= 2:
        first, second = prepared[:2]
        if first.get('batteryId') != second.get('batteryId') or first.get('vehicleId') != second.get('vehicleId'):
            issues.append('Grouped installation did not reuse the exact removed battery and car')
    for case in cases:
        problems = []
        groups = {event: [row for row in streams.get(event, []) if row.get('case') == case]
                  for event in ('PREPARED', 'AUTHORITY', 'EVIDENCE', 'ATTEMPT')}
        if len(groups['EVIDENCE']) != 1:
            problems.append('Expected one EVIDENCE record')
        if case != 'install-failed-host':
            for event in ('PREPARED', 'AUTHORITY'):
                if len(groups[event]) != 1:
                    problems.append(f'Expected one {event} record')
        if not problems:
            try:
                if case == 'install-failed-host':
                    problems = check_trials(groups['PREPARED'], groups['AUTHORITY'], groups['EVIDENCE'][0],
                                            groups['ATTEMPT'], selection['kind'])
                else:
                    problems = check_case(groups['PREPARED'][0], groups['AUTHORITY'][0],
                                          groups['EVIDENCE'][0], selection['kind'])
            except (KeyError, ValueError, TypeError, StopIteration, IndexError, AttributeError) as error:
                problems.append(f'Malformed native battery evidence: {error}')
        issues.extend(f'{case}: {problem}' for problem in problems)
        outcomes.append(dict(actor='client1', case=case, status='failed' if problems else 'passed', reason='; '.join(problems)))
    return dict(issues=issues, outcomes=outcomes)
