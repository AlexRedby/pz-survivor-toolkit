"""Exact firearm ammunition, consumed inputs, native child ancestry and real execution."""
from copy import deepcopy
from math import isfinite
from uuid import UUID

CHAMBER = 'firearm-reload-chamber'
RETURN_EQUIP = 'firearm-return-equip'
RETURN_UNLOAD = 'firearm-return-unload'
RETURN_CASES = (RETURN_EQUIP, RETURN_UNLOAD)
REFUSED = 'firearm-return-refused'
REFUSED_EQUIP = 'firearm-return-refused-equip'
REFUSED_UNLOAD = 'firearm-return-refused-unload'
REFUSAL_CASES = (REFUSED, REFUSED_EQUIP, REFUSED_UNLOAD)
EQUIP_CASES = (RETURN_EQUIP, REFUSED_EQUIP)
UNLOAD_CASES = (RETURN_UNLOAD, REFUSED_UNLOAD)
RESELECTION_CASES = (*EQUIP_CASES, *UNLOAD_CASES)
CHAMBER_CASES = (CHAMBER, *RETURN_CASES, *REFUSAL_CASES)
BODY = {'firearm-eject': 'ISEjectMagazine', 'firearm-insert': 'ISInsertMagazine',
        'firearm-rack': 'ISRackFirearm', 'firearm-rack-eject-rack': 'ISRackFirearm', 'firearm-reload': 'ISReloadWeaponAction',
        **dict.fromkeys(CHAMBER_CASES, 'ISReloadWeaponAction'),
        'firearm-unload': 'ISUnloadBulletsFromFirearm', 'firearm-radial-insert': 'ISInsertMagazine', 'firearm-smart-reload': 'ISInsertMagazine'}
CALLBACK = {'firearm-eject': 'onEjectMagazine', 'firearm-insert': 'onInsertMagazine',
            'firearm-rack': 'onRackGun', 'firearm-reload': 'onLoadBulletsIntoFirearm',
            **dict.fromkeys(CHAMBER_CASES, 'onLoadBulletsIntoFirearm'),
            'firearm-unload': 'onUnloadBulletsFromFirearm'}
INSERT = {'firearm-insert', 'firearm-radial-insert', 'firearm-smart-reload'}
from .firearm_stop_verifier import CASES as STOP_CASES
BODY.update({case: 'ISInsertMagazine' for case in STOP_CASES})
CALLBACK.update({case: 'onInsertMagazine' for case in STOP_CASES})
INSERT.update(STOP_CASES)
EMPTY = dict(count=0, roundChambered=False, spentRoundChambered=False,
             spentRoundCount=0, containsClip=False, jammed=False)


