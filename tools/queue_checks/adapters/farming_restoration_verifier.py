"""Verify native farming world effects, paid exact tools and real menu loans."""
from math import isfinite
from .fishing_restoration_verifier import rows, close, binary32

CASES = ('farming-water', 'farming-water-control', 'farming-fertilize', 'farming-compost', 'farming-remove', 'farming-cure-mildew', 'farming-cure-flies')
TYPES = dict(zip(CASES, ('Base.WaterBottle', 'Base.WaterBottle', 'Base.Fertilizer', 'Base.CompostBag', 'Base.Shovel', 'Base.GardeningSprayMilk', 'Base.GardeningSprayCigarettes')))
CALLBACKS = dict(zip(CASES, ('onWater', 'onWater', 'onFertilize', 'onCompost', 'onShovel', 'onMildewCure', 'onFliesCure')))
BODY = dict(zip(CASES, ('ISWaterPlantAction', 'ISWaterPlantAction', 'ISFertilizeAction', 'ISFertilizeAction', 'ISShovelAction', 'ISCurePlantAction', 'ISCurePlantAction')))


BASE_CASES = CASES
CANCEL = ('farming-water-cancel', 'farming-water-cancel-force', 'farming-water-cancel-choice')
CASES += ('farming-dig', 'farming-add-compost', 'farming-compost-last-use', *CANCEL)
for case, kind, callback, body in (
        ('farming-dig', 'Base.Shovel', 'onPlow', 'ISPlowAction'),
        ('farming-add-compost', 'Base.CompostBag', 'onAddCompost', 'ISAddCompost'),
        ('farming-compost-last-use', 'Base.CompostBag', 'onCompost', 'ISFertilizeAction'),
        *((case, 'Base.WaterBottle', 'onWater', 'ISWaterPlantAction') for case in CANCEL)):
    TYPES[case], CALLBACKS[case], BODY[case] = kind, callback, body


def water(case):
    return case.startswith('farming-water')


def producer(case):
    if case == 'farming-dig': return 'ISWorldObjectContextMenu.createMenu/onPlow/farmingPlot.create'
    if case == 'farming-add-compost': return 'ISWorldObjectContextMenu.createMenu/onAddCompost'
    return 'ISFarmingMenu.doFarmingMenu2/' + CALLBACKS[case]


def plant_seed(case):
    if case in ('farming-dig', 'farming-add-compost'): return False
    return dict(state='seeded', type='Tomato', water=40, fertilizer=0, compost=False, mildew=30, flies=30)


