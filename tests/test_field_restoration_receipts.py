"""Reject plausible-looking snapshots which lost, duplicated or refunded a field loan."""
import copy
import unittest

from tools.queue_checks.adapters import field_restoration_verifier as verifier


class FieldReceipts(unittest.TestCase):
    def test_ground_needs_one_new_funded_bag_in_the_original_backpack(self):
        before = dict(case='ground-fill', bagId=10, tailId=12, worn=True,
                      input=dict(id=11, type='Base.EmptySandbag', source='bag', uses=False),
                      tool=dict(id=13, type='Base.Shovel', source='bag', uses=False),
                      outputs=[], shovelled=False, tailAmount=1, primary=False, secondary=False)
        ids = dict(case=before['case'], bagId=10, inputId=11, tailId=12, toolId=13,
                   outputType='Base.Gravelbag', ground={'kind': 'gravel'}, baseline=before)
        after = dict(before, input=False, tailAmount=0, shovelled=True, authority=True,
                     outputs=[dict(id=14, type='Base.Gravelbag', uses=1, source='bag')])
        self.assertEqual([], verifier.seed_errors(ids))
        self.assertEqual([], verifier.result_errors(ids, after, authority=True))
        for changes in ({'id': 11}, {'source': 'root'}, {'uses': 4}):
            wrong = copy.deepcopy(after)
            wrong['outputs'][0].update(changes)
            self.assertTrue(verifier.result_errors(ids, wrong, authority=True))
        self.assertTrue(verifier.result_errors(ids, dict(after, outputs=after['outputs'] * 2), authority=True))

    def test_movement_stop_requires_a_paid_use_and_the_untouched_tail(self):
        towel = dict(id=11, type='Base.BathTowel', source='bag', uses=10)
        before = dict(case='towel-stop', bagId=10, tailId=12, worn=True, input=towel, tool=False,
                      outputs=[], shovelled=False, tailAmount=1, primary=False, secondary=False)
        ids = dict(case=before['case'], bagId=10, inputId=11, tailId=12, outputType='Base.BathTowelWet', baseline=before)
        after = dict(before, input=dict(towel, source='root', uses=8), authority=True)
        self.assertEqual([], verifier.seed_errors(ids))
        self.assertEqual([], verifier.result_errors(ids, after, authority=True))
        for changes in ({'input': dict(towel, source='root')}, {'tailAmount': 0}, {'input': dict(towel, uses=8)}):
            self.assertTrue(verifier.result_errors(ids, dict(after, **changes), authority=True))
