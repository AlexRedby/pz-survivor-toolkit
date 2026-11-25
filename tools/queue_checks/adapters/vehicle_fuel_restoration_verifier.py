"""Real fuel conservation and paid native preparation, without invented hand effects."""
from pathlib import Path
from .. import receipts

PREFIX = '[VEHICLE_FUEL_RESTORATION] '


def close(left, right):
    return abs(left - right) < 0.0001


def check_case(seed, authority, evidence, kind):
    issues = []
    case = seed['case']
    siphon = case.startswith('siphon-')
    native_case = case.removeprefix('siphon-')
    held = 'held' in native_case
    menu = 'context' if native_case.startswith('context-') else 'radial'
    slot = 'secondary' if held and (siphon or native_case == 'context-held') else 'primary' if held else False
    can_type = 'Base.JerryCan' if native_case == 'context-bag' else 'Base.PetrolCan'
    tank_start, tank_target, item_start, item_target = (2, 0, 0, 2) if siphon else (5, 7, 2, 0)
    before, after = seed['baseline'], evidence['after']
    if (seed['held'] is not held or seed['holdSlot'] != slot or seed['menu'] != menu
            or seed['editor'] is not (not case.endswith('-editor-off')) or seed['canType'] != can_type
            or siphon and seed['siphon'] is not True):
        issues.append('Declared single-can native fuel case differs')
    if authority != {**after, 'authority': True} or evidence['authority'] != authority:
        issues.append('Client fuel/grip readback differs from the authority')
    if (before['vehicleId'] != seed['vehicleId'] or after['vehicleId'] != seed['vehicleId']
            or before['script'] != 'Base.CarNormal' or after['script'] != before['script']
            or before['part'] != 'GasTank' or after['part'] != before['part']
            or before['engine'] or after['engine'] or before['tankCapacity'] != after['tankCapacity']
            or before['partCondition'] != after['partCondition'] or before['tankCapacity'] <= 7):
        issues.append('Native target vehicle/tank changed or its engine ran')
    if (not close(before['tank'], tank_start) or not close(after['tank'], tank_target)
            or not before['bagWorn'] or not after['bagWorn']):
        issues.append('Wrong real tank payment or worn source bag')
    if (not all(evidence[k] for k in ('noP4', 'bodyProgress', 'tailProgress', 'independentTail'))
            or evidence['editor'] is not seed['editor'] or evidence['menu'] != menu or evidence['duration'] <= 1):
        issues.append('Missing actual producer/body/independent reader or editor setting')
    if kind == 'sp' and (not evidence.get('complete') or not any(
            r['phase'] == 'complete' and r['succeeded'] for r in evidence['boundaries'])):
        issues.append('Native SP fuel completion absent')
    body = evidence['body']
    body_primary = seed['hoseId'] if siphon and menu == 'radial' else seed['oldPrimaryId'] if siphon else seed['canId']
    if (body['itemId'] != seed['canId'] or body['vehicleId'] != seed['vehicleId'] or body['part'] != seed['part']
            or body['source'] != 'root' or body['primary'] != body_primary
            or not all(close(body[key], value) for key, value in dict(tankStart=tank_start, tankTarget=tank_target, itemStart=item_start, itemTarget=item_target).items())):
        issues.append('Native fuel body used wrong item, target or baseline')
    if siphon and (body['type'] != 'ISTakeGasolineFromVehicle' or body['secondary'] != seed['canId']
                   or body['hoseId'] != seed['hoseId'] or body['hoseTagged'] is not True
                   or body['hoseSource'] != ('root' if menu == 'radial' else 'bag')):
        issues.append('Native siphon body used wrong secondary can or hose preparation')
    initial = {r['id']: r for r in before['items']}
    final = {r['id']: r for r in after['items']}
    if (len(seed['itemIds']) != len(set(seed['itemIds'])) or set(initial) != set(seed['itemIds'])
            or set(final) != set(initial) or len(after['items']) != len(before['items'])):
        issues.append('Can, original grip or reader identities changed')
    else:
        for item_id, row in initial.items():
            current = final[item_id]
            container = 'bag' if item_id == seed['canId'] and not held or siphon and item_id == seed['hoseId'] else 'root'
            if (row['container'] != container or current['container'] != container
                    or row['type'] != current['type'] or row['condition'] != current['condition']):
                issues.append(f"Wrong exact identity, origin or condition for {row['type']}")
        can, remainder = initial[seed['canId']], final[seed['canId']]
        if (can['type'] != can_type or not close(can['capacity'], 20 if can_type == 'Base.JerryCan' else 10)
                or not close(can['amount'], item_start) or can['petrol'] is not (not siphon)
                or remainder['capacity'] != can['capacity'] or not close(remainder['amount'], item_target)
                or siphon and remainder['petrol'] is not True):
            issues.append('Native stock can identity/capacity or remaining fuel differs')
        if not close(before['tank'] + can['amount'], after['tank'] + remainder['amount']):
            issues.append('Real petrol was not conserved between can and tank')
        if siphon and initial[seed['hoseId']]['type'] != 'Base.RubberHose':
            issues.append('Native siphon hose identity/type differs')
        book = final[seed['bookId']]
        if book['type'] != 'Base.BookMechanic1' or book['pages'] != book['totalPages']:
            issues.append('Independent native reader did not finish')
    grip = (seed['canId'] if slot == 'primary' else seed['oldPrimaryId'],
            seed['canId'] if slot == 'secondary' else seed['oldSecondaryId'])
    if any((snapshot['primary'], snapshot['secondary']) != grip for snapshot in (before, after)):
        issues.append('Original primary/secondary grip not preserved or restored')
    pickups = [r for r in evidence['actions'] if r['type'] == 'ISInventoryTransferAction'
               and r['itemId'] == seed['canId'] and r['source'] == 'bag' and r['destination'] == 'root']
    equips = [r for r in evidence['actions'] if r['type'] == 'ISEquipWeaponAction'
              and r['itemId'] == seed['canId'] and r['primary'] is (not siphon)]
    # Stock menu callbacks explicitly transfer and equip before the paid body.
    # The deferred producer queue is scanned every tick throughout native prep.
    # A borrowed can must expose exactly one pickup, including editor-off.
    if not held and len(pickups) != 1:
        issues.append('Single-can stock producer did not expose exactly one native pickup')
    if pickups and body['source'] != 'root':
        issues.append('Observed native pickup did not reach root before real fuel use')
    if equips and (body['secondary'] if siphon else body['primary']) != seed['canId']:
        issues.append('Observed native can equip did not apply before real fuel use')
    if siphon:
        hose_pickups = [r for r in evidence['actions'] if r['type'] == 'ISInventoryTransferAction'
                        and r['itemId'] == seed['hoseId'] and r['source'] == 'bag' and r['destination'] == 'root']
        hose_equips = [r for r in evidence['actions'] if r['type'] == 'ISEquipWeaponAction' and r['itemId'] == seed['hoseId']]
        if len(hose_pickups) != (1 if menu == 'radial' else 0):
            issues.append('Siphon hose pickup differs from the actual menu contract')
        if menu == 'context' and hose_equips:
            issues.append('Context siphon introduced a non-native hose equip')
    return issues


