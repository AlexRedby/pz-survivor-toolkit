"""Reject a borrowed-hammer return without its exact paid native crate."""
import copy
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from queue_checks.adapters import worksite_build_verifier as v


def fixture():
    ids = dict(case='worksite-build', bagId=1, tailId=2, primaryId=3, secondaryId=4, toolId=5)
    materials = [dict(id=10+i, type='Base.Plank' if i < 4 else 'Base.Nails') for i in range(8)]
    ids['build'] = dict(entity=v.ENTITY, sprite=v.SPRITE, recipe='Wood_Crate_Lvl1',
                        target=dict(x=100, y=100, z=0), floor='blends_natural_01_16', materials=materials)
    before = dict(case=ids['case'], worn=True, primary=3, secondary=4, tool=5, source='bag',
                  condition=10, uses=False, tailAmount=1, products=[], materials=v._materials(ids),
                  world=dict(present=False, objects=1, floor=ids['build']['floor'], x=100, y=100, z=0,
                             sprite=False, entity=False, netId=False, index=False))
    ids['baseline'] = before
    result = copy.deepcopy(before)
    result['materials'] = dict(planks=[], nails=[], world=[])
    result['world'].update(present=True, objects=2, sprite=v.SPRITE, entity=v.ENTITY, netId='11000000100', index=1)
    result['tailAmount'] = 0
    result['authority'] = True
    evidence = dict(producer=v.PRODUCER, bodyType='ISBuildAction', bodyDuration=50, bodyProgress=True,
                    tailProgress=True, before=before, editor=True, beforeTail=copy.deepcopy(result),
                    after=copy.deepcopy(result), authority=result,
                    bodyHands=dict(primary=3, secondary=4), buildProp=dict(id=5, source='bag', model='Hammer'),
                    buildUI=dict(recipe=ids['build']['recipe'], entity=v.ENTITY, target=ids['build']['target'],
                                 skill=3, learned=True, funded=True, valid=True, enabled=True, propOnly=True, cheat=False),
                    actions=[dict(type='ISBuildAction', itemId=False), dict(type='ISDrinkFluidAction', itemId=ids['tailId'])],
                    diagnostics=dict(transfers=[]))
    evidence['beforeTail'].pop('authority')
    evidence['beforeTail']['tailAmount'] = 1
    evidence['after'].pop('authority')
    return ids, result, evidence


class WorksiteBuildReceipts(unittest.TestCase):
    def test_exact_funded_crate_and_kept_hammer_prop_pass(self):
        ids, result, evidence = fixture()
        self.assertEqual([], v.seed_errors(ids))
        self.assertEqual([], v.settled(ids, result))
        self.assertEqual([], v.evidence_errors(evidence, ids, {}))
        evidence['beforeTail']['tailAmount'] = 0.997
        self.assertEqual([], v.evidence_errors(evidence, ids, {}))

    def test_freshness_and_exact_input_identity_are_required(self):
        for edit in (lambda r: r['world'].update(present=True),
                     lambda r: r['materials']['planks'][0].update(id=999),
                     lambda r: r['materials']['nails'].append(r['materials']['nails'][0])):
            ids, _, _ = fixture()
            edit(ids['baseline'])
            self.assertTrue(v.seed_errors(ids))

    def test_world_and_payment_must_survive_restoration(self):
        for edit in (lambda r: r.update(materials=dict(planks=[dict(id=10, type='Base.Plank', source='root')], nails=[], world=[])),
                     lambda r: r['materials']['world'].append(dict(id=10,type='Base.Plank',source='floor')),
                     lambda r: r['world'].update(present=False),
                     lambda r: r['world'].update(objects=3),
                     lambda r: r['world'].update(x=101),
                     lambda r: r['world'].update(entity='AnotherEntity'),
                     lambda r: r['world'].update(netId='-1'),
                     lambda r: r.update(tool=99), lambda r: r.update(source='root'),
                     lambda r: r.update(primary=False), lambda r: r.update(condition=11)):
            ids, result, _ = fixture()
            edit(result)
            self.assertTrue(v.settled(ids, result))

    def test_ui_progress_tail_and_prop_without_real_equipment_are_required(self):
        for edit in (lambda r: r.update(bodyProgress=False),
                     lambda r: r['buildUI'].update(cheat=True),
                     lambda r: r['buildUI'].update(learned=False),
                     lambda r: r['beforeTail']['world'].update(netId='111111111'),
                     lambda r: r['beforeTail'].update(tailAmount=0),
                     lambda r: r['actions'].reverse(),
                     lambda r: r['actions'][1].update(itemId=42),
                     lambda r: r['after'].update(tailAmount=0.1),
                     lambda r: r['diagnostics']['transfers'].append(dict(itemId=5,source='bag',destination='root')),
                     lambda r: r['buildProp'].update(id=999),
                     lambda r: r['buildProp'].update(source='root'),
                     lambda r: r['bodyHands'].update(primary=5)):
            ids, _, evidence = fixture()
            edit(evidence)
            self.assertTrue(v.evidence_errors(evidence, ids, {}))


if __name__ == '__main__':
    unittest.main()
