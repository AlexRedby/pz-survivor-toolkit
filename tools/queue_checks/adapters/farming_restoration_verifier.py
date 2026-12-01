"""Verify native farming world effects, paid exact tools and real menu loans."""
from math import isfinite
from .fishing_restoration_verifier import rows, close, binary32

CASES = ('farming-water', 'farming-water-control', 'farming-fertilize', 'farming-compost', 'farming-remove', 'farming-cure-mildew', 'farming-cure-flies')
TYPES = dict(zip(CASES, ('Base.WaterBottle', 'Base.WaterBottle', 'Base.Fertilizer', 'Base.CompostBag', 'Base.Shovel', 'Base.GardeningSprayMilk', 'Base.GardeningSprayCigarettes')))
CALLBACKS = dict(zip(CASES, ('onWater', 'onWater', 'onFertilize', 'onCompost', 'onShovel', 'onMildewCure', 'onFliesCure')))
BODY = dict(zip(CASES, ('ISWaterPlantAction', 'ISWaterPlantAction', 'ISFertilizeAction', 'ISFertilizeAction', 'ISShovelAction', 'ISCurePlantAction', 'ISCurePlantAction')))


def water(case):
    return case in ('farming-water', 'farming-water-control')


def seed_errors(ids):
    try:
        case = ids['case']; before = ids['baseline']; items = rows(before)
        keys = ['bagId', 'otherBagId', 'inputId', 'decoyId', 'tailId', 'primaryId', 'secondaryId']
        values = [ids[k] for k in keys]
        if (case not in CASES or ids['kind'] not in ('sp', 'mp') or any(type(v) is not int or v <= 0 for v in values) or len(set(values)) != len(values)
                or before['case'] != case or before['bagId'] != ids['bagId'] or before['otherBagId'] != ids['otherBagId']
                or before['worn'] is not True or before['otherWorn'] is not True
                or before['primary'] != ids['primaryId'] or before['secondary'] != ids['secondaryId']
                or type(ids['skill']) is not int or not 0 <= ids['skill'] <= 10
                or not close(ids['waterDose'], .2)
                or any(type(ids['farm'][k]) is not int for k in ('x', 'y', 'z'))
                or before['plant'] != dict(state='seeded', type='Tomato', water=40, fertilizer=0, compost=False, mildew=30, flies=30)):
            return ['Farming exact seed identities, native dose or world baseline differ']
        expected = {'inputId': (TYPES[case], 'root' if water(case) else 'bag'),
                    'decoyId': (TYPES[case], 'other'), 'tailId': ('Base.WaterBottle', 'root'),
                    'secondaryId': ('Base.Pencil', 'root'), 'primaryId': ('Base.Book', 'root')}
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
            elif case != 'farming-remove':
                if (type(item['uses']) is not int or item['uses'] <= 1 or not close(item['delta'], 1)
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
        primary = ids['inputId'] if case == 'farming-water-control' else before['primary']
        if result['primary'] != primary: errors.append('Farming primary hand differs from enabled/control contract')
        water_uses = 2 if ids['kind'] == 'mp' else 1
        if set(after) != set(initial): errors.append('Farming exact physical item conservation differs')
        for ident, item in initial.items():
            expected = dict(item)
            if ident == ids['tailId']: expected['amount'] = 0
            elif ident == ids['inputId']:
                if water(case):
                    current = after.get(ident, {})
                    if not close(current.get('amount'), item['amount'] - ids['waterDose'] * water_uses):
                        errors.append('Native water update/complete dose differs for this mode')
                    expected['amount'] = current.get('amount')
                elif case != 'farming-remove':
                    expected['uses'] = item['uses'] - 1
                    expected['delta'] = binary32(expected['uses'] * item['useDelta'])
            if expected != after.get(ident): errors.append('Farming exact input origin, debit, decoy or hand item changed')
        expected = dict(before['plant'])
        if water(case): expected['water'] = 40 + 10 * water_uses
        elif case == 'farming-fertilize': expected['fertilizer'] = 1
        elif case == 'farming-compost': expected['compost'] = True
        elif case == 'farming-remove': expected = False
        elif case == 'farming-cure-mildew': expected['mildew'] = max(0, 30 - 10 - ids['skill'])
        elif case == 'farming-cure-flies': expected['flies'] = max(0, 30 - 10 - ids['skill'])
        if result['plant'] != expected: errors.append('Native farming exact world effect differs')
        return errors
    except (KeyError, TypeError, ValueError): return ['Malformed farming physical result']


def evidence_errors(row, ids, selection):
    try:
        from .mod_tool_restoration_verifier import loan_transfer_errors
        case = ids['case']; duration = row['bodyDuration']; errors = []
        if (row['case'] != case or ids['kind'] != selection.get('kind', ids['kind']) or row['before'] != ids['baseline'] or row['bodyType'] != BODY[case]
                or row['producer'] != 'ISFarmingMenu.doFarmingMenu2/' + CALLBACKS[case]
                or row['selectedInputId'] != ids['inputId'] or row['bodyItemId'] != ids['inputId']
                or row['menuExact'] is not True or not row['menuSource'].endswith('ISFarmingMenu.lua')
                or row['pocketWater'] is not (water(case))
                or row['bodyProgress'] is not True or row['tailProgress'] is not True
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
        transfers = row['diagnostics']['transfers']
        if water(case):
            if transfers: errors.append('Pocket native water control must not claim a bag loan')
        else:
            errors.extend(loan_transfer_errors(row, ids, [ids['inputId']]))
            if any(move['itemId'] != ids['inputId'] for move in transfers):
                errors.append('Native farming moved a decoy or unrelated item')
        return errors
    except (KeyError, TypeError, ValueError): return ['Malformed farming producer evidence']
