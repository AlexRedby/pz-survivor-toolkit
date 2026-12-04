"""Exact stock water debits, sack replacement and old grip before following work."""
import math
import re
from ..receipts import records
from .fire_extinguisher import same

PROFILES = {
    'extinguish-water-bottle': dict(kind='Base.WaterBottle', fluid='Water', amount=1, remaining=.1),
    'extinguish-water-bucket': dict(kind='Base.BucketEmpty', fluid='TaintedWater', amount=2.5, fires=2),
    'extinguish-water-editor-off': dict(kind='Base.CanteenCowboy', fluid='Water', amount=1.5, editor=False),
    'extinguish-water-stop': dict(kind='Base.WaterBottle', fluid='Water', amount=1, stop=True),
    'extinguish-water-worn-canteen': dict(kind='Base.CanteenCowboy', fluid='Water', amount=1.5, worn='base:satchel', cls='Clothing'),
    'extinguish-water-worn-canteen-editor-off': dict(kind='Base.CanteenCowboy', fluid='Water', amount=1.5, worn='base:satchel', cls='Clothing', editor=False),
    'extinguish-water-worn-canteen-later-primary': dict(kind='Base.CanteenCowboy', fluid='Water', amount=1.5, worn='base:satchel', cls='Clothing', editor=False, laterPrimary=True),
    'extinguish-water-worn-canteen-later-transfer': dict(kind='Base.CanteenCowboy', fluid='Water', amount=1.5, worn='base:satchel', cls='Clothing', laterTransfer=True),
    'extinguish-water-worn-canteen-later-wear': dict(kind='Base.CanteenCowboy', fluid='Water', amount=1.5, worn='base:satchel', cls='Clothing', laterWear='Base.Bag_Satchel', choiceClass='InventoryContainer', choiceSlot='base:satchel'),
    'extinguish-water-worn-canteen-stop': dict(kind='Base.CanteenCowboy', fluid='Water', amount=1.5, worn='base:satchel', cls='Clothing', stop=True),
    'extinguish-water-worn-hydration': dict(kind='Base.Bag_HydrationBackpack', fluid='Water', amount=2, worn='base:back', cls='InventoryContainer', contents=True),
    'sprayer-active-use': dict(kind='Base.KnapsackSprayer', fluid='Water', amount=2, worn='base:back', cls='Clothing', active=True),
    'sprayer-stowed-use': dict(kind='Base.KnapsackSprayer_Stowed', fluid='Water', amount=2, worn='base:back', cls='Clothing'),
    'extinguish-water-worn-sprayer-later-exclusive': dict(kind='Base.KnapsackSprayer_Stowed', fluid='Water', amount=2, worn='base:back', cls='Clothing', laterWear='Base.Shoulderpads_Football', choiceClass='Clothing', choiceSlot='base:sportshoulderpad', exclusive=True),
    'extinguish-sandbag': dict(kind='Base.Sandbag', uses=3),
    'extinguish-dirtbag-last': dict(kind='Base.Dirtbag', uses=1, last=True),
    'extinguish-gravelbag-editor-off': dict(kind='Base.Gravelbag', uses=3, editor=False),
    'extinguish-sack-stop': dict(kind='Base.Sandbag', uses=3, stop=True),
}
CASES = list(PROFILES)
AUXILIARY = [('oldPrimary', 'Base.Pen'), ('oldSecondary', 'Base.Pencil'), ('book', 'Base.BookCarpentry1')]


def validate(selection):
    if not any(case in CASES for case in selection['cases']):
        return
    from .razor_restoration import MODS
    if (selection.get('mode') != 'toolkit' or selection.get('mods') != MODS
            or selection['kind'] == 'mp' and selection.get('options', {}).get('mp_host') is not True):
        raise ValueError('Water/sack extinguishing requires the selected pack without P4 and fresh SP/menu Host')


def _near(value, wanted):
    return type(value) in (int, float) and math.isfinite(value) and abs(value-wanted) <= .00001


def roles(spec):
    return ([('tool', spec['kind'])] + AUXILIARY
            + ([('replacement', 'Base.Eraser')] if spec.get('laterPrimary') else [])
            + ([('destination', 'Base.Bag_DuffelBag')] if spec.get('laterTransfer') else [])
            + ([('choice', spec['laterWear'])] if spec.get('laterWear') else []))


