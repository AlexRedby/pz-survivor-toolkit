"""Stock fire cursor, exact debit and old primary restoration before a reader."""
import re
from ..receipts import records

CASES = ['extinguisher-live', 'extinguisher-editor-off', 'extinguisher-stop',
         'extinguisher-already-out', 'extinguisher-last-charge', 'extinguisher-later-primary']
ROLES = [('tool', 'Base.Extinguisher'), ('oldPrimary', 'Base.Pen'),
         ('oldSecondary', 'Base.Pencil'), ('book', 'Base.BookCarpentry1')]


def same(a, b):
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
    from .razor_restoration import MODS
    if (selection.get('mode') != 'toolkit' or selection.get('mods') != MODS
            or selection['kind'] == 'mp' and selection.get('options', {}).get('mp_host') is not True):
        raise ValueError('Extinguisher requires the selected pack without P4 and fresh SP/menu Host')


def roles(prep):
    return ROLES + ([('replacement', 'Base.Eraser')] if prep.get('case') == 'extinguisher-later-primary' else [])


def _snapshot(value, prep, uses, burning, primary, read, depleted=False):
    if (type(value) is not dict or set(value) != {'fire', 'resources', 'primary', 'secondary', 'tailRead'}
            or not same(value['fire'], dict(burning=burning, objects=int(burning)))
            or not same(value['primary'], primary)
            or type(value['secondary']) is not int or value['secondary'] != prep.get('oldSecondary')
            or type(value['tailRead']) is not bool or value['tailRead'] != read):
        return False
    rows = value['resources']
    if type(rows) is not list or len(rows) != len(roles(prep)):
        return False
    for n, (role, kind) in enumerate(roles(prep)):
        row = rows[n]
        if (type(row) is not dict or set(row) != {'id', 'kind', 'count', 'root', 'condition', 'uses'}
                or type(row['id']) is not int or row['id'] != prep.get(role) or row['kind'] != kind
                or type(row['count']) is not int or type(row['root']) is not bool
                or type(row['uses']) is not int or row['uses'] != (uses if n == 0 else 0)):
            return False
        if n == 0 and depleted and row['count'] == 0:
            if row['root'] or row['condition'] is not False:
                return False
        elif (row['count'] != 1 or row['root'] is not True or type(row['condition']) is not int
              or row['condition'] != prep['resources'][n].get('condition')):
            return False
    return True


