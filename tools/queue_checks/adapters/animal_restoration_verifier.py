"""Physical receipts for the no-P4 animal context-menu scenarios."""
from collections import Counter
import math

from .mod_tool_restoration_verifier import close, loan_transfer_errors, transfer_seen


PROFILES = {
    'animal-butcher': ('onButcherAnimal', 'ISButcherAnimal', 'Base.HuntingKnife'),
    'animal-shear': ('onShearAnimal', 'ISShearAnimal', 'Base.SheepShears'),
    'animal-shear-stop': ('onShearAnimal', 'ISShearAnimal', 'Base.SheepShears'),
    'animal-shear-stress': ('onShearAnimal', 'ISShearAnimal', 'Base.SheepShears'),
    'animal-feed': ('onFeedAnimalFood', 'ISFeedAnimalFromHand', 'Base.Carrots'),
    'animal-water': ('onGiveWater', 'ISGiveWaterToAnimal', 'Base.Bucket'),
}


def seed_errors(ids):
    case, row = ids['case'], ids['baseline']
    refs = [ids[k] for k in ('bagId', 'primaryId', 'secondaryId', 'tailId', 'toolId')]
    if (case not in PROFILES or row['case'] != case or not row['present'] or not row['worn']
            or any(type(i) is not int or i <= 0 for i in refs) or len(set(refs)) != len(refs)
            or row['primary'] != ids['primaryId'] or row['secondary'] != ids['secondaryId']
            or row['tool'] != ids['toolId'] or row['type'] != PROFILES[case][2] or row['source'] != 'bag'
            or not close(row['tailAmount'], 1) or case == 'animal-butcher' and not row['parts']
            or case == 'animal-water' and not close(row['amount'], .2)):
        return ['Initial target, selected input, backpack, original hands or independent drink differs']
    return []


def settled(ids, row, *, authority=False):
    case, before = ids['case'], ids['baseline']
    errors = []
    visual_wool = ids.get('host') and not authority
    if case in ('animal-shear-stress', 'animal-shear-stop'):
        if (row['tool'] != ids['toolId'] or row['primary'] != ids['toolId'] or row['source'] != 'root'
                or row['secondary'] != before['secondary'] or not row['worn']
                or not 0 <= row['condition'] <= before['condition'] or not row['present']):
            errors.append('Interrupted shear changed the tool location, grip, condition or target')
        before_ids = {p['id'] for p in before['products']}
        added = [p for p in row['products'] if p['id'] not in before_ids]
        if (type(row.get('wool')) not in (int, float) or not math.isfinite(row['wool'])
                or not 0 <= row['wool'] <= before['wool']):
            return errors + ['Selected ewe wool was unobserved after interruption']
        spent = len(added) if visual_wool else before['wool'] - row['wool']
        if (before['wool'] - spent < 1 or spent != len(added) or case == 'animal-shear-stress' and spent < 1
                or case == 'animal-shear-stop' and not ids['host'] and spent != 0
                or len({p['id'] for p in added}) != len(added)
                or any(p['type'] != 'Base.WoolRaw' or p['root'] for p in added)):
            errors.append('Partial native wool debit and exact floor output differ')
        return errors
    if any(row[key] != before[key] for key in ('primary', 'secondary', 'worn')):
        errors.append('Previous hands or original worn bag differ')
    if case == 'animal-feed' and row['tool'] is False:
        if row['source'] is not False:
            errors.append('Consumed food still has a source')
    elif (any(row[key] != before[key] for key in ('tool', 'type', 'source'))
            or not 0 <= row['condition'] <= before['condition']):
        errors.append('Surviving input was lost, substituted, repaired or left outside its original bag')
    if case == 'animal-butcher' and (row['present'] or row['parts']):
        errors.append('Selected hen carcass was not consumed')
    if case != 'animal-butcher' and not row['present']:
        errors.append('Selected live animal disappeared')
    if case == 'animal-shear' and (type(row.get('wool')) not in (int, float)
            or not math.isfinite(row['wool']) or not 0 <= row['wool'] <= before['wool']
            or not ids['host'] and row['wool'] >= 1):
        errors.append('Invalid amount of remaining wool for the selected ewe')
    if case == 'animal-water' and not close(row['amount'], 0):
        errors.append('Native watering did not spend the seeded water')
    if case == 'animal-feed' and row['tool'] is not False and not (abs(row['food']) < abs(before['food'])):
        errors.append('Native feed was neither spent nor reduced')
    initial = {p['id']: p for p in before['products']}
    final = {p['id']: p for p in row['products']}
    if (len(final) != len(row['products']) or not initial.keys() <= final.keys()
            or any(p != final[k] for k, p in initial.items() if k in final)):
        errors.append('Existing or newly produced item identities differ')
    new = [p for k,p in final.items() if k not in initial]
    expected = {'animal-butcher': {'Base.ChickenWhole':1,'Base.ChickenFoot':2,'Base.Chicken_Hen_Brown_Head':1}}.get(case, {})
    if case == 'animal-shear':
        # The Host duration can expire between native wool payments. A natural
        # end still requires actual yield, exact server debit and the matching
        # transaction outcome. A replicated wool quantity can lag on the owner.
        count = len(new) if visual_wool else before['wool'] - row['wool']
        if not 1 <= count <= before['wool']:
            errors.append('Normally completed shearing produced no paid wool or exceeded the seed')
        expected = {'Base.WoolRaw': count}
    if Counter(p['type'] for p in new) != expected or any(p['root'] != (case == 'animal-butcher') for p in new):
        errors.append('Native output quantity or destination differs')
    return errors