def seed_errors(ids):
    from .mod_tool_restoration_verifier import row_map
    try:
        case = ids['case']; before = ids['baseline']; rows = row_map(before)
        held = case == 'firearm-radial-insert'; revolver = case in ('firearm-reload', 'firearm-unload')
        chamber = case in CHAMBER_CASES
        names = ['bagId', 'otherBagId', 'gunId', 'decoyId', 'secondaryId', 'tailId']
        if not held: names.append('primaryId')
        if case in INSERT: names.append('magazineId')
        values = [ids[name] for name in names]
        if (case not in BODY or any(type(value) is not int or value <= 0 for value in values)
                or len(set(values)) != len(values) or before['case'] != case
                or before['bagId'] != ids['bagId'] or before['otherBagId'] != ids['otherBagId']
                or before['worn'] is not True or before['otherWorn'] is not True
                or before['primary'] != ids['primaryId'] or before['secondary'] != ids['secondaryId']
                or held and ids['primaryId'] != ids['gunId']
                or ids['gunType'] != ('Base.Shotgun' if chamber else 'Base.Revolver_Short' if revolver else 'Base.Pistol')
                or ids['ammoType'] != ('Base.ShotgunShells' if chamber else 'Base.Bullets38' if revolver else 'Base.Bullets9mm')
                or ids['magazineType'] != 'Base.9mmClip'):
            return ['Firearm exact seed identities, gun type, ammunition, worn bags or hands differ']
        expected_ids = {ids[key] for key in ('gunId', 'decoyId', 'primaryId', 'secondaryId', 'tailId')}
        required = [('gunId', ids['gunType'], 'root' if held else 'bag'),
                    ('decoyId', ids['gunType'], 'other'), ('secondaryId', 'Base.Pencil', 'root'),
                    ('tailId', 'Base.WaterBottle', 'root')]
        if not held: required.append(('primaryId', 'Base.Book', 'root'))
        if case in INSERT:
            required.append(('magazineId', ids['magazineType'], 'other'))
            expected_ids.add(ids['magazineId'])
            if rows[ids['magazineId']]['count'] != 3:
                return ['Exact inserted magazine must start with the native rack test rounds']
        if case == 'firearm-reload' or chamber:
            bullets = ids['bulletIds']
            if (type(bullets) is not list or len(bullets) != 2 or len(set(bullets)) != 2
                    or any(type(value) is not int or value <= 0 or value in set(values) for value in bullets)):
                return ['Reload requires distinct exact loose rounds']
            expected_ids.update(bullets)
            source = 'root' if chamber else 'other'
            for ident in bullets:
                item = rows[ident]
                if item['type'] != ids['ammoType'] or item['container'] != source or item['favorite'] is not True:
                    return ['Exact loose round source differs']
        for name, kind, container in required:
            item = rows[ids[name]]
            if (item['type'] != kind or item['container'] != container or item['favorite'] is not True
                    or type(item['condition']) is not int or item['condition'] <= 0):
                return ['Exact firearm input, decoy, prior hands or independent tail seed differs']
        if rows.keys() != expected_ids or rows[ids['tailId']]['amount'] != 1:
            return ['Firearm watched inventory or native independent drink seed differs']
        ammunition = dict(EMPTY)
        if case in ('firearm-eject', 'firearm-rack', 'firearm-rack-eject-rack'): ammunition.update(count=3, containsClip=True)
        if case == 'firearm-smart-reload': ammunition.update(count=1, containsClip=True)
        if case == 'firearm-unload': ammunition['count'] = 2
        if chamber:
            if (ids['tubeCapacity'] != 5 or ids['reloadLevel'] != 5 or type(ids['reloadXP']) not in (int, float)
                    or not isfinite(ids['reloadXP']) or ids['reloadXP'] <= 0):
                return ['Chamber reload requires the native shotgun capacity and Reloading level 5']
            ammunition['count'] = ids['tubeCapacity'] - 1
        if rows[ids['gunId']]['ammunition'] != ammunition or rows[ids['decoyId']]['ammunition'] != EMPTY:
            return ['Selected firearm native ammunition seed or same-type decoy differs']
        return []
    except (KeyError, TypeError, ValueError):
        return ['Malformed firearm restoration seed']


