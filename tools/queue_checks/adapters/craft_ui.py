"""Native context and batch crafting callbacks with authoritative identity receipts."""
import json
import math
from pathlib import Path
import re
import shutil
from importlib import import_module

from . import craft


SUCCESS_CASES = ['context', 'vanilla-batch', 'vanilla-auto', 'neat-batch', 'neat-auto', 'cook-batch', 'cook-auto']
AUTO_CASES = {'vanilla-auto', 'neat-auto', 'cook-auto'}
PREPARATION_CASE = 'neat-cancel-preparation'
PREPARATION_COMPLETE = 'neat-complete-preparation'
KEEP_RETURN_CASE = 'neat-keep-tool-return'
ACTIVE_PLACED_KEEP_CASE = 'neat-keep-active-placed-tool'
ACTIVE_PLACED_SLOW_KEEP_CASE = 'neat-keep-active-placed-tool-slow'
ACTIVE_PLACED_KEEP_CASES = (ACTIVE_PLACED_KEEP_CASE, ACTIVE_PLACED_SLOW_KEEP_CASE)
KEEP_RETURN_CASES = (KEEP_RETURN_CASE, *ACTIVE_PLACED_KEEP_CASES)
ACTIVE_RETURN_MOVE_CASE = 'neat-move-active-return'
ACTIVE_RETURN_TAIL_CASE = 'neat-move-active-return-tail'
ACTIVE_FIXED_RETURN_CASE = 'neat-move-active-fixed-world-tool'
ACTIVE_PLACED_MOVE_CASE = 'neat-move-active-placed-tool'
ACTIVE_PLACED_DEFER_CASE = 'neat-defer-active-placed-tool'
ACTIVE_PLACED_MOVE_CASES = (ACTIVE_PLACED_MOVE_CASE, ACTIVE_PLACED_DEFER_CASE)
ACTIVE_PLACED_CASES = (*ACTIVE_PLACED_KEEP_CASES, *ACTIVE_PLACED_MOVE_CASES)
ACTIVE_RETURN_MOVE_CASES = [ACTIVE_RETURN_MOVE_CASE, ACTIVE_RETURN_TAIL_CASE, ACTIVE_FIXED_RETURN_CASE, *ACTIVE_PLACED_MOVE_CASES]
PENDING_RETURN_CASE = 'neat-edit-pending-returns'
PENDING_NESTED_CARGO_CASE = 'neat-move-pending-nested-cargo'
PENDING_PLACED_KEEP_CASE = 'neat-keep-pending-placed-tool'
PENDING_PLACED_MOVE_CASE = 'neat-move-pending-placed-tool'
PENDING_RETURN_CASES = (PENDING_RETURN_CASE, PENDING_PLACED_KEEP_CASE, PENDING_PLACED_MOVE_CASE, PENDING_NESTED_CARGO_CASE)
PICKUP_CASE = 'neat-cancel-pickup'
OUTPUT_BAG_PICKUP_CASE = 'neat-cancel-pickup-output-bag'
FLUID_PICKUP_CASE = 'neat-cancel-pickup-fluid'
PICKUP_CASES = (PICKUP_CASE, OUTPUT_BAG_PICKUP_CASE, FLUID_PICKUP_CASE)
BODY_CASE = 'neat-cancel-body'
BODY_FLUID_CASE = 'neat-cancel-body-fluid'
BODY_ROUTED_CASE = 'neat-cancel-body-output-ground'
BODY_CASES = (BODY_CASE, BODY_FLUID_CASE, BODY_ROUTED_CASE)
WAITING_CASE = 'neat-cancel-waiting'
OUTPUT_BAG_WAITING_CASE = 'neat-cancel-waiting-output-bag'
FLUID_WAITING_CASE = 'neat-cancel-waiting-fluid'
PLACED_WAITING_CASE = 'neat-cancel-waiting-placed-tool'
BATCH_WAITING_CASE = 'neat-cancel-batch-waiting'
BATCH_AFTER_CASE = 'neat-cancel-batch-after-first'
BATCH_LATER_CASE = 'neat-cancel-batch-later'
BATCH_ALL_CASE = 'neat-cancel-all-later'
ALL_WAITING_CASE = 'neat-cancel-all-waiting'
ALL_PICKUP_CASE = 'neat-cancel-all-pickup'
ALL_WORLD_PICKUP_CASE = 'neat-cancel-all-world-pickup'
ALL_LATER_PICKUP_CASE = 'neat-cancel-all-later-pickup'
ALL_MERGED_PICKUP_CASE = 'neat-cancel-all-merged-pickup'
ALL_MULTI_ITEM_PICKUP_CASE = 'neat-cancel-all-multi-item-pickup'
ALL_INPUT_READY_CASE = 'neat-cancel-all-input-ready'
ALL_LATER_WORLD_PICKUP_CASE = 'neat-cancel-all-later-world-pickup'
ALL_LATER_SEPARATE_PICKUP_CASE = 'neat-cancel-all-later-separate-pickups'
ALL_LATER_MIXED_PICKUP_CASE = 'neat-cancel-all-later-mixed-pickups'
ALL_LATER_SEPARATE_INPUT_READY_CASE = 'neat-cancel-all-later-separate-input-ready'
ALL_LATER_MIXED_INPUT_READY_CASE = 'neat-cancel-all-later-mixed-input-ready'
LATER_INPUT_READY_CASES = (ALL_LATER_SEPARATE_INPUT_READY_CASE, ALL_LATER_MIXED_INPUT_READY_CASE)
MULTI_ITEM_CASES = (ALL_LATER_MIXED_INPUT_READY_CASE, ALL_MULTI_ITEM_PICKUP_CASE, ALL_INPUT_READY_CASE, ALL_LATER_WORLD_PICKUP_CASE, ALL_LATER_MIXED_PICKUP_CASE)
WORLD_LATER_CASES = (*LATER_INPUT_READY_CASES, ALL_LATER_WORLD_PICKUP_CASE, ALL_LATER_SEPARATE_PICKUP_CASE, ALL_LATER_MIXED_PICKUP_CASE)
MERGED_PICKUP_CASES = (ALL_MERGED_PICKUP_CASE, ALL_MULTI_ITEM_PICKUP_CASE, ALL_INPUT_READY_CASE, ALL_LATER_WORLD_PICKUP_CASE, ALL_LATER_MIXED_PICKUP_CASE, ALL_LATER_SEPARATE_PICKUP_CASE, *LATER_INPUT_READY_CASES)
ALL_PREPARATION_CASES = (ALL_WAITING_CASE, ALL_PICKUP_CASE, ALL_LATER_PICKUP_CASE, ALL_WORLD_PICKUP_CASE)
ALL_CASES = (BATCH_ALL_CASE, *ALL_PREPARATION_CASES, *MERGED_PICKUP_CASES)
BATCH_LATER_CASES = (BATCH_LATER_CASE, BATCH_ALL_CASE)
BATCH_AFTER_CASES = (BATCH_AFTER_CASE, *BATCH_LATER_CASES)
BATCH_CANCEL_CASES = [BATCH_WAITING_CASE, *BATCH_AFTER_CASES, *ALL_PREPARATION_CASES]
MOVE_WAITING_CASE = 'neat-move-waiting'
MOVE_BATCH_WAITING_CASE = 'neat-move-waiting-batch'
MOVE_ALL_WAITING_CASE = 'neat-move-waiting-all'
MOVE_BATCH_WAITING_CASES = (MOVE_BATCH_WAITING_CASE, MOVE_ALL_WAITING_CASE)
MOVE_FLUID_WAITING_CASE = 'neat-move-waiting-fluid'
MOVE_OUTPUT_BAG_WAITING_CASE = 'neat-move-waiting-output-bag'
MOVE_SMART_OUTPUT_WAITING_CASE = 'neat-move-waiting-output-smart-store'
MOVE_GROUND_OUTPUT_WAITING_CASE = 'neat-move-waiting-output-ground'
ROUTED_OUTPUT_WAITING_CASES = (MOVE_SMART_OUTPUT_WAITING_CASE, MOVE_GROUND_OUTPUT_WAITING_CASE)
MOVE_PLACED_WAITING_CASE = 'neat-move-waiting-placed-tool'
MOVE_WORLD_WAITING_CASE = 'neat-move-waiting-world-tools'
MOVE_WAITING_CASES = (*MOVE_BATCH_WAITING_CASES, MOVE_WAITING_CASE, MOVE_FLUID_WAITING_CASE, MOVE_OUTPUT_BAG_WAITING_CASE, *ROUTED_OUTPUT_WAITING_CASES, MOVE_PLACED_WAITING_CASE, MOVE_WORLD_WAITING_CASE)
FLUID_WAITING_CASES = (FLUID_WAITING_CASE, MOVE_FLUID_WAITING_CASE)
FLUID_INPUT_CASES = (*FLUID_WAITING_CASES, FLUID_PICKUP_CASE, BODY_FLUID_CASE)
BEFORE_READING_CASE = 'neat-before-reading'
SHELF_READING_CASES = ['neat-before-reading-shelf', 'neat-before-reading-shelf-full', 'neat-before-reading-shelf-unavailable']
VOLUME_READING_CASE = 'neat-before-reading-shelf-volume'
CHANNEL_READING_CASE = 'neat-before-reading-shelf-channel'
POWER_CHANNEL_READING_CASE = 'neat-before-reading-shelf-power-channel'
CHANNEL_READING_CASES = (CHANNEL_READING_CASE, POWER_CHANNEL_READING_CASE)
WORN_BAG_READING_CASE = 'neat-before-reading-worn-bag'
NESTED_BAG_READING_CASE = 'neat-before-reading-nested-bag'
FLOOR_READING_CASE = 'neat-before-reading-floor'
BAG_READING_CASES = (WORN_BAG_READING_CASE, NESTED_BAG_READING_CASE)
BORROWED_READING_CASES = [*SHELF_READING_CASES, *BAG_READING_CASES, FLOOR_READING_CASE, VOLUME_READING_CASE, *CHANNEL_READING_CASES]
BEFORE_READING_CASES = [BEFORE_READING_CASE, *BORROWED_READING_CASES]
PREPARATION_CASES = [PREPARATION_COMPLETE, *KEEP_RETURN_CASES, *ACTIVE_RETURN_MOVE_CASES, *PENDING_RETURN_CASES, *MOVE_WAITING_CASES, *BEFORE_READING_CASES, PREPARATION_CASE, *PICKUP_CASES, *BODY_CASES, WAITING_CASE, OUTPUT_BAG_WAITING_CASE, FLUID_WAITING_CASE, PLACED_WAITING_CASE, *BATCH_CANCEL_CASES, *MERGED_PICKUP_CASES]
CANCEL_CASES = ['context-cancel-active', 'vanilla-cancel-active', 'neat-cancel-active', 'cook-cancel-active']
POOL_CASES = ['vanilla-missing-batch-pool', 'neat-missing-batch-pool', 'cook-missing-batch-pool']
PLACED_CASES = ['neat-placed-auto', 'neat-placed-recovery']
NEAT_STOCK_CASES = {'neat-batch', 'neat-cancel-active', *PLACED_CASES}
NEAT_KEEP_PICKER_ITERATIONS = {'neat-batch': 2, MOVE_BATCH_WAITING_CASE: 2, WAITING_CASE: 0, BATCH_ALL_CASE: 2}
FAILURE_CASES = CANCEL_CASES + POOL_CASES + [PREPARATION_CASE, *PICKUP_CASES, *BODY_CASES, WAITING_CASE, OUTPUT_BAG_WAITING_CASE, FLUID_WAITING_CASE, PLACED_WAITING_CASE, *BATCH_CANCEL_CASES]
EVOLVED_CASE = 'cook-evolved-return'
STRICT_EVOLVED_CASE = 'cook-evolved-strict'
WATER_CASES = ['cook-water-soup', 'cook-water-stew', 'cook-water-soup-world', 'cook-water-stew-beans', 'cook-water-stew-floor-plus']
EVOLVED_CASES = WATER_CASES + [EVOLVED_CASE, STRICT_EVOLVED_CASE]
JOINED_CASES = ['cook-sandwich-plain-joined', 'cook-sandwich-enriched-joined']
CASES = SUCCESS_CASES + [PREPARATION_COMPLETE, *KEEP_RETURN_CASES, *ACTIVE_RETURN_MOVE_CASES, *PENDING_RETURN_CASES, *MOVE_WAITING_CASES, *BEFORE_READING_CASES] + FAILURE_CASES + PLACED_CASES + EVOLVED_CASES + JOINED_CASES + list(MERGED_PICKUP_CASES)
FAILURE_CASES = FAILURE_CASES + list(MERGED_PICKUP_CASES)
COUNTS = {case: 3 if case in (MOVE_ALL_WAITING_CASE, *BATCH_LATER_CASES, *ALL_PREPARATION_CASES) else 2 if case == MOVE_BATCH_WAITING_CASE else 1 if case.startswith('context') or case in PREPARATION_CASES and case not in BATCH_CANCEL_CASES else 2 for case in CASES}
OWNERS = {case: ('context' if case.startswith('context') else 'ISWidgetHandCraftControl' if case.startswith('vanilla-')
                 else 'NC_CraftActionPanel' if case.startswith('neat-') else 'PJCK_CraftActionPanel') for case in CASES}
MODS = craft.MODS + ['NeatUI_Framework', 'Neat_Crafting', 'Project_Cook']
RECEIPT_KEYS = {'materialIds', 'consumed', 'outputIds', 'outputs', 'resources', 'toolsReturned', 'bookId', 'tailRead'}
FAILURE_RECEIPT_KEYS = {'materialStates', 'sparePlanks'}
POOL_RECEIPT_KEYS = {'spentMaterials', 'survivingMaterials', 'removedMaterials', 'outputPlankCounts', 'introducedSpare'}
POOL_OBSERVATIONS = {'poolPhaseProof', 'manualMaterialIds', 'manualMaterialIdsAfterRemoval', 'secondAllocated', 'secondStarted'}
FAILURE_OBSERVATIONS = {'interrupted', 'interruptionProgress', 'outcomeTrace', 'playerId', 'tailProgress',
                        'tokenCancelled'}


EVOLVED_RECEIPT_KEYS = {'bags', 'base', 'ingredient', 'spice', 'dishes', 'outputIds', 'outputs', 'bookId', 'tailRead'}
EVOLVED_OBSERVATIONS = {'requested', 'actions', 'actionInputIds', 'progressIds', 'nativeDurations', 'cookingLevel',
                        'sourceMethodsUnchanged', 'callbackClass', 'sourceDeferred', 'sourceVerified', 'tokensGrouped', 'nativeEffectsOnly',
                        'tailIndependent', 'tailProgress', 'returnsBeforeRead', 'selectedDishId', 'requestProvenance', 'rival', 'rivalSlotId',
                        'fluidCapacity', 'waterAmount', 'recipeUse', 'dispatchMethod', 'inputObservations', 'slotGeometry', 'basePickupNative', 'originalBaseSource', 'ingredientTransfers', 'originalIngredientSource', 'baseTransferTrace', 'originalBaseWorld', 'plusButtonNative', 'cookButtonNative', 'preCookRequests', 'floorObservations', 'plusCook'}


def _receipt_keys(case, cancel_pending=False):
    if case in MERGED_PICKUP_CASES:
        return RECEIPT_KEYS | {'materialStates'} | ({'worldSources'} if case in WORLD_LATER_CASES else {'sourceBag', 'sourceWorn'}) | ({'unspentIds'} if case in (ALL_INPUT_READY_CASE, *LATER_INPUT_READY_CASES) else set())
    if case == STRICT_EVOLVED_CASE:
        return EVOLVED_RECEIPT_KEYS | {'rival'} | ({'blocker'} if cancel_pending else set())
    if case in EVOLVED_CASES:
        return EVOLVED_RECEIPT_KEYS
    return (RECEIPT_KEYS | ({'returnSources'} if case == PENDING_NESTED_CARGO_CASE else set()) | (FAILURE_RECEIPT_KEYS if case in FAILURE_CASES else set())
            | ({'fluidInput'} if case in FLUID_INPUT_CASES else set())
            | ({'bodyOutcome','bodyReturned'} if case == BODY_FLUID_CASE else set())
            | ({'outputBag'} if case in (MOVE_OUTPUT_BAG_WAITING_CASE, OUTPUT_BAG_PICKUP_CASE) else set())
            | ({'outputRouting'} if case in (*ROUTED_OUTPUT_WAITING_CASES, BODY_ROUTED_CASE) else set())
            | ({'placement'} if case in (*PLACED_CASES, MOVE_PLACED_WAITING_CASE, PLACED_WAITING_CASE, PENDING_PLACED_KEEP_CASE, PENDING_PLACED_MOVE_CASE, *ACTIVE_PLACED_CASES) else set())
            | ({'worldSources'} if case in (ALL_WORLD_PICKUP_CASE, MOVE_WORLD_WAITING_CASE, ACTIVE_FIXED_RETURN_CASE) else set())
            | ({'activeBookId', 'activeRead'} if case in MOVE_WAITING_CASES else set())
            | ({'bookPages', 'characterPages'} if case in BEFORE_READING_CASES else set())
            | ({'shelfResult'} if case in BORROWED_READING_CASES else set())
            | ({'volumeResult'} if case in (VOLUME_READING_CASE, ACTIVE_RETURN_TAIL_CASE) else set())
            | ({'channelResult'} if case in CHANNEL_READING_CASES else set())
            | (POOL_RECEIPT_KEYS if case in POOL_CASES else set()))


def _metadata(value, kind='Base.Plank'):
    return (type(value) is dict and set(value) == {'id', 'kind', 'condition', 'uses'}
            and type(value.get('id')) is int and value.get('kind') == kind
            and all(type(value.get(key)) is int and value[key] >= 0 for key in ('condition', 'uses')))


def _number(value):
    return type(value) in (int, float) and math.isfinite(value)


def _food_meta(value, kind, hunger):
    return (type(value) is dict and set(value) == {'id', 'kind', 'hunger'}
            and type(value.get('id')) is int and value.get('kind') == kind
            and _number(value.get('hunger')) and abs(value['hunger'] - hunger) < .00001)


def _evolved_prepared(prep):
    if prep.get('case') in WATER_CASES:
        from .craft_ui_water import prepared
        return prepared(prep)
    base = prep.get('base')
    strict = prep.get('case') == STRICT_EVOLVED_CASE
    blocker = [prep['blocker']] if strict and 'blocker' in prep else []
    if (set(prep) != {'case', 'bags', 'book', 'base', 'ingredient', 'spice', 'baselineDishIds', 'cookingLevel'}
            | ({'rival'} if strict else set()) | ({'blocker'} if blocker else set())
            or prep.get('case') not in (EVOLVED_CASE, STRICT_EVOLVED_CASE) or type(prep.get('cookingLevel')) is not int
            or not 0 <= prep['cookingLevel'] <= 10 or not craft._ids(prep.get('bags'), 2)
            or not craft._ids(prep.get('baselineDishIds')) or type(prep.get('book')) is not int
            or type(base) is not dict or set(base) != {'id', 'kind'}
            or type(base.get('id')) is not int or base.get('kind') != 'Base.Bowl'
            or not _food_meta(prep.get('ingredient'), 'Base.Tomato', -.12)
            or not _food_meta(prep.get('spice'), 'Base.Pepper', -.005)):
        return False
    if strict and (not _food_meta(prep['rival'], 'Base.Tomato', -.12) or prep['rival']['id'] >= prep['ingredient']['id']):
        return False
    return craft._ids(prep['bags'] + [prep['book'], base['id'], prep['ingredient']['id'], prep['spice']['id']]
                      + prep['baselineDishIds'] + ([prep['rival']['id']] if strict else []) + blocker)


