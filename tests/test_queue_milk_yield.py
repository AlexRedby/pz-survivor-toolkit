import copy
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from queue_checks.adapters.milk_yield import check, check_fill


YIELD = [(0, .25), (.10000000149011612, .15000000596046448),
         (.20000000298023224, .05000000447034836)]
FULL = [(.949999988079071, .25), (1, .19999998807907104)]
STOP = [(0, 2.049999952316284), (.10000000149011612, 1.9499999284744263),
        (.20000000298023224, 1.8499999046325684)]
STRESS = [(.20000000298023224, .25), (0, .25), (0, .25)]


def evidence(case, volumes, locations=None, *, online=1):
    capacity = 1 if case in ('milk-full', 'milk-no-room') else 10
    vessel = dict(id=45, type='Base.WaterBottle' if capacity == 1 else 'Base.Bucket', fluid='CowMilk')
    ids = dict(case=case, vessel=vessel, animal=dict(id=7, online=online, type='cow', breed='holstein'))
    locations = locations if locations is not None else [(True, False)] * len(volumes)
    samples = [
        dict(bucket=45, animal=7, milk=milk, amount=amount, capacity=capacity,
             fluid='CowMilk' if amount else False, primary=amount, full=amount == capacity,
             root=root, world=world, stress=(100 if case == 'milk-stress' else 0) - index)
        for index, ((amount, milk), (root, world)) in enumerate(zip(volumes, locations, strict=True))
    ]
    changes = [
        dict(sequence=i, case=case, at=10 if i <= 2 else 29, before=copy.deepcopy(before),
             after=copy.deepcopy(after))
        for i, (before, after) in enumerate(zip(samples, samples[1:]), 1)
    ]
    snapshot = dict(case=case, animal=7, online=online, animalType='cow')
    baseline = dict(snapshot, vessel=copy.deepcopy(samples[0]), changes=[])
    final = dict(snapshot, vessel=copy.deepcopy(samples[-1]), changes=copy.deepcopy(changes))
    # The observer only records milk and placement changes, so snapshot stress
    # can differ from either endpoint of the ledger.
    final['vessel']['stress'] += 3
    return ids, baseline, final, changes


class PhysicalMilkEvidenceTests(unittest.TestCase):
    def test_native_authority_yield_full_and_cancel(self):
        examples = (('milk-yield', YIELD, .2), ('milk-full', FULL, .05),
                    ('milk-stop', STOP[:2], .1), ('milk-stop', STOP, .2))
        for online in (-1, 24):
            for case, volumes, expected in examples:
                with self.subTest(case=case, online=online, liters=expected):
                    self.assertAlmostEqual(check(*evidence(case, volumes, online=online)), expected)

    def test_stress_spills_at_root_or_during_direct_move_and_never_credits_milk(self):
        root, detached, floor = (True, False), (False, False), (False, True)
        self.assertEqual(check(*evidence('milk-stress', STRESS[:2], [root, floor])), 0)
        self.assertEqual(check(*evidence('milk-stress', STRESS, [root, root, floor])), 0)
        self.assertEqual(check(*evidence('milk-stress', STRESS, [root, detached, floor])), 0)
        for volumes, locations in (
            (STRESS, [root, floor, root]),
            (STRESS[:2], [root, root]),
            ([STRESS[0], (.2, .25)], [root, floor]),
            ([STRESS[0], (0, .15)], [root, floor]),
        ):
            with self.subTest(volumes=volumes, locations=locations), self.assertRaises(ValueError):
                check(*evidence('milk-stress', volumes, locations))

    def test_preselection_fill_cannot_count_as_yield_or_hide_a_lost_portion(self):
        ids, offer, _, _ = evidence('milk-no-room', FULL[:1])
        ids['baseline'] = copy.deepcopy(offer)
        _, baseline, final, changes = evidence('milk-no-room', [(1, .25)])
        fill = dict(case=ids['case'], before=offer['vessel'], after=baseline['vessel'])
        check_fill(ids, offer, fill, baseline)
        self.assertEqual(check(ids, baseline, final, changes), 0)
        final['vessel']['milk'] = .15
        with self.assertRaises(ValueError):
            check(ids, baseline, final, changes)
        fill['after']['bucket'] += 1
        with self.assertRaises(ValueError):
            check_fill(ids, offer, fill, baseline)

    def test_stop_with_xp_and_no_milk_is_rejected(self):
        ids, baseline, final, changes = evidence('milk-stop', STOP[:1])
        final.update(husbandryXP=14, terminal='canceled')
        with self.assertRaises(ValueError):
            check(ids, baseline, final, changes)

    def test_rejects_replaced_or_unstable_physical_evidence(self):
        mutations = (
            lambda ids, b, f, c: f['vessel'].update(amount=.19, primary=.19),
            lambda ids, b, f, c: f.update(online=28),
            lambda ids, b, f, c: b['vessel'].update(amount=.01, fluid='CowMilk', primary=.01),
            lambda ids, b, f, c: b['changes'].append(c[0]),
            lambda ids, b, f, c: ids['vessel'].update(fluid='Water'),
            lambda ids, b, f, c: c.pop(),
            lambda ids, b, f, c: c.reverse(),
            lambda ids, b, f, c: c.append(c[0]),
        )
        for i, mutate in enumerate(mutations):
            with self.subTest(mutation=i):
                inputs = evidence('milk-yield', YIELD)
                mutate(*inputs)
                with self.assertRaises(ValueError):
                    check(*inputs)

    def test_even_matching_ledgers_must_show_each_native_portion_on_the_same_items(self):
        for key, value in (('bucket', 46), ('animal', 8), ('capacity', 12), ('fluid', 'Water'),
                           ('primary', .08), ('root', False), ('milk', .16), ('amount', float('nan'))):
            with self.subTest(key=key):
                ids, baseline, final, changes = evidence('milk-yield', YIELD)
                changes[0]['after'][key] = changes[1]['before'][key] = value
                final['changes'] = copy.deepcopy(changes)
                with self.assertRaises(ValueError):
                    check(ids, baseline, final, changes)
        with self.assertRaises(ValueError):
            check(*evidence('milk-yield', [YIELD[0], YIELD[-1], YIELD[-1]]))


if __name__ == '__main__':
    unittest.main()
