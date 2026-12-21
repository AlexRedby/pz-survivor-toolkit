"""Independent exact item accounting for native R08 recipe output placement."""
from pathlib import Path
import math
from .. import receipts
from . import recipe_can_openings_verifier as cans

PREFIX = '[RECIPE_OUTPUT_RESTORATION] '


def spec(case):
    can=cans.spec(case)
    if can:return can
    kind = 'dismantle' if 'dismantle' in case else 'opening'
    jar, unpack, mixed = 'jar' in case, 'unpack' in case, case == 'mixed-dismantle'
    value = dict(kind=kind, option=not case.endswith('off'), eat=case in ('open-eat', 'open-eatsmart'), jar=jar, mixed=mixed,
                recipe='Base.OpenJarOfFood' if jar else 'Base.UnpackBoxOfAdhesiveBandages' if unpack
                else 'Base.DismantleR08MixedPowerBars' if mixed else 'Base.DismantlePowerBar'
                if kind == 'dismantle' else 'Base.OpenCannedFood2',
                inputType='Base.CannedCarrots' if jar else 'Base.AdhesiveBandageBox' if unpack
                else 'Base.PowerBar' if kind == 'dismantle' else 'Base.CannedSardines',
                outputType='Base.CannedCarrots_Open' if jar else 'Base.Bandaid' if unpack
                else 'Base.ElectricWire' if kind == 'dismantle' else 'Base.CannedSardinesOpen',
                outputCount=24 if unpack else 1)
    if case == 'open-eatsmart':
        value['eatSmart'] = True
    if case in ('world-open-reachable','world-open-lost-reach','world-unpack-cancel-one'):
        value.update(world=True,lostReach=case=='world-open-lost-reach')
    if case=='world-unpack-cancel-one':value['cancelOne']=True
    if case in ('floor-open-reachable','floor-unpack-reachable','floor-open-lost-reach'):
        value.update(floor=True,lostReach=case=='floor-open-lost-reach')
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


def floor_errors(ids,state,initial=False):
    try:
        source=ids['floorSource'];actor=state['actor'];pose=ids['floorPose']
        pose_fields={'x','y','z','offX','offY','offZ','rx','ry','rz','extended','ignoreRemove'}
        if (set(source)!={'x','y','z'} or any(type(source[k])is not int for k in source)
                or set(actor)!=set(source) or any(type(actor[k])is not int for k in actor)
                or state['source']!=source or set(pose)!=pose_fields
                or any(pose[k]!=source[k] for k in source)
                or any(not number(pose[k])for k in ('offX','offY','offZ','rx','ry','rz'))
                or not 0<=pose['offX']<1 or not 0<=pose['offY']<1 or pose['offZ']!=0
                or pose['offX']!=0 or pose['rx']!=23 or pose['ry']!=17 or pose['rz']!=37
                or pose['extended']is not True or pose['ignoreRemove']is not False):
            return ['Exact original floor coordinates or physical pose differs']
        expected=True if initial else not ids['lostReach']
        distance=max(abs(actor['x']-source['x']),abs(actor['y']-source['y']))
        if (state['reachable']is not expected or actor['z']!=source['z'] or (distance<=1)!=expected
                or not initial and ids['lostReach'] and actor!=ids['escape']):
            return ['Actual floor reach or ordinary walk endpoint differs']
        return []
    except (KeyError,TypeError,ValueError):
        return ['Malformed exact floor source evidence']


