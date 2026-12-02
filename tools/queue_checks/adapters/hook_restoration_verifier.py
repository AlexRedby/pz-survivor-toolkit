"""Physical receipts from real butcher-hook UI producers and native bodies."""
from collections import Counter
import math

from .mod_tool_restoration_verifier import close, loan_transfer_errors, transfer_seen


PROFILES = {
    'animal-hook-hide': ('onRemoveLeather', 'ISRemoveLeatherFromAnimal'),
    'animal-hook-head': ('onRemoveHead', 'ISRemoveHeadFromAnimal'),
    'animal-hook-meat': ('onRemoveMeat', 'ISRemoveMeatFromAnimal'),
    'animal-hook-stop': ('onRemoveLeather', 'ISRemoveLeatherFromAnimal'),
    'animal-hook-bleed': ('onBleedAnimal', 'ISCutAnimalOnHook'),
    'animal-hook-bleed-vessel': ('onSelectBucketForBlood', 'ISGatherBloodFromAnimal'),
}
ANATOMY = ('leather', 'skinned', 'head', 'headless', 'parts')


def finite(value):
    return type(value) in (int, float) and math.isfinite(value)


def expects_tail(ids):
    return ids['case'] != 'animal-hook-stop'


def seed_errors(ids):
    case, row = ids['case'], ids['baseline']
    refs = [ids[key] for key in ('bagId', 'primaryId', 'secondaryId', 'tailId', 'toolId')]
    if case == 'animal-hook-bleed-vessel':
        refs.append(ids['vesselId'])
    if (case not in PROFILES or row['case'] != case or not row['hook'] or not row['present']
            or row['target'] != ids['targetId'] or row['carcass'] != 'cowholstein'
            or any(type(value) is not int or value <= 0 for value in refs) or len(set(refs)) != len(refs)
            or row['primary'] != ids['primaryId'] or row['secondary'] != ids['secondaryId']
            or not row['worn'] or row['tool'] != ids['toolId'] or row['type'] != 'Base.HuntingKnife'
            or row['source'] != 'bag' or not finite(row['condition']) or row['condition'] <= 0
            or not row['leather'] or row['skinned'] or not row['head'] or row['headless'] or not row['parts']
            or not close(row['blood'], 2) or row['removingBlood'] or not close(row['tailAmount'], 1)
            or not finite(ids['animalSize']) or ids['animalSize'] <= 0
            or not finite(ids['meatRatio']) or not finite(ids['butcheringLevel'])):
        return ['Native hook, exact Holstein carcass, bag knife, anatomy or original loadout seed differs']
    if case == 'animal-hook-bleed-vessel':
        if (row['vessel'] != ids['vesselId'] or not row['vesselRoot']
                or not close(row['vesselAmount'], 0) or row['vesselFluid'] is not False):
            return ['Exact empty root vessel seed differs']
    elif any(row[key] is not False for key in ('vessel', 'vesselRoot', 'vesselAmount', 'vesselFluid')):
        return ['Unexpected blood vessel in a case without vessel']
    return []


