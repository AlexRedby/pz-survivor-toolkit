"""Reject missing native effects, wrong exact loans and unauthenticated medical outcomes."""
from pathlib import Path
import math
from .. import receipts
from . import archery_restoration_verifier as archery
from .mod_tool_restoration import CARRIED_MILK_LEFT, REPAIR_DEPLETION_PENDING

PREFIX = '[MOD_TOOL_RESTORATION] '
MILK_FLOAT_TOLERANCE = 1e-7
PRODUCERS = {'medical-disinfect': 'MiniHealthTreatment.doBodyPartContextMenu/HDisinfect',
             'medical-stitch': 'MiniHealthTreatment.doBodyPartContextMenu/HStitch'}
BODY = {'medical-disinfect': 'ISDisinfect', 'medical-stitch': 'ISStitch'}
REPAIR_DEPLETION_CASES = ('repair-deplete', REPAIR_DEPLETION_PENDING)

def field(case):
    return case.startswith('towel-') or case == 'ground-fill'

def close(a, b, *, tolerance=.0001):
    return (type(a) in (int, float) and type(b) in (int, float)
            and math.isfinite(a) and math.isfinite(b) and abs(a - b) < tolerance)

def same_milk_amount(a, b):
    # Milk is stored as a binary32 quantity. Allow a few ULPs at .17 L.
    return close(a, b, tolerance=MILK_FLOAT_TOLERANCE)

def same_physical_rows(ids, owner, authority):
    actual = {key: value for key, value in owner.items() if key != 'authority'}
    expected = {key: value for key, value in authority.items() if key != 'authority'}
    if ids.get('case') == CARRIED_MILK_LEFT:
        if not same_milk_amount(actual.pop('milk', None), expected.pop('milk', None)):
            return False
        first_owner, first_authority = actual.get('first'), expected.get('first')
        if not isinstance(first_owner, dict) or not isinstance(first_authority, dict):
            return False
        actual['first'], expected['first'] = dict(first_owner), dict(first_authority)
        if not same_milk_amount(actual['first'].pop('milk', None), expected['first'].pop('milk', None)):
            return False
    if ids.get('case', '').startswith('animal-lure'):
        # Position, hunger and acceptance change between native ticks, even in SP.
        # The case verifier checks the feeding effects at each authoritative observation.
        for snapshot in (actual, expected):
            animal = snapshot.get('animal')
            if not isinstance(animal, dict):
                return False
            snapshot['animal'] = {key: value for key, value in animal.items() if key not in ('distance', 'hunger', 'acceptance')}
        # Stock Host perform leaves the client's last registered cow in its local
        # list. The server has already released it in stopLuringAnimals(true).
        if ids.get('host') and ids['case'] == 'animal-lure':
            client, server = actual['animal'], expected['animal']
            if (client.get('lured') is True and client.get('luredCount') == 1
                    and server.get('lured') is False and server.get('luredCount') == 0):
                client.update(lured=False, luredCount=0)
    if ids.get('host') and ids.get('case') == 'animal-hook-bleed-vessel':
        # Server-only passive observation; every physical owner field still agrees.
        expected.pop('bloodDrain', None)
    if ids.get('host') and ids.get('case') in ('animal-shear', 'animal-shear-stress', 'animal-shear-stop'):
        # Only the client visual wool value may lag. Exact floor item identities,
        # gear and the separately verified authoritative debit still must agree.
        actual.pop('wool', None)
        expected.pop('wool', None)
    return actual == expected

def row_map(value):
    rows = value['items']
    if type(rows) is not list or any(type(row['id']) is not int or row['id'] <= 0 for row in rows):
        raise ValueError('Invalid exact item identity')
    result = {row['id']: row for row in rows}
    if len(result) != len(rows): raise ValueError('Duplicate exact item identity')
    return result

def animal_verifier(case):
    if case.startswith('animal-hook-'):
        from . import hook_restoration_verifier as verifier
    elif case.startswith('animal-trough'):
        from . import trough_restoration_verifier as verifier
    elif case.startswith('animal-slaughter'):
        from . import slaughter_restoration_verifier as verifier
    elif case.startswith('animal-lure'):
        from . import lure_restoration_verifier as verifier
    elif case.startswith('animal-hutch'):
        from . import hutch_restoration_verifier as verifier
    elif case.startswith('animal-rake'):
        from . import rake_restoration_verifier as verifier
    else:
        from . import animal_restoration_verifier as verifier
    return verifier