def _evolved_case(selection, row, prep, receipt):
    if prep.get('case') in WATER_CASES:
        from .craft_ui_water import verify
        return verify(selection, row, prep, receipt), None
    issues, enabled = [], selection['mode'] == 'toolkit'
    if not _evolved_prepared(prep):
        return ['Craft UI evolved preparation identity/portion differs'], None
    strict = prep['case'] == STRICT_EVOLVED_CASE
    cancel_pending = selection.get('options', {}).get('cook_strict_cancel_pending') is True
    if cancel_pending != ('blocker' in prep):
        return ['Craft UI cancellation preparation differs from the selected scenario'], None
    ids = [prep['ingredient']['id']] if strict else [prep['ingredient']['id'], prep['spice']['id']]
    count = len(ids)
    if cancel_pending:
        ids = []
    level, durations = row.get('cookingLevel'), row.get('nativeDurations')
    if (not craft._matches(row, dict(requested=count, actions=len(ids), actionInputIds=ids, progressIds=list(range(1, len(ids) + 1)),
                                    sourceMethodsUnchanged=True, callbackClass='PJCK_EvoPanel', sourceDeferred=True,
                                    sourceVerified=True, tokensGrouped=enabled, tailIndependent=True))
            or type(level) is not int or level != prep['cookingLevel'] or type(durations) is not list or len(durations) != len(ids)
            or any(not _number(duration) or duration != 100 - level * 2.5 for duration in durations)):
        issues.append('Craft UI evolved native UI/action/progress/grouping proof differs')
    keys = _receipt_keys(prep['case'], cancel_pending)
    if (set(receipt) != keys | {'case'} or receipt.get('case') != prep['case']
            or not craft._matches(row, {key: receipt.get(key) for key in keys})):
        issues.append('Craft UI evolved authority differs from client')
    expected_shape = craft._matches(row, dict(bags=prep['bags'], bookId=prep['book']))
    base, ingredient, spice, dishes = (row.get(key) for key in ('base', 'ingredient', 'spice', 'dishes'))
    for value, expected, fields in [
        (base, dict(id=prep['base']['id']), {'id', 'totalCount'} | ({'sourceCount'} if cancel_pending else set())),
        (spice, dict(id=prep['spice']['id'], kind='Base.Pepper'),
         {'id', 'kind', 'totalCount'} | ({'sourceCount', 'hunger'} if strict else set())),
        (ingredient, dict(id=prep['ingredient']['id'], kind='Base.Tomato'),
         {'id', 'kind', 'hunger', 'sourceCount', 'rootCount', 'totalCount'})]:
        if (type(value) is not dict or set(value) != fields or not craft._matches(value, expected)
                or type(value.get('totalCount')) is not int or value['totalCount'] < 0):
            expected_shape = False
    if (type(ingredient) is not dict or not _number(ingredient.get('hunger'))
            or any(type(ingredient.get(key)) is not int or ingredient[key] not in (0, 1)
                   for key in ('sourceCount', 'rootCount'))
            or ingredient.get('sourceCount', 0) + ingredient.get('rootCount', 0) != ingredient.get('totalCount')):
        expected_shape = False
    outputs, output_ids = row.get('outputs'), row.get('outputIds')
    if (type(outputs) is not int or outputs < 0 or not craft._ids(output_ids, outputs)
            or type(dishes) is not list or len(dishes) != outputs):
        expected_shape = False
    else:
        for dish, identity in zip(dishes, output_ids):
            if (type(dish) is not dict or set(dish) != {'id', 'kind', 'sourceCount', 'rootCount', 'totalCount', 'extras', 'spices'}
                    or not craft._matches(dish, dict(id=identity, kind='Base.Salad', totalCount=1))
                    or any(type(dish.get(key)) is not int or dish[key] not in (0, 1) for key in ('sourceCount', 'rootCount'))
                    or dish.get('sourceCount', 0) + dish.get('rootCount', 0) != 1
                    or any(type(dish.get(key)) is not list or any(type(value) is not str for value in dish[key])
                           for key in ('extras', 'spices'))):
                expected_shape = False
    if not expected_shape:
        issues.append('Craft UI evolved exact effect/endpoint envelope differs')
    owned = prep['bags'] + [prep['book'], prep['base']['id'], prep['ingredient']['id'], prep['spice']['id']] + prep['baselineDishIds']
    if strict:
        owned.append(prep['rival']['id'])
    if cancel_pending:
        owned.append(prep['blocker'])
    if not craft._ids(owned + (output_ids if craft._ids(output_ids) else [])):
        issues.append('Craft UI evolved dish is not a new unique replacement identity')
    if (type(row.get('tailRead')) is not bool or type(row.get('tailProgress')) is not bool
            or row.get('tailRead') is not row.get('tailProgress') or type(row.get('returnsBeforeRead')) is not bool
            or row.get('returnsBeforeRead') is True and row.get('tailRead') is not True
            or type(row.get('selectedDishId')) is not int):
        issues.append('Craft UI evolved reader/selection observations differ')
    if strict:
        ingredient_id, rival_id = prep['ingredient']['id'], prep['rival']['id']
        plus, requests = row.get('plusCook'), row.get('requestProvenance')
        selected = dict(displayItemId=ingredient_id, preferredItemId=ingredient_id, strictInstance=True)
        if (not craft._matches(row, dict(rivalSlotId=rival_id, plusButtonNative=True, cookButtonNative=True))
                or not craft._matches(plus, dict(**selected, selectedCount=1, recipeUse=6, baseItemHandling='return_source',
                                                  cookButtonVisible=True, cookButtonEnabled=True))
                or not isinstance(requests, list) or len(requests) != 1
                or not isinstance(plus.get('groupKey'), str) or not plus['groupKey']
                or not craft._matches(requests[0], dict(**selected, groupKey=plus['groupKey'], panelType='Ingredient'))):
            issues.append('Craft UI expanded-slot physical request differs before native execution')
        unchanged = (craft._matches(row.get('rival'), dict(id=rival_id, kind='Base.Tomato', sourceCount=1, totalCount=1))
                     and _number(row['rival'].get('hunger')) and abs(row['rival']['hunger'] - prep['rival']['hunger']) < .00001
                     and craft._matches(spice, dict(totalCount=1, sourceCount=1)) and _number(spice.get('hunger'))
                     and abs(spice['hunger'] - prep['spice']['hunger']) < .00001)
    else:
        unchanged = expected_shape and spice['totalCount'] == 0
    effect = (expected_shape and unchanged and outputs == 1 and base['totalCount'] == 0
              and ingredient['totalCount'] == 1 and ingredient['sourceCount'] == 1
              and abs(ingredient['hunger'] - (prep['ingredient']['hunger'] + .06 * (1 - .03 * prep['cookingLevel']))) < .00001
              and dishes[0]['sourceCount'] == 1 and dishes[0]['extras'] == ['Base.Tomato']
              and dishes[0]['spices'] == ([] if strict else ['Base.Pepper']))
    if cancel_pending:
        proof = row.get('cancelProof')
        cancelled = (craft._matches(proof, dict(blockerId=prep['blocker'], tailId=prep['book'], pending=True,
                                                 operationRetired=True, tailRetained=True))
                     and type(proof.get('members')) is int and proof['members'] > 0
                     and craft._matches(row.get('blocker'), dict(id=prep['blocker'], read=True)))
        effect = (expected_shape and unchanged and cancelled and outputs == 0
                  and craft._matches(base, dict(totalCount=1, sourceCount=1))
                  and craft._matches(ingredient, dict(totalCount=1, sourceCount=1, rootCount=0))
                  and abs(ingredient['hunger'] - prep['ingredient']['hunger']) < .00001
                  and row.get('selectedDishId') == prep['base']['id'])
    reason = ('native-evolved-effect-differs' if not effect else 'native-independent-tail-not-preserved'
              if row.get('tailRead') is False else 'native-returns-not-before-tail'
              if not cancel_pending and row.get('returnsBeforeRead') is False else None)
    if effect and not cancel_pending and row.get('selectedDishId') != output_ids[0]:
        issues.append('Craft UI evolved selected dish differs from authority replacement')
    if not craft._matches(row, dict(status='failed' if reason else 'passed', reason=reason)):
        issues.append('Craft UI evolved observed status differs')
    if enabled and reason:
        issues.append('Craft UI toolkit evolved continuation/return effect differs: ' + reason)
    return issues, reason


def definitions():
    batch = dict(callbackClass='NC_CraftActionPanel', outputs=2, consumed=2,
                 toolsReturned=2, ownerIdle=True, tailRead=True, returnsBeforeRead=True)
    progressive = dict(p4Absent=True, progressive=True, direct=False, all=False, returnWorker=True)
    moved = dict(batch, stock=progressive, returnsBeforeRead=False, tailProgress=True, tokenCancelled=False)
    waiting = dict(callbackClass='NC_CraftActionPanel', outputs=0, consumed=0, actions=0,
                   pickupIds=[], returnIds=[], ownerIdle=True, tailRead=True, tokenCancelled=True,
                   stock=dict(progressive, returnWorker=False))
    later = dict(batch, requested=3, actions=2, returnsBeforeRead=False, tailProgress=True,
                 tokenCancelled=False, stock=dict(progressive, all=True))
    evolved = dict(callbackClass='PJCK_EvoPanel', sourceDeferred=True, sourceVerified=True,
                   sourceMethodsUnchanged=True, tailIndependent=True, tailRead=True)
    returned = dict(evolved, requested=2, actions=2, outputs=1, returnsBeforeRead=True)
    strict = dict(evolved, requested=1, plusButtonNative=True, cookButtonNative=True)
    strict_paid = dict(strict, actions=1, outputs=1, returnsBeforeRead=True)
    strict_cancelled = dict(strict, actions=0, outputs=0, progressIds=[])
    return {'craft-ui': {'status': 'ready', 'clients': 1, 'default_mods': MODS,
                         'scenario_actions': {
                             'neat-batch-returns': dict(mods=list(MODS),
                                 option_flags={'neat_stock_returns': False},
                                 checks={name: {'neat-batch': batch} for name in ('return-items', 'server-authority')},
                                 scope='Two native Neat crafts pay for two distinct outputs. Exact borrowed tools return before the independent reader in the ordinary selected profile.'),
                             'neat-stock-batch-control': dict(mods=list(MODS),
                                 modes=['native'],
                                 option_flags={'neat_stock_returns': True},
                                 checks={name: {'neat-batch': dict(batch, stock=progressive)} for name in ('return-items', 'server-authority')},
                                 scope='Queue-off Neat stock progression without P4. Two native crafts pay for distinct outputs, and the stock PutBack worker returns the exact tools before the independent reader. This control does not exercise Toolkit edits.'),
                             'neat-waiting-batch-move': dict(mods=list(MODS),
                                 modes=['toolkit'],
                                 option_flags={'neat_stock_returns': True},
                                 checks={'move-independent': {MOVE_BATCH_WAITING_CASE: moved}},
                                 scope='Toolkit with neat_stock_returns and without P4. Move the original unpaid batch across the waiting reader in both directions while the active reader keeps its native action. The chosen order pays both crafts before the waiting reader and retains the original pickups and once-only tool returns.'),
                             'neat-waiting-cancel': dict(mods=list(MODS),
                                 modes=['toolkit'],
                                 option_flags={'neat_stock_returns': True},
                                 checks={'cancel-waiting': {WAITING_CASE: waiting}},
                                 scope='Toolkit with neat_stock_returns and without P4. Cancel the waiting Neat preparation behind a started reader before any native allocation, pickup or craft payment. The original reader completes and the exact materials and tools stay in place.'),
                             'neat-all-later-cancel': dict(mods=list(MODS),
                                 modes=['toolkit'],
                                 option_flags={'neat_stock_returns': True},
                                 checks={'cancel-after-effect': {BATCH_ALL_CASE: later}},
                                 scope='Toolkit with neat_stock_returns and without P4. Cancel the remaining stock ALL continuation during its second iteration. The first paid craft is preserved, the original second finishes once, no third is allocated, and the original reader and tool returns complete.'),
                             'project-cook-evolved-return': dict(mods=list(MODS),
                                 checks={name: {EVOLVED_CASE: returned} for name in ('return-items', 'server-authority')},
                                 scope='Project Cook Evo panel adds the exact Tomato portion and Pepper through native deferred actions. The Tomato remainder and replacement Salad go to the ingredient and base-dish sources before the independent reader. Queue-off controls qualify their own native outcome.'),
                             'project-cook-strict-ingredient': dict(mods=list(MODS),
                                 option_flags={'cook_strict_cancel_pending': False},
                                 checks={'server-authority': {STRICT_EVOLVED_CASE: strict_paid}},
                                 scope='Menu Host expanded ingredient selection pays one native craft for the exact Tomato, leaves the same-type rival and Pepper intact, and returns the dish before the independent reader.'),
                             'project-cook-strict-cancel': dict(mods=list(MODS),
                                 modes=['toolkit'],
                                 option_flags={'cook_strict_cancel_pending': True},
                                 checks={name: {STRICT_EVOLVED_CASE: strict_cancelled} for name in ('cancel-waiting', 'server-authority')},
                                 scope='Toolkit menu Host cancel retires the unstarted expanded-ingredient operation. Both readers complete, all exact ingredients and the base dish stay in their sources, and the authority confirms zero new dishes.'),
                         },
                         'cases': [{'id': case, 'producer': 'fixture', 'capability': 'effect',
                                    'kinds': ['mp'] if case in JOINED_CASES or case in (STRICT_EVOLVED_CASE, ACTIVE_PLACED_SLOW_KEEP_CASE) else ['sp', 'mp'],
                                    'languages': ['EN', 'RU'] if case in JOINED_CASES else ['EN'],
                                    'modes': ['toolkit'] if case in PREPARATION_CASES else ['native', 'toolkit'],
                                    **({'clients': 2, 'actor': 'client2'} if case in JOINED_CASES else {})}
                                   for case in CASES]}}


def validate(selection):
    cases = selection.get('cases')
    options = selection.get('options', {})
    joined = type(cases) is list and any(case in JOINED_CASES for case in cases)
    if (type(cases) is not list or not cases or cases != [case for case in CASES if case in cases]
            or selection.get('kind') not in ('sp', 'mp') or selection.get('mode') not in ('native', 'toolkit')
            or type(selection.get('clients', 1)) is not int
            or not set(MODS) <= set(selection.get('mods', [])) or type(options) is not dict
            or options.get('world_template')):
        raise ValueError('Craft UI requires ordered registered cases, fresh SP/MP, one EN client and all craft UI mods')
    if ACTIVE_PLACED_SLOW_KEEP_CASE in cases and selection['kind'] != 'mp':
        raise ValueError('Slow active placed return requires native Host timing')
    if 'cook_native_effects_only' in options and (type(options['cook_native_effects_only']) is not bool
            or options['cook_native_effects_only'] and not set(cases) <= {'cook-water-soup', 'cook-water-stew'}):
        raise ValueError('Native cooking effect qualification requires only root water-pot cases')
    if 'neat_stock_returns' in options and (type(options['neat_stock_returns']) is not bool
            or options['neat_stock_returns'] and (not (set(cases) <= NEAT_STOCK_CASES and selection['mode'] == 'native'
                                                       or set(cases) <= set(PREPARATION_CASES) and selection['mode'] == 'toolkit')
                                                  or 'P4TidyUpMeister' in selection['mods'])):
        raise ValueError('Neat stock profile requires native controls or the Toolkit preparation edit without P4')
    if (set(cases).intersection(PLACED_CASES) or set(cases).intersection(PREPARATION_CASES)) and options.get('neat_stock_returns') is not True:
        raise ValueError('Neat placement and preparation edit cases require the stock Neat profile')
    keep_picker = options.get('neat_keep_picker', False)
    if type(keep_picker) is not bool or keep_picker and (options.get('neat_stock_returns') is not True
                                                         or not set(cases) <= NEAT_KEEP_PICKER_ITERATIONS.keys()):
        raise ValueError('Neat Keep picker evidence requires stock Neat batch or preparation cases')
    # ZZCraftUI.finish can clean up between merged cases only for later input-ready trials.
    for case in cases[:-1]:
        if case in MERGED_PICKUP_CASES and case not in LATER_INPUT_READY_CASES:
            raise ValueError(f'{case} must be the last craft UI case. Run subsequent cases separately.')
    if STRICT_EVOLVED_CASE in cases and (selection['kind'] != 'mp' or options.get('mp_host') is not True):
        raise ValueError('Expanded Project Cook ingredients require a real menu Host')
    strict_cancel = options.get('cook_strict_cancel_pending', False)
    if type(strict_cancel) is not bool or strict_cancel and (cases != [STRICT_EVOLVED_CASE] or selection['mode'] != 'toolkit'):
        raise ValueError('Pending Project Cook cancellation requires only the strict case and enabled Toolkit')
    if joined:
        if (not set(cases) <= set(JOINED_CASES) or selection.get('kind') != 'mp'
                or selection.get('clients') != 2 or selection.get('languages') != ['EN', 'RU']
                or selection.get('actor') != 'client2' or options.get('mp_host') is not True):
            raise ValueError('Joined sandwich cases require two-client menu Host, EN/RU and actor client2')
    elif (selection.get('clients', 1) != 1 or selection.get('languages') != ['EN']
          or selection.get('actor', 'client1') != 'client1'):
        raise ValueError('Existing craft UI cases require one EN client and actor client1')


def sources(project, selection):
    root = Path(project) / 'tests/native_queue'
    return [Path(__file__).with_name('craft.py'),Path(__file__).with_name('craft_ui_water.py'),
            *([Path(__file__).with_name('craft_ui_separate.py')] if any(case in selection.get('cases', []) for case in (ALL_LATER_SEPARATE_PICKUP_CASE, ALL_LATER_SEPARATE_INPUT_READY_CASE)) else []),
            *([Path(__file__).with_name('craft_ui_input_ready.py')] if any(case in selection.get('cases', []) for case in LATER_INPUT_READY_CASES) else []),
            *([Path(__file__).with_name('craft_ui_sandwich.py')] if any(case in JOINED_CASES for case in selection.get('cases', [])) else []),
            *sorted((root / 'craft-ui').rglob('*.lua')),
            *sorted((root / 'craft-ui/scripts').rglob('*.txt')),
            *sorted((root / 'craft/scripts').rglob('*.txt')),
            root / 'health/shared/QueueHealthEvents.lua', *sorted((root / 'startup').rglob('*.lua'))]


def stage(project, output, game, jdk, selection, locations, runtime):
    validate(selection)
    craft.stage_common(project, output, game, jdk, selection, locations, runtime)
    if set((MOVE_ALL_WAITING_CASE, *ALL_CASES, *FLUID_INPUT_CASES)).intersection(selection['cases']):
        for role in runtime['roles'].values():
            shutil.copytree(Path(project) / 'tests/native_queue/craft-ui/scripts',
                            Path(role['cache']) / 'mods/ActionQueueTest/42/media/scripts', dirs_exist_ok=True)
    if selection.get('actor') == 'client2':
        runtime['fixture']['client_launch_stagger_seconds'] = 8


def complete(selection, role, text):
    if selection.get('actor') == 'client2':
        return (role in ('client1', 'client2')
                and len(re.findall(r'\[CRAFT_UI_TEST\] COMPLETE(?:\s|$)', text)) == 1
                and len(re.findall(r'\[CRAFT_UI_TEST\] COMPLETE actor=' + role + r'(?:\s|$)', text)) == 1)
    return role == 'client1' and len(re.findall(r'\[CRAFT_UI_TEST\] COMPLETE(?:\s|$)', text)) == 1


def _authority(text):
    result = []
    for line in text.splitlines():
        match = re.search(r'\[CRAFT_UI_TEST\] (PREPARED|REMOVED|VERIFIED)(?:\s|$)(.*)', line)
        if match:
            marker, payload = match.groups()
            value = json.loads(payload)
            if type(value) is not dict:
                raise ValueError('Invalid craft UI authoritative envelope')
            result.append((marker, value))
    return result


def _routed_source(spec, seed):
    return (type(spec) is dict and set(spec) == {'x', 'y', 'z', 'index', 'slot', 'kind', 'id'}
            and all(type(spec.get(key)) is int for key in ('x', 'y', 'z', 'index', 'slot', 'id'))
            and spec['index'] >= 0 and spec['slot'] == 0 and spec['kind'] == 'shelf' and spec['id'] == seed)


def _prepared_valid(prep, case):
    if case in MERGED_PICKUP_CASES:
        return _merged_prepared(prep)
    if case in EVOLVED_CASES:
        return _evolved_prepared(prep)
    failure = case in FAILURE_CASES
    extra = {'materialMeta', 'sparePlanks', 'playerId'} if failure else set()
    if case == PENDING_NESTED_CARGO_CASE:
        extra.add('returnSources')
        source = prep.get('returnSources')
        if (type(source) is not dict or set(source) != {'outerBag', 'innerBag', 'location', 'vehicleId', 'script', 'part', 'containerType', 'x', 'y', 'z'}
                or any(type(source.get(key)) is not int for key in ('outerBag', 'innerBag', 'vehicleId', 'x', 'y', 'z'))
                or source['vehicleId'] < 0 or source['outerBag'] != (prep.get('bags') or [None])[0]
                or not craft._ids([source['outerBag'], source['innerBag']])
                or any(type(source.get(key)) is not str or not source[key] for key in ('location', 'containerType'))
                or not craft._matches(source, dict(script='Base.CarNormal', part='TruckBed', z=0))):
            return False
    if case in ACTIVE_PLACED_CASES:
        extra.add('playerId')
        if type(prep.get('playerId')) is not int:
            return False
    if case in (*ROUTED_OUTPUT_WAITING_CASES, BODY_ROUTED_CASE):
        extra.add('outputRouting')
        route = prep.get('outputRouting')
        external = case == MOVE_SMART_OUTPUT_WAITING_CASE
        if (type(route) is not dict or set(route) != {'mode', 'x', 'y', 'z', 'floorBaseline'} | ({'source', 'seed'} if external else set())
                or route.get('mode') != ('external' if external else 'ground')
                or any(type(route.get(key)) is not int for key in ('x', 'y', 'z'))
                or not craft._ids(route.get('floorBaseline'))):
            return False
        if external and (type(route.get('seed')) is not int
                         or not _routed_source(route.get('source'), route.get('seed'))
                         or route['source']['z'] != route['z']
                         or abs(route['source']['x'] - route['x']) + abs(route['source']['y'] - route['y']) != 1):
            return False
    if case in FLUID_INPUT_CASES:
        extra.add('fluidInput')
        fluid = prep.get('fluidInput')
        if (type(fluid) is not dict or set(fluid) != {'id', 'kind', 'bag', 'amount', 'capacity', 'pureRubbingAlcohol'}
                or type(fluid.get('id')) is not int or type(fluid.get('bag')) is not int
                or type(prep.get('bags')) is not list or not prep['bags'] or fluid['bag'] != prep['bags'][0]
                or not craft._matches(fluid, dict(kind='Base.Disinfectant', amount=.5, capacity=.5, pureRubbingAlcohol=True))):
            return False
    if case in (*PLACED_CASES, MOVE_PLACED_WAITING_CASE, PLACED_WAITING_CASE, PENDING_PLACED_KEEP_CASE, PENDING_PLACED_MOVE_CASE, *ACTIVE_PLACED_CASES):
        extra.add('placement')
    if case in (ALL_WORLD_PICKUP_CASE, MOVE_WORLD_WAITING_CASE, ACTIVE_FIXED_RETURN_CASE):
        extra.add('worldSources')
        if not _world_sources(prep.get('worldSources'), prep.get('toolMeta')):
            return False
    if case == ALL_PICKUP_CASE:
        extra.add('materialSource')
        source = prep.get('materialSource')
        if (type(source) is not dict or set(source) != {'id', 'bag'}
                or type(source.get('id')) is not int or type(source.get('bag')) is not int
                or type(prep.get('materials')) is not list or not prep['materials']
                or type(prep.get('bags')) is not list or not prep['bags']
                or not craft._same(source, dict(id=prep['materials'][0], bag=prep['bags'][0]))):
            return False
    if case in MOVE_WAITING_CASES:
        extra.add('activeBook')
        if type(prep.get('activeBook')) is not int:
            return False
    if case in BEFORE_READING_CASES:
        extra.add('reading')
        reading = prep.get('reading')
        if (type(reading) is not dict or set(reading) != {'initialPages', 'total'}
                or any(type(reading.get(key)) is not int for key in ('initialPages', 'total'))
                or reading['initialPages'] <= 0 or reading['total'] - reading['initialPages'] != 12):
            return False
    if case in (VOLUME_READING_CASE, ACTIVE_RETURN_TAIL_CASE):
        extra.add('volume')
        volume = prep.get('volume')
        if (type(volume) is not dict or set(volume) != {'x', 'y', 'z', 'index', 'initial', 'target'}
                or any(type(volume.get(key)) is not int for key in ('x', 'y', 'z', 'index'))
                or volume['index'] < 0 or not craft._matches(volume, dict(initial=.5, target=.25))):
            return False
    if case in CHANNEL_READING_CASES:
        extra.add('channel')
        channel = prep.get('channel')
        if (type(channel) is not dict or set(channel) != {'x', 'y', 'z', 'index', 'initial', 'target', 'baseline'}
                or any(type(channel.get(key)) is not int for key in ('x', 'y', 'z', 'index'))
                or channel['index'] < 0 or not craft._matches(channel, dict(initial=90000, target=95000))
                or not _channel_baseline(channel.get('baseline'), powered=case != POWER_CHANNEL_READING_CASE)):
            return False
    if case in BORROWED_READING_CASES:
        extra.add('shelf')
        shelf = prep.get('shelf')
        variant = 'full' if case.endswith('-full') else 'unavailable' if case.endswith('-unavailable') else 'normal'
        if case == FLOOR_READING_CASE:
            if (type(shelf) is not dict or set(shelf) != {'floor', 'x', 'y', 'z', 'book', 'tail', 'variant', 'pose'}
                    or shelf.get('floor') is not True or shelf.get('variant') != 'normal'
                    or any(type(shelf.get(key)) is not int for key in ('x', 'y', 'z', 'book', 'tail'))
                    or shelf['book'] != prep.get('book') or not _floor_book_pose(shelf.get('pose'), shelf)):
                return False
        elif case in BAG_READING_CASES:
            if (type(shelf) is not dict or set(shelf) != {'bag', 'location', 'tail', 'variant'} | ({'outerBag'} if case == NESTED_BAG_READING_CASE else set())
                    or shelf.get('variant') != 'normal' or type(shelf.get('location')) is not str or not shelf['location']
                    or type(shelf.get('bag')) is not int or type(shelf.get('tail')) is not int
                    or type(prep.get('bags')) is not list or not prep['bags']
                    or (shelf.get('outerBag') if case == NESTED_BAG_READING_CASE else shelf['bag']) != prep['bags'][0]):
                return False
        elif (type(shelf) is not dict or set(shelf) != {'x', 'y', 'z', 'index', 'tail', 'variant'}
                or shelf.get('variant') != variant or any(type(shelf.get(key)) is not int for key in ('x', 'y', 'z', 'index', 'tail'))
                or shelf['index'] < 0 or shelf['tail'] <= 0):
            return False
    if (set(prep) != {'case', 'materials', 'bags', 'toolMeta', 'book', 'baselineOutputIds'} | extra
            or not craft._matches(prep, {'case': case}) or not craft._ids(prep.get('materials'), COUNTS[case])
            or not craft._ids(prep.get('bags'), 2) or not craft._ids(prep.get('baselineOutputIds'))
            or type(prep.get('toolMeta')) is not list or len(prep['toolMeta']) != 2):
        return False
    tools = []
    for meta, kind in zip(prep['toolMeta'], ('Base.Hammer', 'Base.Saw')):
        if (type(meta) is not dict or set(meta) != {'id', 'kind', 'condition', 'uses'}
                or not craft._matches(meta, {'kind': kind}) or type(meta.get('id')) is not int
                or any(type(meta.get(key)) is not int or meta[key] < 0 for key in ('condition', 'uses'))):
            return False
        tools.append(meta['id'])
    spares = []
    if case in (*PLACED_CASES, MOVE_PLACED_WAITING_CASE, PLACED_WAITING_CASE, PENDING_PLACED_KEEP_CASE, PENDING_PLACED_MOVE_CASE, *ACTIVE_PLACED_CASES):
        placed = prep.get('placement')
        recovery = case == 'neat-placed-recovery'
        if (type(placed) is not dict or set(placed) != ({'id', 'pose', 'ballast'} if recovery else {'id', 'pose', 'timing'} if case == ACTIVE_PLACED_SLOW_KEEP_CASE else {'id', 'pose'})
                or not craft._same(placed.get('id'), tools[0]) or not _pose_matches(placed.get('pose'), placed.get('pose'))):
            return False
        if case == ACTIVE_PLACED_SLOW_KEEP_CASE and not craft._same(placed.get('timing'), dict(actualWeight=1.5, allThumbs=True, dextrous=False)):
            return False
        if recovery:
            spares.append(placed['ballast'])
    if failure:
        materials, spare = prep.get('materialMeta'), prep.get('sparePlanks')
        if (type(materials) is not list or not all(_metadata(meta, 'Base.TreeBranch2' if case in ALL_CASES and i > 0 else 'Base.Plank')
                                                    for i, meta in enumerate(materials))
                or [meta['id'] for meta in materials] != prep['materials'] or type(spare) is not list
                or not all(_metadata(meta) for meta in spare) or type(prep.get('playerId')) is not int):
            return False
        spares = [meta['id'] for meta in spare]
        if spares != sorted(spares):
            return False
    return craft._ids(prep['materials'] + prep['bags'] + tools + [prep.get('book')]
                      + prep['baselineOutputIds'] + spares + ([prep['activeBook']] if case in MOVE_WAITING_CASES else [])
                                                       + ([prep['shelf']['tail']] if case in BORROWED_READING_CASES else [])
                                                       + ([prep['shelf']['bag']] if case == NESTED_BAG_READING_CASE else [])
                                                       + ([prep['fluidInput']['id']] if case in FLUID_INPUT_CASES else [])
                                                       + ([prep['returnSources']['innerBag']] if case == PENDING_NESTED_CARGO_CASE else []))


