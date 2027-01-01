"""Physical receipts for the no-P4 animal context-menu scenarios."""
from collections import Counter
import math

from .mod_tool_restoration import (
    BAG_ADJACENT, CARRIED_GRAIN, CARRIED_MILK, CARRIED_MILK_LEFT, CARRIED_REMAINDER, CARRIED_SUPPLIES, SEED, RELOAD,
)
from .mod_tool_restoration_verifier import MILK_FLOAT_TOLERANCE, close, loan_transfer_errors, same_milk_amount, transfer_seen


PROFILES = {
    'animal-butcher': ('onButcherAnimal', 'ISButcherAnimal', 'Base.HuntingKnife'),
    'animal-shear': ('onShearAnimal', 'ISShearAnimal', 'Base.SheepShears'),
    'animal-shear-stop': ('onShearAnimal', 'ISShearAnimal', 'Base.SheepShears'),
    'animal-shear-stress': ('onShearAnimal', 'ISShearAnimal', 'Base.SheepShears'),
    'animal-feed': ('onFeedAnimalFood', 'ISFeedAnimalFromHand', 'Base.Carrots'),
    'animal-water': ('onGiveWater', 'ISGiveWaterToAnimal', 'Base.Bucket'),
}


CARRIED_FEED = 'animal-feed-carried'
REPEAT = 'animal-feed-carried-repeat'
BAG_FEED = 'animal-feed-carried-bag'
BAG_REPEAT = 'animal-feed-carried-bag-repeat'
BAG_REPEATS = (BAG_REPEAT, BAG_ADJACENT)
REPEATS = (REPEAT, *BAG_REPEATS)
BAG_LOST = 'animal-feed-carried-bag-lost'
BAGS = (BAG_FEED, *BAG_REPEATS, BAG_LOST)
PICKUPS = (CARRIED_FEED, REPEAT, *BAGS)
CARRIED = (*PICKUPS, SEED, RELOAD)
GRAIN_REMAINDER = (CARRIED_REMAINDER, CARRIED_MILK_LEFT)
MILK_LEFT_SEED = .17


def bag_state(ids, row, *, worn, retained):
    return (type(row.get('bag')) is int and row['bag'] == ids['bagId']
            and row.get('worn') is worn and row.get('inBag') is retained
            and type(row.get('contents')) is int and row['contents'] == int(retained))


def held_input(ids, row):
    return (ids.get('host') is True and row['case'] == ids['case']
            and type(row['carrier']) is int and row['carrier'] > 0
            and type(row['animal']) is int and row['animal'] == ids['targetId'] and row['animal'] >= 0
            and type(row['tool']) is int and row['tool'] == ids['toolId'] and row['tool'] > 0
            and row['tool'] != row['carrier']
            and type(row['online']) is int and row['online'] >= 0 and row['registered'] is True
            and row['carrot'] is True and row['fed'] is False and close(row['food'], -.08))


def exact_int(value, expected):
    return type(value) is int and value == expected


def exact_zero(value):
    return type(value) in (int, float) and value == 0


def supply_seed_errors(ids, row):
    grain, bottle = ids['grainId'], ids['bottleId']
    case = ids['case']
    uses = {CARRIED_GRAIN: 1, CARRIED_MILK: 10, CARRIED_REMAINDER: 7, CARRIED_MILK_LEFT: 7}[case]
    grain_first = case != CARRIED_MILK
    tool, next_tool = (grain, bottle) if grain_first else (bottle, grain)
    milk_ok = (same_milk_amount(row['milk'], MILK_LEFT_SEED) if case == CARRIED_MILK_LEFT
               else close(row['milk'], 1 if case == CARRIED_GRAIN else .01))
    if (any(type(item) is not int or item <= 0 for item in (grain, bottle)) or grain == bottle
            or not exact_int(ids['toolId'], tool) or not exact_int(ids['nextId'], next_tool)
            or type(ids['targetId']) is not int or ids['targetId'] < 0
            or not close(ids.get('initialHunger'), .56) or not close(ids.get('initialThirst'), .56)
            or row['case'] != ids['case']
            or any(row[key] is not False for key in ('carrier', 'animal', 'hunger', 'thirst'))
            or not exact_int(row['grain'], grain) or not exact_int(row['bottle'], bottle)
            or not exact_int(row['uses'], uses)
            or not milk_ok or row['pure'] is not True
            or not exact_int(row['empty'], 0) or not exact_int(row['outputs'], 0)):
        return ['Initial grain, milk, empty sack count or carried animal differs']
    return []


def supply_identity(ids, row, carrier):
    return (row.get('case') == ids['case']
            and type(carrier) is int and carrier > 0 and carrier not in (ids['grainId'], ids['bottleId'])
            and exact_int(row.get('carrier'), carrier)
            and exact_int(row.get('animal'), ids['targetId'])
            and exact_int(row.get('bottle'), ids['bottleId']))