def _snapshot(value, prep, spec, spent, burning, primary, read, output, worn=True, transferred=False, choice_worn=False):
    if (type(value) is not dict or set(value) != {'fire', 'resources', 'outputs', 'primary', 'secondary', 'tailRead'} | ({'worn'} if spec.get('worn') else set()) | ({'destination'} if spec.get('laterTransfer') else set()) | ({'choice'} if spec.get('laterWear') else set())
            or not same(value['primary'], primary) or not same(value['secondary'], prep['oldSecondary'])
            or not same(value['tailRead'], read)):
        return False
    if spec.get('worn'):
        expected = dict(slot=spec['worn'], slotItem=prep['tool'] if worn else prep['choice'] if choice_worn and not spec.get('exclusive') else False,
                        worn=worn, contents=[prep['content']] if spec.get('contents') else [])
        expected['class'] = spec['cls']
        if not same(value['worn'], expected):
            return False
    if spec.get('laterTransfer') and not same(value['destination'], dict(id=prep['destination'], root=True, worn=True, slot='base:back', slotItem=prep['destination'], contents=[prep['tool']] if transferred else [])):
        return False
    if spec.get('laterWear') and not same(value['choice'], dict(slot=spec['choiceSlot'], slotItem=prep['choice'] if choice_worn else prep['tool'] if worn and not spec.get('exclusive') else False, worn=choice_worn, exclusive=bool(spec.get('exclusive')))):
        return False
    fires = value['fire']
    if type(fires) is not list or len(fires) != spec.get('fires', 1):
        return False
    for n, row in enumerate(fires):
        if not same(row, dict(x=prep['x'], y=prep['y']+n, z=prep['z'], burning=burning, objects=int(burning))):
            return False
    rows = value['resources']
    if type(rows) is not list or len(rows) != len(prep['resources']):
        return False
    for n, (row, entry) in enumerate(zip(rows, prep['resources'])):
        depleted = n == 0 and spec.get('last') and spent
        if (type(row) is not dict or set(row) != {'id', 'kind', 'count', 'root', 'condition', 'uses', 'amount', 'fluid'} | ({'container'} if spec.get('laterTransfer') else set())
                or not same(row['id'], entry['id']) or row['kind'] != entry['kind']
                or not same(row['count'], 0 if depleted else 1) or not same(row['root'], not depleted and not (n == 0 and transferred))
                or not same(row['condition'], False if depleted else entry['condition'])
                or not same(row['uses'], spec.get('uses', 0)-int(spent) if n == 0 and not spec.get('fluid') else 0)):
            return False
        if spec.get('laterTransfer') and not same(row['container'], prep['destination'] if n == 0 and transferred else False):
            return False
        if n == 0 and spec.get('fluid'):
            amount = spec.get('remaining', spec['amount']-spec.get('fires', 1)) if spent else spec['amount']
            if not _near(row['amount'], amount) or row['fluid'] not in ((spec['fluid'], False) if amount == 0 else (spec['fluid'],)):
                return False
        elif row['amount'] is not False or row['fluid'] is not False:
            return False
    return same(value['outputs'], [output] if output else [])