def result_errors(ids, result, *, authority):
    from .mod_tool_restoration_verifier import row_map
    try:
        if ids['case'] in STOP_CASES:
            from .firearm_stop_verifier import result_errors as check
            return check(ids, result, authority=authority)
        case = ids['case']; before = row_map(ids['baseline']); after = row_map(result)
        expected = deepcopy(ids['baseline']); expected['authority'] = authority
        chamber = case in CHAMBER_CASES
        reload = case == 'firearm-reload' or chamber
        consumed = {ids['magazineId']} if case in INSERT else set(ids['bulletIds']) if reload else set()
        expected['items'] = [item for item in expected['items'] if item['id'] not in consumed]
        if case in EQUIP_CASES:
            expected.update(primary=ids['gunId'], secondary=ids['gunId'])
        for item in expected['items']:
            if item['id'] == ids['tailId']: item['amount'] = 0
            if item['id'] == ids['gunId']:
                ammo = item['ammunition']
                if case in INSERT or case == 'firearm-rack': ammo.update(count=2, roundChambered=True, containsClip=True)
                elif case in ('firearm-eject', 'firearm-rack-eject-rack'): ammo.update(count=0, containsClip=False, roundChambered=False)
                elif case == 'firearm-reload': ammo['count'] = 2
                elif chamber: ammo.update(count=0 if case in UNLOAD_CASES else ids['tubeCapacity'], roundChambered=True)
                elif case == 'firearm-unload': ammo['count'] = 0
                else: return ['Unknown firearm case']
                if case == RETURN_EQUIP or case in REFUSAL_CASES:
                    item['container'] = 'root'
        outputs = [item for ident, item in after.items() if ident not in before]
        ejected = case in ('firearm-eject', 'firearm-smart-reload')
        grouped = case == 'firearm-rack-eject-rack'
        count = 2 if grouped else 1 if ejected else 2 if case == 'firearm-unload' else 0
        if case in UNLOAD_CASES:
            count = ids['tubeCapacity']
        if len(outputs) != count:
            return ['Native magazine/round output count differs']
        if grouped and sorted(item['type'] for item in outputs) != sorted([ids['magazineType'], ids['ammoType']]):
            return ['Grouped native outputs require one exact clip and one individual round']
        for item in outputs:
            clip = ejected or grouped and item['type'] == ids['magazineType']
            required = {'id', 'type', 'container', 'favorite', 'condition'}
            if clip: required.add('count')
            if (set(item) != required or item['container'] != 'root' or item['favorite'] is not False
                    or type(item['condition']) is not int or item['condition'] <= 0
                    or item['id'] in (ids['bagId'], ids['otherBagId'])
                    or item['type'] != (ids['magazineType'] if clip else ids['ammoType'])
                    or clip and item['count'] != (2 if grouped else 1 if case == 'firearm-smart-reload' else 3)):
                return ['Native exact firearm output type, ammunition or ownership differs']
        expected['items'].extend(outputs); expected['items'].sort(key=lambda item: item['id'])
        if result != expected:
            return ['Exact firearm return, native ammunition, paid inputs, decoy, restored hands or tail differs']
        return []
    except (KeyError, TypeError, ValueError):
        return ['Malformed firearm restoration result']


def native_errors(row, kind, ident):
    if (row['type'] != kind or row['itemId'] != ident or row['started'] is not True or row['completed'] is not True
            or type(row['nativeSource']) is not str or not row['nativeSource'].endswith(kind + '.lua')
            or type(row['nativeRef']) is not str or row['nativeRef'] in ('', 'nil')
            or row['performRef'] != row['nativeRef'] or type(row['runningTicks']) is not int or row['runningTicks'] <= 0
            or any(type(row[key]) not in (int, float) or not isfinite(row[key]) for key in ('startedAt', 'finishedAt', 'elapsedMs'))
            or row['elapsedMs'] <= 0 or row['finishedAt'] - row['startedAt'] != row['elapsedMs']):
        return ['Genuine native firearm animation start, elapsed execution or completion missing']
    return []


def chamber_xp_errors(witness, ids):
    # One tube-load roll and one separate chamber roll can each grant at most
    # one XP with the fixture's unboosted skill. Both native rolls can miss.
    if (ids['case'] not in CHAMBER_CASES or witness['case'] != ids['case']
            or witness['level'] != ids['reloadLevel'] or witness['before'] != ids['reloadXP']
            or type(witness['after']) not in (int, float) or not isfinite(witness['after'])
            or not 0 <= witness['after'] - witness['before'] <= 2):
        return ['Unboosted native chamber/reload XP receipt differs']
    return []