def repair_seed_errors(ids):
    case, base = ids['case'], ids['baseline']
    vro = case == 'repair-vro-world'
    world = vro or case.startswith('repair-world-')
    floor = case.startswith('repair-floor-')
    ordinary = world and not vro or floor
    if case == REPAIR_DEPLETION_PENDING and 'readers' not in ids:
        return ['Pending repair depletion requires independent native readers']
    if 'readers' in ids:
        spare = ids['spareId']
        if (case not in ('repair-complete', REPAIR_DEPLETION_PENDING) or type(spare) is not int or spare <= 0
                or spare in (ids['inputId'], ids['tapeId'], ids['bagId'], ids['otherBagId'], ids['tailId'])
                or base.get('spare') != dict(id=spare, kind='Base.DuctTape', uses=4, container='other')):
            return ['Pending repair requires an exact untouched spare roll in the donor bag']
    if vro and (base.get('decoy') != dict(id=ids.get('decoyId'), kind='Base.GloveBox1', condition=20,
                                         repairs=0, container='root')
                or ids['decoyId'] in (ids['inputId'], ids['tapeId'], ids['bagId'], ids['otherBagId'], ids['tailId'])):
        return ['VRO same-type control item missing or mismatched']
    if floor:
        origin = ids.get('floor', {})
        pose = base['target'].get('pose', {})
        if (set(origin) != {'x', 'y', 'z', 'ballast'}
                or set(pose) != {'offX','offY','offZ','rx','ry','rz','extended','persistent'}
                or base.get('floorBallastPresent') is not True
                or bool(origin['ballast']) is not (ids['case'] == 'repair-floor-full')):
            return ['CleanUI exact floor pose and capacity fixture missing']
    if world and (set(ids.get('world', {})) != {'x', 'y', 'z', 'index'}
                  or any(type(value) is not int for value in ids['world'].values()) or ids['world']['index'] < 0):
        return ['CleanUI repair exact storage identity missing']
    if (base.get('worldPresent', False) is not world
            or len({ids[k] for k in ('bagId','otherBagId','inputId','tapeId','tailId')}) != 5
            or base['target']['id'] != ids['inputId'] or base['target']['kind'] != ('Base.Shotgun' if ordinary else 'Base.GloveBox1')
            or base['target']['condition'] <= 0 or base['target']['repairs'] != 0
            or base['target']['container'] != ('world' if world else 'floor' if floor else 'bag')
            or base['tape'] != dict(id=ids['tapeId'], kind='Base.ShotgunSawnoff' if ordinary else 'Base.DuctTape',
                                    container='other', uses=1 if ordinary else 2 if case in REPAIR_DEPLETION_CASES else 4)
            or not close(base['water'], 1) or not base['bagWorn'] or not base['otherWorn']
            or base['primary'] is not False or base['secondary'] is not False):
        return ['CleanUI repair seed or exact sources differ']
    return []


def repair_result_errors(ids, result, authority):
    case, before = ids['case'], ids['baseline']
    target, tape = result['target'], result['tape']
    stopped = case == 'repair-stop'
    vro = case == 'repair-vro-world'
    expected_container = {
        'repair-stop': 'root', 'repair-explicit': 'other',
        'repair-world-complete': 'world', 'repair-vro-world': 'world', 'repair-world-removed': 'root',
        'repair-floor-complete': 'floor', 'repair-floor-full': 'root',
    }.get(case, 'bag')
    base_target = before['target']
    world_present = result.get('worldPresent') if ids.get('world') else result.get('worldPresent', False)
    if (result.get('authority') is not authority or result['case'] != case or not close(result['water'], 0)
            or not result['bagWorn'] or not result['otherWorn'] or result['primary'] is not False
            or result['secondary'] is not False or target['id'] != ids['inputId'] or target['kind'] != base_target['kind']
            or world_present is not (case in ('repair-world-complete', 'repair-vro-world'))
            or target['container'] != expected_container
            or (target['condition'] != base_target['condition'] if stopped else target['condition'] <= base_target['condition'])
            or target['repairs'] != (0 if stopped else 1)):
        return ['CleanUI native target result, exact endpoint or unrelated tail differs']
    if ids.get('floor'):
        pose = base_target['pose'] if case == 'repair-floor-complete' else False
        if target.get('pose') != pose or result.get('floorBallastPresent') is not True:
            return ['CleanUI floor result did not preserve the exact pose or existing floor items']
    if 'readers' in ids and result.get('spare') != before['spare']:
        return ['Pending repair moved or consumed the spare roll']
    if vro and result.get('decoy') != before['decoy']:
        return ['VRO modified the same-type control instead of the selected target']
    consumed = case in REPAIR_DEPLETION_CASES or not vro and (ids.get('world') or ids.get('floor'))
    expected = dict(before['tape'], uses=4 if stopped else 2, container='root' if stopped else 'other')
    balanced = tape is False if consumed else tape == expected
    return [] if balanced else ['CleanUI native fixer payment or exact remainder endpoint differs']


def pending_read_edit(ids, editor, row):
    spare = ids['spareId']
    if (any(move['itemId'] == spare for move in row['diagnostics']['transfers'])
            or any(action.get('itemId') == spare for action in row['actions'])):
        raise ValueError('Pending command acted on the spare input')
    first, second = ids['readers']
    readers = (first, second)
    if ([book['type'] for book in readers] != ['Base.BookCarpentry1', 'Base.BookFirstAid1']
            or any(type(book['id']) is not int or book['id'] <= 0 or type(book['pages']) is not int
                   or book['pages'] <= 1 for book in readers)
            or first['id'] == second['id']):
        raise ValueError('Pending edit reader identities differ')
    return dict(spareId=spare, queueOn=editor, canceled=editor, moved=editor, activeReader=first['id'], waitingReader=second['id'],
                readerPages=[first['pages'], second['pages']],
                readerAtBody=[first['pages'], second['pages'] - int(editor)])


