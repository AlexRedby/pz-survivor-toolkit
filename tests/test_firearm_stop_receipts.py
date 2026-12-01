"""Reject resumed payments, refunded magazines and foreign stop receipts."""
import copy
import unittest
from tests.test_firearm_restoration_receipts import sample
from tools.queue_checks.adapters import firearm_restoration_verifier as firearms
from tools.queue_checks.adapters import firearm_stop_verifier as stops


def fixture(case, kind='sp', secondary=4):
    ids, _, row = sample()
    ids['case'] = case; ids['baseline']['case'] = case
    ids['baseline']['items'][0]['ammunition'] = dict(firearms.EMPTY)
    stage = stops.stage(case); prep = stage == 'prep'; rack = stage == 'rack'
    row.update(case=case, before=copy.deepcopy(ids['baseline']), producer='ISInventoryPaneContextMenu.createMenu/onInsertMagazine',
               menuSource='ActionQueueFirearmRestoration.lua', expectedBodyItemId=1, forceReequip=case.endswith('-force'),
               canceled=True, cancelStage=stage, cancelType='ISEquipWeaponAction' if prep else 'ISRackFirearm' if rack else 'ISInsertMagazine',
               cancelEntrypoint='ISBaseTimedAction.forceStop', cancelNativeRef='native-stop', cancelStartedAt=50,
               nativeStop=True, nativeDrained=True, nativeStopCleanup=True, stopCommitted=False,
               tailProgress=False, bodyProgress=not prep, cancelReceipts=[],
               actions=[dict(type='ISInsertMagazine', itemId=1)],
               equipNative=dict(type='ISEquipWeaponAction', itemId=1, nativeSource='ISEquipWeaponAction.lua', started=True, nativeRef='native-stop'))
    row['cancelStopSource'] = row['cancelType'] + '.lua'
    row['cancelBefore'] = stops.snapshot(ids, primary=3 if prep else 1, secondary=4 if prep else secondary)
    for key in ('ejectNative', 'returnGate', 'equipStarts', 'builderSource', 'tailGate'):
        row.pop(key)
    row['diagnostics']['transfers'].pop()
    row['bodyNative']['nativeRef'] = 'insert-native' if rack else 'native-stop'
    row['bodyNative']['performRef'] = row['bodyNative']['nativeRef']
    if prep:
        row['bodyNative'].pop('started'); row['bodyNative'].pop('completed')
    else:
        row['equipNative'].update(completed=True, performEntered=True)
        if not rack: row['bodyNative'].pop('completed')
    if rack:
        row['childNative'].update(completed=False, nativeRef='native-stop')
        row['bodyNative'].update(startedAt=10, finishedAt=20, elapsedMs=10)
    else:
        row.pop('childNative')
    restore = prep or case.endswith('-force')
    result = stops.snapshot(ids, primary=3 if restore else 1, secondary=4 if restore else secondary)
    row['after'] = copy.deepcopy(result); result['authority'] = True; row['authority'] = result
    if kind == 'mp':
        row['cancelStarted'] = dict(protocol=1, player=0, transaction=123, token='00000000-0000-0000-0000-000000000001', kind=row['cancelType'], state='started')
        row['cancelReceipts'] = [dict(row['cancelStarted'], state='canceled')]
        if rack: row['insertStarted'] = dict(row['cancelStarted'], kind='ISInsertMagazine', transaction=111, token='00000000-0000-0000-0000-000000000002')
    return ids, result, row