def _pose_matches(actual, expected):
    axes = ('x', 'y', 'z')
    offsets = ('offX', 'offY', 'offZ')
    rotations = ('rotX', 'rotY', 'rotZ')
    flags = {'extendedPlacement': True, 'ignoreRemoveSandbox': True}
    if any(type(pose) is not dict or set(pose) != set(axes + offsets + rotations) | set(flags)
           or not craft._matches(pose, flags) for pose in (actual, expected)):
        return False
    return (all(type(actual[k]) is int and craft._same(actual[k], expected[k]) for k in axes)
            and all(_number(expected[k]) and _number(actual[k]) and
                    math.isclose(actual[k], expected[k], rel_tol=0, abs_tol=.0001) for k in offsets + rotations)
            and all(actual[k] != 0 for k in rotations))


def _placement_issues(case, row, prep):
    spec, authority, client = prep['placement'], row.get('placement'), row.get('placementClient')
    recovery = case == 'neat-placed-recovery'
    if (type(authority) is not dict or type(client) is not dict
            or not craft._matches(authority, {'id': spec['id'], 'storedHintCleared': True})
            or not craft._matches(client, {'id': spec['id'], 'actionProgress': True, 'rootAbsent': True, 'manual': recovery})):
        return ['Neat native placed tool identity, endpoint or action witness differs: ' + case]
    issues = []
    for role, snapshot in (('authority', authority), ('client', client)):
        pose = snapshot.get('pose')
        if not _pose_matches(pose, spec['pose']):
            issues.append('Neat placed pose differs on ' + role + ': ' + case)
        render_offsets = snapshot.get('renderOffsets')
        if (type(render_offsets) is not dict or set(render_offsets) != {'before', 'after'}
                or not all(_pose_matches(render_offsets.get(stage), spec['pose']) for stage in ('before', 'after'))):
            issues.append('Neat native render-offset recalculation changed placement on ' + role + ': ' + case)
    if issues:
        return issues
    for snapshot in (authority, client):
        blocked = snapshot.get('blocked')
        if recovery:
            if (type(blocked) is not dict or not craft._matches(blocked, {'id': spec['id'], 'ballast': spec['ballast']})
                    or not all(_number(blocked.get(k)) for k in ('weight', 'toolWeight'))
                    or blocked['weight'] + blocked['toolWeight'] <= 50):
                return ['Neat real floor-capacity refusal was not observed on both sides: ' + case]
        elif blocked is not None:
            return ['Neat automatic placement unexpectedly used recovery: ' + case]
    return []


def _later_world_source(spec, identity):
    fields = {'x', 'y', 'z', 'index', 'slot', 'kind', 'id'}
    return (type(spec) is dict and set(spec) == fields
            and all(type(spec.get(key)) is int for key in fields - {'kind'})
            and spec['index'] >= 0 and spec['slot'] == 0 and spec['kind'] == 'shelf' and spec['id'] == identity)


def _merged_prepared(prep):
    if prep.get('case') in (ALL_LATER_SEPARATE_PICKUP_CASE, ALL_LATER_SEPARATE_INPUT_READY_CASE):
        return import_module('.craft_ui_separate', __package__).prepared(prep)
    keys = {'case', 'materials', 'materialMeta', 'bags', 'toolMeta', 'book', 'baselineOutputIds', 'sparePlanks', 'playerId'}
    world = prep.get('case') in WORLD_LATER_CASES
    mixed = prep.get('case') in (ALL_LATER_MIXED_PICKUP_CASE, ALL_LATER_MIXED_INPUT_READY_CASE)
    if world:
        keys.add('worldSources')
    if (type(prep) is not dict or set(prep) != keys or prep.get('case') not in MERGED_PICKUP_CASES
            or not craft._ids(prep.get('materials'), 15 if mixed else 12 if prep.get('case') in MULTI_ITEM_CASES else 9) or not craft._ids(prep.get('bags'), 2)
            or not craft._ids(prep.get('baselineOutputIds')) or type(prep.get('book')) is not int
            or type(prep.get('playerId')) is not int or type(prep.get('materialMeta')) is not list
            or len(prep['materialMeta']) != len(prep['materials']) or type(prep.get('toolMeta')) is not list or len(prep['toolMeta']) != 2
            or type(prep.get('sparePlanks')) is not list):
        return False
    kinds = (['Base.Plank', 'Base.Paperclip', 'Base.Paperclip', 'Base.Screwdriver', 'Base.Yarn']
             + ['Base.TreeBranch2', 'Base.Nails', 'Base.Nails', 'Base.Screws', 'Base.Rope'] * 2 if mixed else
             ['Base.Plank', 'Base.Paperclip', 'Base.Paperclip', 'Base.Screwdriver'] + ['Base.TreeBranch2', 'Base.Nails', 'Base.Nails', 'Base.Screws'] * 2
             if prep['case'] in MULTI_ITEM_CASES else ['Base.Plank'] * 3 + ['Base.TreeBranch2'] * 6)
    if (not all(_metadata(meta, kind) for meta, kind in zip(prep['materialMeta'], kinds))
            or [meta['id'] for meta in prep['materialMeta']] != prep['materials']
            or not all(_metadata(meta, kind) for meta, kind in zip(prep['toolMeta'], ('Base.Hammer', 'Base.Saw')))
            or not all(_metadata(meta) for meta in prep['sparePlanks'])):
        return False
    if world:
        anchors = [prep['materials'][5], prep['materials'][9]] if mixed else [prep['materials'][4]]
        if (type(prep['worldSources']) is not list or len(prep['worldSources']) != len(anchors)
                or not all(_later_world_source(spec, identity) for spec, identity in zip(prep['worldSources'], anchors))
                or len({tuple(spec[key] for key in ('x', 'y', 'z', 'index', 'slot')) for spec in prep['worldSources']}) != len(anchors)):
            return False
    spares = [meta['id'] for meta in prep['sparePlanks']]
    return spares == sorted(spares) and craft._ids(prep['materials'] + prep['bags'] + [prep['book']]
        + [meta['id'] for meta in prep['toolMeta']] + prep['baselineOutputIds'] + spares)


def _merged_case(selection, row, prep, receipt):
    if not _merged_prepared(prep):
        return ['Neat merged ALL fixture identity/metadata differs']
    issues = []
    world = prep['case'] in WORLD_LATER_CASES
    mixed = prep['case'] == ALL_LATER_MIXED_PICKUP_CASE
    ready = prep['case'] == ALL_INPUT_READY_CASE
    multi = prep['case'] in MULTI_ITEM_CASES
    prior = 5 if mixed else 4 if multi else 3
    proof = row.get('mergedPickup')
    expected = dict(allButtonNative=True, selectedTypeCount=1, compatibleCount=3, stockSnapshot=True, sourceWorn=True,
                    executorStarts=1, mergeObserved=True, firstCraftProgress=True, nativeContinued=True,
                    craftPerform=1, craftComplete=0 if selection['kind'] == 'mp' else 1, tailStarts=1, tailFinish=1,
                    tailProgress=True, futureUnsubmitted=True, panelCleared=True, waitRetired=True,
                    currentGroupRetained=True, futurePrunedAtClick=True, workflowRetained=True, waitRetained=True, readerRetained=True,
                    noSecondCraft=True, noAutoPutBack=True, priorInputIds=prep['materials'][:prior])
    if world:
        expected.pop('sourceWorn')
        expected.update(sourceWorld=prep['worldSources'][0], stockDiscovery=True, continuationScopeAbsent=True,
                        walkingStarts=0, deferredApproachStarts=0)
    if mixed:
        expected.update(sourceSequence=[1, 1, 1, 2], separateOriginal=True, separateStarts=0,
                        separateUnallocated=True, separateRetainedUntilSettlement=True, separateRetired=True)
    if ready:
        for key in ('nativeContinued', 'futureUnsubmitted', 'currentGroupRetained', 'futurePrunedAtClick', 'workflowRetained', 'waitRetained'):
            expected.pop(key)
        expected.update(waitType='NC_InputTransferWait', waitWasCurrent=True, waitAllocated=True,
                        allPickupsSettledBeforeClick=True, waitNativeRetained=True, waitNativeFinished=True, waitNativeSame=True)
    elif multi:
        expected.update(activePayloadRetained=True, allDeferredPruned=True)
    extra = {'nativeGroups', 'activePayloadIds', 'deferredIds', 'finalRootIds', 'finalSourceIds', 'authorityRootIds', 'authoritySourceIds'} if multi else set()
    if mixed:
        extra.add('separateId')
    phase_keys = {'pendingIds', 'waitNativeStarted'} if ready else {'progress', 'transactionAtCancel'}
    progress = proof.get('progress') if type(proof) is dict else None
    transferring = _number(progress) and (0 <= progress < 1 if world and selection['kind'] == 'mp' else 0 < progress < 1)
    if (type(proof) is not dict or set(proof) != set(expected) | {'chosenIds', 'priorOutputId', 'operationClick', 'nativeTrace'} | extra | phase_keys
            or not craft._matches(proof, expected)
            or (type(proof.get('waitNativeStarted')) is not bool if ready else not transferring)
            or not craft._same(proof.get('operationClick'), dict(source='ActionQueuePanel.operation', header=not ready,
                                                               pressCaptured=True, releaseAccepted=True))
            or not craft._ids(proof.get('chosenIds'), 5 if mixed else 4 if multi else 3) or not set(proof['chosenIds']) <= set(prep['materials'][prior:])):
        return ['Neat merged ALL stock allocation, real header or completion proof differs']
    chosen = proof['chosenIds']
    paid_count = 4 if ready else 3 if multi else 2
    if ready and not craft._same(proof.get('pendingIds'), chosen):
        issues.append('Neat input-ready stock pending identities differ from the settled pickups')
    if multi:
        kinds_by_id = {meta['id']: meta['kind'] for meta in prep['materialMeta']}
        if ([kinds_by_id[identity] for identity in chosen] != ['Base.TreeBranch2', 'Base.Nails', 'Base.Nails', 'Base.Screws'] + (['Base.Rope'] if mixed else [])
                or mixed and proof.get('separateId') != chosen[4]
                or not craft._same(proof.get('nativeGroups'), [[chosen[0]], chosen[1:3], chosen[3:4]])
                or not craft._same(proof.get('activePayloadIds'), chosen[1:3])
                or not craft._same(proof.get('deferredIds'), chosen[3:4])
                or not craft._same(proof.get('authorityRootIds'), sorted(chosen[:paid_count]))
                or not craft._same(proof.get('authoritySourceIds'), sorted(set(prep['materials'][prior:]) - set(chosen[:paid_count])))
                or not craft._same(proof.get('finalRootIds'), sorted(chosen[:paid_count]))
                or not craft._same(proof.get('finalSourceIds'), sorted(set(prep['materials'][prior:]) - set(chosen[:paid_count])))):
            issues.append('Neat multi-item ALL original group payloads or exact final identity sets differ')
    states = []
    for i, meta in enumerate(prep['materialMeta']):
        spent = i < prior
        paid = meta['id'] in chosen[:paid_count]
        states.append(dict(id=meta['id'], kind=meta['kind'], state='spent' if spent else 'surviving',
                           sourceCount=int(not spent and not paid), rootCount=int(paid), totalCount=int(not spent)))
    resources = [dict(meta, sourceCount=0, rootCount=1) for meta in prep['toolMeta']]
    expected_row = dict(status='passed', requested=3, actions=1, interrupted=True, playerId=prep['playerId'],
                        stock=dict(p4Absent=True, progressive=True, direct=False, all=True, returnWorker=False),
                        materialIds=prep['materials'], materialStates=states, consumed=prior, outputIds=[proof['priorOutputId']],
                        outputs=1, resources=resources, toolsReturned=0, bookId=prep['book'], tailRead=True,
                        sourceBag=prep['bags'][0], sourceWorn=True, tokenCancelled=True)
    if world:
        expected_row.pop('sourceBag')
        expected_row.pop('sourceWorn')
        expected_row['worldSources'] = []
        for slot, spec in enumerate(prep['worldSources']):
            assigned = {identity for i, identity in enumerate(prep['materials'][prior:])
                        if (int(i % 5 == 4) if mixed else 0) == slot}
            paid = set(chosen[:paid_count])
            expected_row['worldSources'].append(dict(spec, direct=True, adjacent=True, unlocked=True, reachable=True,
                                                     rootIds=sorted(assigned & paid), sourceIds=sorted(assigned - paid)))
    if ready:
        expected_row['unspentIds'] = sorted(prep['materials'][prior:])
    if (not craft._matches(row, expected_row) or row.get('reason') is not None
            or not craft._ids(row.get('outputIds'), 1)
            or not craft._ids(prep['materials'] + prep['bags'] + [prep['book']] + [meta['id'] for meta in prep['toolMeta']]
                              + prep['baselineOutputIds'] + row.get('outputIds', []))):
        issues.append('Neat merged ALL exact paid/current/future endpoints or prior output differ')
    keys = _receipt_keys(prep['case'])
    if (set(receipt) != keys | {'case'} or receipt.get('case') != prep['case']
            or not craft._matches(row, {key: receipt.get(key) for key in keys})):
        issues.append('Neat merged ALL authority differs from the client receipt')
    trace = proof.get('nativeTrace')
    begins = trace.get('begins') if type(trace) is dict else None
    finishes = trace.get('finishes') if type(trace) is dict else None
    if ready:
        groups = [[chosen[0]], chosen[1:3], chosen[3:]]
        if (type(trace) is not dict or set(trace) != {'begins', 'finishes'} or type(begins) is not list
                or len(begins) != len(groups) or type(finishes) is not list or len(finishes) != len(groups)):
            issues.append('Neat input-ready complete native pickup boundaries are missing or replayed')
        else:
            transactions = [entry.get('transaction') if type(entry) is dict else None for entry in begins]
            for i, (entry, payload) in enumerate(zip(begins, groups)):
                expected_begin = dict(id=payload[0], done=selection['kind'] == 'mp', rejected=False,
                                      groups=(3 if selection['kind'] == 'mp' else 1) if i == 0 else 3-i,
                                      payloadIds=payload)
                if (type(entry) is not dict or set(entry) != set(expected_begin) | {'transaction'}
                        or not craft._matches(entry, expected_begin) or type(entry.get('transaction')) is not int
                        or (entry['transaction'] == 0) != (selection['kind'] == 'sp')):
                    issues.append('Neat input-ready original group or successful Host transaction differs')
                expected_finish = dict(id=payload[0], inRoot=True, succeeded=True, remainingGroups=2-i,
                                       transactionAfter=transactions[i+1] if i < 2 else 0, payloadIds=payload)
                if not craft._same(finishes[i], expected_finish):
                    issues.append('Neat input-ready native payload did not settle once before the wait')
            if selection['kind'] == 'mp' and (not all(type(value) is int for value in transactions)
                                             or len(set(transactions)) != len(groups)):
                issues.append('Neat input-ready Host pickup transaction was reused')
    elif (type(trace) is not dict or set(trace) != {'begins', 'finishes'} or type(begins) is not list or len(begins) != 2
            or not craft._same(finishes, [dict(id=identity, inRoot=True, succeeded=True, remainingGroups=2 if i == 0 else 0,
                                               transactionAfter=proof.get('transactionAtCancel') if i == 0 else 0,
                                               **({'payloadIds': [chosen[0]] if i == 0 else chosen[1:3]} if multi else {}))
                                         for i, identity in enumerate(chosen[:2])])):
        issues.append('Neat merged ALL native perform boundaries are missing or replayed')
    else:
        for i, entry in enumerate(begins):
            if (type(entry) is not dict or set(entry) != {'transaction', 'done', 'rejected', 'id', 'groups'} | ({'payloadIds'} if multi else set())
                    or not craft._matches(entry, dict(id=chosen[i], done=selection['kind'] == 'mp', rejected=False,
                                                     groups=(3 if selection['kind'] == 'mp' else 1) if i == 0 else 1,
                                                     **({'payloadIds': [chosen[0]] if i == 0 else chosen[1:3]} if multi else {})))
                    or type(entry.get('transaction')) is not int
                    or (entry['transaction'] == 0) != (selection['kind'] == 'sp')):
                issues.append('Neat merged ALL native group/transaction identity differs')
        transactions = [entry.get('transaction') if type(entry) is dict else None for entry in begins]
        if (proof.get('transactionAtCancel') != transactions[1]
                or selection['kind'] == 'mp' and transactions[0] == transactions[1]):
            issues.append('Neat merged ALL reused or replaced the current Host transaction')
    outcomes = row.get('outcomeTrace')
    if selection['kind'] == 'sp':
        if outcomes != [] or prep['playerId'] != 0:
            issues.append('Neat merged SP fixture claimed remote authority')
    elif type(outcomes) is not list or len(outcomes) != 2 or prep['playerId'] < 0:
        issues.append('Neat merged ALL first craft Host lifecycle missing')
    else:
        for entry, state in zip(outcomes, ('started', 'completed')):
            if (type(entry) is not dict or set(entry) != craft.STATE_KEYS
                    or not craft._matches(entry, dict(protocol=1, player=prep['playerId'], kind='ISHandcraftAction', state=state))
                    or type(entry.get('transaction')) is not int or not -128 <= entry['transaction'] <= 127 or entry['transaction'] == 0
                    or type(entry.get('token')) is not str
                    or not re.fullmatch(r'[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}', entry['token'])):
                issues.append('Neat merged ALL first craft Host lifecycle identity differs')
        if (all(type(entry) is dict for entry in outcomes)
                and any(outcomes[0].get(key) != outcomes[1].get(key) for key in craft.STATE_KEYS - {'state'})):
            issues.append('Neat merged ALL first craft Host lifecycle was replaced')
    return issues


