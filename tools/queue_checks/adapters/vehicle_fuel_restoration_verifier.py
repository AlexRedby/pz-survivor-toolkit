"""Real fuel conservation and paid native preparation, without invented hand effects."""
from collections import Counter
from math import ceil, floor, isfinite
from pathlib import Path
from .. import placement, receipts

PREFIX = '[VEHICLE_FUEL_RESTORATION] '
MANUAL_GRIPS = {
    'context-manual-can-editor-off': ('canId', True),
    'siphon-context-manual-secondary-editor-off': ('canId', False),
    'siphon-context-manual-hose-editor-off': ('hoseId', True),
    'siphon-context-manual-primary-editor-off': ('canId', True),
}


def close(left, right):
    return abs(left - right) < 0.0001


def check_hose_preparation(seed, evidence):
    actions = [row for row in evidence['actions'] if row['itemId'] == seed['hoseId']]
    pickups = [row for row in actions if row['type'] == 'ISInventoryTransferAction'
               and row['source'] == 'bag' and row['destination'] == 'root']
    equips = [row for row in actions if row['type'] == 'ISEquipWeaponAction']
    if len(pickups) != 1 or len(equips) != 1 or not equips[0]['primary']:
        return ['Expected one native hose pickup and one primary equip for siphoning']
    return []


def check_manual_preparation(seed, evidence, manual_id, primary, siphon, grip):
    issues = []
    can, pen, pencil, book = (seed[key] for key in ('canId', 'oldPrimaryId', 'oldSecondaryId', 'bookId'))
    hose = seed['hoseId'] if siphon else None
    actions = evidence['actions']
    manual = evidence.get('manual')
    equip_callback = 'OnPrimaryWeapon' if primary else 'OnSecondWeapon'
    fuel_callback = 'onTakeFuelNew' if siphon else 'onAddFuelNew'
    expected_manual = dict(itemId=manual_id, primary=primary, source='bag', pending=True,
                           callback=f'ISInventoryPaneContextMenu.{equip_callback}',
                           fuelCallback=f'ISVehiclePartMenu.{fuel_callback}', canId=can, part='GasTank')
    if (manual != expected_manual or manual['primary'] is not primary or manual['pending'] is not True
            or [(row['type'], row['itemId']) for row in actions[:2]] != [
                ('ISInventoryTransferAction', manual_id), ('ISEquipWeaponAction', manual_id)]
            or actions[0]['source'] != 'bag' or actions[0]['destination'] != 'root'
            or actions[1]['primary'] is not primary):
        issues.append('Missing the exact pending manual bag pickup and equip before the native fuel option')

    tools = (can, hose) if siphon else (can,)
    expected_moves = {item_id: [('bag', 'root')] for item_id in tools}
    for item_id in tools:
        if item_id != manual_id:
            expected_moves[item_id].append(('root', 'bag'))
    moves = {}
    for row in actions:
        if row['type'] == 'ISInventoryTransferAction':
            moves.setdefault(row['itemId'], []).append((row['source'], row['destination']))
    if moves != expected_moves:
        issues.append('Manual item moved twice or the operation picked up or returned the wrong borrowed item')

    # Deferred no-ops and short equipment changes are not reliably sampled.
    # Constrain the observed requests and require the working and restored grips separately.
    expected_equips = [(manual_id, primary)]
    releases = []
    if siphon:
        if manual_id == hose:
            expected_equips.extend(((can, False), (pencil, False)))
        elif not primary:
            expected_equips.extend(((hose, True), (pen, True)))
        else:
            expected_equips.extend(((can, False), (hose, True), (pencil, False), (can, True)))
            # Moving the can aside can leave an empty primary before the
            # hose is equipped. Cleanup may release that exact hose.
            releases.append(hose)
    observed_equips = Counter((row['itemId'], row['primary']) for row in actions
                              if row['type'] == 'ISEquipWeaponAction')
    observed_releases = [row['itemId'] for row in actions if row['type'] == 'ISUnequipAction']
    if observed_equips - Counter(expected_equips) or observed_releases not in ([], releases):
        issues.append('Observed repeated or unexpected equipment changed the manual grip or its fuel preparation')

    body = evidence['body']
    body_type = 'ISTakeGasolineFromVehicle' if siphon else 'ISAddGasolineToVehicle'
    tail = evidence['tailStart']
    if (body['type'] != body_type or evidence['bodies'] != [body]
            or tail['nativeBodies'] != 1 or body['secondary'] != (can if siphon else pencil)
            or [row['itemId'] for row in actions if row['type'] == body_type] != [can]
            or [row['itemId'] for row in actions if row['type'] == 'ISReadABook'] != [book]):
        issues.append('Expected one native fuel body with the exact working hands and one independent reader')
    item_types = {can: 'Base.PetrolCan', pen: 'Base.Pen', pencil: 'Base.Pencil', book: 'Base.BookMechanic1'}
    if siphon:
        item_types[hose] = 'Base.RubberHose'
    tail_snapshot = tail['snapshot']
    tail_items = {row['id']: row for row in tail_snapshot['items']}
    final_items = {row['id']: row for row in evidence['after']['items']}
    if ((tail_snapshot['primary'], tail_snapshot['secondary']) != grip or not tail_snapshot['bagWorn']
            or len(tail_snapshot['items']) != len(item_types) or set(tail_items) != set(item_types)
            or set(final_items) != set(item_types)
            or any(tail_items[item_id]['type'] != item_type or final_items[item_id]['type'] != item_type
                   or tail_items[item_id]['condition'] != final_items[item_id]['condition']
                   or tail_items[item_id]['container'] != final_items[item_id]['container']
                   for item_id, item_type in item_types.items())):
        issues.append('Manual grip and exact borrowed item origins were not restored before the independent reader')
    return issues


