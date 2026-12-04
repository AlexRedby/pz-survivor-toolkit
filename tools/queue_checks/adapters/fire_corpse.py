"""Native corpse ignition must earn cleanup with a new fire and exact stock debits."""
import math
import re
from ..receipts import records
from .razor_restoration import MODS

CASES = ['corpse-burn', 'corpse-burn-last-starter', 'corpse-burn-stop', 'corpse-burn-no-fire']
ROLES = [('bag', 'Base.Bag_Schoolbag'), ('starter', 'Base.Matches'), ('petrol', 'Base.PetrolCan'),
         ('oldPrimary', 'Base.Pen'), ('oldSecondary', 'Base.Pencil'), ('book', 'Base.BookCarpentry1')]


def same(a, b):
    if type(a) in (int, float) and type(b) in (int, float):
        return math.isfinite(a) and math.isfinite(b) and abs(a - b) <= 1e-5
    if type(a) is not type(b):
        return False
    if isinstance(a, dict):
        return a.keys() == b.keys() and all(same(v, b[k]) for k, v in a.items())
    if isinstance(a, list):
        return len(a) == len(b) and all(same(v, w) for v, w in zip(a, b))
    return a == b


def validate(selection):
    if not any(case in CASES for case in selection['cases']):
        return
    if (selection.get('mode') != 'toolkit' or selection.get('mods') != MODS
            or selection['kind'] == 'mp' and selection.get('options', {}).get('mp_host') is not True):
        raise ValueError('Corpse burning requires the selected pack without P4 and fresh SP/menu Host')


def snapshot(value, prep, stage):
    if type(value) is not dict or set(value) != {'corpse', 'resources', 'fire', 'bagWorn', 'primary', 'secondary', 'tailRead'}:
        return False
    before, last = stage == 'before', prep['case'] == 'corpse-burn-last-starter'
    stop, no_fire = prep['case'] == 'corpse-burn-stop', prep['case'] == 'corpse-burn-no-fire'
    paid, restore = not before and not stop, not before and not stop and not no_fire and stage != 'effect'
    fire = value['fire']
    if (type(fire) is not dict or set(fire) != {'objects', 'water'}
            or not same(fire['water'], no_fire)
            or type(fire['objects']) is not list or len(fire['objects']) != int(paid and not no_fire)
            or any(type(index) is not int or index < 0 for index in fire['objects'])
            or not (same(value['corpse'], prep['corpse']) or paid and not no_fire and stage != 'effect' and value['corpse'] is False)
            or value['bagWorn'] is not True
            or not same(value['tailRead'], stage == 'after' and not stop)
            or not same(value['primary'], prep['oldPrimary'] if before or restore else False if paid and last else prep['starter'])
            or not same(value['secondary'], prep['oldSecondary'] if before or restore else prep['petrol'])):
        return False
    rows = value['resources']
    if type(rows) is not list or len(rows) != len(ROLES):
        return False
    for n, (role, kind) in enumerate(ROLES):
        entry = prep['resources'][n]
        spent = paid and last and role == 'starter'
        supply = role in ('starter', 'petrol')
        expected = dict(id=prep[role], kind=kind, count=0 if spent else 1,
                        location='absent' if spent else 'bag' if supply and (before or restore) else 'root',
                        condition=False if spent else entry['condition'],
                        uses=entry['initialUses'] - int(paid and role == 'starter'),
                        amount=entry['initialAmount'] - (prep['petrolDebit'] if paid and role == 'petrol' else 0))
        if not same(rows[n], expected):
            return False
    return True