def supply_result_errors(ids, row, authority):
    first = row.get('first')
    if row.get('authority') is not authority or not isinstance(first, dict):
        return ['Missing live first feed expense on this side']
    carrier = row.get('carrier')
    if any(not supply_identity(ids, snapshot, carrier) for snapshot in (first, row)):
        return ['Carried animal, holder or original bottle changed']

    errors = []
    case = ids['case']
    if (not close(first['hunger'], 0 if case in GRAIN_REMAINDER else .36)
            or not close(first['thirst'], .36 if case == CARRIED_MILK else .56)):
        errors.append('First feed hunger or thirst differs')
    if case == CARRIED_MILK_LEFT:
        final_stats_ok = exact_zero(row['hunger']) and exact_zero(row['thirst'])
    else:
        final_stats_ok = close(row['hunger'], 0) and close(row['thirst'], 0 if case == CARRIED_GRAIN else .36)
    if not final_stats_ok:
        errors.append('Final hunger or thirst differs')

    if case in GRAIN_REMAINDER:
        if any(not exact_int(s['grain'], ids['grainId']) or not exact_int(s['uses'], 1)
               or not exact_int(s['empty'], 0) or not exact_int(s['outputs'], 0) for s in (first, row)):
            errors.append('The original grain bag must retain one use without an empty sack')
        if case == CARRIED_MILK_LEFT:
            # Three native sips, each taking between .2/9 and .5/9 L.
            remaining = row['milk']
            if (not same_milk_amount(first['milk'], MILK_LEFT_SEED) or first['pure'] is not True
                    or row['pure'] is not True or type(remaining) not in (int, float) or not remaining > 0
                    or not .2 / 3 - MILK_FLOAT_TOLERANCE <= first['milk'] - remaining <= .5 / 3 + MILK_FLOAT_TOLERANCE):
                errors.append('The original bottle did not retain milk after the three-sip debit')
        elif (not close(first['milk'], .01) or first['pure'] is not True
              or not close(row['milk'], 0) or row['pure'] is not False):
            errors.append('The first feed spent milk or the second feed did not empty the original bottle')
    elif case == CARRIED_GRAIN:
        # The second feed takes three sips with a random native dose of .2/9 to .5/9 per sip.
        milk = row['milk']
        if (not close(first['milk'], 1) or first['pure'] is not True or row['pure'] is not True
                or type(milk) not in (int, float) or not 1 - .5/3 - .0001 <= milk <= 1 - .2/3 + .0001):
            errors.append('The first feed spent milk or the second milk dose differs')
        empty = first['empty']
        if (type(empty) is not int or empty <= 0 or empty in (ids['grainId'], ids['bottleId'], carrier)
                or any(s['grain'] is not False or not exact_int(s['uses'], 0)
                       or not exact_int(s['outputs'], 1) or not exact_int(s['empty'], empty)
                       for s in (first, row))):
            errors.append('The spent grain bag did not produce and retain one exact empty sack')
    else:
        if (not exact_int(first['uses'], 10) or not exact_int(row['uses'], 6)
                or any(not exact_int(s['grain'], ids['grainId']) for s in (first, row))):
            errors.append('The original grain bag did not retain the exact four-use debit')
        if any(not close(s['milk'], 0) or s['pure'] is not False
               or not exact_int(s['empty'], 0) or not exact_int(s['outputs'], 0) for s in (first, row)):
            errors.append('Bottle is not empty or an unexpected empty sack appeared')
    return errors


def milk_completion_errors(row, ids):
    completion = row.get('milkCompletion')
    if not isinstance(completion, dict) or not isinstance(completion.get('server'), dict):
        return ['Missing the second feed’s first accepted Host completion']
    server, online = completion['server'], completion.get('online')
    after = row['after']
    if (type(online) is not int or online < 0 or not exact_int(server.get('online'), online)
            or not exact_int(server.get('carrier'), after['carrier']) or not exact_int(server.get('animal'), ids['targetId'])
            or not exact_int(server.get('tool'), ids['bottleId']) or server.get('kind') != 'Base.FeedingBottle'
            or not same_milk_amount(server.get('milk'), after['milk'])
            or not same_milk_amount(server.get('milk'), row['authority']['milk'])):
        return ['Server completion does not identify the original held meal and actual milk remainder']
    if any(not exact_zero(snapshot.get(stat)) for snapshot in (completion, server) for stat in ('hunger', 'thirst')):
        return ['Hunger or thirst is nonzero at the second feed’s first accepted Host completion']
    return []


def supply_evidence_errors(row, ids, selection):
    editor = selection.get('options', {}).get('queue_editor_enabled', True)
    denial = 'edit_unknown' if editor else None
    picked, after = row['picked'], row['after']
    first = after.get('first')
    if (row['case'] != ids['case'] or row['before'] != ids['baseline']
            or not supply_identity(ids, picked, after.get('carrier'))
            or picked != dict(ids['baseline'], carrier=picked['carrier'], animal=ids['targetId'], hunger=.56, thirst=.56)
            or row.get('pickupStarted') is not True
            or row['producer'] != 'onFeedAnimalFood' or row['bodyType'] != 'ISFeedAnimalFromHand'
            or row['menu'] != 'ISInventoryPaneContextMenu.createMenu+ISContextMenu.onMouseUp'
            or not exact_int(row['usedAnimal'], ids['targetId'])
            or not exact_int(row['usedTool'], ids['toolId']) or not exact_int(row['usedSecond'], ids['nextId'])
            or row['bodyProgress'] is not True or not math.isfinite(row['bodyDuration']) or row['bodyDuration'] <= 1
            or row.get('betweenProgress') is not True or row.get('tailProgress') is not True
            or row['tailQueued'] is not True or row['finished'] != [1, 2]
            or ids['host'] and row.get('terminals') != ['completed', 'completed']
            or row['editor'] is not editor or row.get('denial') != denial or row.get('nextDenial') != denial
            or row['diagnostics']['transfers'] or row['diagnostics']['blocked']):
        return ['Native menu selection, original food, independent walks, completion or editor protection differs']
    walk, feed = 'ISWalkToTimedAction', 'ISFeedAnimalFromHand'
    if [action['type'] for action in row['actions']] != [walk, feed, walk, feed, walk]:
        return ['Feed actions did not retain their separate native walks']
    if not isinstance(first, dict) or row.get('second') != first:
        return ['The first paid effect was not still visible when the second feed progressed']
    if ids['case'] == CARRIED_MILK_LEFT:
        kind = selection.get('kind')
        if type(ids['host']) is not bool or kind in ('sp', 'mp') and ids['host'] is not (kind == 'mp'):
            return ['Milk completion evidence does not match the selected game mode']
        if ids['host']:
            return milk_completion_errors(row, ids)
    return []


