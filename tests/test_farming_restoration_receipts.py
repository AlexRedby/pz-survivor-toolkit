"""Farming receipts reject unpaid effects, false loans and wrong exact origins."""
import copy
import unittest
from tools.queue_checks.adapters import farming_restoration_verifier as v
from tools.queue_checks.adapters import mod_tool_restoration_verifier as bank
from tools.queue_checks.adapters import mod_tool_restoration as adapter


def fixture(case, kind='sp'):
    def item(ident, kind, origin, **extra):
        return dict(id=ident, type=kind, container=origin, favorite=True, count=1, condition=10, **extra)
    ids = dict(case=case, kind=kind, bagId=90, otherBagId=91, inputId=1, decoyId=2, tailId=3,
               primaryId=4, secondaryId=5,
               skill=0, waterDose=.2, farm=dict(x=100, y=100, z=0))
    if v.water(case): quantity = dict(amount=1)
    elif case in ('farming-remove', 'farming-dig'): quantity = {}
    else:
        use = .125 if case == 'farming-fertilize' else .25 if case in ('farming-compost', 'farming-compost-last-use', 'farming-add-compost') else v.binary32(.1)
        quantity = dict(uses=round(1/use), delta=1, useDelta=use)
    items = [item(1, v.TYPES[case], 'root' if v.water(case) else 'bag', **quantity),
             item(2, v.TYPES[case], 'other', **quantity), item(3, 'Base.WaterBottle', 'root', amount=1)]
    if case == 'farming-compost-last-use': items[0].update(uses=1, delta=quantity['useDelta'])
    if case == 'farming-water-cancel-choice':
        ids['manualId'] = 6; items.append(item(6, 'Base.Magazine', 'root'))
    if case == 'farming-add-compost': ids['composter'] = dict(x=100, y=100, z=0, index=1)
    items.append(item(4, 'Base.Book', 'root'))
    items.append(item(5, 'Base.Pencil', 'root'))
    before = dict(case=case, bagId=90, otherBagId=91, worn=True, otherWorn=True,
                  primary=ids['primaryId'], secondary=5, items=items,
                  plant=v.plant_seed(case), compostLevel=97.5 if case == 'farming-add-compost' else False)
    ids['baseline'] = before
    result = copy.deepcopy(before); result['authority'] = True; result['items'][2]['amount'] = 1 if case in v.CANCEL else 0
    if v.water(case):
        water_uses = 2 if kind == 'mp' and case not in v.CANCEL else 1
        result['items'][0]['amount'] = 1 - .2 * water_uses; result['plant']['water'] = 40 + 10 * water_uses
        if case in ('farming-water-control', 'farming-water-cancel'): result['primary'] = ids['inputId']
        elif case == 'farming-water-cancel-choice': result['primary'] = ids['manualId']
    elif case == 'farming-remove': result['plant'] = False
    elif case == 'farming-dig': result['plant'] = dict(state='plow', type='none', water=0, fertilizer=0, compost=False, mildew=0, flies=0)
    else:
        result['items'][0]['uses'] -= 1
        result['items'][0]['delta'] = v.binary32(result['items'][0]['uses'] * quantity['useDelta'])
        if case == 'farming-fertilize': result['plant']['fertilizer'] = 1
        elif case in ('farming-compost', 'farming-compost-last-use'): result['plant']['compost'] = True
        elif case == 'farming-add-compost': result['compostLevel'] = 100
        else: result['plant']['mildew' if case == 'farming-cure-mildew' else 'flies'] = 20
    if case == 'farming-compost-last-use': result['items'][0] = item(7, 'Base.EmptySandbag', 'root')
    def move(source, destination):
        return dict(itemId=1, source=source, destination=destination, progress=True, nativeRef='native:move',
                    performed=True, startedSourceCount=1, startedDestinationCount=0, finishSourceCount=0, finishDestinationCount=1)
    row = dict(case=case, before=before, producer=v.producer(case),
               bodyType=v.BODY[case], bodyItemId=1, selectedInputId=1, menuExact=True,
               menuSource='client/ISUI/ISWorldObjectContextMenu.lua' if case == 'farming-add-compost' else 'client/Farming/ISUI/ISFarmingMenu.lua', pocketWater=v.water(case),
               bodyProgress=True, tailProgress=case not in v.CANCEL, bodyDuration=100, editor=True, editorTicks=3,
               diagnostics=dict(blocked=[], transfers=[] if v.water(case) else [move('bag', 'root'), move('root', 'bag')]),
               authority=result, after={k: x for k, x in result.items() if k != 'authority'})
    if case == 'farming-water-control':
        row['control'] = dict(entrypoint='RestorationContext.setRestoration', source='client/PZSurvivorToolkit/RestorationContext.lua',
                              before=True, during=False, after=True)
    if case == 'farming-add-compost': row['getUp'] = dict(source='client/ISUI/ISContextMenu.lua', callbackSource=row['menuSource'], progressed=True)
    if case == 'farming-dig': row['cursor'] = dict(source='server/Farming/BuildingObjects/farmingPlot.lua', inputId=1, x=100, y=100, z=0, valid=True)
    if case == 'farming-compost-last-use':
        row.update(replacement=dict(inputId=1, outputId=7, source='shared/Farming/TimedActions/ISFertilizeAction.lua'), bodyCommitted=True)
        row['diagnostics']['transfers'].pop()
    if case in v.CANCEL:
        stopped = copy.deepcopy(before); stopped['primary'] = 1; stopped['items'][0]['amount'] = .8; stopped['plant']['water'] = 50
        row.update(forceReequip=case != 'farming-water-cancel', canceled=True, cancelEntrypoint='ISBaseTimedAction.forceStop',
                   cancelStopSource='shared/Farming/TimedActions/ISWaterPlantAction.lua', cancelDelta=.34, cancelUses=3, cancelUsesUsed=1,
                   cancelRemaining=2, cancelNativeRef='native:watering', nativeStop=True, nativeDrained=True, nativeStopCleanup=True,
                   bodyCommitted=False, cancelBefore=stopped, cancelReceipts=[])
        if kind == 'mp':
            row['cancelStarted'] = dict(protocol=1, player=0, transaction=1, kind='ISWaterPlantAction', token='a' * 36, state='started')
            row['cancelReceipts'] = [dict(row['cancelStarted'], state='canceled')]
        if case == 'farming-water-cancel-choice':
            row['manualChoice'] = dict(inputId=6, producer='ISInventoryPaneContextMenu.createMenu/OnPrimaryWeapon',
                                       source='client/ISUI/ISInventoryPaneContextMenu.lua', afterNativeStop=True, started=True)
    return ids, result, row


