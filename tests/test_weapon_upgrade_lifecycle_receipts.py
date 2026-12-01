"""Reject invented bulk payments, canceled returns and incorrect earned grips."""
from copy import deepcopy
import unittest
from tools.queue_checks.adapters import weapon_upgrade_lifecycle_verifier as v
from tools.queue_checks.adapters import weapon_upgrade_restoration_verifier as a


def fixture(case, kind='sp', secondary=4, reverse=False):
    def item(ident, name, container=None, **extra):
        value = dict(id=ident, type='Base.'+name, favorite=True, condition=10, **extra)
        if container: value['container'] = container
        return value
    ids = dict(case=case, bagId=90, otherBagId=91, gunId=1, toolId=2, primaryId=3, secondaryId=4, tailId=5,
               partId=6, partType='Scope', part=item(6, 'x2Scope'))
    rows = [item(1, 'HuntingRifle', 'bag'),
            item(2, 'Screwdriver', 'other'), item(3, 'Book', 'root'), item(4, 'Pencil', 'root'), item(5, 'WaterBottle', 'root', amount=1)]
    if v.install(case): rows.append(dict(ids['part'], container='root'))
    before = dict(case=case, bagId=90, otherBagId=91, worn=True, otherWorn=True, primary=3, secondary=4, items=rows,
                  attachment=False if v.install(case) else ids['part'],
                  ammunition=dict(count=0, roundChambered=False, spentRoundChambered=False, spentRoundCount=0, containsClip=False, jammed=False))
    if v.bulk(case):
        rows[0]['favorite'] = False
        ids.update(secondPartId=7, secondPartType='Sling', secondPart=item(7, 'AmmoStraps'), partOrder=[7, 6] if reverse else [6, 7])
        before['secondAttachment'] = deepcopy(ids['secondPart'])
    ids['baseline'] = deepcopy(before)
    boundary = v.stage(case); prep = boundary == 'prep'; pickup = boundary == 'pickup'; body = 'ISUpgradeWeapon' if v.install(case) else 'ISRemoveWeaponUpgrade'
    row = dict(case=case, before=deepcopy(before), producer='ISInventoryPaneContextMenu.createMenu/' + ('BulkFirearms.queueAttachments' if v.bulk(case) else 'onUpgradeWeapon'),
               bodyType=body, expectedBodyItemId=1, selectedGunId=1, selectedPartId=6, selectedPartIds=v.order(ids),
               menuExact=True, noP4=True, menuSource='BulkFirearms.lua' if v.bulk(case) else 'ActionQueueWeaponUpgrades.lua', bodySource=body+'.lua',
               forceReequip=case.endswith('-force'), editor=True, editorTicks=5, bodies=[], tailProgress=not bool(boundary), bodyProgress=not prep and not pickup,
               diagnostics=dict(blocked=[], transfers=[]), cancelReceipts=[], actions=[])
    count = 0 if prep or pickup else 1 if boundary == 'body' else 2
    for index in range(count):
        paid = boundary is None or boundary == 'second' and index == 0
        native = dict(ordinal=index+1, type=body, itemId=1, partId=v.order(ids)[index], nativeSource=body+'.lua',
                      started=True, startedAt=10+index*20, duration=50, runningTicks=2, nativeRef='body-'+str(index),
                      handsAtStart=dict(primary=2, secondary=6 if v.install(case) else secondary))
        if paid: native.update(completed=True, performRef=native['nativeRef'], finishedAt=20+index*20)
        row['bodies'].append(native)
    for ident, source in ((1, 'bag'), (2, 'other')):
        row['diagnostics']['transfers'].append(dict(itemId=ident, source=source, destination='root', progress=True,
            nativeRef='transfer-'+str(ident), performed=True, startedSourceCount=1, startedDestinationCount=0, finishSourceCount=0, finishDestinationCount=1))
        if not boundary:
            row['diagnostics']['transfers'].append(dict(itemId=ident, source='root', destination=source, progress=True,
                nativeRef='return-'+str(ident), performed=True, startedSourceCount=1, startedDestinationCount=0, finishSourceCount=0, finishDestinationCount=1))
    if boundary:
        cancel_type = 'ISInventoryTransferAction' if pickup else 'ISEquipWeaponAction' if prep else body
        row.update(canceled=True, cancelStage=boundary, cancelType=cancel_type, cancelEntrypoint='ISBaseTimedAction.forceStop',
                   cancelNativeRef='pickup' if pickup else 'equip' if prep else row['bodies'][-1]['nativeRef'], cancelStopSource=cancel_type+'.lua',
                   nativeStop=True, nativeDrained=True, nativeStopCleanup=True, stopCommitted=False,
                   equipNative=dict(type='ISEquipWeaponAction', itemId=2, started=True, nativeRef='equip', nativeSource='ISEquipWeaponAction.lua'))
        if pickup:
            row.pop('equipNative')
            row.update(pickupNative=dict(type='ISInventoryTransferAction', itemId=2, nativeRef='pickup',
                nativeSource='ISInventoryTransferAction.lua', allocated=True, transactionId=123 if kind=='mp' else 0,
                source='other', destination='root', sourceCount=1, destinationCount=0))
            pending=row['diagnostics']['transfers'][-1]
            for key in ('performed','finishSourceCount','finishDestinationCount','nativeRef'): pending.pop(key)
            pending['progress']=False
        elif not prep: row['equipNative'].update(completed=True, performEntered=True)
        observed = dict(secondary=secondary)
        row['cancelBefore'] = v.stopped_snapshot(ids, observed)
        result = v.stopped_snapshot(ids, observed, final=True)
        if kind == 'mp' and not pickup:
            row['cancelStarted'] = dict(protocol=1, player=0, transaction=123, token='00000000-0000-0000-0000-000000000001', kind=cancel_type, state='started')
            row['cancelReceipts'] = [dict(row['cancelStarted'], state='canceled')]
    else:
        result = v.snapshot(ids, paid=2, collected=False, primary=3, secondary=4, tail=True)
        row['tailGate'] = dict(completed=True, snapshot=v.snapshot(ids, paid=2, collected=False, primary=3, secondary=4))
    row['after'] = deepcopy(result); result['authority'] = True; row['authority'] = result
    return ids, result, row


