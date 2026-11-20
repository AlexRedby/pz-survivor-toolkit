"""Independent exact item accounting for native R08 recipe output placement."""
from pathlib import Path
import math
from .. import receipts

PREFIX = '[RECIPE_OUTPUT_RESTORATION] '


def spec(case):
    kind = 'dismantle' if 'dismantle' in case else 'opening'
    jar, unpack, mixed = 'jar' in case, 'unpack' in case, case == 'mixed-dismantle'
    value = dict(kind=kind, option=not case.endswith('off'), eat=case == 'open-eat', jar=jar, mixed=mixed,
                recipe='Base.OpenJarOfFood' if jar else 'Base.UnpackBoxOfAdhesiveBandages' if unpack
                else 'Base.DismantleR08MixedPowerBars' if mixed else 'Base.DismantlePowerBar'
                if kind == 'dismantle' else 'Base.OpenCannedFood2',
                inputType='Base.CannedCarrots' if jar else 'Base.AdhesiveBandageBox' if unpack
                else 'Base.PowerBar' if kind == 'dismantle' else 'Base.CannedSardines',
                outputType='Base.CannedCarrots_Open' if jar else 'Base.Bandaid' if unpack
                else 'Base.ElectricWire' if kind == 'dismantle' else 'Base.CannedSardinesOpen',
                outputCount=24 if unpack else 1)
    if case in ('world-open-reachable','world-open-lost-reach','world-unpack-cancel-one'):
        value.update(world=True,lostReach=case=='world-open-lost-reach')
    if case=='world-unpack-cancel-one':value['cancelOne']=True
    return value


def number(value):
    return type(value) in (int, float) and math.isfinite(value)


def rows(snapshot):
    values = snapshot['items']
    if (type(values) is not list or any(type(row) is not dict or type(row.get('id')) is not int for row in values)
            or len({row['id'] for row in values}) != len(values)):
        raise ValueError('Duplicate or malformed physical identities')
    return {row['id']: row for row in values}


def world_errors(ids, state, initial=False):
    try:
        source=ids['worldSource']; actor=state['actor']
        if (type(source) is not dict or set(source)!={'x','y','z','objectIndex','containerIndex','sprite','containerType','ownerToken'}
                or any(type(source.get(k)) is not int for k in ('x','y','z','objectIndex','containerIndex'))
                or source['objectIndex']<0 or source['containerIndex']<0 or source['sprite']!='carpentry_01_16'
                or source['containerType']!='crate' or not source['ownerToken'].startswith(ids['case']+':')
                or state['source']!=source or state['live'] is not True
                or set(actor)!={'x','y','z'} or any(type(actor.get(k)) is not int for k in actor)):
            return ['Exact fixed world source identity or actor square differs']
        expected_reach=True if initial else not ids['lostReach']
        count=1 if initial else 0 if ids['lostReach'] else ids['outputCount']-int(ids.get('cancelOne',False))
        if state['reachable'] is not expected_reach or type(state['count']) is not int or state['count']!=count:
            return ['Fixed source reach or physical world contents differ']
        if actor['z']!=source['z'] or (max(abs(actor['x']-source['x']),abs(actor['y']-source['y']))<=1)!=expected_reach:
            return ['Actual actor/source distance does not establish the expected reach']
        if not initial and ids['lostReach'] and actor!=ids['escape']:
            return ['Lost-reach actor did not reach the native walk target']
        return []
    except (KeyError,TypeError,ValueError,AttributeError):
        return ['Malformed fixed world source evidence']