def verify_case(case, selection, result, preparations, receipts, client, authority):
    issues, outcome = [], dict(actor='client1', case=case, outcome={})
    if len(preparations) != 1 or len(receipts) != 1:
        return ['Missing or duplicate suppressant authority trial'], outcome, None
    prep, receipt, spec = preparations[0], receipts[0], PROFILES[case]
    stop, last = spec.get('stop', False), spec.get('last', False)
    spent, editor = not stop, spec.get('editor', True)
    restored = spent and not spec.get('active') and not spec.get('laterPrimary') and not spec.get('laterTransfer')
    worn_restored = spent and not spec.get('active') and not spec.get('laterTransfer') and not spec.get('laterWear')
    resource_roles = roles(spec)
    resources = prep.get('resources')
    if (type(resources) is not list or len(resources) != len(resource_roles)
            or any(type(prep.get(k)) is not int for k in ('x', 'y', 'z'))):
        return ['Suppressant exact prepared resource profile differs'], outcome, None
    ids = []
    for n, (entry, (role, kind)) in enumerate(zip(resources, resource_roles)):
        if (type(entry) is not dict or set(entry) != {'role', 'kind', 'id', 'condition', 'initialUses'}
                or entry.get('role') != role or entry.get('kind') != kind
                or type(entry.get('id')) is not int or not same(prep.get(role), entry['id'])
                or type(entry.get('condition')) is not int or entry['condition'] <= 0
                or not same(entry.get('initialUses'), spec.get('uses', 0) if n == 0 else 0)):
            return ['Suppressant exact prepared resource profile differs'], outcome, None
        ids.append(entry['id'])
    if len(set(ids)) != len(ids):
        issues.append('Suppressant duplicate resource identity')
    if spec.get('worn'):
        if prep.get('wornSlot') != spec['worn'] or prep.get('wornClass') != spec['cls']:
            issues.append('Suppressant exact prepared worn slot/class differs')
        if spec.get('contents'):
            content = prep.get('content')
            if (type(content) is not dict or set(content) != {'id', 'kind', 'condition', 'count', 'inside'}
                    or type(content.get('id')) is not int or content['id'] in ids
                    or content.get('kind') != 'Base.Eraser' or type(content.get('condition')) is not int
                    or content['condition'] <= 0 or not same(content.get('count'), 1) or content.get('inside') is not True):
                return ['Suppressant exact prepared backpack content differs'], outcome, None
            ids.append(content['id'])
        elif 'content' in prep:
            issues.append('Unexpected suppressant prepared contents')
    if spec.get('laterWear') and (prep.get('choiceClass') != spec['choiceClass'] or prep.get('choiceSlot') != spec['choiceSlot'] or prep.get('choiceExclusive') is not bool(spec.get('exclusive'))):
        issues.append('Suppressant prepared exact same/exclusive manual Wear differs')
    existing = prep.get('existingOutputs')
    # Empty native Lua maps serialize as either an empty object or empty array.
    if not (existing == [] or type(existing) is dict and all(type(k) is str and re.fullmatch(r'-?[0-9]+', k) and v is True for k, v in existing.items())):
        issues.append('Suppressant pre-existing output inventory differs')
    fires = prep.get('fires')
    if (type(fires) is not list or len(fires) != spec.get('fires', 1)
            or any(type(row) is not dict or set(row) != {'x', 'y', 'z', 'objectIndex'}
                   or any(type(row.get(k)) is not int for k in ('x', 'y', 'z', 'objectIndex'))
                   or row['x'] != prep['x'] or row['y'] != prep['y']+n or row['z'] != prep['z']
                   or row['objectIndex'] < 0 for n, row in enumerate(fires))):
        issues.append('Suppressant exact native fire positions differ')
    if (prep.get('editor') is not editor or prep.get('actionType') != 'ISPutOutFire'
            or not same(prep.get('nativeDuration'), 50)
            or not same(prep.get('usesPerSquare'), 10 if spec.get('fluid') else 1)
            or not same(prep.get('replaceOnDeplete'), False if spec.get('fluid') else 'Base.EmptySandbag')):
        issues.append('Suppressant stock producer preparation differs')
    for row in (prep, receipt):
        if row.get('case') != case or not same(row.get('trial'), 1):
            issues.append('Suppressant authority case/trial differs')
    expected = dict(trial=1, status='passed', actionType='ISPutOutFire', nativeDuration=50, editor=editor,
                    usesPerSquare=10 if spec.get('fluid') else 1, menu=True, cursor=True, noWalk=True, noP4=True,
                    actionProgress=True, tailProgress=not stop, restoreCount=int(restored), restoreBeforeTail=bool(restored),
                    authorityVerified=True, toolSurvives=not last, invalidation=False)
    if spec.get('worn'):
        expected.update(wornRestoreCount=int(worn_restored), wornRestoreBeforeTail=bool(worn_restored))
    if any(not same(result.get(k), v) for k, v in expected.items()):
        issues.append('Suppressant native producer/progress/return evidence differs')
    after = result.get('after')
    output = None
    if last:
        outputs = after.get('outputs') if type(after) is dict else None
        if type(outputs) is not list or len(outputs) != 1 or type(outputs[0]) is not dict:
            issues.append('Depleted sack lacks exactly one stock empty sack output')
        else:
            output = outputs[0]
            if (set(output) != {'id', 'kind', 'count', 'root', 'condition', 'empty'}
                    or type(output.get('id')) is not int or output['id'] in ids
                    or type(existing) is dict and str(output['id']) in existing
                    or not same({k: v for k, v in output.items() if k != 'id'},
                                dict(kind='Base.EmptySandbag', count=1, root=True, condition=1, empty=True))):
                issues.append('Depleted sack output identity/type/condition/container differs')
    if (not _snapshot(prep.get('baseline'), prep, spec, False, True, prep['tool'] if spec.get('active') else prep['oldPrimary'], False, None)
            or not same(result.get('before'), prep.get('baseline')) or not same(receipt.get('before'), prep.get('baseline'))):
        issues.append('Suppressant exact initial hands/root/fire differ')
    primary = False if spec.get('laterTransfer') else prep['replacement'] if spec.get('laterPrimary') else prep['tool'] if stop or spec.get('active') else prep['oldPrimary']
    if (not _snapshot(after, prep, spec, spent, stop, primary, not stop, output, worn=not stop and not spec.get('laterTransfer') and not spec.get('laterWear'), transferred=bool(spec.get('laterTransfer')), choice_worn=bool(spec.get('laterWear')))
            or not same(receipt.get('after'), after) or receipt.get('authority') is not True):
        issues.append('Suppressant exact authoritative debit/output/fire/hands/reader differ')
    if stop:
        if not _near(result.get('stopDelta'), result.get('stopDelta')) or not 0 < result['stopDelta'] < .15 or result.get('tailSnapshot') is not False:
            issues.append('Suppressant forceStop missed pre-effect boundary')
    elif (result.get('stopDelta') is not False
          or not _snapshot(result.get('tailSnapshot'), prep, spec, True, False, prep['tool'] if spec.get('laterTransfer') else False if spec.get('laterPrimary') else primary, False, output, worn=not spec.get('laterTransfer') and not spec.get('laterWear'))):
        issues.append('Suppressant exact old grip/output/debit absent before native reader')
    wanted = ([dict(phase='stop', succeeded=True)] if stop else
              [dict(phase='perform', succeeded=True)] + ([] if selection['kind'] == 'mp' else [dict(phase='complete', succeeded=True)]))
    boundaries = result.get('boundaries')
    if (not same(boundaries, wanted) and not (stop and same(boundaries, []))
            and not (last and selection['kind'] == 'mp' and same(boundaries, [dict(phase='stop', succeeded=True)]))):
        issues.append('Suppressant native lifecycle boundaries differ')
    if spent and selection['kind'] == 'mp':
        proof = result.get('authorityCompletion')
        if (type(proof) is not dict or set(proof) != {'transaction', 'kind', 'token', 'completed', 'nativeRemoved'}
                or type(proof.get('transaction')) is not int or not -128 <= proof['transaction'] <= 127 or proof['transaction'] == 0
                or proof.get('kind') != 'ISPutOutFire' or type(proof.get('token')) is not str
                or re.fullmatch(r'[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}', proof['token']) is None
                or proof.get('completed') is not True or proof.get('nativeRemoved') is not True):
            issues.append('Suppressant exact Host effect/native removal proof differs')
    elif result.get('authorityCompletion') is not False:
        issues.append('Unexpected suppressant Host effect receipt')
    if selection['kind'] == 'sp' and spent:
        effect_primary = output['id'] if output else prep['tool']
        if not _snapshot(result.get('bodyEffect'), prep, spec, True, False, effect_primary, False, output, worn=bool(spec.get('active'))):
            issues.append('Suppressant actual native complete effect absent')
    elif result.get('bodyEffect') is not False:
        issues.append('Unexpected local suppressant effect proof')
    diagnostics = [row for row in records(client, '[FIRE_TEST] ', 'SUPPRESSANT_DIAG') if row.get('case') == case]
    if not same(diagnostics, [dict(case=case, trial=1, restoreCount=int(restored), toolSurvives=not last)]):
        issues.append('Suppressant received final trial diagnostic differs')
    from .fire_later_primary import verify as verify_later
    issues.extend(verify_later(result, prep, bool(spec.get('laterPrimary')), same))
    from .fire_later_worn import verify as verify_worn
    issues.extend(verify_worn(result, prep, spec, same, _snapshot))
    outcome['outcome'] = {key: result.get(key) for key in ('editor', 'before', 'after', 'restoreCount',
        'restoreBeforeTail', 'toolSurvives', 'stopDelta', 'authorityCompletion')}
    return issues, outcome, None
