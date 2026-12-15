"""Physical receipts for the no-P4 animal context-menu scenarios."""
from collections import Counter
import math

from .mod_tool_restoration import SEED, RELOAD
from .mod_tool_restoration_verifier import close, loan_transfer_errors, transfer_seen


PROFILES = {
    'animal-butcher': ('onButcherAnimal', 'ISButcherAnimal', 'Base.HuntingKnife'),
    'animal-shear': ('onShearAnimal', 'ISShearAnimal', 'Base.SheepShears'),
    'animal-shear-stop': ('onShearAnimal', 'ISShearAnimal', 'Base.SheepShears'),
    'animal-shear-stress': ('onShearAnimal', 'ISShearAnimal', 'Base.SheepShears'),
    'animal-feed': ('onFeedAnimalFood', 'ISFeedAnimalFromHand', 'Base.Carrots'),
    'animal-water': ('onGiveWater', 'ISGiveWaterToAnimal', 'Base.Bucket'),
}


REPEAT = 'animal-feed-carried-repeat'
CARRIED = ('animal-feed-carried', REPEAT, SEED, RELOAD)


def held_input(ids, row):
    return (ids.get('host') is True and row['case'] == ids['case']
            and type(row['carrier']) is int and row['carrier'] > 0
            and type(row['animal']) is int and row['animal'] == ids['targetId'] and row['animal'] >= 0
            and type(row['tool']) is int and row['tool'] == ids['toolId'] and row['tool'] > 0
            and row['tool'] != row['carrier']
            and type(row['online']) is int and row['online'] >= 0 and row['registered'] is True
            and row['carrot'] is True and row['fed'] is False and close(row['food'], -.08))


def seed_errors(ids):
    case, row = ids['case'], ids['baseline']
    if case in CARRIED:
        if case == RELOAD:
            if held_input(ids, row) and row['carrier'] == ids['carrierId']:
                return []
            return ['Restored Host animal route, grip, hunger or carrot differs']
        if case == SEED and (not row['carrot'] or not close(row['food'], -.08)):
            return ['Missing direct seed carrot']
        if case == REPEAT and (not close(ids.get('initialHunger'), .36) or not close(row['food'], -.08)):
            return ['Expected fresh carrot and partial hen hunger']
        if (row['case'] == case and row['tool'] == ids['toolId'] and row['food'] < 0
                and row['carrier'] is False and row['animal'] is False and row['fed'] is False):
            return []
        return ['Invalid initial carried feed input']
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


def repeat_result_errors(ids, row):
    first = row.get('first')
    if (not isinstance(first, dict) or first.get('case') != REPEAT or first.get('fed') is not True
            or first.get('carrier') != row['carrier'] or first.get('animal') != ids['targetId']
            or first.get('tool') != ids['toolId'] or row['tool'] != ids['toolId']):
        return ['Missing exact retained carrot or held hen after the first feed']
    # Stock hen hungerBoost is 9. Natural hunger can tick while walking, so
    # allow a small extra debit, never a refill or a second full portion.
    expected = ids['baseline']['food'] + ids['initialHunger'] / 9
    amount = first.get('food')
    if (type(amount) not in (int, float) or not expected - .001 <= amount <= expected + .001
            or type(row['food']) not in (int, float) or not amount <= row['food'] <= amount + .001):
        return ['Unexpected first portion or repeat feed debit']
    return []


def result_errors(ids, row, *, authority):
    if ids['case'] in CARRIED:
        if ids['case'] == SEED:
            if row['authority'] is authority and held_input(ids, row) and row['food'] == ids['baseline']['food']:
                return []
            return ['The Host seed needs the picked-up hen and untouched carrot']
        if ids['case'] == RELOAD:
            if (row['carrier'] != ids['carrierId'] or row['online'] != ids['baseline']['online']
                    or row['registered'] is not True or row['carrot'] is not False
                    or row['tool'] is not False or row['food'] is not False):
                return ['Reload must consume the whole carrot with the same registered hen']
        spent = (row['tool'] is False and row['food'] is False or row['tool'] == ids['toolId']
                 and type(row['food']) in (int, float) and ids['baseline']['food'] < row['food'] < 0)
        if (row['authority'] is authority and row['case'] == ids['case'] and row['fed'] is True
                and type(row['carrier']) is int and row['animal'] == ids['targetId'] and spent):
            return repeat_result_errors(ids, row) if ids['case'] == REPEAT else []
        return ['Missing exact carried animal, hunger change or food debit']
    errors = settled(ids, row, authority=authority)
    if row['authority'] is not authority or expects_tail(ids) and not close(row['tailAmount'], 0):
        errors.append('Physical authority or independent drink completion differs')
    return errors