def _case(selection, case, row, prep, receipt, removal=None):
    if case in LATER_INPUT_READY_CASES:
        return import_module('.craft_ui_input_ready', __package__).verify_case(selection, row, prep, receipt), None
    if case == ALL_LATER_SEPARATE_PICKUP_CASE:
        return import_module('.craft_ui_separate', __package__).verify_case(selection, row, prep, receipt), None
    if case in MERGED_PICKUP_CASES:
        return _merged_case(selection, row, prep, receipt), None
    if case in EVOLVED_CASES:
        return _evolved_case(selection, row, prep, receipt)
    if case in (PREPARATION_CASE, *PICKUP_CASES, *BODY_CASES, WAITING_CASE, OUTPUT_BAG_WAITING_CASE, FLUID_WAITING_CASE, PLACED_WAITING_CASE, BATCH_WAITING_CASE, *ALL_PREPARATION_CASES):
        return _preparation_case(selection, row, prep, receipt, case)
    if case in BATCH_AFTER_CASES:
        return _batch_after_case(selection, row, prep, receipt, case)
    enabled, count = selection['mode'] == 'toolkit', COUNTS[case]
    issues = []
    failure, pooled = case in FAILURE_CASES, case in POOL_CASES
    preparation_complete = case in [PREPARATION_COMPLETE, *MOVE_WAITING_CASES, *BEFORE_READING_CASES]
    keep_case = case in KEEP_RETURN_CASES
    active_move_case = case in ACTIVE_RETURN_MOVE_CASES
    pending_case = case in PENDING_RETURN_CASES
    kept_item = None
    active_placed_completed = (case in ACTIVE_PLACED_KEEP_CASES and selection['kind'] == 'mp'
                              and type(row.get('keepReturn')) is dict
                              and row['keepReturn'].get('serverOutcome') == 'completed')
    if keep_case:
        put_back = row.get('keepReturn')
        first = put_back.get('first') if type(put_back) is dict else None
        if (selection['kind'] == 'sp' or case in ACTIVE_PLACED_KEEP_CASES and not active_placed_completed) and type(first) is dict:
            kept_item = first.get('id')
    if pending_case and type(row.get('pendingReturns')) is dict:
        kept_item = row['pendingReturns'].get('kept')
    if case == ACTIVE_RETURN_TAIL_CASE and selection['kind'] == 'mp':
        active = row.get('activeReturnMove')
        timeout = active.get('timeout') if type(active) is dict else None
        sibling = timeout.get('sibling') if type(timeout) is dict else None
        if type(sibling) is dict:
            kept_item = sibling.get('id')
    returns_before_read = not (failure or preparation_complete or keep_case or active_move_case or pending_case)
    neat_stock = selection.get('options', {}).get('neat_stock_returns', False)
    completed = (1 if pooled else 0) if failure else count
    expected_outputs = row.get('outputs') if pooled and not enabled else completed
    expected = dict(requested=count, actions=count, progressIds=[1] if failure else list(range(1, count + 1)),
                    callbackClass=OWNERS[case], callbacksUnchanged=True, callbackSafe=True,
                    nativeDuration=150, localDeferrals=0, sharedPerformCount=completed if enabled else 0,
                    sharedCompleteCount=completed if enabled and selection['kind'] == 'sp' else 0)
    if pooled and not enabled:
        del expected['progressIds']
    if neat_stock:
        if failure:
            expected['actions'] = 1
        expected.update(stock=dict(p4Absent=True, progressive=True, direct=False, all=case == MOVE_ALL_WAITING_CASE, returnWorker=not failure),
                        ownerIdle=True, remaining=0, tailRead=True, returnsBeforeRead=returns_before_read)
    if case in AUTO_CASES:
        expected.update(manualSelect=False, manualInputTypes=['nil'] * count)
    if not craft._matches(row, expected):
        issues.append('Craft UI native callbacks/progress/completion phases differ: ' + case)
    if (type(row.get('ownerIdle')) is not bool or type(row.get('remaining')) is not int or row['remaining'] < 0
            or type(row.get('tailRead')) is not bool or type(row.get('returnsBeforeRead')) is not bool
            or row.get('returnsBeforeRead') is True and row.get('tailRead') is not True):
        issues.append('Craft UI owner/reader/order observations differ: ' + case)
    reason = ('owner-still-busy' if row.get('ownerIdle') is False or type(row.get('remaining')) is int and row['remaining'] > 0
              else 'native-independent-tail-not-preserved' if row.get('tailRead') is False
              else 'native-returns-not-before-tail' if row.get('returnsBeforeRead') is False
              and not (neat_stock and failure or preparation_complete or keep_case or active_move_case or pending_case) else None)
    if pooled:
        if row.get('secondAllocated') is True or row.get('secondStarted') is True:
            reason = 'native-second-craft-allocated'
        elif not craft._matches(row, dict(outputs=1, outputPlankCounts=[1])):
            reason = 'native-retained-input-effect-differs'
    if enabled:
        if not craft._matches(row, dict(status='passed', reason=None, ownerIdle=True, remaining=0,
                                        tailRead=True, returnsBeforeRead=not (preparation_complete or keep_case or active_move_case or pending_case),
                                        toolsReturned=1 if kept_item is not None else 2)):
            issues.append('Craft UI toolkit continuation/return effect differs: ' + case)
    elif not craft._matches(row, dict(status='failed' if reason else 'passed', reason=reason)):
        issues.append('Craft UI observed native status differs: ' + case)
    if not _prepared_valid(prep, case):
        issues.append('Craft UI preparation identity/metadata differs: ' + case)
        return issues, reason
    tools = [meta['id'] for meta in prep['toolMeta']]
    if case in MOVE_WAITING_CASES:
        issues.extend(_moved_preparation(row, prep))
        if case in MOVE_BATCH_WAITING_CASES:
            issues.extend(_moved_batch(selection, row, prep))
    elif case in BEFORE_READING_CASES:
        issues.extend(_before_reading(selection, row, prep))
    elif keep_case or active_move_case:
        issues.extend(_kept_return(selection, row, prep))
        if case in ACTIVE_PLACED_KEEP_CASES and not active_placed_completed:
            issues.extend(_kept_placement(row, prep))
    elif pending_case:
        issues.extend(_pending_returns(row, prep))
        if case == PENDING_PLACED_KEEP_CASE:
            issues.extend(_kept_placement(row, prep))
    elif preparation_complete:
        issues.extend(_completed_preparation(row, tools))
    placed = case in (*PLACED_CASES, MOVE_PLACED_WAITING_CASE, PENDING_PLACED_MOVE_CASE, *ACTIVE_PLACED_MOVE_CASES) or active_placed_completed
    if placed:
        issues.extend(_placement_issues(case, row, prep))
    if case in AUTO_CASES and not craft._same(row.get('automaticToolIds'), [sorted(tools)] * count):
        issues.append('Craft UI automatic selected tool identities differ: ' + case)
    for key in ('pickupIds', 'returnIds'):
        ids = row.get(key)
        if neat_stock:
            mismatch = not craft._same(ids, [] if key == 'returnIds' and failure else
                                       sorted(tool for tool in tools if tool != kept_item)
                                       if key == 'returnIds' and (pending_case or case == ACTIVE_RETURN_TAIL_CASE and kept_item is not None) else sorted(tools))
        else:
            mismatch = (not craft._ids(ids) or ids != sorted(ids) or not set(ids) <= set(tools)
                or (case.startswith('context') or case.startswith('vanilla-'))
                and (key == 'pickupIds' or not failure or enabled or row.get('returnsBeforeRead') is True)
                and ids != sorted(tools)
                or failure and (case.startswith('neat-') or case.startswith('cook-')) and ids != [])
        if mismatch:
            issues.append('Craft UI exact observed tool transfers differ: ' + case + '/' + key)
    keys = _receipt_keys(case)
    if (set(receipt) != keys | {'case'} or not craft._matches(receipt, {'case': case})
            or not craft._matches(row, {key: receipt.get(key) for key in keys})):
        issues.append('Craft UI authority differs from client: ' + case)
    if not craft._matches(row, dict(materialIds=prep['materials'], consumed=0 if pooled else completed,
                                   outputs=expected_outputs, bookId=prep['book'])):
        issues.append('Craft UI exact material/reader effect differs: ' + case)
    outputs = row.get('outputIds')
    if (not craft._ids(outputs, expected_outputs) or not craft._ids(prep['materials'] + prep['bags'] + tools
                                                       + [prep['book']] + prep['baselineOutputIds']
                                                       + ([prep['activeBook']] if case in MOVE_WAITING_CASES else [])
                                                       + ([prep['fluidInput']['id']] if case == MOVE_FLUID_WAITING_CASE else [])
                                                       + ([prep['shelf']['tail']] if case in BORROWED_READING_CASES else [])
                                                       + ([prep['shelf']['bag']] if case == NESTED_BAG_READING_CASE else [])
                                                       + [meta['id'] for meta in prep.get('sparePlanks', [])]
                                                       + ([prep['placement']['ballast']] if case == 'neat-placed-recovery' else [])
                                                       + (outputs or []))):
        issues.append('Craft UI outputs are not new unique native items: ' + case)
    resources, returned = row.get('resources'), 0
    if type(resources) is not list or len(resources) != 2:
        issues.append('Craft UI resource envelope differs: ' + case)
    else:
        for resource, meta in zip(resources, prep['toolMeta']):
            if placed and meta['id'] == prep['placement']['id']:
                if not craft._same(resource, dict(meta, worldCount=1, sourceCount=0, rootCount=0)):
                    issues.append('Neat exact world tool conservation differs: ' + case)
                else:
                    returned += 1
                continue
            if (type(resource) is not dict or set(resource) != set(meta) | {'sourceCount', 'rootCount'}
                    or not craft._matches(resource, meta)
                    or any(type(resource.get(key)) is not int or resource[key] not in (0, 1)
                           for key in ('sourceCount', 'rootCount'))
                    or resource.get('sourceCount', 0) + resource.get('rootCount', 0) != 1
                    or neat_stock and resource.get('sourceCount') != int(not failure and meta['id'] != kept_item)
                    or not neat_stock and (enabled or row.get('returnsBeforeRead') is True
                        or failure and (case.startswith('neat-') or case.startswith('cook-')))
                    and resource.get('sourceCount') != 1):
                issues.append('Craft UI exact tool conservation/endpoint differs: ' + case)
            else:
                returned += resource['sourceCount']
        if not craft._matches(row, {'toolsReturned': returned}):
            issues.append('Craft UI returned-tool count differs: ' + case)
    if failure:
        issues.extend(_failure(selection, case, row, prep))
    if pooled:
        issues.extend(_pool(selection, case, row, prep, removal or {}))
    return issues, reason


def _kept_placement(row, prep):
    expected = dict(id=prep['placement']['id'], rootCount=1, worldCount=0)
    for role in ('placement', 'placementClient'):
        if role == 'placementClient':
            expected['hint'] = dict(prep['placement']['pose'], version=1)
        snapshot = row.get(role)
        if (type(snapshot) is not dict or set(snapshot) != set(expected)
                or not craft._same(snapshot, expected)):
            return ['Neat kept placed tool lost its exact root identity or manual placement hint']
    return []


def _pending_returns(row, prep):
    if prep['case'] == PENDING_NESTED_CARGO_CASE:
        return _moved_pending_sources(row, prep)
    if prep['case'] == PENDING_PLACED_MOVE_CASE:
        return _moved_pending_placement(row, prep)
    proof = row.get('pendingReturns')
    if type(proof) is not dict:
        return ['Neat pending PutBack edit evidence missing']
    tools = [meta['id'] for meta in prep['toolMeta']]
    before, kept, remaining = (proof.get(key) for key in ('before', 'kept', 'remaining'))
    if (not craft._ids(before, 2) or set(before) != set(tools)
            or type(kept) is not int or type(remaining) is not int
            or before != [kept, remaining]):
        return ['Neat pending PutBack exact worker entries differ']
    gesture = dict(source='ActionQueuePanel.pending', pressCaptured=True, releaseAccepted=True)
    placed = prep['case'] == PENDING_PLACED_KEEP_CASE
    fields = {'before', 'kept', 'remaining', 'bodyPaid', 'noNativeBeforeEdit',
              'readerIndependent', 'readerUnchanged', 'liveJobSame', 'outputId', 'keep', 'order', 'transfers'}
    fields |= {'placedRow', 'manual', 'nativePlacedReturns'} if placed else {'reordered', 'move'}
    expected = dict(bodyPaid=True, noNativeBeforeEdit=True, readerIndependent=True,
                    readerUnchanged=True, liveJobSame=True, keep=gesture, order=['reader', remaining])
    if placed:
        expected.update(placedRow=dict(id=tools[0], placed=True, originalFloor=True,
                                       origin=dict(prep['placement']['pose'], version=1)), nativePlacedReturns=0,
                        manual=dict(source='NC_ReturnToPlace.onFillInventoryObjectContextMenu',
                                    label='UI_NC_ReturnToOriginalPlace', id=tools[0], enabled=True,
                                    callbackBound=True, afterSaw=True, dispatched=False))
    else:
        expected.update(reordered=[remaining, kept], move=gesture)
    if (set(proof) != fields or not craft._matches(row, dict(tailProgress=True))
            or not craft._matches(proof, expected)
            or placed and (before != tools or kept != prep['placement']['id']
                           or any(not craft._same(proof.get(key), expected[key]) for key in ('placedRow', 'manual')))
            or not craft._same(row.get('outputIds'), [proof.get('outputId')])):
        return ['Neat pending PutBack did not edit the live unpaid worker through exact virtual rows']
    completed = dict(starts=1, performBegin=1, performFinish=1, stopBegin=0, stopFinish=0, succeeded=True)
    untouched = dict(starts=0, performBegin=0, performFinish=0, stopBegin=0, stopFinish=0, succeeded=True)
    transfers = [dict(id=tool, bag=bag, pickup=completed,
                      putback=untouched if tool == kept else completed)
                 for tool, bag in zip(tools, prep['bags'])]
    if not craft._same(proof.get('transfers'), transfers):
        return ['Neat pending PutBack created a hidden native transfer or replayed payment']
    return []


def _moved_pending_sources(row, prep):
    proof = row.get('pendingReturns')
    source = prep['returnSources']
    first, second = tools = [meta['id'] for meta in prep['toolMeta']]
    gesture = dict(source='ActionQueuePanel.pending', pressCaptured=True, releaseAccepted=True)
    completed = dict(starts=1, performBegin=1, performFinish=1, stopBegin=0, stopFinish=0, succeeded=True)
    endpoints = proof.get('returnSources') if type(proof) is dict else None
    authority = row.get('returnSources')
    identity = {key: value for key, value in source.items() if key not in ('x', 'y')}
    identity.update(worn=True, nested=True, accessible=True, outsideVehicle=True)
    # Replicas can round the vehicle position into different squares. Each role
    # proves native access on its live vehicle; IDs, script and part must agree.
    for endpoint in (endpoints, authority):
        if (type(endpoint) is not dict or set(endpoint) != set(identity) | {'x', 'y'}
                or not craft._matches(endpoint, identity)
                or any(type(endpoint[key]) is not int for key in ('x', 'y'))):
            return ['Neat pending nested/cargo PutBack lost exact original endpoint identity or native access']
    position = proof.get('position')
    if (type(position) is not dict or set(position) != {'x', 'y', 'z', 'sameTile', 'walkingStarts'}
            or any(type(position.get(key)) is not int for key in ('x', 'y', 'z'))
            or not craft._matches(position, dict(z=source['z'], sameTile=True, walkingStarts=0))):
        return ['Neat pending nested/cargo PutBack actor moved or walked']
    expected = dict(before=tools, bodyPaid=True, noNativeBeforeEdit=True, readerIndependent=True,
                    readerUnchanged=True, liveJobSame=True, outputId=proof.get('outputId'),
                    position=position, returnSources=endpoints,
                    moves=[gesture] * 3, dragOrders=[[second, first], tools, [second, first]],
                    order=['reader', second, first],
                    transfers=[dict(id=tool, bag=bag, pickup=completed, putback=completed)
                               for tool, bag in zip(tools, prep['bags'])])
    if (set(proof) != set(expected) or not craft._same(proof, expected)
            or not craft._same(row.get('tailProgress'), True)
            or not craft._same(row.get('outputIds'), [proof.get('outputId')])):
        return ['Neat pending nested/cargo PutBack lost exact original endpoints, worker order or once-only native delivery']
    return []


def _moved_pending_placement(row, prep):
    proof = row.get('pendingReturns')
    if type(proof) is not dict:
        return ['Neat pending placed PutBack move evidence missing']
    tools = [meta['id'] for meta in prep['toolMeta']]
    first, second = tools
    pose = prep['placement']['pose']
    gesture = dict(source='ActionQueuePanel.pending', pressCaptured=True, releaseAccepted=True)
    completed = dict(starts=1, performBegin=1, performFinish=1, stopBegin=0, stopFinish=0, succeeded=True)
    expected = dict(before=tools, bodyPaid=True, noNativeBeforeEdit=True, readerIndependent=True,
                    readerUnchanged=True, liveJobSame=True, outputId=proof.get('outputId'),
                    nativePlacedReturns=1, sourceDirect=True,
                    position=dict(x=pose['x'], y=pose['y'], z=pose['z'], sameTile=True, walkingStarts=0),
                    placedRow=dict(id=first, placed=True, movable=True, originalFloor=True,
                                   origin=dict(pose, version=1)),
                    moves=[gesture] * 3, dragOrders=[[second, first], tools, [second, first]],
                    order=['reader', second, first],
                    transfers=[dict(id=tool, bag=bag, pickup=completed, putback=completed)
                               for tool, bag in zip(tools, prep['bags'])])
    if (type(proof) is not dict or set(proof) != set(expected) or not craft._same(proof, expected)
            or not craft._same(row.get('tailProgress'), True)
            or not craft._same(row.get('outputIds'), [proof.get('outputId')])):
        return ['Neat pending placed PutBack did not move/restore exact stock entries without walking or duplicate returns']
    authority = row.get('placement')
    if type(authority) is not dict or not craft._same(authority.get('sameTile'), True):
        return ['Neat pending placed PutBack authority left its original square']
    return []


def _kept_return(selection, row, prep):
    moving = prep['case'] in ACTIVE_RETURN_MOVE_CASES
    placed = prep['case'] in ACTIVE_PLACED_CASES
    tail_case = prep['case'] == ACTIVE_RETURN_TAIL_CASE
    # Kahlua may print integral native Java numeric values with a decimal suffix.
    # Normalize only this observation envelope; booleans and fractional effects stay exact.
    def numeric(value):
        if type(value) is float and math.isfinite(value) and value.is_integer():
            return int(value)
        if type(value) is dict:
            return {key: numeric(entry) for key, entry in value.items()}
        if type(value) is list:
            return [numeric(entry) for entry in value]
        return value
    proof = numeric(row.get('activeReturnMove' if moving else 'keepReturn'))
    if type(proof) is not dict:
        return ['Neat materialized PutBack edit evidence missing']
    first = proof.get('first')
    fixed = prep['case'] == ACTIVE_FIXED_RETURN_CASE
    endpoint_key = 'storage' if fixed else 'bag'
    destinations = prep['worldSources'] if fixed else prep['bags']
    endpoints = {tool['id']: destination for tool, destination in zip(prep['toolMeta'], destinations)}
    if (type(first) is not dict or set(first) != {'id', endpoint_key} or type(first.get('id')) is not int
            or first['id'] not in endpoints or not craft._same(first.get(endpoint_key), endpoints[first['id']])):
        return ['Neat materialized PutBack original tool or bag differs']
    host = selection['kind'] == 'mp'
    host_defer = host and prep['case'] == ACTIVE_PLACED_DEFER_CASE
    canceled_defer = host_defer and proof.get('serverOutcome') == 'canceled'
    redispatched = moving and (not host or canceled_defer)
    timed_out = tail_case and host and 'timeout' in proof
    terminal = 'nativeContinued' if host and (not placed or moving and not host_defer) else 'nativeRemoved'
    placement_completed = placed and host and proof.get('serverOutcome') == 'completed'
    fields = {'first', 'transaction', 'progress', 'currentNative', 'beforePerform', 'bodyPaid', 'outputId',
              'readerPending', 'readerIndependent', 'readerRetained', 'move' if moving else 'click',
              'transfers', 'order', 'outputMode', terminal}
    if placed:
        fields |= {'placedRow'} | ({'readerTrace'} | (set() if placement_completed else {'manual'}) if not moving else {'readerUnchanged'})
        if moving and host and not host_defer:
            fields.add('originalPending')
        if canceled_defer:
            fields.add('redispatchStates')
        if host:
            fields |= {'ack', 'outcomeTrace', 'serverOutcome'}
    if moving:
        fields |= {'reading'} | ({'redispatch'} if redispatched else set())
    if fixed:
        fields.add('position')
    if tail_case:
        fields.add('volume')
    if timed_out:
        fields.add('timeout')
    refused = host and (not placed or moving and not host_defer)
    click = dict(source='ActionQueuePanel.row', header=False, pressCaptured=not refused or placed and moving,
                 releaseAccepted=not refused, rejected=refused)
    if moving:
        click.update(target='last-operation' if tail_case else 'last-reader',
                     after=not (host and placed and not host_defer))
    remaining = next(tool for tool in endpoints if tool != first['id'])
    transaction = proof.get('transaction')
    progress = proof.get('progress')
    if (set(proof) != fields or not craft._matches(row, {'tailProgress': True})
            or not craft._matches(proof, dict(currentNative=True, beforePerform=True, bodyPaid=True,
                outputMode='inventory', readerPending=True, readerIndependent=True, readerRetained=True,
                order=[first['id'], 'reader', *(['approach', 'volume'] if tail_case else []),
                       *([first['id']] if redispatched else []), *([] if timed_out else [remaining])],
                **{'move' if moving else 'click': click}, **{terminal: True}))
            or type(transaction) is not int or (transaction != 0 if not host else transaction == 0)
            or not -128 <= transaction <= 127 or not _number(progress) or not 0 < progress < 1
            or not craft._same(row.get('outputIds'), [proof.get('outputId')])):
        return ['Neat materialized PutBack did not preserve the exact paid craft and independent tail through the row edit']
    if placed:
        if (first['id'] != prep['placement']['id']
                or not craft._same(proof.get('placedRow'), dict(id=first['id'], kind='NC_ReturnPlacedItemAction',
                    originalFloor=True, origin=dict(prep['placement']['pose'], version=1),
                    **({'nativeDuration': 15} if prep['case'] == ACTIVE_PLACED_SLOW_KEEP_CASE else {})))
                or not moving and not placement_completed and not craft._same(proof.get('manual'), dict(
                    source='NC_ReturnToPlace.onFillInventoryObjectContextMenu', label='UI_NC_ReturnToOriginalPlace',
                    id=first['id'], enabled=True, callbackBound=True, afterSaw=True, dispatched=False))):
            return ['Neat active placed PutBack lost its exact native action, saved origin or enabled manual recovery']
    completed = dict(starts=1, performBegin=1, performFinish=1, stopBegin=0, stopFinish=0, succeeded=True)
    stopped = dict(starts=1, performBegin=0, performFinish=0, stopBegin=1, stopFinish=1, succeeded=True)
    untouched = dict(starts=0, performBegin=0, performFinish=0, stopBegin=0, stopFinish=0, succeeded=True)
    if placed:
        if not moving and not craft._same(proof.get('readerTrace'), completed):
            return ['Neat active placed return did not preserve exactly one independent reading']
        if host:
            trace, ack = proof.get('outcomeTrace'), proof.get('ack')
            if (proof.get('serverOutcome') not in (('completed',) if moving and not host_defer else ('canceled', 'completed')) or type(trace) is not list or len(trace) != 2
                    or type(ack) is not dict or set(ack) != {'kind', 'transaction', 'token', 'started'}
                    or not craft._matches(ack, dict(kind='NC_ReturnPlacedItemAction', transaction=transaction, started=True))
                    or type(ack.get('token')) is not str
                    or not re.fullmatch(r'[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}', ack['token'])
                    or prep['playerId'] < 0):
                return ['Neat Host active placed return lacks its exact started/terminal native receipt']
            for entry, state in zip(trace, ('started', proof['serverOutcome'])):
                if (type(entry) is not dict or set(entry) != craft.STATE_KEYS
                        or not craft._same(entry, dict(protocol=1, player=prep['playerId'], kind=ack['kind'],
                            transaction=transaction, token=ack['token'], state=state))):
                    return ['Neat Host active placed return lifecycle identity or ordering differs']
        elif prep['playerId'] != 0:
            return ['Neat SP active placed return claimed remote authority']
    if timed_out:
        expected_timeout = dict(worker=dict(entries=2, index=2, completed=1, unresolved=0, skipped=0,
                busyTicks=900, prepareTicks=0, pending=False, retired=True),
            sibling=dict(id=remaining, bag=endpoints[remaining], root=True,
                origin=dict(version=1, kind='bag', bagId=endpoints[remaining]), resolvedOriginal=True, noNative=True))
        if not craft._same(proof.get('timeout'), expected_timeout):
            return ['Neat Host stock timeout lost exact worker counts, unadmitted sibling or original manual endpoint']
    transfers = [dict(id=tool, pickup=completed,
                      putback=untouched if timed_out and tool == remaining else stopped if tool == first['id'] and (not host or placed and (not moving or host_defer)) else completed,
                      **{endpoint_key: destination})
                 for tool, destination in endpoints.items()]
    if placement_completed and (not moving or host_defer):
        observed_transfers = proof.get('transfers')
        observed = next((entry.get('putback') for entry in (observed_transfers if type(observed_transfers) is list else [])
                         if type(entry) is dict and entry.get('id') == first['id']), None)
        if craft._same(observed, completed):
            next(entry for entry in transfers if entry['id'] == first['id'])['putback'] = completed
    if moving:
        if placed and (not craft._same(proof.get('readerUnchanged'), True)
                       or host and not host_defer and not craft._same(proof.get('originalPending'), True)):
            return ['Neat active placed move replaced its original pending job/entry or reader']
        reading = proof.get('reading')
        if (type(reading) is not dict or set(reading) != {'id', 'kind', 'title', 'skill', 'recipes', 'root',
                'initialPages', 'total', 'minutesPerPage', 'maxTime', 'trace'}
                or not craft._matches(reading, dict(id=prep['book'], kind='Base.BookCarpentry1',
                    title='Carpentry I: "A Guide to Nailing"', skill='Carpentry', recipes=0, root=True,
                    total=220, trace=completed))
                or not _number(reading.get('minutesPerPage')) or reading['minutesPerPage'] != 2
                or type(reading.get('initialPages')) is not int or not 0 <= reading['initialPages'] < reading['total']
                or not _number(reading.get('maxTime')) or reading['maxTime'] <= 1):
            return ['Neat active PutBack move changed or replayed the independent native skill-book reader']
        if redispatched:
            if not craft._same(proof.get('redispatch'), dict(sameJob=True, sameEntry=True,
                    freshAction=True, freshNative=True, readerCompleted=True,
                    **({'originSame': True} if placed else {}),
                    **({'volumeCompleted': True} if tail_case else {}))):
                return ['Neat active PutBack move did not naturally redispatch the same stock entry after reading']
            next(entry for entry in transfers if entry['id'] == first['id'])['redispatch'] = completed
        if canceled_defer:
            states = proof.get('redispatchStates')
            if (type(states) is not list or len(states) != 2 or not all(type(entry) is dict for entry in states)):
                return ['Neat Host deferred placement lacks a fresh authoritative redispatch lifecycle']
            started = states[0]
            if (type(started.get('transaction')) is not int or started['transaction'] == 0
                    or not -128 <= started['transaction'] <= 127 or started['transaction'] == transaction
                    or type(started.get('token')) is not str or started['token'] == proof['ack']['token']
                    or not re.fullmatch(r'[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}', started['token'])):
                return ['Neat Host deferred placement reused its canceled native episode']
            for entry, state in zip(states, ('started', 'completed')):
                if (set(entry) != craft.STATE_KEYS or not craft._same(entry, dict(protocol=1,
                        player=prep['playerId'], kind='NC_ReturnPlacedItemAction',
                        transaction=started['transaction'], token=started['token'], state=state))):
                    return ['Neat Host deferred placement redispatch receipt identity or outcome differs']
    if tail_case:
        expected_volume = dict(producer='RWMVolume.onVolumeChange', sourceBound=True, nativeDuration=30,
            pendingAtMove=True, pendingRetained=True, sameAction=True, sameToken=True,
            trace=completed, sameTile=True, walkingStarts=0,
            producerUnchanged=True, observedVolume=prep['volume']['initial'], finalVolume=prep['volume']['target'],
            approach=dict(sourceBound=True, pendingAtMove=True, originalIndex=3, volumeIndex=4,
                          starts=1, sameAction=True, sameToken=True))
        if (not craft._same(proof.get('volume'), expected_volume)
                or not craft._same(row.get('volumeResult'), dict(volume=prep['volume']['target'], powered=True))):
            return ['Neat active PutBack move changed the exact native TV operation, position, lifecycle or effect']
    if fixed:
        expected = [dict(spec, sourceCount=1, rootCount=0, totalCount=1, direct=True, adjacent=True, unlocked=True, reachable=True)
                    for spec in destinations]
        if (not craft._same(row.get('worldSources'), expected)
                or not craft._same(proof.get('position'), dict(sameTile=True, walkingStarts=0))):
            return ['Neat deferred PutBack changed its original fixed furniture or actor position']
    if not craft._same(proof.get('transfers'), transfers):
        return ['Neat materialized PutBack executed or retried a native transfer unexpectedly']
    return []