def seed_errors(ids):
    if ids.get('can'):return cans.seed_errors(ids)
    try:
        expected = spec(ids['case'])
        base = ids['baseline']; before = rows(base)
        owned = [ids[name] for name in ('bagId', 'toolId', 'decoyId', 'unrelatedId', 'tailId')] + ids['inputIds']
        if expected.get('floor'):
            owned.append(ids['floorDecoyId'])
            if type(ids.get('actorOnlineID'))is not int:return ['Exact floor actor identity missing']
        if (any(type(ident) is not int for ident in owned) or len(set(owned)) != len(owned)
                or ids.get('eatSmart', False) is not expected.get('eatSmart', False)
                or len(ids['inputIds']) != (2 if expected['mixed'] else 1)
                or any(ids.get(key) != value or type(ids.get(key)) is not type(value) for key, value in expected.items())
                or base['case'] != ids['case'] or base['bagId'] != ids['bagId'] or base['worn'] is not True):
            return ['Recipe seed contract, original identities or worn source differs']
        for index, ident in enumerate(ids['inputIds']):
            row = before[ident]
            if (row['type'] != expected['inputType'] or row['container'] != ('root' if index else 'world' if expected.get('world') else 'floor' if expected.get('floor') else 'bag')
                    or row['favorite'] is not False):
                return ['Exact original consumed input or source differs']
        for key, kind, location in [('toolId', 'Base.Screwdriver', 'root' if ids['case'] == 'dismantle-tools-separate' else 'bag'),
                                    ('decoyId', 'Base.JarLid' if expected['jar'] else expected['outputType'], 'root'),
                                    ('unrelatedId', 'Base.Nails', 'root'), ('tailId', 'Base.BookCarpentry1', 'root')]:
            if before[ids[key]]['type'] != kind or before[ids[key]]['container'] != location:
                return ['Recipe seed tool, decoy, unrelated item or tail differs']
        if before[ids['tailId']]['pages'] != before[ids['tailId']]['totalPages'] - 1:
            return ['Native independent reader seed differs']
        if expected.get('floor'):
            ground=before[ids['floorDecoyId']];original=before[ids['inputIds'][0]]
            if (type(original.get('count'))is not int or original.get('count')!=1 or original.get('pose')!=ids['floorPose'] or ground['type']!=ids['outputType']
                    or ground['container']!='floor' or ground['favorite']is not True
                    or type(ground.get('pose'))is not dict or ground['pose']==ids['floorPose']
                    or any(ground['pose'][k]!=ids['floorSource'][k]for k in ('x','y','z'))):
                return ['Original floor identity, pose or independent floor decoy differs']
            return floor_errors(ids,base['floor'],initial=True)
        if expected.get('world'):
            return world_errors(ids,base['world'],initial=True)
        return []
    except (KeyError, TypeError, ValueError):
        return ['Malformed recipe seed receipt']


def result_errors(ids, injected, result, authority):
    if ids.get('can'):return cans.result_errors(ids,injected,result,authority)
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
        for key in (('decoyId','unrelatedId','floorDecoyId')if wanted.get('floor')else ('decoyId','unrelatedId')):
            if after.get(ids[key]) != before[ids[key]]: errors.append('Unrelated exact item or original decoy changed')
        tool = after[ids['toolId']]
        if any(tool.get(key) != before[ids['toolId']][key] for key in ('id', 'type', 'condition', 'favorite', 'weight')):
            errors.append('Kept native tool changed')
        if wanted.get('eatSmart') and tool['container'] != before[ids['toolId']]['container']:
            errors.append('Unrelated item left the original bag during EatSmart')
        tail = after[ids['tailId']]
        if (tail['pages'] != tail['totalPages'] or tail['container'] != 'root'
                or any(tail.get(key) != before[ids['tailId']][key] for key in ('id', 'type', 'condition', 'favorite', 'weight', 'totalPages'))):
            errors.append('Independent native reading did not complete unchanged')
        new = [row for ident, row in after.items() if ident not in before and ident != injected['id']]
        if result['outputs'] != new: errors.append('Created output identity list differs from final items')
        destination = ('root' if wanted['lostReach'] else 'world') if wanted.get('world') else ('root' if wanted['lostReach']else 'floor')if wanted.get('floor')else ('bag' if wanted['option'] and not wanted['mixed'] and not wanted['eat'] else 'root')
        if wanted.get('world'):errors.extend(world_errors(ids,result['world']))
        if wanted.get('floor'):
            errors.extend(floor_errors(ids,result['floor']))
            def output_pose_valid(row):
                pose=row.get('pose')
                if type(row.get('count'))is not int or row['count']!=1:return False
                if wanted['lostReach']:return pose is False
                return (type(pose)is dict and pose.get('extended')is False and pose.get('ignoreRemove')is True
                        and pose==dict(ids['floorPose'],extended=False,ignoreRemove=True))
            if any(not output_pose_valid(row)for row in new):
                errors.append('Exact created floor output pose or retained root location differs')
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
        remaining_hunger = .14 * (.63 if wanted.get('eatSmart') else .5)
        if wanted['eat'] and (len(output) != 1 or not number(output[0].get('hunger'))
                              or abs(output[0]['hunger'] + remaining_hunger) > .0001):
            errors.append('Native Sardines remainder differs from the requested rounded portion')
        if len(after) != len(before) - len(ids['inputIds']) + len(new) + 1:
            errors.append('Whole operation item conservation differs')
    except (KeyError, TypeError, ValueError) as error:
        errors.append('Malformed recipe physical result: ' + str(error))
    return errors


