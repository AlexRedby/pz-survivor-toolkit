"""Pending ordinary native food edits, exact item authority and queue-off controls."""
import json
from pathlib import Path
import re
import shutil

from . import craft, fluid
from ..mod_selection import metadata, mod_ids

FULL_MOVE_CASE = 'food-full-replacement-move-independent'
FULL_CANCEL_CASE = 'food-full-replacement-cancel-pending'
FULL_QUARTER_CASE = 'food-full-replacement-after-quarter'
PLAIN_FULL_CASES = (FULL_MOVE_CASE, FULL_CANCEL_CASE, FULL_QUARTER_CASE)
FLUID_FULL_MOVE_CASE = 'food-full-fluid-replacement-move-independent'
FLUID_FULL_CANCEL_CASE = 'food-full-fluid-replacement-cancel-pending'
FLUID_FULL_QUARTER_CASE = 'food-full-fluid-replacement-after-quarter'
FLUID_FULL_CASES = (FLUID_FULL_MOVE_CASE, FLUID_FULL_CANCEL_CASE, FLUID_FULL_QUARTER_CASE)
FULL_CASES = (*PLAIN_FULL_CASES, *FLUID_FULL_CASES)
FULL_SPECS = {
    **{case: dict(foodType='Base.PanFriedVegetables2', outputType='Base.RoastingPan',
                 baseHunger=-.1, foodWeight=1.3, outputWeight=1.3, capacity=0) for case in PLAIN_FULL_CASES},
    **{case: dict(foodType='Base.CannedPeachesOpen', outputType='Base.TinCanEmpty',
                 baseHunger=-.15, foodWeight=.8, outputWeight=.2, capacity=.3) for case in FLUID_FULL_CASES},
}
MOVE_CASE = 'food-root-move-same-portions'
CANCEL_CASE = 'food-root-cancel-first-portion'
BAG_CASE = 'food-bag-edit-pickup-return'
DEPLETION_CASE = 'food-root-depletion'
SMART_MOVE_CASE = 'food-smart-move-portions'
SMART_CANCEL_CASE = 'food-smart-cancel-first-portion'
SMART_CASES = (SMART_MOVE_CASE, SMART_CANCEL_CASE)
SELECTED_CASE = 'food-selected-half'
UTENSIL_MOVE_CASE = 'food-utensil-move-portions'
UTENSIL_CANCEL_CASE = 'food-utensil-cancel-first-portion'
UTENSIL_CASES = (UTENSIL_MOVE_CASE, UTENSIL_CANCEL_CASE)
COOKED_MOVE_CASE = 'food-cooked-move-portions'
COOKED_CANCEL_CASE = 'food-cooked-cancel-first-portion'
RAW_MOVE_CASE = 'food-raw-cookable-move-portions'
RAW_CANCEL_CASE = 'food-raw-cookable-cancel-first-portion'
COOKABLE_CASES = (COOKED_MOVE_CASE, COOKED_CANCEL_CASE, RAW_MOVE_CASE, RAW_CANCEL_CASE)
REPLACEMENT_MOVE_CASE = 'food-cooking-replacement-move-portions'
REPLACEMENT_CANCEL_CASE = 'food-cooking-replacement-cancel-first-portion'
REPLACEMENT_CASES = (REPLACEMENT_MOVE_CASE, REPLACEMENT_CANCEL_CASE)
CONSUMPTION_MOVE_CASE = 'food-consumption-replacement-move-portions'
CONSUMPTION_CANCEL_CASE = 'food-consumption-replacement-cancel-first-portion'
CONSUMPTION_CASES = (CONSUMPTION_MOVE_CASE, CONSUMPTION_CANCEL_CASE)
CUSTOM_WEIGHT_MOVE_CASE = 'food-custom-weight-move-portions'
CUSTOM_WEIGHT_CANCEL_CASE = 'food-custom-weight-cancel-first-portion'
CUSTOM_WEIGHT_CASES = (CUSTOM_WEIGHT_MOVE_CASE, CUSTOM_WEIGHT_CANCEL_CASE)
EXTRA_WEIGHT_MOVE_CASE = 'food-extra-weight-move-portions'
EXTRA_WEIGHT_CANCEL_CASE = 'food-extra-weight-cancel-first-portion'
EXTRA_PORTION_CASES = (EXTRA_WEIGHT_MOVE_CASE, EXTRA_WEIGHT_CANCEL_CASE)
EXTRA_BAG_CASE = 'food-extra-weight-bag-edit-pickup-return'
EXTRA_CAPACITY_CASE = 'food-extra-weight-bag-capacity'
EXTRA_TRANSFER_CASES = (EXTRA_BAG_CASE, EXTRA_CAPACITY_CASE)
EXTRA_WEIGHT_CASES = (*EXTRA_PORTION_CASES, *EXTRA_TRANSFER_CASES)
WORLD_CASE = 'food-world-edit-pickup-return'
WORLD_CAPACITY_CASE = 'food-world-tight-capacity'
WORLD_COOKED_CASE = 'food-world-cooked-edit-pickup-return'
WORLD_RAW_CAPACITY_CASE = 'food-world-raw-cookable-tight-capacity'
WORLD_REPLACEMENT_CASE = 'food-world-cooking-replacement-edit-pickup-return'
WORLD_THERMAL_CASES = (WORLD_COOKED_CASE, WORLD_RAW_CAPACITY_CASE, WORLD_REPLACEMENT_CASE)
WORLD_CASES = (WORLD_CASE, WORLD_CAPACITY_CASE, *WORLD_THERMAL_CASES)
WORLD_BAG_CASE = 'food-world-bag-edit-pickup-return'
WORLD_BAG_CAPACITY_CASE = 'food-world-bag-tight-capacity'
WORLD_BAG_COOKED_CASE = 'food-world-bag-cooked-edit-pickup-return'
WORLD_BAG_CASES = (WORLD_BAG_CASE, WORLD_BAG_CAPACITY_CASE, WORLD_BAG_COOKED_CASE)
ALL_COOKED_CASES = (COOKED_MOVE_CASE, COOKED_CANCEL_CASE, WORLD_COOKED_CASE, WORLD_BAG_COOKED_CASE)
ALL_COOKABLE_CASES = (*COOKABLE_CASES, WORLD_COOKED_CASE, WORLD_RAW_CAPACITY_CASE, WORLD_BAG_COOKED_CASE)
ALL_REPLACEMENT_CASES = (*REPLACEMENT_CASES, WORLD_REPLACEMENT_CASE)
ALL_WORLD_CASES = (*WORLD_CASES, *WORLD_BAG_CASES)
BAG_CASES = (BAG_CASE, *EXTRA_TRANSFER_CASES, *ALL_WORLD_CASES)
CASES = [MOVE_CASE, CANCEL_CASE, BAG_CASE, DEPLETION_CASE, *SMART_CASES, SELECTED_CASE, *UTENSIL_CASES, *COOKABLE_CASES, *REPLACEMENT_CASES, *CONSUMPTION_CASES, *CUSTOM_WEIGHT_CASES, *EXTRA_WEIGHT_CASES, *ALL_WORLD_CASES, *FULL_CASES]
# The full selected installation. Locked EatSmart debug logging leaves native completion unchanged.
MODS = mod_ids(metadata(Path(__file__).resolve().parents[3] / 'SurvivorQoL-selected.ini')['Mods'])
RECEIPT_KEYS = {'case', 'bagId', 'bagType', 'bagCount', 'foodId', 'foodType', 'baseHunger', 'remaining',
                'source', 'foodCount', 'foodTypeCount', 'deleted', 'anchorId', 'anchorType', 'anchorAmount', 'anchorCount',
                'anchorThirstChange', 'hunger', 'thirst'}
SELECTED_RECEIPT_KEYS = {'secondId', 'secondType', 'secondCount', 'secondBaseHunger', 'secondRemaining', 'secondSource'}
MENU_METHOD = 'ISInventoryPaneContextMenu.createMenu+ISContextMenu.onMouseUp'
UTENSIL_RECEIPT_KEYS = {'forkId', 'forkType', 'forkSource', 'forkCondition', 'forkCount',
                        'spoonId', 'spoonType', 'spoonSource', 'spoonCondition', 'spoonCount'}