def verify_case(case, selection, result, preparations, receipts, client, authority):
    issues = []
    outcome = dict(actor='client1', case=case, outcome={})
    if len(preparations) != 1 or len(receipts) != 1:
        return ['Missing or duplicate extinguisher authority trial'], outcome, None
    prep, receipt = preparations[0], receipts[0]
    stop, noop, last = case == 'extinguisher-stop', case == 'extinguisher-already-out', case == 'extinguisher-last-charge'
    spent = not stop and not noop
    later = case == 'extinguisher-later-primary'
    restored = spent and not later
    initial = 1 if last else 3
    for row in (prep, receipt):
        if row.get('case') != case or type(row.get('trial')) is not int or row['trial'] != 1:
            issues.append('Extinguisher authority case/trial differs')
    resources = prep.get('resources')
    valid = type(resources) is list and len(resources) == len(roles(prep))
    if valid:
        ids = []
        for entry, (role, kind) in zip(resources, roles(prep)):
            if (type(entry) is not dict or set(entry) != {'role', 'kind', 'id', 'condition', 'initialUses'}
                    or entry.get('role') != role or entry.get('kind') != kind
                    or type(entry.get('id')) is not int or prep.get(role) != entry['id']
                    or type(entry.get('condition')) is not int or type(entry.get('initialUses')) is not int
                    or entry['initialUses'] != (initial if role == 'tool' else 0)):
                valid = False
                break
            ids.append(entry['id'])
        valid = valid and len(set(ids)) == len(ids)
    if not valid:
        return ['Extinguisher exact prepared resource profile differs'], outcome, None
    editor = case != 'extinguisher-editor-off'
    if prep.get('editor') is not editor or prep.get('actionType') != 'ISPutOutFire' or prep.get('nativeDuration') != 50:
        issues.append('Extinguisher native producer preparation differs')
    expected = dict(trial=1, status='passed', actionType='ISPutOutFire', nativeDuration=50, editor=editor,
                    menu=True, cursor=True, noWalk=True, noP4=True, actionProgress=True,
                    tailProgress=not stop, restoreCount=int(restored), restoreBeforeTail=restored,
                    authorityVerified=True)
    if any(not same(result.get(k), v) for k, v in expected.items()):
        issues.append('Extinguisher native producer/progress/return evidence differs')
    if (not _snapshot(prep.get('baseline'), prep, initial, True, prep['oldPrimary'], False)
            or not same(result.get('before'), prep.get('baseline')) or not same(receipt.get('before'), prep.get('baseline'))):
        issues.append('Extinguisher exact initial hands/root/fire differ')
    primary = prep['replacement'] if later else prep['oldPrimary'] if spent else prep['tool']
    after = result.get('after')
    if (not _snapshot(after, prep, initial-int(spent), stop, primary, not stop, depleted=last)
            or not same(receipt.get('after'), after) or receipt.get('authority') is not True
            or receipt.get('invalidated') is not noop):
        issues.append('Extinguisher exact authoritative debit/fire/hands/reader differ')
    def tool_row(value):
        rows = value.get('resources') if type(value) is dict else None
        return rows[0] if type(rows) is list and rows and type(rows[0]) is dict else {}
    if result.get('toolSurvives') is not (tool_row(after).get('count') == 1):
        issues.append('Extinguisher stock survival differs')
    if stop:
        delta = result.get('stopDelta')
        if type(delta) not in (int, float) or not 0 < delta < .15 or result.get('tailSnapshot') is not False:
            issues.append('Extinguisher forceStop missed pre-effect boundary')
    elif (result.get('stopDelta') is not False or not _snapshot(result.get('tailSnapshot'), prep,
          initial-int(spent), False, False if later else primary, False, depleted=last)):
        issues.append('Extinguisher exact grip/fire/debit absent before native reader')
    boundaries = result.get('boundaries')
    wanted = ([dict(phase='stop', succeeded=True)] if stop else
              [dict(phase='perform', succeeded=True)] + ([] if selection['kind'] == 'mp' else [dict(phase='complete', succeeded=True)]))
    # forceStop can retire the native action without passing through the Lua
    # lifecycle observer. The early progress, untouched fire and charge, and
    # absent reader and restore still prove that no body completion occurred.
    native_early_stop = stop and same(boundaries, [])
    earned_depletion_stop = last and selection['kind'] == 'mp' and same(boundaries, [dict(phase='stop', succeeded=True)])
    if not same(boundaries, wanted) and not native_early_stop and not earned_depletion_stop:
        issues.append('Extinguisher native lifecycle boundaries differ')
    if spent and selection['kind'] == 'mp':
        proof = result.get('authorityCompletion')
        if (type(proof) is not dict or set(proof) != {'transaction', 'kind', 'token', 'completed', 'nativeRemoved'}
                or type(proof.get('transaction')) is not int or not -128 <= proof['transaction'] <= 127 or proof['transaction'] == 0
                or proof.get('kind') != 'ISPutOutFire' or type(proof.get('token')) is not str
                or re.fullmatch(r'[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}', proof['token']) is None
                or proof.get('completed') is not True or proof.get('nativeRemoved') is not True):
            issues.append('Extinguisher exact Host effect/native removal proof differs')
    elif result.get('authorityCompletion') is not False:
        issues.append('Unexpected extinguisher Host effect receipt')
    if selection['kind'] == 'sp' and not stop:
        effect = result.get('bodyEffect')
        effect_primary = prep['tool'] if not last or tool_row(effect).get('count') == 1 else False
        # Native depletion can clear the primary hand before restoring the old grip.
        expected_effect = dict(effect) if type(effect) is dict else {}
        expected_effect['primary'] = prep['tool']
        if (type(effect) is not dict or not same(effect.get('primary'), effect_primary)
                or not _snapshot(expected_effect, prep, initial-int(spent), False, prep['tool'], False, depleted=last)):
            issues.append('Extinguisher actual native complete effect absent')
    elif result.get('bodyEffect') is not False:
        issues.append('Unexpected local extinguisher effect proof')
    invalidations = [row for row in records(authority, '[FIRE_TEST] ', 'EXTINGUISH_INVALIDATED') if row.get('case') == case]
    if noop:
        invalidation = result.get('invalidation')
        if (len(invalidations) != 1 or not same(invalidations[0], invalidation)
                or type(invalidation) is not dict or invalidation.get('authority') is not True
                or invalidation.get('trial') != 1 or invalidation.get('case') != case
                or not _snapshot(invalidation.get('before'), prep, initial, True, prep['tool'], False)
                or not _snapshot(invalidation.get('after'), prep, initial, False, prep['tool'], False)):
            issues.append('Extinguisher no-op lacks exact pre-completion authority extinguish')
    elif invalidations or result.get('invalidation') is not False:
        issues.append('Unexpected external extinguisher invalidation')
    diagnostics = [row for row in records(client, '[FIRE_TEST] ', 'EXTINGUISH_DIAG') if row.get('case') == case]
    if diagnostics != [dict(case=case, trial=1, restoreCount=int(restored), toolSurvives=result.get('toolSurvives'))]:
        issues.append('Extinguisher received final trial diagnostic differs')
    from .fire_later_primary import verify as verify_later
    issues.extend(verify_later(result, prep, later, same))
    outcome['outcome'] = {key: result.get(key) for key in ('editor', 'before', 'after', 'restoreCount',
        'restoreBeforeTail', 'toolSurvives', 'stopDelta', 'invalidation', 'authorityCompletion')}
    return issues, outcome, None