def chamber_errors(row, ids, selection):
    body, child, gate = row['bodyNative'], row['childNative'], row['returnGate']
    errors = native_errors(child, 'ISChamberRound', ids['gunId'])
    if (child['sameOperation'] is not True or child['initiallyQueued'] is not False or child['nativeRef'] == body['nativeRef']
            or not body['startedAt'] < child['startedAt'] < child['finishedAt'] or body['finishedAt'] > child['finishedAt']
            or child['tubeAtStart'] != ids['tubeCapacity'] or child['chamberedAtStart'] is not False
            or child['spareAtStart'] not in ids['bulletIds']
            or any(action['type'] in ('ISChamberRound', 'ISRackFirearm') for action in row['actions'])):
        errors.append('Native chamber child must follow the exact loaded tube with one seeded spare round')
    shotgun_hands = dict(primary=ids['gunId'], secondary=ids['gunId'], canonicalPrimary=True)
    if any(action[boundary] != shotgun_hands for action in (body, child) for boundary in ('handsAtStart', 'handsAtFinish')):
        errors.append('Exact borrowed shotgun must occupy both hands throughout native reload and chambering')
    transfers = [item for item in row['diagnostics']['transfers'] if item['itemId'] == ids['gunId']]
    tail = row['tailGate']
    final_hands = (shotgun_hands if ids['case'] in EQUIP_CASES
                   else dict(primary=ids['primaryId'], secondary=ids['secondaryId'], canonicalPrimary=True))
    if (gate['childCompleted'] is not True or not child['finishedAt'] <= gate['at'] <= tail['at']
            or len(transfers) < 2 or (gate['source'], gate['destination']) != (transfers[1]['source'], transfers[1]['destination'])
            or tail['hands'] != final_hands):
        errors.append('Exact shotgun return or tail hands differ after native chamber completion')
    if selection['kind'] == 'mp':
        started = child['startedReceipt']; terminal = child['terminalReceipt']
        fields = {'protocol', 'player', 'transaction', 'kind', 'token', 'state'}
        if (set(started) != fields or started['protocol'] != 1 or started['kind'] != 'ISChamberRound'
                or started['state'] != 'started' or type(started['player']) is not int or started['player'] < 0
                or type(started['transaction']) is not int or not -128 <= started['transaction'] <= 127 or started['transaction'] == 0
                or type(started['token']) is not str or str(UUID(started['token'])) != started['token'].lower()
                or terminal != dict(started, state='completed') or gate['childTerminal'] != 'completed'):
            errors.append('Host return requires accepted and completed receipts for the same native chamber episode')
    elif 'startedReceipt' in child or 'terminalReceipt' in child or 'childTerminal' in gate:
        errors.append('Unexpected Host chamber receipt in single-player')
    errors.extend(chamber_xp_errors(row['chamberXP'], ids))
    return errors


def reselection_errors(row, ids, selection):
    errors = []
    unload = ids['case'] in UNLOAD_CASES
    refused = ids['case'] in REFUSAL_CASES
    expected_callback = 'onUnloadBulletsFromFirearm' if unload else 'OnTwoHandsEquip'
    ident = ids['gunId']
    transfers = row['diagnostics']['transfers']
    gate, tail = row['returnGate'], row['tailGate']
    chosen, equip = row['reselection'], row['secondEquip']
    gun_hands = dict(primary=ident, secondary=ident, canonicalPrimary=True)

    root, bag = gate['source'], gate['destination']
    if not refused:
        endpoints = [(bag, root), (root, bag), (bag, root)]
        if unload:
            endpoints.append((root, bag))
        if (type(root) is not str or not root or type(bag) is not str or not bag or root == bag
                or [(item['source'], item['destination']) for item in transfers] != endpoints
                or any(item['itemId'] != ident for item in transfers)
                or len({item['nativeRef'] for item in transfers}) != len(transfers)):
            errors.append('Reselection requires the exact ordered shotgun pickup and return transfers')
    delta = chosen['delta']
    after_gate = gate['at'] <= chosen['at'] if refused else gate['at'] < chosen['at']
    if (len(transfers) < 2 or chosen['callback'] != expected_callback or chosen['itemId'] != ident
            or any(chosen[key] != transfers[1][key] for key in ('source', 'destination', 'nativeRef'))
            or type(delta) not in (int, float) or not 0 <= delta < 1 or (not refused and delta == 0)
            or type(chosen['at']) not in (int, float)
            or not after_gate or not chosen['at'] < equip['startedAt']
            or any(action['type'] in ('ISDrinkFluidAction', 'ISUnloadBulletsFromFirearm') for action in row['actions'])):
        errors.append('Exact second menu selection must occur during the first native return before the independent drink')
    errors.extend(native_errors(equip, 'ISEquipWeaponAction', ident))
    # In SP perform ends before complete swaps the hands. On Host the
    # authority has already equipped the gun by the end of client perform.
    original = dict(primary=ids['primaryId'], secondary=ids['secondaryId'], canonicalPrimary=True)
    at_perform = gun_hands if selection['kind'] == 'mp' else original
    if equip['handsAtStart'] != original or equip['handsAtFinish'] != at_perform:
        errors.append('Second equip did not start with the restored hands or finish perform in the native grip')
    # Both modes must show the exact new grip at the next action. For
    # explicit Equip, chamber_errors checks the hands at the independent drink.
    native_refs = {row['bodyNative']['nativeRef'], row['childNative']['nativeRef']}
    if equip['nativeRef'] in native_refs:
        errors.append('Second native equip reused a reload or chamber action')
    if unload:
        action = row['secondUnload']
        errors.extend(native_errors(action, 'ISUnloadBulletsFromFirearm', ident))
        if (action['nativeRef'] in native_refs or action['nativeRef'] == equip['nativeRef']
                or not equip['finishedAt'] <= action['startedAt'] < action['finishedAt'] <= tail['at']
                or any(action[boundary] != gun_hands for boundary in ('handsAtStart', 'handsAtFinish'))):
            errors.append('Exact native unload must follow second equip and hold both hands through completion before the tail')
    elif 'secondUnload' in row or equip['finishedAt'] > tail['at']:
        errors.append('Second native equip must finish before the independent tail')
    return errors