def seed_errors(ids):
    try:
        expected = spec(ids['case'])
        base = ids['baseline']; before = rows(base)
        owned = [ids[name] for name in ('bagId', 'toolId', 'decoyId', 'unrelatedId', 'tailId')] + ids['inputIds']
        if (any(type(ident) is not int for ident in owned) or len(set(owned)) != len(owned)
                or len(ids['inputIds']) != (2 if expected['mixed'] else 1)
                or any(ids.get(key) != value or type(ids.get(key)) is not type(value) for key, value in expected.items())
                or base['case'] != ids['case'] or base['bagId'] != ids['bagId'] or base['worn'] is not True):
            return ['Recipe seed contract, original identities or worn source differs']
        for index, ident in enumerate(ids['inputIds']):
            row = before[ident]
            if (row['type'] != expected['inputType'] or row['container'] != ('root' if index else 'world' if expected.get('world') else 'bag')
                    or row['favorite'] is not False):
                return ['Exact original consumed input or source differs']
        for key, kind, location in [('toolId', 'Base.Screwdriver', 'root' if ids['case'] == 'dismantle-tools-separate' else 'bag'),
                                    ('decoyId', 'Base.JarLid' if expected['jar'] else expected['outputType'], 'root'),
                                    ('unrelatedId', 'Base.Nails', 'root'), ('tailId', 'Base.BookCarpentry1', 'root')]:
            if before[ids[key]]['type'] != kind or before[ids[key]]['container'] != location:
                return ['Recipe seed tool, decoy, unrelated item or tail differs']
        if before[ids['tailId']]['pages'] != before[ids['tailId']]['totalPages'] - 1:
            return ['Native independent reader seed differs']
        if expected.get('world'):
            return world_errors(ids,base['world'],initial=True)
        return []
    except (KeyError, TypeError, ValueError):
        return ['Malformed recipe seed receipt']


def result_errors(ids, injected, result, authority):
    errors = []
    try:
        before, after = rows(ids['baseline']), rows(result)
        wanted = spec(ids['case'])
        if (result.get('authority') is not authority or result['case'] != ids['case']
                or result['bagId'] != ids['bagId'] or result['worn'] is not True
                or type(injected.get('id')) is not int or injected['id'] in before
                or injected['type'] != ('Base.JarLid' if wanted['jar'] else wanted['outputType'])
                or injected['container'] != 'root' or injected['favorite'] is not True
                or result['injected'] != injected or after.get(injected['id']) != injected):
            errors.append('Concurrent decoy ownership or final actor/source differs')
        if set(ids['inputIds']) & after.keys(): errors.append('Consumed original input survived or reappeared')
        for key in ('decoyId', 'unrelatedId'):
            if after.get(ids[key]) != before[ids[key]]: errors.append('Unrelated exact item or original decoy changed')
        tool = after[ids['toolId']]
        if any(tool.get(key) != before[ids['toolId']][key] for key in ('id', 'type', 'condition', 'favorite', 'weight')):
            errors.append('Kept native tool changed')
        tail = after[ids['tailId']]
        if (tail['pages'] != tail['totalPages'] or tail['container'] != 'root'
                or any(tail.get(key) != before[ids['tailId']][key] for key in ('id', 'type', 'condition', 'favorite', 'weight', 'totalPages'))):
            errors.append('Independent native reading did not complete unchanged')
        new = [row for ident, row in after.items() if ident not in before and ident != injected['id']]
        if result['outputs'] != new: errors.append('Created output identity list differs from final items')
        destination = ('root' if wanted['lostReach'] else 'world') if wanted.get('world') else ('bag' if wanted['option'] and not wanted['mixed'] and not wanted['eat'] else 'root')
        if wanted.get('world'):errors.extend(world_errors(ids,result['world']))
        output = [row for row in new if row['type'] == wanted['outputType']]
        lids = [row for row in new if row['type'] == 'Base.JarLid'] if wanted['jar'] else []
        cancelled=result.get('cancelledId') if ids.get('cancelOne') else None
        if ids.get('cancelOne') and (type(cancelled) is not int or cancelled not in {row['id']for row in new}):
            errors.append('Exact cancelled output identity missing')
        if (len(output) != wanted['outputCount'] or len(lids) != int(wanted['jar'])
                or len(new) != wanted['outputCount'] + int(wanted['jar'])
                or any(row['container'] != ('root' if row['id']==cancelled else destination) for row in new)
                or any(not number(row.get('weight')) or row['weight'] <= 0 for row in new)):
            errors.append('Exact native output quantity, type or destination differs')
        if wanted['jar'] and any(row['condition'] != 4 for row in lids):
            errors.append('Exact original lid condition did not survive native opening')
        if wanted['eat'] and (len(output) != 1 or not number(output[0].get('hunger')) or abs(output[0]['hunger'] + .07) > .0001):
            errors.append('Native half-eaten Sardines remainder differs')
        if len(after) != len(before) - len(ids['inputIds']) + len(new) + 1:
            errors.append('Whole operation item conservation differs')
    except (KeyError, TypeError, ValueError) as error:
        errors.append('Malformed recipe physical result: ' + str(error))
    return errors