def seed_errors(ids):
    case, row = ids['case'], ids['baseline']
    if case in CARRIED_SUPPLIES:
        return supply_seed_errors(ids, row)
    if case in CARRIED:
        if case == RELOAD:
            if held_input(ids, row) and row['carrier'] == ids['carrierId']:
                return []
            return ['Restored Host animal route, grip, hunger or carrot differs']
        if case == SEED and (not row['carrot'] or not close(row['food'], -.08)):
            return ['Missing direct seed carrot']
        if case in BAG_REPEATS and not close(row.get('husbandry'), 0):
            return ['The repeated bag meal needs an untrained player']
        if case == BAG_LOST and (row.get('inRoot') is not False or row.get('hunger') is not False
                or not close(row.get('husbandry'), 0)):
            return ['The lost-meal control needs a fresh untrained player and a carrot in the bag']
        if case in BAGS and (type(ids.get('bagId')) is not int or ids['bagId'] <= 0
                or ids['bagId'] == ids['toolId'] or not bag_state(ids, row, worn=False, retained=True)):
            return ['The selected fresh carrot must start in the original unequipped bag']
        if case in PICKUPS and (not close(row['food'], -.08)
                or type(row['tool']) is not int or type(ids['toolId']) is not int or ids['toolId'] <= 0
                or type(ids['targetId']) is not int or ids['targetId'] < 0):
            return ['Expected the exact fresh carrot and seeded hen']
        if (case in (CARRIED_FEED, BAG_FEED) and 'initialHunger' in ids
                or case in REPEATS and not close(ids.get('initialHunger'), .54 if case in BAG_REPEATS else .36)):
            return ['Unexpected initial hen hunger for carried feed']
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
    if (not isinstance(first, dict) or first.get('case') != ids['case'] or first.get('fed') is not True
            or type(first.get('carrier')) is not int or first['carrier'] != row['carrier']
            or type(first.get('animal')) is not int or first['animal'] != ids['targetId']
            or type(first.get('tool')) is not int or first['tool'] != ids['toolId']
            or type(row['tool']) is not int or row['tool'] != ids['toolId']):
        return ['Missing exact retained carrot or held hen after the first feed']
    case = ids['case']
    if case in BAG_REPEATS and not bag_state(ids, first, worn=True, retained=True):
        return ['The remaining carrot left the worn bag after the first portion']
    # B42.23.0 AnimalData.eatItem spends hunger / hungerBoost when the food
    # exceeds that amount. A .54 deficit leaves only .02 of the .08 bag carrot.
    # Natural hunger ticks can account for a small further debit.
    expected = ids['baseline']['food'] + ids['initialHunger'] / 9
    amount = first.get('food')
    if (type(amount) not in (int, float) or not expected - .001 <= amount <= expected + .001
            or type(row['food']) not in (int, float) or not amount <= row['food'] <= amount + .001):
        return ['Unexpected first portion or repeat feed debit']
    if case in BAG_REPEATS:
        paid, final = first.get('husbandry'), row.get('husbandry')
        if (type(paid) not in (int, float) or not paid > ids['baseline']['husbandry']
                or type(final) not in (int, float) or not final >= paid
                or (row['food'] == amount) != (final == paid)):
            return ['Husbandry experience must match actual carrot consumption']
        if case == BAG_ADJACENT and (row['food'] != amount or final != paid):
            return ['The adjacent feed changed the exact remainder or Husbandry XP']
    return []

def adjacent_feed_errors(row, ids):
    walk, feed = 'ISWalkToTimedAction', 'PZSurvivorToolkitFeedFromBag'
    if [action.get('type') for action in row.get('actions', [])] != [walk, feed, feed, walk]:
        return ['Expected two adjacent native feeds between the preparation walk and independent walk']
    phases = ('perform',) if ids['host'] else ('perform', 'complete')
    expected = [f'{action}-{phase}' for action in ('first', 'second') for phase in phases] + ['tail-perform']
    if row.get('adjacentPhases') != expected or row.get('tailArrived') is not True:
        return ['A native feed or the independent walk did not finish in order']
    first, second = row.get('firstStart'), row.get('secondStart')
    if (not isinstance(first, dict) or any(type(first.get(key)) not in (int, float)
            or not math.isfinite(first[key]) or first[key] <= 1 for key in ('luaTime', 'nativeTime'))
            or any(first.get(key) is not True for key in ('startedMeal', 'sound'))):
        return ['The first feed did not demonstrate the full native meal start']
    if (not isinstance(second, dict) or any(type(second.get(key)) not in (int, float) or second[key] != 1
            for key in ('luaTime', 'nativeTime'))
            or any(second.get(key) is not False for key in ('startedMeal', 'sound'))):
        return ['The adjacent feed started the full timer or entered the native meal start']
    if not ids['host'] and row.get('second') != row['after']['first']:
        return ['SP did not observe the exact first payment before the skipped second feed']
    return []