class FirearmStopReceipts(unittest.TestCase):
    def test_exact_native_stop_boundaries_sp_and_menu_host(self):
        for case in stops.CASES:
            for kind in ('sp', 'mp'):
                for secondary in (False, 4):
                    with self.subTest(case=case, kind=kind, secondary=secondary):
                        ids, result, row = fixture(case, kind, secondary)
                        self.assertEqual([], firearms.seed_errors(ids))
                        self.assertEqual([], firearms.result_errors(ids, result, authority=True))
                        self.assertEqual([], firearms.result_errors(ids, dict(row['after'], authority=False), authority=False))
                        self.assertEqual([], firearms.evidence_errors(row, ids, dict(kind=kind)))

    def test_stop_result_rejects_replayed_effects_returns_and_decoy_changes(self):
        for case in stops.CASES:
            for mutate in (lambda r:r['items'][0].update(container='bag'),
                           lambda r:r['items'][0]['ammunition'].update(roundChambered=True),
                           lambda r:r['items'][0]['ammunition'].update(count=2),
                           lambda r:r['items'][1]['ammunition'].update(count=1),
                           lambda r:r['items'][4].update(amount=0),
                           lambda r:r.update(primary=999), lambda r:r.update(secondary=999)):
                ids, result, _ = fixture(case); mutate(result)
                with self.subTest(case=case): self.assertTrue(firearms.result_errors(ids, result, authority=True))
            ids, result, _ = fixture(case)
            if stops.stage(case) == 'rack': result['items'].append(copy.deepcopy(ids['baseline']['items'][-1]))
            else: result['items'].pop()
            self.assertTrue(firearms.result_errors(ids, result, authority=True))

    def test_stop_evidence_requires_genuine_native_stop_and_no_tail_or_returns(self):
        for case in stops.CASES:
            for mutate in (lambda r:r.update(nativeStop=False), lambda r:r.update(nativeDrained=False),
                           lambda r:r.update(nativeStopCleanup=False),
                           lambda r:r.update(stopCommitted=True), lambda r:r.update(tailProgress=True),
                           lambda r:r.update(forceReequip=not r['forceReequip']),
                           lambda r:r.update(cancelEntrypoint='controller.cancel'),
                           lambda r:r.update(cancelStopSource='fixture.lua'),
                           lambda r:r.update(cancelNativeRef=False),
                           lambda r:r['cancelBefore']['items'][0].update(container='bag'),
                           lambda r:r['cancelBefore']['items'][0]['ammunition'].update(roundChambered=True),
                           lambda r:r['equipNative'].update(itemId=2),
                           lambda r:r['diagnostics']['transfers'][0].update(performed=False),
                           lambda r:r['diagnostics']['transfers'].append(copy.deepcopy(r['diagnostics']['transfers'][0])),
                           lambda r:r['diagnostics']['transfers'][1].update(source=r['diagnostics']['transfers'][0]['source'])):
                ids, _, row = fixture(case); mutate(row)
                with self.subTest(case=case): self.assertTrue(firearms.evidence_errors(row, ids, dict(kind='sp')))

    def test_preparation_stop_is_before_paid_equip_or_body(self):
        for mutate in (lambda r:r['equipNative'].update(completed=True),
                       lambda r:r['equipNative'].update(performEntered=True),
                       lambda r:r['bodyNative'].update(started=True),
                       lambda r:r.update(bodyProgress=True)):
            ids, _, row = fixture('firearm-insert-stop-prep'); mutate(row)
            self.assertTrue(firearms.evidence_errors(row, ids, dict(kind='sp')))

    def test_generated_rack_stop_requires_paid_parent_and_unpaid_real_child(self):
        for mutate in (lambda r:r['bodyNative'].update(completed=False),
                       lambda r:r['bodyNative'].update(performRef='foreign'),
                       lambda r:r['childNative'].update(sameOperation=False),
                       lambda r:r['childNative'].update(initiallyQueued=True),
                       lambda r:r['childNative'].update(completed=True),
                       lambda r:r['childNative'].update(nativeRef='foreign'),
                       lambda r:r['childNative'].update(started=False)):
            ids, _, row = fixture('firearm-insert-stop-rack'); mutate(row)
            self.assertTrue(firearms.evidence_errors(row, ids, dict(kind='sp')))

    def test_host_stop_is_bound_to_exact_stopped_action_transaction(self):
        for case in stops.CASES:
            for mutate in (lambda r:r.update(cancelReceipts=[]),
                           lambda r:r['cancelReceipts'][0].update(state='completed'),
                           lambda r:r['cancelReceipts'][0].update(transaction=999),
                           lambda r:r['cancelReceipts'][0].update(token=999),
                           lambda r:r['cancelReceipts'][0].update(kind='foreign'),
                           lambda r:r['cancelReceipts'][0].update(player=999),
                           lambda r:r['cancelStarted'].update(transaction=0),
                           lambda r:r['cancelStarted'].update(token=False),
                           lambda r:r['cancelStarted'].update(kind='ISInsertMagazine' if r['cancelType'] != 'ISInsertMagazine' else 'ISRackFirearm')):
                ids, _, row = fixture(case, 'mp'); mutate(row)
                with self.subTest(case=case): self.assertTrue(firearms.evidence_errors(row, ids, dict(kind='mp')))

    def test_generated_rack_stop_cannot_reuse_parent_transaction(self):
        ids, _, row = fixture('firearm-insert-stop-rack', 'mp')
        row['insertStarted'].update(transaction=row['cancelStarted']['transaction'], token=row['cancelStarted']['token'])
        self.assertTrue(firearms.evidence_errors(row, ids, dict(kind='mp')))

    def test_force_off_preserves_observed_secondary_instead_of_assuming_seed(self):
        for boundary in ('body', 'rack'):
            ids, _, row = fixture('firearm-insert-stop-' + boundary, secondary=False)
            row['after']['secondary'] = ids['secondaryId']
            self.assertTrue(firearms.evidence_errors(row, ids, dict(kind='sp')))


if __name__ == '__main__': unittest.main()