UTENSIL_COMMAND_KEYS = {'useUtensil', 'utensilId', 'forkId', 'spoonId'}
COOKABLE_RECEIPT_KEYS = {'cookable', 'cooked', 'burnt', 'rotten', 'fertilized', 'heat', 'inventoryTemperature'}
COOKABLE_COMMAND_KEYS = {'cooked', 'dispatchHeat'}
REPLACEMENT_RECEIPT_KEYS = {'replacementType', 'replacementCount', 'cookingTime'}
CONSUMPTION_RECEIPT_KEYS = {'consumptionReplacementType', 'consumptionReplacementCount', 'foodWeight', 'customWeight', 'extraItems'}
EXTRA_WEIGHT_RECEIPT_KEYS = {'extraTypes', 'baseFoodWeight', 'extraScriptWeight', 'emptyWeight', 'foodThirstChange', 'extraIngredientCount'}
CAPACITY_RECEIPT_KEYS = {'capacityFillerId', 'capacityFillerType', 'capacityFillerWeight', 'capacityFillerCount', 'bagCapacity', 'bagLoad'}
WORLD_RECEIPT_KEYS = {'storageX', 'storageY', 'storageZ', 'storageObjectIndex', 'storageContainerIndex',
                      'storageType', 'storageCapacity', 'storageLoad', 'storageItemCount', 'storageFoodCount',
                      'storageFoodWeight', 'storageFillerId', 'storageFillerType', 'storageFillerWeight', 'storageFillerCount'}
WORLD_BAG_RECEIPT_KEYS = {'worldBagId', 'worldBagType', 'worldBagCount', 'worldBagInStorage',
                          'worldBagContainerIndex', 'worldBagCapacity', 'worldBagLoad', 'worldBagWeight'}
WORLD_THERMAL_RECEIPT_KEYS = {'storageTemperature', 'storageCustomTemperature', 'storageFridge',
                              'storageFreezer', 'storageMicrowave', 'storageStove', 'storageTemperatureChanging', 'cookingTime'}
FULL_RECEIPT_KEYS = {'tailId', 'tailType', 'tailCount', 'tailAmount', 'tailThirstChange', 'fixtureOutputId',
                     'outputs', 'outputCount', 'foodWeight', 'sourceFood', 'sourcePlain', 'consumptionReplacementType'}
FLAGS = {'emptyStart', 'anchorRunning', 'anchorProgress', 'anchorDuration', 'contractsVerified',
         'reordered', 'waitingCancel', 'moveRejected', 'cancelRejected', 'manualPickup',
         'untouchedBefore', 'nativeDurationsUnchanged', 'order'}
COMMAND_KEYS = {'id', 'portion', 'baseHunger', 'dispatchRemaining', 'dispatchSource', 'menuDispatched',
                'nativeDuration', 'progress', 'cancelled', 'pickupObserved'}


