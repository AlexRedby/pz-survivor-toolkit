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
        items.append(item(6, v.TYPES[case], 'other', **({'delta': 1, 'uses': 10, 'useDelta': .10000000149011612} if case == 'fishing-line' else {'hunger': -.2} if case == 'fishing-food' else {})))
    if case == 'fishing-line': items[1].update(delta=1, uses=10, useDelta=.10000000149011612)
    before = dict(case=case, bagId=90, otherBagId=91, worn=True, otherWorn=True, primary=4, secondary=5,
                  lure='Base.MinnowLure' if case == 'fishing-remove' else False,
                  hook='Base.Paperclip', line='Base.Twine', lineCondition=.5, items=items)
    ids['baseline'] = before
    after = copy.deepcopy(before); after['authority'] = True; after['items'][2]['amount'] = 0
    if case in ('fishing-attach', 'fishing-hook'): after['items'].pop()
    if case in ('fishing-attach', 'fishing-food'): after['lure'] = v.TYPES[case]
    if case == 'fishing-hook': after['hook'] = v.TYPES[case]
    if case == 'fishing-line':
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

    def test_native_menu_and_transfers_cannot_be_invented_or_duplicated(self):
        ids, _, evidence = fixture('fishing-line')
        for change in ({'selectedRodId': 99}, {'selectedInputId': 2}, {'menuBoundOriginal': False}, {'menuExact': False},
                       {'bodyDuration': 1}, {'fishingManagerReleased': False}, {'tailProgress': False}):
            self.assertTrue(v.evidence_errors(dict(evidence, **change), ids, {'options': {}}))
        wrong = copy.deepcopy(evidence); wrong['diagnostics']['transfers'][-1]['destination'] = 'bag'
        self.assertTrue(v.evidence_errors(wrong, ids, {'options': {}}))
        wrong = copy.deepcopy(evidence); wrong['diagnostics']['transfers'].append(copy.deepcopy(wrong['diagnostics']['transfers'][-1]))
        self.assertTrue(v.evidence_errors(wrong, ids, {'options': {}}))