def eat_smart_errors(ids, row, selection, trace, output_ids):
    errors = []
    menu = row['eatSmartMenu']
    input_id = ids['inputIds'][0]
    output_id = row.get('eatItemId')
    editor = selection.get('options', {}).get('queue_editor_enabled', True)
    stock = 'BulkFood.queueOne' if editor else 'ISInventoryPaneContextMenu.onEatItems'
    expected_fraction = (1000 - 944.75) / 150
    if (type(menu) is not dict or menu.get('entrypoint') != 'ISInventoryPaneContextMenu.createMenu'
            or not isinstance(menu.get('source'), str)
            or Path(menu['source'].replace('\\', '/')).name not in
                ('ISInventoryPaneContextMenu.lua', 'ContextMenus.lua', 'ItemRetentionUI.lua')
            or not isinstance(menu.get('callbackSource'), str)
            or Path(menu['callbackSource'].replace('\\', '/')).name != 'ES_subMenuEat.lua'
            or menu.get('dispatch') != 'ISContextMenu.onJoypadDown'
            or menu.get('inputId') != input_id or menu.get('bagId') != ids['bagId']
            or menu.get('portions') != [25, 50, 100] or menu.get('stockCallback') != stock
            or menu.get('itemCalories') != 150 or menu.get('targetCalories') != 1000
            or menu.get('playerCalories') != 944.75 or menu.get('percentage') != 37
            or not number(menu.get('fraction')) or abs(menu['fraction'] - expected_fraction) > .00001):
        errors.append('Actual EatSmartInt context goal or unique stock portions differ')
    if (output_ids != [output_id] or row.get('eatStarts') != [dict(id=output_id, percentage=.37)]
            or row.get('bodyInputIds') != [input_id]
            or [action.get('type') for action in row['actions']].count('ISHandcraftAction') != 1):
        errors.append('EatSmart did not start exactly one native meal on the newly opened item')
    online_id = row.get('eatActorOnlineID')
    if selection.get('kind') == 'mp':
        if (type(online_id) is not int or online_id < 0 or 'eatRecipeData' in row
                or row.get('eatCommands') != [dict(onlineID=online_id, id=output_id, percentage=.37)]):
            errors.append('Exact native Host openAndEat command missing or duplicated')
    elif (row.get('eatCommands') != [] or row.get('eatRecipeData') != dict(inputId=input_id, outputId=output_id,
            outputType=ids['outputType'], percentage=37)):
        errors.append('Exact native SP recipe data did not bind the consumed and opened items')
    if (row.get('eatOutputTransfers') != [] or len(trace) != 1 or trace[0].get('id') != input_id or trace[0].get('type') != 'ISInventoryTransferAction'
            or trace[0].get('from') != 'bag' or trace[0].get('to') != 'root'):
        errors.append('EatSmart must use only the native bag pickup and retain the opened remainder in inventory')
    return errors