def definitions():
    common = {case: {'effectsVerified': True, 'pendingRequestsVerified': True} for case in CASES}
    edited = {case: {'effectsVerified': True, 'pendingEditsVerified': True} for case in CASES}
    actions = {'eat-portions': {
        'scope': 'Exact Base.Cereal half and quarter of original base hunger pending behind a real clean-water drink. Move the quarter before the half, or cancel the first portion; queue-off controls keep both in original order. A quarter followed by all must delete the original, and moving all before quarter is denied. No OnEat, replacements, utensils or smoking.',
        'mods': MODS, 'checks': {
            'success-queued': {case: common[case] for case in (MOVE_CASE, CANCEL_CASE, DEPLETION_CASE)},
            'repeat-same': {case: common[case] for case in (MOVE_CASE, DEPLETION_CASE)},
            'move-independent': {MOVE_CASE: edited[MOVE_CASE]},
            'move-dependent': {DEPLETION_CASE: edited[DEPLETION_CASE]},
            'cancel-waiting': {CANCEL_CASE: edited[CANCEL_CASE]},
            'server-authority': {case: {'effectsVerified': True, 'serverAuthorityVerified': True} for case in (MOVE_CASE, CANCEL_CASE, DEPLETION_CASE)}}},
        'eat-smart-portions': {
            'scope': 'Partly eaten Base.Cereal dispatched through ISInventoryPaneContextMenu.createMenu and ISContextMenu.onMouseUp with integrated EatSmart hunger goals 15 then 5. All, Half and Quarter must share the same submenu. Both original-food fractions wait behind one clean-water drink; move the second first or cancel the first. Native controls execute both in original order. No physical menu input, OnEat, replacements, utensils or smoking.',
            'mods': MODS, 'checks': {
                'success-queued': {case: common[case] for case in SMART_CASES},
                'repeat-same': {case: common[case] for case in SMART_CASES},
                'move-independent': {SMART_MOVE_CASE: edited[SMART_MOVE_CASE]},
                'cancel-waiting': {SMART_CANCEL_CASE: edited[SMART_CANCEL_CASE]},
                'server-authority': {case: {'effectsVerified': True, 'serverAuthorityVerified': True} for case in SMART_CASES}}},
        'eat-selected': {
            'scope': 'Select two exact root Base.Cereal items and dispatch the half portion through the inventory menu callback behind a clean-water drink. Toolkit queues one native half for each item in selection order. The native Half control consumes only the first item. The menu layout and separate item effects are checked.',
            'mods': MODS, 'checks': {
                'success-queued': {SELECTED_CASE: common[SELECTED_CASE]},
                'server-authority': {SELECTED_CASE: {'effectsVerified': True, 'serverAuthorityVerified': True}}}},
        'eat-utensils': {
            'scope': 'Base.OatsRaw original-food fractions .625 then .125 retain a captured native utensil from a worn army bag behind a clean-water drink. A valid bag fork wins over a root spoon; a broken root fork is excluded in favor of the bag spoon. Both native durations stay 232 with useUtensil. Move the second first or cancel the first; native controls retain both. No utensil transfers or active eating cancellation.',
            'mods': MODS, 'checks': {
                'success-queued': {case: common[case] for case in UTENSIL_CASES},
                'repeat-same': {case: common[case] for case in UTENSIL_CASES},
                'move-independent': {UTENSIL_MOVE_CASE: edited[UTENSIL_MOVE_CASE]},
                'cancel-waiting': {UTENSIL_CANCEL_CASE: edited[UTENSIL_CANCEL_CASE]},
                'server-authority': {case: {'effectsVerified': True, 'serverAuthorityVerified': True} for case in UTENSIL_CASES}}},
        'eat-cookable': {
            'scope': 'Fresh unburnt cooked Base.ChickenFillet and raw cookable Base.Cabbage original-food fractions .5 then .25 wait behind a clean-water drink at safe carried heat. Native durations stay 232. Move the second first or cancel the first; native controls retain both. Cooked hunger uses the native 1.3 multiplier while remaining food uses raw base hunger. No utensils, cooking transition, active eating cancellation or physical menu input.',
            'mods': MODS, 'checks': {
                'success-queued': {case: common[case] for case in COOKABLE_CASES},
                'repeat-same': {case: common[case] for case in COOKABLE_CASES},
                'move-independent': {case: edited[case] for case in (COOKED_MOVE_CASE, RAW_MOVE_CASE)},
                'cancel-waiting': {case: edited[case] for case in (COOKED_CANCEL_CASE, RAW_CANCEL_CASE)},
                'server-authority': {case: {'effectsVerified': True, 'serverAuthorityVerified': True} for case in COOKABLE_CASES}}},
        'eat-cooking-replacement': {
            'scope': 'Cold raw Base.BreadSlices with native ReplaceOnCooked=Base.Toast retains its exact original item and original-food fractions .5 then .25 behind a clean-water drink. Native durations stay 232. Move the second first or cancel the first; native controls retain both. Cooking time stays zero and no Toast is added. No active or hot cooking, cooking callbacks, utensils, active eating cancellation or physical menu input.',
            'mods': MODS, 'checks': {
                'success-queued': {case: common[case] for case in REPLACEMENT_CASES},
                'repeat-same': {case: common[case] for case in REPLACEMENT_CASES},
                'move-independent': {REPLACEMENT_MOVE_CASE: edited[REPLACEMENT_MOVE_CASE]},
                'cancel-waiting': {REPLACEMENT_CANCEL_CASE: edited[REPLACEMENT_CANCEL_CASE]},
                'server-authority': {case: {'effectsVerified': True, 'serverAuthorityVerified': True} for case in REPLACEMENT_CASES}}},
        'eat-consumption-replacement': {
            'scope': 'Base.CannedPeachesOpen with native ReplaceOnUse=Base.TinCanEmpty retains the exact original food through original-food fractions .5 then .25 behind a clean-water drink. Native durations stay 232. Move the second first or cancel the first; native controls retain both. Native partial weight keeps the .2 can and remaining .6 food; no empty can is added. No full depletion, custom weight, extra items, utensils, cooking, active eating cancellation or physical menu input.',
            'mods': MODS, 'checks': {
                'success-queued': {case: common[case] for case in CONSUMPTION_CASES},
                'repeat-same': {case: common[case] for case in CONSUMPTION_CASES},
                'move-independent': {CONSUMPTION_MOVE_CASE: edited[CONSUMPTION_MOVE_CASE]},
                'cancel-waiting': {CONSUMPTION_CANCEL_CASE: edited[CONSUMPTION_CANCEL_CASE]},
                'server-authority': {case: {'effectsVerified': True, 'serverAuthorityVerified': True} for case in CONSUMPTION_CASES}}},
        'eat-custom-weight': {
            'scope': 'Base.CannedPeachesOpen with explicit custom actualWeight=1.1 and no extra ingredients retains its exact original ID through native .5 and .25 portions. Move the second first or cancel the first behind a real clean-water drink; native controls keep both. B42.21 preserves custom actualWeight throughout partial eating. Empty-can count remains unchanged. No evolved ingredients, full depletion, callbacks, active cancellation or physical input.',
            'mods': MODS, 'checks': {
                'success-queued': {case: common[case] for case in CUSTOM_WEIGHT_CASES},
                'repeat-same': {case: common[case] for case in CUSTOM_WEIGHT_CASES},
                'move-independent': {CUSTOM_WEIGHT_MOVE_CASE: edited[CUSTOM_WEIGHT_MOVE_CASE]},
                'cancel-waiting': {CUSTOM_WEIGHT_CANCEL_CASE: edited[CUSTOM_WEIGHT_CANCEL_CASE]},
                'server-authority': {case: {'effectsVerified': True, 'serverAuthorityVerified': True} for case in CUSTOM_WEIGHT_CASES}}},
        'eat-extra-weight': {
            'scope': 'Settled native Base.Salad prepared with Base.Tomato ingredient metadata, original hunger -.06 and thirst -.04, without custom weight or cutlery. Original .5/.25 portions wait behind clean water; move quarter first or cancel half. Exact ingredient list, unchanged Bowl/Tomato counts and native interpolated weight are checked on both endpoints. No ingredient-application producer, full depletion, unknown ingredient constructors, active cancellation or physical input.',
            'mods': MODS, 'checks': {
                'success-queued': {case: common[case] for case in EXTRA_PORTION_CASES},
                'repeat-same': {case: common[case] for case in EXTRA_PORTION_CASES},
                'move-independent': {EXTRA_WEIGHT_MOVE_CASE: edited[EXTRA_WEIGHT_MOVE_CASE]},
                'cancel-waiting': {EXTRA_WEIGHT_CANCEL_CASE: edited[EXTRA_WEIGHT_CANCEL_CASE]},
                'server-authority': {case: {'effectsVerified': True, 'serverAuthorityVerified': True} for case in EXTRA_PORTION_CASES}}},
        'eat-extra-transfers': {
            'scope': 'A settled Base.Salad with one Tomato extra starts in a worn army bag. Real pickup, original half-eat and return commands wait behind clean water. With room, move the already-destination return before pickup; deny removing the required pickup. A tight bag with an exact retained Nails keeps original order and denies relying on future released space. Separate client/server receipts verify the exact dish, filler and native half consumption. No full depletion, world containers or physical input.',
            'mods': MODS, 'checks': {
                'success-queued': {case: common[case] for case in EXTRA_TRANSFER_CASES},
                'move-independent': {EXTRA_BAG_CASE: edited[EXTRA_BAG_CASE]},
                'move-dependent': {case: edited[case] for case in EXTRA_TRANSFER_CASES},
                'server-authority': {case: {'effectsVerified': True, 'serverAuthorityVerified': True} for case in EXTRA_TRANSFER_CASES}}},
        'eat-world-transfers': {
            'scope': 'Base.Cereal, cold cooked Base.ChickenFillet, raw cookable Base.Cabbage and cold Base.BreadSlices with dormant ReplaceOnCooked=Base.Toast start in an adjacent anchored crate with one exact Nails filler; the worn army bag stays unused. Native pickup, original half-eat and explicit return wait behind clean water. With room, move the already-destination return before pickup and finish in root inventory; native controls finish in the crate. A tight capacity-5 crate keeps original order and denies relying on future capacity. Exact crate coordinates, object/container identity, filler, native decreasing food weight and combined root/world food counts are checked on both endpoints. No nested world containers, active cancellation, world mutation, physical input or WAN coverage.',
            'mods': MODS, 'checks': {
                'success-queued': {case: common[case] for case in WORLD_CASES},
                'move-independent': {case: edited[case] for case in (WORLD_CASE, WORLD_COOKED_CASE, WORLD_REPLACEMENT_CASE)},
                'move-dependent': {case: edited[case] for case in WORLD_CASES},
                'server-authority': {case: {'effectsVerified': True, 'serverAuthorityVerified': True} for case in WORLD_CASES}}},
        'eat-world-bag-transfers': {
            'scope': 'SP-only Base.Cereal and cold cooked Base.ChickenFillet inside an exact Base.Bag_Schoolbag nested in an adjacent anchored crate; the worn army bag stays unrelated. Native pickup/half-eat/return retains order. Toolkit with room moves the native no-op return before pickup and finishes in root; a tight ancestor crate blocks reordering while the bag has room, without future capacity-release credit. Exact bag ancestry, crate indexes, combined food counts and native weights are checked. Native B42.21 MP ContainerID cannot address the nested bag, so MP is unsupported. No server-authority or physical-input coverage.',
            'mods': MODS, 'checks': {
                'success-queued': {case: common[case] for case in WORLD_BAG_CASES},
                'move-independent': {case: edited[case] for case in (WORLD_BAG_CASE, WORLD_BAG_COOKED_CASE)},
                'move-dependent': {case: edited[case] for case in WORLD_BAG_CASES}}},
        'eat-transfers': {
            'scope': 'A native manual cereal grab and standalone half-eat/return pending behind a real drink. Move an already-destination return before pickup; deny pickup removal and pickup-after-eat. Native controls retain pickup/eat/return and finish in the bag.',
            'mods': MODS, 'checks': {
                'success-queued': {BAG_CASE: common[BAG_CASE]},
                'move-dependent': {BAG_CASE: edited[BAG_CASE]},
                'server-authority': {BAG_CASE: {'effectsVerified': True, 'serverAuthorityVerified': True}}}}}
    actions['eat-full-replacement'] = {
        'scope': 'Root Base.PanFriedVegetables2 (-.10, weight 1.3) produces a plain Base.RoastingPan; Base.CannedPeachesOpen (-.15, weight .8) produces Base.TinCanEmpty (weight .2) with exactly one native FluidContainer, initially empty, capacity .3. Move independent half-water before full, cancel pending full retaining water, or deny full before its same-food quarter. Native controls retain original order. Native food duration 232 and water duration 460 are unchanged. Exact original deletion, retained pre-existing output IDs, one distinct new ComboItem with exact authored component signature and reciprocal empty-fluid ownership, both water effects and Host client/server receipts are checked. No cutlery, extras, custom weight, callbacks, transfer prefix, active cancellation or physical input.',
        'mods': MODS, 'checks': {
            'success-queued': {case: common[case] for case in FULL_CASES},
            'move-independent': {case: edited[case] for case in (FULL_MOVE_CASE, FLUID_FULL_MOVE_CASE)},
            'cancel-waiting': {case: edited[case] for case in (FULL_CANCEL_CASE, FLUID_FULL_CANCEL_CASE)},
            'move-dependent': {case: edited[case] for case in (FULL_QUARTER_CASE, FLUID_FULL_QUARTER_CASE)},
            'server-authority': {case: {'effectsVerified': True, 'serverAuthorityVerified': True} for case in FULL_CASES}}}
    return {'food': {'status': 'ready', 'clients': 1, 'default_mods': MODS, 'scenario_actions': actions,
                     'cases': [dict(id=case, producer='fixture', capability='effect', kinds=['sp'] if case in WORLD_BAG_CASES else ['sp', 'mp'],
                                    languages=['EN'], modes=['native', 'toolkit']) for case in CASES]}}