def seed_errors(ids):
    try:
        case = ids['case']; before = ids['baseline']; items = rows(before)
        keys = ['bagId', 'otherBagId', 'inputId', 'decoyId', 'tailId', 'primaryId', 'secondaryId']
        if case == 'farming-water-cancel-choice': keys.append('manualId')
        values = [ids[k] for k in keys]
        if (case not in CASES or ids['kind'] not in ('sp', 'mp') or any(type(v) is not int or v <= 0 for v in values) or len(set(values)) != len(values)
                or before['case'] != case or before['bagId'] != ids['bagId'] or before['otherBagId'] != ids['otherBagId']
                or before['worn'] is not True or before['otherWorn'] is not True
                or before['primary'] != ids['primaryId'] or before['secondary'] != ids['secondaryId']
                or type(ids['skill']) is not int or not 0 <= ids['skill'] <= 10
                or not close(ids['waterDose'], .2)
                or any(type(ids['farm'][k]) is not int for k in ('x', 'y', 'z'))
                or before['plant'] != plant_seed(case)
                or before.get('compostLevel', False) != (97.5 if case == 'farming-add-compost' else False)):
            return ['Farming exact seed identities, native dose or world baseline differ']
        expected = {'inputId': (TYPES[case], 'root' if water(case) else 'bag'),
                    'decoyId': (TYPES[case], 'other'), 'tailId': ('Base.WaterBottle', 'root'),
                    'secondaryId': ('Base.Pencil', 'root'), 'primaryId': ('Base.Book', 'root')}
        if case == 'farming-water-cancel-choice': expected['manualId'] = ('Base.Magazine', 'root')
        if case == 'farming-add-compost' and (any(type(ids['composter'][k]) is not int for k in ('x', 'y', 'z', 'index'))
                or {k: ids['composter'][k] for k in ('x', 'y', 'z')} != ids['farm']):
            return ['Exact native composter seed identity differs']
        if set(items) != {ids[key] for key in expected}: return ['Farming seed contains foreign items of owned types']
        for key, (kind, origin) in expected.items():
            item = items[ids[key]]
            if item['type'] != kind or item['container'] != origin or item['favorite'] is not True:
                return ['Farming exact selected input, favorite or separate origin differs']
        if not close(items[ids['tailId']]['amount'], 1): return ['Independent farming native tail seed differs']
        for key in ('inputId', 'decoyId'):
            item = items[ids[key]]
            if water(case):
                if not close(item['amount'], 1): return ['Pocket water control quantity differs']
            elif case not in ('farming-remove', 'farming-dig'):
                last = case == 'farming-compost-last-use' and key == 'inputId'
                if (type(item['uses']) is not int or item['uses'] < (1 if last else 2) or last and item['uses'] != 1
                        or type(item['useDelta']) not in (int, float) or not isfinite(item['useDelta']) or not 0 < item['useDelta'] <= 1):
                    return ['Farming final-use/full native charge seed differs']
                if (not close(item['delta'], item['useDelta'] if last else 1)
                        or not close(item['delta'], binary32(item['uses'] * item['useDelta']))):
                    return ['Farming paid drainable must start full with native discrete uses']
        return []
    except (KeyError, TypeError, ValueError): return ['Malformed farming seed']


def result_errors(ids, result, *, authority):
    try:
        case = ids['case']; before = ids['baseline']; initial = rows(before); after = rows(result)
        errors = []
        if (result.get('authority') is not authority or any(result[k] != before[k] for k in
                ('case', 'bagId', 'otherBagId', 'worn', 'otherWorn', 'secondary'))):
            errors.append('Farming original hands, exact bags or authority differ')
        primary = (ids['inputId'] if case in ('farming-water-control', 'farming-water-cancel')
                   else ids['manualId'] if case == 'farming-water-cancel-choice' else before['primary'])
        if result['primary'] != primary: errors.append('Farming primary hand differs from enabled/control contract')
        water_uses = 2 if ids['kind'] == 'mp' and case not in CANCEL else 1
        if result.get('compostLevel', False) != (100 if case == 'farming-add-compost' else False):
            errors.append('Exact native composter level differs')
        if case != 'farming-compost-last-use' and set(after) != set(initial): errors.append('Farming exact physical item conservation differs')
        for ident, item in initial.items():
            expected = dict(item)
            if ident == ids['tailId']: expected['amount'] = 1 if case in CANCEL else 0
            elif ident == ids['inputId']:
                if case == 'farming-compost-last-use':
                    if ident in after: errors.append('Final-use crop compost input survived native consumption')
                    continue
                if water(case):
                    current = after.get(ident, {})
                    if not close(current.get('amount'), item['amount'] - ids['waterDose'] * water_uses):
                        errors.append('Native water update/complete dose differs for this mode')
                    expected['amount'] = current.get('amount')
                elif case not in ('farming-remove', 'farming-dig'):
                    expected['uses'] = item['uses'] - 1
                    expected['delta'] = binary32(expected['uses'] * item['useDelta'])
            if expected != after.get(ident): errors.append('Farming exact input origin, debit, decoy or hand item changed')
        if case == 'farming-compost-last-use':
            added = [item for ident, item in after.items() if ident not in initial]
            if (len(added) != 1 or len(after) != len(initial) or added[0]['type'] != 'Base.EmptySandbag'
                    or added[0]['container'] != 'root' or added[0]['count'] != 1):
                errors.append('Final-use crop compost must leave exactly its native empty bag in root')
        expected = dict(before['plant']) if before['plant'] else False
        if water(case): expected['water'] = 40 + 10 * water_uses
        elif case == 'farming-fertilize': expected['fertilizer'] = 1
        elif case in ('farming-compost', 'farming-compost-last-use'): expected['compost'] = True
        elif case == 'farming-dig': expected = dict(state='plow', type='none', water=0, fertilizer=0, compost=False, mildew=0, flies=0)
        elif case == 'farming-remove': expected = False
        elif case == 'farming-cure-mildew': expected['mildew'] = max(0, 30 - 10 - ids['skill'])
        elif case == 'farming-cure-flies': expected['flies'] = max(0, 30 - 10 - ids['skill'])
        if result['plant'] != expected: errors.append('Native farming exact world effect differs')
        return errors
    except (KeyError, TypeError, ValueError): return ['Malformed farming physical result']