def refusal_errors(row, ids, selection):
    case = ids['case']
    if selection['kind'] != 'mp':
        return ['Native return refusal requires a Host authority']
    errors = []
    refusal = row['refusal']
    capacity, entry, returned, blocked = (refusal[key] for key in ('capacity', 'entry', 'returned', 'blocked'))
    ident = ids['gunId']
    expected_capacity = dict(case=case, item=ident, bag=ids['bagId'], before=18, after=0, denied=True)
    if (capacity != expected_capacity or capacity['denied'] is not True
            or any(type(capacity[key]) is not int for key in ('item', 'bag', 'before', 'after'))):
        errors.append('Host refusal requires verified capacity loss in the exact original worn bag')
    transfers = row['diagnostics']['transfers']
    if len(transfers) != 2:
        return errors + ['Refusal requires exactly one shotgun pickup and one rejected return']
    pickup, rejected = transfers
    gate = row['returnGate']
    root, bag = gate['source'], gate['destination']
    if (type(root) is not str or not root or type(bag) is not str or not bag or root == bag
            or any(type(item['itemId']) is not int or item['itemId'] != ident for item in transfers)
            or (pickup['source'], pickup['destination']) != (bag, root)
            or (rejected['source'], rejected['destination']) != (root, bag)
            or type(rejected['nativeRef']) is not str or rejected['nativeRef'] in ('', 'nil', pickup['nativeRef'])
            or type(rejected['progress']) is not bool
            or any(type(rejected[key]) is not int for key in ('startedSourceCount', 'startedDestinationCount'))
            or (rejected['startedSourceCount'], rejected['startedDestinationCount']) != (1, 0)
            or {'performed', 'finishSourceCount', 'finishDestinationCount'}.intersection(rejected)):
        errors.append('Refused native transfer must retain exact shotgun ownership with no perform or finish witness')

    expected_waiting = {REFUSED: False, REFUSED_EQUIP: 'ISEquipWeaponAction',
                        REFUSED_UNLOAD: 'ISUnloadBulletsFromFirearm'}[case]
    if (entry['nativeRef'] != rejected['nativeRef'] or returned['nativeRef'] != rejected['nativeRef']
            or type(entry['tx']) is not int or entry['tx'] == 0 or not -128 <= entry['tx'] <= 127
            or entry['current'] is not True or entry['rejected'] is not True or entry['done'] is not False
            or entry['root'] is not True or entry['waiting'] != expected_waiting
            or (case == REFUSED and entry['waiting'] is not False)
            or type(entry['tail']) is not int or entry['tail'] != ids['tailId']
            or type(returned['tx']) is not int or returned['tx'] != 0 or returned['ok'] is not True):
        errors.append('Native serverStop must clear the exact rejected transaction while retaining the queued drink')
    expected_blocked = dict(itemId=ident, itemType=ids['gunType'], state='blocked', reason='server')
    if blocked != expected_blocked or type(blocked['itemId']) is not int:
        errors.append('Missing exact server-blocked shotgun return before Keep')

    times = [gate['at']]
    if case in RESELECTION_CASES:
        chosen = row['reselection']
        times.append(chosen['at'])
        if (type(chosen['transaction']) is not int or chosen['transaction'] != entry['tx']
                or chosen['pending'] is not True):
            errors.append('Same-shotgun menu selection must wait behind the still-pending native return')
        next_at = row['secondEquip']['startedAt']
    else:
        if any(key in row for key in ('reselection', 'secondEquip', 'secondUnload')):
            errors.append('Refusal control requires a drink with no second firearm request')
        next_at = row['tailGate']['at']
    times.extend((entry['at'], returned['at'], next_at))
    if (any(type(at) not in (int, float) or not isfinite(at) for at in times)
            or times != sorted(times)):
        errors.append('Rejected native return must stop before the second equip or control drink starts')
    return errors