def _moved_preparation(row, prep):
    proof = row.get('preparation')
    fluid = prep.get('fluidInput')
    output_bag = row.get('id') == MOVE_OUTPUT_BAG_WAITING_CASE
    routed = row.get('id') in ROUTED_OUTPUT_WAITING_CASES
    output_mode = prep['outputRouting']['mode'] if routed else 'bag' if output_bag else 'inventory'
    placed = row.get('id') == MOVE_PLACED_WAITING_CASE
    world = row.get('id') == MOVE_WORLD_WAITING_CASE
    fields = {'groupToken', 'waitToken', 'tailToken', 'currentToken', 'pendingMembers', 'moves',
              'bodyAbsent', 'outputMode', 'bodyToken', 'bodyBeforeRead', 'panelCleared',
              'currentProgress', 'pickupTokens', 'nativeTransfers'} | ({'fluidInput'} if fluid else set()) | ({'outputBag'} if output_bag else set()) | ({'outputRouting'} if routed else set()) | ({'placedTool'} if placed else set()) | ({'worldInput'} if world else set()) | ({'batch'} if row.get('id') in MOVE_BATCH_WAITING_CASES else set())
    if (type(proof) is not dict or set(proof) != fields
            or not craft._matches(row, dict(tailProgress=True, tokenCancelled=False, activeRead=True,
                                            activeBookId=prep['activeBook']))
            or not craft._matches(proof, dict(bodyAbsent=True, outputMode=output_mode, bodyBeforeRead=True,
                                              panelCleared=True, currentProgress=True))):
        return ['Neat pending move completion/current/owner proof differs']
    token = proof.get('groupToken')
    tokens = [token, proof.get('tailToken'), proof.get('currentToken')]
    if (any(type(value) is not str or not value for value in tokens) or len(set(tokens)) != 3
            or proof.get('waitToken') != token or proof.get('bodyToken') != token):
        return ['Neat pending move changed its group or independent operation identities']
    tools = [meta['id'] for meta in prep['toolMeta']]
    inputs = tools + ([fluid['id']] if fluid else [])
    issues = _pending_members(proof['pendingMembers'], token, sorted(inputs), numbered=True)
    if issues:
        return issues
    moves = proof['moves']
    order = list(range(1, len(proof['pendingMembers']) + 1))
    move_fields = {'after', 'allowed', 'memberOrder', 'currentSame', 'currentNativeSame', 'currentStarted',
                   'currentProgress', 'readerPending', 'bodyAbsent', 'unpaid', 'groupToken'} | ({'fluidInput'} if fluid else set()) | ({'outputBag'} if output_bag else set()) | ({'outputRouting'} if routed else set()) | ({'placedTool'} if placed else set()) | ({'worldInput'} if world else set())
    if type(moves) is not list or len(moves) != 2:
        return ['Neat pending move did not cross the waiting reader in both directions']
    for move, after in zip(moves, (True, False)):
        if (type(move) is not dict or set(move) != move_fields
                or not craft._matches(move, dict(after=after, allowed=True, memberOrder=order, currentSame=True,
                                                currentNativeSame=True, currentStarted=True, readerPending=True,
                                                bodyAbsent=True, unpaid=True, groupToken=token))
                or not _number(move.get('currentProgress')) or not 0 < move['currentProgress'] < 1):
            issues.append('Neat pending move split, replaced, started or reordered the original preparation')
    if proof['pickupTokens'] != [dict(id=identity, token=token) for identity in sorted(inputs)]:
        issues.append('Neat moved original pickups lost their preparation token')
    transfers = proof['nativeTransfers']
    expected = [dict(id=identity, pickup=dict(begin=1, finish=1, succeeded=True, original=True, token=token),
                     putback=dict(begin=1, finish=1, succeeded=True)) for identity in inputs]
    if world:
        issues.extend(_moved_world_input(row, proof, moves, prep['worldSources']))
    if placed:
        issues.extend(_moved_placed_input(proof, moves, prep['placement']))
    if output_bag:
        issues.extend(_moved_output_bag(row, prep, proof, moves))
    if routed:
        issues.extend(_moved_routed_output(row, prep, proof, moves))
    if fluid:
        before = dict(fluid, sourceCount=1, rootCount=0, totalCount=1)
        fluid_proof = proof.get('fluidInput')
        if (type(fluid_proof) is not dict or set(fluid_proof) != {'recipe', 'before'}
                or not craft._same(fluid_proof.get('before'), before)
                or not craft._matches(fluid_proof.get('recipe'), dict(nestedFluid=True, selectedId=fluid['id']))
                or not _number(fluid_proof.get('recipe', {}).get('amount'))
                or abs(fluid_proof['recipe']['amount'] - .1) > .00001
                or any(type(move) is not dict or not craft._same(move.get('fluidInput'), before) for move in moves)):
            issues.append('Neat moved fluid recipe selection or unpaid drag contents differ')
        for snapshot in (row.get('fluidInput'), row.get('fluidClient')):
            expected_fluid = dict(before, amount=fluid['amount'] - .1)
            if (type(snapshot) is not dict or set(snapshot) != set(expected_fluid)
                    or not craft._matches(snapshot, {key: value for key, value in expected_fluid.items() if key != 'amount'})
                    or not _number(snapshot.get('amount')) or abs(snapshot['amount'] - expected_fluid['amount']) > .00001):
                issues.append('Neat moved fluid exact debit or client/authority endpoint differs')
    if not craft._same(transfers, expected):
        issues.append('Neat moved pickups or PutBack replayed or bypassed original native completion')
    return issues


def _moved_batch(selection, row, prep):
    proof = row.get('preparation', {}).get('batch')
    enabled_all = row['id'] == MOVE_ALL_WAITING_CASE
    count = len(prep['materials'])
    expected = dict(all=enabled_all, allButtonNative=enabled_all,
                    selectedTypeCount=1 if enabled_all else count, compatibleCount=count,
                    readerStarts=1, readerFinish=1, readerSucceeded=True, allCraftsBeforeReader=True)
    if (type(proof) is not dict or set(proof) != set(expected) | {'iterations'}
            or not craft._matches(proof, expected)
            or type(proof.get('iterations')) is not list or len(proof['iterations']) != count):
        return ['Neat moved Create All selection, iteration count or original reader order differs']
    issues, materials, outputs = [], [], []
    token = row['preparation']['groupToken']
    tools = [meta['id'] for meta in prep['toolMeta']]
    for index, iteration in enumerate(proof['iterations']):
        fields = {'starts', 'performBegin', 'performFinish', 'completeFinish', 'succeeded',
                  'material', 'kind', 'inputIds', 'token', 'progress', 'outputId'}
        expected = dict(starts=1, performBegin=1, performFinish=1,
                        completeFinish=1 if selection['kind'] == 'sp' else 0, succeeded=True,
                        token=token, kind='Base.TreeBranch2' if enabled_all and index else 'Base.Plank')
        if (type(iteration) is not dict or set(iteration) != fields
                or not craft._matches(iteration, expected)
                or type(iteration.get('material')) is not int or type(iteration.get('outputId')) is not int
                or not _number(iteration.get('progress')) or not 0 < iteration['progress'] < 1
                or not craft._same(iteration.get('inputIds'), sorted([iteration.get('material', 0)] + tools))):
            issues.append('Neat moved Create All native iteration identity, inputs or once-only completion differs')
            continue
        materials.append(iteration['material'])
        outputs.append(iteration['outputId'])
    if (not craft._ids(materials, count) or sorted(materials) != sorted(prep['materials'])
            or enabled_all and materials and materials[0] != prep['materials'][0]
            or not craft._ids(outputs, count) or sorted(outputs) != sorted(row.get('outputIds', []))):
        issues.append('Neat moved Create All did not pay every distinct original material for a distinct exact output')
    return issues


def _moved_world_input(row, proof, moves, sources):
    expected = [dict(spec, sourceCount=1, rootCount=0, totalCount=1,
                     direct=True, adjacent=True, unlocked=True, reachable=True) for spec in sources]
    witness = proof.get('worldInput')
    after = dict(sameTile=True, walkingStarts=0, stockReturnsExact=True,
                 approaches=[dict(id=spec['id'], starts=1, finishes=1, original=True) for spec in sources])
    if (type(witness) is not dict or set(witness) != {'before', 'after'}
            or not craft._same(witness, dict(before=expected, after=after))
            or not craft._same(row.get('worldSources'), expected)
            or any(type(move) is not dict or not craft._same(move.get('worldInput'), expected) for move in moves)):
        return ['Neat moved world input changed exact canonical sources, unpaid inputs, original approaches or stock returns']
    return []


def _moved_placed_input(proof, moves, spec):
    placed = proof.get('placedTool')
    if (type(placed) is not dict or set(placed) != {'before', 'position'}
            or not craft._same(placed.get('position'), dict(sameTile=True, walkingStarts=0))):
        return ['Neat moved placed input did not remain stationary through native return']
    snapshots = [placed.get('before')] + [move.get('placedTool') if type(move) is dict else None for move in moves]
    for value in snapshots:
        if (type(value) is not dict or set(value) != {'id', 'pose', 'rootAbsent', 'worldCount'}
                or not craft._matches(value, dict(id=spec['id'], rootAbsent=True, worldCount=1))
                or not _pose_matches(value.get('pose'), spec['pose'])):
            return ['Neat moved placed input changed its original unpaid world identity or pose during drag']
    return []


def _moved_routed_output(row, prep, proof, moves):
    route = prep['outputRouting']
    unpaid = dict(mode=route['mode'], selectionRetained=True, captureAbsent=True, pendingAbsent=True,
                  outputsAbsent=True, destinationRetained=True)
    if (not craft._same(proof.get('outputRouting'), unpaid)
            or any(type(move) is not dict or not craft._same(move.get('outputRouting'), unpaid) for move in moves)):
        return ['Neat routed waiting move changed its exact unpaid endpoint, selection or router work']
    outputs = row.get('outputIds')
    baseline = route['floorBaseline'] + ([route['seed']] if route['mode'] == 'external' else [])
    if not craft._ids(outputs, 1) or set(outputs).intersection(baseline):
        return ['Neat routed waiting move lacks one exact new native output']
    endpoint = dict(mode=route['mode'], destination=route,
                    outputs=[dict(id=identity, kind='Base.WoodenStick2', rootCount=0, destinationCount=1, totalCount=1)
                             for identity in outputs])
    client = dict(routerSourceBound=True, routerUnchanged=True, selectionRetained=True,
                  captureAbsent=True, pendingAbsent=True, sameTile=True, walkingStarts=0, endpoint=endpoint,
                  transfers=[dict(id=identity, begin=1, finish=1, succeeded=True, rootObserved=True, singleton=True)
                             for identity in outputs])
    if not craft._same(row.get('outputRouting'), endpoint) or not craft._same(row.get('outputRoutingClient'), client):
        return ['Neat stock Smart Store/ground did not route each original native root output once to its exact endpoint']
    return []


def _moved_output_bag(row, prep, proof, moves):
    bag, tool = prep['bags'][0], prep['toolMeta'][0]['id']
    unpaid = dict(id=bag, kind='Base.Bag_Schoolbag', worn=True, selectionRetained=True,
                  captureAbsent=True, pendingAbsent=True, outputsAbsent=True)
    if (not craft._same(proof.get('outputBag'), unpaid)
            or any(type(move) is not dict or not craft._same(move.get('outputBag'), unpaid) for move in moves)):
        return ['Neat moved output bag changed selection, endpoint or unpaid router state']
    outputs = row.get('outputIds')
    if not craft._ids(outputs, 1):
        return ['Neat moved output bag has no single exact new output']
    endpoint = dict(id=bag, kind='Base.Bag_Schoolbag', worn=True, sourceToolId=tool,
                    outputs=[dict(id=identity, kind='Base.WoodenStick2', sourceCount=1, rootCount=0, totalCount=1)
                             for identity in outputs])
    client = dict(routerSourceBound=True, routerUnchanged=True, selectionRetained=True,
                  captureAbsent=True, pendingAbsent=True, endpoint=endpoint,
                  transfers=[dict(id=identity, begin=1, finish=1, succeeded=True, rootObserved=True, bag=bag, singleton=True)
                             for identity in outputs])
    if not craft._same(row.get('outputBag'), endpoint) or not craft._same(row.get('outputBagClient'), client):
        return ['Neat moved output did not retain its exact native root item, router or original bag endpoint once']
    return []


def _before_reading(selection, row, prep):
    proof = row.get('preparation')
    fields = {'groupToken', 'waitToken', 'tailToken', 'pendingMembers', 'move', 'bodyAbsent', 'outputMode',
              'bodyToken', 'bodyBeforeRead', 'panelCleared', 'pickupTokens', 'nativeTransfers', 'reading'}
    if (type(proof) is not dict or set(proof) != fields
            or not craft._matches(row, dict(tailProgress=True, tokenCancelled=False, bookPages=prep['reading']['total']))
            or not craft._matches(proof, dict(bodyAbsent=True, outputMode='inventory', bodyBeforeRead=True, panelCleared=True))):
        return ['Neat promoted craft or resumed reading completion proof differs']
    token = proof.get('groupToken')
    if (type(token) is not str or not token or proof.get('waitToken') != token or proof.get('bodyToken') != token
            or type(proof.get('tailToken')) is not str or not proof['tailToken'] or proof['tailToken'] == token):
        return ['Neat promotion changed the original craft or independent reader operation']
    tools = [meta['id'] for meta in prep['toolMeta']]
    issues = _pending_members(proof['pendingMembers'], token, sorted(tools), numbered=True)
    if issues:
        return issues
    if not craft._same(proof.get('move'), dict(after=prep['case'] in (SHELF_READING_CASES[0], *BAG_READING_CASES, FLOOR_READING_CASE, VOLUME_READING_CASE, *CHANNEL_READING_CASES) and selection['kind'] == 'mp', allowed=True, originalCurrent=True, bodyAbsent=True, unpaid=True)):
        issues.append('Neat promotion did not move the entirely waiting operation before the active reader')
    reading = proof.get('reading')
    shelf_case = prep['case'] in BORROWED_READING_CASES
    if type(reading) is not dict or set(reading) != {'checkpoint', 'original', 'resumed', 'memberStarts'} | ({'shelf'} if shelf_case else set()) | ({'volume'} if prep['case'] == VOLUME_READING_CASE else set()) | ({'channel'} if prep['case'] in CHANNEL_READING_CASES else set()) | ({'power'} if prep['case'] == POWER_CHANNEL_READING_CASE else set()):
        return issues + ['Neat native reader checkpoint/resume lifecycle missing']
    checkpoint = reading.get('checkpoint')
    checkpoint_fields = {'id', 'fullType', 'stage', 'pages', 'total', 'characterPages', 'delta', 'policyObserved'}
    initial, total = prep['reading']['initialPages'], prep['reading']['total']
    if (type(checkpoint) is not dict or set(checkpoint) != checkpoint_fields
            or not craft._matches(checkpoint, dict(id=prep['book'], fullType='Base.BookCarpentry1', stage='before-stop',
                                                  total=total, policyObserved=True))
            or type(checkpoint.get('pages')) is not int or not initial < checkpoint['pages'] < total
            or type(checkpoint.get('characterPages')) is not int
            or not initial <= checkpoint['characterPages'] <= checkpoint['pages']
            or selection['kind'] == 'sp' and checkpoint['characterPages'] != checkpoint['pages']
            or not _number(checkpoint.get('delta')) or not initial / total < checkpoint['delta'] < 1):
        return issues + ['Neat promotion checkpoint lacks positive unfinished native page advancement']
    phases = dict(starts=1, succeeded=True)
    original = dict(phases, stopRequested=True, nativeRemoved=True, performBegin=0, performFinish=0)
    resumed = dict(phases, performBegin=1, performFinish=1,
                   nativeProgress=True, sameBook=True, sameToken=True, bodyCompleted=True)
    if selection['kind'] == 'mp':
        original['outcome'] = 'canceled'
        resumed['outcome'] = 'completed'
        for side, expected in (('original', original), ('resumed', resumed)):
            record = reading.get(side)
            ack = record.get('ack') if type(record) is dict else None
            if (type(ack) is not dict or set(ack) != {'kind', 'transaction', 'token', 'started'}
                    or not craft._matches(ack, dict(kind='ISReadABook', started=True))
                    or type(ack.get('transaction')) is not int or ack['transaction'] <= 0
                    or type(ack.get('token')) is not str or not re.fullmatch(r'[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}', ack['token'])):
                return issues + ['Neat Host reader lacks a correlated native started receipt']
            expected['ack'] = ack
        if (original['ack']['transaction'] == resumed['ack']['transaction']
                or original['ack']['token'] == resumed['ack']['token']):
            issues.append('Neat Host resumed reader reused the stopped native request')
    if (type(reading.get('original')) is not dict or not craft._same(reading['original'], original)
            or type(reading.get('resumed')) is not dict
            or set(reading['resumed']) != set(resumed) | {'startPage', 'pages', 'characterPages'}
            or not craft._matches(reading['resumed'], resumed)
            or any(type(reading['resumed'].get(key)) is not int
                   or not checkpoint['pages'] <= reading['resumed'][key] < total
                   for key in ('startPage', 'pages'))
            or type(reading['resumed'].get('characterPages')) is not int
            or not initial <= reading['resumed']['characterPages'] < total
            or selection['kind'] == 'sp' and reading['resumed']['characterPages'] < checkpoint['pages']):
        issues.append('Neat promotion lost paid pages, restarted the old reader or replayed native reading')
    if (type(row.get('characterPages')) is not int or not checkpoint['pages'] <= row['characterPages'] <= total
            or selection['kind'] == 'sp' and row['characterPages'] != total):
        issues.append('Neat authoritative final reader progress fell behind the paid checkpoint')
    if reading['memberStarts'] != list(range(1, len(proof['pendingMembers']) + 1)):
        issues.append('Neat promotion did not start every exact preparation member once in original order')
    if proof['pickupTokens'] != [dict(id=identity, token=token) for identity in sorted(tools)]:
        issues.append('Neat promoted original pickups lost their craft token')
    transfers = [dict(id=identity, pickup=dict(begin=1, finish=1, succeeded=True, original=True, token=token),
                      putback=dict(begin=1, finish=1, succeeded=True)) for identity in tools]
    if not craft._same(proof['nativeTransfers'], transfers):
        issues.append('Neat promoted pickups or stock PutBack replayed or bypassed native completion')
    if shelf_case:
        issues.extend(_shelf_reading(selection, row, prep, reading.get('shelf')))
    if prep['case'] == VOLUME_READING_CASE:
        order = (['approach', 'volume', 'craft', 'reader', 'return', 'tail'] if selection['kind'] == 'mp'
                 else ['craft', 'reader', 'return', 'approach', 'volume', 'tail'])
        expected = dict(producer='RWMVolume.onVolumeChange', sourceBound=True, nativeDuration=30,
                        pendingAtMove=True, sameAction=True, sameToken=True, starts=1, performBegin=1, performFinish=1,
                        succeeded=True, producerUnchanged=True, observedVolume=prep['volume']['target'],
                        powered=True, order=order, sameTile=True, walkingStarts=0,
                        approach=dict(sourceBound=True, pendingAtMove=True, originalIndex=3, volumeIndex=4,
                                      starts=1, sameAction=True, sameToken=True))
        if not craft._same(reading.get('volume'), expected):
            issues.append('Neat native SetVolume identity, lifecycle, exact observed effect or operation order differs')
        if not craft._same(row.get('volumeResult'), dict(volume=prep['volume']['target'], powered=True)):
            issues.append('Neat native SetVolume authoritative exact TV result differs')
    if prep['case'] in CHANNEL_READING_CASES:
        power = prep['case'] == POWER_CHANNEL_READING_CASE
        result = dict(prep['channel']['baseline'], channel=prep['channel']['target'], powered=True)
        order = (['channel', 'craft', 'reader', 'return', 'tail'] if selection['kind'] == 'mp'
                 else ['craft', 'reader', 'return', 'channel', 'tail'])
        if power:
            order.insert(0 if selection['kind'] == 'mp' else 3, 'power')
        expected = dict(producer='RWMMergedTV.doTuneInButton', sourceBound=True, nativeDuration=30,
                        pendingAtMove=True, originalIndex=4 if power else 3, approach=False, sameAction=True, sameToken=True,
                        starts=1, performBegin=1, performFinish=1, succeeded=True, producerUnchanged=True,
                        observed=result, order=order, sameTile=True, walkingStarts=0)
        if power:
            expected.update(powerReadyAtStart=True, independentTokens=True)
            power_expected = dict(producer='RWMMergedTV.toggleOnOff', sourceBound=True, nativeDuration=30,
                                  pendingAtMove=True, originalIndex=3, approach=False, sameAction=True, sameToken=True,
                                  starts=1, performBegin=1, performFinish=1, succeeded=True, producerUnchanged=True,
                                  offAtAdmission=True, offAtMove=True, offAtStart=True,
                                  observed=dict(prep['channel']['baseline'], powered=True))
            if not craft._same(reading.get('power'), power_expected):
                issues.append('Neat native pending power-on singleton identity, lifecycle or exact settings differ')
        if not craft._same(reading.get('channel'), expected):
            issues.append('Neat native SetChannel singleton identity, lifecycle, exact settings or operation order differs')
        if not craft._same(row.get('channelResult'), result):
            issues.append('Neat native SetChannel authoritative exact TV result differs')
    return issues


