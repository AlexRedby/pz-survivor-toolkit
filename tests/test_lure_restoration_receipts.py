"""Reject unpaid natural lures and paid cancellations on SP and menu Host."""
import copy
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from queue_checks.adapters import lure_restoration_verifier as lure
from queue_checks.adapters.mod_tool_restoration_verifier import same_physical_rows


def fixture(*, stop=False, host=False):
    case = 'animal-lure-stop' if stop else 'animal-lure'
    ids = dict(case=case, host=host, actor=0, targetId=9, online=0,
               bagId=1, tailId=2, primaryId=3, secondaryId=4, toolId=5,
               lane=dict(dx=1, dy=0, length=6, halfWidth=1, open=True))
    before = dict(case=case, primary=3, secondary=4, worn=True, tool=5, type='Base.Carrots',
                  condition=10, food=-.08, source='root', owner=True, tailAmount=1,
                  animal=dict(id=9, kind='cow', hunger=1, acceptance=90, distance=6, lured=False, luredCount=0))
    ids['baseline'] = copy.deepcopy(before)
    running = copy.deepcopy(before)
    running.update(primary=5, source='root', owner=True)
    running['animal'].update(lured=True, luredCount=1)
    after = copy.deepcopy(running)
    after['animal'].update(lured=False, luredCount=0)
    if not stop:
        after.update(primary=3, tool=False, type=False, condition=False, food=False, source=False, owner=False, tailAmount=0)
        after['animal'].update(hunger=.92, acceptance=95, distance=1.5)
    authority = dict(copy.deepcopy(after), authority=True)
    before_tail = copy.deepcopy(after); before_tail['tailAmount'] = 1
    evidence = dict(case=case, producer='AnimalContextMenu.doMenu/onLure', bodyType='ISLureAnimal', bodyDuration=-1,
                    before=before, after=after, authority=authority, editor=True, editorTicks=300,
                    bodyProgress=True, tailProgress=not stop, usedTarget=True, usedTool=5, bodyItemId=5, expectedBodyItemId=5,
                    nativeRef='native-action', nativeMethodsUnchanged=True, observedTicks=200,
                    bodyHands=dict(primary=5, secondary=4), running=running,
                    registeredTarget=True, closestDistance=6 if stop else 1.8,
                    menu=dict(exact=True, nativeWorldMenu=True, entrypoint='AnimalContextMenu.doMenu/onLure',
                              source='media/lua/client/PZSurvivorToolkit/ActionQueueLureRestoration.lua',
                              inputId=5, targetId=9, root=True),
                    diagnostics=dict(blocked=[], transfers=[]))
    if stop:
        evidence.update(stoppedByPlayer=True, beforeStop=copy.deepcopy(running))
    else:
        evidence['beforeTail'] = before_tail
    if host:
        record = dict(kind='ISLureAnimal', transaction=1, token='12345678-1234-1234-1234-123456789abc')
        terminal = 'canceled' if stop else 'completed'; outcome = False if stop else 'completed'
        evidence.update(lureReceipt=record, lureTerminal=False if stop else terminal, lureOutcome=outcome,
                        lureReceipts=[dict(record, protocol=1, player=0, state='started', lureOutcome=False),
                                      dict(record, protocol=1, player=0, state=terminal, lureOutcome=outcome)])
    return ids, authority, evidence