def validate(selection):
    cases = selection.get('cases')
    if selection.get('kind') == 'mp' and type(cases) is list and set(cases) & set(WORLD_BAG_CASES):
        raise ValueError('Nested world-bag food cases require SP: native MP ContainerID cannot address the nested bag')
    if (type(cases) is not list or not cases or cases != [case for case in CASES if case in cases]
            or selection.get('kind') not in ('sp', 'mp') or selection.get('mode') not in ('native', 'toolkit')
            or selection.get('languages') != ['EN'] or type(selection.get('clients', 1)) is not int
            or selection.get('clients', 1) != 1 or not set(MODS) <= set(selection.get('mods', []))
            or selection.get('options', {}).get('world_template')
            or selection['kind'] == 'mp' and selection.get('options', {}).get('mp_host') is not True):
        raise ValueError('Food requires ordered registered cases, fresh SP/Host, one EN client and the full selected mod set')


def sources(project, selection):
    root = Path(project) / 'tests/native_queue'
    return [Path(__file__).with_name('craft.py'), Path(__file__).with_name('fluid.py'),
            *sorted((root / 'food').rglob('*.lua')), *sorted((root / 'craft/scripts').rglob('*.txt')),
            root / 'health/shared/QueueHealthEvents.lua', root / 'support/QueueScenarioChecks.lua',
            Path(project) / 'SurvivorQoL-selected.ini',
            *sorted((root / 'startup').rglob('*.lua'))]


def stage(project, output, game, jdk, selection, locations, runtime):
    validate(selection)
    craft.stage_common(project, output, game, jdk, selection, locations, runtime)
    for role in runtime['roles'].values():
        shutil.copy2(Path(project) / 'tests/native_queue/support/QueueScenarioChecks.lua',
                     Path(role['cache']) / 'mods/ActionQueueTest/42/media/lua/shared')


def complete(selection, role, text):
    return role == 'client1' and len(re.findall(r'\[FOOD_TEST\] COMPLETE(?:\s|$)', text)) == 1


def _authority(text):
    result = []
    for match in re.finditer(r'\[FOOD_TEST\] (PREPARED|VERIFIED)(?:\s|$)([^\n]*)', text):
        marker, payload = match.groups()
        value = json.loads(payload)
        if type(value) is not dict:
            raise ValueError('Invalid food authoritative envelope')
        result.append((marker, value))
    return result