class FarmingReceipts(unittest.TestCase):
    def test_native_water_mode_cost_is_identical_with_restoration_enabled_or_disabled(self):
        for kind, amount, water in [('sp', .8, 50), ('mp', .6, 60)]:
            paid = []
            for case in ('farming-water', 'farming-water-control'):
                ids, result, row = fixture(case, kind)
                self.assertEqual([], v.seed_errors(ids))
                self.assertEqual([], v.result_errors(ids, result, authority=True))
                self.assertEqual([], v.evidence_errors(row, ids, {'kind': kind}))
                self.assertAlmostEqual(amount, result['items'][0]['amount'])
                self.assertEqual(water, result['plant']['water'])
                paid.append((result['items'][0]['amount'], result['plant']['water']))
                wrong = copy.deepcopy(result); wrong['items'][0]['amount'] = .6 if kind == 'sp' else .8
                self.assertTrue(v.result_errors(ids, wrong, authority=True))
                wrong = copy.deepcopy(result); wrong['plant']['water'] = 60 if kind == 'sp' else 50
                self.assertTrue(v.result_errors(ids, wrong, authority=True))
                self.assertTrue(v.evidence_errors(row, ids, {'kind': 'sp' if kind == 'mp' else 'mp'}))
            self.assertEqual(paid[0], paid[1])

    def test_native_water_control_requires_real_preference_off_then_restored(self):
        ids, result, row = fixture('farming-water-control', 'mp')
        for mutate in (lambda r: r['control'].update(during=True), lambda r: r['control'].update(before=False),
                       lambda r: r['control'].update(after=False), lambda r: r['control'].update(source='foreign.lua'),
                       lambda r: r['control'].update(entrypoint='invented'), lambda r: r.pop('control')):
            wrong = copy.deepcopy(row); mutate(wrong)
            self.assertTrue(v.evidence_errors(wrong, ids, {'kind': 'mp'}))
        wrong = copy.deepcopy(result); wrong['primary'] = ids['primaryId']
        self.assertTrue(v.result_errors(ids, wrong, authority=True))

    def test_grouped_bank_accepts_real_menu_effect_and_exact_paid_return(self):
        for case in v.CASES:
            with self.subTest(case=case):
                self.assertIn(case, adapter.CASES)
                ids, result, row = fixture(case)
                self.assertEqual([], bank.seed_errors(ids))
                self.assertEqual([], bank.result_errors(ids, result, authority=True))
                self.assertEqual([], bank.evidence_errors(row, ids, {'options': {}}))

    def test_plant_effect_cannot_substitute_for_exact_input_payment(self):
        for case in v.BASE_CASES:
            ids, result, _ = fixture(case)
            if case == 'farming-remove': continue
            wrong = copy.deepcopy(result); wrong['items'][0] = copy.deepcopy(ids['baseline']['items'][0])
            self.assertTrue(v.result_errors(ids, wrong, authority=True))
            wrong = copy.deepcopy(result); wrong['plant'] = copy.deepcopy(ids['baseline']['plant'])
            self.assertTrue(v.result_errors(ids, wrong, authority=True))

    def test_native_world_target_and_decoy_remain_exact(self):
        for case in v.BASE_CASES:
            ids, result, _ = fixture(case)
            for mutate in (lambda r: r['items'][0].update(container='other'),
                           lambda r: r['items'][1].update(container='bag'),
                           lambda r: r['items'][1].update(count=2),
                           lambda r: r['items'][0].update(favorite=False),
                           lambda r: r.update(primary=False),
                           lambda r: r['items'][2].update(amount=1),
                           lambda r: r['items'].append(copy.deepcopy(r['items'][0]))):
                wrong = copy.deepcopy(result); mutate(wrong)
                self.assertTrue(v.result_errors(ids, wrong, authority=True))
            wrong = copy.deepcopy(ids); wrong['baseline']['plant']['water'] = 50
            self.assertTrue(v.seed_errors(wrong))
        ids, result, _ = fixture('farming-cure-mildew'); result['plant'].update(mildew=30, flies=20)
        self.assertTrue(v.result_errors(ids, result, authority=True))
        ids, result, _ = fixture('farming-remove'); result['plant'] = copy.deepcopy(ids['baseline']['plant'])
        self.assertTrue(v.result_errors(ids, result, authority=True))

    def test_evidence_requires_genuine_native_menu_body_and_reverse_loan(self):
        ids, _, row = fixture('farming-fertilize')
        for mutate in (lambda r: r.update(menuExact=False), lambda r: r.update(menuSource='foreign.lua'),
                       lambda r: r.update(bodyItemId=2), lambda r: r.update(selectedInputId=2),
                       lambda r: r.update(bodyProgress=False), lambda r: r.update(tailProgress=False),
                       lambda r: r.update(bodyDuration=1), lambda r: r.update(pocketWater=True),
                       lambda r: r['diagnostics']['transfers'].pop(),
                       lambda r: r['diagnostics']['transfers'][0].update(performed=False),
                       lambda r: r['diagnostics']['transfers'][1].update(destination='foreign'),
                       lambda r: r['diagnostics']['transfers'].append(copy.deepcopy(r['diagnostics']['transfers'][0]))):
            wrong = copy.deepcopy(row); mutate(wrong)
            self.assertTrue(v.evidence_errors(wrong, ids, {'options': {}}))

    def test_native_water_menu_is_a_pocket_control_without_invented_pickup(self):
        ids, _, row = fixture('farming-water')
        wrong = copy.deepcopy(ids); wrong['baseline']['items'][0]['container'] = 'bag'
        self.assertTrue(v.seed_errors(wrong))
        wrong = copy.deepcopy(row); wrong['diagnostics']['transfers'].append(dict(itemId=1, source='bag', destination='root', progress=True))
        self.assertTrue(v.evidence_errors(wrong, ids, {'options': {}}))
        wrong = copy.deepcopy(ids); wrong['waterDose'] = .1
        self.assertTrue(v.seed_errors(wrong))
        ids, result, _ = fixture('farming-fertilize'); result['items'][0]['uses'] -= 1
        self.assertTrue(v.result_errors(ids, result, authority=True))