def evidence_errors(ids, injected, row, selection):
    errors = []
    try:
        duration = row.get('bodyDuration')
        opening = ids['option'] if ids['kind'] == 'opening' else not ids['option']
        if (row.get('case') != ids['case'] or row.get('recipe') != ids['recipe']
                or row.get('producer') != ('ISInventoryPaneContextMenu.onEatItems' if ids['eat'] else 'ISInventoryPaneContextMenu.OnNewCraft')
                or row.get('option') is not ids['option'] or row.get('openingOption') is not opening
                or row.get('dismantleOption') is not (not opening) or row.get('editor') is not selection.get('options', {}).get('queue_editor_enabled', True)
                or row.get('before') != ids['baseline'] or row.get('inputIds') != ids['inputIds']
                or row.get('bodyProgress') is not True or row.get('tailProgress') is not True
                or not number(duration) or duration <= 1 or row.get('nativeDurations') is not True
                or row.get('injected') != injected or not number(row.get('injectProgress')) or not 0 < row['injectProgress'] < 1
                or not row.get('actions') or not set(ids['inputIds']) <= set(row.get('bodyInputIds', []))):
            errors.append('Actual native producer, paid body, input selection, decoy timing or tail differs')
        if ids['eat']:
            output_ids = [item['id'] for item in row['after']['outputs'] if item['type'] == ids['outputType']]
            if (row.get('eatCallback') != 'RecipeCodeOnCreate.openAndEat'
                    or type(row.get('eatRequestedPercentage')) is not int or row['eatRequestedPercentage'] != 50
                    or not number(row.get('eatActionPercentage')) or row['eatActionPercentage'] != 50
                    or not number(row.get('eatActualPercentage')) or abs(row['eatActualPercentage']-.5) > .00001
                    or row.get('eatProgress') is not True or output_ids != [row.get('eatItemId')]
                    or not number(row.get('eatDuration')) or row['eatDuration'] <= 1):
                errors.append('Actual native eating did not use the exact newly opened item')
        trace = list(row['transfers'].values())
        if not any(item.get('id') == ids['inputIds'][0] and item.get('from') == ('world' if ids.get('world') else 'bag')
                   and item.get('to') == 'root' and item.get('progress') is True
                   and number(item.get('duration')) and item['duration'] > 1 for item in trace):
            errors.append('Native exact source pickup with real duration missing')
        if ids.get('world'):
            if (row.get('worldSource')!=ids['worldSource'] or row.get('worldAtDispatch')!=ids['baseline']['world']
                    or row.get('worldAtIdle')!=row['after']['world']
                    or row.get('worldAccessAtDispatch')!=dict(canAccess=True,safeHouseAllowed=True)):
                errors.append('Actual native world source visibility, access or idle identity differs')
            output_ids={item['id'] for item in row['after']['outputs']}
            returned=[item for item in trace if item.get('id') in output_ids and item.get('from')=='root' and item.get('to')=='world']
            if not ids['lostReach'] and not any(item.get('progress') is True and number(item.get('duration')) and item['duration']>1 for item in returned):
                errors.append('Exact created output has no paid native world return witness')
            if ids['lostReach'] and returned:
                errors.append('Lost-reach output was sent to the world source')
            if ids.get('cancelOne'):
                control=row.get('cancelled',{}); cancelled=row['after'].get('cancelledId')
                before,after,created=(control.get(k)for k in ('queuedBefore','queuedAfter','nativeCreatedIds'))
                order,order_after=(control.get(k)for k in ('queueOrderBefore','queueOrderAfter'))
                if (selection.get('kind','sp')!='sp' or control.get('producer')!='ActionQueue.cancel'
                        or control.get('id')!=cancelled or any(control.get(k) is not True for k in
                            ('unstarted','accepted','removed','sharedVisibleGroup','groupPreserved','activeSiblingStarted','followingUnstarted','followingPreserved'))
                        or control.get('reason') is not False
                        or any(type(values) is not list or any(type(ident) is not int for ident in values)
                               or len(set(values))!=len(values) for values in (before,after,created))
                        or created!=sorted(output_ids) or cancelled not in before
                        or not set(before)<=output_ids or set(after)!=set(before)-{cancelled}
                        or control.get('activeSiblingId') not in after or control.get('followingSiblingId') not in after or len(before)<3
                        or type(order) is not list or len(order)!=len(before) or set(order)!=set(before)
                        or order[:3]!=[control.get('activeSiblingId'),cancelled,control.get('followingSiblingId')]
                        or order_after!=[i for i in order if i!=cancelled]):
                    errors.append('Actual controller did not preserve an active group while cancelling one unstarted owned output')
                returned_ids={item.get('id')for item in returned if item.get('progress')is True and number(item.get('duration'))and item['duration']>1}
                if returned_ids!=output_ids-{cancelled}:
                    errors.append('Cancelled output moved or a sibling lacks real native world-return progress')
            if ids['lostReach']:
                walk=row.get('walk',{})
                if (walk.get('producer')!='ISWalkToTimedAction:new' or walk.get('target')!=ids['escape']
                        or walk.get('started') is not True or walk.get('completed') is not True
                        or walk.get('duration')!=-1 or walk.get('final')!=ids['escape']):
                    errors.append('Actual ordinary native walk did not establish lost reach')
            elif row.get('walk') not in (None,False):
                errors.append('Reachable world source case unexpectedly walked away')
    except (KeyError, TypeError, ValueError):
        errors.append('Malformed native recipe producer evidence')
    return errors