def _case(case, row, prep, receipt, kind='sp', mode='toolkit'):
    if case in FULL_CASES:
        return _full_case(case, row, prep, receipt, mode)
    issues = []
    bag, enabled, depletion = case in BAG_CASES, mode == 'toolkit', case == DEPLETION_CASE
    smart, utensil, cookable = case in SMART_CASES, case in UTENSIL_CASES, case in ALL_COOKABLE_CASES
    selected = case == SELECTED_CASE
    replacement = case in ALL_REPLACEMENT_CASES
    custom_weight = case in CUSTOM_WEIGHT_CASES
    extra_weight = case in EXTRA_WEIGHT_CASES
    consumption = extra_weight or custom_weight or case in CONSUMPTION_CASES
    thermal = cookable or replacement
    cooked = case in ALL_COOKED_CASES
    base_hunger = -.06 if extra_weight else -.15 if consumption else -.1 if replacement else -.3 if cooked else -.24 if cookable else -.5 if utensil else -.4
    food_type = 'Base.Salad' if extra_weight else 'Base.CannedPeachesOpen' if consumption else 'Base.BreadSlices' if replacement else 'Base.ChickenFillet' if cooked else 'Base.Cabbage' if cookable else 'Base.OatsRaw' if utensil else 'Base.Cereal'
    capacity_case = case == EXTRA_CAPACITY_CASE
    nested = case in WORLD_BAG_CASES
    world = case in ALL_WORLD_CASES
    if nested and kind != 'sp':
        return ['Food nested world-bag cases require SP: ' + case]
    tight = capacity_case or case in (WORLD_CAPACITY_CASE, WORLD_BAG_CAPACITY_CASE, WORLD_RAW_CAPACITY_CASE)
    storage_source = 'world-bag' if nested else 'world' if world else 'bag'
    receipt_keys = RECEIPT_KEYS | (UTENSIL_RECEIPT_KEYS if utensil else set()) | (COOKABLE_RECEIPT_KEYS if thermal else set()) | (REPLACEMENT_RECEIPT_KEYS if replacement else set()) | (CONSUMPTION_RECEIPT_KEYS if consumption else set()) | (EXTRA_WEIGHT_RECEIPT_KEYS if extra_weight else set()) | (CAPACITY_RECEIPT_KEYS if capacity_case else set()) | (WORLD_RECEIPT_KEYS if world else set()) | (WORLD_BAG_RECEIPT_KEYS if nested else set()) | (WORLD_THERMAL_RECEIPT_KEYS if world and thermal else set())
    identity_keys = ('bagId', 'foodId', 'anchorId') + (('forkId', 'spoonId') if utensil else ()) + (('capacityFillerId',) if capacity_case else ()) + (('storageFillerId',) if world else ()) + (('worldBagId',) if nested else ())
    if selected:
        receipt_keys |= SELECTED_RECEIPT_KEYS
        identity_keys += ('secondId',)
        event_keys = {'event', 'id', 'status', 'commands', 'editEvidence', 'client', 'suite', 'kind', 'mode', 'actor'}
        if set(row) - {'reason'} != receipt_keys | event_keys:
            return ['Food selected event evidence differs: ' + case]
    elif SELECTED_RECEIPT_KEYS & set(row):
        return ['Food unexpected selected-item evidence: ' + case]
    if not utensil and UTENSIL_RECEIPT_KEYS & set(row):
        return ['Food unexpected utensil evidence: ' + case]
    if not thermal and COOKABLE_RECEIPT_KEYS & set(row):
        return ['Food unexpected cookable evidence: ' + case]
    if not replacement and (REPLACEMENT_RECEIPT_KEYS - ({'cookingTime'} if world and thermal else set())) & set(row):
        return ['Food unexpected cooking replacement evidence: ' + case]
    if not consumption and CONSUMPTION_RECEIPT_KEYS & set(row):
        return ['Food unexpected consumption replacement evidence: ' + case]
    cancelled = case in (CANCEL_CASE, SMART_CANCEL_CASE, UTENSIL_CANCEL_CASE, COOKED_CANCEL_CASE, RAW_CANCEL_CASE, REPLACEMENT_CANCEL_CASE, CONSUMPTION_CANCEL_CASE, CUSTOM_WEIGHT_CANCEL_CASE, EXTRA_WEIGHT_CANCEL_CASE) and enabled
    if (set(prep) != receipt_keys | {'foodTimer', 'foodLevel'}
            or not craft._matches(prep, dict(case=case, bagType=fluid.BAG_TYPE, bagCount=1, foodType=food_type,
                source=storage_source if bag else 'root', foodCount=1, deleted=False, anchorType='Base.WaterBottle', anchorCount=1,
                foodTimer=0, foodLevel=0))
            or not craft._ids([prep.get(key) for key in identity_keys], len(identity_keys))
            or any(not fluid._close(prep.get(key), value) for key, value in
                   dict(baseHunger=base_hunger, remaining=-.3 if smart else base_hunger, anchorAmount=1,
                        hunger=.5 if selected else .2 if smart else .8, thirst=.8).items())
            or type(prep.get('foodTypeCount')) is not int or prep['foodTypeCount'] < 1
            or not fluid._number(prep.get('anchorThirstChange')) or prep['anchorThirstChange'] >= 0):
        return ['Food preparation identity/state differs: ' + case]
    if selected and (not craft._matches(prep, dict(secondType=food_type, secondCount=1, secondSource='root', foodTypeCount=2))
                     or not fluid._close(prep.get('secondBaseHunger'), base_hunger)
                     or not fluid._close(prep.get('secondRemaining'), base_hunger)):
        return ['Food second selected preparation differs: ' + case]
    if thermal and (not craft._matches(prep, dict(cookable=True, cooked=cooked, burnt=False, rotten=False,
                                                fertilized=False, inventoryTemperature=1))
                     or not fluid._close(prep.get('heat'), 1)):
        return ['Food preparation cookable state differs: ' + case]
    if world and thermal and (not craft._matches(prep, dict(storageTemperature=1, storageCustomTemperature=0,
            storageFridge=False, storageFreezer=False, storageMicrowave=False, storageStove=False, storageTemperatureChanging=False))
            or not fluid._number(prep.get('cookingTime')) or prep['cookingTime'] != (30 if cooked else 0)):
        return ['Food preparation world thermal endpoint differs: ' + case]
    if not (world and thermal) and WORLD_THERMAL_RECEIPT_KEYS.difference({'cookingTime'}) & set(row):
        return ['Food unexpected world thermal endpoint evidence: ' + case]
    if replacement and (prep.get('replacementType') != 'Base.Toast'
                        or type(prep.get('replacementCount')) is not int or prep['replacementCount'] < 0
                        or not fluid._number(prep.get('cookingTime')) or prep['cookingTime'] != 0):
        return ['Food preparation cooking replacement state differs: ' + case]
    if consumption and (not craft._matches(prep, dict(consumptionReplacementType='Base.Bowl' if extra_weight else 'Base.TinCanEmpty', customWeight=custom_weight, extraItems=extra_weight))
                        or type(prep.get('consumptionReplacementCount')) is not int or prep['consumptionReplacementCount'] < 0
                        or not fluid._close(prep.get('foodWeight'), .62 if extra_weight else 1.1 if custom_weight else .8, 1e-5)):
        return ['Food preparation consumption replacement state differs: ' + case]
    if extra_weight and (not craft._matches(prep, dict(extraTypes=['Base.Tomato']))
            or any(not fluid._close(prep.get(key), value, 1e-5) for key, value in
                   dict(baseFoodWeight=.5, extraScriptWeight=.2, emptyWeight=.5, foodThirstChange=-.04).items())
            or type(prep.get('extraIngredientCount')) is not int or prep['extraIngredientCount'] < 0):
        return ['Food preparation extra-ingredient state differs: ' + case]
    if not extra_weight and EXTRA_WEIGHT_RECEIPT_KEYS & set(row):
        return ['Food unexpected extra-ingredient evidence: ' + case]
    if capacity_case and (not craft._matches(prep, dict(capacityFillerType='Base.Nails', capacityFillerCount=1))
            or not fluid._number(prep.get('bagCapacity')) or prep['bagCapacity'] < 1
            or not fluid._close(prep.get('bagLoad'), prep['bagCapacity'] - .1, 1e-4)
            or not fluid._close(prep.get('capacityFillerWeight'), prep['bagCapacity'] - .72, 1e-4)):
        return ['Food tight bag preparation differs: ' + case]
    if not capacity_case and CAPACITY_RECEIPT_KEYS & set(row):
        return ['Food unexpected capacity evidence: ' + case]
    if nested and (not craft._matches(prep, dict(worldBagType='Base.Bag_Schoolbag', worldBagCount=1,
                                               worldBagInStorage=True, worldBagContainerIndex=-1, worldBagCapacity=15))
            or not fluid._close(prep.get('worldBagLoad'), .3 if cooked else .2, 1e-5)
            or not fluid._close(prep.get('worldBagWeight'), 1.3 if cooked else 1.2, 1e-5)):
        return ['Food world bag ancestry/preparation differs: ' + case]
    if not nested and WORLD_BAG_RECEIPT_KEYS & set(row):
        return ['Food unexpected nested world bag evidence: ' + case]
    if world and (not craft._matches(prep, dict(storageContainerIndex=0, storageType='crate', storageCapacity=5,
                                              storageItemCount=2, storageFoodCount=1,
                                              storageFillerType='Base.Nails', storageFillerCount=1, foodTypeCount=1))
            or any(type(prep.get(key)) is not int for key in ('storageX', 'storageY', 'storageZ', 'storageObjectIndex'))
            or prep['storageObjectIndex'] < 0
            or any(not fluid._number(prep.get(key)) or prep[key] <= 0
                   for key in ('storageFoodWeight', 'storageFillerWeight'))
            or not fluid._close(prep.get('storageFoodWeight'), .1 if replacement else .3 if cooked else .2, 1e-5)
            or not fluid._close(prep.get('storageFillerWeight'),
                                5 - (prep['worldBagWeight'] if nested else prep['storageFoodWeight']) - .1 if tight else .05, 1e-5)
            or not fluid._close(prep.get('storageLoad'), (prep['worldBagWeight'] if nested else prep['storageFoodWeight']) + prep['storageFillerWeight'], 1e-5)):
        return ['Food world storage preparation differs: ' + case]
    if not world and WORLD_RECEIPT_KEYS & set(row):
        return ['Food unexpected world storage evidence: ' + case]
    if utensil and (not craft._matches(prep, dict(forkType='Base.Fork', spoonType='Base.Spoon',
            forkSource='bag' if case == UTENSIL_MOVE_CASE else 'root',
            spoonSource='root' if case == UTENSIL_MOVE_CASE else 'bag', forkCount=1, spoonCount=1))
            or type(prep.get('forkCondition')) is not int
            or (prep['forkCondition'] <= 0 if case == UTENSIL_MOVE_CASE else prep['forkCondition'] != 0)
            or type(prep.get('spoonCondition')) is not int or prep['spoonCondition'] <= 0):
        return ['Food preparation utensil identity/state differs: ' + case]
    fixed = {key: prep[key] for key in receipt_keys - {'secondRemaining', 'remaining', 'source', 'hunger', 'thirst', 'anchorAmount', 'foodCount', 'foodTypeCount', 'deleted', 'anchorThirstChange', 'heat', 'foodWeight', 'foodThirstChange', 'bagLoad', 'storageLoad', 'storageItemCount', 'storageFoodCount', 'storageFoodWeight', 'worldBagLoad', 'worldBagWeight'}}
    fixed.update(source='deleted' if depletion else 'root' if not bag or enabled and not tight else storage_source,
                 foodCount=0 if depletion else 1, foodTypeCount=prep['foodTypeCount'] - int(depletion), deleted=depletion)
    portion = (.125 if cancelled else .75) if utensil else (.375 if cancelled else .5) if smart else 1 if depletion else .5 if bag or selected else .25 if cancelled else .75
    commands = row.get('commands')
    if (smart and type(commands) is list and len(commands) == 2
            and all(type(command) is dict and fluid._number(command.get('portion')) for command in commands)):
        portion = sum(command['portion'] for index, command in enumerate(commands) if not (cancelled and index == 0))
    expected_remaining = prep['remaining'] - prep['baseHunger'] * portion if smart else prep['baseHunger'] * (1 - portion)
    if (set(receipt) != receipt_keys or not craft._matches(receipt, fixed)
            or not craft._matches(row, receipt) or type(row.get('client')) is not dict
            or set(row['client']) != receipt_keys
            or not craft._matches(row['client'], {key: receipt[key] for key in receipt_keys - {'hunger', 'thirst'}})
            or thermal and (not fluid._number(receipt.get('heat')) or not 0 <= receipt['heat'] <= 1.6)
            or consumption and not fluid._close(receipt.get('foodWeight'), .5 + .12 * (1 - portion) if extra_weight else prep['foodWeight'] if custom_weight else .2 + .6 * (1 - portion), 1e-5)
            or any(not fluid._close(row['client'].get(field), receipt.get(field), .01) for field in ('hunger', 'thirst'))
            or not fluid._close(receipt.get('remaining'), expected_remaining)
            or selected and not fluid._close(receipt.get('secondRemaining'), base_hunger * (.5 if enabled else 1))
            or not fluid._number(receipt.get('anchorAmount')) or not .49 <= receipt['anchorAmount'] <= .5001
            or not fluid._close(receipt.get('anchorThirstChange'),
                                prep['anchorThirstChange'] * receipt['anchorAmount'] / prep['anchorAmount'])):
        return ['Food authority/client identity or consumption differs: ' + case]
    if world:
        world_food_count = 0 if enabled and not tight else 1
        final_food_weight = prep['storageFoodWeight'] * (1 - portion)
        if (not craft._matches(receipt, dict(storageFoodCount=world_food_count, storageItemCount=2 if nested else 1 + world_food_count))
                or not fluid._close(receipt.get('storageFoodWeight'), final_food_weight, 1e-5)
                or not fluid._close(receipt.get('storageLoad'),
                                    prep['storageFillerWeight'] + (1 if nested else 0) + world_food_count * final_food_weight, 1e-5)):
            issues.append('Food world storage final location/load differs: ' + case)
    if nested and (not fluid._close(receipt.get('worldBagLoad'), world_food_count * final_food_weight, 1e-5)
                   or not fluid._close(receipt.get('worldBagWeight'), 1 + world_food_count * final_food_weight, 1e-5)):
        issues.append('Food world bag final load differs: ' + case)
    if capacity_case and not fluid._close(receipt.get('bagLoad'), prep['bagLoad'] - .06, 1e-4):
        issues.append('Food tight bag final load differs: ' + case)
    if extra_weight and not fluid._close(receipt.get('foodThirstChange'), -.04 * (1 - portion), 1e-5):
        issues.append('Food extra-ingredient thirst differs: ' + case)
    expected_hunger = prep['hunger'] + prep['baseHunger'] * portion * (1.3 if cooked else 1)
    if selected and enabled:
        expected_hunger += prep['secondBaseHunger'] * .5
    expected_thirst = prep['thirst'] + (prep['anchorAmount'] - receipt['anchorAmount']) * prep['anchorThirstChange'] / prep['anchorAmount']
    if extra_weight:
        expected_thirst -= .04 * portion
    if cookable and not cooked:
        # Native Base.Cabbage ThirstChange=-10 applies to each original-food fraction.
        expected_thirst -= .1 * portion
    if not fluid._close(receipt.get('hunger'), expected_hunger, .01) or not fluid._close(receipt.get('thirst'), expected_thirst, .01):
        issues.append('Food hunger or clean-water anchor effect differs: ' + case)
    if not craft._matches(row, dict(status='passed', reason=None)):
        issues.append('Food native status differs: ' + case)
    portions = [.625, .125] if utensil else [.125, .375] if smart else [.25, 1] if depletion else [.5] if bag else [.5, .25]
    if selected:
        portions = [.5, .5] if enabled else [.5]
    if type(commands) is not list or len(commands) != len(portions):
        issues.append('Food native command count differs: ' + case)
    else:
        for index, (command, fraction) in enumerate(zip(commands, portions)):
            cancel = cancelled and index == 0
            expected = dict(id=prep['foodId'], portion=fraction, baseHunger=prep['baseHunger'], dispatchRemaining=prep['remaining'],
                dispatchSource=storage_source if bag else 'root', menuDispatched=not bag, nativeDuration=464 if fraction == 1 else 232,
                progress=not cancel, cancelled=cancel, pickupObserved=bag)
            if selected and index == 1:
                expected.update(id=prep['secondId'], baseHunger=prep['secondBaseHunger'], dispatchRemaining=prep['secondRemaining'])
            if utensil:
                expected.update(useUtensil=True, utensilId=prep['forkId' if case == UTENSIL_MOVE_CASE else 'spoonId'],
                                forkId=prep['forkId'] if case == UTENSIL_MOVE_CASE else -1, spoonId=prep['spoonId'])
            if thermal:
                expected['cooked'] = cooked
            if smart:
                expected.pop('portion')
                expected.update(smartGoal=15 if index == 0 else 5,
                                servings='BulkFood.queueOne' if mode == 'toolkit' else 'ISInventoryPaneContextMenu.onEatItems',
                                menuMethod=MENU_METHOD)
            if (type(command) is not dict or set(command) != COMMAND_KEYS | ({'smartGoal', 'dispatchHunger', 'servings', 'menuMethod'} if smart else set()) | (UTENSIL_COMMAND_KEYS if utensil else set()) | (COOKABLE_COMMAND_KEYS if thermal else set())
                    or not craft._matches(command, {key: value for key, value in expected.items() if key != 'smartGoal'})
                    or thermal and (not fluid._number(command.get('dispatchHeat')) or not 0 <= command['dispatchHeat'] <= 1.6)
                    or smart and (not fluid._number(command.get('smartGoal'))
                                  or command['smartGoal'] != expected['smartGoal']
                                  or not fluid._close(command.get('dispatchHunger'), prep['hunger'], .01)
                                  or not fluid._close(command.get('portion'),
                                      (command['dispatchHunger'] - expected['smartGoal'] / 100) / -prep['baseHunger'], 1e-6))):
                issues.append('Food native target/original portion/progress/duration differs: ' + case)
    evidence = row.get('editEvidence')
    expected = dict(emptyStart=True, anchorRunning=True, anchorProgress=True, anchorDuration=460,
        contractsVerified=enabled, reordered=enabled and case in (MOVE_CASE, BAG_CASE, SMART_MOVE_CASE, UTENSIL_MOVE_CASE, COOKED_MOVE_CASE, RAW_MOVE_CASE, REPLACEMENT_MOVE_CASE, CONSUMPTION_MOVE_CASE, CUSTOM_WEIGHT_MOVE_CASE, EXTRA_WEIGHT_MOVE_CASE, EXTRA_BAG_CASE, WORLD_CASE, WORLD_BAG_CASE, WORLD_COOKED_CASE, WORLD_REPLACEMENT_CASE, WORLD_BAG_COOKED_CASE), waitingCancel=cancelled,
        moveRejected=enabled and (bag or depletion), cancelRejected=enabled and bag, manualPickup=bag,
        untouchedBefore=True, nativeDurationsUnchanged=True,
        order=[1] if bag else [1, 2] if depletion else [2] if cancelled else [2, 1] if enabled else [1, 2])
    menu_evidence = {}
    if selected:
        selected_ids = [prep['foodId'], prep['secondId']]
        expected.update(contractsVerified=False, order=[1, 2] if enabled else [1])
        menu_evidence = dict(menuMethod=MENU_METHOD, standardRows=3, selectedRows=3 if enabled else 0,
                             selectedIds=selected_ids, queuedIds=selected_ids if enabled else selected_ids[:1],
                             smartGoal=15, smartRows=1)
        expected.update(menu_evidence)
    if tight:
        expected['capacityDenied'] = enabled
    if type(evidence) is not dict or set(evidence) != FLAGS | menu_evidence.keys() | ({'weightBounds'} if extra_weight else set()) | ({'capacityDenied'} if tight else set()) | ({'pickupDuration', 'returnDuration', 'returning'} if bag else set()) | ({'denialReason'} if depletion else set()) or not craft._matches(evidence, expected):
        issues.append('Food pending native edit/order evidence differs: ' + case)
    elif extra_weight:
        values = evidence.get('weightBounds')
        keys = {name + suffix for name in ('food', 'bag', 'root') for suffix in ('Upper', 'Lower', 'Native')}
        if type(values) is not dict or set(values) != keys or any(not fluid._number(values[key]) for key in keys):
            issues.append('Food pure weight interval evidence missing: ' + case)
        elif any(not 0 <= values[name + 'Lower'] <= values[name + 'Native'] <= values[name + 'Upper']
                 or values[name + 'Upper'] - values[name + 'Native'] >= .01 for name in ('food', 'bag', 'root')):
            issues.append('Food pure weight interval excludes native load: ' + case)
        elif (not fluid._close(values['foodNative'], prep['foodWeight'], 1e-5)
              or not fluid._close(values['bagNative'], prep['bagLoad'] if capacity_case else prep['foodWeight'] if bag else 0, 1e-4)):
            issues.append('Food pure weight interval input differs: ' + case)
    elif depletion and not craft._matches(evidence, dict(denialReason='edit_resource_amount' if enabled else 'not-requested')):
        issues.append('Food depletion dependency denial differs: ' + case)
    if bag and not issues and type(evidence) is dict:
        returning = evidence.get('returning')
        if (any(not fluid._number(evidence[field]) or (evidence[field] != -1 if kind == 'mp' else evidence[field] <= 0)
                for field in ('pickupDuration', 'returnDuration'))
                or type(returning) is not dict or set(returning) != {'boundary', 'completed', 'observationFailed', 'before', 'after', 'started', 'transactionId', 'dontAdd'}
                or not craft._matches(returning, dict(boundary=True, completed=True, observationFailed=False,
                    before=storage_source if enabled and not tight else 'root', after=storage_source, started=False, transactionId=0))
                or type(returning.get('dontAdd')) is not bool):
            issues.append('Food native transfer duration/return boundary differs: ' + case)
    return issues


