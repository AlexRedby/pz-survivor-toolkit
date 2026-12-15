"""Host visual wool may lag; authoritative payment and exact identities may not."""
import copy
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from queue_checks.adapters import animal_restoration_verifier as animal
from queue_checks.adapters import mod_tool_restoration_verifier as common


def fixture(case='animal-shear'):
    interrupted = case != 'animal-shear'
    ids = dict(case=case, host=True, bagId=1, tailId=2, primaryId=3, secondaryId=4, toolId=5)
    before = dict(case=case, present=True, wool=5 if interrupted else 2, parts=False,
                  primary=3, secondary=4, worn=True, tool=5, type='Base.SheepShears',
                  condition=10, food=False, amount=False, source='bag', tailAmount=1, products=[])
    ids['baseline'] = before
    result = copy.deepcopy(before)
    count = 0 if case == 'animal-shear-stop' else 1 if interrupted else 2
    result.update(authority=True, wool=before['wool']-count,
                  products=[dict(id=10+i, type='Base.WoolRaw', root=False) for i in range(count)])
    if interrupted:
        result.update(primary=5, source='root')
    if animal.expects_tail(ids):
        result['tailAmount'] = 0
    after = {key: value for key, value in result.items() if key != 'authority'}
    after['wool'] = before['wool'] if interrupted else 1
    before_tail = copy.deepcopy(after)
    before_tail['tailAmount'] = 1
    transfers = [dict(itemId=5, source='bag', destination='root', progress=True)]
    if not interrupted:
        transfers.append(dict(itemId=5, source='root', destination='bag', progress=False))
    evidence = dict(case=case, producer='onShearAnimal', bodyType='ISShearAnimal', bodyDuration=200,
                    before=before, after=after, beforeTail=before_tail, authority=result,
                    editor=True, bodyProgress=True, tailProgress=animal.expects_tail(ids),
                    movement=dict(before=False, queued=True, afterPreview=True, active=True,
                                  settled=case != 'animal-shear-stop'),
                    usedTarget=True, usedTool=5, stoppedByPlayer=case == 'animal-shear-stop',
                    shearTerminal='canceled' if case == 'animal-shear-stop' else 'completed',
                    shearOutcome=False if case == 'animal-shear-stop' else 'unfinished' if interrupted else 'completed',
                    diagnostics=dict(transfers=transfers))
    evidence['wireTerminal'] = evidence['shearTerminal']
    evidence['wireOutcome'] = evidence['shearOutcome']
    return ids, result, evidence


