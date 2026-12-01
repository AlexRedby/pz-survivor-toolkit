"""Independent menu selections must share only the naturally retained exact gun loan."""
from copy import deepcopy
from math import isfinite

CASE = 'firearm-rack-eject-rack'
KINDS = ['ISRackFirearm', 'ISEjectMagazine', 'ISRackFirearm']
CALLBACKS = ['onRackGun', 'onEjectMagazine', 'onRackGun']


def number(value):
    return type(value) in (int, float) and isfinite(value)


def boundary_errors(ids, snapshot, ordinal):
    from .mod_tool_restoration_verifier import row_map
    try:
        before, after = row_map(ids['baseline']), row_map(snapshot)
        expected = deepcopy(ids['baseline'])
        if snapshot['primary'] != ids['gunId'] or snapshot['secondary'] not in (False, ids['secondaryId']):
            return ['Grouped paid boundary lost the borrowed gun grip']
        expected.update(primary=ids['gunId'], secondary=snapshot['secondary'])
        for item in expected['items']:
            if item['id'] == ids['gunId']:
                item['container'] = 'root'
                item['ammunition'].update(count=3 if ordinal == 1 else 2 if ordinal == 2 else 0,
                                          containsClip=ordinal < 3, roundChambered=ordinal > 1)
        outputs = [item for ident, item in after.items() if ident not in before]
        if len(outputs) != (1 if ordinal == 3 else 0):
            return ['Grouped paid boundary has premature or missing native outputs']
        for item in outputs:
            if (set(item) != {'id', 'type', 'container', 'favorite', 'condition', 'count'}
                    or item['type'] != ids['magazineType'] or item['count'] != 2
                    or item['container'] != 'root' or item['favorite'] is not False
                    or type(item['condition']) is not int or item['condition'] <= 0
                    or item['id'] in (ids['bagId'], ids['otherBagId'])):
                return ['Grouped paid eject must produce one new exact two-round clip in pockets']
        expected['items'].extend(outputs); expected['items'].sort(key=lambda item: item['id'])
        return [] if snapshot == expected else ['Grouped running boundary lacks paid preparation/preceding ammunition or changed unrelated gear']
    except (KeyError, TypeError, ValueError):
        return ['Malformed grouped physical boundary']