def verify(root, selection, catalog):
    from ..report import events
    root = Path(root)
    client = (root / 'client1-launch.log').read_text(errors='replace')
    authority = (root / 'server-launch.log').read_text(errors='replace') if selection['kind'] == 'mp' else client
    rows, raw, cases = events(client), _authority(authority), selection['cases']
    results = [row for row in rows if row['event'] == 'case']
    issues, identities, outcomes = [], [], []
    if not complete(selection, 'client1', client):
        issues.append('Missing or duplicate food completion marker')
    if [row['event'] for row in rows] != ['setup'] + ['case'] * len(cases) + ['complete']:
        issues.append('Missing, duplicate or reordered food events')
    if any(not craft._matches(row, dict(suite='food', kind=selection['kind'], mode=selection['mode'], actor='client1')) for row in rows):
        issues.append('Food event context differs')
    if [row.get('id') for row in results] != cases:
        issues.append('Food case selection/order differs')
    for event, expected in [('setup', dict(cases=cases, expected=len(cases), queueEnabled=selection['mode'] == 'toolkit', nativeDurations=True)),
                            ('complete', dict(cases=cases, expected=len(cases), performed=len(cases), failed=0, skipped=0))]:
        records = [row for row in rows if row['event'] == event]
        if len(records) != 1 or not craft._matches(records[0], expected):
            issues.append('Food ' + event + ' evidence differs')
    if [(marker, value.get('case')) for marker, value in raw] != [(marker, case) for case in cases for marker in ('PREPARED', 'VERIFIED')]:
        issues.append('Missing, duplicate or reordered food authority')
    for case in cases:
        row = next((row for row in results if row.get('id') == case), {})
        prep = next((value for marker, value in raw if marker == 'PREPARED' and value.get('case') == case), {})
        receipt = next((value for marker, value in raw if marker == 'VERIFIED' and value.get('case') == case), {})
        case_issues = _case(case, row, prep, receipt, selection['kind'], selection['mode'])
        issues.extend(case_issues)
        identity_fields = ['bagId', 'foodId', 'anchorId']
        if case == SELECTED_CASE: identity_fields += ['secondId']
        if case in FULL_CASES: identity_fields += ['tailId', 'fixtureOutputId']
        if case in UTENSIL_CASES: identity_fields += ['forkId', 'spoonId']
        if case == EXTRA_CAPACITY_CASE: identity_fields += ['capacityFillerId']
        if case in ALL_WORLD_CASES: identity_fields += ['storageFillerId']
        if case in WORLD_BAG_CASES: identity_fields += ['worldBagId']
        identities += [prep.get(field) for field in identity_fields]
        outcome = {key: row.get(key) for key in RECEIPT_KEYS | (SELECTED_RECEIPT_KEYS if case == SELECTED_CASE else set()) | (FULL_RECEIPT_KEYS if case in FULL_CASES else set()) | (UTENSIL_RECEIPT_KEYS if case in UTENSIL_CASES else set()) | (COOKABLE_RECEIPT_KEYS if case in (*ALL_COOKABLE_CASES, *ALL_REPLACEMENT_CASES) else set()) | (REPLACEMENT_RECEIPT_KEYS if case in ALL_REPLACEMENT_CASES else set()) | (CONSUMPTION_RECEIPT_KEYS if case in (*CONSUMPTION_CASES, *CUSTOM_WEIGHT_CASES, *EXTRA_WEIGHT_CASES) else set()) | (EXTRA_WEIGHT_RECEIPT_KEYS if case in EXTRA_WEIGHT_CASES else set()) | (CAPACITY_RECEIPT_KEYS if case == EXTRA_CAPACITY_CASE else set()) | (WORLD_RECEIPT_KEYS if case in ALL_WORLD_CASES else set()) | (WORLD_BAG_RECEIPT_KEYS if case in WORLD_BAG_CASES else set()) | (WORLD_THERMAL_RECEIPT_KEYS if case in (*WORLD_THERMAL_CASES, WORLD_BAG_COOKED_CASE) else set()) | {'commands', 'editEvidence', 'client'}}
        outcome.update(effectsVerified=not case_issues, pendingRequestsVerified=not case_issues, pendingEditsVerified=not case_issues and selection['mode'] == 'toolkit' and case != SELECTED_CASE,
                       serverAuthorityVerified=not case_issues and selection['kind'] == 'mp')
        outcomes.append(dict(actor='client1', case=case, outcome=outcome))
    if not craft._ids(identities):
        issues.append('Food fixture identities overlap between cases')
    if '[QUEUE_TEST] FAIL ' in client or '[QUEUE_TEST] FAIL ' in authority:
        issues.append('Native food fixture failed')
    for outcome in outcomes:
        outcome.update(status='failed' if issues else 'passed', reason='; '.join(issues))
    return {'issues': issues, 'outcomes': outcomes, 'evidence': {'limits': [
        'Base.Cereal native/public EatSmart, Base.OatsRaw native utensils, cooked Base.ChickenFillet and raw cookable Base.Cabbage pending edits only; full selected mod set, real native actions and durations.',
        'Callback-driven menu dispatch does not establish physical input or visual correctness.',
        'Cold Base.BreadSlices keeps ReplaceOnCooked dormant with zero cooking time and unchanged Base.Toast count; no active or hot cooking or callback coverage.',
        'Partial Base.CannedPeachesOpen keeps its original identity and empty-can count; ordinary weight decreases, explicit custom actualWeight stays constant. No full depletion or evolved-ingredient coverage.',
        'Adjacent anchored world crate pickup/half-eat/return checks exact storage identity, filler and combined root/world counts; SP-only Schoolbag ancestry and ancestor capacity are checked separately; native MP ContainerID cannot address the nested bag. No world mutation coverage.',
        'Root full replacement checks exact deletion, one new plain Base.RoastingPan or Base.TinCanEmpty with one empty native FluidContainer, retained existing output IDs, two independent water actions and native start/completion order; no full-food transfer prefixes.',
        'No OnEat, smoking, utensil transfers, active eating cancellation or WAN coverage.']}}