def pending_depletion_errors(ids, row, selection):
    base = ids['baseline']
    first, second = ids['readers']
    actions = [(action['type'], action.get('itemId')) for action in row['actions']]
    anchors = [('ISReadABook', first['id']), ('ISQueueActionsAction', ids['inputId']), ('ISReadABook', second['id'])]
    if actions[:3] != anchors or any(kind in ('ISFixAction', 'ISInventoryTransferAction') for kind, _ in actions):
        return ['Native repair or pickup entered the queue before the deferred command ran']
    start = dict(base, target=dict(base['target'], container='root'), tape=dict(base['tape'], container='root'))
    if row.get('atBody') != start:
        return ['Native repair did not start with the exact two unpaid uses and damaged target in inventory']
    if row.get('beforeTail') != dict(row['after'], water=base['water']):
        return ['Exact repaired target or paid tape had not settled before the independent action']
    if selection['kind'] == 'mp' and row.get('outcomeAtTail') != 'completed':
        return ['Host did not acknowledge the native repair before the independent action']
    transfers = row['diagnostics']['transfers']
    target = [move for move in transfers if move['itemId'] == ids['inputId']]
    tape = [move for move in transfers if move['itemId'] == ids['tapeId']]
    if (len(target) != 2 or len(tape) != 1
            or any(move.get('performed') is not True or not transfer_seen(move) for move in target + tape)
            or tape[0]['destination'] != target[0]['destination']
            or tape[0]['source'] == tape[0]['destination']):
        return ['Depletion needs the exact native target pickup and return and only one native tape pickup']
    return []


def repair_evidence_errors(ids, row, selection):
    case = ids['case']
    stopped = case == 'repair-stop'
    vro = case == 'repair-vro-world'
    expected_editor = case not in ('repair-deplete', 'repair-floor-full') and selection.get('options',{}).get('queue_editor_enabled',True)
    ordinary = ids.get('world') or ids.get('floor')
    producer = 'VRO.inventory/repair' if vro else 'CleanUI.createMenu/repair' if ordinary else 'CleanUI.addFixerSubOption/onFix'
    body = 'VRO_DoFixAction' if vro else 'ISFixAction'
    if (row['producer'] != producer or row['bodyType'] != body
            or row['before'] != ids['baseline'] or row['bodyItemId'] != ids['inputId']
            or not vro and row['nativeDuration'] != 60
            or type(row['bodyDuration']) not in (int,float) or row['bodyDuration'] <= 1
            or row['dose'] != (2 if vro or not ordinary else 1) or row['bodyProgress'] is not True or row['tailProgress'] is not True
            or row['editor'] is not expected_editor):
        return ['CleanUI real menu, native body or editor witness differs']
    if case == REPAIR_DEPLETION_PENDING or case == 'repair-complete' and selection.get('options', {}).get('repair_pending_edits', False):
        expected = pending_read_edit(ids, expected_editor, row)
        expected.update(target=ids['inputId'], donor=ids['tapeId'])
        if case == REPAIR_DEPLETION_PENDING:
            expected['afterCancel'] = ids['baseline']
        if row.get('pendingEdit') != expected:
            return ['Pending repair move/cancel or native read order differs']
        loans = [ids['inputId']] if case == REPAIR_DEPLETION_PENDING else [ids['inputId'], ids['tapeId']]
        errors = loan_transfer_errors(row, ids, loans)
        if errors:
            return errors
        if case == REPAIR_DEPLETION_PENDING:
            errors = pending_depletion_errors(ids, row, selection)
            if errors:
                return errors
    elif 'pendingEdit' in row or 'readers' in ids:
        return ['Unexpected pending repair evidence']
    if vro:
        before_tail = row.get('beforeTail', {})
        if (row.get('vroFixer') != 'Base.DuctTape'
                or not any(a['type'] == body and a['itemId'] == ids['inputId'] and a['duration'] == 160
                           for a in row['actions'])
                or any(before_tail.get(key) != row['after'][key] for key in ('target', 'decoy', 'tape'))):
            return ['VRO did not prove the real repair and exact paid return before the independent action']
        return loan_transfer_errors(row, ids, [ids['inputId']])
    if selection['kind'] == 'mp':
        outcome = row.get('nativeOutcome')
        if not stopped and outcome != 'completed':
            return ['CleanUI native Host completion missing or differs']
        # The fixture stops only after observing Started. The forced queue reset
        # can revoke that receipt before Canceled is observable by the client.
        if stopped and outcome not in (None, 'canceled'):
            return ['CleanUI native Host outcome differs after forced stop']
    if stopped:
        progress, paid = row['interrupted'], row['atStop']
        if (type(progress) not in (int,float) or not 0 < progress < .5
                or paid['target'] != dict(ids['baseline']['target'],container='root')
                or paid['tape'] != dict(ids['baseline']['tape'],container='root')):
            return ['CleanUI forced stop did not follow exact unpaid pickups']
    if case=='repair-explicit' and row.get('explicit') != ids['inputId']:
        return ['CleanUI explicit later transfer did not target the repaired item']
    if case == 'repair-world-removed':
        removal = row.get('removed')
        if (not removal or not 0 < removal['progress'] < 1 or removal['snapshot']['worldPresent'] is not False
                or removal['snapshot']['target'] != dict(ids['baseline']['target'], container='root')):
            return ['CleanUI storage was not removed after native pickup and before the repair completed']
    if ids.get('floor'):
        expected_placement = ids['inputId'] if case == 'repair-floor-complete' else None
        if row.get('floorPlacement') != expected_placement:
            return ['CleanUI exact native floor placement witness differs']
    expected_counts = {
        'repair-stop': (1, 1), 'repair-deplete': (2, 1), REPAIR_DEPLETION_PENDING: (2, 1),
        'repair-world-complete': (2, 1), 'repair-world-removed': (1, 1),
        'repair-floor-complete': (1, 1), 'repair-floor-full': (1, 1),
    }.get(case, (2, 2))
    active = [move for move in row['diagnostics']['transfers'] if move.get('progress') is True or transfer_seen(move)]
    if (tuple(sum(move['itemId']==ids[key] for move in active) for key in ('inputId','tapeId')) != expected_counts
            or row['diagnostics']['blocked']):
        return ['CleanUI native pickup and return witnesses differ']
    return []


