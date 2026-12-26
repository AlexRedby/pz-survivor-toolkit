"""Fishing receipts must conserve paid portions and user item/hand intentions."""
import copy
import unittest
from tools.queue_checks.adapters import fishing_restoration_verifier as v


def fixture(case):
    def item(ident, kind, where, **extra):
        return dict(dict(id=ident, type=kind, container=where, favorite=True, count=1), **extra)
    hotbar = case == 'fishing-line-hotbar'
    line = case in v.CHANGE_LINE
    spool = dict(delta=1, uses=10, useDelta=.10000000149011612)
    back = dict(slotIndex=1, slotType='Back', model='Shovel Back with Bag')
    ids = dict(case=case, bagId=90, otherBagId=91, rodId=1, decoyId=2, tailId=3, primaryId=4, secondaryId=5)
    items = [item(1, 'Base.FishingRod', 'root' if hotbar else 'bag'), item(2, v.TYPES[case], 'bag'),
             item(3, 'Base.WaterBottle', 'root', amount=1), item(4, 'Base.Book', 'root'), item(5, 'Base.Pencil', 'root')]
    if case != 'fishing-remove':
        ids['inputId'] = 6
        items.append(item(6, v.TYPES[case], 'other', **(spool if line else {'hunger': -.2} if case == 'fishing-food' else {})))
    if line: items[1].update(spool)
    before = dict(case=case, bagId=90, otherBagId=91, worn=True, otherWorn=True, primary=4, secondary=5,
                  lure='Base.MinnowLure' if case == 'fishing-remove' else False,
                  hook='Base.Paperclip', line='Base.Twine', lineCondition=.5, items=items)
    if hotbar:
        ids['hotbar'] = back
        before['hotbar'] = dict(back, attached=True, attachedCount=1)
    ids['baseline'] = before
    after = copy.deepcopy(before); after['authority'] = True; after['items'][2]['amount'] = 0
    if case in ('fishing-attach', 'fishing-hook'): after['items'].pop()
    if case in ('fishing-attach', 'fishing-food'): after['lure'] = v.TYPES[case]
    if case == 'fishing-hook': after['hook'] = v.TYPES[case]
    if line:
        after.update(line=v.TYPES[case], lineCondition=1); after['items'][-1].update(delta=.9000000357627869, uses=9)
    if hotbar:
        after.update(primary=1, hotbar=dict(back, attached=False, attachedCount=0))
    if case == 'fishing-food': after['items'][-1]['hunger'] = -.15
    if case == 'fishing-remove':
        after['lure'] = False; after['items'].append(item(7, 'Base.MinnowLure', 'root', favorite=False))
    def move(ident, source, destination): return dict(itemId=ident, source=source, destination=destination, progress=True)
    def native_move(ident, source, destination):
        return dict(move(ident, source, destination), nativeRef='LuaTimedActionNew:' + source, performed=True,
                    startedSourceCount=1, startedDestinationCount=0, finishSourceCount=0, finishDestinationCount=1)
    transfers = [] if hotbar else [move(1, 'bag', 'root'), move(1, 'root', 'bag')]
    if case != 'fishing-remove':
        transfers.append(move(6, 'other', 'root'))
        if case in ('fishing-line', 'fishing-food'): transfers.append(move(6, 'root', 'other'))
    if hotbar: transfers = [native_move(6, 'other', 'root'), native_move(6, 'root', 'other')]
    evidence = dict(case=case, before=before, producer='ISInventoryPaneContextMenu.createMenu/'+v.CALLBACKS[case],
                    bodyType=v.BODY[case], bodyItemId=ids.get('inputId', 1), selectedInputId=ids.get('inputId', False),
                    selectedRodId=1, menuBoundOriginal=True, menuExact=True, menuSource='client/ISUI/ISInventoryPaneContextMenu.lua',
                    bodyProgress=True, tailProgress=True, fishingManagerReleased=not hotbar, bodyDuration=160, editor=True,
                    editorTicks=3, diagnostics=dict(blocked=[], transfers=transfers), authority=after,
                    after={k:x for k,x in after.items() if k != 'authority'})
    if hotbar:
        lifecycle = dict(starts=1, performs=1, completes=1, allocated=True, twoHands=False)
        evidence['hotbarEquip'] = dict(
            producer='ISInventoryPaneContextMenu.OnPrimaryWeapon', performSource='shared/TimedActions/ISEquipWeaponAction.lua',
            pending=True, readyBeforeBody=True, beforeBody=dict(primary=1, secondary=6, hotbar=after['hotbar']),
            bodyFinishes=1, tailStarts=1, tailAfterBody=True, finalIconId=1, receipt=False,
            actions=[
                dict(lifecycle, itemId=1, explicit=True, stage='beforeBody', primary=True, fromHotbar=True),
                dict(lifecycle, itemId=1, explicit=False, stage='afterBody', primary=True, fromHotbar=True),
                dict(lifecycle, itemId=5, explicit=False, stage='afterBody', primary=False, fromHotbar=False),
            ])
    if case in v.CANCEL:
        after = v.cancellation_snapshot(ids, force=case == 'fishing-force-reequip'); after['authority'] = True
        evidence.update(tailProgress=False, fishingManagerReleased=case not in v.CANCEL, forceReequip=False,
                        canceled=True, cancelDelta=.01, cancelNativeRef='LuaTimedActionNew:fishing',
                        cancelEntrypoint='ISBaseTimedAction.forceStop', cancelStopSource='shared/TimedActions/Fishing/TimedActions/ISChangeFishingRodEquip.lua', nativeStop=True, nativeDrained=True, nativeStopCleanup=True,
                        bodyCommitted=False, cancelBefore=v.cancellation_snapshot(ids, force=False), cancelReceipts=[],
                        diagnostics=dict(blocked=[], transfers=[native_move(6, 'other', 'root'), native_move(1, 'bag', 'root')]),
                        authority=after, after={k: x for k, x in after.items() if k != 'authority'})
    return ids, after, evidence