def evidence_errors(row, ids, selection):
    from .mod_tool_restoration_verifier import loan_transfer_errors, transfer_seen, NATIVE_TRANSFER_FIELDS
    if ids['case'] == 'firearm-rack-eject-rack':
        from .firearm_grouped_verifier import evidence_errors as check
        return check(row, ids, selection)
    if ids['case'] in STOP_CASES:
        from .firearm_stop_verifier import evidence_errors as check
        return check(row, ids, selection)
    try:
        case = ids['case']; held = case == 'firearm-radial-insert'
        smart = case == 'firearm-smart-reload'
        producer = ('SRMRadialMenu.weaponAction/Reload' if smart else 'ISFirearmRadialMenu.fillMenu/CInsertMagazine' if held
                    else 'ISInventoryPaneContextMenu.createMenu/' + CALLBACK[case])
        source = 'SRMSliceActions.lua' if smart else 'ISFirearmRadialMenu.lua' if held else 'ActionQueueFirearmRestoration.lua'
        if (row['case'] != case or row['before'] != ids['baseline'] or row['producer'] != producer
                or row['bodyType'] != BODY[case] or row['bodyItemId'] != ids['gunId']
                or row['selectedGunId'] != ids['gunId'] or row['selectedMagazineId'] != ids.get('magazineId', False)
                or row['jamMultiplier'] != 0 or row['menuExact'] is not True or row['noP4'] is not True
                or not row['menuSource'].endswith(source) or not row['bodySource'].endswith(BODY[case] + '.lua')
                or row['bodyProgress'] is not True or row['bodyDuration'] != -1 or row['tailProgress'] is not True
                or row['editor'] is not selection.get('options', {}).get('queue_editor_enabled', True)
                or type(row['editorTicks']) is not int or row['editorTicks'] <= 0 or row['diagnostics']['blocked']):
            return ['Actual firearm menu, exact native animation body, editor, independent tail or no-P4 evidence differs']
        errors = native_errors(row['bodyNative'], BODY[case], ids['gunId'])
        gate = row['tailGate']
        returned = case != RETURN_EQUIP and case not in REFUSAL_CASES
        if gate['gunReturned'] is not returned or gate['childCompleted'] is not True:
            errors.append('Independent tail overtook firearm return or native child')
        if case in INSERT:
            child = row['childNative']
            errors.extend(native_errors(child, 'ISRackFirearm', ids['gunId']))
            if (child['sameOperation'] is not True or child['initiallyQueued'] is not False
                    or gate['at'] < child['finishedAt']
                    or any(action['type'] == 'ISRackFirearm' for action in row['actions'])):
                errors.append('Real dynamically inserted native rack child lost operation ancestry or tail order')
        elif case in CHAMBER_CASES:
            errors.extend(chamber_errors(row, ids, selection))
        elif 'childNative' in row:
            errors.append('Unexpected native firearm child evidence')
        actions = row['actions']
        if sum(action['type'] == BODY[case] for action in actions) != 1:
            errors.append('Exact native firearm body missing or duplicated')
        if smart: errors.extend(chain_errors(row, ids))
        transfers = row['diagnostics']['transfers']
        if case in RESELECTION_CASES:
            errors.extend(reselection_errors(row, ids, selection))
        if case in REFUSAL_CASES:
            errors.extend(refusal_errors(row, ids, selection))
            transfers = transfers[:1]
        elif case not in RETURN_CASES:
            errors.extend(loan_transfer_errors(row, ids, [] if held else [ids['gunId']]))
        if any(not NATIVE_TRANSFER_FIELDS.issubset(transfer) or not transfer_seen(transfer)
               for transfer in transfers):
            errors.append('Firearm pickup/return requires the genuine exact native transfer lifecycle witness')
        consumed = {ids['magazineId']} if case in INSERT else set(ids['bulletIds']) if case == 'firearm-reload' else set()
        for ident in consumed:
            pickups = [transfer for transfer in row['diagnostics']['transfers'] if transfer['itemId'] == ident]
            if len(pickups) != 1 or not transfer_seen(pickups[0]) or pickups[0]['source'] == pickups[0]['destination']:
                errors.append('Exact consumed firearm input lacks genuine pickup or was incorrectly returned')
        allowed = consumed | (set() if held else {ids['gunId']})
        if any(transfer['itemId'] not in allowed for transfer in row['diagnostics']['transfers']):
            errors.append('Held firearm, same-type decoy or unrelated item unexpectedly transferred')
        return errors
    except (KeyError, TypeError, ValueError):
        return ['Malformed native firearm restoration evidence']