def verify(root, selection, catalog):
    cases, issues, outcomes, streams = selection['cases'], [], [], {}
    try:
        client = (Path(root) / 'client1-launch.log').read_text(errors='replace')
        authority = (Path(root) / 'server-launch.log').read_text(errors='replace') if selection['kind'] == 'mp' else client
        if receipts.records(client, PREFIX, 'COMPLETE') != [dict(cases=cases)]:
            issues.append('Completion absent or duplicated')
        for event, log in [('PREPARED', authority), ('AUTHORITY', authority), ('EVIDENCE', client)]:
            entries = receipts.records(log, PREFIX, event)
            if [r.get('case') for r in entries] != cases:
                issues.append(f'{event} cases missing, duplicated or out of order')
            streams[event] = entries
    except (OSError, ValueError, TypeError) as error:
        issues.append(f'Cannot read native vehicle fuel evidence: {error}')
    for case in cases:
        data, problems = [], []
        for event in ('PREPARED', 'AUTHORITY', 'EVIDENCE'):
            rows = [r for r in streams.get(event, []) if r.get('case') == case]
            if len(rows) != 1:
                problems.append(f'Expected one {event} record, found {len(rows)}')
            else:
                data.append(rows[0])
        if not problems:
            try:
                problems = check_case(*data, selection['kind'])
            except (KeyError, ValueError, TypeError) as error:
                problems.append(f'Malformed native vehicle fuel evidence: {error}')
        issues.extend(f'{case}: {problem}' for problem in problems)
        outcomes.append(dict(actor='client1', case=case, status='failed' if problems else 'passed', reason='; '.join(problems)))
    return dict(issues=issues, outcomes=outcomes)
