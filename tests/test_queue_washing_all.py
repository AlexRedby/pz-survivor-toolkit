"""Reject WashFix All claims without exact native actions and resource receipts."""

import copy
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from tests.test_queue_washing import body_evidence, evidence, mixed_evidence, washing


def current_all(case, kind='sp', mode='toolkit'):
    selection, row, prep, receipt = evidence(kind=kind, mode=mode)
    selection['cases'] = [case]
    prep.update(case=case, washFixAllSourceVerified=True)
    prep['sink']['ownerToken'] = case + ':client1:1'
    receipt.update(case=case)
    receipt['sink']['source'] = prep['sink']
    clothes = prep['garments']
    clothes[0]['initialEndpoint'] = 'root'
    clothes[1]['initialEndpoint'] = 'bag'
    bandage_reset = case == 'all-bandage-reset'
    delayed = case in washing.DELAY_CASES
    delayed_reset = case == 'all-delayed-replica-reset'
    reset = case == 'all-reset-after-first' or bandage_reset or delayed_reset
    changed = case == 'all-changed-endpoint'
    detached = changed and kind == 'mp'
    full = case == 'all-bandage-capacity'
    lost = case == 'all-bandage-lost-destination'
    transform = full or lost or bandage_reset
    if transform:
        clothes.pop()
        receipt['garments'].pop()
        prep['allIds'].remove(101)
        prep['allIds'].append(102)
        prep['allIds'].sort()
    input_ids = [item['id'] for item in clothes]
    row.update(washFixAllSourceVerified=True, reset=reset, originalTailStarted=not reset,
               returnsBeforeRead=not reset, records=[], progression=[])
    row['menu'].update(choice='all', noSoap=False, washYourself=False, cleanBandages=transform,
                       requested=len(clothes), inputIds=input_ids,
                       soapList=dict(shape='java-list', count=1, ownOnly=True, items=[prep['soap']]),
                       endpointsAtBuild=[dict(id=item['id'], endpoint=item['initialEndpoint']) for item in clothes])
    receipt['interveningItems'] = []
    receipt['garments'][0].update(rootCount=1, sourceCount=0)
    final_ids = set(prep['allIds'])
    spent_water = 5 * len(clothes)
    spent_soap = len(clothes)
    for i, garment in enumerate(clothes):
        item_id = garment['id']
        if i and not changed:
            record_transfer(row, item_id, 'pickup')
        if not (i and (delayed_reset or detached)):
            record_wash(row, garment, 187.5)
        if i and not (changed or reset):
            record_transfer(row, item_id, 'return')
    if changed:
        control = dict(clothes[1], id=103)
        control.pop('initialEndpoint')
        receipt['inventoryChange'] = dict(case=case, actorId=1, bagId=10,
                                          movedId=101, before='bag', after='root', intervening=[control])
        receipt['interveningItems'] = [dict({k: v for k, v in control.items() if not k.startswith('required')},
                                            rootCount=0, sourceCount=1, totalCount=1)]
        final_ids.add(103)
        row['endpointTransfer'] = dict(id=101, progress=True, sameReference=not detached, capturedDetached=detached,
                                       fromBag=True, toRoot=True, menuReferenceHeld=True, transactionDuration=50)
        receipt['garments'][1].update(rootCount=1, sourceCount=0)
        if detached:
            spent_water, spent_soap = 5, 1
            receipt['garments'][1] = dict({k: v for k, v in clothes[1].items() if not k.startswith('required') and k != 'initialEndpoint'},
                                           rootCount=1, sourceCount=0, totalCount=1)
    if reset and not bandage_reset:
        spent_water, spent_soap = 5, 1
        receipt['garments'][1] = dict({k: v for k, v in clothes[1].items() if k != 'initialEndpoint'},
                                     rootCount=1, sourceCount=0, totalCount=1)
        row.update(resetProof=dict(method='ISTimedActionQueue.clear', id=101, rootObserved=True, oldTailRemoved=True,
                                   freshIndependent=True, progress=.1, beforeGeneration=3, afterGeneration=4,
                                   freshGeneration=4, paid=dict(id=100, soapUses=19, waterAmount=10)),
                   lateObservedMs=3200)
    if delayed:
        rival = {k: v for k, v in clothes[1].items() if k != 'initialEndpoint'} | dict(id=107)
        receipt.update(replicaHeld=dict(case=case, actorId=1, bagId=10, selectedId=101, selectedKind=clothes[1]['kind'],
                                        rival=rival, selectedRoot=True, selectedSourceAbsent=True,
                                        soapUses=19, waterAmount=10, heldAt=2000),
                       replicaRelease=dict(case=case, actorId=1, selectedId=101, rivalId=107,
                                           reset=delayed_reset, releasedAt=2100))
        receipt['interveningItems'] = [dict({k: v for k, v in rival.items() if not k.startswith('required')},
                                            rootCount=1, sourceCount=0, totalCount=1)]
        row.update(replicaWaitCount=2, replicaGap=dict(id=101, rivalId=107, attempt=2, waitCount=2,
                                                      selectedRootAbsent=True, selectedBagAbsent=True, rivalRoot=True,
                                                      waitRecorded=True),
                   replicaArrived=dict(id=101, root=True, sourceAbsent=True, afterReset=delayed_reset))
        row['records'][2:2] = [dict(id=101, kind='WMI_WaitForInvUpdate', wmiSelectedId=101, methodsUnchanged=True)
                               for _ in range(2)]
        final_ids.add(107)
        if delayed_reset:
            row['resetProof'].update(waitingForReplica=True)
            row['resetProof'].pop('progress')
            row['resetProof'].pop('paid')
    if transform:
        prep['bandage'] = dict(id=102, kind='Base.BandageDirty', afterType='Base.Bandage', favorite=True, blood=0,
                               baselineClean=[], waterOverride=2)
        if full:
            control = dict(id=104, kind='Base.Bandage', favorite=False, blood=0)
            receipt['inventoryChange'] = dict(case=case, actorId=1, bagId=10, capacityBefore=28, capacityAfter=0,
                                              roomBefore=True, roomAfter=False, intervening=[control])
            receipt['interveningItems'] = [dict(control, rootCount=1, sourceCount=0, totalCount=1)]
            receipt.update(destinationCapacity=0, destinationWorn=True, destinationRoomForResult=False)
            final_ids.add(104)
        receipt['bandage'] = dict(input=dict(id=102, kind=False, favorite=False, blood=False, rootCount=0,
                                             sourceCount=0, totalCount=0), baselineClean=[],
                                  created=[dict(id=105, kind='Base.Bandage', favorite=True, blood=0, rootCount=int(lost or full),
                                                sourceCount=int(not (lost or full)), totalCount=1)])
        row.update(bandageMode=True, newBandageTransfers=0)
        row['menu'].update(bandageInputIds=[102], bandageWater=2)
        record_transfer(row, 102, 'pickup')
        record_wash(row, prep['bandage'], 100, afterType='Base.Bandage', favorite=True,
                    waterOverride=2, returnContainerMatches=True)
        final_ids = (final_ids - {102}) | {105}
        spent_water += 2
        if bandage_reset:
            second = dict(prep['bandage'], id=106, favorite=False)
            spec = prep['bandage']
            spec['inputs'] = [{k: spec[k] for k in ('id', 'kind', 'afterType', 'favorite', 'blood')}, second]
            prep['allIds'].append(106)
            prep['allIds'].sort()
            final_ids.add(106)
            receipt['bandage']['inputs'] = [receipt['bandage'].pop('input'),
                                            dict(id=106, kind='Base.BandageDirty', favorite=False, blood=0,
                                                 rootCount=1, sourceCount=0, totalCount=1)]
            row['menu']['bandageInputIds'].append(106)
            record_transfer(row, 106, 'pickup')
            record_wash(row, second, 100, afterType='Base.Bandage', favorite=False, waterOverride=2,
                        returnContainerMatches=True)
            # Live WashFix admits both pickup objects before either pickup callback adds a wash.
            row['records'][2], row['records'][3] = row['records'][3], row['records'][2]
            row.update(resetProof=dict(method='ISTimedActionQueue.clear', id=106, rootObserved=True, oldTailRemoved=True,
                                       freshIndependent=True, progress=.1, beforeGeneration=3, afterGeneration=4,
                                       freshGeneration=4, paid=dict(id=100, soapUses=19, waterAmount=8,
                                                                    consumedBandageId=102, cleanBandageId=105)),
                       lateObservedMs=3200)
        if lost:
            receipt.update(destinationLoss=dict(case=case, actorId=1, bagId=10, bagAbsent=True, unworn=True,
                                                inputId=102, inputRoot=True, destinationEmpty=True, waterBefore=10,
                                                soapBefore=19), detachedBagEmpty=True, bagRootCount=0)
            row.update(destinationLossObserved=True, destinationLossProgress=.08)
            final_ids.remove(10)
    if changed or full:
        row['inventoryChangeObserved'] = copy.deepcopy(receipt['inventoryChange'])
    receipt['soap']['uses'] = prep['soap']['uses'] - spent_soap
    receipt['sink'].update(amount=15 - spent_water, fluidAmount=15 - spent_water)
    receipt['allIds'] = sorted(final_ids)
    row.update(copy.deepcopy({k: v for k, v in receipt.items() if k != 'case'}))
    row['actualResources'] = copy.deepcopy(receipt)
    return selection, row, prep, receipt