class AttachmentLifecycleReceipts(unittest.TestCase):
    def test_native_bulk_and_stops_with_exact_paid_prefix_sp_and_host(self):
        for case in v.CASES:
            for kind in ('sp', 'mp'):
                for secondary in (False, 4):
                    for reverse in (False, True):
                        with self.subTest(case=case, kind=kind, secondary=secondary, reverse=reverse):
                            ids, result, row = fixture(case, kind, secondary, reverse)
                            self.assertEqual([], a.seed_errors(ids))
                            self.assertEqual([], a.result_errors(ids, result, authority=True))
                            self.assertEqual([], a.result_errors(ids, dict(row['after'], authority=False), authority=False))
                            self.assertEqual([], a.evidence_errors(row, ids, dict(kind=kind)))

    def test_result_rejects_replayed_effect_wrong_id_return_and_ammunition_changes(self):
        for case in v.CASES:
            mutations = [lambda r:r.update(primary=999), lambda r:r.update(secondary=999),
                         lambda r:r['items'][0].update(container='foreign'), lambda r:r['items'][1].update(condition=1),
                         lambda r:r['ammunition'].update(count=1), lambda r:r['items'].append(deepcopy(r['items'][0])),
                         lambda r:r.update(attachment=dict(id=999))]
            for mutate in mutations:
                ids, result, _ = fixture(case); mutate(result)
                with self.subTest(case=case): self.assertTrue(a.result_errors(ids, result, authority=True))
            if v.stage(case):
                ids, result, _ = fixture(case); next(item for item in result['items'] if item['id']==5)['amount']=0
                self.assertTrue(a.result_errors(ids, result, authority=True))

    def test_genuine_bulk_ui_and_native_payments_cannot_be_substituted(self):
        for mutate in (lambda r:r.update(producer='fixture.direct'), lambda r:r.update(menuSource='fixture.lua'),
                       lambda r:r.update(selectedPartIds=[7, 6]), lambda r:r['bodies'][0].update(completed=False),
                       lambda r:r['bodies'][1].update(partId=6), lambda r:r['bodies'][1].update(performRef='foreign'),
                       lambda r:r['bodies'][1].update(duration=1), lambda r:r['bodies'][1].update(runningTicks=0),
                       lambda r:r['tailGate']['snapshot'].update(attachment=dict(id=6)),
                       lambda r:r['diagnostics']['transfers'][0].update(performed=False)):
            ids, _, row = fixture('upgrade-remove-bulk'); mutate(row)
            self.assertTrue(a.evidence_errors(row, ids, dict(kind='sp')))

    def test_stop_requires_earned_grip_native_stop_and_only_collected_pockets(self):
        for case in v.CASES[1:]:
            for mutate in (lambda r:r.update(nativeStop=False), lambda r:r.update(nativeDrained=False),
                           lambda r:r.update(nativeStopCleanup=False), lambda r:r.update(stopCommitted=True),
                           lambda r:r.update(tailProgress=True), lambda r:r.update(cancelEntrypoint='controller.cancel'),
                           lambda r:r.update(cancelStopSource='fixture.lua'), lambda r:r.update(cancelNativeRef=False),
                           lambda r:r.update(forceReequip=not r['forceReequip']),
                           lambda r:r['cancelBefore']['items'][0].update(container='bag'),
                           lambda r:r['cancelBefore'].update(primary=999), lambda r:r.get('equipNative',r.get('pickupNative')).update(itemId=999),
                           lambda r:r['diagnostics']['transfers'].append(deepcopy(r['diagnostics']['transfers'][0]))):
                ids, _, row = fixture(case); mutate(row)
                with self.subTest(case=case): self.assertTrue(a.evidence_errors(row, ids, dict(kind='sp')))

    def test_second_stop_preserves_first_native_payment_and_unpaid_second(self):
        for mutate in (lambda r:r['bodies'][0].update(completed=False),
                       lambda r:r['bodies'][1].update(completed=True), lambda r:r['bodies'][1].update(nativeRef='foreign'),
                       lambda r:r['cancelBefore'].update(attachment=dict(id=6)),
                       lambda r:r['cancelBefore'].update(secondAttachment=False)):
            ids, _, row = fixture('upgrade-remove-bulk-stop-second'); mutate(row)
            self.assertTrue(a.evidence_errors(row, ids, dict(kind='sp')))

    def test_preparation_preserves_paid_secondary_and_does_not_invent_primary_payment(self):
        for mutate in (lambda r:r['equipNative'].update(completed=True), lambda r:r['equipNative'].update(performEntered=True),
                       lambda r:r.update(bodyProgress=True), lambda r:r['cancelBefore'].update(secondary=4),
                       lambda r:r['cancelBefore'].update(primary=2)):
            ids, _, row = fixture('upgrade-install-stop-prep'); mutate(row)
            self.assertTrue(a.evidence_errors(row, ids, dict(kind='sp')))

    def test_host_stop_requires_exact_unreused_native_transaction(self):
        for case in [case for case in v.CASES[1:] if v.stage(case)!='pickup']:
            for mutate in (lambda r:r.update(cancelReceipts=[]), lambda r:r['cancelReceipts'][0].update(state='completed'),
                           lambda r:r['cancelReceipts'][0].update(token='foreign'), lambda r:r['cancelReceipts'][0].update(transaction=999),
                           lambda r:r['cancelStarted'].update(kind='foreign')):
                ids, _, row = fixture(case, 'mp'); mutate(row)
                with self.subTest(case=case): self.assertTrue(a.evidence_errors(row, ids, dict(kind='mp')))

    def test_allocated_pickup_stop_has_exact_unpaid_native_endpoints_without_timed_action_receipt(self):
        for kind in ('sp','mp'):
            for mutate in (lambda r:r['pickupNative'].update(allocated=False), lambda r:r['pickupNative'].update(sourceCount=0),
                           lambda r:r['pickupNative'].update(destinationCount=1), lambda r:r.update(nativeStopCleanup=False),
                           lambda r:r['pickupNative'].update(nativeSource='fixture.lua'),
                           lambda r:r['diagnostics']['transfers'][-1].update(performed=True),
                           lambda r:r['cancelBefore']['items'][1].update(container='root')):
                ids, _, row = fixture('upgrade-install-stop-pickup-force',kind); mutate(row)
                self.assertTrue(a.evidence_errors(row,ids,dict(kind=kind)))

    def test_force_off_compares_actual_native_secondary_to_final(self):
        ids, _, row = fixture('upgrade-remove-bulk-stop-body', secondary=False)
        row['after']['secondary']=4
        self.assertTrue(a.evidence_errors(row, ids, dict(kind='sp')))


if __name__ == '__main__': unittest.main()