def cart_seed_errors(ids):
    row = ids['baseline']
    install = ids['case'] == 'cart-flashlight'
    cart, material, decoy = row['cart'], row['material'], row['decoy']
    identities = [ids[key] for key in ('cartId', 'materialId', 'decoyId', 'bagId', 'tailId')]
    if install:
        identities.append(ids['partId'])
    if (any(type(item) is not int or item <= 0 for item in identities)
            or len(set(identities)) != len(identities)
            or row['case'] != ids['case'] or row['bagWorn'] is not True
            or row['primary'] is not False or row['secondary'] is not False or not close(row['water'], 1)
            or cart['id'] != ids['cartId'] or cart['kind'] != 'SaucedCarts.ShoppingCart'
            or not 0 < cart['condition'] < cart['max'] or cart['repairs'] != 0 or cart['light'] is not False
            or material['id'] != ids['materialId'] or material['endpoint'] != 'bag'
            or decoy['id'] != ids['decoyId']):
        return ['Wrong cart, hands, worn bag or exact source identity']
    if install:
        part = row['part']
        if (material['kind'] != 'Base.DuctTape' or material['uses'] != 4
                or part['id'] != ids['partId'] or part['kind'] != 'Base.Torch' or part['endpoint'] != 'bag'
                or decoy['kind'] != 'Base.Torch' or decoy['endpoint'] != 'root'):
            return ['Flashlight, spare or tape not seeded in the requested containers']
    elif (material['kind'] != 'Base.ScrapMetal' or decoy['kind'] != 'Base.ScrapMetal'
          or decoy['endpoint'] != 'cart' or row['part'] is not False):
        return ['Nested repair material or cart spare was not seeded']
    return []


def cart_result_errors(ids, result, authority):
    before, case = ids['baseline'], ids['case']
    expected = dict(before, water=0, authority=authority)
    cart = dict(before['cart'])
    cart.pop('repairs')
    expected['cart'] = cart
    if case == 'cart-repair':
        current = result['cart']['condition']
        if not cart['condition'] < current <= cart['max']:
            return ['Cart condition did not improve']
        cart['condition'] = current
        expected['material'] = False
    elif case == 'cart-flashlight':
        cart['light'] = before['part']['kind']
        expected.update(cart=cart, part=False, material=dict(before['material'], uses=3))
    if result != expected:
        return ['Cart effects, remaining material, spare, hands or location differ']
    return []


def cart_evidence_errors(ids, row, selection):
    install = ids['case'] == 'cart-flashlight'
    body = 'ISInstallFlashlightAction' if install else 'ISCartRepairAction'
    producer = 'SaucedCarts/FlashlightMenu' if install else 'SaucedCarts/RepairMenu'
    actions = [action['type'] for action in row['actions'] if action['type'] != 'ISQueueActionsAction']
    stopped = ids['case'] == 'cart-repair-stop'
    if (row['producer'] != producer or row['bodyType'] != body or row['cartId'] != ids['cartId']
            or row['selected'] != ids['partId' if install else 'materialId']
            or row['editor'] is not selection['options'].get('queue_editor_enabled', True)
            or row['before'] != ids['baseline'] or row['bodyProgress'] is not True or row['bodyDuration'] <= 1
            or row['tailProgress'] is not True
            or actions != ([body] if stopped else [body, 'ISDrinkFluidAction'])
            or row['diagnostics']['transfers'] or row['diagnostics']['blocked']):
        return ['Exact native menu action, progress or independent tail differs']
    if install and (row['attachment'] != 'Base.DuctTape' or row['dose'] != 1):
        return ['Wrong flashlight mounting material or debit']
    if stopped and (not 0 < row['interrupted'] < 1 or row['atStop'] != ids['baseline']):
        return ['Repair was not interrupted before any cart or material effect']
    return []