def record_transfer(row, item_id, phase):
    pickup = phase == 'pickup'
    row['progression'].append(dict(id=item_id, kind=phase))
    row['records'].append(dict(id=item_id, kind='ISInventoryTransferAction', progress=True, methodsUnchanged=True,
                               pickup=pickup, returned=not pickup, endpointsMatch=True, transactionDuration=50,
                               wmiSelectedId=item_id if pickup else None, allowMissingItems=not pickup,
                               nativePickup=pickup))


def record_wash(row, item, duration, **fields):
    row['progression'].append(dict(id=item['id'], kind='wash'))
    row['records'].append(dict(id=item['id'], kind='ISWashClothing', progress=True, methodsUnchanged=True,
                               inputRoot=True, sinkMatches=True, bloodAmount=item['blood'], dirtAmount=item.get('dirt', 0),
                               noSoap=False, duration=duration, nativeTime=int(duration), nativeMaxTime=duration,
                               durationModifier=1, **fields))


class WashingAllTests(unittest.TestCase):
    def test_short_host_pickup_requires_its_own_completed_transaction_between_ticks(self):
        samples = current_all('all-bandage-lost-destination', kind='mp')
        pickup = samples[1]['records'][1]
        pickup['progress'] = False
        self.assertTrue(washing.check_case(*samples))
        proof = dict(id=102, transaction=7, done=True, rejected=False, finished=True)
        pickup['completedPickup'] = proof
        self.assertEqual([], washing.check_case(*samples))
        for change in (dict(id=100), dict(transaction=0), dict(transaction=True),
                       dict(done=False), dict(rejected=True), dict(finished=False)):
            pickup['completedPickup'] = proof | change
            self.assertTrue(washing.check_case(*samples), change)
        pickup['completedPickup'] = proof
        pickup['transactionDuration'] = 1
        self.assertTrue(washing.check_case(*samples))
        pickup['transactionDuration'] = 50
        samples[0]['kind'] = 'sp'
        self.assertTrue(washing.check_case(*samples))

    def test_exact_native_and_toolkit_outcomes(self):
        for case in washing.ALL_CASES:
            for kind in ('mp',) if case in washing.DELAY_CASES else ('sp', 'mp'):
                for mode in ('native', 'toolkit'):
                    with self.subTest(case=case, kind=kind, mode=mode):
                        samples = current_all(case, kind, mode)
                        washing.validate(samples[0])
                        self.assertEqual([], washing.check_case(*samples))

    def test_paid_bandage_competition_keeps_the_unrelated_clean_in_root(self):
        def recorded(kind):
            selection, row, prep, receipt = current_all('all-bandage-capacity', kind)
            selection['options']['washing_bandage_competing_result'] = True
            change = receipt['inventoryChange']
            change.update(competingResult=True, capacityAfter=change['capacityBefore'], roomAfter=True)
            control = change['intervening'][0]
            control['favorite'] = True
            receipt['interveningItems'][0]['favorite'] = True
            receipt.update(destinationCapacity=change['capacityBefore'], destinationRoomForResult=True)
            output = receipt['bandage']['created'][0]
            output.update(rootCount=0, sourceCount=1)
            receipt['bandageCompetition'] = dict(case=prep['case'], actorId=prep['actorId'], bagId=prep['bagId'],
                method='OnWaterAmountChange', inputId=prep['bandage']['id'], outputId=output['id'],
                controlId=control['id'], before=receipt['sink']['amount'] + prep['bandage']['waterOverride'],
                after=receipt['sink']['amount'], outputInBag=True, controlInRoot=True, roomForControl=True)
            return selection, row, prep, receipt

        def copy_client(row, receipt):
            row.update(copy.deepcopy({key: value for key, value in receipt.items() if key != 'case'}))
            row['actualResources'] = copy.deepcopy(receipt)
            row['inventoryChangeObserved'] = copy.deepcopy(receipt['inventoryChange'])

        for kind in ('sp', 'mp'):
            selection, row, prep, receipt = recorded(kind)
            copy_client(row, receipt)
            washing.validate(selection)
            self.assertEqual([], washing.check_case(selection, row, prep, receipt))
            with self.assertRaisesRegex(ValueError, 'requires only'):
                washing.validate(dict(selection, cases=['all-mixed-inventory']))
        for fault in (
                lambda receipt: receipt['bandageCompetition'].update(method='later-id-diff'),
                lambda receipt: receipt['bandageCompetition'].update(outputId=104),
                lambda receipt: receipt['bandageCompetition'].update(before=receipt['sink']['amount']),
                lambda receipt: receipt['interveningItems'][0].update(rootCount=0, sourceCount=1),
                lambda receipt: receipt['bandage']['created'][0].update(rootCount=1, sourceCount=0),
                lambda receipt: receipt.update(destinationRoomForResult=False)):
            with self.subTest(fault=fault):
                selection, row, prep, receipt = recorded('mp')
                fault(receipt)
                copy_client(row, receipt)
                self.assertTrue(washing.check_case(selection, row, prep, receipt))
        selection, row, prep, receipt = recorded('mp')
        copy_client(row, receipt)
        case = prep['case']
        identity = dict(suite='washing', kind='mp', mode='toolkit', actor='client1')
        client = [dict(identity, event='setup', cases=[case], expected=1, queueEnabled=True, nativeDurations=True),
                  dict(row, **identity, event='case', id=case),
                  dict(identity, event='complete', cases=[case], expected=1, performed=1, failed=0, skipped=0)]
        events = [('PREPARED', prep), ('INVENTORY_CHANGED', receipt['inventoryChange']),
                  ('BANDAGE_COMPETITION', receipt['bandageCompetition']), ('VERIFIED', receipt)]
        with tempfile.TemporaryDirectory() as output:
            root = Path(output)
            (root / 'client1-launch.log').write_text(''.join('[QUEUE_CHECK] ' + json.dumps(entry) + '\n' for entry in client)
                                                     + '[WASHING_TEST] COMPLETE\n')
            def server(observed):
                (root / 'server-launch.log').write_text('\n'.join('[WASHING_TEST] ' + key + ' ' + json.dumps(value)
                                                                  for key, value in observed))
            server(events)
            self.assertEqual([], washing.verify(root, selection, {})['issues'])
            server(events[:2] + events[3:])
            self.assertTrue(washing.verify(root, selection, {})['issues'])

    def test_bandage_reset_distinguishes_admission_and_progression(self):
        for fault in (
                lambda row: row['records'].__setitem__(2, copy.deepcopy(row['records'][1])),
                lambda row: row['records'][2].update(id=999),
                lambda row: row['records'][3].update(methodsUnchanged=False),
                lambda row: row['records'][3].update(failedBoundary=True),
                lambda row: row['progression'].__setitem__(slice(2, 4), reversed(row['progression'][2:4]))):
            with self.subTest(fault=fault):
                selection, row, prep, receipt = current_all('all-bandage-reset', 'sp', 'native')
                fault(row)
                self.assertTrue(washing.check_case(selection, row, prep, receipt))

    def test_false_endpoint_capacity_and_partial_reset_claims_fail(self):
        for case, falsify in (
                ('all-mixed-inventory', lambda row, prep, receipt: row['records'][1].update(wmiSelectedId=888)),
                ('all-changed-endpoint', lambda row, prep, receipt: row['endpointTransfer'].update(sameReference=False)),
                ('all-changed-endpoint', lambda row, prep, receipt: row['endpointTransfer'].pop('menuReferenceHeld')),
                ('all-changed-endpoint', lambda row, prep, receipt: receipt['interveningItems'][0].update(blood=0)),
                ('all-changed-endpoint', lambda row, prep, receipt: row['records'][0].update(behavior=washing.BEHAVIOR)),
                ('all-reset-after-first', lambda row, prep, receipt: row['resetProof']['paid'].update(soapUses=18)),
                ('all-reset-after-first', lambda row, prep, receipt: row['records'][2].update(revivedAfterReset=True)),
                ('all-bandage-capacity', lambda row, prep, receipt: receipt['bandage']['created'][0].update(id=104)),
                ('all-bandage-capacity', lambda row, prep, receipt: row.update(newBandageTransfers=1)),
                ('all-bandage-capacity', lambda row, prep, receipt: receipt['bandage']['created'][0].update(rootCount=0, sourceCount=1)),
                ('all-bandage-capacity', lambda row, prep, receipt: receipt.update(destinationRoomForResult=True)),
                ('all-bandage-reset', lambda row, prep, receipt: row['resetProof']['paid'].update(cleanBandageId=11)),
                ('all-bandage-reset', lambda row, prep, receipt: receipt['bandage']['inputs'][1].update(totalCount=0)),
                ('all-bandage-lost-destination', lambda row, prep, receipt: receipt.update(detachedBagEmpty=False)),
                ('all-bandage-lost-destination', lambda row, prep, receipt: row.update(destinationLossObserved=False)),
                ('all-delayed-replica', lambda row, prep, receipt: row['replicaGap'].update(rivalRoot=False)),
                ('all-delayed-replica', lambda row, prep, receipt: receipt['replicaRelease'].update(selectedId=107)),
                ('all-delayed-replica', lambda row, prep, receipt: row['records'][2].update(wmiSelectedId=107)),
                ('all-delayed-replica-reset', lambda row, prep, receipt: row['replicaArrived'].update(afterReset=False)),
                ('all-delayed-replica-reset', lambda row, prep, receipt: row['records'][2].update(postReset=True))):
            with self.subTest(case=case, falsify=falsify):
                selection, row, prep, receipt = current_all(case, 'mp' if case in washing.DELAY_CASES else 'sp')
                falsify(row, prep, receipt)
                row.update(copy.deepcopy({k: v for k, v in receipt.items() if k != 'case'}))
                row['actualResources'] = copy.deepcopy(receipt)
                self.assertTrue(washing.check_case(selection, row, prep, receipt))

    def test_current_body_wash_keeps_makeup_through_fractional_payment(self):
        case = 'body-water-limited'
        selection, row, prep, receipt = body_evidence(case, 'mp', 'toolkit')
        prepare_parts = prep['body']['parts']
        prepare_parts[0].update(blood=216 / 255, dirt=191 / 255)
        prepare_parts[1].update(dirt=165 / 255)
        prep['bodySource'] = 'WMI_WashYourself'
        receipt['body'] = dict(parts=copy.deepcopy(prepare_parts), makeupIds=[prep['makeup']['id']])
        receipt['body']['parts'][0].update(blood=108 / 255, dirt=96 / 255)
        receipt['body']['parts'][1].update(dirt=83 / 255)
        receipt['makeup'].update(rootCount=1, totalCount=1, worn=True)
        receipt['allIds'] = prep['allIds']
        row.update(copy.deepcopy({k: v for k, v in receipt.items() if k != 'case'}))
        row.update(bodySource=prep['bodySource'], actualResources=copy.deepcopy(receipt))
        row['records'][0].update(kind='WMI_WashYourself', behavior=None, sourceProof=False, waterLimit=2,
                                 durationModifier=1, nativeMaxTime=70, nativeTime=70)
        self.assertEqual([], washing.check_case(selection, row, prep, receipt))
        row['records'][0].update(behavior='native.ISWashYourself', sourceProof=True)
        self.assertTrue(washing.check_case(selection, row, prep, receipt))

    def test_modern_all_requires_protected_body_to_begin_after_the_item_returns(self):
        selection, row, prep, receipt = mixed_evidence('mixed-all', 'sp', 'toolkit')
        prep['bodySource'] = 'WMI_WashYourself'
        body = row['bodyEvidence']
        body['bodySource'] = prep['bodySource']
        body['records'][0].update(kind='WMI_WashYourself', behavior=None, sourceProof=False, waterLimit=2)
        row['progression'] = [dict(kind=kind, id=ident) for ident in row['menu']['inputIds']
                              for kind in ('pickup', 'wash', 'return')] + [dict(kind='body')]
        self.assertEqual([], washing.check_case(selection, row, prep, receipt))
        row['progression'].insert(0, row['progression'].pop())
        self.assertTrue(washing.check_case(selection, row, prep, receipt))

    def test_detached_host_menu_cannot_charge_the_replacement_or_the_new_replica(self):
        selection, row, prep, receipt = current_all('all-changed-endpoint', kind='mp')
        receipt['sink'].update(amount=5, fluidAmount=5)
        receipt['soap']['uses'] = 18
        row.update(copy.deepcopy({k: v for k, v in receipt.items() if k != 'case'}))
        row['actualResources'] = copy.deepcopy(receipt)
        self.assertTrue(washing.check_case(selection, row, prep, receipt))

    def test_delayed_replica_stage_and_receipts_are_host_only(self):
        project = Path(__file__).resolve().parents[1]
        selection, row, prep, receipt = current_all(washing.DELAY_CASES[0], kind='mp')
        with self.assertRaisesRegex(ValueError, 'requires menu Host'):
            washing.validate(dict(selection, kind='sp', options={}))
        sources = washing.sources(project, selection)
        self.assertIn(project / 'tests/native_queue/washing/java/ReplicaGate.java', sources)
        self.assertIn(Path(washing.fixture_java.__file__), sources)
        self.assertNotIn(Path(washing.fixture_java.__file__),
                         washing.sources(project, dict(selection, cases=[washing.ALL_CASES[0]])))
        with patch.object(washing.craft, 'stage_common'), patch.object(washing, 'stage_replica_gate') as gate:
            washing.stage(project, None, None, None, selection, {}, {})
            gate.assert_called_once()
            gate.reset_mock()
            washing.stage(project, None, None, None, dict(selection, cases=[washing.ALL_CASES[0]]), {}, {})
            gate.assert_not_called()
        for case in washing.DELAY_CASES:
            selection, row, prep, receipt = current_all(case, kind='mp')
            context = dict(suite='washing', kind='mp', mode='toolkit', actor='client1')
            rows = [dict(context, event='setup', cases=[case], expected=1, queueEnabled=True, nativeDurations=True),
                    dict(row, **context, event='case', id=case),
                    dict(context, event='complete', cases=[case], expected=1, performed=1, failed=0, skipped=0)]
            lines = ['[WASHING_TEST] ' + key + ' ' + json.dumps(value) for key, value in
                     [('PREPARED', prep), ('REPLICA_HELD', receipt['replicaHeld']),
                      ('REPLICA_RELEASED', receipt['replicaRelease']), ('VERIFIED', receipt)]]
            with tempfile.TemporaryDirectory() as output:
                root = Path(output)
                (root / 'client1-launch.log').write_text(''.join('[QUEUE_CHECK] ' + json.dumps(entry) + '\n' for entry in rows)
                                                         + '[WASHING_TEST] COMPLETE\n')
                authority = root / 'server-launch.log'
                authority.write_text('\n'.join(lines))
                self.assertEqual([], washing.verify(root, selection, {})['issues'])
                authority.write_text('\n'.join([lines[0], lines[2], lines[1], lines[3]]))
                self.assertTrue(washing.verify(root, selection, {})['issues'])

    def test_host_inventory_change_requires_a_separate_authority_state(self):
        selection, row, prep, receipt = current_all('all-changed-endpoint', kind='mp')
        context = dict(suite='washing', kind='mp', mode='toolkit', actor='client1')
        rows = [dict(context, event='setup', cases=selection['cases'], expected=1, queueEnabled=True, nativeDurations=True),
                dict(row, **context, event='case', id=prep['case']),
                dict(context, event='complete', cases=selection['cases'], expected=1, performed=1, failed=0, skipped=0)]
        change_log = '[WASHING_TEST] INVENTORY_CHANGED ' + json.dumps(receipt['inventoryChange']) + '\n'
        prep_log = '[WASHING_TEST] PREPARED ' + json.dumps(prep) + '\n'
        end_log = '[WASHING_TEST] VERIFIED ' + json.dumps(receipt) + '\n'
        with tempfile.TemporaryDirectory() as output:
            root = Path(output)
            (root / 'client1-launch.log').write_text(''.join('[QUEUE_CHECK] ' + json.dumps(entry) + '\n' for entry in rows)
                                                     + '[WASHING_TEST] COMPLETE\n')
            authority = root / 'server-launch.log'
            authority.write_text(prep_log + change_log + end_log)
            self.assertEqual([], washing.verify(root, selection, {})['issues'])
            authority.write_text(prep_log + end_log)
            self.assertTrue(washing.verify(root, selection, {})['issues'])