class FishingReceipts(unittest.TestCase):
    def test_native_bank_accepts_exact_conservation(self):
        for case in v.CASES:
            with self.subTest(case=case):
                ids, after, evidence = fixture(case)
                self.assertEqual([], v.seed_errors(ids))
                self.assertEqual([], v.result_errors(ids, after, authority=True))
                self.assertEqual([], v.evidence_errors(evidence, ids, {'options': {}}))

    def test_hotbar_line_keeps_exact_held_rod_and_slot_and_spends_only_the_selected_line(self):
        ids, after, evidence = fixture('fishing-line-hotbar')
        for mutate in (lambda r: r['hotbar'].update(slotIndex=2),
                       lambda r: r['baseline']['hotbar'].update(attachedCount=0),
                       lambda r: r['baseline']['items'][0].update(container='bag')):
            wrong = copy.deepcopy(ids); mutate(wrong)
            self.assertTrue(v.seed_errors(wrong))
        for mutate in (lambda r: r.update(primary=4), lambda r: r.update(secondary=6),
                       lambda r: r['hotbar'].update(attached=True, attachedCount=1),
                       lambda r: r['hotbar'].update(model='Shovel Back'),
                       lambda r: r['items'][0].update(container='bag'),
                       lambda r: r['items'][-1].update(container='bag'),
                       lambda r: r['items'][-1].update(uses=10, delta=1),
                       lambda r: r['items'][1].update(uses=9, delta=.9000000357627869),
                       lambda r: r['items'][2].update(amount=1)):
            wrong = copy.deepcopy(after); mutate(wrong)
            self.assertTrue(v.result_errors(ids, wrong, authority=True))
        self.assertEqual([], v.result_errors(ids, dict(evidence['after'], authority=False), authority=False))

    def test_hotbar_line_needs_native_manual_equip_and_both_later_equips(self):
        ids, _, evidence = fixture('fishing-line-hotbar')
        for mutate in (lambda r: r.update(producer='ISHotbar.activateSlot'),
                       lambda r: r.update(performSource='foreign.lua'),
                       lambda r: r.update(pending=False),
                       lambda r: r['actions'][0].update(fromHotbar=False),
                       lambda r: r['actions'][0].update(allocated=False),
                       lambda r: r['actions'][1].update(stage='beforeBody'),
                       lambda r: r['actions'][1].update(performs=2),
                       lambda r: r['actions'].pop(1),
                       lambda r: r['actions'][2].update(itemId=4),
                       lambda r: r['beforeBody'].update(secondary=5),
                       lambda r: r.update(finalIconId=4),
                       lambda r: r.update(bodyFinishes=0),
                       lambda r: r.update(tailStarts=2),
                       lambda r: r.update(tailAfterBody=False)):
            wrong = copy.deepcopy(evidence); mutate(wrong['hotbarEquip'])
            self.assertTrue(v.evidence_errors(wrong, ids, {'kind': 'sp'}))
        self.assertTrue(v.evidence_errors(dict(evidence, fishingManagerReleased=True), ids, {'kind': 'sp'}))

    def test_hotbar_line_has_only_two_native_line_moves(self):
        ids, _, evidence = fixture('fishing-line-hotbar')
        for mutate in (lambda rows: rows.append(dict(rows[0], itemId=1)),
                       lambda rows: rows[0].update(itemId=2),
                       lambda rows: rows[0].pop('nativeRef'),
                       lambda rows: rows[1].update(finishDestinationCount=0),
                       lambda rows: rows[1].update(destination='bag')):
            wrong = copy.deepcopy(evidence); mutate(wrong['diagnostics']['transfers'])
            self.assertTrue(v.evidence_errors(wrong, ids, {'kind': 'sp'}))

    def test_host_hotbar_equip_receipt_requires_valid_native_transaction(self):
        ids, _, evidence = fixture('fishing-line-hotbar')
        equip = evidence['hotbarEquip']
        for action in equip['actions']:
            action['completes'] = 0
        selection = {'kind': 'mp'}
        self.assertTrue(v.evidence_errors(evidence, ids, selection))
        equip['receipt'] = dict(protocol=1, player=2, transaction=-128, kind='ISEquipWeaponAction',
                                token='12345678-1234-1234-1234-123456789abc', state='completed')
        self.assertEqual([], v.evidence_errors(evidence, ids, selection))
        for change in (dict(state='started'), dict(kind='ISChangeFishingRodEquip'), dict(protocol=True),
                       dict(player=-1), dict(transaction=0), dict(transaction=128), dict(transaction=True),
                       dict(token='12345678-1234-1234-1234-123456789abg')):
            wrong = copy.deepcopy(evidence); wrong['hotbarEquip']['receipt'].update(change)
            self.assertTrue(v.evidence_errors(wrong, ids, selection))
        for action in equip['actions']:
            action['completes'] = 1
        self.assertTrue(v.evidence_errors(evidence, ids, {'kind': 'sp'}))

    def test_residue_cannot_be_refunded_lost_or_returned_to_wrong_origin(self):
        for case, field, unpaid in [('fishing-line', 'delta', 1), ('fishing-food', 'hunger', -.2)]:
            ids, after, _ = fixture(case)
            for change in ({field: unpaid}, {'container': 'bag'}, {'favorite': False}, {'count': 2}):
                wrong = copy.deepcopy(after); wrong['items'][-1].update(change)
                self.assertTrue(v.result_errors(ids, wrong, authority=True))
            wrong = copy.deepcopy(after); wrong['items'].pop()
            self.assertTrue(v.result_errors(ids, wrong, authority=True))

    def test_native_discrete_line_rounding_is_paid_once_and_preserves_decoy(self):
        ids, after, _ = fixture('fishing-line')
        self.assertEqual((9, .9000000357627869), v.line_uses(ids['baseline']['items'][-1]))
        for changes in ({'delta': .875}, {'uses': 10}, {'uses': 8}, {'useDelta': .125}):
            wrong = copy.deepcopy(after); wrong['items'][-1].update(changes)
            self.assertTrue(v.result_errors(ids, wrong, authority=True))
        for key in ('uses', 'useDelta'):
            wrong = copy.deepcopy(ids); wrong['baseline']['items'][-1].pop(key)
            self.assertTrue(v.seed_errors(wrong))
        wrong = copy.deepcopy(after); wrong['items'][1]['count'] = 2
        self.assertTrue(v.result_errors(ids, wrong, authority=True))

    def test_consumption_removal_and_original_hands_are_exact(self):
        for case in ('fishing-attach', 'fishing-hook', 'fishing-remove'):
            ids, after, _ = fixture(case)
            for change in ({'primary': 1}, {'secondary': False}, {'lure': 'Base.JigLure'}):
                self.assertTrue(v.result_errors(ids, dict(after, **change), authority=True))
            wrong = copy.deepcopy(after)
            if case == 'fishing-remove': wrong['items'][-1]['container'] = 'bag'
            else: wrong['items'].append(copy.deepcopy(ids['baseline']['items'][-1]))
            self.assertTrue(v.result_errors(ids, wrong, authority=True))

    def test_cancellation_keeps_exact_whole_items_and_prepared_hands(self):
        for case in v.CANCEL:
            ids, after, evidence = fixture(case)
            self.assertEqual([], v.result_errors(ids, after, authority=True))
            for mutate in (lambda r: r['items'][0].update(container='bag'),
                           lambda r: r['items'][-1].update(container='other'),
                           lambda r: r['items'][-1].update(uses=9, delta=.9000000357627869),
                           lambda r: r.update(line='Base.FishingLine', lineCondition=1),
                           lambda r: r.update(primary=5), lambda r: r.update(secondary=False),
                           lambda r: r['items'][2].update(amount=0)):
                wrong = copy.deepcopy(after); mutate(wrong)
                self.assertTrue(v.result_errors(ids, wrong, authority=True))
            for mutate in (lambda r: r.update(cancelDelta=0), lambda r: r.update(cancelDelta=1),
                           lambda r: r.update(bodyCommitted=True), lambda r: r.update(nativeDrained=False),
                           lambda r: r.update(nativeStop=False), lambda r: r.update(nativeStopCleanup=False),
                           lambda r: r.update(cancelStopSource='foreign.lua'),
                           lambda r: r.update(forceReequip=not r['forceReequip']),
                           lambda r: r['cancelBefore'].update(secondary=1),
                           lambda r: r['diagnostics']['transfers'].reverse(),
                           lambda r: r['diagnostics']['transfers'][0].pop('performed'),
                           lambda r: r['diagnostics']['transfers'][0].update(finishDestinationCount=0),
                           lambda r: r['diagnostics']['transfers'].append(copy.deepcopy(r['diagnostics']['transfers'][0]))):
                wrong = copy.deepcopy(evidence); mutate(wrong)
                self.assertTrue(v.evidence_errors(wrong, ids, {'options': {}}))

    def test_host_cancellation_requires_exact_admitted_canceled_transaction(self):
        ids, _, evidence = fixture('fishing-force-reequip')
        started = dict(protocol=1, player=2, transaction=3, kind=v.BODY[ids['case']],
                       token='12345678-1234-1234-1234-123456789abc', state='started')
        evidence['cancelStarted'] = started
        evidence['cancelReceipts'] = [dict(started, state='canceled')]
        selection = {'kind': 'mp', 'options': {}}
        self.assertEqual([], v.evidence_errors(evidence, ids, selection))
        for mutate in (lambda r: r['cancelReceipts'].clear(),
                       lambda r: r['cancelStarted'].update(state='completed'),
                       lambda r: r['cancelReceipts'][0].update(state='completed'),
                       lambda r: r['cancelReceipts'][0].update(token='foreign'),
                       lambda r: r['cancelReceipts'][0].update(transaction=4),
                       lambda r: r['cancelReceipts'][0].update(player=3)):
            wrong = copy.deepcopy(evidence); mutate(wrong)
            self.assertTrue(v.evidence_errors(wrong, ids, selection))

    def test_native_menu_and_transfers_cannot_be_invented_or_duplicated(self):
        ids, _, evidence = fixture('fishing-line')
        for change in ({'selectedRodId': 99}, {'selectedInputId': 2}, {'menuBoundOriginal': False}, {'menuExact': False},
                       {'bodyDuration': 1}, {'fishingManagerReleased': False}, {'tailProgress': False}):
            self.assertTrue(v.evidence_errors(dict(evidence, **change), ids, {'options': {}}))
        wrong = copy.deepcopy(evidence); wrong['diagnostics']['transfers'][-1]['destination'] = 'bag'
        self.assertTrue(v.evidence_errors(wrong, ids, {'options': {}}))
        wrong = copy.deepcopy(evidence); wrong['diagnostics']['transfers'].append(copy.deepcopy(wrong['diagnostics']['transfers'][-1]))
        self.assertTrue(v.evidence_errors(wrong, ids, {'options': {}}))