def products_errors(ids, row):
    before = ids['baseline']['products']
    initial = {product['id']: product for product in before}
    final = {product['id']: product for product in row['products']}
    if (len(final) != len(row['products']) or len(initial) != len(before)
            or not initial.keys() <= final.keys()
            or any(final.get(ident) != product for ident, product in initial.items())):
        return ['Existing or newly produced hook item identities differ']
    added = [product for ident, product in final.items() if ident not in initial]
    if any(type(product['id']) is not int or product['id'] <= 0 or product['root'] is not True
           or not finite(product['weight']) or product['weight'] <= 0 for product in added):
        return ['Hook products did not retain real identities, root destination or native weight']
    counts = Counter(product['type'] for product in added)
    case = ids['case']
    if case == 'animal-hook-hide':
        expected = {'Base.CowLeather_Holstein_Full': 1}
    elif case == 'animal-hook-head':
        expected = {'Base.Cow_Head_Holstein': 1}
    elif case == 'animal-hook-meat':
        if set(counts) != {'Base.Steak', 'Base.Beef', 'Base.AnimalSinew'}:
            return ['Hook meat extraction missed native meat/sinew or created unrelated outputs']
        # Native RNG chooses each quantity from scaled definition bounds. Do not
        # replace RNG or mutate definitions merely to force a deterministic yield.
        size = ids['animalSize']
        ratio = ids['meatRatio'] if ids['meatRatio'] > 0 else 1
        skill = 1 + math.floor(ids['butcheringLevel'] / 2) / 10
        for kind, low, high, food in (('Base.Steak', 10, 18, True),
                                      ('Base.Beef', 10, 18, True),
                                      ('Base.AnimalSinew', 3, 7, False)):
            scale = size * 2.8 * (ratio if food else 1)
            if not max(1, math.floor(low * scale)) <= counts[kind] <= max(1, math.floor(high * scale * skill)):
                return ['Actual native hook yield is outside its size, genome and skill bounds']
        if any(not finite(product['hunger']) or product['hunger'] >= 0
               for product in added if product['type'] in ('Base.Beef', 'Base.Steak')):
            return ['Native meat lost its actual nutrition']
        return []
    else:
        expected = {}
    return [] if counts == expected else ['Native hook output quantity differs or an interrupted action paid products']


def blood_drain_errors(ids, row, drain):
    """A smaller Host collection needs a balanced, observed native drain."""
    invalid = ['Host blood deficit lacks an exact balanced native residual drain']
    before = ids['baseline']
    if (not ids.get('host') or not isinstance(drain, dict)
            or drain.get('authority') is not True or drain.get('startObserved') is not True
            or drain.get('progressObserved') is not True or drain.get('settled') is not True
            or drain.get('targetId') != ids['targetId'] or drain.get('vesselId') != ids['vesselId']
            or drain.get('fixtureId') != ids['tailId']
            or not finite(drain.get('startBlood')) or not 0 < drain['startBlood'] < before['blood']
            or not finite(drain.get('startVessel')) or not 0 < drain['startVessel'] < before['blood']
            or not close(drain['startBlood'] + drain['startVessel'], before['blood'])
            or not close(drain.get('finalBlood'), 0)
            or not close(drain.get('finalVessel'), drain['startVessel'])
            or not close(row['vesselAmount'], drain['startVessel'])
            or type(drain.get('steps')) is not list or not drain['steps']):
        return invalid
    blood = drain['startBlood']
    for step in drain['steps']:
        if (not isinstance(step, dict) or blood <= 0 or not close(step.get('before'), blood)
                or not close(step.get('after'), max(0, blood - .5))
                or not close(step.get('vesselAmount'), drain['startVessel'])
                or step.get('removingBefore') is not True
                or step.get('removingAfter') is not (step['after'] > 0)):
            return invalid
        blood = step['after']
    return [] if close(blood, 0) else invalid


def settled(ids, row, *, terminal=True, drain=None):
    before, case = ids['baseline'], ids['case']
    errors = []
    stop = case == 'animal-hook-stop'
    if (row['case'] != case or not row['hook'] or not row['present']
            or row['target'] != ids['targetId'] or row['carcass'] != before['carcass']
            or row['secondary'] != before['secondary'] or row['worn'] != before['worn']
            or row['tool'] != ids['toolId'] or row['type'] != before['type']
            or row['condition'] != before['condition']
            or row['primary'] != (ids['toolId'] if stop else before['primary'])
            or row['source'] != ('root' if stop else 'bag')):
        errors.append('Exact hook animal, native knife wear, loan location or previous grip differs')
    expected = {key: before[key] for key in ANATOMY}
    if case == 'animal-hook-hide':
        expected.update(leather=False, skinned=True)
    elif case == 'animal-hook-head':
        expected.update(head=False, headless=True)
    elif case == 'animal-hook-meat':
        expected.update(parts=False)
    if any(row[key] != value for key, value in expected.items()):
        errors.append('Native selected anatomy debit or untouched hook parts differ')
    blood_case = case in ('animal-hook-bleed', 'animal-hook-bleed-vessel')
    expected_blood = 0 if blood_case or case == 'animal-hook-meat' else before['blood']
    if terminal or not blood_case:
        if not close(row['blood'], expected_blood) or row['removingBlood']:
            errors.append('Native blood debit or autonomous hook bleeding did not settle')
    elif not finite(row['blood']) or not 0 <= row['blood'] <= before['blood']:
        errors.append('Autonomous bleeding has an invalid intermediate quantity')
    if case == 'animal-hook-bleed-vessel':
        if (row['vessel'] != ids['vesselId'] or not row['vesselRoot']
                or row['vesselFluid'] != 'AnimalBlood'):
            errors.append('Exact native blood vessel amount, fluid or root location differs')
        if not close(row['vesselAmount'], before['blood']):
            errors.extend(blood_drain_errors(ids, row, drain))
    elif any(row[key] != before[key] for key in ('vessel', 'vesselRoot', 'vesselAmount', 'vesselFluid')):
        errors.append('Case without vessel unexpectedly created or changed a recipient')
    return errors + products_errors(ids, row)


