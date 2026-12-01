"""Fishing receipts must conserve paid portions and user item/hand intentions."""
import copy
import unittest
from tools.queue_checks.adapters import fishing_restoration_verifier as v


def fixture(case):
    def item(ident, kind, where, **extra):
        return dict(dict(id=ident, type=kind, container=where, favorite=True, count=1), **extra)
    ids = dict(case=case, bagId=90, otherBagId=91, rodId=1, decoyId=2, tailId=3, primaryId=4, secondaryId=5)
    items = [item(1, 'Base.FishingRod', 'bag'), item(2, v.TYPES[case], 'bag'),
             item(3, 'Base.WaterBottle', 'root', amount=1), item(4, 'Base.Book', 'root'), item(5, 'Base.Pencil', 'root')]
    if case != 'fishing-remove':
        ids['inputId'] = 6
        items.append(item(6, v.TYPES[case], 'other', **({'delta': 1, 'uses': 10, 'useDelta': .10000000149011612} if (case == 'fishing-line' or case in v.CANCEL) else {'hunger': -.2} if case == 'fishing-food' else {})))
    if case == 'fishing-line' or case in v.CANCEL: items[1].update(delta=1, uses=10, useDelta=.10000000149011612)
    before = dict(case=case, bagId=90, otherBagId=91, worn=True, otherWorn=True, primary=4, secondary=5,
                  lure='Base.MinnowLure' if case == 'fishing-remove' else False,
                  hook='Base.Paperclip', line='Base.Twine', lineCondition=.5, items=items)
    ids['baseline'] = before
    after = copy.deepcopy(before); after['authority'] = True; after['items'][2]['amount'] = 0
    if case in ('fishing-attach', 'fishing-hook'): after['items'].pop()
    if case in ('fishing-attach', 'fishing-food'): after['lure'] = v.TYPES[case]
    if case == 'fishing-hook': after['hook'] = v.TYPES[case]
    if case == 'fishing-line' or case in v.CANCEL:
        after.update(line=v.TYPES[case], lineCondition=1); after['items'][-1].update(delta=.9000000357627869, uses=9)
    if case == 'fishing-food': after['items'][-1]['hunger'] = -.15
    if case == 'fishing-remove':
        after['lure'] = False; after['items'].append(item(7, 'Base.MinnowLure', 'root', favorite=False))
    def move(ident, source, destination): return dict(itemId=ident, source=source, destination=destination, progress=True)
    transfers = [move(1, 'bag', 'root'), move(1, 'root', 'bag')]
    if case != 'fishing-remove':
        transfers.append(move(6, 'other', 'root'))
        if case in ('fishing-line', 'fishing-food'): transfers.append(move(6, 'root', 'other'))
    evidence = dict(case=case, before=before, producer='ISInventoryPaneContextMenu.createMenu/'+v.CALLBACKS[case],
                    bodyType=v.BODY[case], bodyItemId=ids.get('inputId', 1), selectedInputId=ids.get('inputId', False),
                    selectedRodId=1, menuBoundOriginal=True, menuExact=True, menuSource='client/ISUI/ISInventoryPaneContextMenu.lua',
                    bodyProgress=True, tailProgress=True, fishingManagerReleased=True, bodyDuration=160, editor=True,
                    editorTicks=3, diagnostics=dict(blocked=[], transfers=transfers), authority=after,
                    after={k:x for k,x in after.items() if k != 'authority'})
    if case in v.CANCEL:
        after = v.cancellation_snapshot(ids, force=case == 'fishing-force-reequip'); after['authority'] = True
        native = dict(nativeRef='LuaTimedActionNew:pickup', performed=True, startedSourceCount=1, startedDestinationCount=0,
                      finishSourceCount=0, finishDestinationCount=1)
        evidence.update(tailProgress=False, fishingManagerReleased=case != 'fishing-cancel', forceReequip=case == 'fishing-force-reequip',
                        canceled=True, cancelDelta=.01, cancelNativeRef='LuaTimedActionNew:fishing',
                        cancelEntrypoint='ISBaseTimedAction.forceStop', cancelStopSource='shared/TimedActions/Fishing/TimedActions/ISChangeFishingRodEquip.lua', nativeStop=True, nativeDrained=True, nativeStopCleanup=True,
                        bodyCommitted=False, cancelBefore=v.cancellation_snapshot(ids, force=False), cancelReceipts=[],
                        diagnostics=dict(blocked=[], transfers=[dict(move(6, 'other', 'root'), **native), dict(move(1, 'bag', 'root'), **native)]),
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

    def test_cancellation_keeps_exact_whole_items_and_only_force_restores_hands(self):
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