class FarmingCompletionReceipts(unittest.TestCase):
    def test_new_native_paths_require_exact_world_target_and_input_owner(self):
        for case in ('farming-dig', 'farming-add-compost', 'farming-compost-last-use'):
            ids, result, row = fixture(case)
            self.assertEqual([], bank.seed_errors(ids))
            self.assertEqual([], bank.result_errors(ids, result, authority=True))
            self.assertEqual([], bank.evidence_errors(row, ids, {'kind': 'sp'}))
            for mutate in (lambda r: r['items'][1].update(container='root'),
                           lambda r: r['items'][1].update(favorite=False),
                           lambda r: r.update(primary=1), lambda r: r.update(plant=ids['baseline']['plant'])):
                wrong = copy.deepcopy(result); mutate(wrong)
                if wrong != result: self.assertTrue(bank.result_errors(ids, wrong, authority=True))
        ids, result, row = fixture('farming-add-compost')
        for level in (97.5, 102.5, False):
            wrong = copy.deepcopy(result); wrong['compostLevel'] = level
            self.assertTrue(v.result_errors(ids, wrong, authority=True))
        for mutate in (lambda r: r.update(menuSource='client/Farming/ISUI/ISFarmingMenu.lua'),
                       lambda r: r.pop('getUp'), lambda r: r['getUp'].update(progressed=False),
                       lambda r: r['getUp'].update(callbackSource='foreign.lua')):
            wrong = copy.deepcopy(row); mutate(wrong)
            self.assertTrue(v.evidence_errors(wrong, ids, {}))

    def test_dig_must_use_real_valid_exact_cursor_create(self):
        ids, _, row = fixture('farming-dig')
        for mutate in (lambda r: r.pop('cursor'), lambda r: r['cursor'].update(valid=False),
                       lambda r: r['cursor'].update(x=101), lambda r: r['cursor'].update(inputId=2),
                       lambda r: r['cursor'].update(source='foreign.lua'),
                       lambda r: r.update(producer='ISFarmingMenu.onPlow')):
            wrong = copy.deepcopy(row); mutate(wrong)
            self.assertTrue(v.evidence_errors(wrong, ids, {}))

    def test_final_use_requires_original_gone_and_exact_native_pocket_replacement(self):
        ids, result, row = fixture('farming-compost-last-use')
        for mutate in (lambda r: r['items'][0].update(container='bag'),
                       lambda r: r['items'][0].update(type='Base.CompostBag'),
                       lambda r: r['items'][0].update(id=ids['inputId']),
                       lambda r: r['items'].append(copy.deepcopy(ids['baseline']['items'][0])),
                       lambda r: r['items'].pop(0)):
            wrong = copy.deepcopy(result); mutate(wrong)
            self.assertTrue(v.result_errors(ids, wrong, authority=True))
        for mutate in (lambda r: r['replacement'].update(outputId=2), lambda r: r.update(bodyCommitted=False),
                       lambda r: r['replacement'].update(source='foreign.lua'),
                       lambda r: r['diagnostics']['transfers'].append(copy.deepcopy(r['diagnostics']['transfers'][0])),
                       lambda r: r['diagnostics']['transfers'][0].update(performed=False)):
            wrong = copy.deepcopy(row); mutate(wrong)
            self.assertTrue(v.evidence_errors(wrong, ids, {}))

    def test_cancel_keeps_only_the_first_paid_step_and_honors_force_and_later_choice(self):
        for kind in ('sp', 'mp'):
            for case in v.CANCEL:
                ids, result, row = fixture(case, kind)
                self.assertEqual([], v.seed_errors(ids))
                self.assertEqual([], v.result_errors(ids, result, authority=True))
                self.assertEqual([], v.evidence_errors(row, ids, {'kind': kind}))
                pending_water = copy.deepcopy(row)
                pending_water['cancelBefore']['plant']['water'] = ids['baseline']['plant']['water']
                self.assertEqual([], v.evidence_errors(pending_water, ids, {'kind': kind}))
                for mutate in (lambda r: r['items'][0].update(amount=1),
                               lambda r: r['items'][0].update(amount=.6),
                               lambda r: r['plant'].update(water=40), lambda r: r['plant'].update(water=60),
                               lambda r: r['items'][2].update(amount=0),
                               lambda r: r.update(primary=2)):
                    wrong = copy.deepcopy(result); mutate(wrong)
                    self.assertTrue(v.result_errors(ids, wrong, authority=True))
                for mutate in (lambda r: r.update(forceReequip=not r['forceReequip']),
                               lambda r: r.update(cancelUsesUsed=0), lambda r: r.update(cancelUsesUsed=2),
                               lambda r: r.update(cancelRemaining=0), lambda r: r.update(cancelDelta=.7),
                               lambda r: r.update(bodyCommitted=True), lambda r: r.update(tailProgress=True),
                               lambda r: r.update(nativeDrained=False),
                               lambda r: r['cancelBefore']['plant'].update(water=60),
                               lambda r: r['cancelBefore']['items'][0].update(amount=1)):
                    wrong = copy.deepcopy(row); mutate(wrong)
                    self.assertTrue(v.evidence_errors(wrong, ids, {'kind': kind}))
                if kind == 'mp':
                    wrong = copy.deepcopy(row); wrong['cancelReceipts'][0]['token'] = 'b' * 36
                    self.assertTrue(v.evidence_errors(wrong, ids, {'kind': kind}))
        ids, _, row = fixture('farming-water-cancel-choice')
        for mutate in (lambda r: r.pop('manualChoice'), lambda r: r['manualChoice'].update(started=False),
                       lambda r: r['manualChoice'].update(inputId=2),
                       lambda r: r['manualChoice'].update(afterNativeStop=False)):
            wrong = copy.deepcopy(row); mutate(wrong)
            self.assertTrue(v.evidence_errors(wrong, ids, {'kind': 'sp'}))