def evidence_errors(row, ids, selection):
    try:
        from .mod_tool_restoration_verifier import loan_transfer_errors, NATIVE_TRANSFER_FIELDS, transfer_seen
        case = ids['case']; duration = row['bodyDuration']; errors = []
        if (row['case'] != case or ids['kind'] != selection.get('kind', ids['kind']) or row['before'] != ids['baseline'] or row['bodyType'] != BODY[case]
                or row['producer'] != producer(case)
                or row['selectedInputId'] != ids['inputId'] or row['bodyItemId'] != ids['inputId']
                or row['menuExact'] is not True or not row['menuSource'].endswith('ISWorldObjectContextMenu.lua' if case == 'farming-add-compost' else 'ISFarmingMenu.lua')
                or row['pocketWater'] is not (water(case))
                or row['bodyProgress'] is not True or row['tailProgress'] is not (case not in CANCEL)
                or type(duration) not in (int, float) or not isfinite(duration) or duration <= 1
                or row['editor'] is not selection.get('options', {}).get('queue_editor_enabled', True)
                or type(row['editorTicks']) is not int or row['editorTicks'] <= 0
                or row['diagnostics']['blocked']):
            errors.append('Farming real menu, exact progressed body, editor or independent tail missing')
        if case == 'farming-water-control':
            control = row['control']
            if (control['entrypoint'] != 'RestorationContext.setRestoration'
                    or not control['source'].endswith('RestorationContext.lua')
                    or control['before'] is not True or control['during'] is not False or control['after'] is not True):
                errors.append('Native water control did not disable and restore the real character preference')
        elif row.get('control'):
            errors.append('Restoration-enabled farming unexpectedly bypassed automatic restoration')
        if case == 'farming-add-compost':
            get_up = row['getUp']
            if (not get_up['source'].endswith('ISContextMenu.lua') or get_up['callbackSource'] != row['menuSource']
                    or get_up['progressed'] is not True):
                errors.append('Composter requires the actual native get-up menu callback to produce its body')
        if case == 'farming-dig':
            cursor = row['cursor']
            if (not cursor['source'].endswith('farmingPlot.lua') or cursor['inputId'] != ids['inputId']
                    or cursor['valid'] is not True or any(cursor[k] != ids['farm'][k] for k in ('x', 'y', 'z'))):
                errors.append('Dig requires the real exact native plot cursor create')
        if case in CANCEL:
            errors.extend(cancellation_errors(row, ids, selection))
        if case == 'farming-compost-last-use':
            replacement = row['replacement']; added = set(rows(row['after'])) - set(rows(ids['baseline']))
            if (replacement['inputId'] != ids['inputId'] or added != {replacement['outputId']}
                    or not replacement['source'].endswith('ISFertilizeAction.lua') or row['bodyCommitted'] is not True):
                errors.append('Final-use crop replacement lacks the exact native committed output witness')
        transfers = row['diagnostics']['transfers']
        if water(case):
            if transfers: errors.append('Pocket native water control must not claim a bag loan')
        elif case == 'farming-compost-last-use':
            if (len(transfers) != 1 or transfers[0]['itemId'] != ids['inputId']
                    or not NATIVE_TRANSFER_FIELDS.issubset(transfers[0]) or not transfer_seen(transfers[0])
                    or any(type(transfers[0].get(k)) is not str or not transfers[0][k] for k in ('source', 'destination'))
                    or transfers[0]['source'] == transfers[0]['destination']):
                errors.append('Consumed crop compost needs one exact native pickup and no fabricated return')
        else:
            errors.extend(loan_transfer_errors(row, ids, [ids['inputId']]))
            if any(move['itemId'] != ids['inputId'] for move in transfers):
                errors.append('Native farming moved a decoy or unrelated item')
        return errors
    except (KeyError, TypeError, ValueError): return ['Malformed farming producer evidence']


