"""Receipt validation only; these tests do not emulate the engine hook/UI."""
from copy import deepcopy
import unittest

from tools.queue_checks.adapters import hook_restoration_verifier as verifier
from tools.queue_checks.adapters.mod_tool_restoration_verifier import same_physical_rows
from tools.queue_checks.adapters.mod_tool_restoration_verifier import result_errors as delegated_result_errors


def fixture(case='animal-hook-hide', *, host=False):
    ids = dict(case=case, host=host, bagId=101, primaryId=102, secondaryId=103,
               tailId=104, toolId=105, targetId=106, animalSize=1, meatRatio=1, butcheringLevel=0)
    before = dict(case=case, hook=True, present=True, target=106, carcass='cowholstein',
                  leather=True, skinned=False, head=True, headless=False, parts=True, blood=2,
                  removingBlood=False, primary=102, secondary=103, worn=True, tool=105,
                  type='Base.HuntingKnife', condition=10, source='bag', vessel=False,
                  vesselRoot=False, vesselAmount=False, vesselFluid=False, tailAmount=1, products=[])
    if case == 'animal-hook-bleed-vessel':
        ids['vesselId'] = 107
        before.update(vessel=107, vesselRoot=True, vesselAmount=0)
    ids['baseline'] = deepcopy(before)
    final = deepcopy(before)
    final['tailAmount'] = 0
    if case == 'animal-hook-hide':
        final.update(leather=False, skinned=True)
        final['products'] = [dict(id=201, type='Base.CowLeather_Holstein_Full', root=True, hunger=False, weight=2)]
    elif case == 'animal-hook-head':
        final.update(head=False, headless=True)
        final['products'] = [dict(id=201, type='Base.Cow_Head_Holstein', root=True, hunger=-.2, weight=2)]
    elif case == 'animal-hook-meat':
        final.update(parts=False, blood=0)
        final['products'] = [dict(id=200+index, type=kind, root=True,
                                  hunger=-.1 if kind != 'Base.AnimalSinew' else False, weight=.2)
                             for index, kind in enumerate(['Base.Steak'] * 30 + ['Base.Beef'] * 30 + ['Base.AnimalSinew'] * 10)]
    elif case.startswith('animal-hook-bleed'):
        final['blood'] = 0
        if case == 'animal-hook-bleed-vessel':
            final.update(vesselAmount=2, vesselFluid='AnimalBlood')
    elif case == 'animal-hook-stop':
        final.update(primary=105, source='root', tailAmount=1)
    producer, body = verifier.PROFILES[case]
    transfer = dict(itemId=105, source='bag', destination='root', nativeRef='native-pickup', performed=True,
                    startedSourceCount=1, startedDestinationCount=0, finishSourceCount=0, finishDestinationCount=1)
    transfers = [transfer]
    if case != 'animal-hook-stop':
        transfers.append(dict(transfer, source='root', destination='bag', nativeRef='native-return'))
    row = dict(case=case, producer=producer, bodyType=body, before=before, after=deepcopy(final),
               authority=dict(final, authority=True), nativeUI=True, hookTargetId=106, uiRenders=4,
               uiSource='media/lua/client/ISUI/Animal/ISButcherHookUI.lua',
               buttonSource='media/lua/client/ISUI/Animal/ISButcherHookUI.lua',
               producerSource='media/lua/client/ISUI/Animal/ISButcherHookUI.lua',
               editor=True, bodyProgress=True, bodyDuration=400, usedTool=105, usedTarget=True,
               stoppedByPlayer=case == 'animal-hook-stop', tailProgress=case != 'animal-hook-stop',
               diagnostics=dict(transfers=transfers, blocked=[]))
    if case != 'animal-hook-stop':
        row['beforeTail'] = dict(deepcopy(final), tailAmount=1)
    if case == 'animal-hook-bleed-vessel':
        row.update(cutProgress=True, cutTarget=True, usedVessel=107,
                   bloodMenuSource='media/lua/client/ISUI/Animal/ISButcherHookUI.lua')
    return ids, row