def _channel_baseline(value, powered=True):
    fields = {'powered', 'power', 'powerable', 'volume', 'channel', 'micMuted', 'hasMedia', 'mediaIndex', 'mediaType', 'playing'}
    return (type(value) is dict and set(value) == fields
            and craft._matches(value, dict(powered=powered, power=1, powerable=True, volume=.5, channel=90000,
                                          micMuted=False, hasMedia=False, mediaType=1, playing=False))
            and type(value.get('mediaIndex')) is int and value['mediaIndex'] >= -1)


def _floor_book_pose(pose, source):
    return (type(pose) is dict and set(pose) == {'x', 'y', 'z', 'offX', 'offY', 'offZ', 'rx', 'ry', 'rz', 'extended', 'persistent'}
            and all(type(pose.get(key)) is int and pose[key] == source[key] for key in ('x', 'y', 'z'))
            and all(type(pose.get(key)) in (int, float) and 0 <= pose[key] <= 1 for key in ('offX', 'offY', 'offZ'))
            and craft._matches(pose, dict(rx=23, ry=17, rz=37, extended=True, persistent=False)))


def _floor_book_endpoint(prep):
    return dict(bookId=prep['book'], worldCount=1, rootCount=0, pose=prep['shelf']['pose'], sameSquare=True)


def _shelf_reading(selection, row, prep, proof):
    variant = prep['shelf']['variant']
    normal = variant == 'normal'
    expected = dict(producer='ISInventoryPaneContextMenu.onLiteratureItems/readItem', sourceBound=True,
                    pickup=dict(begin=1, finish=1, succeeded=True),
                    returnOriginalAtMove=True, returnOriginalAtResume=True, canonicalRootBeforeMove=True,
                    independentStarts=1, independentAfterRead=True, debtAbsent=True, borrowingObserved=True,
                    readerCancelled=False, returnRetired=True)
    if normal:
        expected.update(putback=dict(begin=1, finish=1, succeeded=True),
                        returnOriginalAtAdmission=True, returnAfterRead=True, intervention=False)
    else:
        expected.update(interventionObserved=True, interventionWhileReading=True)
    if prep['case'] in BAG_READING_CASES:
        expected['bagSource'] = dict(id=prep['shelf']['bag'], location=prep['shelf']['location'],
                                    wornAtStart=True, wornAtMove=True, wornAtResume=True, wornAtReturn=True)
        expected['clientEndpoint'] = dict(bookCount=1, sourceBagId=prep['shelf']['bag'], sourceWorn=True, sourceCount=1, rootCount=0)
        if prep['case'] == NESTED_BAG_READING_CASE:
            expected['bagSource']['outerId'] = prep['shelf']['outerBag']
            expected['clientEndpoint'].update(outerBagId=prep['shelf']['outerBag'], sourceNested=True)
    if prep['case'] == FLOOR_READING_CASE:
        del expected['borrowingObserved']
        expected['floorReturn'] = dict(commandStarts=1, placementStarts=1, sameToken=True, afterRead=True,
                                       nativeOriginUnchanged=True, originSame=True, sameSquare=True)
        expected['clientEndpoint'] = _floor_book_endpoint(prep)
    fields = set(expected) | ({'intervention', 'putback', 'returnOriginalAtAdmission', 'returnAfterRead', 'blocked', 'keep'} if not normal else set())
    if type(proof) is not dict or set(proof) != fields or not craft._matches(proof, expected):
        return ['Neat shelf native producer/return identity, lifecycle, independent tail or settled borrowing differs']
    intervention = proof['intervention']
    if not normal:
        if (type(intervention) is not dict or set(intervention) != {'variant', 'bookRoot', 'pages', 'sourcePresent', 'roomBefore', 'roomAfter', 'authority'}
                or not craft._matches(intervention, dict(variant=variant, bookRoot=True, sourcePresent=variant != 'unavailable',
                                                        roomBefore=True, roomAfter=False, authority=True))
                or type(intervention.get('pages')) is not int
                or not row['preparation']['reading']['checkpoint']['pages'] <= intervention['pages'] < prep['reading']['total']):
            return ['Neat shelf late authority refusal does not follow the paid reading checkpoint']
        blocked, keep = proof.get('blocked'), proof.get('keep')
        reasons = {'pre-admission'} if variant == 'unavailable' else {'admission', 'server'} if selection['kind'] == 'mp' else {'admission', 'unmoved'}
        if (type(blocked) is not dict or set(blocked) != {'id', 'itemId', 'itemType', 'title', 'reason', 'state'}
                or not craft._matches(blocked, dict(itemId=prep['book'], itemType='Base.BookCarpentry1', state='blocked'))
                or type(blocked.get('id')) is not int or blocked['id'] <= 0 or type(blocked.get('title')) is not str
                or blocked.get('reason') not in reasons):
            return ['Neat shelf lost the real exact blocked return or correlated refusal reason']
        reason = blocked['reason']
        keep_expected = dict(source='ActionQueuePanel.KeepReturn', visible=True, tailCompletedBeforeKeep=True,
                             activeDebtBefore=True, activeDebtAfter=False, pressCaptured=True, cleared=True, bookRetained=True,
                             returnNativeAllocated=reason != 'pre-admission', returnAdmissionObserved=reason != 'pre-admission')
        if (type(keep) is not dict or set(keep) != set(keep_expected) | {'transaction'}
                or not craft._matches(keep, keep_expected) or type(keep.get('transaction')) is not int
                or keep['transaction'] != 0
                or not craft._same(proof.get('putback'), dict(begin=int(reason == 'unmoved'), finish=int(reason == 'unmoved'), succeeded=True))
                or proof.get('returnOriginalAtAdmission') is not (reason != 'pre-admission')
                or proof.get('returnAfterRead') is not (reason != 'pre-admission')):
            return ['Neat shelf Keep did not retire only observed debt after the independent tail']
    result = dict(bookCount=1, bookContainer='world' if normal else 'root', sourcePresent=variant != 'unavailable',
                  independentBookId=prep['shelf']['tail'], independentRead=True, intervention=intervention)
    if prep['case'] in BAG_READING_CASES:
        result.update(bookContainer='bag', sourceBagId=prep['shelf']['bag'], sourceWorn=True, sourceCount=1, rootCount=0)
        if prep['case'] == NESTED_BAG_READING_CASE:
            result.update(outerBagId=prep['shelf']['outerBag'], sourceNested=True)
    if prep['case'] == FLOOR_READING_CASE:
        result['floorEndpoint'] = _floor_book_endpoint(prep)
    if not craft._same(row.get('shelfResult'), result):
        return ['Neat shelf authoritative exact book/source endpoint or independent tail differs']
    return []


def _completed_preparation(row, tools):
    proof = row.get('preparation')
    fields = {'groupToken', 'pickupTokens', 'waitToken', 'tailToken', 'completedPickupIds',
              'waitCurrent', 'waitType', 'bodyAbsent', 'bodyToken', 'bodyBeforeRead', 'panelCleared'}
    if (not craft._matches(row, dict(tailProgress=True, tokenCancelled=False))
            or type(proof) is not dict or set(proof) != fields
            or not craft._matches(proof, dict(completedPickupIds=sorted(tools), waitType='NC_InputTransferWait',
                                              bodyAbsent=True, bodyBeforeRead=True, panelCleared=True))
            or type(proof.get('waitCurrent')) is not bool
            or type(proof.get('groupToken')) is not str or not proof['groupToken']
            or proof.get('waitToken') != proof['groupToken'] or proof.get('bodyToken') != proof['groupToken']
            or type(proof.get('tailToken')) is not str or not proof['tailToken']
            or proof['tailToken'] == proof['groupToken']
            or proof.get('pickupTokens') != [dict(id=identity, token=proof['groupToken']) for identity in sorted(tools)]):
        return ['Neat successful preparation wait/body/group/reader proof differs']
    return []


def _preparation_case(selection, row, prep, receipt, case=PREPARATION_CASE):
    issues = []
    if not _prepared_valid(prep, case):
        return ['Neat preparation identity/metadata differs'], None
    tools = sorted(meta['id'] for meta in prep['toolMeta'])
    if (prep['playerId'] < 0 if selection['kind'] == 'mp' else prep['playerId'] != 0):
        issues.append('Neat preparation authority actor differs')
    proof = row.get('preparation')
    pickup = case in (*PICKUP_CASES, ALL_PICKUP_CASE, ALL_LATER_PICKUP_CASE, ALL_WORLD_PICKUP_CASE)
    all_preparation = case in ALL_PREPARATION_CASES
    body = case in BODY_CASES
    body_fluid = case == BODY_FLUID_CASE
    body_outcome = proof.get('fluidInput', {}).get('terminal') if body_fluid and type(proof) is dict else 'canceled'
    completed_winner = body_fluid and selection['kind'] == 'mp' and body_outcome == 'completed'
    body_returned = completed_winner and row.get('bodyReturned') is True
    all_pickups = sorted(tools + ([prep['fluidInput']['id']] if body_fluid else []))
    waiting = case in (WAITING_CASE, OUTPUT_BAG_WAITING_CASE, FLUID_WAITING_CASE, PLACED_WAITING_CASE, BATCH_WAITING_CASE, ALL_WAITING_CASE)
    pickup_id = proof.get('pickupId') if type(proof) is dict else None
    picked = [] if waiting else tools if case == ALL_LATER_PICKUP_CASE else [pickup_id] if pickup else all_pickups
    expected = dict(requested=COUNTS[case], actions=0, progressIds=[], callbackClass='NC_CraftActionPanel',
                    callbacksUnchanged=True, callbackSafe=True, nativeDuration=150, localDeferrals=0,
                    sharedPerformCount=0, sharedCompleteCount=0, ownerIdle=True, remaining=0,
                    pickupIds=tools if body_fluid else picked, returnIds=[], returnsBeforeRead=False,
                    stock=dict(p4Absent=True, progressive=True, direct=False, all=all_preparation, returnWorker=False),
                    materialIds=prep['materials'], consumed=0, outputs=0, outputIds=[],
                    bookId=prep['book'], tailRead=True, tailProgress=True, tokenCancelled=True,
                    materialStates=[dict(meta, state='surviving') for meta in prep['materialMeta']],
                    sparePlanks=prep['sparePlanks'], playerId=prep['playerId'],
                    interrupted=True, outcomeTrace=[], status='passed', reason=None)
    if waiting:
        expected['returnsBeforeRead'] = True
    if case == BODY_ROUTED_CASE and selection['kind'] == 'mp':
        # The guarded stop retires through one native-owned continuation after the receipt.
        expected.update(tokenCancelled=False, localDeferrals=1)
    if body:
        expected.update(actions=1, progressIds=[1])
        if completed_winner:
            expected.update(consumed=1, outputs=1, outputIds=row.get('outputIds'),
                materialStates=[dict(meta,state='spent') for meta in prep['materialMeta']])
            if body_returned:
                expected.update(toolsReturned=2,returnIds=tools,stock=dict(p4Absent=True,progressive=True,direct=False,all=False,returnWorker=True))
            if row.get('sharedPerformCount') in (0, 1): expected['sharedPerformCount']=row['sharedPerformCount']
            if not craft._ids(row.get('outputIds'),1) or not craft._ids(prep['materials']+prep['bags']+all_pickups+[prep['book']]+prep['baselineOutputIds']+(row.get('outputIds')or [])):
                issues.append('Neat completed fluid body output is not one fresh native item')
        del expected['outcomeTrace']
    if not craft._matches(row, expected):
        issues.append('Neat preparation cancellation changed paid effects, owner state or independent reader')
    keys = _receipt_keys(case)
    if (set(receipt) != keys | {'case'} or receipt.get('case') != case
            or not craft._matches(row, {key: receipt.get(key) for key in keys})):
        issues.append('Neat preparation authority differs from client')
    resources = [dict(meta, sourceCount=int(case != ALL_PICKUP_CASE and meta['id'] not in picked),
                      rootCount=int(case == ALL_PICKUP_CASE or meta['id'] in picked)) for meta in prep['toolMeta']]
    if case == PLACED_WAITING_CASE:
        resources[0] = dict(prep['toolMeta'][0], sourceCount=0, rootCount=0, worldCount=1)
    if body_returned: resources=[dict(meta,sourceCount=1,rootCount=0)for meta in prep['toolMeta']]
    if not craft._matches(row, dict(resources=resources, toolsReturned=2 if body_returned else 0 if case in (ALL_PICKUP_CASE, ALL_LATER_PICKUP_CASE) else 2 if waiting else 1 if pickup else 0)):
        issues.append('Neat preparation exact unchanged tool endpoint differs')
    if all_preparation:
        issues.extend(_all_preparation(proof, prep))
    if waiting:
        base_proof = {key: value for key, value in proof.items() if key != 'all'} if all_preparation and type(proof) is dict else proof
        fluid = prep.get('fluidInput') if case in FLUID_INPUT_CASES else None
        expected_fluid = dict(fluid, sourceCount=1, rootCount=0, totalCount=1) if fluid is not None else None
        if fluid is not None and (not craft._same(row.get('fluidInput'), expected_fluid)
                                  or not craft._same(row.get('fluidClient'), expected_fluid)):
            issues.append('Neat waiting fluid exact contents or client/authority source differs')
        if case == PLACED_WAITING_CASE:
            issues.extend(_waiting_placement(row, prep))
            base_proof = {key: value for key, value in proof.items() if key != 'placedTool'} if type(proof) is dict else proof
        issues.extend(_waiting_proof(base_proof, sorted(tools + ([fluid['id']] if fluid is not None else [])),
                                     case in (BATCH_WAITING_CASE, ALL_WAITING_CASE),
                                     prep['bags'][0] if case == OUTPUT_BAG_WAITING_CASE else None, expected_fluid,
                                     placed_tool=case == PLACED_WAITING_CASE))
        return issues, None
    if body:
        body_proof = proof
        if case == BODY_ROUTED_CASE and type(proof) is dict:
            body_proof = {key: value for key, value in proof.items() if key != 'routedStop'}
            route = prep['outputRouting']
            endpoint = dict(mode='ground', destination=route, outputs=[])
            client = dict(routerSourceBound=True, routerUnchanged=True, selectionRetained=True,
                          captureAbsent=True, pendingAbsent=True, sameTile=True, walkingStarts=0,
                          endpoint=endpoint, transfers=[])
            if (not craft._same(proof.get('routedStop'), dict(captureOwned=True,
                                mode='stop-routed-craft' if selection['kind'] == 'mp' else 'active'))
                    or not craft._same(row.get('outputRouting'), endpoint)
                    or not craft._same(row.get('outputRoutingClient'), client)):
                issues.append('Neat unpaid routed body did not retire the original router without delivery')
        issues.extend(_body_proof(prep, body_proof, all_pickups))
        if body_fluid:
            fluid=dict(prep['fluidInput'],sourceCount=0,rootCount=1,totalCount=1)
            after=dict(fluid,amount=fluid['amount']-(.1 if completed_winner else 0),sourceCount=int(body_returned),rootCount=int(not body_returned))
            expected_fluid=dict(selectedId=fluid['id'],fixedDose=.10000000149011612,kept=True,itemCount=1,applyOnTick=False,
                before=fluid,after=after,terminal=body_outcome,returned=body_returned)
            if (body_outcome not in ('canceled','completed') or body_outcome=='completed'and not completed_winner
                    or not craft._same(proof.get('fluidInput'),expected_fluid)
                    or not craft._same(row.get('fluidInput'),after)or not craft._same(row.get('fluidClient'),after)
                    or row.get('bodyOutcome')!=body_outcome or row.get('bodyReturned')is not body_returned):
                issues.append('Neat fluid body carrier, exact dose or authoritative terminal differs')
        issues.extend(_failure(selection, case, row, prep, body_outcome if body_fluid else 'canceled'))
        return issues, None
    if pickup and case == ALL_WORLD_PICKUP_CASE:
        issues.extend(_world_pickup_proof(selection, row, prep, proof))
        expected_sources = [dict(spec, sourceCount=int(i == 1), rootCount=int(i == 0), totalCount=1,
                                 direct=True, adjacent=True, unlocked=True, reachable=True)
                            for i, spec in enumerate(prep['worldSources'])]
        if not craft._same(row.get('worldSources'), expected_sources):
            issues.append('Neat ALL exact world source or settled/pending endpoint differs')
        return issues, None
    if pickup:
        if type(proof) is not dict:
            return issues + ['Neat pickup cancellation evidence missing'], None
        extra_fields = {'all', 'operationClick', 'singleton', 'readyBarrier', 'nativeContinued', 'waitRetired', 'sourceWorn', 'sourceHeld', 'firstPickup'} if all_preparation else set()
        if case == OUTPUT_BAG_PICKUP_CASE:
            extra_fields |= {'outputBag', 'outputBagAfter'}
            bag = dict(id=prep['bags'][0], kind='Base.Bag_Schoolbag', worn=True,
                       selectionRetained=True, captureAbsent=True, pendingAbsent=True, outputsAbsent=True)
            endpoint = dict(id=prep['bags'][0], kind='Base.Bag_Schoolbag', worn=True,
                            sourceToolId=prep['toolMeta'][0]['id'], outputs=[])
            if (not craft._same(row.get('outputBag'), endpoint)
                    or not craft._matches(proof, dict(outputBag=bag, outputBagAfter=bag))):
                issues.append('Neat pickup cancellation changed output selection or created router work')
        if case == FLUID_PICKUP_CASE:
            extra_fields.add('fluidInput')
            fluid = dict(prep['fluidInput'], sourceCount=1, rootCount=0, totalCount=1)
            recipe = dict(nestedFluid=True, amount=.10000000149011612, selectedId=prep['fluidInput']['id'])
            if (not craft._same(row.get('fluidInput'), fluid) or not craft._same(row.get('fluidClient'), fluid)
                    or not craft._same(proof.get('fluidInput'), dict(before=fluid, after=fluid, recipe=recipe))):
                issues.append('Neat pickup cancellation changed the unpaid exact fluid dose or carrier')
        base_proof = {key: value for key, value in proof.items() if key not in extra_fields} if extra_fields and type(proof) is dict else proof
        if extra_fields and (type(proof) is not dict or set(proof) != set(base_proof) | extra_fields):
            issues.append('Neat pickup cancellation ancillary proof fields differ')
        issues.extend(_pickup_proof(selection, row, prep, base_proof, tools))
        if case in (ALL_PICKUP_CASE, ALL_LATER_PICKUP_CASE):
            extra = {'all', 'operationClick', 'singleton', 'readyBarrier', 'nativeContinued', 'waitRetired', 'sourceWorn'}
            expected = dict(operationClick=_operation_click(), singleton=True, readyBarrier=True,
                            nativeContinued=True, waitRetired=True, sourceWorn=case == ALL_PICKUP_CASE)
            if case == ALL_LATER_PICKUP_CASE:
                extra |= {'sourceHeld', 'firstPickup'}
                expected['sourceHeld'] = True
                issues.extend(_first_pickup_proof(selection, prep, proof))
            if (not craft._matches(proof, expected) or set(proof) != set(base_proof) | extra):
                issues.append('Neat ALL pickup did not retain the singleton original transfer and retire its ready barrier through the UI')
        return issues, None
    fields = {'groupToken', 'pickupTokens', 'waitToken', 'tailToken', 'completedPickupIds',
              'waitCurrent', 'waitType', 'bodyAbsent', 'cancelAllowed', 'panelCleared'}
    if (type(proof) is not dict or set(proof) != fields
            or not craft._matches(proof, dict(completedPickupIds=tools, waitType='NC_InputTransferWait',
                                              bodyAbsent=True, cancelAllowed=True, panelCleared=True))
            or type(proof.get('waitCurrent')) is not bool
            or type(proof.get('groupToken')) is not str or not proof['groupToken']
            or proof.get('waitToken') != proof.get('groupToken')
            or type(proof.get('tailToken')) is not str or not proof['tailToken']
            or proof['tailToken'] == proof['groupToken']
            or proof.get('pickupTokens') != [dict(id=identity, token=proof['groupToken']) for identity in tools]):
        issues.append('Neat real preparation wait/group cancellation proof differs')
    return issues, None


def _all_preparation(proof, prep):
    all_proof = proof.get('all') if type(proof) is dict else None
    expected = dict(allButtonNative=True, selectedTypeCount=1, compatibleCount=3,
                    initialMaterial=prep['materials'][0], preferredType='Base.Plank',
                    queuedCrafts=0, allocatedCrafts=0, thirdAbsent=True, originalTail=True,
                    tailStarts=1, tailFinish=1, tailSucceeded=True)
    if type(all_proof) is not dict or not craft._same(all_proof, expected):
        return ['Neat ALL preparation native toggle, zero craft allocation or original reader lifecycle differs']
    return []


