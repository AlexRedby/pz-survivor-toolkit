"""Reject later worn requests without real admission, paid state or reader order."""
import copy
import unittest
from tests.test_queue_fire_suppressant_adapter import evidence, verify

TRANSFER = 'extinguish-water-worn-canteen-later-transfer'
WEAR = 'extinguish-water-worn-canteen-later-wear'
EXCLUSIVE = 'extinguish-water-worn-sprayer-later-exclusive'


class FireLaterWornTests(unittest.TestCase):
    def test_exact_native_progress_admission_and_original_prefix_are_required(self):
        for case in (TRANSFER, WEAR, EXCLUSIVE):
            for kind in ('sp', 'mp'):
                self.assertEqual(verify(evidence(case, kind)), [])
                for mutation in ('missing', 'zero-progress', 'finished', 'nan', 'not-native', 'allocated-reader',
                                 'allocated-explicit', 'prefix-replaced', 'reader-moved', 'reader-id', 'body-id',
                                 'duplicate-ref', 'suffix-item', 'suffix-type', 'suffix-absent', 'physical-change',
                                 'automatic-wear', 'reader-skipped', 'explicit-not-run', 'reader-unread', 'unpaid'):
                    args = copy.deepcopy(evidence(case, kind)); result = args[1]
                    later = result['laterWorn']; intent = later['intent']
                    if mutation == 'missing': del result['laterWorn']
                    elif mutation == 'zero-progress': intent['bodyDelta'] = 0
                    elif mutation == 'finished': intent['bodyDelta'] = 1
                    elif mutation == 'nan': intent['bodyDelta'] = float('nan')
                    elif mutation == 'not-native': intent['bodyNative'] = False
                    elif mutation == 'allocated-reader': intent['readerUnallocated'] = False
                    elif mutation == 'allocated-explicit': intent['explicitUnallocated'] = False
                    elif mutation == 'prefix-replaced': intent['exactPrefixRetained'] = False
                    elif mutation == 'reader-moved': intent['queueAfter'][1], intent['queueAfter'][-1] = intent['queueAfter'][-1], intent['queueAfter'][1]
                    elif mutation == 'reader-id': intent['queueBefore'][1]['item'] = 999
                    elif mutation == 'body-id': intent['queueBefore'][0]['item'] = 999
                    elif mutation == 'duplicate-ref': intent['queueAfter'][-1]['ref'] = intent['queueAfter'][0]['ref']
                    elif mutation == 'suffix-item': intent['queueAfter'][-1]['item'] = 999
                    elif mutation == 'suffix-type': intent['queueAfter'][-1]['type'] = 'ISEquipWeaponAction'
                    elif mutation == 'suffix-absent': intent['queueAfter'].pop()
                    elif mutation == 'physical-change': intent['afterSnapshot']['worn']['worn'] = True
                    elif mutation == 'automatic-wear': result['wornRestoreCount'] = 1
                    elif mutation == 'reader-skipped': later['readerCompletedBeforeExplicit'] = False
                    elif mutation == 'explicit-not-run': later['explicitProgress'] = False
                    elif mutation == 'reader-unread': later['explicitSnapshot']['tailRead'] = False
                    elif mutation == 'unpaid': result['after']['resources'][0]['amount'] = 2
                    with self.subTest(case=case, kind=kind, mutation=mutation):
                        self.assertTrue(verify(args))

    def test_transfer_requires_original_manual_release_and_exact_available_carried_destination(self):
        for kind in ('sp', 'mp'):
            for mutation in ('destination-id', 'unavailable', 'disallowed', 'full', 'not-carried', 'not-worn',
                             'manual-release-absent', 'manual-release-reader', 'redundant-auto-release',
                             'wrong-final-hand', 'wrong-container', 'tool-root', 'wrong-destination-content', 'duplicate-tool'):
                args = copy.deepcopy(evidence(TRANSFER, kind)); result = args[1]; later = result['laterWorn']
                destination = later['intent']['destination']
                if mutation == 'destination-id': destination['id'] = 999
                elif mutation == 'unavailable': destination['available'] = False
                elif mutation == 'disallowed': destination['allowed'] = False
                elif mutation == 'full': destination['room'] = False
                elif mutation == 'not-carried': destination['root'] = False
                elif mutation == 'not-worn': result['after']['destination']['worn'] = False
                elif mutation == 'manual-release-absent': later['manualUnequipProgress'] = False
                elif mutation == 'manual-release-reader': later['manualUnequipSnapshot']['tailRead'] = False
                elif mutation == 'redundant-auto-release': result['restoreCount'] = 1
                elif mutation == 'wrong-final-hand': result['after']['primary'] = 102
                elif mutation == 'wrong-container': result['after']['resources'][0]['container'] = 999
                elif mutation == 'tool-root': result['after']['resources'][0]['root'] = True
                elif mutation == 'wrong-destination-content': result['after']['destination']['contents'] = [999]
                elif mutation == 'duplicate-tool': result['after']['resources'][0]['count'] = 2
                with self.subTest(kind=kind, mutation=mutation): self.assertTrue(verify(args))

    def test_same_and_exclusive_wear_require_exact_later_item_and_no_tool_rewear(self):
        for case in (WEAR, EXCLUSIVE):
            for mutation in ('wrong-item', 'wrong-slot', 'wrong-class', 'wrong-exclusive', 'tool-reworn',
                             'early-choice', 'later-choice-not-worn', 'manual-release-invented'):
                args = copy.deepcopy(evidence(case, 'mp')); result = args[1]; prep = args[2][0]
                if mutation == 'wrong-item': result['after']['choice']['slotItem'] = 999
                elif mutation == 'wrong-slot': result['after']['choice']['slot'] = 'base:hat'
                elif mutation == 'wrong-class': prep['choiceClass'] = 'InventoryItem'
                elif mutation == 'wrong-exclusive': prep['choiceExclusive'] = not prep['choiceExclusive']
                elif mutation == 'tool-reworn': result['after']['worn'].update(slotItem=101, worn=True)
                elif mutation == 'early-choice': result['tailSnapshot']['choice'].update(slotItem=108, worn=True)
                elif mutation == 'later-choice-not-worn': result['after']['choice']['worn'] = False
                elif mutation == 'manual-release-invented': result['laterWorn']['manualUnequipProgress'] = True
                with self.subTest(case=case, mutation=mutation): self.assertTrue(verify(args))