def check_case(seed, authority, evidence, kind):
    issues = []
    case = seed['case']
    if seed.get('device') and seed.get('batch'):
        return check_device_batch_case(seed, authority, evidence, kind)
    if seed.get('device'):
        return check_device_case(seed, authority, evidence, kind)
    if case.startswith('station-'):
        return check_station_case(seed, authority, evidence, kind)
    if '-all-' in case:
        return check_batch_case(seed, authority, evidence, kind)
    siphon = case.startswith('siphon-')
    native_case = case.removeprefix('siphon-')
    manual = MANUAL_GRIPS.get(case)
    manual_id = seed[manual[0]] if manual else None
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
            r['phase'] == 'complete' and r['succeeded'] and (not manual or r['itemId'] == seed['canId'])
            for r in evidence['boundaries'])):
        issues.append('Native SP fuel completion absent')
    body = evidence['body']
    body_primary = seed['hoseId'] if siphon else seed['canId']
    if (body['itemId'] != seed['canId'] or body['vehicleId'] != seed['vehicleId'] or body['part'] != seed['part']
            or body['source'] != 'root' or body['primary'] != body_primary
            or not all(close(body[key], value) for key, value in dict(tankStart=tank_start, tankTarget=tank_target, itemStart=item_start, itemTarget=item_target).items())):
        issues.append('Native fuel body used wrong item, target or baseline')
    if siphon and (body['type'] != 'ISTakeGasolineFromVehicle' or body['secondary'] != seed['canId']
                   or body['hoseId'] != seed['hoseId'] or body['hoseTagged'] is not True
                   or body['hoseSource'] != 'root'):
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
            if (row['container'] != container or current['container'] != ('root' if item_id == manual_id else container)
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
    final_grip = grip
    if manual:
        final_grip = (manual_id, grip[1]) if manual[1] else (grip[0], manual_id)
    if (before['primary'], before['secondary']) != grip or (after['primary'], after['secondary']) != final_grip:
        issues.append('Original primary/secondary grip not preserved or restored')
    if manual:
        issues.extend(check_manual_preparation(seed, evidence, manual_id, manual[1], siphon, final_grip))
        return issues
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
        issues.extend(check_hose_preparation(seed, evidence))
    return issues


def check_pump_payment(seed, evidence, dose, debit, kind):
    """The known stock defect is accepted only by its explicit control case."""
    native = seed['case'] == 'pump-can-residual-native'
    residual_case = seed['case'].startswith('pump-can-residual')
    if not residual_case:
        return [] if close(debit, dose) else ['Pump and can do not conserve the exact paid litres']
    request = evidence.get('finishRequest')
    if not seed.get('residual') or not request or not 0.15 < request['progress'] < 0.4:
        return ['Residual scenario lacks an early request to the actual native action']
    before, finish = seed['baseline'], request['snapshot']
    can = seed['canId']
    initial = next(row for row in before['items'] if row['id'] == can)
    observed = next(row for row in finish['items'] if row['id'] == can)
    funded = observed['amount'] - initial['amount']
    funded_debit = before['pump']['fuel'] - finish['pump']['fuel']
    residual = dose - funded
    if (not isfinite(residual) or funded <= 0 or residual <= 0 or not close(residual, round(residual))
            or not close(funded_debit, funded) or not close(dose, initial['capacity'] - initial['amount'])):
        return ['Residual scenario lacks an observable positive unfunded native remainder']
    if native:
        if not close(debit, dose - 2 * residual):
            return ['Unpatched native control did not reproduce the residual credit defect']
    elif not close(debit, dose):
        return ['Pump and can do not conserve the exact paid litres at residual completion']
    return []


def check_device_case(seed, authority, evidence, kind):
    device = seed['device']
    stopped = seed['stop']
    before, after = seed['baseline'], evidence['after']
    body = evidence['body']
    can, primary, secondary, book = (seed[key] for key in ('canId', 'oldPrimaryId', 'oldSecondaryId', 'bookId'))
    initial = {row['id']: row for row in before['items']}
    final = {row['id']: row for row in after['items']}
    running = {row['id']: row for row in body['snapshot']['items']}
    original_grip = primary, secondary
    work_grip = (primary, can) if device == 'pump' else (can, secondary)
    grip = after['primary'], after['secondary']
    issues = []
    expected = 'ISTakeFuel' if device == 'pump' else 'ISAddFuel'
    producer = 'onTakeFuelNew' if device == 'pump' else 'doAddFuelGenerator'
    if (device not in ('pump', 'generator') or evidence['producer'] != producer
            or evidence['editor'] is not seed['editor'] or not evidence['noP4']
            or not evidence['bodyProgress'] or not evidence['independentTail']
            or evidence['bodies'] != [body] or body['type'] != expected
            or body['id'] != can or not 0 < body['progress'] <= 1 or evidence['duration'] <= 1):
        issues.append('Selected device menu, exact can or native body progress differs')
    if (before['primary'], before['secondary']) != original_grip or (
            body['snapshot']['primary'], body['snapshot']['secondary']) != work_grip:
        issues.append('Stock fuel body did not borrow its expected hand')
    if (set(initial) != {can, primary, secondary, book} or set(final) != set(initial)
            or set(running) != set(initial) or initial[can]['container'] != 'bag'
            or running[can]['container'] != 'root' or initial[can]['capacity'] != final[can]['capacity']
            or not before['bagWorn'] or not after['bagWorn']):
        issues.append('Original item identity, bag or can pickup differs')
    if authority != dict(after, authority=True) or evidence['authority'] != authority:
        issues.append('Client does not match server fuel, inventory or grip')
    pickup = [row for row in evidence['actions'] if row['type'] == 'ISInventoryTransferAction'
              and row['itemId'] == can and row['source'] == 'bag' and row['destination'] == 'root']
    returns = [row for row in evidence['actions'] if row['type'] == 'ISInventoryTransferAction'
               and row['itemId'] == can and row['source'] == 'root' and row['destination'] == 'bag']
    if len(pickup) != 1 or len(returns) != (0 if stopped and device == 'generator' else 1):
        issues.append('Can pickup or return was missing or duplicated')
    if stopped:
        if (not evidence.get('interrupted') or evidence['tailProgress'] or grip != work_grip
                or final[can]['container'] != 'root' or final[book]['pages'] != initial[book]['pages']):
            issues.append('Interrupted fuel action restored gear or ran the cleared tail')
    else:
        tail = evidence['tailStart']['snapshot']
        if (grip != original_grip or (tail['primary'], tail['secondary']) != original_grip
                or not evidence['tailProgress'] or final[can]['container'] != 'bag'
                or next(row for row in tail['items'] if row['id'] == can)['container'] != 'bag'
                or final[book]['pages'] != final[book]['totalPages']):
            issues.append('Normal completion did not restore gear before independent reading')
        if kind == 'sp' and not evidence.get('complete'):
            issues.append('Successful native SP completion missing')
    if device == 'pump':
        dose = final[can]['amount'] - initial[can]['amount']
        debit = before['pump']['fuel'] - after['pump']['fuel']
        payment = check_pump_payment(seed, evidence, dose, debit, kind)
        issues.extend(payment)
        if (not before['pump']['powered'] or not after['pump']['powered']
                or (not 0 <= dose < initial[can]['capacity'] if stopped else not close(dose, initial[can]['capacity']))):
            issues.append('Finite pump result differs from the exact paid native amount')
    else:
        dose = initial[can]['amount'] - final[can]['amount']
        if (before['generator']['active'] or after['generator']['active']
                or not close(after['generator']['fuel'] - before['generator']['fuel'], dose)
                or not close(dose, 0 if stopped else initial[can]['amount'])):
            issues.append('Generator fill and exact can debit disagree')
    if seed['case'].endswith('-editor-off') is seed['editor']:
        issues.append('Wrong editor control state')
    return issues


def check_device_batch_case(seed, authority, evidence, kind):
    """Real world-menu batches expand against the preceding paid/restored state."""
    issues = []
    device, stopped = seed['device'], seed['stop']
    pump = device == 'pump'
    limited = seed['case'].endswith(('-finite', '-capacity'))
    tight = seed['case'] == 'pump-fill-all-tight-bag'
    before, after = seed['baseline'], evidence['after']
    selected = evidence['submittedCanIds']
    cans = seed['canIds']
    grip = seed['oldPrimaryId'], seed['oldSecondaryId']
    initial = {row['id']: row for row in before['items']}
    final = {row['id']: row for row in after['items']}
    producer = 'onTakeFuelNew' if pump else 'doAddFuelGenerator'
    label = 'Fill All' if pump else 'Add All'
    expected_type = 'ISTakeFuel' if pump else 'ISAddFuel'
    expected_count = 1 if stopped or limited and not pump else 2
    if (device not in ('pump', 'generator') or len(cans) != 2 or len(set(cans)) != 2
            or len(selected) != 2 or set(selected) != set(cans)
            or evidence['producer'] != producer or evidence['nativeMenu'] != dict(
                label=label, enabled=True, callback=producer)
            or evidence['editor'] is not seed['editor'] or not evidence['noP4']
            or seed['case'].endswith('-editor-off') is seed['editor']
            or not evidence['bodyProgress'] or not evidence['independentTail']):
        issues.append('Actual native world Fill All/Add All selection or editor state differs')
    if authority != dict(after, authority=True) or evidence['authority'] != authority:
        issues.append('Client batch result differs from authority fuel, inventory or grip')
    if (set(initial) != set(cans + [*grip, seed['bookId']]) or set(final) != set(initial)
            or len(before['items']) != len(initial) or len(after['items']) != len(final)
            or not before['bagWorn'] or not after['bagWorn']
            or (before['primary'], before['secondary']) != grip):
        issues.append('Original batch item identities, bag or grip differ')
    for item_id, old in initial.items():
        new = final[item_id]
        if old['type'] != new['type'] or old['condition'] != new['condition']:
            issues.append('Batch item type or condition changed')
        if item_id in cans:
            start = (0 if limited else 5) if pump else (2 if item_id == seed['canId'] else 3)
            if (old['container'] != 'bag' or old['type'] != 'Base.PetrolCan'
                    or not close(old['amount'], start) or old['capacity'] != 10 or new['capacity'] != 10):
                issues.append('Batch native can seed or capacity differs')
        elif old != new and item_id != seed['bookId']:
            issues.append('Original non-fuel item changed')
    if pump:
        if not close(before['pump']['fuel'], 16) or seed['fuelStationGasInfinite'] is not False:
            issues.append('Finite native pump seed differs')
    elif (not close(before['generator']['fuel'], 8 if limited else 5)
          or not close(before['generator']['maximum'], 10)):
        issues.append('Generator batch seed or native capacity differs')
    expected_bag = 'Base.Bag_Military' if tight or not pump else 'Base.Bag_ALICEpack'
    if (before['bag']['type'] != expected_bag or after['bag']['type'] != expected_bag
            or before['bag']['capacity'] != (18 if tight or not pump else 28)
            or before['bag']['capacity'] != after['bag']['capacity']):
        issues.append('Selected stock batch source bag or its capacity differs')
    snapshots = [before, after] + [row['snapshot'] for row in evidence['fitObservations']]
    for snapshot in snapshots:
        bag = snapshot['bag']
        if bag['weight'] > bag['effectiveCapacity'] + 0.0001:
            issues.append('Batch overfilled the worn source bag')
        if set(row['id'] for row in bag['cans']) != set(cans):
            issues.append('Native bag fit measurements do not identify the selected cans')
    bodies = evidence['bodies']
    if len(bodies) != expected_count or [row['id'] for row in bodies] != selected[:expected_count]:
        issues.append('Expected ordered device bodies did not make actual progress')
        return issues
    previous = before
    for n, body in enumerate(bodies):
        can = selected[n]
        start = body['startSnapshot']
        running = body['snapshot']
        end = bodies[n + 1]['startSnapshot'] if n + 1 < len(bodies) else after
        starts = {row['id']: row for row in start['items']}
        progress = {row['id']: row for row in running['items']}
        ends = {row['id']: row for row in end['items']}
        work_grip = (grip[0], can) if pump else (can, grip[1])
        if (body['type'] != expected_type or not 0 < body['progress'] <= 1 or body['duration'] <= 1
                or (start['primary'], start['secondary']) != work_grip
                or starts[can]['container'] != 'root'):
            issues.append('Batch body did not use the exact can, native hand or real duration')
        # Every later can is untouched in its original bag while this one runs.
        for later in selected[n + 1:]:
            if starts[later] != initial[later] or progress[later] != initial[later]:
                issues.append('A later can was borrowed or changed before the preceding body finished')
        if n:
            earlier = selected[n - 1]
            if starts[earlier]['container'] != ('root' if tight else 'bag'):
                issues.append('Previous can was not returned before the next body')
        if pump:
            dose = ends[can]['amount'] - initial[can]['amount']
            debit = previous['pump']['fuel'] - end['pump']['fuel']
            native_debit = close(debit, dose)
            expected = min(previous['pump']['fuel'], initial[can]['capacity'] - initial[can]['amount'])
            if (not close(body['itemStart'], initial[can]['amount'])
                    or not close(body['itemTarget'], initial[can]['amount'] + expected)
                    or not native_debit or not before['pump']['powered'] or not end['pump']['powered']
                    or (not 0 <= dose < expected if stopped else not close(dose, expected))):
                issues.append('Finite pump batch used stale capacity/fuel or differs from native timed payment')
        else:
            dose = initial[can]['amount'] - ends[can]['amount']
            expected = min(initial[can]['amount'], previous['generator']['maximum'] - previous['generator']['fuel'])
            if (previous['generator']['active'] or end['generator']['active']
                    or not close(end['generator']['fuel'] - previous['generator']['fuel'], dose)
                    or not close(dose, 0 if stopped else expected)):
                issues.append('Generator batch did not pay exactly the available fuel/capacity')
        previous = end
    transitions = evidence['transitions']
    for n, can in enumerate(selected):
        pickups = [row for row in evidence['actions'] if row['type'] == 'ISInventoryTransferAction'
                   and row['itemId'] == can and row['source'] == 'bag' and row['destination'] == 'root']
        if len(pickups) != (1 if n < expected_count else 0):
            issues.append('Batch can pickup missing, duplicated or scheduled beyond the stopping boundary')
        returns = [row for row in evidence['actions'] if row['type'] == 'ISInventoryTransferAction'
                   and row['itemId'] == can and row['source'] == 'root' and row['destination'] == 'bag']
        expected_returns = 1 if n < expected_count and not stopped and not (tight and n == 0) else 0
        if len(returns) != expected_returns:
            issues.append('Batch can return missing, duplicated or generated after stop')
        if n == 1 and n < expected_count:
            entering = next((row for row in transitions if row['type'] == 'ISInventoryTransferAction'
                             and row['itemId'] == can), None)
            if not entering:
                issues.append('Next native can pickup transition absent')
            else:
                snapshot = entering['snapshot']
                rows = {row['id']: row for row in snapshot['items']}
                if ((snapshot['primary'], snapshot['secondary']) != grip
                        or rows[selected[0]] != final[selected[0]]
                        or rows[selected[0]]['container'] != ('root' if tight else 'bag')
                        or rows[can]['container'] != 'bag'):
                    issues.append('Next pickup began before the previous can and original hands were restored')
        if n >= expected_count and final[can] != initial[can]:
            issues.append('Can beyond the stopping boundary changed')
    if tight:
        blocked = False
        for observation in evidence['fitObservations']:
            snapshot = observation['snapshot']
            rows = {row['id']: row for row in snapshot['items']}
            fits = {row['id']: row for row in snapshot['bag']['cans']}
            if (rows[selected[0]]['container'] == 'root' and close(rows[selected[0]]['amount'], 10)
                    and rows[selected[1]] == initial[selected[1]] and not fits[selected[0]]['fitsReturn']):
                blocked = True
        if not blocked:
            issues.append('Tight bag did not expose a native hasRoomFor rejection before the next pickup')
    book = seed['bookId']
    if stopped:
        can = selected[0]
        work_grip = (grip[0], can) if pump else (can, grip[1])
        if (not evidence.get('interrupted') or evidence['tailProgress']
                or (after['primary'], after['secondary']) != work_grip
                or final[can]['container'] != 'root' or final[book] != initial[book]):
            issues.append('Interrupted batch generated cleanup or ran its independent tail')
    else:
        tail = evidence['tailStart']
        if (not evidence['tailProgress'] or tail['nativeBodies'] != expected_count
                or (after['primary'], after['secondary']) != grip
                or (tail['snapshot']['primary'], tail['snapshot']['secondary']) != grip
                or any(final[can]['container'] != ('root' if tight and can == selected[0] else 'bag') for can in cans)
                or any(row['container'] != ('root' if tight and row['id'] == selected[0] else 'bag')
                       for row in tail['snapshot']['items'] if row['id'] in cans)
                or final[book]['pages'] != final[book]['totalPages']):
            issues.append('Batch did not restore all cans and original hands before independent reading')
        if kind == 'sp' and any(not any(row['phase'] == 'complete' and row['succeeded'] and row['itemId'] == can
                                       for row in evidence['boundaries']) for can in selected[:expected_count]):
            issues.append('Native SP batch completion absent')
    return issues


def check_station_case(seed, authority, evidence, kind):
    """Stock pump units round up during updates; complete only fills the tank."""
    issues = []
    before, after, body = seed['baseline'], evidence['after'], evidence['body']
    tail = evidence['tailStart']['snapshot']
    producer = 'ISVehiclePartMenu.onPumpGasoline'
    editor = seed['case'] == 'station-editor-on'
    if (seed['case'] not in ('station-editor-on', 'station-editor-off')
            or seed['station'] is not True or seed['menu'] != 'station'
            or seed['siphon'] is not False or seed['batch'] is not False
            or seed['held'] is not False or seed['holdSlot'] is not False
            or seed['editor'] is not editor or evidence['editor'] is not editor
            or seed['fuelStationGasInfinite'] is not False or evidence['borrowed'] != 'none'
            or (body['borrowings'] != [] if editor else body['borrowings'] is not False)):
        issues.append('Declared finite station control, editor or no-loan case differs')
    if (set(seed['pump']) != {'x', 'y', 'z', 'objectIndex', 'sprite'}
            or seed['pump'].get('sprite') != 'location_shop_fossoil_01_12'
            or type(seed['pump'].get('objectIndex')) is not int or seed['pump']['objectIndex'] < 0):
        issues.append('Native finite station pump identity is incomplete or differs')
    if (evidence['producer'] != producer or evidence['menu'] != dict(
            callback=producer, enabled=True, part='GasTank', playerNum=0)):
        issues.append('Real enabled native station producer was not selected')
    placement.validate(seed['placementProof'], seed['placement'], 'replica' if kind == 'mp' else 'local', centered=True)
    placement.validate(evidence['clientPlacement'], seed['placement'], 'local', centered=True)
    if authority != dict(after, authority=True) or evidence['authority'] != authority:
        issues.append('Client station/tank/items differ from independent authority readback')
    if (not all(evidence[k] is True for k in ('noP4', 'bodyProgress', 'tailProgress', 'independentTail'))
            or evidence['tailStart']['nativeBodies'] != 1 or evidence['bodies'] != [body]):
        issues.append('One actual station body and independent native reader were not observed')
    body_owner, tail_owner = evidence['bodyOwner'], evidence['tailOwner']
    if (type(body_owner) is not int or type(tail_owner) is not int or body_owner == tail_owner
            or body['owner'] != body_owner):
        issues.append('Station body and independent reader do not have distinct stable owners')
    actions = evidence['actions']
    if ([row['type'] for row in actions] != ['ISPathFindAction', 'ISRefuelFromGasPump', 'ISReadABook']
            or [row['itemId'] for row in actions] != [False, False, seed['bookId']]):
        issues.append('Station control introduced a loan, hidden action or duplicate native body')
    else:
        if actions[1]['owner'] != body_owner or actions[2]['owner'] != tail_owner:
            issues.append('Observed station body/reader differs from the submitted native action')
    ratio = seed['stockJerryCanLitres'] / 8
    if not isfinite(ratio) or ratio <= 0:
        return issues + ['Invalid native pump litres-per-unit conversion']
    take = min(before['tankCapacity'] - before['tank'], before['pump']['fuel'] * ratio)
    tank_target = before['tank'] + take
    pump_target = before['pump']['fuel'] - take / ratio
    # The fixture leaves 2 litres free. Vanilla writes floor(tank) and ceil(pump)
    # during update, then complete writes the exact tankTarget only. Its pump
    # debit therefore retains the stock fractional-unit rounding difference.
    if (not isfinite(ratio) or ratio <= 0 or not close(take, 2)
            or not close(seed['stockJerryCanLitres'], 10)
            or not close(before['pump']['fuel'], 16) or not close(before['tank'], before['tankCapacity'] - 2)
            or not close(after['tank'], tank_target) or not close(after['pump']['fuel'], ceil(pump_target))
            or after['pump']['fuel'] >= before['pump']['fuel']):
        issues.append('Native station tank payment or stock rounded finite pump debit differs')
    if (body['type'] != 'ISRefuelFromGasPump' or body['itemId'] is not False
            or body['vehicleId'] != seed['vehicleId'] or body['part'] != 'GasTank'
            or body['fuelStation'] != seed['pump']
            or not all(isfinite(body[k]) for k in ('duration', 'lastProgress', 'tankStart', 'tankTarget', 'pumpStart', 'pumpTarget'))
            or not 0 < body['lastProgress'] <= 1 or body['duration'] <= 1
            or not close(body['tankStart'], before['tank']) or not close(body['tankTarget'], tank_target)
            or not close(body['pumpStart'], before['pump']['fuel']) or not close(body['pumpTarget'], pump_target)
            or not close(body['pumpFuel'], ceil(pump_target))
            or not close(body['snapshot']['pump']['fuel'], body['pumpFuel'])
            or not close(body['snapshot']['tank'], body['amountSent'])
            or not close(body['pumpFuel'], ceil(body['pumpStart'] + (body['pumpTarget'] - body['pumpStart']) * body['lastProgress']))
            or body['amountSent'] != floor(body['tankStart'] + (body['tankTarget'] - body['tankStart']) * body['lastProgress'])):
        issues.append('Actual native station body, progress or vanilla floor/ceil payment differs')
    if len(actions) == 3 and not close(actions[1]['duration'], take * 50):
        issues.append('Submitted station duration differs from the stock fuel-volume duration')
    # create() can scale the running maxTime for the character. It must remain
    # real paid work; only the queued nominal duration is exactly takeLitres*50.
    if kind == 'sp' and (not evidence.get('complete') or not any(
            row['phase'] == 'complete' and row['succeeded'] is True for row in evidence['boundaries'])):
        issues.append('Native SP station completion absent')
    expected_types = {seed['canId']: 'Base.PetrolCan', seed['oldPrimaryId']: 'Base.Pen',
                      seed['oldSecondaryId']: 'Base.Pencil', seed['bookId']: 'Base.BookMechanic1'}
    initial = {row['id']: row for row in before['items']}
    if (len(seed['itemIds']) != len(expected_types) or len(set(seed['itemIds'])) != len(expected_types)
            or set(seed['itemIds']) != set(expected_types) or set(initial) != set(expected_types)
            or len(before['items']) != len(expected_types)):
        issues.append('Station decoy, original grip or reader exact identities differ')
        return issues
    grip = (seed['oldPrimaryId'], seed['oldSecondaryId'])
    for snapshot in (before, body['snapshot'], tail, after):
        pump = snapshot['pump']
        if (snapshot['vehicleId'] != seed['vehicleId'] or snapshot['script'] != 'Base.CarNormal'
                or snapshot['part'] != 'GasTank' or snapshot['engine'] or not snapshot['bagWorn']
                or snapshot['tankCapacity'] != before['tankCapacity']
                or snapshot['partCondition'] != before['partCondition']
                or {key: pump[key] for key in seed['pump']} != seed['pump']
                or pump['powered'] is not True or not (pump['gridPower'] is True or pump['generatorPower'] is True)
                or pump['spriteFuelAmount'] != before['pump']['spriteFuelAmount']
                or pump['spriteFuelAmount'] <= 0 or pump['fuel'] < 0):
            issues.append('Exact native station, powered pump, tank or worn decoy bag changed')
        if (snapshot['primary'], snapshot['secondary']) != grip:
            issues.append('Station control changed original hands during native body or independent tail')
        current = {row['id']: row for row in snapshot['items']}
        if set(current) != set(expected_types) or len(snapshot['items']) != len(expected_types):
            issues.append('Station decoy/grip/reader identities changed during native work')
            continue
        for item_id, item_type in expected_types.items():
            old, row = initial[item_id], current[item_id]
            source = 'bag' if item_id == seed['canId'] else 'root'
            if (old['type'] != item_type or row['type'] != item_type
                    or old['container'] != source or row['container'] != source
                    or row['condition'] != old['condition']
                    or item_id != seed['bookId'] and row != old):
                issues.append('Station control borrowed, consumed or changed an exact decoy/grip item')
    if (body['primary'], body['secondary']) != grip:
        issues.append('Native station body equipped a non-native tool')
    decoy = initial[seed['canId']]
    book = initial[seed['bookId']]
    final_book = next((row for row in after['items'] if row['id'] == seed['bookId']), {})
    if (seed['canType'] != 'Base.PetrolCan' or not close(decoy['amount'], 2)
            or not close(decoy['capacity'], 10) or decoy['petrol'] is not True):
        issues.append('Station control lacks the native bagged fuel-can decoy')
    if (book['totalPages'] - book['pages'] != 1 or final_book.get('pages') != book['totalPages'] or final_book.get('totalPages') != book['totalPages']):
        issues.append('Independent station reader did not complete its one remaining native page')
    if kind == 'sp' and (not close(tail['tank'], tank_target) or not close(tail['pump']['fuel'], ceil(pump_target))):
        issues.append('Independent station tail preceded native tank/pump payment')
    elif kind == 'mp' and not (body['amountSent'] <= tail['tank'] <= tank_target
                             and close(tail['pump']['fuel'], ceil(pump_target))):
        issues.append('Host station handover is outside native final-update packet bounds')
    return issues


def check_batch_case(seed, authority, evidence, kind):
    issues = []
    take = seed['case'].startswith('take-')
    cans = [seed['canId'], seed['can2Id']]
    before, after = seed['baseline'], evidence['after']
    expected_types = {cans[0]: 'Base.PetrolCan', cans[1]: 'Base.PetrolCan',
                      seed['oldPrimaryId']: 'Base.Pen', seed['oldSecondaryId']: 'Base.Pencil',
                      seed['bookId']: 'Base.BookMechanic1'}
    if take:
        expected_types[seed['hoseId']] = 'Base.RubberHose'
    if (seed['batch'] is not True or seed['siphon'] is not take or seed['menu'] != 'context'
            or seed['held'] is not False or seed['holdSlot'] is not False
            or seed['canIds'] != cans or evidence['submittedCanIds'] != cans
            or seed['editor'] is not (not seed['case'].endswith('-editor-off'))):
        issues.append('Declared native context batch input differs')
    if (authority != {**after, 'authority': True} or evidence['authority'] != authority
            or not all(evidence[key] for key in ('noP4', 'bodyProgress', 'tailProgress', 'independentTail'))
            or evidence['editor'] is not seed['editor'] or evidence['menu'] != 'context'):
        issues.append('Batch authority, actual progress, editor or independent reader differs')
    tank_start, tank_target = (2, 0) if take else (5, 10)
    item_starts, item_targets = ([9, 0], [10, 1]) if take else ([2, 3], [0, 0])
    for snapshot in (before, after):
        if (snapshot['vehicleId'] != seed['vehicleId'] or snapshot['script'] != 'Base.CarNormal'
                or snapshot['part'] != 'GasTank' or snapshot['engine'] or not snapshot['bagWorn']
                or snapshot['tankCapacity'] <= 10 or snapshot['tankCapacity'] != before['tankCapacity']
                or snapshot['partCondition'] != before['partCondition']):
            issues.append('Batch target/tank/condition or worn source bag changed')
    if not close(before['tank'], tank_start) or not close(after['tank'], tank_target):
        issues.append('Real batch tank payment differs')
    initial = {row['id']: row for row in before['items']}
    final = {row['id']: row for row in after['items']}
    if (len(seed['itemIds']) != len(set(seed['itemIds'])) or set(seed['itemIds']) != set(expected_types)
            or len(before['items']) != len(expected_types) or len(after['items']) != len(expected_types)
            or set(initial) != set(expected_types) or set(final) != set(expected_types)):
        issues.append('Batch exact can/grip/hose/reader identities differ')
    else:
        for item_id, item_type in expected_types.items():
            origin = 'bag' if item_id in cans or take and item_id == seed['hoseId'] else 'root'
            old, new = initial[item_id], final[item_id]
            if (old['type'] != item_type or new['type'] != item_type or old['container'] != origin
                    or new['container'] != origin or old['condition'] != new['condition']):
                issues.append(f'Batch item identity, source or condition changed: {item_type}')
        for n, can_id in enumerate(cans):
            old, new = initial[can_id], final[can_id]
            if (not close(old['amount'], item_starts[n]) or not close(new['amount'], item_targets[n])
                    or old['capacity'] != 10 or new['capacity'] != 10
                    or old['petrol'] is not (item_starts[n] > 0) or new['petrol'] is not (item_targets[n] > 0)):
                issues.append('Batch exact stock can payment/capacity differs')
        if not close(before['tank'] + sum(initial[c]['amount'] for c in cans),
                     after['tank'] + sum(final[c]['amount'] for c in cans)):
            issues.append('Batch petrol was not conserved')
        book = final[seed['bookId']]
        if book['pages'] != book['totalPages']:
            issues.append('Independent batch reader did not finish')
    bodies = evidence['bodies']
    if len(bodies) != 2 or [body['itemId'] for body in bodies] != cans:
        issues.append('Both ordered stock continuation bodies did not make actual progress')
    else:
        tank = tank_start
        for n, body in enumerate(bodies):
            paid = abs(item_targets[n] - item_starts[n])
            target = tank - paid if take else tank + paid
            if (body['type'] != ('ISTakeGasolineFromVehicle' if take else 'ISAddGasolineToVehicle')
                    or body['vehicleId'] != seed['vehicleId'] or body['part'] != seed['part']
                    or body['source'] != 'root' or body['duration'] <= 1
                    or body['primary'] != (seed['hoseId'] if take else cans[n])
                    or body['secondary'] != (cans[n] if take else seed['oldSecondaryId'])
                    or not all(close(body[k], value) for k, value in
                               dict(tankStart=tank, tankTarget=target, itemStart=item_starts[n], itemTarget=item_targets[n]).items())):
                issues.append('Batch continuation body used stale baseline, wrong target, can or hands')
            if take and (body['hoseId'] != seed['hoseId'] or body['hoseSource'] != 'root' or body['hoseTagged'] is not True):
                issues.append('Context Take All lost or replaced the native hose')
            tank = target
    grip = (seed['oldPrimaryId'], seed['oldSecondaryId'])
    tail = evidence['tailStart']
    if tail['nativeBodies'] != 2:
        issues.append('Independent tail observed before the stock continuation')
    for snapshot in (before, tail['snapshot'], after):
        if (snapshot['primary'], snapshot['secondary']) != grip:
            issues.append('Batch original grip not restored before independent tail')
    tail_items = {row['id']: row for row in tail['snapshot']['items']}
    for item_id in cans + ([seed['hoseId']] if take else []):
        if item_id not in tail_items or tail_items[item_id]['container'] != 'bag':
            issues.append('Batch source item was not returned before independent tail')
    for can_id in cans:
        pickups = [row for row in evidence['actions'] if row['type'] == 'ISInventoryTransferAction'
                   and row['itemId'] == can_id and row['source'] == 'bag' and row['destination'] == 'root']
        if len(pickups) != 1:
            issues.append('Batch native can pickup missing or duplicated')
        if kind == 'sp' and not any(row['phase'] == 'complete' and row['succeeded']
                                    and row['itemId'] == can_id for row in evidence['boundaries']):
            issues.append('Native SP batch can completion absent')
    if take:
        issues.extend(check_hose_preparation(seed, evidence))
    return issues


def verify(root, selection, catalog):
    cases, issues, outcomes, streams = selection['cases'], [], [], {}
    try:
        client = (Path(root) / 'client1-launch.log').read_text(errors='replace')
        authority = (Path(root) / 'server-launch.log').read_text(errors='replace') if selection['kind'] == 'mp' else client
        if receipts.records(client, PREFIX, 'COMPLETE') != [dict(cases=cases)]:
            issues.append('Completion absent or duplicated')
        streams['FINISH_REQUEST'] = receipts.records(authority, PREFIX, 'FINISH_REQUEST')
        expected_residuals = [case for case in cases if case.startswith('pump-can-residual')]
        if [row.get('case') for row in streams['FINISH_REQUEST']] != expected_residuals:
            issues.append('Authoritative residual finish requests missing, duplicated or out of order')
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
                if case.startswith('pump-can-residual'):
                    requests = [row for row in streams['FINISH_REQUEST'] if row.get('case') == case]
                    if len(requests) != 1 or requests[0].get('observation') != data[2].get('finishRequest'):
                        problems.append('Client residual evidence differs from the native authority finish request')
            except (KeyError, ValueError, TypeError) as error:
                problems.append(f'Malformed native vehicle fuel evidence: {error}')
        issues.extend(f'{case}: {problem}' for problem in problems)
        outcomes.append(dict(actor='client1', case=case, status='failed' if problems else 'passed', reason='; '.join(problems)))
    return dict(issues=issues, outcomes=outcomes)