class LureRestorationReceipts(unittest.TestCase):
    def test_native_approach_and_pre_payment_stop_require_independent_physical_receipts(self):
        for host in (False, True):
            for stop in (False, True):
                with self.subTest(host=host, stop=stop):
                    ids, authority, evidence = fixture(stop=stop, host=host)
                    original = copy.deepcopy(evidence)
                    self.assertEqual([], lure.seed_errors(ids))
                    self.assertEqual([], lure.result_errors(ids, authority, authority=True))
                    self.assertEqual([], lure.result_errors(ids, dict(evidence['after'], authority=False), authority=False))
                    self.assertEqual([], lure.evidence_errors(evidence, ids, {}))
                    self.assertEqual(original, evidence)

    def test_natural_lure_cannot_claim_success_without_consumption_and_animal_payment(self):
        for host in (False, True):
            ids, authority, evidence = fixture(host=host)
            for edit in (lambda row: row.update(tool=5),
                         lambda row: row.update(owner=True),
                         lambda row: row.update(primary=5),
                         lambda row: row['animal'].update(id=999),
                         lambda row: row['animal'].update(hunger=1),
                         lambda row: row['animal'].update(acceptance=90),
                         lambda row: row['animal'].update(lured=True, luredCount=1),
                         lambda row: row.update(tailAmount=1)):
                changed = copy.deepcopy(authority); edit(changed)
                self.assertTrue(lure.result_errors(ids, changed, authority=True))
            for edit in (lambda row: row.update(registeredTarget=False),
                         lambda row: row.update(closestDistance=6),
                         lambda row: row.update(bodyDuration=1),
                         lambda row: row['menu'].update(inputId=999),
                         lambda row: row['menu'].update(nativeWorldMenu=False),
                         lambda row: row.update(beforeTail=False),
                         lambda row: row.update(tailProgress=False)):
                changed = copy.deepcopy(evidence); edit(changed)
                self.assertTrue(lure.evidence_errors(changed, ids, {}))

    def test_interruption_retains_exact_unpaid_food_and_cancels_the_queued_drink(self):
        ids, authority, evidence = fixture(stop=True)
        for edit in (lambda row: row.update(food=-.04),
                     lambda row: row.update(tool=999),
                     lambda row: row.update(source='bag'),
                     lambda row: row.update(owner=False),
                     lambda row: row.update(primary=3),
                     lambda row: row.update(tailAmount=0),
                     lambda row: row['animal'].update(hunger=.92),
                     lambda row: row['animal'].update(acceptance=95)):
            changed = copy.deepcopy(authority); edit(changed)
            self.assertTrue(lure.result_errors(ids, changed, authority=True))
        for edit in (lambda row: row['beforeStop']['animal'].update(distance=1.5),
                     lambda row: row['beforeStop'].update(food=-.04),
                     lambda row: row.update(tailProgress=True),
                     lambda row: row.update(stoppedByPlayer=False)):
            changed = copy.deepcopy(evidence); edit(changed)
            self.assertTrue(lure.evidence_errors(changed, ids, {}))

    def test_host_transport_requires_exact_own_started_and_paid_or_canceled_terminal(self):
        for stop in (False, True):
            ids, _, evidence = fixture(stop=stop, host=True)
            for edit in (lambda row: row['lureReceipts'].pop(),
                         lambda row: row['lureReceipts'][1].update(transaction=2),
                         lambda row: row['lureReceipts'][1].update(player=1),
                         lambda row: row['lureReceipts'][1].update(lureOutcome='unfinished'),
                         lambda row: row.update(lureOutcome='completed' if stop else False),
                         lambda row: row.update(lureTerminal='completed' if stop else 'canceled')):
                changed = copy.deepcopy(evidence); edit(changed)
                self.assertTrue(lure.evidence_errors(changed, ids, {}))

    def test_acceptance_changes_between_authority_and_owner_observations(self):
        for stop in (False, True):
            ids, authority, evidence = fixture(stop=stop)
            owner = evidence['after']
            owner['animal']['acceptance'] += .0005
            self.assertTrue(same_physical_rows(ids, owner, authority))
            owner['primary'] = ids['secondaryId']
            self.assertFalse(same_physical_rows(ids, owner, authority))

    def test_owner_visual_animal_lag_does_not_weaken_authority_or_inventory(self):
        ids, authority, evidence = fixture(host=True)
        evidence['after']['animal'].update(hunger=1, acceptance=90, lured=True, luredCount=1, distance=3)
        evidence['beforeTail']['animal'].update(hunger=1, acceptance=90, lured=True, luredCount=1, distance=3)
        self.assertEqual([], lure.evidence_errors(evidence, ids, {}))
        self.assertEqual([], lure.result_errors(ids, dict(evidence['after'], authority=False), authority=False))
        self.assertTrue(same_physical_rows(ids, evidence['after'], authority))
        evidence['after']['animal']['luredCount'] = 2
        self.assertFalse(same_physical_rows(ids, evidence['after'], authority))
        authority['animal']['hunger'] = 1
        self.assertTrue(lure.result_errors(ids, authority, authority=True))
        evidence['after']['tool'] = 5
        self.assertTrue(lure.evidence_errors(evidence, ids, {}))

    def test_native_menu_requires_pocket_food_and_no_inventory_transfer(self):
        ids, _, evidence = fixture()
        for edit in (lambda value: value['baseline'].update(source='bag', owner=False),
                     lambda value: value['lane'].update(open=False),
                     lambda value: value['lane'].update(dx=1, dy=1)):
            changed = copy.deepcopy(ids); edit(changed)
            self.assertTrue(lure.seed_errors(changed))
        for edit in (lambda row: row['menu'].update(root=False),
                     lambda row: row['running'].update(primary=3),
                     lambda row: row['diagnostics']['transfers'].append(dict(itemId=5, progress=True))):
            changed = copy.deepcopy(evidence); edit(changed)
            self.assertTrue(lure.evidence_errors(changed, ids, {}))

    def test_malformed_and_nonfinite_observations_cannot_pass(self):
        ids, authority, evidence = fixture()
        for changed in ({}, dict(authority, animal=False), dict(authority, animal=dict(authority['animal'], hunger=float('nan')))):
            self.assertTrue(lure.result_errors(ids, changed, authority=True))
        for changed in ({}, dict(evidence, closestDistance=float('inf')), dict(evidence, menu={})):
            self.assertTrue(lure.evidence_errors(changed, ids, {}))


if __name__ == '__main__':
    unittest.main()