def verify_case(case, selection, result, preparations, receipts, client, authority):
    issues, outcome = [], dict(actor='client1', case=case, outcome={})
    if case not in CASES or len(preparations) != 1 or len(receipts) != 1:
        return ['Missing or duplicate corpse burn authority trial'], outcome, None
    prep, receipt = preparations[0], receipts[0]
    last, stop, no_fire = case == 'corpse-burn-last-starter', case == 'corpse-burn-stop', case == 'corpse-burn-no-fire'
    resources = prep.get('resources')
    if type(resources) is not list or len(resources) != len(ROLES):
        return ['Corpse burn prepared resource profile missing'], outcome, None
    ids = []
    for entry, (role, kind) in zip(resources, ROLES):
        if (type(entry) is not dict or set(entry) != {'role', 'kind', 'id', 'condition', 'initialUses', 'initialAmount'}
                or entry.get('role') != role or entry.get('kind') != kind or type(entry.get('id')) is not int
                or prep.get(role) != entry['id'] or type(entry.get('condition')) is not int or entry['condition'] < 0
                or not same(entry.get('initialUses'), (1 if last else 2) if role == 'starter' else 0)
                or not same(entry.get('initialAmount'), 2 if role == 'petrol' else 0)):
            return ['Corpse burn prepared exact resource profile differs'], outcome, None
        ids.append(entry['id'])
    if len(set(ids)) != len(ids):
        issues.append('Corpse burn prepared duplicate item identity')
    if (type(prep.get('corpse')) is not int or prep['corpse'] < 0 or prep.get('actionType') != 'ISBurnCorpseAction'
            or not same(prep.get('editor'), not last) or not same(prep.get('nativeDuration'), 110) or not same(prep.get('petrolDebit'), .1)
            or any(row.get('case') != case or not same(row.get('trial'), 1) for row in (prep, receipt))):
        issues.append('Corpse burn native corpse/action/trial differs')
    if (not snapshot(prep.get('baseline'), prep, 'before') or not same(result.get('before'), prep.get('baseline'))
            or not same(receipt.get('before'), prep.get('baseline'))):
        issues.append('Corpse burn baseline source/grip/world differs')
    if (not snapshot(result.get('after'), prep, 'after') or not same(receipt.get('after'), result.get('after'))
            or receipt.get('authority') is not True):
        issues.append('Corpse burn authoritative fire/debit/return/grip/reader differs')
    expected = dict(trial=1, status='passed', actionType='ISBurnCorpseAction', nativeDuration=110, editor=not last,
                    noP4=True, noWalk=True, bodyProgress=True, tailProgress=not stop, authorityVerified=True,
                    pickupCount=2, equipCount=2, restoreCount=0 if stop or no_fire else 2,
                    returnCount=0 if stop or no_fire else 1 if last else 2)
    if any(not same(result.get(key), value) for key, value in expected.items()):
        issues.append('Corpse burn native preparation/body/cleanup evidence differs')
    menu = result.get('menu')
    if (type(menu) is not dict or set(menu) != {'exact', 'javaBuilder', 'source', 'corpse', 'getUp'}
            or menu.get('exact') is not True or menu.get('javaBuilder') is not True
            or menu.get('corpse') != prep.get('corpse') or type(menu.get('getUp')) is not bool
            or type(menu.get('source')) is not str or not menu['source'].endswith('ActionQueueCorpseRestoration.lua')):
        issues.append('Corpse burn actual generated exact native menu missing')
    if stop:
        delta = result.get('stopDelta')
        if (type(delta) not in (int, float) or not 0 < delta < .15
                or not snapshot(result.get('stopSnapshot'), prep, 'tail') or result.get('tailSnapshot') is not False):
            issues.append('Corpse burn early native stop spent resources or advanced reader')
    elif (result.get('stopDelta') is not False or result.get('stopSnapshot') is not False
            or not snapshot(result.get('tailSnapshot'), prep, 'tail')):
        issues.append('Corpse burn reader preceded exact cleanup or retained no-fire loadout')
    completion = result.get('authorityCompletion')
    if not stop and selection['kind'] == 'mp':
        if (type(completion) is not dict or set(completion) != {'transaction', 'kind', 'token', 'completed', 'nativeRemoved', 'petrolOutcome'}
                or type(completion.get('transaction')) is not int or not -128 <= completion['transaction'] <= 127 or completion['transaction'] == 0
                or completion.get('kind') != 'ISBurnCorpseAction' or type(completion.get('token')) is not str
                or re.fullmatch(r'[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}', completion['token']) is None
                or completion.get('completed') is not True or completion.get('nativeRemoved') is not True
                or completion.get('petrolOutcome') != ('unavailable' if no_fire else 'completed')):
            issues.append('Corpse burn exact Host transaction/fire/debit result absent')
    elif completion is not False:
        issues.append('Unexpected corpse burn Host completion')
    if not stop and selection['kind'] == 'sp':
        if not snapshot(result.get('bodyEffect'), prep, 'effect'):
            issues.append('Corpse burn local native complete effect absent')
    elif result.get('bodyEffect') is not False:
        issues.append('Unexpected corpse burn local effect')
    boundaries = result.get('boundaries')
    wanted = [dict(phase=phase, succeeded=True) for phase in (['perform'] if selection['kind'] == 'mp' else ['perform', 'complete'])]
    if stop:
        if boundaries not in ([], [dict(phase='stop', succeeded=True)]):
            issues.append('Corpse burn native stop completed body')
    elif not same(boundaries, wanted):
        issues.append('Corpse burn native lifecycle differs')
    diagnostic = [row for row in records(client, '[FIRE_TEST] ', 'CORPSE_DIAG') if row.get('case') == case]
    if diagnostic != [dict(case=case, trial=1, restoreCount=expected['restoreCount'], returnCount=expected['returnCount'])]:
        issues.append('Corpse burn final diagnostic differs')
    outcome['outcome'] = {key: result.get(key) for key in ('before', 'after', 'menu', 'authorityCompletion', 'stopDelta', 'restoreCount', 'returnCount')}
    return issues, outcome, None