def result_errors(ids, row, *, authority):
    case = ids['case']
    if case in CARRIED_SUPPLIES:
        return supply_result_errors(ids, row, authority)
    if case in CARRIED:
        if case == SEED:
            if row['authority'] is authority and held_input(ids, row) and row['food'] == ids['baseline']['food']:
                return []
            return ['The Host seed needs the picked-up hen and untouched carrot']
        if case == RELOAD:
            if (row['carrier'] != ids['carrierId'] or row['online'] != ids['baseline']['online']
                    or row['registered'] is not True or row['carrot'] is not False
                    or row['tool'] is not False or row['food'] is not False):
                return ['Reload must consume the whole carrot with the same registered hen']
        if case == BAG_LOST:
            if (row['authority'] is authority and row['case'] == case and row.get('inRoot') is True
                    and bag_state(ids, row, worn=True, retained=False) and type(row['carrier']) is int
                    and row['carrier'] not in (ids['toolId'], ids['bagId'])
                    and row['carrier'] > 0 and type(row['animal']) is int and row['animal'] == ids['targetId']
                    and type(row['tool']) is int and row['tool'] == ids['toolId'] and row['food'] == ids['baseline']['food']
                    and row.get('fed') is False and close(row.get('hunger'), 1)
                    and close(row.get('husbandry'), ids['baseline']['husbandry'])):
                return []
            return ['The moved meal was spent, the hen was fed or the player earned XP']
        if (row['authority'] is not authority or row['case'] != case or row['fed'] is not True
                or type(row['carrier']) is not int or row['animal'] != ids['targetId']):
            return ['Missing exact carried animal or hunger change']
        if case in PICKUPS and (type(row['animal']) is not int
                or row['carrier'] <= 0 or row['carrier'] == ids['toolId']):
            return ['Invalid carried animal or holder identity']
        if case in BAGS and not bag_state(ids, row, worn=True, retained=case in BAG_REPEATS):
            return ['Carried meal bag or exact contents changed']
        if case in REPEATS:
            return repeat_result_errors(ids, row)
        # A hen with hunger 1 eats the entire .08 carrot: .08 <= 1 / 9.
        if row['tool'] is False and row['food'] is False:
            return []
        return ['Expected the whole selected carrot to be consumed']
    errors = settled(ids, row, authority=authority)
    if row['authority'] is not authority or expects_tail(ids) and not close(row['tailAmount'], 0):
        errors.append('Physical authority or independent drink completion differs')
    return errors


