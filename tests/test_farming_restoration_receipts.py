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
    elif case == 'farming-remove': quantity = {}
    else:
        use = .125 if case == 'farming-fertilize' else .25 if case == 'farming-compost' else v.binary32(.1)
        quantity = dict(uses=round(1/use), delta=1, useDelta=use)
    items = [item(1, v.TYPES[case], 'root' if v.water(case) else 'bag', **quantity),
             item(2, v.TYPES[case], 'other', **quantity), item(3, 'Base.WaterBottle', 'root', amount=1)]
    items.append(item(4, 'Base.Book', 'root'))
    items.append(item(5, 'Base.Pencil', 'root'))
    before = dict(case=case, bagId=90, otherBagId=91, worn=True, otherWorn=True,
                  primary=ids['primaryId'], secondary=5, items=items,
                  plant=dict(state='seeded', type='Tomato', water=40, fertilizer=0, compost=False, mildew=30, flies=30))
    ids['baseline'] = before
    result = copy.deepcopy(before); result['authority'] = True; result['items'][2]['amount'] = 0
    if v.water(case):
        water_uses = 2 if kind == 'mp' else 1
        result['items'][0]['amount'] = 1 - .2 * water_uses; result['plant']['water'] = 40 + 10 * water_uses
        if case == 'farming-water-control': result['primary'] = ids['inputId']
    elif case == 'farming-remove': result['plant'] = False
    else:
        result['items'][0]['uses'] -= 1
        result['items'][0]['delta'] = v.binary32(result['items'][0]['uses'] * quantity['useDelta'])
        if case == 'farming-fertilize': result['plant']['fertilizer'] = 1
        elif case == 'farming-compost': result['plant']['compost'] = True
        else: result['plant']['mildew' if case == 'farming-cure-mildew' else 'flies'] = 20
    def move(source, destination):
        return dict(itemId=1, source=source, destination=destination, progress=True, nativeRef='native:move',
                    performed=True, startedSourceCount=1, startedDestinationCount=0, finishSourceCount=0, finishDestinationCount=1)
    row = dict(case=case, before=before, producer='ISFarmingMenu.doFarmingMenu2/' + v.CALLBACKS[case],
               bodyType=v.BODY[case], bodyItemId=1, selectedInputId=1, menuExact=True,
               menuSource='client/Farming/ISUI/ISFarmingMenu.lua', pocketWater=v.water(case),
               bodyProgress=True, tailProgress=True, bodyDuration=100, editor=True, editorTicks=3,
               diagnostics=dict(blocked=[], transfers=[] if v.water(case) else [move('bag', 'root'), move('root', 'bag')]),
               authority=result, after={k: x for k, x in result.items() if k != 'authority'})
    if case == 'farming-water-control':
        row['control'] = dict(entrypoint='RestorationContext.setRestoration', source='client/PZSurvivorToolkit/RestorationContext.lua',
                              before=True, during=False, after=True)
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
        for case in v.CASES:
            ids, result, _ = fixture(case)
            if case == 'farming-remove': continue
            wrong = copy.deepcopy(result); wrong['items'][0] = copy.deepcopy(ids['baseline']['items'][0])
            self.assertTrue(v.result_errors(ids, wrong, authority=True))
            wrong = copy.deepcopy(result); wrong['plant'] = copy.deepcopy(ids['baseline']['plant'])
            self.assertTrue(v.result_errors(ids, wrong, authority=True))

    def test_native_world_target_and_decoy_remain_exact(self):
        for case in v.CASES:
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