def _operation_click(header=True):
    return dict(source='ActionQueuePanel.operation', header=header, pressCaptured=True, releaseAccepted=True)


def _batch_after_case(selection, row, prep, receipt, case=BATCH_AFTER_CASE):
    later = case in BATCH_LATER_CASES
    completed = 2 if later else 1
    if not _prepared_valid(prep, case):
        return ['Neat batch cancellation preparation differs'], None
    issues = []
    tools = sorted(meta['id'] for meta in prep['toolMeta'])
    proof = row.get('preparation')
    batch = proof.get('batch') if type(proof) is dict else None
    first = batch.get('activeMaterial' if later else 'firstMaterial') if type(batch) is dict else None
    if (type(first) is not int or first not in prep['materials'] or type(batch) is not dict
            or set(batch) != {'activeMaterial' if later else 'firstMaterial', 'inputIds', 'progress', 'nativeContinued', 'performFinish',
                              'completeFinish', 'succeeded', 'tailPending', 'canonicalInputsAtRoot', 'outputMode', 'operationClick'}
                              | ({'iteration', 'sameOperation', 'readerEnqueuedWhileSecondCurrent', 'previous'} if later else set())
                              | ({'all'} if case == BATCH_ALL_CASE else set())):
        return ['Neat batch first applied input proof differs'], None
    if (not craft._matches(batch, dict(inputIds=sorted([first] + tools), nativeContinued=True,
                                       performFinish=1, completeFinish=int(selection['kind'] == 'sp'),
                                       succeeded=True, tailPending=True, canonicalInputsAtRoot=True, outputMode='inventory',
                                       operationClick=_operation_click(header=False)))
            or not _number(batch.get('progress')) or not 0 < batch['progress'] <= .25
            or not craft._same(row.get('interruptionProgress'), batch.get('progress'))):
        issues.append('Neat batch active native iteration was stopped, replaced or replayed')
    spent = [first]
    if later:
        previous = batch.get('previous')
        if (type(previous) is not dict or set(previous) != {'material', 'inputIds', 'progress', 'performFinish',
                                                         'completeFinish', 'succeeded', 'consumedBeforeCancel', 'outputId'}
                or type(previous.get('material')) is not int or previous['material'] not in prep['materials']
                or previous['material'] == first or type(previous.get('outputId')) is not int):
            return ['Neat later batch first native payment proof differs'], None
        spent.append(previous['material'])
        if (not craft._matches(batch, dict(iteration=2, sameOperation=True, readerEnqueuedWhileSecondCurrent=True))
                or not craft._matches(previous, dict(inputIds=sorted([previous['material']] + tools),
                                                      performFinish=1, completeFinish=int(selection['kind'] == 'sp'),
                                                      succeeded=True, consumedBeforeCancel=True))
                or not _number(previous.get('progress')) or not 0 < previous['progress'] <= .25
                or not craft._ids(row.get('outputIds'), completed)
                or previous['outputId'] not in row['outputIds']):
            issues.append('Neat later batch lost the completed first iteration or independent tail admission')
    if case == BATCH_ALL_CASE:
        all_proof = batch.get('all')
        unused = [identity for identity in prep['materials'] if identity not in spent]
        expected_all = dict(allButtonNative=True, selectedTypeCount=1, compatibleCount=3,
                            initialMaterial=prep['materials'][0], preferredType='Base.Plank',
                            selectedRemaining=0, activeType='Base.TreeBranch2',
                            unusedMaterial=unused[0] if len(unused) == 1 else None,
                            queuedCrafts=2, allocatedCrafts=2, thirdAbsent=True, originalTail=True,
                            tailStarts=1, tailFinish=1, tailSucceeded=True)
        if (type(all_proof) is not dict or set(all_proof) != set(expected_all)
                or not craft._matches(all_proof, expected_all)
                or previous['material'] != prep['materials'][0] or first not in prep['materials'][1:]):
            issues.append('Neat ALL native toggle, exhausted preferred type fallback, third allocation or original reader differs')
    # The prepared wait and native body retain the same admitted operation.
    body_proof = dict(proof)
    body_proof.pop('batch', None)
    body_proof.update(bodyInputIds=batch['inputIds'], canonicalInputsAtRoot=batch.get('canonicalInputsAtRoot'))
    issues.extend(_body_proof(prep, body_proof, tools, input_ids=sorted([first] + tools)))
    if case == BODY_FLUID_CASE and terminal == 'completed': spent=prep['materials']
    states = [dict(meta, state='spent' if meta['id'] in spent else 'surviving') for meta in prep['materialMeta']]
    expected = dict(requested=COUNTS[case], actions=completed, progressIds=list(range(1, completed + 1)), callbacksUnchanged=True, callbackSafe=True,
                    callbackClass='NC_CraftActionPanel', nativeDuration=150, localDeferrals=0,
                    sharedPerformCount=completed, sharedCompleteCount=completed * int(selection['kind'] == 'sp'),
                    ownerIdle=True, remaining=0, pickupIds=tools, returnIds=tools, returnsBeforeRead=False,
                    stock=dict(p4Absent=True, progressive=True, direct=False, all=case == BATCH_ALL_CASE, returnWorker=True),
                    materialIds=prep['materials'], consumed=completed, outputs=completed, materialStates=states,
                    sparePlanks=prep['sparePlanks'], resources=[dict(meta, sourceCount=1, rootCount=0) for meta in prep['toolMeta']],
                    toolsReturned=2, bookId=prep['book'], tailRead=True, tailProgress=True,
                    tokenCancelled=False, playerId=prep['playerId'], interrupted=True, status='passed', reason=None)
    if not craft._matches(row, expected):
        issues.append('Neat batch cancellation changed exact payment, stock returns or independent reader')
    keys = _receipt_keys(case)
    if set(receipt) != keys | {'case'} or receipt.get('case') != case or not craft._matches(row, {k: receipt.get(k) for k in keys}):
        issues.append('Neat batch cancellation authority differs from client')
    output = row.get('outputIds')
    if (not craft._ids(output, completed) or not craft._ids(prep['materials'] + prep['bags'] + tools + [prep['book']]
            + prep['baselineOutputIds'] + [meta['id'] for meta in prep['sparePlanks']] + (output or []))):
        issues.append('Neat batch cancellation outputs are not new exact identities')
    issues.extend(_failure(selection, case, row, prep))
    return issues, None


def _waiting_placement(row, prep):
    spec = prep['placement']
    proof = row.get('preparation')
    observed = proof.get('placedTool') if type(proof) is dict else None
    if type(observed) is not dict or set(observed) != {'before', 'after'}:
        return ['Neat waiting placed tool observations at the operation click differ']
    for snapshot in (observed['before'], observed['after'], row.get('placement'), row.get('placementClient')):
        if (type(snapshot) is not dict or set(snapshot) != {'id', 'pose', 'rootAbsent', 'worldCount'}
                or not craft._matches(snapshot, dict(id=spec['id'], rootAbsent=True, worldCount=1))
                or not _pose_matches(snapshot.get('pose'), spec['pose'])):
            return ['Neat waiting placed tool exact identity, pose or client/authority endpoint differs']
    return []


def _waiting_proof(proof, tools, batch=False, output_bag=None, fluid_input=None, placed_tool=False):
    fields = {'groupToken', 'waitToken', 'tailToken', 'completedPickupIds', 'pendingMembers',
              'readerCurrent', 'readerStarted', 'readerProgress', 'bodyAbsent', 'cancelAllowed', 'panelCleared', 'outputMode'}
    if output_bag is not None:
        fields.add('outputBag')
        expected = dict(id=output_bag, kind='Base.Bag_Schoolbag', worn=True,
                        captureAbsent=True, pendingAbsent=True, selectionRetained=True)
        if not craft._same(proof.get('outputBag') if type(proof) is dict else None, expected):
            return ['Neat waiting output bag or unallocated router state differs']
    if fluid_input is not None:
        fields.add('fluidInput')
        observed = proof.get('fluidInput') if type(proof) is dict else None
        recipe = observed.get('recipe') if type(observed) is dict else None
        if (type(observed) is not dict or set(observed) != {'before', 'after', 'recipe'}
                or not craft._same(observed.get('before'), fluid_input)
                or not craft._same(observed.get('after'), fluid_input)
                or type(recipe) is not dict or set(recipe) != {'nestedFluid', 'amount', 'selectedId'}
                or not craft._matches(recipe, dict(nestedFluid=True, selectedId=fluid_input['id']))
                or not _number(recipe.get('amount')) or abs(recipe['amount'] - .1) > .00001):
            return ['Neat waiting fluid changed before or after the operation click']
    if batch or output_bag is not None or fluid_input is not None or placed_tool:
        fields.add('operationClick')
        if not craft._same(proof.get('operationClick') if type(proof) is dict else None, _operation_click()):
            return ['Neat batch waiting cancellation bypassed the whole-operation UI']
    if (type(proof) is not dict or set(proof) != fields
            or not craft._matches(proof, dict(completedPickupIds=[], readerCurrent=True, readerStarted=True,
                                              bodyAbsent=True, cancelAllowed=True, panelCleared=True, outputMode='bag' if output_bag is not None else 'inventory'))
            or not _number(proof.get('readerProgress')) or not 0 < proof['readerProgress'] < 1
            or type(proof.get('groupToken')) is not str or not proof['groupToken']
            or proof.get('waitToken') != proof['groupToken']
            or type(proof.get('tailToken')) is not str or not proof['tailToken']
            or proof['tailToken'] == proof['groupToken']):
        return ['Neat waiting cancellation did not preserve the already started independent reader']
    return _pending_members(proof['pendingMembers'], proof['groupToken'], tools)


def _pending_members(members, token, tools, numbered=False):
    if type(members) is not list or not members:
        return ['Neat exact unallocated preparation members missing']
    transfers, wait_seen, approach = [], False, False
    for index, member in enumerate(members, 1):
        if (type(member) is not dict
                or not craft._matches(member, dict(token=token, allocated=False, started=False))
                or numbered and (type(member.get('member')) is not int or member['member'] != index)
                or wait_seen):
            return ['Neat waiting preparation contains allocated, started or foreign members']
        kind = member.get('kind')
        fields = {'kind', 'token', 'allocated', 'started'} | ({'member'} if numbered else set())
        if kind == 'ISInventoryTransferAction':
            if set(member) != fields | {'id'} or type(member['id']) is not int:
                return ['Neat waiting pickup identity differs']
            transfers.append(member['id']); approach = False
        elif kind == 'ISQueueActionsAction':
            if set(member) != fields or approach:
                return ['Neat waiting approach is not followed by its pickup']
            approach = True
        elif kind == 'NC_InputTransferWait':
            if set(member) != fields or approach:
                return ['Neat waiting barrier/approach order differs']
            wait_seen = True
        else:
            return ['Neat waiting preparation contains an unexpected native action']
    if sorted(transfers) != tools or not wait_seen or approach:
        return ['Neat waiting exact pickups/barrier differ']
    return []


def _body_proof(prep, proof, tools, input_ids=None):
    fields = {'groupToken', 'pickupTokens', 'waitToken', 'tailToken', 'completedPickupIds',
              'waitCurrent', 'waitType', 'bodyAbsent', 'cancelAllowed', 'panelCleared',
              'bodyToken', 'bodyInputIds', 'canonicalInputsAtRoot'}
    if (type(proof) is not dict or not fields <= proof.keys()
            or not craft._matches(proof, dict(completedPickupIds=tools, waitType='NC_InputTransferWait',
                                              bodyAbsent=True, cancelAllowed=True, panelCleared=True,
                                              bodyInputIds=sorted(prep['materials'] + tools) if input_ids is None else input_ids, canonicalInputsAtRoot=True))
            or type(proof.get('waitCurrent')) is not bool
            or type(proof.get('groupToken')) is not str or not proof['groupToken']
            or proof.get('waitToken') != proof['groupToken'] or proof.get('bodyToken') != proof['groupToken']
            or type(proof.get('tailToken')) is not str or not proof['tailToken']
            or proof['tailToken'] == proof['groupToken']
            or proof.get('pickupTokens') != [dict(id=identity, token=proof['groupToken']) for identity in tools]):
        return ['Neat active cancellation did not clear the exact started group and retain its canonical inputs']
    return []


def _world_sources(sources, tools):
    fields = {'x', 'y', 'z', 'index', 'slot', 'kind', 'id'}
    return (type(sources) is list and len(sources) == 2
            and type(tools) is list and len(tools) == 2
            and all(type(spec) is dict and set(spec) == fields
                    and all(type(spec.get(key)) is int for key in fields - {'kind'})
                    and spec['index'] >= 0 and spec['slot'] == 0 and spec['kind'] == 'shelf'
                    and type(meta) is dict and spec['id'] == meta.get('id')
                    for spec, meta in zip(sources, tools))
            and sources[0]['z'] == sources[1]['z']
            and abs(sources[0]['x'] - sources[1]['x']) <= 2
            and abs(sources[0]['y'] - sources[1]['y']) <= 2
            and any(sources[0][key] != sources[1][key] for key in ('x', 'y', 'index')))


def _world_pickup_proof(selection, row, prep, proof):
    fields = {'groupToken', 'pickupTokens', 'waitToken', 'tailToken', 'completedPickupIds', 'pickupId',
              'sourceWorld', 'pendingWorld', 'pendingPickupId', 'physicallyUnpaid', 'bodyAbsent', 'cancelAllowed',
              'panelCleared', 'transactionAtCancel', 'nativeTrace', 'singleton', 'readyBarrier', 'distinctTransfers',
              'approachCounts', 'walkingStarts', 'pendingStarts', 'pendingUnallocated', 'sourceWorldFixed', 'all',
              'operationClick', 'nativeContinued', 'pendingRetainedAtClick', 'pendingRemoved', 'waitRetired',
              'distinctApproaches', 'approachStarts', 'approachFinishes', 'pendingApproachUnallocated', 'pendingApproachRemoved'}
    if type(proof) is not dict or set(proof) != fields:
        return ['Neat ALL world pickup proof fields differ']
    first, second = [meta['id'] for meta in prep['toolMeta']]
    expected = dict(pickupId=first, pendingPickupId=second, completedPickupIds=[first],
                    sourceWorld=prep['worldSources'][0], pendingWorld=prep['worldSources'][1],
                    physicallyUnpaid=True, bodyAbsent=True, cancelAllowed=True, panelCleared=True,
                    singleton=True, readyBarrier=True, distinctTransfers=True, approachCounts=[1, 1],
                    distinctApproaches=True, approachStarts=[1, 0], approachFinishes=[1, 0],
                    pendingApproachUnallocated=True, pendingApproachRemoved=True,
                    walkingStarts=0, pendingStarts=0, pendingUnallocated=True, sourceWorldFixed=True,
                    operationClick=_operation_click(), nativeContinued=True, pendingRetainedAtClick=True,
                    pendingRemoved=True, waitRetired=True)
    progress = row.get('interruptionProgress')
    token = proof.get('groupToken')
    if (not craft._matches(proof, expected) or not _number(progress) or not 0 < progress < 1
            or type(token) is not str or not token or proof.get('waitToken') != token
            or type(proof.get('tailToken')) is not str or not proof['tailToken'] or proof['tailToken'] == token
            or proof.get('pickupTokens') != [dict(id=first, token=token)]):
        return ['Neat ALL first world transfer, untouched pending pickup or original queue ownership differs']
    return _pickup_trace(selection, proof['nativeTrace'], proof['transactionAtCancel'])


def _pickup_proof(selection, row, prep, proof, tools):
    fields = {'groupToken', 'pickupTokens', 'waitToken', 'tailToken', 'completedPickupIds', 'pickupId',
              'sourceBag', 'physicallyUnpaid', 'bodyAbsent', 'cancelAllowed', 'panelCleared',
              'transactionAtCancel', 'nativeTrace'}
    ingredient = prep['case'] == ALL_PICKUP_CASE
    later = prep['case'] == ALL_LATER_PICKUP_CASE
    completed = tools if later else [proof.get('pickupId')] if type(proof) is dict else []
    identities = [prep['toolMeta'][1]['id']] if later else [prep['materials'][0]] if ingredient else tools
    if type(proof) is not dict or set(proof) != fields or proof.get('pickupId') not in identities:
        return ['Neat first active pickup proof identity differs']
    identity = proof['pickupId']
    source_bag = prep['materialSource']['bag'] if ingredient else prep['bags'][next(i for i, meta in enumerate(prep['toolMeta']) if meta['id'] == identity)]
    progress = row.get('interruptionProgress')
    if (not craft._matches(proof, dict(completedPickupIds=completed, sourceBag=source_bag, physicallyUnpaid=True,
                                       bodyAbsent=True, cancelAllowed=True, panelCleared=True))
            or not _number(progress) or not 0 < progress < 1
            or type(proof.get('groupToken')) is not str or not proof['groupToken']
            or proof.get('waitToken') != proof['groupToken']
            or type(proof.get('tailToken')) is not str or not proof['tailToken']
            or proof['tailToken'] == proof['groupToken']
            or proof.get('pickupTokens') != [dict(id=i, token=proof['groupToken']) for i in completed]):
        return ['Neat active unpaid pickup/group cancellation proof differs']
    return _pickup_trace(selection, proof['nativeTrace'], proof['transactionAtCancel'])


def _first_pickup_proof(selection, prep, proof):
    first = proof.get('firstPickup') if type(proof) is dict else None
    fields = {'id', 'sourceBag', 'starts', 'nativeTrace', 'token', 'settledBeforeCancel', 'sourceWorn'}
    if (type(first) is not dict or set(first) != fields
            or not craft._matches(first, dict(id=prep['toolMeta'][0]['id'], sourceBag=prep['bags'][0], starts=1,
                                              token=proof['groupToken'], settledBeforeCancel=True, sourceWorn=True))):
        return ['Neat ALL first exact native pickup did not settle before the second edit']
    trace = first['nativeTrace']
    transaction = trace[0].get('transaction') if type(trace) is list and trace and type(trace[0]) is dict else None
    return _pickup_trace(selection, trace, transaction)


def _pickup_trace(selection, trace, transaction):
    if (type(transaction) is not int or (transaction == 0 if selection['kind'] == 'mp' else transaction != 0)
            or type(trace) is not list or len(trace) != 2):
        return ['Neat natural pickup completion lifecycle missing']
    begin, finish = trace
    if (type(begin) is not dict or set(begin) != {'stage', 'transaction', 'done', 'rejected', 'inRoot'}
            or type(finish) is not dict or set(finish) != set(begin) | {'succeeded'}
            or not craft._matches(begin, dict(stage='begin', transaction=transaction,
                                              done=selection['kind'] == 'mp', rejected=False))
            or type(begin.get('inRoot')) is not bool
            or not craft._matches(finish, dict(stage='finish', transaction=0, done=False, rejected=False,
                                               inRoot=True, succeeded=True))):
        return ['Neat paid pickup did not finish through its unchanged native transaction/perform']
    return []


def _failure(selection, case, row, prep, terminal='canceled'):
    issues = []
    progress = row.get('interruptionProgress')
    if (not craft._matches(row, {'interrupted': True, 'playerId': prep['playerId']})
            or type(progress) not in (int, float) or not math.isfinite(progress) or not 0 < progress <= .25
            or type(row.get('tailProgress')) is not bool or row.get('tailRead') is not row.get('tailProgress')
            or (prep['playerId'] < 0 if selection['kind'] == 'mp' else prep['playerId'] != 0)):
        issues.append('Craft UI intervention/reader/actor proof differs: ' + case)
    batch = row.get('preparation', {}).get('batch', {}) if case in BATCH_AFTER_CASES else {}
    spent = ([batch.get('activeMaterial'), batch.get('previous', {}).get('material')] if case in BATCH_LATER_CASES else
             [batch.get('firstMaterial')] if case == BATCH_AFTER_CASE else [])
    if case == BODY_FLUID_CASE and terminal == 'completed': spent=prep['materials']
    states = [dict(meta, state='spent' if meta['id'] in spent else
                   'removed' if case in POOL_CASES else 'surviving') for meta in prep['materialMeta']]
    if (not craft._matches(row, dict(materialStates=states, sparePlanks=prep['sparePlanks']))
            or type(row.get('tokenCancelled')) is not bool
            or selection['mode'] == 'toolkit' and row['tokenCancelled'] is not (case not in BATCH_AFTER_CASES
                and (case != BODY_ROUTED_CASE or selection['kind'] != 'mp'))):
        issues.append('Craft UI exact surviving material evidence differs: ' + case)
    trace = row.get('outcomeTrace')
    if selection['kind'] == 'sp':
        if not craft._same(trace, []):
            issues.append('SP craft UI cannot claim remote native State receipts: ' + case)
    elif type(trace) is not list or len(trace) != (4 if case in BATCH_LATER_CASES else 2):
        issues.append('Craft UI native State lifecycle missing/duplicated: ' + case)
    else:
        for entry, state in zip(trace, ('started', 'completed' if case in POOL_CASES or case in BATCH_AFTER_CASES else terminal)
                                * (2 if case in BATCH_LATER_CASES else 1)):
            if (type(entry) is not dict or set(entry) != craft.STATE_KEYS
                    or not craft._matches(entry, dict(protocol=1, player=prep['playerId'], kind='ISHandcraftAction', state=state))
                    or type(entry.get('transaction')) is not int or not -128 <= entry['transaction'] <= 127
                    or entry['transaction'] == 0 or type(entry.get('token')) is not str
                    or not re.fullmatch(r'[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}', entry['token'])):
                issues.append('Craft UI native State identity/order differs: ' + case)
        for start in range(0, len(trace), 2):
            if (all(type(entry) is dict for entry in trace[start:start + 2])
                    and any(not craft._same(trace[start].get(key), trace[start + 1].get(key)) for key in craft.STATE_KEYS - {'state'})):
                issues.append('Craft UI terminal State does not match its started transaction/token: ' + case)
        if case in BATCH_LATER_CASES and all(type(entry) is dict for entry in trace) and trace[0].get('token') == trace[2].get('token'):
            issues.append('Neat later batch native State identities were replayed')
    return issues