def seed_errors(ids):
    if ids.get('case') == 'compost':
        from .consumable_restoration_verifier import seed_errors as check
        return check(ids)
    if ids.get('case', '').startswith('cut-'):
        from .vegetation_stop_verifier import seed_errors as check
        return check(ids)
    if ids.get('case') in archery.CASES:
        return archery.seed_errors(ids)
    if ids.get('case', '').startswith('cart-'):
        return cart_seed_errors(ids)
    if ids.get('case', '').startswith('repair-'):
        return repair_seed_errors(ids)
    if ids.get('case', '').startswith('animal-'):
        return animal_verifier(ids['case']).seed_errors(ids)
    if ids.get('case', '').startswith('worksite-'):
        from .worksite_restoration_verifier import seed_errors as check
        return check(ids)
    if ids.get('case', '').startswith('firearm-'):
        from .firearm_restoration_verifier import seed_errors as check
        return check(ids)
    if ids.get('case', '').startswith('upgrade-'):
        from .weapon_upgrade_restoration_verifier import seed_errors as check
        return check(ids)
    if ids.get('case', '').startswith('farming-'):
        from .farming_restoration_verifier import seed_errors as check
        return check(ids)
    if ids.get('case', '').startswith('fishing-'):
        from .fishing_restoration_verifier import seed_errors as check
        return check(ids)
    if field(ids.get('case', '')):
        from .field_restoration_verifier import seed_errors as check
        return check(ids)
    try:
        case = ids['case']; before = ids['baseline']; rows = row_map(before)
        names = ['bagId', 'otherBagId', 'inputId', 'decoyId', 'tailId']
        if case == 'medical-stitch': names.append('threadId')
        values = [ids[name] for name in names]
        if (case not in PRODUCERS or len(set(values)) != len(values)
                or any(type(v) is not int or v <= 0 for v in values)
                or before['case'] != case or before['bagId'] != ids['bagId']
                or before['otherBagId'] != ids['otherBagId'] or before['worn'] is not True or before['otherWorn'] is not True
                or before['primary'] is not False or before['secondary'] is not False):
            return ['Medical exact seed identity or bag ownership differs']
        kinds = {'medical-disinfect': 'Base.Disinfectant', 'medical-stitch': 'Base.Needle'}
        input = rows[ids['inputId']]
        if input['type'] != kinds[case] or input['container'] != 'bag' or input['favorite'] is not True:
            return ['Exact medical input seed differs']
        tail = rows[ids['tailId']]
        if tail['type'] != 'Base.WaterBottle' or tail['container'] != 'root' or not close(tail['amount'], 1):
            return ['Independent native tail seed differs']
        decoy = rows[ids['decoyId']]
        if case == 'medical-stitch':
            thread = rows[ids['threadId']]
            if (thread['type'] != 'Base.Thread' or thread['container'] != 'other' or thread['uses'] <= 1
                    or before['deep'] is not True or before['stitched'] is not False
                    or decoy['type'] != 'Base.SutureNeedle' or decoy['container'] != 'root'):
                return ['Stitch seed does not require exact needle and thread from separate bags']
        elif decoy['type'] != kinds[case] or decoy['container'] != 'other':
            return ['Same-type separate-bag decoy seed differs']
        if case == 'medical-disinfect' and (not close(input['amount'], .3) or before['alcohol'] is not False):
            return ['Disinfectant native dose seed differs']
        return []
    except (KeyError, TypeError, ValueError): return ['Invalid medical seed schema']

def result_errors(ids, result, *, authority, native_receipt=None):
    if ids.get('case') == 'compost':
        from .consumable_restoration_verifier import result_errors as check
        return check(ids, result, authority=authority)
    if ids.get('case', '').startswith('cut-'):
        from .vegetation_stop_verifier import result_errors as check
        return check(ids, result, authority)
    if ids.get('case') in archery.CASES:
        return archery.result_errors(ids, result, authority)
    if ids.get('case', '').startswith('cart-'):
        return cart_result_errors(ids, result, authority)
    if ids['case'].startswith('repair-'):
        return repair_result_errors(ids, result, authority)
    if ids['case'].startswith('animal-hook-'):
        return animal_verifier(ids['case']).result_errors(
            ids, result, authority=authority, native_receipt=native_receipt)
    if ids.get('case', '').startswith('animal-'):
        return animal_verifier(ids['case']).result_errors(ids, result, authority=authority)
    if ids.get('case', '').startswith('worksite-'):
        from .worksite_restoration_verifier import result_errors as check
        return check(ids, result, authority=authority)
    if ids.get('case', '').startswith('firearm-'):
        from .firearm_restoration_verifier import result_errors as check
        return check(ids, result, authority=authority)
    if ids.get('case', '').startswith('upgrade-'):
        from .weapon_upgrade_restoration_verifier import result_errors as check
        return check(ids, result, authority=authority)
    if ids.get('case', '').startswith('farming-'):
        from .farming_restoration_verifier import result_errors as check
        return check(ids, result, authority=authority)
    if ids.get('case', '').startswith('fishing-'):
        from .fishing_restoration_verifier import result_errors as check
        return check(ids, result, authority=authority)
    if field(ids.get('case', '')):
        from .field_restoration_verifier import result_errors as check
        return check(ids, result, authority=authority)
    try:
        case = ids['case']; before = row_map(ids['baseline']); after = row_map(result)
        if case not in BODY:
            return ['Unknown restoration case']
        errors = []
        if (result.get('authority') is not authority or result['case'] != case
                or result['bagId'] != ids['bagId'] or result['otherBagId'] != ids['otherBagId']
                or result['worn'] is not True or result['otherWorn'] is not True
                or result['primary'] is not False or result['secondary'] is not False):
            errors.append('Final authority, exact bags or restored hands differ')
        changed = {ids['tailId']}
        if case == 'medical-disinfect': changed.add(ids['inputId'])
        if case == 'medical-stitch': changed.add(ids['threadId'])
        for ident in before.keys() - changed:
            if before[ident] != after.get(ident): errors.append('Unrelated exact item, reusable tool or decoy changed')
        tail = dict(before[ids['tailId']], amount=0)
        if after.get(ids['tailId']) != tail: errors.append('Independent exact native tail effect differs')
        if case == 'medical-disinfect':
            input = after.get(ids['inputId']); expected = dict(before[ids['inputId']], amount=.15)
            if not input or not close(input['amount'], .15) or {k:v for k,v in input.items() if k != 'amount'} != {k:v for k,v in expected.items() if k != 'amount'} or result['alcohol'] is not True:
                errors.append('Native disinfection, exact paid fluid dose or return differs')
        elif case == 'medical-stitch':
            item = after.get(ids['threadId']); seed = before[ids['threadId']]
            if (not item or item['container'] != 'other' or item['uses'] != seed['uses'] - 1
                    or not (0 < item['delta'] < seed['delta']) or result['stitched'] is not True
                    or {k:v for k,v in item.items() if k not in ('uses','delta')} != {k:v for k,v in seed.items() if k not in ('uses','delta')}):
                errors.append('Native stitch, exact paid thread or separate-bag return differs')
        if after.keys() != before.keys(): errors.append('Medical exact item conservation differs')
        return errors
    except (KeyError, TypeError, ValueError): return ['Invalid medical physical receipt']