def complete(selection, role, text):
    return role == 'client1' and receipts.records(text, PREFIX, 'COMPLETE') == [dict(cases=selection['cases'])]


def verify(root, selection, catalog):
    global_errors = []
    per_case = {case: [] for case in selection['cases']}
    try:
        root = Path(root)
        owner = (root / 'client1-launch.log').read_text(errors='replace')
        authority = (root / 'server-launch.log').read_text(errors='replace') if selection['kind'] == 'mp' else owner
        seeds = receipts.records(authority, PREFIX, 'PREPARED')
        results = receipts.records(authority, PREFIX, 'AUTHORITY')
        injected = receipts.records(authority, PREFIX, 'INJECTED')
        evidence = receipts.records(owner, PREFIX, 'EVIDENCE')
        if not complete(selection, 'client1', owner): global_errors.append('Native completion missing or duplicated')
        for values in (seeds, results, injected, evidence):
            if [row.get('case') for row in values] != selection['cases']:
                global_errors.append('Recipe cases missing, duplicated or reordered')
        for ids, result, decoy, row in zip(seeds, results, injected, evidence):
            if ids.get('case') not in per_case:
                global_errors.append('Unexpected recipe case')
                continue
            errors = per_case[ids['case']]
            errors.extend(seed_errors(ids))
            errors.extend(result_errors(ids, decoy['item'], result, True))
            errors.extend(evidence_errors(ids, decoy['item'], row, selection))
            errors.extend(result_errors(ids, decoy['item'], dict(row['after'], authority=False), False))
            if row.get('status') != 'passed':
                errors.append('Native case retained failure: ' + str(row.get('failureReason', 'missing case status')))
            if (row['authority'] != result
                    or row['after'] != {key: value for key, value in result.items() if key != 'authority'}):
                errors.append('Client and authority exact physical results disagree')
    except (OSError, KeyError, TypeError, ValueError) as error:
        global_errors.append('Invalid recipe output evidence: ' + str(error))
    issues = list(global_errors)
    issues.extend(case + ': ' + error for case, errors in per_case.items() for error in errors)
    outcomes = []
    for case in selection['cases']:
        errors = global_errors + per_case[case]
        outcomes.append(dict(actor='client1', case=case, status='failed' if errors else 'passed', reason='; '.join(errors)))
    return dict(issues=issues, outcomes=outcomes,
        evidence=dict(case_outcomes=outcomes, limits=['Native context producer callbacks and real durations; physical mouse input is outside this gate.',
            'Mixed-dismantle uses an explicit test-only two-input recipe through the native crafting engine; the ordinary representatives use shipped recipes.',
            'A stable physical mismatch can continue only in SP after native queue and private restoration retirement plus exact authority-owned cleanup; failed cases remain failed.',
            'One-client SP/menu Host, carried or explicitly declared fixed world source and exact concurrent root decoy; WAN, moving/world-inventory sources and inventory races are separate gates.']))