def expects_tail(ids):
    # The stock SP stop clears the queue. Host delivers stress as Done and
    # retains the next command even though the shearing itself was interrupted.
    return ids['case'] != 'animal-shear-stop' and (ids['case'] != 'animal-shear-stress' or ids['host'])


def result_errors(ids, row, *, authority):
    errors = settled(ids, row, authority=authority)
    if row['authority'] is not authority or expects_tail(ids) and not close(row['tailAmount'], 0):
        errors.append('Physical authority or independent drink completion differs')
    return errors


def evidence_errors(row, ids, selection):
    case = ids['case']
    if (row['producer'],row['bodyType']) != PROFILES[case][:2] or row['before'] != ids['baseline']:
        return ['Native producer or exact baseline differs']
    interrupted = case in ('animal-shear-stop', 'animal-shear-stress')
    if (not row['bodyProgress'] or expects_tail(ids) and not row['tailProgress'] or not row.get('usedTarget')
            or row.get('usedTool') != ids['toolId'] or row['bodyDuration'] == 1
            or row['editor'] != selection.get('options', {}).get('queue_editor_enabled', True)
            or expects_tail(ids) and not row.get('beforeTail')):
        return ['Native body, original target, held input or independent following action did not progress']
    terminal_errors = []
    if ids.get('host') and case in ('animal-shear', 'animal-shear-stress', 'animal-shear-stop'):
        terminal = 'canceled' if case == 'animal-shear-stop' else 'completed'
        outcome = False if case == 'animal-shear-stop' else 'unfinished' if interrupted else 'completed'
        # Base.stop resets the client queue and revokes its private observation.
        # The test also captured the server's terminal for the same started
        # token and transaction independently, including after a queue reset.
        private = row.get('shearTerminal')
        revoked = case == 'animal-shear-stop' and private is False
        if ((private != terminal and not revoked) or row.get('shearOutcome') != outcome
                or row.get('wireTerminal') != terminal or row.get('wireOutcome') != outcome):
            terminal_errors.append('Exact native shear receipt or own wool debit classification differs')
    if interrupted:
        transfers = row['diagnostics']['transfers']
        errors = terminal_errors + settled(ids, row['after'])
        if expects_tail(ids):
            errors.extend(settled(ids, row['beforeTail']))
        if (bool(row.get('stoppedByPlayer')) != (case == 'animal-shear-stop')
                or len(transfers) != 1 or transfers[0]['itemId'] != ids['toolId'] or not transfer_seen(transfers[0])):
            errors.append('Interruption attribution or pickup-only transfer history differs')
        return errors
    errors = terminal_errors + settled(ids, row['beforeTail'])
    if row['after']['tool'] is False and case == 'animal-feed':
        transfers = row['diagnostics']['transfers']
        if len(transfers) != 1 or transfers[0]['itemId'] != ids['toolId'] or not transfer_seen(transfers[0]):
            errors.append('Expected only the native pickup of the consumed food')
    else:
        errors.extend(loan_transfer_errors(row, ids, [ids['toolId']]))
    return errors