def evidence_errors(row, ids, selection):
    case = ids['case']
    if case in CARRIED:
        if case == SEED:
            if (row['editor'] is selection.get('options', {}).get('queue_editor_enabled', True)
                    and row['producer'] == 'onPickupAnimal' and row['bodyType'] == 'ISPickupAnimal'
                    and row['before'] == ids['baseline'] and row.get('pickupStarted') is True
                    and row['bodyProgress'] is True and row['bodyDuration'] > 1 and not row['diagnostics']['transfers']):
                return []
            return ['No native pickup witnessed before saving']
        picked = row['picked']
        if case == RELOAD and (picked != ids['baseline'] or row.get('pickupStarted')
                               or row.get('terminals') != ['completed']):
            return ['Expected a native feed on the restored animal without a new pickup']
        editor = selection.get('options', {}).get('queue_editor_enabled', True)
        if case == REPEAT:
            first = row['after'].get('first')
            if (not isinstance(first, dict) or row.get('second') != first
                    or row.get('nextDenial') != row.get('denial')
                    or row.get('finished') != [1, 2]
                    or ids['host'] and row.get('terminals') != ['completed', 'completed']):
                return ['Repeat feed identity, protection or native completion differs']
        if (row['producer'] == 'onFeedAnimalFood' and row['bodyType'] == 'ISFeedAnimalFromHand'
                and row['before'] == ids['baseline'] and row['editor'] is editor
                and row.get('denial') == ('edit_carried_feed' if editor else None)
                and row['bodyProgress'] and row['bodyDuration'] > 1 and not row['diagnostics']['transfers']
                and picked['carrier'] == row['after']['carrier'] and picked['fed'] is False
                and picked['animal'] == row['usedAnimal'] == ids['targetId']
                and picked['tool'] == row['usedTool'] == ids['toolId']
                and picked['food'] == ids['baseline']['food']):
            return []
        return ['Carried feed pickup, pending protection, holder or selected input differs']
    if (row['producer'],row['bodyType']) != PROFILES[case][:2] or row['before'] != ids['baseline']:
        return ['Native producer or exact baseline differs']
    interrupted = case in ('animal-shear-stop', 'animal-shear-stress')
    if (not row['bodyProgress'] or expects_tail(ids) and not row['tailProgress'] or not row.get('usedTarget')
            or row.get('usedTool') != ids['toolId'] or row['bodyDuration'] == 1
            or row['editor'] != selection.get('options', {}).get('queue_editor_enabled', True)
            or expects_tail(ids) and not row.get('beforeTail')):
        return ['Native body, original target, held input or independent following action did not progress']
    terminal_errors = []
    if case == 'animal-feed' or case.startswith('animal-shear'):
        movement = row.get('movement')
        # Host shear perform does not clear the client flag. The authority
        # checks its own release in F.verify before returning a receipt.
        client_shear = ids.get('host') and case in ('animal-shear', 'animal-shear-stress')
        if (not isinstance(movement, dict) or movement.get('before') is not False
                or any(movement.get(k) is not True for k in ('queued', 'afterPreview', 'active'))
                or type(movement.get('settled')) is not bool
                or not client_shear and movement['settled']):
            terminal_errors.append('Animal movement hold differs at dispatch, preview, start or settlement')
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


def verify_peers(root):
    """Match both local actions to the one animal observed across the server barrier."""
    from pathlib import Path
    from .. import receipts

    prefix = '[MOD_TOOL_RESTORATION] '
    case = 'animal-care-peers'
    roles = ('client1', 'client2')
    errors = []

    def observation(role, key):
        log = (Path(root) / (role + '-launch.log')).read_text(errors='replace')
        if role in roles and receipts.records(log, prefix, 'COMPLETE') != [dict(cases=[case])]:
            errors.append(role + ' missing or duplicate peer completion')
        row, = receipts.records(log, prefix, key)
        return row

    try:
        authority = observation('server', 'PEER_AUTHORITY')
        owner, peer = [observation(role, 'PEER_CLIENT') for role in roles]
        for name in ('owner', 'peer', 'foodId', 'shearId', 'targetId'):
            if type(authority[name]) is not int or authority[name] < 0:
                errors.append('Invalid host identity ' + name)
        if (authority['owner'] == authority['peer'] or authority['foodId'] == authority['shearId']
                or authority['heldDuringPeer'] is not True or authority['released'] is not True
                or not 0 < authority['woolAfter'] <= authority['woolBefore'] == 5):
            errors.append('Missing overlapping actor holds or unexpected shear completion')
        for row, actor, item, kind in ((owner, 'owner', 'shearId', 'ISShearAnimal'),
                                       (peer, 'peer', 'foodId', 'ISFeedAnimalFromHand')):
            if (row['targetId'] != authority['targetId'] or row['actor'] != authority[actor]
                    or any(type(row[key]) is not int for key in ('actor', 'targetId', 'item'))
                    or row['item'] != authority[item] or row['body'] != kind
                    or row['denial'] != 'edit_animal_care' or row['queued'] is not True):
                errors.append('Unrelated or unprotected peer action for ' + actor)
        if (owner['afterStop'] is not False or peer['walk'] not in ('ISWalkToTimedAction', 'ISWalkToTimedActionF')
                or type(peer['afterStop']) is not bool or peer['afterStop'] is not peer['afterOwner']):
            errors.append('Missing approach interruption or local release observation')
    except (OSError, KeyError, TypeError, ValueError) as error:
        errors.append('Invalid animal peer evidence ' + str(error))
    return dict(issues=errors, outcomes=[dict(actor=role, case=case, status='failed' if errors else 'passed',
                                             reason='; '.join(errors)) for role in roles])