def cancellation_errors(row, ids, selection):
    errors = []
    case = ids['case']; delta = row['cancelDelta']
    before = ids['baseline']; stopped = row['cancelBefore']; expected = dict(before, primary=ids['inputId'])
    stopped_input = rows(stopped)[ids['inputId']]
    expected['items'] = [dict(item, amount=stopped_input['amount']) if item['id'] == ids['inputId'] else dict(item) for item in before['items']]
    # A native water command can reach the crop after the inventory dose and
    # stop observation, including in SP. Final receipts still require exactly
    # the first paid world effect on the owner and authority.
    expected['plant'] = dict(before['plant'], water=stopped['plant']['water'])
    if (row['forceReequip'] is not (case != 'farming-water-cancel') or row['canceled'] is not True
            or row['cancelEntrypoint'] != 'ISBaseTimedAction.forceStop' or not row['cancelStopSource'].endswith('ISWaterPlantAction.lua')
            or type(delta) not in (int, float) or not isfinite(delta) or not 1/3 - .000001 <= delta < 2/3
            or row['cancelUses'] != 3 or row['cancelUsesUsed'] != 1 or row['cancelRemaining'] != 2
            or type(row['cancelNativeRef']) is not str or row['cancelNativeRef'] in ('', 'nil')
            or row['nativeStop'] is not True or row['nativeDrained'] is not True or row['nativeStopCleanup'] is not True
            or row['bodyCommitted'] is not False or stopped != expected or not close(stopped_input['amount'], .8)
            or stopped['plant']['water'] not in (before['plant']['water'], before['plant']['water'] + 10)):
        errors.append('Watering stop must follow exactly the first paid native step of an ongoing body')
    if case == 'farming-water-cancel-choice':
        choice = row['manualChoice']
        if (choice['inputId'] != ids['manualId'] or choice['producer'] != 'ISInventoryPaneContextMenu.createMenu/OnPrimaryWeapon'
                or not choice['source'].endswith(('ISInventoryPaneContextMenu.lua','ActionQueueTidyIntent.lua'))
                or choice['afterNativeStop'] is not True or choice['started'] is not True):
            errors.append('Later explicit primary choice lacks a real native menu equip after stop')
    elif row.get('manualChoice'):
        errors.append('Watering cancellation invented a later manual hand choice')
    terminal = row['cancelReceipts']
    if selection.get('kind', ids['kind']) == 'mp':
        started = row['cancelStarted']; identity = ('protocol', 'player', 'transaction', 'kind', 'token')
        if (started['state'] != 'started' or started['protocol'] != 1 or started['kind'] != BODY[case]
                or type(started['player']) is not int or started['player'] < 0
                or type(started['transaction']) is not int or not -128 <= started['transaction'] <= 127 or started['transaction'] == 0
                or type(started['token']) is not str or len(started['token']) != 36
                or len(terminal) != 1 or terminal[0]['state'] != 'canceled'
                or any(terminal[0][key] != started[key] for key in identity)):
            errors.append('Host watering stop requires the same admitted native canceled transaction')
    elif terminal or row.get('cancelStarted'):
        errors.append('SP watering stop invented Host admission receipts')
    return errors