def chain_errors(row, ids):
    """One actual SmartRadial closure, uninterrupted borrowed gun and one restoration."""
    errors = []
    try:
        eject, insert, child = row['ejectNative'], row['bodyNative'], row['childNative']
        errors.extend(native_errors(eject, 'ISEjectMagazine', ids['gunId']))
        if (not row['builderSource'].endswith('SRMSliceActions.lua') or eject['sameOperation'] is not True
                or eject['finishedAt'] > insert['startedAt'] or insert['finishedAt'] > child['startedAt']):
            errors.append('Actual SmartRadial builder, shared eject/insert operation or native chain order differs')
        # Native primary equip can clear the other hand. Keep that actual grip
        # through all dependent bodies and recover the original by the tail.
        held = eject['handsAtStart']
        if held['secondary'] is not False and held['secondary'] != ids['secondaryId']:
            errors.append('Unexpected secondary hand after native temporary equip')
        expected_hands = dict(primary=ids['gunId'], secondary=held['secondary'], canonicalPrimary=True)
        for native in (eject, insert, child):
            if any(native[boundary] != expected_hands for boundary in ('handsAtStart', 'handsAtFinish')):
                errors.append('Borrowed grip changed between dependent native bodies')
        initial = [action for action in row['actions'] if action['type'] in ('ISEjectMagazine', 'ISInsertMagazine')]
        if (len(initial) != 2 or [action['type'] for action in initial] != ['ISEjectMagazine', 'ISInsertMagazine']
                or any(action['itemId'] != ids['gunId'] for action in initial)):
            errors.append('Actual combined gesture must queue exact eject then insert once')
        gate = row['returnGate']
        transfers = [item for item in row['diagnostics']['transfers'] if item['itemId'] == ids['gunId']]
        if (gate['childCompleted'] is not True or gate['at'] < child['finishedAt'] or len(transfers) != 2
                or gate['source'] != transfers[-1]['source'] or gate['destination'] != transfers[-1]['destination']):
            errors.append('Exact bag return began before the native child or used different endpoints')
        equips = row['equipStarts']
        grip = [item for item in equips if item['itemId'] == ids['gunId']]
        restored = [item for item in equips if item['itemId'] == ids['primaryId']]
        if (len(grip) != 1 or len(restored) != 1 or grip[0]['primary'] is not True or grip[0]['twoHands'] is not False
                or restored[0]['primary'] is not True or restored[0]['twoHands'] is not False
                or restored[0]['at'] < child['finishedAt']
                or any(item['itemId'] not in (ids['gunId'], ids['primaryId'], ids['secondaryId']) for item in equips)
                or sum(item['itemId'] == ids['secondaryId'] for item in equips) > 1):
            errors.append('Combined borrowed firearm grip and original hand restoration must execute once after the child')
        if row['tailGate']['hands'] != dict(primary=ids['primaryId'], secondary=ids['secondaryId'], canonicalPrimary=True):
            errors.append('Independent tail started before original exact hands were restored')
        return errors
    except (KeyError, TypeError, ValueError):
        return ['Malformed combined SmartRadial native chain evidence']
