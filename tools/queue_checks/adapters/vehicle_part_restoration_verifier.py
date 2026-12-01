"""Qualify stock battery effects and exact borrowed-item settlement before a native tail."""
from math import isclose, isfinite
from pathlib import Path
from .. import placement, receipts

PREFIX = '[VEHICLE_PART_RESTORATION] '


def check_case(seed, authority, evidence, kind):
    issues = []
    install = seed['case'] == 'install-bag'
    before, after = seed['baseline'], evidence['after']
    tail = evidence['tailStart']['snapshot']
    body = evidence['body']
    callback = 'onInstallPart' if install else 'onUninstallPart'
    native_type = 'ISInstallVehiclePart' if install else 'ISUninstallVehiclePart'
    battery_id, tool_id = seed['batteryId'], seed['toolId']
    if seed['install'] is not install or evidence['producer'] != callback:
        issues.append('Wrong stock battery callback')
    if evidence['menu'] != dict(callback=callback, enabled=True, part='Battery', playerNum=0,
                                itemId=battery_id if install else False):
        issues.append('Exact enabled Mechanics menu option absent')
    placement.validate(seed['placementProof'], seed['placement'], 'replica' if kind == 'mp' else 'local', centered=True)
    placement.validate(evidence['clientPlacement'], seed['placement'], 'local', centered=True)
    if authority != dict(after, authority=True) or evidence['authority'] != authority:
        issues.append('Exact battery/items differ from independent authority readback')
    if not all(evidence[key] is True for key in ('editor', 'noP4', 'bodyProgress', 'tailProgress', 'independentTail')):
        issues.append('Actual native body, editor or independent reader progress absent')
    if (type(evidence['bodyOwner']) is not int or type(evidence['tailOwner']) is not int
            or evidence['bodyOwner'] == evidence['tailOwner'] or body['owner'] != evidence['bodyOwner']):
        issues.append('Native body and independent tail need distinct stable owners')
    nominal = 100 - seed['mechanicsLevel'] * (100 / 15)
    native_actions = [row for row in evidence['actions'] if row['type'] == native_type]
    if (len(native_actions) != 1 or not isclose(native_actions[0]['duration'], nominal)
            or native_actions[0]['owner'] != evidence['bodyOwner']
            or native_actions[0]['itemId'] != (battery_id if install else False)):
        issues.append('Selected native battery body or nominal duration differs')
    if (body['type'] != native_type or not isfinite(body['duration']) or body['duration'] <= 1
            or body['vehicleId'] != seed['vehicleId'] or body['part'] != 'Battery'
            or body['itemId'] != (battery_id if install else False)
            or body['toolId'] != tool_id or body['toolSource'] != 'root' or body['primary'] != tool_id
            or body['secondary'] not in ((False, seed['oldSecondaryId']) if kind == 'mp' else (seed['oldSecondaryId'],))):
        issues.append('Actual native battery body, screwdriver or hand preparation differs')
    if evidence['tailStart']['nativeBodies'] != 1:
        issues.append('Expected one native battery body before the independent tail')
    # The server closes the hood in native complete(). The client can begin its
    # next action before that door packet arrives. Both final readbacks must agree.
    hood_steps = ('ISOpenVehicleDoor', native_type, 'ISCloseVehicleDoor')
    if tuple(row['type'] for row in evidence['actions'] if row['type'] in hood_steps) != hood_steps:
        issues.append('The stock hood sequence must bracket the selected part action')
    if before['hoodOpen'] or after['hoodOpen'] or (kind == 'sp' and tail['hoodOpen']):
        issues.append('The native hood did not close')
    for snapshot in (before, tail, after):
        if (snapshot['case'] != seed['case'] or snapshot['vehicleId'] != seed['vehicleId']
                or snapshot['script'] != 'Base.CarNormal' or snapshot['part'] != 'Battery'
                or snapshot['engine'] or snapshot['driverDoorUnlocked'] is not True or snapshot['bagId'] != seed['bagId']
                or not snapshot['bagWorn'] or snapshot['batteryId'] != battery_id
                or snapshot['batteryTotalCount'] != 1
                or any(snapshot[key] != before[key] for key in ('batteryType', 'batteryCondition', 'batteryCharge'))):
            issues.append('Exact battery, parked car or worn source bag changed')
        if (snapshot['primary'], snapshot['secondary']) != (seed['oldPrimaryId'], seed['oldSecondaryId']):
            issues.append('Original grip not restored before the independent tail')
    if before['batteryType'] != 'Base.CarBattery1':
        issues.append('Expected stock standard-car battery')
    expected_before = ('bag', False, 1) if install else ('vehicle', battery_id, 0)
    if tuple(before[key] for key in ('batterySource', 'partItemId', 'batteryInventoryCount')) != expected_before:
        issues.append('Battery was not seeded in the exact source location')
    expected_after = ('vehicle', battery_id, 0) if install else ('root', False, 1)
    for snapshot in (tail, after):
        if tuple(snapshot[key] for key in ('batterySource', 'partItemId', 'batteryInventoryCount')) != expected_after:
            issues.append('Exact battery was not installed/removed before the independent tail')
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
            source = 'bag' if item_id == tool_id else 'root'
            if (row['count'] != 1 or row['container'] != source or old['container'] != source
                    or any(row[key] != old[key] for key in ('type', 'condition'))):
                issues.append('Borrowed tool or original item did not settle exactly once before the tail')
    if initial[tool_id]['type'] != 'Base.Screwdriver':
        issues.append('Wrong borrowed stock tool')
    book = initial[seed['bookId']]
    final_book = next(row for row in after['items'] if row['id'] == seed['bookId'])
    if (book['type'] != 'Base.BookMechanic1' or book['totalPages'] - book['pages'] != 1
            or final_book['pages'] != final_book['totalPages']):
        issues.append('Independent native reader did not complete its final page')
    tool_prep = [row for row in evidence['actions'] if row['type'] in ('ISInventoryTransferAction', 'ISEquipWeaponAction')
                 and row['itemId'] == tool_id]
    sequence = [(row['type'], row.get('source'), row.get('destination'), row.get('primary')) for row in tool_prep]
    if sequence != [('ISInventoryTransferAction', 'bag', 'root', False),
                    ('ISEquipWeaponAction', False, False, True),
                    ('ISInventoryTransferAction', 'root', 'bag', False)]:
        issues.append('Expected one screwdriver pickup, primary equip and return')
    battery_transfers = [row for row in evidence['actions'] if row['type'] == 'ISInventoryTransferAction'
                         and row['itemId'] == battery_id]
    if [(row['source'], row['destination']) for row in battery_transfers] != ([('bag', 'root')] if install else []):
        issues.append('Battery pickup or consumed-item return differs')
    if kind == 'sp' and not any(row['phase'] == 'complete' and row['succeeded'] is True for row in evidence['boundaries']):
        issues.append('Native SP battery completion absent')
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
        for event, log in [('PREPARED', authority), ('AUTHORITY', authority), ('EVIDENCE', client)]:
            entries = receipts.records(log, PREFIX, event)
            if [row.get('case') for row in entries] != cases:
                issues.append(f'{event} cases missing, duplicated or out of order')
            streams[event] = entries
    except (OSError, ValueError, TypeError) as error:
        issues.append(f'Cannot read native battery evidence: {error}')
    if cases == ['uninstall-bag', 'install-bag'] and len(streams.get('PREPARED', [])) == 2:
        first, second = streams['PREPARED']
        if first.get('batteryId') != second.get('batteryId') or first.get('vehicleId') != second.get('vehicleId'):
            issues.append('Grouped installation did not reuse the exact removed battery and car')
    for case in cases:
        data, problems = [], []
        for event in ('PREPARED', 'AUTHORITY', 'EVIDENCE'):
            rows = [row for row in streams.get(event, []) if row.get('case') == case]
            if len(rows) != 1:
                problems.append(f'Expected one {event} record')
            else:
                data.append(rows[0])
        if not problems:
            try:
                problems = check_case(*data, selection['kind'])
            except (KeyError, ValueError, TypeError, StopIteration) as error:
                problems.append(f'Malformed native battery evidence: {error}')
        issues.extend(f'{case}: {problem}' for problem in problems)
        outcomes.append(dict(actor='client1', case=case, status='failed' if problems else 'passed', reason='; '.join(problems)))
    return dict(issues=issues, outcomes=outcomes)
