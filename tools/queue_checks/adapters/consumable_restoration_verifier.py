"""Physical authority and native-producer evidence for consumable restoration."""
from pathlib import Path
import math
from .. import receipts

PREFIX = '[CONSUMABLE_RESTORATION] '
PRODUCERS = {'food-partial': 'ISInventoryPaneContextMenu.onEatItems',
             'food-consumed': 'ISInventoryPaneContextMenu.onEatItems',
             'fluid-empty': 'ISFluidContainerMenu.emptyFluidContainer',
             'compost': 'ISWorldObjectContextMenu.onGetCompost'}

def complete(selection, role, text):
    return role == 'client1' and receipts.records(text, PREFIX, 'COMPLETE') == [dict(cases=selection['cases'])]

def close(a, b):
    return (type(a) in (int, float) and type(b) in (int, float)
            and math.isfinite(a) and math.isfinite(b) and abs(a - b) < .0001)


def row_map(snapshot):
    rows = snapshot['items']
    if type(rows) is not list or len({item['id'] for item in rows}) != len(rows):
        raise ValueError('Duplicate or missing exact physical identities')
    return {item['id']: item for item in rows}


def seed_errors(ids):
    try:
        case = ids['case']
        kind = 'Base.EmptySandbag' if case == 'compost' else 'Base.WaterBottle' if case == 'fluid-empty' else 'Base.Cereal'
        wanted = [ids[name] for name in ('bagId', 'inputId', 'decoyId', 'neighborId', 'tailId')]
        baseline = ids['baseline']; rows = row_map(baseline)
        if (case not in PRODUCERS or ids['inputType'] != kind or len(set(wanted)) != len(wanted)
                or any(type(value) is not int or value <= 0 for value in wanted)
                or baseline['case'] != case or baseline['bagId'] != ids['bagId']
                or baseline['worn'] is not True or baseline['primary'] is not False or baseline['secondary'] is not False):
            return ['Consumable seed actor, exact identities or ownership differs']
        for key, expected_type, container in [('inputId', kind, 'bag'), ('neighborId', kind, 'bag'),
                ('decoyId', 'Base.CompostBag' if case == 'compost' else kind, 'root'),
                ('tailId', 'Base.WaterBottle', 'root')]:
            row = rows[ids[key]]
            if row['type'] != expected_type or row['container'] != container or row['favorite'] is not True:
                return ['Consumable seed input/neighbor/decoy/tail differs']
        if case == 'compost' and (not close(baseline['compost'], 35) or ids['compostUses'] != 4):
            return ['Native compost seed uses/cost differs']
        return []
    except (KeyError, ValueError, TypeError):
        return ['Invalid consumable seed schema']