class HookReceipts(unittest.TestCase):
    def drained_host(self):
        ids, row = fixture('animal-hook-bleed-vessel', host=True)
        for key in ('after', 'authority', 'beforeTail'):
            row[key]['vesselAmount'] = 1.5
        row['authority']['bloodDrain'] = dict(
            authority=True, targetId=106, vesselId=107, fixtureId=104,
            startObserved=True, progressObserved=True, settled=True,
            startBlood=.5, startVessel=1.5, finalBlood=0, finalVessel=1.5,
            steps=[dict(before=.5, after=0, vesselAmount=1.5,
                        removingBefore=True, removingAfter=False)])
        return ids, row

    def test_host_native_residual_drain_balances_the_same_vessel(self):
        ids, row = self.drained_host()
        self.assertEqual(verifier.result_errors(ids, row['authority'], authority=True), [])
        self.assertEqual(delegated_result_errors(ids, dict(row['after'], authority=False),
                                               authority=False, native_receipt=row['authority']), [])
        self.assertEqual(verifier.evidence_errors(row, ids, {}), [])
        self.assertTrue(same_physical_rows(ids, row['after'], row['authority']))
        row['after']['vesselAmount'] = 1
        self.assertFalse(same_physical_rows(ids, row['after'], row['authority']))

    def test_host_deficit_requires_an_exact_native_drain_receipt(self):
        ids, row = self.drained_host()
        for key, value in (('authority', False), ('startObserved', False), ('progressObserved', False),
                           ('settled', False), ('targetId', 999), ('vesselId', 999), ('fixtureId', 999),
                           ('startBlood', 1), ('startVessel', 1), ('finalBlood', .5),
                           ('finalVessel', 2), ('steps', [])):
            with self.subTest(key=key):
                final = deepcopy(row['authority'])
                final['bloodDrain'][key] = value
                self.assertTrue(verifier.result_errors(ids, final, authority=True))
        final = deepcopy(row['authority'])
        final.pop('bloodDrain')
        self.assertTrue(verifier.result_errors(ids, final, authority=True))
        self.assertTrue(verifier.result_errors(ids, dict(row['after'], authority=False), authority=False))

    def test_drain_cannot_hide_missing_replayed_or_non_native_debits(self):
        ids, row = self.drained_host()
        for key, value in (('before', 1), ('after', .25), ('after', float('nan')),
                           ('vesselAmount', 2), ('removingBefore', False), ('removingAfter', True)):
            final = deepcopy(row['authority'])
            final['bloodDrain']['steps'][0][key] = value
            self.assertTrue(verifier.result_errors(ids, final, authority=True))
        final = deepcopy(row['authority'])
        final['bloodDrain']['steps'] *= 2
        self.assertTrue(verifier.result_errors(ids, final, authority=True))
        for changed in (dict(vessel=999), dict(vesselFluid='Water'), dict(vesselRoot=False),
                        dict(blood=.5), dict(removingBlood=True), dict(vesselAmount=2.5)):
            self.assertTrue(verifier.result_errors(ids, dict(row['authority'], **changed), authority=True))
        ids['host'] = False
        self.assertTrue(verifier.result_errors(ids, row['authority'], authority=True))

    def test_normal_ui_receipts_and_unpaid_stop_are_distinct(self):
        for case in verifier.PROFILES:
            for host in (False, True):
                with self.subTest(case=case, host=host):
                    ids, row = fixture(case, host=host)
                    self.assertEqual(verifier.seed_errors(ids), [])
                    self.assertEqual(verifier.result_errors(ids, row['authority'], authority=True), [])
                    self.assertEqual(verifier.result_errors(ids, dict(row['after'], authority=False), authority=False), [])
                    self.assertEqual(verifier.evidence_errors(row, ids, {}), [])

    def test_paid_output_is_required_in_addition_to_restored_hands(self):
        for case in ('animal-hook-hide', 'animal-hook-head', 'animal-hook-meat'):
            ids, row = fixture(case)
            missing = row['authority']['products'][-1]['type']
            row['authority']['products'] = [product for product in row['authority']['products']
                                            if product['type'] != missing]
            self.assertTrue(verifier.result_errors(ids, row['authority'], authority=True))

    def test_owner_and_authority_must_agree_on_exact_random_products(self):
        ids, row = fixture('animal-hook-meat', host=True)
        self.assertTrue(same_physical_rows(ids, row['after'], row['authority']))
        row['authority']['products'].pop()
        self.assertFalse(same_physical_rows(ids, row['after'], row['authority']))

    def test_native_tool_condition_cannot_be_reset_or_fabricated(self):
        ids, row = fixture()
        for condition in (9, 11, False, '10'):
            mutated = dict(row['authority'], condition=condition)
            self.assertTrue(verifier.result_errors(ids, mutated, authority=True))

    def test_same_type_tool_and_carcass_replicas_do_not_pay_the_loan(self):
        ids, row = fixture()
        for changed in (dict(tool=999), dict(target=999), dict(source='root'), dict(secondary=999)):
            self.assertTrue(verifier.result_errors(ids, dict(row['authority'], **changed), authority=True))

    def test_stop_cannot_pay_hide_or_automatic_return(self):
        ids, row = fixture('animal-hook-stop')
        for changed in (dict(leather=False, skinned=True), dict(source='bag', primary=102), dict(tailAmount=0)):
            self.assertTrue(verifier.result_errors(ids, dict(row['authority'], **changed), authority=True))
        row['diagnostics']['transfers'].append(dict(row['diagnostics']['transfers'][0]))
        self.assertTrue(verifier.evidence_errors(row, ids, {}))

    def test_exact_vessel_must_receive_all_debited_blood(self):
        ids, row = fixture('animal-hook-bleed-vessel')
        for changed in (dict(vessel=999), dict(vesselAmount=1.5), dict(vesselFluid='Water'),
                        dict(blood=.5), dict(vesselRoot=False)):
            self.assertTrue(verifier.result_errors(ids, dict(row['authority'], **changed), authority=True))
        row['usedVessel'] = 999
        self.assertTrue(verifier.evidence_errors(row, ids, {}))

    def test_native_ui_and_physical_transfer_witnesses_are_required(self):
        ids, row = fixture()
        for key, value in (('nativeUI', False), ('uiRenders', 0), ('producerSource', 'Synthetic.lua'),
                           ('usedTool', 999), ('usedTarget', False), ('bodyDuration', 1)):
            self.assertTrue(verifier.evidence_errors(dict(row, **{key: value}), ids, {}))
        row['diagnostics']['transfers'][1]['finishDestinationCount'] = 0
        self.assertTrue(verifier.evidence_errors(row, ids, {}))

    def test_autonomous_bleeding_may_continue_at_tail_start(self):
        ids, row = fixture('animal-hook-bleed')
        row['beforeTail'].update(blood=1, removingBlood=True)
        self.assertEqual(verifier.evidence_errors(row, ids, {}), [])
        row['authority'].update(blood=1, removingBlood=True)
        self.assertTrue(verifier.result_errors(ids, row['authority'], authority=True))


if __name__ == '__main__':
    unittest.main()
