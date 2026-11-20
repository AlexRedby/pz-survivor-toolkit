"""Selection and physical-identity rejection checks for R07 native evidence."""
import copy
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from queue_checks.adapters import consumable_restoration as a
from queue_checks.adapters import consumable_restoration_verifier as v


def selection():
    return dict(suite=a.SUITE, cases=list(a.CASES), kind='mp', mode='toolkit',
                clients=1, languages=['EN'], mods=list(a.MODS), options={'mp_host': True})


def compost_receipt():
    # Physical sub-schema only; no generated producer/log evidence or passing native run.
    def item(ident, kind, container, **extra):
        return dict(id=ident, type=kind, container=container, favorite=True, weight=1, **extra)
    seed = dict(case='compost', bagId=90, inputId=1, inputType='Base.EmptySandbag',
                decoyId=2, neighborId=3, tailId=4, compostUses=4)
    rows = [item(1, 'Base.EmptySandbag', 'bag'),
            item(2, 'Base.CompostBag', 'root', uses=2, delta=.5),
            item(3, 'Base.EmptySandbag', 'bag'),
            item(4, 'Base.WaterBottle', 'root', amount=1, capacity=1, water=True)]
    seed['baseline'] = dict(case='compost', bagId=90, worn=True, primary=False,
                            secondary=False, compost=35, items=rows)
    result = copy.deepcopy(seed['baseline'])
    result['items'].pop(0)
    result['items'][-1]['amount'] = 0
    result['items'].append(item(5, 'Base.CompostBag', 'bag', uses=4, delta=1))
    result.update(authority=True, compost=25)
    return seed, result


class ConsumableRestorationChecks(unittest.TestCase):
    def test_selection_rejects_p4_non_host_and_nonboolean_editor(self):
        a.validate(selection())
        for mutate in (lambda s: s['mods'].append('P4TidyUpMeister'),
                       lambda s: s['options'].update(mp_host=False),
                       lambda s: s['options'].update(queue_editor_enabled=0)):
            value = selection(); mutate(value)
            with self.assertRaises(ValueError): a.validate(value)

    def test_compost_rejects_same_type_decoy_borrowing_and_unpaid_output(self):
        seed, result = compost_receipt()
        self.assertEqual([], v.result_errors(seed, result, authority=True))
        for mutate in (lambda r: r['items'][0].update(container='bag'),
                       lambda r: r['items'][-1].update(id=2),
                       lambda r: r.update(compost=35),
                       lambda r: r['items'][-1].update(uses=2),
                       lambda r: r['items'][-1].update(container='root')):
            value = copy.deepcopy(result); mutate(value)
            self.assertTrue(v.result_errors(seed, value, authority=True))

    def test_missing_native_evidence_cannot_pass(self):
        with tempfile.TemporaryDirectory() as root:
            Path(root, 'client1-launch.log').write_text('')
            Path(root, 'server-launch.log').write_text('')
            result = a.verify(root, selection(), {})
        self.assertTrue(result['issues'])
        self.assertTrue(all(row['status'] == 'failed' for row in result['outcomes']))


if __name__ == '__main__':
    unittest.main()