NATIVE_TRANSFER_FIELDS = {'nativeRef', 'performed', 'startedSourceCount', 'startedDestinationCount', 'finishSourceCount', 'finishDestinationCount'}

def transfer_seen(item):
    if NATIVE_TRANSFER_FIELDS.intersection(item):
        return (item.get('performed') is True and type(item.get('nativeRef')) is str and item['nativeRef'] not in ('', 'nil')
                and item.get('startedSourceCount') == 1 and item.get('startedDestinationCount') == 0
                and item.get('finishSourceCount') == 0 and item.get('finishDestinationCount') == 1)
    return item.get('progress') is True

def loan_transfer_errors(row, ids, loans):
    errors = []
    for ident in loans:
        owned = [item for item in row['diagnostics']['transfers'] if item['itemId'] == ident]
        if len(owned) != 2:
            errors.append('Exact tool pickup and return are missing or duplicated'); continue
        pickup, returned = owned
        if (not all(type(item.get(key)) is str and item[key] for item in owned for key in ('source','destination'))
                or pickup['source'] == pickup['destination'] or pickup['source'] != returned['destination']
                or pickup['destination'] != returned['source'] or not transfer_seen(pickup)):
            errors.append('Exact tool pickup or reverse endpoints differ'); continue
        if transfer_seen(returned): continue
        # Historical sealed fixtures sampled delta only on ticks. A genuine paid
        # pickup proves displacement; its exact reverse row plus matching client
        # and authoritative final endpoints proves return even between ticks.
        # Never use this for a missing pickup or an incomplete native witness.
        if NATIVE_TRANSFER_FIELDS.intersection(returned):
            errors.append('Native return witness is incomplete or did not move the exact item'); continue
        authority = row.get('authority', {})
        after = row.get('after', {})
        if (result_errors(ids, authority, authority=True) or result_errors(ids, dict(after, authority=False), authority=False, native_receipt=authority)
                or not same_physical_rows(ids, after, authority)):
            errors.append('Unsampled return lacks the exact paired physical authority effect')
    return errors