class AnimalRestorationReceipts(unittest.TestCase):
    def test_carried_feed_requires_both_exact_hands_animal_and_actual_food_debit(self):
        case = 'animal-feed-carried'
        before = dict(case=case, carrier=False, animal=False, fed=False, tool=7, food=-.2)
        ids = dict(case=case, baseline=before, toolId=7, targetId=27)
        picked = dict(before, carrier=31, animal=27)
        after = dict(picked, fed=True, food=-.1)
        evidence = dict(case=case, before=before, picked=picked, after=after, producer='onFeedAnimalFood',
                        bodyType='ISFeedAnimalFromHand', bodyProgress=True, bodyDuration=150,
                        usedAnimal=27, usedTool=7, editor=True, denial='edit_carried_feed',
                        diagnostics=dict(transfers=[]))
        self.assertEqual([], animal.seed_errors(ids))
        self.assertEqual([], animal.evidence_errors(evidence, ids, {}))
        for result in (after, dict(after, tool=False, food=False)):
            self.assertEqual([], animal.result_errors(ids, dict(result, authority=True), authority=True))
        for change in (dict(fed=False), dict(animal=28), dict(carrier=False), dict(food=-.2),
                       dict(food=False), dict(tool=8), dict(tool=False)):
            result = dict(after, authority=True, **change)
            self.assertTrue(animal.result_errors(ids, result, authority=True), change)
        for change in (dict(usedAnimal=28), dict(usedTool=8), dict(denial='edit_animal_care'),
                       dict(picked=dict(picked, carrier=32)), dict(picked=dict(picked, food=-.1))):
            self.assertTrue(animal.evidence_errors(dict(evidence, **change), ids, {}), change)

    def test_saved_grip_and_native_feed_must_survive_host_reload(self):
        before = dict(case=animal.SEED, carrier=False, animal=False, online=False, registered=False,
                      tool=7, food=-.08, carrot=True, fed=False)
        ids = dict(case=animal.SEED, host=True, baseline=before, toolId=7, targetId=27)
        held = dict(before, carrier=31, animal=27, online=4, registered=True)
        self.assertEqual([], animal.seed_errors(ids))
        self.assertEqual([], animal.result_errors(ids, dict(held, authority=True), authority=True))
        restored = dict(held, case=animal.RELOAD, online=11)
        ids.update(case=animal.RELOAD, carrierId=31, baseline=restored)
        after = dict(restored, tool=False, food=False, carrot=False, fed=True)
        row = dict(before=restored, picked=restored, after=after, producer='onFeedAnimalFood',
                   bodyType='ISFeedAnimalFromHand', bodyDuration=150, bodyProgress=True,
                   usedTool=7, usedAnimal=27, denial='edit_carried_feed', editor=True,
                   diagnostics=dict(transfers=[]), terminals=['completed'])
        self.assertEqual([], animal.seed_errors(ids))
        self.assertEqual([], animal.evidence_errors(row, ids, {}))
        self.assertEqual([], animal.result_errors(ids, dict(after, authority=True), authority=True))
        for change in (dict(registered=False), dict(carrier=32), dict(animal=28), dict(tool=8), dict(food=-.04)):
            self.assertTrue(animal.seed_errors(dict(ids, baseline=dict(restored, **change))))
            self.assertTrue(animal.result_errors(ids, dict(after, authority=False, **change), authority=False))
        for change in (dict(pickupStarted=True), dict(terminals=['started']), dict(picked=held)):
            self.assertTrue(animal.evidence_errors(dict(row, **change), ids, {}))

    def test_two_feeds_require_one_partial_debit_and_two_ordered_completions(self):
        before = dict(case=animal.REPEAT, carrier=False, animal=False, fed=False, tool=7, food=-.08)
        ids = dict(case=animal.REPEAT, baseline=before, toolId=7, targetId=27, host=True, initialHunger=.36)
        picked = dict(before, carrier=31, animal=27)
        first = dict(picked, fed=True, food=-.04)
        after = dict(first, first=first)
        evidence = dict(producer='onFeedAnimalFood', bodyType='ISFeedAnimalFromHand', bodyDuration=150,
                        before=before, picked=picked, after=after, second=first, bodyProgress=True,
                        usedAnimal=27, usedTool=7, editor=True, diagnostics=dict(transfers=[]),
                        denial='edit_carried_feed', nextDenial='edit_carried_feed', finished=[1, 2],
                        terminals=['completed', 'completed'])
        self.assertEqual([], animal.seed_errors(ids))
        self.assertEqual([], animal.evidence_errors(evidence, ids, {}))
        self.assertTrue(animal.seed_errors(dict(ids, initialHunger=1)))
        for authority in (False, True):
            result = dict(after, authority=authority)
            self.assertEqual([], animal.result_errors(ids, result, authority=authority))
            for change in (dict(first=None), dict(first=dict(first, carrier=32)), dict(first=dict(first, food=-.08)),
                           dict(first=dict(first, tool=8)), dict(first=dict(first, fed=False)),
                           dict(food=-.05), dict(food=-.02), dict(food=False, tool=False)):
                self.assertTrue(animal.result_errors(ids, dict(result, **change), authority=authority), change)
        for change in (dict(second=dict(first, tool=8)), dict(nextDenial='edit_unknown'),
                       dict(finished=[1, 1]), dict(finished=[2, 1]), dict(terminals=['completed', 'canceled'])):
            self.assertTrue(animal.evidence_errors(dict(evidence, **change), ids, {}), change)
        offline = dict(evidence, editor=False, denial=None, nextDenial=None, terminals=None)
        self.assertEqual([], animal.evidence_errors(offline, dict(ids, host=False),
                                                   dict(options=dict(queue_editor_enabled=False))))

    def test_require_menu_hold_untouched_by_preview_and_local_stop_release(self):
        for key in ('before', 'queued', 'afterPreview', 'active', 'settled'):
            ids, _, evidence = fixture('animal-shear-stop')
            evidence['movement'][key] = not evidence['movement'][key]
            self.assertTrue(animal.evidence_errors(evidence, ids, {}), key)
        ids, _, evidence = fixture()
        del evidence['movement']['settled']
        self.assertTrue(animal.evidence_errors(evidence, ids, {}))

    def test_only_host_visual_wool_is_reconciled_without_mutating_raw_evidence(self):
        for case in ('animal-shear', 'animal-shear-stress', 'animal-shear-stop'):
            ids, authority, evidence = fixture(case)
            original = copy.deepcopy(evidence)
            self.assertEqual([], animal.seed_errors(ids))
            self.assertEqual([], animal.result_errors(ids, authority, authority=True))
            self.assertEqual([], animal.result_errors(ids, dict(evidence['after'], authority=False), authority=False))
            self.assertEqual([], animal.evidence_errors(evidence, ids, {}))
            self.assertTrue(common.same_physical_rows(ids, evidence['after'], authority))
            self.assertEqual(original, evidence)
        ids, authority, evidence = fixture()
        ids['host'] = False
        self.assertFalse(common.same_physical_rows(ids, evidence['after'], authority))
        self.assertTrue(animal.result_errors(ids, dict(evidence['after'], authority=False), authority=False))

    def test_authority_payment_and_both_sides_exact_floor_and_gear_stay_strict(self):
        ids, authority, evidence = fixture()
        for edit in (lambda row: row.update(wool=1),
                     lambda row: row['products'].pop(),
                     lambda row: row['products'].append(copy.deepcopy(row['products'][0]))):
            changed = copy.deepcopy(authority)
            edit(changed)
            self.assertTrue(animal.result_errors(ids, changed, authority=True))
        for edit in (lambda row: row['products'][0].update(id=999),
                     lambda row: row.update(condition=9),
                     lambda row: row.update(primary=5),
                     lambda row: row.update(source='root')):
            changed = copy.deepcopy(evidence['after'])
            edit(changed)
            self.assertFalse(common.same_physical_rows(ids, changed, authority))
        self.assertTrue(animal.result_errors(ids, dict(evidence['after'], authority=False, wool=float('nan')), authority=False))

    def test_host_natural_timer_can_end_after_a_paid_portion(self):
        ids, authority, evidence = fixture()
        authority['products'].pop()
        authority['wool'] = 1
        self.assertEqual([], animal.result_errors(ids, authority, authority=True))
        authority['wool'] = 0
        self.assertTrue(animal.result_errors(ids, authority, authority=True))

    def test_explicit_stop_revokes_local_receipt_and_requires_server_cancellation(self):
        ids, _, evidence = fixture('animal-shear-stop')
        evidence['shearTerminal'] = False
        self.assertEqual([], animal.evidence_errors(evidence, ids, {}))
        for change in (dict(wireTerminal=False), dict(wireTerminal='completed'), dict(wireOutcome='completed')):
            self.assertTrue(animal.evidence_errors(dict(evidence, **change), ids, {}))

    def test_normal_and_stress_require_their_exact_terminal_classification(self):
        for case in ('animal-shear', 'animal-shear-stress'):
            ids, _, evidence = fixture(case)
            for edit in (lambda row: row.pop('shearTerminal'),
                         lambda row: row.update(shearTerminal='canceled'),
                         lambda row: row.pop('shearOutcome'),
                         lambda row: row.update(shearOutcome='unavailable'),
                         lambda row: row.update(shearOutcome='unfinished' if case == 'animal-shear' else 'completed')):
                changed = copy.deepcopy(evidence)
                edit(changed)
                self.assertTrue(animal.evidence_errors(changed, ids, {}))


if __name__ == '__main__':
    unittest.main()
