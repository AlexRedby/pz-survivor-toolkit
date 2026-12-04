"""Later menu intent fences old fire grip without bypassing independent reading."""
import copy
import unittest


def attach_later_evidence(prep, result):
    snapshot = copy.deepcopy(prep['baseline'])
    snapshot['primary'] = prep['tool']
    if 'worn' in snapshot:
        snapshot['worn'].update(slotItem=False, worn=False)
    result['laterPrimary'] = dict(
        releaseCount=1, releaseBeforeTail=True, explicitProgress=True, readerCompletedBeforeEquip=True,
        intent=dict(source='ISInventoryPaneContextMenu.OnPrimaryWeapon', before=0, after=1, bodyDelta=.02,
                    bodyNative=True, ownedRows=1, exactPrefixRetained=True, readerUnallocated=True, explicitUnallocated=True,
                    selected=prep['replacement'], queueBefore=['ISPutOutFire', 'ISReadABook'],
                    queueAfter=['ISPutOutFire', 'ISReadABook', 'ISEquipWeaponAction'],
                    snapshot=snapshot, afterSnapshot=copy.deepcopy(snapshot)))


class FireLaterPrimaryTests(unittest.TestCase):
    def test_request_requires_native_progress_accepted_revision_and_retained_order(self):
        from tests.test_queue_fire_extinguisher_adapter import evidence as extinguisher, verify as verify_extinguisher
        from tests.test_queue_fire_suppressant_adapter import evidence as water, verify as verify_water
        for evidence, verify, case in ((extinguisher, verify_extinguisher, 'extinguisher-later-primary'),
                                      (water, verify_water, 'extinguish-water-worn-canteen-later-primary')):
            for kind in ('sp', 'mp'):
                self.assertEqual(verify(evidence(case, kind)), [])
                for mutation in ('revision', 'no-progress', 'allocated', 'reordered', 'foreign-owned', 'changed-physical',
                                 'old-grip', 'early-selected', 'missing-release', 'reader-skipped', 'wrong-final', 'missing-payment'):
                    args = copy.deepcopy(evidence(case, kind)); result = args[1]
                    later = result['laterPrimary']; intent = later['intent']
                    if mutation == 'revision': intent['after'] = intent['before']
                    elif mutation == 'no-progress': intent['bodyDelta'] = 0
                    elif mutation == 'allocated': intent['explicitUnallocated'] = False
                    elif mutation == 'reordered': intent['exactPrefixRetained'] = False
                    elif mutation == 'foreign-owned': intent['ownedRows'] = -1
                    elif mutation == 'changed-physical': intent['afterSnapshot']['primary'] = 999
                    elif mutation == 'old-grip': result['restoreCount'] = 1
                    elif mutation == 'early-selected': result['tailSnapshot']['primary'] = 105
                    elif mutation == 'missing-release': later['releaseCount'] = 0
                    elif mutation == 'reader-skipped': later['readerCompletedBeforeEquip'] = False
                    elif mutation == 'wrong-final': result['after']['primary'] = 102
                    elif mutation == 'missing-payment':
                        result['after']['resources'][0]['uses' if case.startswith('extinguisher-') else 'amount'] = 3
                    with self.subTest(case=case, kind=kind, mutation=mutation):
                        self.assertTrue(verify(args))
