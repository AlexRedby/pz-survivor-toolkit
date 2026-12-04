"""Preserve stock ReplacePrimary stowing through an explicit native equip."""
import math
from .fire_extinguisher import same
from ..receipts import records

CASES = ['sprayer-active-stow']
ROLES = [('tool', 'Base.KnapsackSprayer'), ('selected', 'Base.Pen'),
         ('oldSecondary', 'Base.Pencil'), ('book', 'Base.BookCarpentry1')]


def validate(selection):
    if not any(case in CASES for case in selection['cases']):
        return
    from .razor_restoration import MODS
    if (selection.get('mode') != 'toolkit' or selection.get('mods') != MODS
            or selection['kind'] == 'mp' and selection.get('options', {}).get('mp_host') is not True):
        raise ValueError('Sprayer requires the selected pack without P4 and fresh SP/menu Host')


def _item(value, entry, amount=False, worn=False, kind=None):
    if type(value) is not dict or set(value) != {'id', 'kind', 'count', 'root', 'condition', 'amount', 'fluid', 'worn'}:
        return False
    if not same({k: v for k, v in value.items() if k != 'amount'}, dict(id=entry['id'], kind=kind or entry['kind'], count=1,
                root=True, condition=entry['condition'], fluid='Water' if amount is not False else False, worn=worn)):
        return False
    return (value['amount'] is False if amount is False else type(value['amount']) in (int, float)
            and math.isfinite(value['amount']) and abs(value['amount']-amount) <= .00001)


def _snapshot(value, prep, output=None, read=False):
    if type(value) is not dict or set(value) != {'input', 'outputs', 'back', 'backCanonical', 'primary', 'secondary', 'selected', 'tailRead'}:
        return False
    tool = prep['resources'][0]
    if output is None:
        if not _item(value['input'], tool, 2, True) or not same(value['outputs'], []):
            return False
    elif (value['input'] is not False or not same(value['outputs'], [output])):
        return False
    return (same(value['back'], output['id'] if output else prep['tool']) and value['backCanonical'] is True
            and same(value['primary'], prep['selected'] if output else prep['tool'])
            and same(value['secondary'], prep['oldSecondary']) and same(value['tailRead'], read)
            and _item(value['selected'], prep['resources'][1]))


def verify_case(case, selection, result, preparations, receipts, client, authority):
    outcome = dict(actor='client1', case=case, outcome={})
    if len(preparations) != 1 or len(receipts) != 1:
        return ['Missing or duplicate sprayer authority trial'], outcome, None
    prep, receipt = preparations[0], receipts[0]
    resources = prep.get('resources')
    if type(resources) is not list or len(resources) != len(ROLES):
        return ['Sprayer prepared resource profile differs'], outcome, None
    ids = []
    for row, (role, kind) in zip(resources, ROLES):
        if (type(row) is not dict or set(row) != {'role', 'kind', 'id', 'condition'} or row['role'] != role or row['kind'] != kind
                or type(row['id']) is not int or not same(prep.get(role), row['id']) or type(row['condition']) is not int or row['condition'] <= 0):
            return ['Sprayer prepared resource identity differs'], outcome, None
        ids.append(row['id'])
    issues = []
    if len(set(ids)) != len(ids):
        issues.append('Sprayer prepared IDs overlap')
    existing = prep.get('existingOutputs')
    if not (existing == [] or type(existing) is dict and all(type(k) is str and k.lstrip('-').isdigit() and v is True for k, v in existing.items())):
        issues.append('Sprayer existing output identities differ')
    for row in (prep, receipt):
        if row.get('case') != case or not same(row.get('trial'), 1):
            issues.append('Sprayer authority case/trial differs')
    wanted = dict(trial=1, status='passed', actionType='ISEquipWeaponAction', nativeDuration=50, explicitEquip=True,
                  noP4=True, actionProgress=True, tailProgress=True, authorityVerified=True)
    if any(not same(result.get(k), v) for k, v in wanted.items()):
        issues.append('Sprayer explicit native equip/reader evidence differs')
    after = result.get('after')
    outputs = after.get('outputs') if type(after) is dict else None
    output = outputs[0] if type(outputs) is list and len(outputs) == 1 and type(outputs[0]) is dict else None
    if output is None:
        return issues + ['Sprayer lacks exactly one native stowed output'], outcome, None
    entry = dict(resources[0], id=output.get('id'))
    if (type(output.get('id')) is not int or output['id'] in ids or type(existing) is dict and str(output['id']) in existing
            or not _item(output, entry, 2, True, 'Base.KnapsackSprayer_Stowed')):
        issues.append('Sprayer replacement identity/type/fluid/worn state differs')
    if (not _snapshot(prep.get('baseline'), prep) or not same(result.get('before'), prep.get('baseline'))
            or not same(receipt.get('before'), prep.get('baseline'))):
        issues.append('Sprayer exact initial active/back/fluid state differs')
    if (not _snapshot(after, prep, output, True) or not same(receipt.get('after'), after) or receipt.get('authority') is not True
            or not _snapshot(result.get('tailSnapshot'), prep, output)):
        issues.append('Sprayer authoritative replacement/removal/back/reader differs')
    boundaries = [dict(phase='perform', succeeded=True)]
    if selection['kind'] == 'sp':
        boundaries.append(dict(phase='complete', succeeded=True))
        if not _snapshot(result.get('bodyEffect'), prep, output):
            issues.append('Sprayer actual native completion effect absent')
    elif result.get('bodyEffect') is not False:
        issues.append('Unexpected local sprayer effect proof')
    if not same(result.get('boundaries'), boundaries):
        issues.append('Sprayer native equip lifecycle differs')
    if not same([row for row in records(client, '[FIRE_TEST] ', 'SPRAYER_DIAG') if row.get('case') == case], [dict(case=case, trial=1)]):
        issues.append('Sprayer final trial diagnostic differs')
    outcome['outcome'] = {key: result.get(key) for key in ('before', 'after', 'tailSnapshot')}
    return issues, outcome, None