def result_errors(ids, result, *, authority):
    errors = []
    try:
        case = ids['case']
        before, after = row_map(ids['baseline']), row_map(result)
        if (result.get('authority') is not authority or result['case'] != case
                or result['bagId'] != ids['bagId'] or result['worn'] is not True
                or result['primary'] is not False or result['secondary'] is not False):
            errors.append('Final authority, bag ownership or hand restoration differs')
        for ident in before.keys() - {ids['inputId'], ids['tailId']}:
            if before[ident] != after.get(ident): errors.append('Unrelated exact item/decoy changed')
        tail, seed_tail = after[ids['tailId']], before[ids['tailId']]
        if (tail['type'] != 'Base.WaterBottle' or tail['container'] != 'root'
                or tail['favorite'] != seed_tail['favorite'] or not close(tail['amount'], 0)
                or tail['capacity'] != seed_tail['capacity'] or tail['weight'] != seed_tail['weight'] or tail['water'] is not True):
            errors.append('Independent native tail effect differs')
        item, seed = after.get(ids['inputId']), before[ids['inputId']]
        if case == 'food-partial':
            if (not item or item['type'] != seed['type'] or item['container'] != 'bag'
                    or item['baseHunger'] != seed['baseHunger'] or item['favorite'] != seed['favorite']
                    or not close(item['hunger'], seed['hunger'] * .5) or not close(item['weight'], seed['weight'] * .5)):
                errors.append('Partial food exact remainder/ownership differs')
        elif case == 'food-consumed':
            if item is not None: errors.append('Consumed food was restored or duplicated')
        elif case == 'fluid-empty':
            if (not item or item['type'] != seed['type'] or item['container'] != 'bag'
                    or not close(item['amount'], 0) or item['capacity'] != seed['capacity']
                    or item['favorite'] != seed['favorite'] or item['water'] is not True):
                errors.append('Emptied exact vessel content/ownership differs')
        elif case == 'compost':
            new = [value for ident, value in after.items() if ident not in before]
            if (item is not None or len(new) != 1 or new[0]['type'] != 'Base.CompostBag'
                    or new[0]['container'] != 'bag' or new[0]['uses'] != ids['compostUses']
                    or not close(new[0]['delta'], 1) or not close(result['compost'], 25)):
                errors.append('Exact compost replacement, uses or paid cost differs')
        else: errors.append('Unknown consumable case')
        if len(after) != len(before) - (case == 'food-consumed'):
            errors.append('Consumable total item conservation differs')
    except (KeyError, TypeError, ValueError) as error:
        errors.append('Invalid physical consumable receipt: ' + str(error))
    return errors


def evidence_errors(row, ids, selection):
    errors = []
    case = ids['case']
    body = 'PZSurvivorToolkitCollectCompost' if case == 'compost' else 'ISFluidEmptyAction' if case == 'fluid-empty' else 'ISEatFoodAction'
    duration = row.get('bodyDuration')
    if (row.get('case') != case or row.get('producer') != PRODUCERS[case]
            or row.get('inputId') != ids['inputId'] or row.get('before') != ids['baseline']
            or row.get('editor') is not selection.get('options', {}).get('queue_editor_enabled', True)
            or row.get('bodyProgress') is not True or row.get('tailProgress') is not True
            or type(row.get('editorTicks')) is not int or row['editorTicks'] <= 0
            or row.get('bodyItemId') != ids['inputId'] or row.get('bodyType') != body
            or type(duration) not in (int, float) or not math.isfinite(duration) or duration <= 1
            or not row.get('actions')):
        errors.append('Native producer, exact started body, tail or editor control differs')
    return errors


def verify(root, selection, catalog):
    errors = []
    try:
        root = Path(root)
        owner = (root / 'client1-launch.log').read_text(errors='replace')
        authority = (root / 'server-launch.log').read_text(errors='replace') if selection['kind'] == 'mp' else owner
        seeds = receipts.records(authority, PREFIX, 'PREPARED')
        results = receipts.records(authority, PREFIX, 'AUTHORITY')
        evidence = receipts.records(owner, PREFIX, 'EVIDENCE')
        if not complete(selection, 'client1', owner): errors.append('Native completion missing or duplicated')
        for rows in (seeds, results, evidence):
            if [row.get('case') for row in rows] != selection['cases']:
                errors.append('Consumable cases missing, duplicated or reordered')
        for ids, result, row in zip(seeds, results, evidence):
            errors.extend(seed_errors(ids))
            errors.extend(result_errors(ids, result, authority=True))
            errors.extend(evidence_errors(row, ids, selection))
            client = dict(row['after'], authority=False)
            errors.extend(result_errors(ids, client, authority=False))
            if row['authority'] != result or row['after'] != {key: value for key, value in result.items() if key != 'authority'}:
                errors.append('Owner and authority physical receipts differ')
    except (OSError, KeyError, ValueError, TypeError) as error:
        errors.append('Invalid consumable evidence: ' + str(error))
    return dict(issues=errors, outcomes=[dict(actor='client1', case=case,
        status='failed' if errors else 'passed', reason='; '.join(errors)) for case in selection['cases']])