def _pool(selection, case, row, prep, removal):
    issues = []
    if (not craft._same(row.get('manualMaterialIds'), [sorted(prep['materials'])] * 2)
            or not craft._same(row.get('manualMaterialIdsAfterRemoval'), [sorted(prep['materials'])] * 2)
            or not craft._same(row.get('poolPhaseProof'), dict(secondAllocatedAtRequest=False,
                              secondAllocatedAtRemoval=False, observedBeforeSecondAllocation=True))):
        issues.append('Craft UI exact shared-pool prestart removal proof differs: ' + case)
    if (set(removal) != {'case', 'removedMaterials', 'introducedSpare'}
            or not craft._matches(removal, dict(case=case, removedMaterials=prep['materialMeta']))
            or not craft._matches(row, dict(spentMaterials=[], survivingMaterials=[], removedMaterials=prep['materialMeta']))):
        issues.append('Craft UI exact removed pool is not independently accounted: ' + case)
    spare = removal.get('introducedSpare')
    if (not _metadata(spare) or not craft._same(row.get('introducedSpare'), spare)
            or not craft._ids(prep['materials'] + prep['bags'] + [meta['id'] for meta in prep['toolMeta']]
                              + [prep['book']] + prep['baselineOutputIds']
                              + [meta['id'] for meta in prep['sparePlanks']]
                              + ([spare['id']] if _metadata(spare) else []) + (row.get('outputIds') or []))):
        issues.append('Craft UI introduced spare is missing, changed or overlaps another identity: ' + case)
    progress, counts = row.get('progressIds'), row.get('outputPlankCounts')
    if (type(row.get('outputs')) is not int or row['outputs'] < 0
            or type(counts) is not list or len(counts) != row['outputs']
            or any(type(count) is not int or count < 0 for count in counts)
            or type(row.get('secondAllocated')) is not bool or type(row.get('secondStarted')) is not bool
            or row.get('secondStarted') is True and row.get('secondAllocated') is not True
            or not craft._ids(progress) or progress not in ([1], [1, 2])
            or progress == [1, 2] and row.get('secondStarted') is not True):
        issues.append('Craft UI actual retained-input/second-action telemetry differs: ' + case)
    if selection['mode'] == 'toolkit' and not craft._matches(row, dict(outputs=1, outputPlankCounts=[1],
                                                                    secondAllocated=False, secondStarted=False)):
        issues.append('Craft UI toolkit did not preserve exactly the first retained-input effect: ' + case)
    return issues


def _outcomes(text):
    return [json.loads(match.group(1)) for match in re.finditer(r'\[CRAFT_UI_TEST\] OUTCOME (.*)', text)]


def _keep_picker_valid(row, prep, case):
    if case not in NEAT_KEEP_PICKER_ITERATIONS or not _prepared_valid(prep, case):
        return False
    tool = prep['toolMeta'][0]
    return craft._same(row.get('keepPicker'), dict(
        callback='NC_InputSwitch_Panel.onItemGroupDoubleClick', id=tool['id'], kind=tool['kind'],
        snapshotId=tool['id'], iterationIds=[tool['id']] * NEAT_KEEP_PICKER_ITERATIONS[case]))


def verify(root, selection, catalog):
    if any(case in JOINED_CASES for case in selection['cases']):
        validate(selection)
        return import_module('.craft_ui_sandwich', __package__).verify(root, selection, catalog)
    from ..report import events
    root, issues = Path(root), []
    logs = {}
    for role in ('client1', 'server') if selection['kind'] == 'mp' else ('client1',):
        try:
            logs[role] = (root / (role + '-launch.log')).read_text(errors='replace')
        except OSError as error:
            logs[role] = ''
            issues.append('Missing craft UI ' + role + ' log: ' + str(error))
    text, authority = logs['client1'], logs['server' if selection['kind'] == 'mp' else 'client1']
    records, raw = events(text), _authority(authority)
    cases, enabled = selection['cases'], selection['mode'] == 'toolkit'
    cancel_pending = selection.get('options', {}).get('cook_strict_cancel_pending') is True
    keep_picker = selection.get('options', {}).get('neat_keep_picker') is True
    results = [row for row in records if row['event'] == 'case']
    if not complete(selection, 'client1', text):
        issues.append('Missing or duplicate craft UI completion marker')
    if [row['event'] for row in records] != ['setup'] + ['case'] * len(cases) + ['complete']:
        issues.append('Missing, duplicated or reordered craft UI events')
    if any(not craft._matches(row, dict(suite='craft-ui', kind=selection['kind'], mode=selection['mode'], actor='client1'))
           for row in records):
        issues.append('Craft UI event context differs')
    if [row.get('id') for row in results] != cases:
        issues.append('Craft UI case selection or order differs')
    for event, expected in [('setup', dict(cases=cases, expected=len(cases), queueEnabled=enabled, nativeDurations=True)),
                            ('complete', dict(cases=cases, expected=len(cases), performed=len(cases),
                                              failed=sum(row.get('status') == 'failed' for row in results), skipped=0))]:
        rows = [row for row in records if row['event'] == event]
        if len(rows) != 1 or not craft._matches(rows[0], expected):
            issues.append('Craft UI ' + event + ' evidence differs')
    if [(marker, value.get('case')) for marker, value in raw] != [
            (marker, case) for case in cases for marker in
            (('PREPARED', 'REMOVED', 'VERIFIED') if case in POOL_CASES else ('PREPARED', 'VERIFIED'))]:
        issues.append('Missing, duplicated or reordered authoritative craft UI receipt')
    identities, output_ids, outcomes, failures = [], [], [], {}
    cleanup_ids = set()
    for case in cases:
        row = next((row for row in results if row.get('id') == case), {})
        prep = next((value for marker, value in raw if marker == 'PREPARED' and value.get('case') == case), {})
        receipt = next((value for marker, value in raw if marker == 'VERIFIED' and value.get('case') == case), {})
        removal = next((value for marker, value in raw if marker == 'REMOVED' and value.get('case') == case), {})
        case_issues, reason = _case(selection, case, row, prep, receipt, removal)
        issues.extend(case_issues)
        if keep_picker and not _keep_picker_valid(row, prep, case):
            issues.append('Neat Keep picker selection or iteration identity differs: ' + case)
        if reason and not enabled:
            failures[case] = reason
        if _prepared_valid(prep, case):
            if case in EVOLVED_CASES:
                retained = prep['baselineDishIds']
                owned = prep['bags'] + [prep['book'], prep['base']['id'], prep['ingredient']['id'], prep['spice']['id']]
                if case == STRICT_EVOLVED_CASE:
                    owned.append(prep['rival']['id'])
                    if cancel_pending:
                        owned.append(prep['blocker'])
            else:
                retained = [meta['id'] for meta in prep.get('sparePlanks', [])] + prep['baselineOutputIds']
                owned = prep['materials'] + prep['bags'] + [meta['id'] for meta in prep['toolMeta']] + [prep['book']]
                if case in (*ROUTED_OUTPUT_WAITING_CASES, BODY_ROUTED_CASE):
                    retained += prep['outputRouting']['floorBaseline']
                    if case == MOVE_SMART_OUTPUT_WAITING_CASE:
                        owned.append(prep['outputRouting']['seed'])
                if case == PENDING_NESTED_CARGO_CASE:
                    owned.append(prep['returnSources']['innerBag'])
                if case in FLUID_INPUT_CASES:
                    owned.append(prep['fluidInput']['id'])
                if case in MOVE_WAITING_CASES:
                    owned.append(prep['activeBook'])
                if case in BORROWED_READING_CASES:
                    owned.append(prep['shelf']['tail'])
                if case == NESTED_BAG_READING_CASE:
                    owned.append(prep['shelf']['bag'])
                if case == 'neat-placed-recovery':
                    owned.append(prep['placement']['ballast'])
            if cleanup_ids.intersection(retained):
                issues.append('Craft UI previous owned cleanup identity remains in preparation: ' + case)
            identities += owned
            if case not in EVOLVED_CASES:
                cleanup_ids.update(owned)
        if case in POOL_CASES and _metadata(removal.get('introducedSpare')):
            probe_id = removal['introducedSpare']['id']
            identities.append(probe_id)
            cleanup_ids.add(probe_id)
        if craft._ids(row.get('outputIds')):
            output_ids += row['outputIds']
            if case not in EVOLVED_CASES:
                cleanup_ids.update(row['outputIds'])
        outcomes.append(dict(actor='client1', case=case, outcome={key: row.get(key) for key in _receipt_keys(case, cancel_pending) | (EVOLVED_OBSERVATIONS if case in EVOLVED_CASES else set()) | (FAILURE_OBSERVATIONS if case in FAILURE_CASES else set()) | (POOL_OBSERVATIONS if case in POOL_CASES else set()) | {
            'requested', 'actions', 'progressIds', 'callbackClass', 'callbacksUnchanged', 'callbackSafe',
            'nativeDuration', 'localDeferrals', 'sharedPerformCount', 'sharedCompleteCount', 'ownerIdle',
            'remaining', 'pickupIds', 'returnIds', 'returnsBeforeRead', 'manualSelect', 'manualInputTypes', 'automaticToolIds',
            *({'cancelProof'} if cancel_pending else set()),
            *({'stock'} if selection.get('options', {}).get('neat_stock_returns') else set()),
            *({'keepPicker'} if keep_picker else set()),
            *({'preparation', 'tailProgress', 'tokenCancelled'} if case in PREPARATION_CASES else set()),
            *({'placementClient'} if case in (*PLACED_CASES, MOVE_PLACED_WAITING_CASE, PLACED_WAITING_CASE, PENDING_PLACED_KEEP_CASE, PENDING_PLACED_MOVE_CASE, *ACTIVE_PLACED_CASES) else set()),
            *({'keepReturn'} if case in KEEP_RETURN_CASES else set()),
            *({'activeReturnMove'} if case in ACTIVE_RETURN_MOVE_CASES else set()),
            *({'pendingReturns'} if case in PENDING_RETURN_CASES else set()),
            *({'outputBagClient'} if case == MOVE_OUTPUT_BAG_WAITING_CASE else set()),
            *({'outputRoutingClient'} if case in (*ROUTED_OUTPUT_WAITING_CASES, BODY_ROUTED_CASE) else set()),
            *({'inputReadyPickup'} if case in LATER_INPUT_READY_CASES else {'separatePickup'} if case == ALL_LATER_SEPARATE_PICKUP_CASE else {'mergedPickup'} if case in MERGED_PICKUP_CASES else set())}}))
    traces = [dict(case=row.get('id'), receipt=entry) for row in results if row.get('id') in FAILURE_CASES
              for entry in (row.get('outcomeTrace') if type(row.get('outcomeTrace')) is list else [])]
    if not craft._same(_outcomes(text), traces):
        issues.append('Craft UI raw native State receipts differ from case traces')
    placed_traces = [dict(case=row.get('id'), receipt=entry) for row in results
                     if row.get('id') in ACTIVE_PLACED_CASES
                     for proof in [row.get('activeReturnMove' if row.get('id') in ACTIVE_PLACED_MOVE_CASES else 'keepReturn')]
                     for entry in ((proof.get('outcomeTrace', []) + proof.get('redispatchStates', []))
                                   if type(proof) is dict and type(proof.get('outcomeTrace')) is list
                                   and type(proof.get('redispatchStates', [])) is list else [])]
    placed_raw = [json.loads(match.group(1)) for match in re.finditer(r'\[CRAFT_UI_TEST\] PLACED_OUTCOME (.*)', text)]
    if not craft._same(placed_raw, placed_traces):
        issues.append('Neat placed return raw native State receipts differ from case traces')
    tokens = [entry['receipt'].get('token') for entry in traces
              if type(entry['receipt']) is dict and entry['receipt'].get('state') == 'started']
    if any(type(token) is not str for token in tokens) or len(set(tokens)) != len(tokens):
        issues.append('Craft UI native started State token reused between cases')
    if not craft._ids(identities + output_ids):
        issues.append('Craft UI prepared/output identities overlap between cases')
    if '[QUEUE_TEST] FAIL ' in text or '[QUEUE_TEST] FAIL ' in authority:
        issues.append('Native craft UI fixture failed')
    for outcome in outcomes:
        reasons = issues + ([failures[outcome['case']]] if outcome['case'] in failures else [])
        outcome.update(status='failed' if reasons else 'passed', reason='; '.join(reasons))
    issues.extend(failures.values())
    return {'issues': issues, 'outcomes': outcomes, 'evidence': {'limits': [
        'Native context and batch callbacks are exercised through fixture-driven UI APIs; physical mouse input is not covered.',
        'Shared-pool loss records retained-cache output effects separately from physical removal; removed items are not reported as normally consumed.',
        ('Neat ALL cancels the exact current original input-ready local wait after every original late separate A/B/A or mixed A/A/A/B pickup settles. Native successful Host receipts, original action/payload allocations, exact root and fixed shelf IDs, prior output and independent reading are checked; the retained wait finishes naturally with no next craft or PutBack.'
         if any(case in cases for case in LATER_INPUT_READY_CASES) else
         'Neat ALL cancels its later stock iteration at the original merged Nails pair from shelf A after its TreeBranch prefix and prior craft output settle. The native operation header prunes only the deferred Screws group from that executor. The original separate Rope singleton from shelf B and local wait remain queued until native drain and retire without allocation. Exact client and authority shelf slots, prior output, original executor/Host transaction and independent reader are checked; no next craft or PutBack runs.'
         if ALL_LATER_MIXED_PICKUP_CASE in cases else
         'Neat ALL cancels its later stock iteration after the first separate TreeBranch pickup settles. The original active singleton Nails transfer and Host transaction finish unchanged; the deferred original Screws transfer from the other fixed reachable shelf never starts. The real operation header preserves the pending local wait and independent reader; client and authority confirm exact root/shelf identities and one prior output with no next craft or PutBack. This variant uses one Nails input per craft and separate A/B/A world sources; no merged payload is claimed.'
         if ALL_LATER_SEPARATE_PICKUP_CASE in cases else
         'Neat ALL cancels the later stock iteration at its original same-shelf multi-item Nails group, after its first craft output and later TreeBranch pickup settle. The native operation header retains the complete original Nails pair and executor/Host transaction while future Screws remain in the exact fixed reachable shelf slot. Stock loot UI discovers the source; the native continuation has no producer preparation scope, deferred approach or physical walking. Both authority and client confirm exact root/shelf identities, one prior output and the original reader; no next craft or PutBack is admitted.'
         if ALL_LATER_WORLD_PICKUP_CASE in cases else
         'Neat ALL input-ready cancellation observes every original later-iteration pickup group settle at root before the current one-tick native wait. The real operation header cancels its continuation, retaining that exact native barrier to finish without allocating a second craft or PutBack; client and authority confirm exact unspent pickup IDs, prior output and original independent reader.'
         if ALL_INPUT_READY_CASE in cases else
         'Neat ALL naturally merges heavy carried inputs during its second stock iteration. After the first internal group settles, the real operation header retains the current group and original executor/Host transaction while pruning the unsubmitted group. Exact authority endpoints preserve the first craft and independent reader; no next craft or PutBack is admitted.'
         if ALL_MERGED_PICKUP_CASE in cases else
         'Neat paid single craft leaves exact nested worn-bag Hammer and parked direct TruckBed Saw returns pending behind an independent reader. Virtual-row drags reverse, restore and reverse the same unsubmitted worker entries; both original native transfers complete once. Client and authority confirm exact ancestry, vehicle/part/container/square, accessible cargo, stationary outside actor, paid output and completed reader. Host edits occur before dispatch; submitted ordinary transfers remain protected.'
         if PENDING_NESTED_CARGO_CASE in cases else
         'Neat paid single craft leaves stock PutBack waiting behind an independent native reader; virtual-row drag changes the live worker order and row X keeps one exact tool at root before any native return transfer. Authority confirms the remaining return and one output.'
         if PENDING_RETURN_CASE in cases else
         'Neat paid single craft starts the exact native placed Hammer return. Its real queue row X stops only the unpaid SP placement and keeps Hammer at root with its original pose hint and enabled stock manual menu. Host waits for the exact native started receipt before the row X, then cross-checks its correlated terminal outcome: canceled retains the same item/manual pose; completed preserves the exact world pose and clears the old hint. The sibling Saw returns once, the independent reader completes and authority confirms exact tool identities, payment and output.'
         if set(ACTIVE_PLACED_KEEP_CASES).intersection(cases) else
         'Neat paid single ALL-off craft leaves an exactly placed Hammer and directly carried bag Saw pending behind an independent native reader. Real virtual-row drags reverse, restore, then choose Saw before Hammer in the same live stock worker before either return starts. Both native returns complete once in that order without walking; client and authority confirm exact IDs, Hammer pose/placement flags and render-offset stability, the paid output and completed independent reader.'
         if PENDING_PLACED_MOVE_CASE in cases else
         'Neat paid single craft leaves a precisely placed Hammer and bag Saw PutBack pending behind an independent reader. The real placed row X keeps only Hammer at root before a native return is allocated; its exact original pose hint and enabled stock manual context entry survive. Native Saw return, once-only transfers, paid output and authority root identity are checked. Manual placement is not dispatched.'
         if PENDING_PLACED_KEEP_CASE in cases else
         'Neat single craft earns stock PutBack before the independent native reader is queued; SP row X retains the first exact tool at root, while Host refuses the submitted transaction and both returns complete. Neither path retries the transfer.'
         if KEEP_RETURN_CASE in cases else
         'Neat active stock PutBack is dragged after independent native root skill-book reading and an adjacent powered TV owned approach/SetVolume operation; no walking occurs. SP naturally redispatches the same earned entry after the tail, while Host refuses the submitted transfer move and keeps the original return. Host either returns its sibling or retains its exact root item and manual bag origin after the stock busy timeout. Exact transfer, reading, TV identity/lifecycle/volume effect and sibling order are checked.'
         if ACTIVE_RETURN_TAIL_CASE in cases else
         ('Neat active placed PutBack tail deferral preserves exact worker, native origin, reader and paid craft effects. '
          + ('Host cancellation won; the same stock entry was re-admitted once after the reader with a fresh correlated started/completed native episode.'
             if any(row.get('id') == ACTIVE_PLACED_DEFER_CASE and row.get('activeReturnMove', {}).get('serverOutcome') == 'canceled' for row in results) else
             'Host completion won; no redispatch occurred. This run does not qualify the canceled-and-redispatched Host branch.'
             if selection['kind'] == 'mp' else
             'SP stopped the original unpaid placement and re-admitted the exact stock entry after the independent reader.'))
         if ACTIVE_PLACED_DEFER_CASE in cases else
         'Neat active placed PutBack preserves exact origin, payment and independent reading. SP tail deferral re-admits the exact stock entry once after the reader; Host refuses the explicit drop before the reader and finishes the original placement without retry.'
         if ACTIVE_PLACED_MOVE_CASE in cases else
         'Neat active stock PutBack is dragged after the last exact independent root skill-book reader. SP stops the original native transfer before perform and naturally redispatches the same worker entry as one fresh successful transfer before its sibling; Host refuses the submitted transaction and continues both original returns. Authority checks both exact endpoints and one paid craft output.'
         if ACTIVE_RETURN_MOVE_CASE in cases else
         'Neat craft crosses genuine pending native TV power-on then channel-up singleton operations while a borrowed shelf skill-book reader resumes from its paid checkpoint. SP raises craft; Host lowers reading. Original independent tokens, once-only lifecycle in power/channel order, initially off mains-powered bare TV, exact client/authority settings, stationary execution, native shelf return and independent reading are checked.'
         if POWER_CHANNEL_READING_CASE in cases else
         'Neat craft crosses the unchanged native TV channel-up singleton while a borrowed shelf skill-book reader is stopped and resumed from its paid checkpoint. SP raises craft; Host lowers reading. Exact native SetChannel identity, once-only lifecycle, unchanged other powered bare-TV settings, stationary execution, original shelf return and independent reader are checked.'
         if CHANNEL_READING_CASE in cases else
         'Neat craft interrupts a natively progressed floor skill-book reader. The exact original pickup and return command survive the paid resume; one native floor-book placement restores the same book to its original square and pose before independent reading. Client and authority endpoints are checked.'
         if FLOOR_READING_CASE in cases else
         'Neat craft interrupts a natively progressed skill-book reader from an inner bag carried inside the directly worn outer bag. Exact inner/outer identities, native pickup, paid resume and once-only native return are checked on client and authority.'
         if NESTED_BAG_READING_CASE in cases else
         'Neat ordinary craft is promoted before a natively progressed active skill-book reader; original preparation, paid checkpoint pages, fresh resumed native reading and exactly-once pickup/PutBack are checked. The opposite gesture is covered offline.'
         if set(BEFORE_READING_CASES).intersection(cases) else
         'Neat moved Create All runs every paid native iteration before its original independent waiting reader, with ALL off and native ALL selecting compatible later types. Exact original materials, distinct outputs, unchanged pending preparation and once-only tool pickup/PutBack are checked.'
         if set(MOVE_BATCH_WAITING_CASES).intersection(cases) else
         'Neat pending move crosses an independent waiting reader in both directions while preserving the original unstarted preparation and unrelated current; native pickups, craft, PutBack and both authoritative readings complete without replay.'
         if set(MOVE_WAITING_CASES).intersection(cases) else
         'Neat waiting cancellation removes only unallocated preparation members behind an already started independent reader; tools stay in their exact sources with no body or PutBack.'
         if WAITING_CASE in cases or OUTPUT_BAG_WAITING_CASE in cases or FLUID_WAITING_CASE in cases or PLACED_WAITING_CASE in cases else
         ('Neat fluid body cancellation validates the original started native carrier after all exact pickups. '
          + ('Host completion won: the original plank and fixed fluid dose are paid once with one native output; cancellation-without-dose remains unqualified by this run.'
             if any(row.get('id')==BODY_FLUID_CASE and row.get('bodyOutcome')=='completed' for row in results)else
             'Cancellation won: fluid amount and original plank remain unchanged at root; independent reading completes without body replay or automatic PutBack.'))
         if BODY_FLUID_CASE in cases else
         'Neat active cancellation verifies exact inputs, cleared panel, zero recipe effects and a surviving reader; Host correlates started/canceled State receipts. Native stop callback order is covered offline.'
         if BODY_CASE in cases or BODY_ROUTED_CASE in cases else
         'Neat single-craft active pickup cancellation lets the original borrowed-tool singleton and its Host item transaction finish once. Its paid tool stays at root; the untouched tool and any fluid bottle remain in their exact sources with no dose, craft, output or PutBack. A selected worn output bag retains its exact preference without creating router work, and the independent reader completes.'
         if set(PICKUP_CASES).intersection(cases) else
         'Neat ALL cancels the progressed first pickup from fixed adjacent direct world shelves through the operation header. Its exact original transfer and Host transaction finish once; the second exact tool stays in its world source, the original wait retires without allocating a craft or PutBack, materials stay unspent and the independent reader completes. Both source object slots, coordinates and exact authority endpoints are checked; the first exact deferred container approach resolves once, the second is never allocated, and neither creates physical walking.'
         if ALL_WORLD_PICKUP_CASE in cases else
         'Neat ALL later pickup cancellation waits for the exact worn tool to settle naturally, then retains the original unpaid held-tool singleton allocation and Host transaction through the operation header. Both exact tools remain at root, the original owner wait retires, and no craft or PutBack runs before the unchanged independent reader completes.'
         if ALL_LATER_PICKUP_CASE in cases else
         'Neat preparation success queues the independent reader before dispatch continuation; the body precedes the reader and stock PutBack finishes after it.'
         if PREPARATION_COMPLETE in cases else
         'Neat preparation cancellation retains paid pickups at root, with the independent reader queued before cancellation; no craft or automatic return is allowed.'
         if PREPARATION_CASE in cases else
         'Neat uses stock delayed PutBack before the fixture submits the reader; cancellation keeps tools already picked up.'
         if selection.get('options', {}).get('neat_stock_returns')
         else 'Historical Neat and Project Cook handcraft cases do not claim late tool returns.'),
        'Water cases use real water-filled Pots, Tomato or dry beans and native slot callbacks, including plus/Cook after a native floor pickup. The return case uses real Salad/Tomato/Pepper actions. These cases do not cover every evolved recipe, food-state transition or concurrent-player race.',
        'Fresh one-client SP/Host, native durations and exact authority receipts; no WAN or concurrent-client coverage.']}}