def evidence_errors(ids, injected, row, selection):
    if ids.get('can'):return cans.evidence_errors(ids,injected,row,selection)
    errors = []
    try:
        duration = row.get('bodyDuration')
        smart = ids['case'] == 'open-eatsmart'
        producer = ('ISInventoryPaneContextMenu.createMenu/EatSmartInt' if smart else 'ISInventoryPaneContextMenu.onEatItems'
                    if ids['eat'] else 'ISInventoryPaneContextMenu.OnNewCraft')
        opening = ids['option'] if ids['kind'] == 'opening' else not ids['option']
        if (row.get('case') != ids['case'] or row.get('recipe') != ids['recipe']
                or row.get('producer') != producer
                or row.get('option') is not ids['option'] or row.get('openingOption') is not opening
                or row.get('dismantleOption') is not (not opening) or row.get('editor') is not selection.get('options', {}).get('queue_editor_enabled', True)
                or row.get('before') != ids['baseline'] or row.get('inputIds') != ids['inputIds']
                or row.get('bodyProgress') is not True or row.get('tailProgress') is not True
                or not number(duration) or duration <= 1 or row.get('nativeDurations') is not True
                or row.get('injected') != injected or not number(row.get('injectProgress')) or not 0 < row['injectProgress'] < 1
                or not row.get('actions') or not set(ids['inputIds']) <= set(row.get('bodyInputIds', []))):
            errors.append('Actual native producer, paid body, input selection, decoy timing or tail differs')
        if ids['eat']:
            requested = 37 if smart else 50
            output_ids = [item['id'] for item in row['after']['outputs'] if item['type'] == ids['outputType']]
            if (row.get('eatCallback') != 'RecipeCodeOnCreate.openAndEat'
                    or type(row.get('eatRequestedPercentage')) is not int or row['eatRequestedPercentage'] != requested
                    or not number(row.get('eatActionPercentage')) or row['eatActionPercentage'] != requested
                    or not number(row.get('eatActualPercentage')) or abs(row['eatActualPercentage'] - requested / 100) > .00001
                    or row.get('eatProgress') is not True or output_ids != [row.get('eatItemId')]
                    or not number(row.get('eatDuration')) or row['eatDuration'] <= 1):
                errors.append('Actual native eating did not use the exact newly opened item')
        trace = list(row['transfers'].values())
        if smart:
            errors.extend(eat_smart_errors(ids, row, selection, trace, output_ids))
        if not any(item.get('id') == ids['inputIds'][0] and item.get('from') == ('world' if ids.get('world') else 'floor'if ids.get('floor')else 'bag')
                   and item.get('to') == 'root' and item.get('progress') is True
                   and number(item.get('duration')) and item['duration'] > 1 for item in trace):
            errors.append('Native exact source pickup with real duration missing')
        if ids.get('floor'):
            if not any(item.get('id')==ids['inputIds'][0]and item.get('from')=='floor'and item.get('sourceCanonical')is True for item in trace):
                errors.append('Native pickup did not use the canonical player floor projection')
            if (row.get('floorSource')!=ids['floorSource'] or row.get('floorAtDispatch')!=ids['baseline']['floor']
                    or row.get('floorAtIdle')!=row['after']['floor'] or row.get('actorOnlineID')!=ids.get('actorOnlineID')):
                errors.append('Actual floor source dispatch or idle square differs')
            created={item['id']for item in row['after']['outputs']}
            host=selection.get('kind','sp')=='mp'
            expected_source='PZSurvivorToolkitRecipes/Created'if host else 'RecipeData'
            if row.get('nativeCreatedIds')!=sorted(created)or row.get('nativeCreatedSource')!=expected_source:
                errors.append('Exact native recipe-created floor output identities differ')
            commands=row.get('serverCreated')
            if host:
                if type(commands)is not list or len(commands)!=1:
                    errors.append('Actual native server Created command missing or duplicated')
                else:
                    native=commands[0]
                    if (native.get('module')!='PZSurvivorToolkitRecipes'or native.get('command')!='Created'
                            or native.get('recipe')!=ids['recipe']or native.get('onlineID')!=ids['actorOnlineID']
                            or any(type(native.get(k))is not int or native[k]<=0 for k in ('watchID','floorWatch'))
                            or native.get('consumed')!=[dict(id=i,fullType=ids['inputType'])for i in sorted(ids['inputIds'])]
                            or native.get('outputs')!=[dict(id=i,fullType=ids['outputType'])for i in sorted(created)]):
                        errors.append('Actual native server paid input/output identity receipt differs')
            elif commands!=[]:
                errors.append('SP floor output substituted a Host command for direct native RecipeData')
            returns=row.get('floorReturns')
            returned=[item for item in trace if item.get('id')in created and item.get('to')=='floor']
            if ids['lostReach']:
                walk=row.get('walk',{})
                if (returned or returns!=[]or walk.get('producer')!='ISWalkToTimedAction:new'or walk.get('target')!=ids['escape']
                        or walk.get('started')is not True or walk.get('completed')is not True
                        or walk.get('duration')!=-1 or walk.get('final')!=ids['escape']):
                    errors.append('Lost-reach floor output moved or ordinary native walk differs')
            else:
                if row.get('walk')not in (None,False)or type(returns)is not list or len(returns)!=len(created)or {item.get('id')for item in returns}!=created:
                    errors.append('Exact created output lacks a native floor placement lifecycle witness')
                else:
                    for action in returns:
                        events=action.get('events',[]);phases=('perform',)if host else ('perform','complete')
                        paired=all([event.get('boundary')for event in events if event.get('phase')==phase]==['begin','finish']
                                   and all(event.get('succeeded')is True for event in events if event.get('phase')==phase and event.get('boundary')=='finish')
                                   for phase in phases)
                        if (action.get('type')!='PZSurvivorToolkitReturnRecipeOutput'
                                or any(action.get(k)is not True for k in ('allocated','started','rootBefore','worldAbsentBefore'))
                                or not number(action.get('duration'))or action['duration']<=0
                                or not number(action.get('stockDuration'))or action['stockDuration']<=0
                                or abs(action['duration']-action['stockDuration'])>.000001 or not paired
                                or any(event.get('phase')not in ('perform','complete')or event.get('boundary')=='finish'and event.get('succeeded')is not True for event in events)):
                            errors.append('Native floor placement did not retain its stock duration and successful callback boundaries')
                            break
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
    except (AttributeError, KeyError, TypeError, ValueError):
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