def result_errors(ids, row, *, authority, native_receipt=None):
    receipt = row if authority else native_receipt or {}
    errors = settled(ids, row, drain=receipt.get('bloodDrain'))
    if row['authority'] is not authority or not close(row['tailAmount'], 0 if expects_tail(ids) else 1):
        errors.append('Hook authority or independent following native drink differs')
    return errors


def source_is(source, *filenames):
    return isinstance(source, str) and source.replace('\\', '/').rsplit('/', 1)[-1] in filenames


def evidence_errors(row, ids, selection):
    case = ids['case']
    if ((row['producer'], row['bodyType']) != PROFILES[case] or row['before'] != ids['baseline']
            or row.get('nativeUI') is not True or row.get('hookTargetId') != ids['targetId']
            or type(row.get('uiRenders')) is not int or row['uiRenders'] < 2
            or not source_is(row.get('uiSource'), 'ISButcherHookUI.lua')
            or not source_is(row.get('producerSource'), 'ISButcherHookUI.lua')
            or not source_is(row.get('buttonSource'), 'ISButcherHookUI.lua', 'ActionQueueAnimalRestoration.lua')
            or row['editor'] != selection.get('options', {}).get('queue_editor_enabled', True)
            or not row['bodyProgress'] or not finite(row.get('bodyDuration')) or row['bodyDuration'] <= 1
            or row.get('usedTool') != ids['toolId'] or row.get('usedTarget') is not True
            or bool(row.get('stoppedByPlayer')) != (case == 'animal-hook-stop')):
        return ['Real rendered hook UI, exact target/tool, ordinary duration or interruption attribution differs']
    if case == 'animal-hook-bleed-vessel' and (not row.get('cutProgress') or not row.get('cutTarget')
            or row.get('usedVessel') != ids['vesselId']
            or not source_is(row.get('bloodMenuSource'), 'ISButcherHookUI.lua', 'ActionQueueAnimalRestoration.lua')):
        return ['Real blood menu recipient, native cut or subsequent gathering did not progress']
    drain = row.get('authority', {}).get('bloodDrain')
    errors = settled(ids, row['after'], drain=drain)
    transfers = row['diagnostics']['transfers']
    if case == 'animal-hook-stop':
        if (row['tailProgress'] or len(transfers) != 1 or transfers[0]['itemId'] != ids['toolId']
                or not transfer_seen(transfers[0])):
            errors.append('Interrupted hook action unexpectedly returned a knife, paid a tail or lost its native pickup')
    else:
        if not row['tailProgress'] or not row.get('beforeTail'):
            errors.append('Independent following native action did not run after hook settlement')
        else:
            errors.extend(settled(ids, row['beforeTail'], terminal=False, drain=drain))
        errors.extend(loan_transfer_errors(row, ids, [ids['toolId']]))
        if len(transfers) != 2 or any(transfer['itemId'] != ids['toolId'] for transfer in transfers):
            errors.append('Hook borrowed, returned or moved an unselected item or vessel')
    if row['diagnostics']['blocked']:
        errors.append('Hook return retained blocked debt')
    return errors