def evidence_errors(row, ids, selection):
    if ids.get('case') == 'compost':
        from .release_acceptance_verifier import compost_evidence_errors
        return compost_evidence_errors(row, ids, selection)
    if ids.get('case', '').startswith('cut-'):
        from .vegetation_stop_verifier import evidence_errors as check
        errors = check(ids, row)
        if ids['case'] == 'cut-tree-return':
            errors.extend(loan_transfer_errors(row, ids, [ids['toolId']]))
        return errors
    if ids.get('case') in archery.CASES:
        return archery.evidence_errors(ids, row, selection)
    if ids.get('case', '').startswith('cart-'):
        return cart_evidence_errors(ids, row, selection)
    if ids['case'].startswith('repair-'):
        return repair_evidence_errors(ids, row, selection)
    if ids.get('case', '').startswith('animal-'):
        return animal_verifier(ids['case']).evidence_errors(row, ids, selection)
    if ids.get('case', '').startswith('worksite-'):
        from .worksite_restoration_verifier import evidence_errors as check
        return check(row, ids, selection)
    if ids.get('case', '').startswith('firearm-'):
        from .firearm_restoration_verifier import evidence_errors as check
        return check(row, ids, selection)
    if ids.get('case', '').startswith('upgrade-'):
        from .weapon_upgrade_restoration_verifier import evidence_errors as check
        return check(row, ids, selection)
    if ids.get('case', '').startswith('farming-'):
        from .farming_restoration_verifier import evidence_errors as check
        return check(row, ids, selection)
    if ids.get('case', '').startswith('fishing-'):
        from .fishing_restoration_verifier import evidence_errors as check
        return check(row, ids, selection)
    if field(ids.get('case', '')):
        from .field_restoration_verifier import evidence_errors as check
        return check(row, ids, selection)
    try:
        case = ids['case']; errors = []
        duration = row['bodyDuration']; expected = ids['threadId'] if case == 'medical-stitch' else ids['inputId']
        if (row['case'] != case or row['producer'] != PRODUCERS[case] or row['bodyType'] != BODY[case]
                or row['bodyItemId'] != expected or row['before'] != ids['baseline']
                or row['bodyProgress'] is not True or row['tailProgress'] is not True
                or row['editor'] is not selection.get('options', {}).get('queue_editor_enabled', True)
                or type(row['editorTicks']) is not int or row['editorTicks'] <= 0
                or type(duration) not in (int,float) or not math.isfinite(duration)
                or duration <= 1
                or not row['actions']): errors.append('Native producer, exact started body, tail or editor control differs')
        loans = [ids['inputId']] + ([ids['threadId']] if case == 'medical-stitch' else [])
        errors.extend(loan_transfer_errors(row, ids, loans))
        if row['diagnostics']['blocked']: errors.append('Native return retained blocked debt')
        if case == 'medical-disinfect' and selection['kind'] == 'mp':
            delay = row['inventoryDelay']; samples = delay['samples']; held = delay['held']; released = delay['released']
            if (delay['milliseconds'] != 1000 or held['case'] != case or held['inputId'] != ids['inputId']
                    or not close(held['amount'], .15) or held['container'] != 'root'
                    or released['case'] != case or released['inputId'] != ids['inputId']
                    or not close(released['amount'], .15) or released['bindingRestored'] is not True
                    or released['capturedAt'] != held['capturedAt'] or released['releasedAt']-held['capturedAt'] < 1000
                    or not samples or delay['observed'] is not True
                    or not any(sample.get('ack') == 'completed' for sample in samples)):
                errors.append('Exact genuine medical native inventory stat-send delay missing')
            observed = released['observed']
            if (observed['case'] != case or observed['inputId'] != ids['inputId'] or not close(observed['amount'], .3)
                    or observed['container'] != 'root' or observed['tailStarted'] is not False):
                errors.append('Authority did not receive the exact pending native debit observation')
            for sample in samples:
                if sample['tailStarted'] is not False or sample['container'] != 'root' or not close(sample['amount'], .3):
                    errors.append('Medical return, debit or tail advanced before held native stat release')
        return errors
    except (KeyError, TypeError, ValueError): return ['Invalid medical producer evidence']