def evidence_errors(row, ids, selection):
    case = ids['case']
    if case in CARRIED_SUPPLIES:
        return supply_evidence_errors(row, ids, selection)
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
        if case in PICKUPS and (not isinstance(picked, dict) or picked.get('case') != case
                or type(picked.get('carrier')) is not int or picked['carrier'] <= 0
                or picked['carrier'] == ids['toolId']
                or any(type(picked.get(key)) is not int for key in ('animal', 'tool'))
                or any(type(row.get(key)) is not int for key in ('usedAnimal', 'usedTool'))):
            return ['Invalid pickup, animal or selected food identity']
        editor = selection.get('options', {}).get('queue_editor_enabled', True)
        denial = 'edit_unknown' if case in BAGS else 'edit_carried_feed'
        if case in BAGS:
            if case == BAG_LOST and (type(row.get('movedAt')) not in (int, float)
                    or not 0 < row['movedAt'] < .8 or not close(picked.get('hunger'), 1)
                    or picked.get('inRoot') is not False or not close(picked.get('husbandry'), ids['baseline']['husbandry'])):
                return ['Missing live, unpaid meal before authority changed its source']
            if case in BAG_REPEATS and not close(picked.get('husbandry'), ids['baseline']['husbandry']):
                return ['Carried feed advanced before the player selected the meal']
            count = 2 if case in BAG_REPEATS else 1
            if (not bag_state(ids, picked, worn=True, retained=True)
                    or row.get('menu') != 'ISInventoryPaneContextMenu.createMenu+ISContextMenu.onMouseUp'
                    or row.get('tailProgress') is not True or row.get('finished') != list(range(1, count + 1))
                    or ids['host'] and row.get('terminals') != ['completed'] * count):
                return ['Missing exact bag selection, meal completion or independent walk']
        if case in REPEATS:
            first = row['after'].get('first')
            if (not isinstance(first, dict) or case != BAG_ADJACENT and row.get('second') != first
                    or row.get('nextDenial') != row.get('denial')
                    or row.get('finished') != [1, 2]
                    or ids['host'] and row.get('terminals') != ['completed', 'completed']):
                return ['Repeat feed identity, protection or native completion differs']
        if case == BAG_ADJACENT:
            errors = adjacent_feed_errors(row, ids)
            if errors:
                return errors
        body_type = 'PZSurvivorToolkitFeedFromBag' if case in BAGS else 'ISFeedAnimalFromHand'
        if (row['producer'] == 'onFeedAnimalFood' and row['bodyType'] == body_type
                and row['before'] == ids['baseline'] and row['editor'] is editor
                and row.get('denial') == (denial if editor else None)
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
    evidence = {}

    def observation(role, key):
        log = (Path(root) / (role + '-launch.log')).read_text(errors='replace')
        if role in roles and receipts.records(log, prefix, 'COMPLETE') != [dict(cases=[case])]:
            errors.append(role + ' missing or duplicate peer completion')
        row, = receipts.records(log, prefix, key)
        return row

    try:
        authority = observation('server', 'PEER_AUTHORITY')
        owner, peer = [observation(role, 'PEER_CLIENT') for role in roles]
        evidence = dict(authority=authority, clients=dict(client1=owner, client2=peer))
        for name in ('owner', 'peer', 'foodId', 'shearId', 'targetId'):
            if type(authority[name]) is not int or authority[name] < 0:
                errors.append('Invalid host identity ' + name)
        if (authority['owner'] == authority['peer'] or authority['foodId'] == authority['shearId']
                or authority['heldDuringPeer'] is not True or authority['released'] is not True
                or any(type(authority[k]) not in (int, float) for k in ('woolBefore', 'woolAfter'))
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
    return dict(issues=errors, evidence=evidence, outcomes=[
        dict(actor=role, case=case, status='failed' if errors else 'passed', reason='; '.join(errors),
             outcome=dict(serverAuthorityVerified=not errors, feedApproachInterrupted=not errors,
                          shearStopped=not errors)) for role in roles])


def verify_milk_peers(root, selection):
    """Qualify two native actors and report movement release as an observation."""
    from pathlib import Path
    from .. import placement, receipts

    prefix = '[MOD_TOOL_RESTORATION] '
    case = 'animal-milk-peers'
    host, guest = roles = ('client1', 'client2')
    errors = []
    evidence = {}
    variant = selection.get('options', {}).get('milk_peer_variant', 'full')
    enabled = selection['mode'] == 'toolkit'
    feeding = variant == 'feed'
    host_canceled = variant in ('stop', 'late')

    def require(condition, reason):
        if not condition:
            raise ValueError(reason)

    def number(value):
        return type(value) in (float, int) and math.isfinite(value)

    def identity(value):
        return type(value) is int and value >= 0

    def ordered(*times):
        return all(identity(at) for at in times) and list(times) == sorted(times)

    def read(role, marker):
        rows = receipts.records(logs[role], prefix, marker)
        require(len(rows) == 1, role + ' requires exactly one ' + marker + ' receipt')
        return rows[0]

    def pose(value):
        return (set(value) == {'blocked', 'x', 'y', 'z', 'running'}
                and type(value['blocked']) is bool and type(value['running']) is bool
                and all(number(value[key]) for key in ('x', 'y', 'z')))

    def item_state(item, role):
        require(identity(item['id']) and item['id'] == ids['tools'][role] and type(item['present']) is bool,
                'Unexpected vessel or food identity for ' + role)
        if feeding and role == host:
            require(number(item['hunger']) if item['present'] else item['hunger'] is False,
                    'Unknown native food state')
            return
        require(item['present'] is True and type(item['full']) is bool
                and all(number(item[key]) for key in ('milk', 'amount', 'capacity'))
                and 0 <= item['amount'] <= item['capacity'] and item['capacity'] > 0
                and item['full'] == (item['capacity'] - item['amount'] < .00010001)
                and abs(item['milk'] - item['amount']) < .00001,
                'Physical vessel loss, replacement or mixed fluid for ' + role)

    def client_sample(sample, role, kind, active, idle):
        require(pose(sample['pose']) and identity(sample['actor']) and sample['actor'] == ids['actors'][role]
                and identity(sample['targetId']) and sample['targetId'] == ids['targetId']
                and sample['active'] is active and sample['idle'] is idle and identity(sample['at'])
                and sample['body'] == kind, 'Unrelated native client action or movement sample for ' + role)
        if active and not sample['pose']['blocked']:
            require(ordered(clients[role]['firstLocalUnblocked'], sample['at']),
                    'Unrecorded local movement release during an active sample for ' + role)
        item_state(sample['item'], role)

    def native_actions(actions):
        require(identity(actions['targetId']) and actions['targetId'] == ids['targetId']
                and all(identity(actions[k]) for k in ('beforePeerReleases', 'bothActionsReleases', 'outsideReleases'))
                and all(type(actions[k]) is bool for k in ('beforePeerUnblocked', 'bothActionsUnblocked', 'afterHostUnblocked')),
                'Missing native authority movement observations')
        first = host if variant == 'late' else guest
        for role in roles:
            action = actions[role]
            terminal = 'stop' if role == guest or host_canceled else 'perform'
            require(all(identity(action[k]) for k in ('actor', 'item', 'start', 'finish', 'releases'))
                    and all(type(action[k]) is bool for k in ('startedBlocked', 'before', 'after', 'releaseWrite', 'cleared'))
                    and action['actor'] == ids['actors'][role] and action['item'] == ids['tools'][role]
                    and action['body'] == ('ISFeedAnimalFromHand' if feeding and role == host else 'ISMilkAnimal')
                    and action['start'] == (1 if role == first else 2) and action['finish'] == (3 if role == host else 4)
                    and action['terminal'] == terminal
                    and (not action['before'] or action['after'] or action['cleared'])
                    and (action['releases'] > 0) == (action['releaseWrite'] or action['cleared'])
                    and number(action['guestAmount']), 'Wrong native action, terminal or movement observation for ' + role)
        doses = actions['doses']
        require(type(doses) is list and len(doses) >= 2, 'Missing paid guest updates')
        amount, milk = initial[guest]['amount'], initial['milk']
        before_host, after_host = set(), set()
        for dose in doses:
            require(type(dose['afterHost']) is bool
                    and all(number(dose[k]) for k in ('amountBefore', 'amountAfter', 'milkBefore', 'milkAfter'))
                    and amount == dose['amountBefore'] < dose['amountAfter'] <= initial[guest]['capacity']
                    and 0 <= dose['milkAfter'] < dose['milkBefore'] <= milk
                    and abs(dose['amountAfter'] - amount - (dose['milkBefore'] - dose['milkAfter'])) < .00003
                    and (dose['afterHost'] or not after_host),
                    'The same native guest update must credit the original vessel and debit the original cow')
            amount, milk = dose['amountAfter'], dose['milkAfter']
            (after_host if dose['afterHost'] else before_host).add(amount)
        require(before_host and after_host and guest_first[guest]['amount'] in before_host
                and actions[host]['guestAmount'] == max(before_host) <= host_done[guest]['amount']
                and overlap[guest]['amount'] in after_host
                and actions[guest]['guestAmount'] == amount == final[guest]['amount']
                and all(value[guest]['amount'] in before_host | after_host
                        for value in (host_done, before_stop)),
                'Guest doses do not span both terminals of the original server actions')
        evidence['guestDoseAfterHostVerified'] = True

    try:
        logs = {role: (Path(root) / (role + '-launch.log')).read_text(errors='replace') for role in (*roles, 'server')}
        authority = read('server', 'MILK_PEER_AUTHORITY')
        clients = {role: read(role, 'MILK_PEER_CLIENT') for role in roles}
        for role in roles:
            require(read(role, 'COMPLETE') == dict(cases=[case]), role + ' completed a different case')
        ids = authority['ids']
        require(ids['case'] == case and ids['variant'] == variant
                and all(set(ids[name]) == set(roles) for name in ('actors', 'tools', 'localProof', 'replicaProof'))
                and all(identity(value) for value in (ids['targetId'], ids['online'],
                         *ids['actors'].values(), *ids['tools'].values()))
                and all(len(set(ids[name].values())) == 2 for name in ('actors', 'tools'))
                and isinstance(ids['fluid'], str) and ids['fluid'], 'Wrong cow, variant or distinct actor/tool IDs')
        targets = {host: ids['placement'], guest: dict(ids['placement'], x=ids['placement']['x']+2)}
        for role in roles:
            placement.validate(ids['localProof'][role], targets[role], 'local', centered=True)
            placement.validate(ids['replicaProof'][role], targets[role], 'replica', centered=True)
        initial, guest_first, host_done, overlap, before_stop, guest_done, final = (
            authority[name] for name in ('initial', 'guestFirst', 'afterHost', 'overlap', 'beforeStop', 'guestEnded', 'final'))
        stop_sent = authority['stopSent']
        connection = authority['connection']
        snapshots = [initial]
        if variant == 'late':
            snapshots.extend((connection['hostAtExit'], connection['hostAtJoin']))
        snapshots.append(guest_first)
        if host_canceled:
            snapshots.append(stop_sent)
        else:
            require(stop_sent is False, 'Natural host operation was cancelled')
        snapshots.extend((host_done, overlap, before_stop, guest_done, final))
        fluid_roles = (guest,) if feeding else roles
        for value in snapshots:
            require(pose(value['pose']) and identity(value['targetId']) and value['targetId'] == ids['targetId']
                    and identity(value['at']) and number(value['milk']) and 0 <= value['milk'] <= initial['milk'],
                    'Missing live authority simulation sample')
            for role in roles:
                item_state(value[role], role)
            for role in fluid_roles:
                require(value[role]['capacity'] == initial[role]['capacity'], 'Authority vessel capacity changed')
            gain = sum(value[role]['amount'] - initial[role]['amount'] for role in fluid_roles)
            require(abs(initial['milk'] - value['milk'] - gain) < .00003, 'Cow debit does not match the two exact vessels')
        require(ordered(*(value['at'] for value in snapshots))
                and all(before['milk'] >= after['milk'] and all(before[role]['amount'] <= after[role]['amount']
                    for role in fluid_roles) for before, after in zip(snapshots, snapshots[1:])),
                'Authority samples do not form a monotonic native milk ledger')
        require(initial['pose']['blocked'] is False and initial[guest]['amount'] == 0 < guest_first[guest]['amount']
                and host_done[guest]['amount'] < overlap[guest]['amount']
                and overlap['milk'] > .1 and overlap[guest]['full'] is False,
                'No paid native guest dose before admission and after host termination')
        require(guest_done[guest] == final[guest] and guest_done['milk'] == final['milk']
                and final['at'] - guest_done['at'] >= 1250 and guest_done['milk'] > .1
                and guest_done[guest]['full'] is False,
                'Missing quiet terminal window after active guest stop with remaining room and milk')
        require(all(value[host] == host_done[host] for value in (overlap, before_stop, guest_done, final)),
                'Host input kept changing after the host action ended')
        actions = authority['actions']
        native_actions(actions)
        if feeding:
            before, after = initial[host], host_done[host]
            require(before == guest_first[host] and before['present'] is True and before['hunger'] < 0
                    and (after['present'] is False or after['hunger'] > before['hunger'])
                    and number(guest_first['cowHunger']) and number(host_done['cowHunger'])
                    and 0 <= host_done['cowHunger'] < guest_first['cowHunger'] <= 1,
                    'Native non-milking writer did not pay with the food and reduce cow hunger')
        else:
            require((variant == 'late' or initial[host] == guest_first[host])
                    and initial[host]['full'] is False and host_done[host]['amount'] > initial[host]['amount'],
                    'Host vessel failed to pay the selected milk dose')
            if variant == 'full':
                require(host_done[host]['full'] is True and .0499 < host_done[host]['amount']-initial[host]['amount'] < .0501,
                        'Host vessel did not fill and terminate with its native dose')
            if host_canceled:
                require(initial[host]['amount'] < stop_sent[host]['amount'] <= host_done[host]['amount']
                        and host_done[host]['full'] is False and host_done['milk'] > .1,
                        'Host stop did not interrupt a partially paid action with milk and capacity left')
        require(set(authority['canceled']) == ({host, guest} if host_canceled else {guest}),
                'Authority lacks the selected native clear receipts')
        for role, client in clients.items():
            kind = 'ISFeedAnimalFromHand' if feeding and role == host else 'ISMilkAnimal'
            require(client['variant'] == variant and client['queueEnabled'] is enabled and client['optionRestored'] is True
                    and (client.get('denial') in ('edit_animal_care', 'edit_unknown') if enabled else 'denial' not in client),
                    'Peer editor state or protected pending cancellation differs')
            phases = (('before', False, False, True), ('queued', kind, False, False),
                      ('started', kind, True, False), ('ended', kind, False, True),
                      ('overlap', kind, role == guest, role == host))
            for phase, body, active, idle in phases:
                client_sample(client[phase], role, body, active, idle)
            release = client['firstLocalUnblocked']
            require(client['sameNative'] is True and (release is False
                    or ordered(client['started']['at'], release, client['ended']['at'])),
                    'Client action was replaced or local movement sample is outside its lifetime')
            require(client['queued']['pose']['blocked'] is True
                    and ordered(initial['at'], client['before']['at'], client['queued']['at'], client['started']['at'])
                    and ordered(overlap['at'], client['overlap']['at'], before_stop['at'])
                    and all(client[phase] == authority[key][role] for phase, key in (
                        ('started', 'started'), ('ended', 'ended'), ('overlap', 'observations'))),
                    'Client native start, overlapped body or terminal receipt differs')
            if role in authority['canceled']:
                client_sample(client['cancel'], role, kind, True, False)
                requested = stop_sent if role == host else before_stop
                require(client['cancel'] == authority['canceled'][role]
                        and ordered(client['started']['at'], requested['at'], client['cancel']['at'], client['ended']['at']),
                        'Missing native clear of exact started action')
            else:
                require('cancel' not in client, 'Natural host completion was replaced by cancellation')
        require(ordered(clients[host]['started']['at'], clients[host]['ended']['at'], host_done['at'], overlap['at'])
                and ordered(clients[guest]['started']['at'], guest_first['at'], overlap['at'],
                            clients[guest]['overlap']['at'], clients[guest]['ended']['at'], guest_done['at']),
                'Client and authority receipts do not place the guest action across host termination')
        # A late guest starts only after the host has begun milking. In that
        # case the pre-clear sample, not the initial start, covers both actions.
        concurrent = clients[host]['cancel' if variant == 'late' else 'started']
        require(ordered(guest_first['at'], concurrent['at'], clients[host]['ended']['at']),
                'Host sampled the guest outside the shared action window')
        for sample in (concurrent, clients[host]['overlap']):
            replica = sample['guestReplica']
            require(identity(replica['actor']) and replica['actor'] == ids['actors'][guest]
                    and replica['sameActor'] is True and replica['state'] == 'milkanimal'
                    and replica['milking'] is True and replica['firstGap'] is False,
                    'Host lost the original guest milking state across its terminal')
        evidence['guestVisibleOnHost'] = True
        if variant == 'late':
            exited, joined = connection['hostAtExit'], connection['hostAtJoin']
            returned = clients[guest]['rejoined']
            client_sample(returned, guest, False, False, True)
            require(ordered(joined['at'], returned['at'], clients[guest]['before']['at'])
                    and returned['item']['amount'] == 0, 'Late replica was sampled after guest admission')
            before = clients[guest]['before']['pose']
            require(before['z'] == joined['pose']['z']
                    and all(abs(before[k] - joined['pose'][k]) <= .1 for k in ('x', 'y')),
                    'Rejoining guest used the menu before the cow reached its server position')
            exit_event, connect_event, rejoin_event = (read(guest, name) for name in (
                'MILK_PEER_EXIT', 'MILK_PEER_CONNECT', 'MILK_PEER_REJOIN'))
            placement.validate(connection['oldLocalProof'], targets[guest], 'local', centered=True)
            placement.validate(connection['oldReplicaProof'], targets[guest], 'replica', centered=True)
            host_at_join = clients[host]['atGuestJoin']
            client_sample(host_at_join, host, 'ISMilkAnimal', True, False)
            require(connection['actorReplaced'] is True and identity(connection['oldActor'])
                    and connection['oldActor'] != ids['actors'][host] and identity(connection['newActor'])
                    and connection['newActor'] == ids['actors'][guest] and host_at_join == connection['hostClientAtJoin']
                    and ordered(clients[host]['started']['at'], exited['at'], exit_event['at'],
                                connection['disconnectedAt'], joined['at'], host_at_join['at'], clients[guest]['before']['at'])
                    and ordered(exit_event['at'], connect_event['at'], rejoin_event['at'], joined['at'])
                    and exit_event['role'] == connect_event['role'] == rejoin_event['role'] == guest
                    and exit_event['nativeExit'] is True and connect_event['nativeConnectToServer'] is True
                    and rejoin_event['nativeConnect'] is True and exit_event['actor'] == connection['oldActor']
                    and rejoin_event['actor'] == connection['newActor'],
                    'Missing ordered native Exit, authoritative absence and ConnectToServer receipts')
            require(joined[guest]['amount'] == exited[guest]['amount'] == 0
                    and initial[host]['amount'] < exited[host]['amount'] < joined[host]['amount']
                    and joined[host]['full'] is False,
                    'No authority dose across actual guest absence and rejoin with the host still active')
            evidence['guestRejoinVerified'] = True
        else:
            require(connection is False and ordered(guest_first['at'], clients[host]['before']['at']),
                    'Missing guest-first admission or unexpected guest reconnect')
        first, second = (host, guest) if variant == 'late' else (guest, host)
        before_peer = (exited, joined) if variant == 'late' else (guest_first,)
        both_active = (guest_first,) if variant == 'late' else ()
        if host_canceled:
            both_active = (*both_active, stop_sent)
        owner, peer = actions[host], actions[guest]
        first_unblocked = authority['firstAuthorityUnblocked']
        sample_unblocked = [value['at'] for value in (host_done, overlap, before_stop) if not value['pose']['blocked']]
        require((first_unblocked is False and not sample_unblocked) or
                (ordered(host_done['at'], first_unblocked, before_stop['at'])
                 and (not sample_unblocked or first_unblocked <= min(sample_unblocked))),
                'Missing or inconsistent authority movement observation during overlap')
        evidence.update(authority=authority, clients=clients,
                        authorityHeldBeforeOverlap=actions[first]['startedBlocked']
                        and not actions['beforePeerUnblocked'] and actions['beforePeerReleases'] == 0
                        and all(value['pose']['blocked'] for value in before_peer),
                        authorityHeldDuringBothActions=actions[second]['startedBlocked'] and owner['before']
                        and not actions['bothActionsUnblocked'] and actions['bothActionsReleases'] == 0
                        and all(value['pose']['blocked'] for value in both_active),
                        authorityHeldThroughOverlap=owner['after'] and peer['before']
                        and owner['releases'] == actions['outsideReleases'] == 0
                        and not actions['afterHostUnblocked'] and first_unblocked is False,
                        hostTerminalReleased=owner['cleared'],
                        hostTerminalReleaseWriteObserved=owner['releaseWrite'],
                        guestTerminalReleased=peer['cleared'],
                        guestTerminalReleaseWriteObserved=peer['releaseWrite'],
                        authorityHeldOnGuestReturn=joined['pose']['blocked'] if variant == 'late' else None,
                        ownerLocalHeldOnGuestReturn=host_at_join['pose']['blocked'] if variant == 'late' else None,
                        guestHeldOnRejoin=clients[guest]['rejoined']['pose']['blocked'] if variant == 'late' else None,
                        authorityReleased=not final['pose']['blocked'],
                        ownerLocalReleased=not clients[host]['overlap']['pose']['blocked'],
                        guestLocalHeldDuringOverlap=clients[guest]['overlap']['pose']['blocked']
                        and clients[guest]['firstLocalUnblocked'] is False,
                        guestLocalReleased=not clients[guest]['ended']['pose']['blocked'],
                        authorityTravelAfterHost=math.hypot(overlap['pose']['x']-host_done['pose']['x'],
                                                           overlap['pose']['y']-host_done['pose']['y']))
    except (OSError, KeyError, TypeError, ValueError, AttributeError, OverflowError) as error:
        errors.append('Invalid milking peer evidence: ' + str(error))
    return dict(issues=errors, evidence=evidence, outcomes=[
        dict(actor=role, case=case, status='failed' if errors else 'passed', reason='; '.join(errors),
             outcome=dict(effectsVerified=not errors, serverAuthorityVerified=not errors,
                          milkPeerVariant=variant, guestVisibleOnHost=evidence.get('guestVisibleOnHost'),
                          guestDoseAfterHostVerified=evidence.get('guestDoseAfterHostVerified'),
                          guestRejoinVerified=evidence.get('guestRejoinVerified'),
                          authorityHeldBeforeOverlap=evidence.get('authorityHeldBeforeOverlap'),
                          authorityHeldDuringBothActions=evidence.get('authorityHeldDuringBothActions'),
                          authorityHeldThroughOverlap=evidence.get('authorityHeldThroughOverlap'),
                          clientReleaseObserved=evidence.get('ownerLocalReleased' if role == host else 'guestLocalReleased')))
        for role in roles])