def _full_case(case, row, prep, receipt, mode):
    """Full replacement receipts cannot borrow partial-food or client-only evidence."""
    enabled = mode == 'toolkit'
    spec = FULL_SPECS[case]
    cancelled = enabled and case in (FULL_CANCEL_CASE, FLUID_FULL_CANCEL_CASE)
    quarter = case in (FULL_QUARTER_CASE, FLUID_FULL_QUARTER_CASE)
    keys = RECEIPT_KEYS | FULL_RECEIPT_KEYS
    ids = ['bagId', 'foodId', 'anchorId', 'tailId', 'fixtureOutputId']
    expected_prep = dict(case=case, bagType=fluid.BAG_TYPE, bagCount=1,
                         foodType=spec['foodType'], source='root', foodCount=1, deleted=False,
                         anchorType='Base.WaterBottle', anchorCount=1, tailType='Base.WaterBottle', tailCount=1,
                         sourceFood=True, sourcePlain=True, consumptionReplacementType=spec['outputType'],
                         foodTimer=0, foodLevel=0)
    if (set(prep) != keys | {'foodTimer', 'foodLevel'} or not craft._matches(prep, expected_prep)
            or not craft._ids([prep.get(key) for key in ids], len(ids))
            or type(prep.get('foodTypeCount')) is not int or prep['foodTypeCount'] < 1
            or any(not fluid._close(prep.get(key), value, 1e-5) for key, value in
                   dict(baseHunger=spec['baseHunger'], remaining=spec['baseHunger'], foodWeight=spec['foodWeight'], anchorAmount=1, tailAmount=1,
                        anchorThirstChange=-.5, tailThirstChange=-.5, hunger=.8, thirst=.8).items())):
        return ['Full food preparation identity/provenance differs: ' + case]

    def outputs(value):
        rows = value.get('outputs')
        has_fluid = spec['capacity'] > 0
        expected = dict(type=spec['outputType'], normal=True, fluid=has_fluid, root=True, scriptSafe=True,
                        componentCount=int(has_fluid), fluidCount=int(has_fluid), initialFluidCount=0,
                        fluidOwner=has_fluid, fluidEmpty=True)
        fields = set(expected) | {'id', 'weight', 'fluidOwnerId', 'fluidAmount', 'fluidCapacity'}
        return (type(rows) is list and type(value.get('outputCount')) is int and value['outputCount'] == len(rows)
                and all(type(output) is dict and set(output) == fields
                        and craft._matches(output, expected)
                        and type(output.get('componentCount')) is int and type(output.get('fluidCount')) is int
                        and type(output.get('initialFluidCount')) is int
                        and output.get('fluidOwnerId') == (output.get('id') if has_fluid else -1)
                        and type(output.get('fluidOwnerId')) is int
                        and fluid._close(output.get('weight'), spec['outputWeight'], 1e-5)
                        and fluid._number(output.get('fluidAmount')) and output['fluidAmount'] == 0
                        and fluid._close(output.get('fluidCapacity'), spec['capacity'], 1e-5) for output in rows)
                and craft._ids([output.get('id') for output in rows])
                and [output['id'] for output in rows] == sorted(output['id'] for output in rows))

    if (not outputs(prep) or prep['outputCount'] < 1
            or prep['fixtureOutputId'] not in [output['id'] for output in prep['outputs']]
            or set(output['id'] for output in prep['outputs']) & {prep[key] for key in ids if key != 'fixtureOutputId'}):
        return ['Full food pre-existing output identities/provenance differ: ' + case]
    deleted = not cancelled
    dynamic = {'remaining', 'source', 'foodCount', 'foodTypeCount', 'deleted', 'hunger', 'thirst',
               'anchorAmount', 'anchorThirstChange', 'tailAmount', 'tailThirstChange', 'outputs', 'outputCount',
               'foodWeight', 'sourceFood', 'sourcePlain'}
    fixed = {key: prep[key] for key in keys - dynamic}
    fixed.update(source='deleted' if deleted else 'root', foodCount=0 if deleted else 1,
                 foodTypeCount=prep['foodTypeCount'] - int(deleted), deleted=deleted,
                 sourceFood=not deleted, sourcePlain=not deleted)
    if (set(receipt) != keys or not craft._matches(receipt, fixed) or not craft._matches(row, receipt)
            or type(row.get('client')) is not dict or set(row['client']) != keys
            or not craft._matches(row['client'], {key: receipt[key] for key in keys - {'hunger', 'thirst'}})
            or any(not fluid._close(row['client'].get(key), receipt.get(key), .01) for key in ('hunger', 'thirst'))
            or not fluid._close(receipt.get('remaining'), 0 if deleted else spec['baseHunger'])
            or not fluid._close(receipt.get('foodWeight'), 0 if deleted else spec['foodWeight'], 1e-5)
            or not outputs(receipt)):
        return ['Full food exact original/client/output receipt differs: ' + case]
    old = {output['id']: output for output in prep['outputs']}
    final = {output['id']: output for output in receipt['outputs']}
    new_ids = set(final) - set(old)
    if (not set(old) <= set(final) or any(not craft._matches(final[key], output) for key, output in old.items())
            or len(new_ids) != int(deleted) or new_ids & {prep[key] for key in ids}
            or receipt['outputCount'] != prep['outputCount'] + int(deleted)):
        return ['Full food retained/new output identities differ: ' + case]
    for prefix in ('anchor', 'tail'):
        amount = receipt.get(prefix + 'Amount')
        if (not fluid._number(amount) or not .49 <= amount <= .5001
                or not fluid._close(receipt.get(prefix + 'ThirstChange'), -.5 * amount)):
            return ['Full food independent clean-water amount/property differs: ' + case]
    thirst = .8 - .5 * ((1 - receipt['anchorAmount']) + (1 - receipt['tailAmount']))
    if (not fluid._close(receipt.get('hunger'), .8 if cancelled else .8 + spec['baseHunger'], .01)
            or not fluid._close(receipt.get('thirst'), thirst, .01)):
        return ['Full food hunger/two-water effects differ: ' + case]
    portions = [.25, 1, .5] if quarter else [1, .5]
    commands = row.get('commands')
    if type(commands) is not list or len(commands) != len(portions):
        return ['Full food native command count differs: ' + case]
    for index, (command, portion) in enumerate(zip(commands, portions)):
        tail = index == len(portions) - 1
        expected = dict(id=prep['tailId' if tail else 'foodId'], portion=portion,
                        baseHunger=0 if tail else prep['baseHunger'], dispatchRemaining=0 if tail else prep['remaining'],
                        dispatchSource='root', menuDispatched=not tail, nativeDuration=460 if tail else 232,
                        progress=not (cancelled and not tail), cancelled=cancelled and not tail, pickupObserved=False)
        if type(command) is not dict or set(command) != COMMAND_KEYS or not craft._matches(command, expected):
            return ['Full food native captured portion/progress/duration differs: ' + case]
    order = [1, 2, 3] if quarter else [2] if cancelled else [2, 1] if enabled and case in (FULL_MOVE_CASE, FLUID_FULL_MOVE_CASE) else [1, 2]
    labels = ['anchor'] + [('quarter', 'full', 'tail')[index - 1] if quarter else ('full', 'tail')[index - 1] for index in order]
    evidence = row.get('editEvidence')
    expected = dict(emptyStart=True, anchorRunning=True, anchorProgress=True, anchorDuration=460,
                    contractsVerified=enabled, reordered=enabled and case in (FULL_MOVE_CASE, FLUID_FULL_MOVE_CASE),
                    waitingCancel=cancelled, moveRejected=enabled and quarter, cancelRejected=False, manualPickup=False,
                    untouchedBefore=True, nativeDurationsUnchanged=True, order=order,
                    startOrder=labels, completionOrder=labels,
                    denialReason='edit_resource_amount' if enabled and quarter else 'not-requested')
    if (type(evidence) is not dict or set(evidence) != FLAGS | {'startOrder', 'completionOrder', 'denialReason'}
            or not craft._matches(evidence, expected) or not craft._matches(row, dict(status='passed', reason=None))):
        return ['Full food pending edit/native start-completion order differs: ' + case]
    return []