def verify(root, selection, catalog):
    if selection['cases'] == ['animal-milk-peers']:
        from .animal_restoration_verifier import verify_milk_peers
        return verify_milk_peers(root, selection)
    if selection['cases'] == ['animal-care-peers']:
        from .animal_restoration_verifier import verify_peers
        return verify_peers(root)
    errors = []
    per_case = {case: [] for case in selection['cases']}
    try:
        root = Path(root); owner = (root / 'client1-launch.log').read_text(errors='replace')
        server = (root / 'server-launch.log').read_text(errors='replace') if selection['kind'] == 'mp' else owner
        if receipts.records(owner, PREFIX, 'COMPLETE') != [dict(cases=selection['cases'])]: errors.append('Native completion missing or duplicated')
        legacy = receipts.records(owner, PREFIX, 'LEGACY_PROFILE')
        expected_legacy = [dict(contextMenu=False, forceOptionRegistered=False)] if selection.get('options', {}).get('legacy_force_reequip') else []
        if legacy != expected_legacy: errors.append('Legacy profile migration witness missing, duplicate or unexpected')
        seeds = receipts.records(server, PREFIX, 'PREPARED'); results = receipts.records(server, PREFIX, 'AUTHORITY'); evidence = receipts.records(owner, PREFIX, 'EVIDENCE')
        for rows in (seeds, results, evidence):
            if [row.get('case') for row in rows] != selection['cases']: errors.append('Native bank cases missing, duplicated or reordered')
        expected_moves = [row['picked'] for row in evidence if row.get('case') == 'animal-feed-carried-bag-lost']
        if receipts.records(server, PREFIX, 'MEAL_MOVED') != expected_moves:
            errors.append('Missing or inconsistent authority snapshot before moving the accepted meal')
        if selection['cases'] == ['animal-feed-carried-reload']:
            from .mod_tool_restoration import carried_seed
            _, saved = carried_seed(selection)
            if (not seeds or not evidence or receipts.records(owner, PREFIX, 'LOADED') != [evidence[0]['before']]
                    or any(seeds[0]['baseline'][key] != saved[key] for key in ('carrier', 'animal', 'tool', 'food'))):
                errors.append('Restored holder, hen or carrot differs from the original Host save')
        held = receipts.records(server, PREFIX, 'STAT_HELD'); released = receipts.records(server, PREFIX, 'STAT_RELEASED')
        if selection['kind'] == 'mp' and 'medical-disinfect' in selection['cases']:
            if len(held) != 1 or len(released) != 1: errors.append('Native authority stat hold/release missing or duplicated')
        elif held or released: errors.append('Unexpected authority stat intervention')
        compost_held = receipts.records(server, PREFIX, 'COMPOST_HELD')
        compost_released = receipts.records(server, PREFIX, 'COMPOST_RELEASED')
        expected_delay = [row['compostDelay'] for row in evidence if row.get('case') == 'compost' and selection.get('options', {}).get('compost_confirmation_delay')]
        if compost_held != [row['held'] for row in expected_delay] or compost_released != [row['released'] for row in expected_delay]:
            errors.append('Client and authority delayed compost receipts differ or are missing')
        for event, cases in (('CUT_PAID', ('cut-tree-stop', 'cut-tree-return')),
                             ('CUT_RETAINED', ('cut-tree-stop',)), ('CUT_FELLED', ('cut-tree-return',))):
            if receipts.records(server, PREFIX, event) != [row['paid'] for row in evidence if row['case'] in cases]:
                errors.append('Missing or inconsistent authoritative tree hit: ' + event)
        grouped_paid = receipts.records(server, PREFIX, 'GROUPED_PAID')
        expected_grouped = []
        for row in evidence:
            if row.get('case') == 'firearm-rack-eject-rack' and selection['kind'] == 'mp':
                expected_grouped.extend(native['authorityPaid'] for native in row['groupedNative'])
        if grouped_paid != expected_grouped: errors.append('Grouped independent server snapshots differ from owner evidence or are missing/reordered')
        from .firearm_restoration_verifier import CHAMBER_CASES, REFUSAL_CASES, chamber_xp_errors
        chamber_xp = receipts.records(server, PREFIX, 'CHAMBER_XP')
        expected_chamber = [case for case in selection['cases'] if case in CHAMBER_CASES]
        xp_by_case = {}
        if [row.get('case') for row in chamber_xp] == expected_chamber:
            xp_by_case = dict(zip(expected_chamber, chamber_xp))
        else:
            errors.append('Missing, duplicate, reordered or unexpected authority chamber XP receipt')
        denied = receipts.records(server, PREFIX, 'DENIED')
        refusal_cases = [case for case in selection['cases'] if case in REFUSAL_CASES]
        owner_denied = [row['refusal']['capacity'] for row in evidence
                        if row['case'] in REFUSAL_CASES and selection['kind'] == 'mp']
        if ([row.get('case') for row in denied] != refusal_cases or denied != owner_denied
                or any(row['denied'] is not True or any(type(row[key]) is not int for key in ('item', 'bag', 'before', 'after'))
                       for row in denied)):
            errors.append('Independent server capacity denial differs from owner evidence or is missing/reordered')
        archery_cases = [case for case in selection['cases'] if case in archery.CASES]
        archery_witnesses = {}
        if archery_cases:
            producers, settlements = (
                [row for row in receipts.records(owner, PREFIX, event) if row.get('case') in archery.CASES]
                for event in ('PRODUCER', 'SETTLEMENT'))
            if any([row['case'] for row in rows] != archery_cases for rows in (producers, settlements)):
                errors.append('Missing, duplicate or reordered archery producer or settlement receipts')
            else:
                archery_witnesses = dict(zip(archery_cases, zip(producers, settlements)))
        charges = {}
        for ids, result, row in zip(seeds, results, evidence):
            problems = per_case[ids['case']]
            try:
                if ids['case'] == 'medical-disinfect' and selection['kind'] == 'mp':
                    if held != [row['inventoryDelay']['held']] or released != [row['inventoryDelay']['released']]: problems.append('Client and authority native stat-delay evidence differ')
                if ids['case'] in ('worksite-metal', 'worksite-metal-control'):
                    charges[ids['case']] = ids['baseline']['uses'] - result['uses']
                if ids['case'] in xp_by_case:
                    problems.extend(chamber_xp_errors(xp_by_case[ids['case']], ids))
                problems.extend(seed_errors(ids)); problems.extend(result_errors(ids, result, authority=True)); problems.extend(evidence_errors(row,ids,selection))
                problems.extend(result_errors(ids, dict(row['after'], authority=False), authority=False, native_receipt=result))
                if row['authority'] != result or not same_physical_rows(ids, row['after'], result): problems.append('Owner and authority physical receipts differ')
                if ids['case'] in archery_witnesses:
                    problems.extend(archery.witness_errors(row, *archery_witnesses[ids['case']]))
            except (KeyError, TypeError, ValueError) as error:
                problems.append(f'Malformed case evidence: {error}')
        if len(charges) == 2 and charges['worksite-metal'] != charges['worksite-metal-control']:
            per_case['worksite-metal'].append('Torch debit differs from the native control in this session')
    except (OSError, KeyError, TypeError, ValueError) as error: errors.append('Invalid mod tool restoration evidence: '+str(error))
    issues = list(errors)
    outcomes = []
    for case, problems in per_case.items():
        issues.extend(f'{case}: {problem}' for problem in problems)
        reasons = errors + problems
        result = dict(actor='client1', case=case, status='failed' if reasons else 'passed', reason='; '.join(reasons))
        if not reasons and case in archery.CASES:
            result['outcome'] = archery.outcome(case, selection)
        outcomes.append(result)
    return dict(issues=issues, outcomes=outcomes)