def evidence_errors(row, ids, selection):
    from .firearm_restoration_verifier import native_errors
    from .mod_tool_restoration_verifier import loan_transfer_errors, transfer_seen, NATIVE_TRANSFER_FIELDS, row_map
    errors = []
    try:
        if (row['case'] != CASE or row['before'] != ids['baseline']
                or row['producer'] != 'ISInventoryPaneContextMenu.createMenu/' + ','.join(CALLBACKS)
                or row['bodyType'] != KINDS[0] or row['bodyItemId'] != ids['gunId']
                or row['selectedGunId'] != ids['gunId'] or row['selectedMagazineId'] is not False
                or row['jamMultiplier'] != 0 or row['menuExact'] is not True or row['noP4'] is not True
                or not row['menuSource'].endswith('ActionQueueFirearmRestoration.lua')
                or not row['bodySource'].endswith('ISRackFirearm.lua')
                or row['bodyProgress'] is not True or row['bodyDuration'] != -1 or row['tailProgress'] is not True
                or row['editor'] is not selection.get('options', {}).get('queue_editor_enabled', True)
                or type(row['editorTicks']) is not int or row['editorTicks'] <= 0 or row['diagnostics']['blocked']):
            return ['Grouped actual native menus, body, independent tail, editor or no-P4 evidence differs']
        natives, choices = row['groupedNative'], row['menuChoices']
        if len(natives) != 3 or len(choices) != 3:
            return ['Grouped case requires three separately selected native bodies']
        if (len({item['actionRef'] for item in natives}) != 3 or len({item['nativeRef'] for item in natives}) != 3
                or any(type(item['actionRef']) is not str or not item['actionRef']
                       or type(item['operationRef']) is not str or item['operationRef'] in ('', 'nil') for item in natives)):
            errors.append('Grouped native action identities must be distinct and carry real operation identities')
        grip = natives[0]['handsAtStart']
        if grip['secondary'] not in (False, ids['secondaryId']): errors.append('Grouped native grip changed unrelated secondary hand')
        expected_hands = dict(primary=ids['gunId'], secondary=grip['secondary'], canonicalPrimary=True)
        receipts = []
        for ordinal, (native, choice, kind, callback) in enumerate(zip(natives, choices, KINDS, CALLBACKS), 1):
            errors.extend(native_errors(native, kind, ids['gunId']))
            if (native['ordinal'] != ordinal or not native['performSource'].endswith(kind + '.lua')
                    or any(native[boundary] != expected_hands for boundary in ('handsAtStart', 'handsAtFinish'))
                    or ordinal > 1 and natives[ordinal - 2]['finishedAt'] > native['startedAt']):
                errors.append('Grouped native order, genuine callbacks or uninterrupted borrowed grip differs')
            if (choice['ordinal'] != ordinal or choice['callback'] != callback or choice['type'] != kind
                    or choice['itemId'] != ids['gunId'] or choice['actionRef'] != native['actionRef']
                    or choice['available'] is not True or choice['before'] != ids['baseline']
                    or not choice['menuSource'].endswith('ActionQueueFirearmRestoration.lua')):
                errors.append('Each grouped body must originate in an available real separate menu choice before pickups')
            paid = native['paidRunning']
            if (paid['current'] is not True or paid['started'] is not True or paid['nativeRef'] != native['nativeRef']
                    or not number(paid['at']) or not native['startedAt'] <= paid['at'] <= native['finishedAt']):
                errors.append('Grouped paid boundary must belong to the still-running exact native allocation')
            errors.extend(boundary_errors(ids, paid['snapshot'], ordinal))
            if selection.get('kind') == 'mp':
                receipt = paid['receipt']; receipts.append(receipt['token'])
                if (receipt['protocol'] != 1 or receipt['state'] != 'started' or receipt['kind'] != kind
                        or type(receipt['player']) is not int or receipt['player'] < 0
                        or type(receipt['transaction']) is not int or not -128 <= receipt['transaction'] <= 127 or receipt['transaction'] == 0
                        or type(receipt['token']) is not str or len(receipt['token']) != 36):
                    errors.append('Grouped Host running boundary lacks an exact native Started receipt')
                authority = native['authorityPaid']
                if (authority['case'] != CASE or authority['ordinal'] != ordinal or authority['authority'] is not True
                        or not number(authority['at'])):
                    errors.append('Grouped Host independent paid authority boundary differs')
                errors.extend(boundary_errors(ids, authority['snapshot'], ordinal))
                if authority['snapshot'] != paid['snapshot']:
                    errors.append('Grouped Host and owner paid physical boundary identities differ')
            elif 'authorityPaid' in native or 'receipt' in paid:
                errors.append('SP grouped case contains unexpected Host boundary evidence')
        if receipts and len(set(receipts)) != 3: errors.append('Grouped Host native transactions reused an allocation token')
        initial = [action for action in row['actions'] if action['type'] in set(KINDS)]
        if [action['type'] for action in initial] != KINDS or any(action['itemId'] != ids['gunId'] for action in initial):
            errors.append('Three independent selections must initially queue exact rack, eject, rack without hidden bodies')
        finish = natives[-1]['finishedAt']; gate = row['returnGate']; tail = row['tailGate']
        transfers = row['diagnostics']['transfers']
        errors.extend(loan_transfer_errors(row, ids, [ids['gunId']]))
        if (len(transfers) != 2 or any(item['itemId'] != ids['gunId'] or not NATIVE_TRANSFER_FIELDS.issubset(item)
                                     or not transfer_seen(item) for item in transfers)):
            errors.append('Grouped exact gun requires one genuine pickup and one return; unrelated slots must not transfer')
        if (gate['allCompleted'] is not True or not number(gate['at']) or gate['at'] < finish
                or gate['source'] != transfers[-1]['source'] or gate['destination'] != transfers[-1]['destination']):
            errors.append('Grouped exact return began before the last native rack or used different endpoints')
        if (tail['gunReturned'] is not True or tail['childCompleted'] is not True or not number(tail['at'])
                or tail['at'] < gate['at'] or tail['hands'] != dict(primary=ids['primaryId'], secondary=ids['secondaryId'], canonicalPrimary=True)):
            errors.append('Grouped independent tail must follow exact bag return and original hand restoration')
        equips = row['equipStarts']; gun = [item for item in equips if item['itemId'] == ids['gunId']]
        original = [item for item in equips if item['itemId'] == ids['primaryId']]
        if (len(gun) != 1 or len(original) != 1 or gun[0]['primary'] is not True or gun[0]['twoHands'] is not False
                or original[0]['primary'] is not True or original[0]['twoHands'] is not False
                or gun[0]['at'] > natives[0]['startedAt'] or not finish <= original[0]['at'] <= tail['at']
                or any(item['itemId'] not in (ids['gunId'], ids['primaryId'], ids['secondaryId']) for item in equips)
                or sum(item['itemId'] == ids['secondaryId'] for item in equips) > 1):
            errors.append('Grouped native gun equip and original hand restoration must execute once around all bodies')
        paid_clip = [item for item in row_map(natives[2]['paidRunning']['snapshot']).values() if item['type'] == ids['magazineType']]
        final_clip = [item for item in row_map(row['after']).values() if item['type'] == ids['magazineType']]
        if paid_clip != final_clip: errors.append('Grouped eject output identity changed before the final receipt')
        return errors
    except (KeyError, TypeError, ValueError, IndexError):
        return ['Malformed grouped native firearm evidence']
