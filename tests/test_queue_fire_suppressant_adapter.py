"""Reject believable queue success without exact stock fluid/sack outcomes."""
import copy
import json
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from queue_checks.adapters import fire_suppressant as S
from queue_checks.adapters.razor_restoration import MODS


def evidence(case, kind='sp'):
    spec = S.PROFILES[case]
    stop, last = spec.get('stop', False), spec.get('last', False)
    spent = not stop
    restored = spent and not spec.get('active') and not spec.get('laterPrimary') and not spec.get('laterTransfer')
    worn_restored = spent and not spec.get('active') and not spec.get('laterTransfer') and not spec.get('laterWear')
    prep = dict(case=case, trial=1, editor=spec.get('editor', True), actionType='ISPutOutFire', nativeDuration=50,
                tool=101, oldPrimary=102, oldSecondary=103, book=104, x=20, y=30, z=0,
                usesPerSquare=10 if spec.get('fluid') else 1,
                replaceOnDeplete=False if spec.get('fluid') else 'Base.EmptySandbag', existingOutputs={'99': True, '-98': True},
                fires=[dict(x=20, y=30+n, z=0, objectIndex=1) for n in range(spec.get('fires', 1))], resources=[])
    if spec.get('laterPrimary'): prep['replacement'] = 105
    if spec.get('laterTransfer'): prep['destination'] = 107
    if spec.get('laterWear'): prep.update(choice=108, choiceClass=spec['choiceClass'], choiceSlot=spec['choiceSlot'], choiceExclusive=bool(spec.get('exclusive')))
    for n, (role, name) in enumerate(S.roles(spec)):
        prep['resources'].append(dict(role=role, kind=name, id=prep[role], condition=1 if n == 0 else 100,
                                      initialUses=spec.get('uses', 0) if n == 0 else 0))
    if spec.get('worn'):
        prep.update(wornSlot=spec['worn'], wornClass=spec['cls'])
        if spec.get('contents'):
            prep['content'] = dict(id=106, kind='Base.Eraser', condition=10, count=1, inside=True)
    output = dict(id=105, kind='Base.EmptySandbag', count=1, root=True, condition=1, empty=True) if last else None
    def snap(spent, burning, primary, read=False, worn=True, transferred=False, choice_worn=False):
        rows = []
        for n, entry in enumerate(prep['resources']):
            absent = n == 0 and last and spent
            fluid = n == 0 and spec.get('fluid')
            amount = (spec.get('remaining', spec['amount']-spec.get('fires', 1)) if spent else spec['amount']) if fluid else False
            rows.append(dict(id=entry['id'], kind=entry['kind'], count=0 if absent else 1, root=not absent and not (n == 0 and transferred),
                             condition=False if absent else entry['condition'],
                             uses=spec.get('uses', 0)-int(spent) if n == 0 and not fluid else 0,
                             amount=amount, fluid=spec['fluid'] if fluid and amount else False))
            if spec.get('laterTransfer'): rows[-1]['container'] = prep['destination'] if n == 0 and transferred else False
        value = dict(fire=[dict(x=20, y=30+n, z=0, burning=burning, objects=int(burning)) for n in range(spec.get('fires', 1))],
                    resources=rows, outputs=[output] if output and spent else [], primary=primary, secondary=103, tailRead=read)
        if spec.get('worn'):
            value['worn'] = dict(slot=spec['worn'], slotItem=101 if worn else 108 if choice_worn and not spec.get('exclusive') else False, worn=worn,
                                 contents=[copy.deepcopy(prep['content'])] if spec.get('contents') else [])
            value['worn']['class'] = spec['cls']
        if spec.get('laterTransfer'): value['destination'] = dict(id=107, root=True, worn=True, slot='base:back', slotItem=107, contents=[101] if transferred else [])
        if spec.get('laterWear'): value['choice'] = dict(slot=spec['choiceSlot'], slotItem=108 if choice_worn else 101 if worn and not spec.get('exclusive') else False, worn=choice_worn, exclusive=bool(spec.get('exclusive')))
        return value
    before = snap(False, True, 101 if spec.get('active') else 102)
    after = snap(spent, stop, False if spec.get('laterTransfer') else 105 if spec.get('laterPrimary') else 101 if stop or spec.get('active') else 102, not stop, worn=not stop and not spec.get('laterTransfer') and not spec.get('laterWear'), transferred=bool(spec.get('laterTransfer')), choice_worn=bool(spec.get('laterWear')))
    prep['baseline'] = before
    result = dict(id=case, trial=1, status='passed', actionType='ISPutOutFire', nativeDuration=50,
                  editor=prep['editor'], usesPerSquare=prep['usesPerSquare'], menu=True, cursor=True, noWalk=True, noP4=True,
                  actionProgress=True, tailProgress=not stop, restoreCount=int(restored), restoreBeforeTail=bool(restored),
                  authorityVerified=True, before=before, after=after, toolSurvives=not last,
                  stopDelta=.01 if stop else False, tailSnapshot=False if stop else snap(True, False, 101 if spec.get('laterTransfer') else False if spec.get('laterPrimary') else 101 if spec.get('active') else 102, worn=not spec.get('laterTransfer') and not spec.get('laterWear')),
                  boundaries=[dict(phase='stop', succeeded=True)] if stop else
                             [dict(phase='perform', succeeded=True)] + ([] if kind == 'mp' else [dict(phase='complete', succeeded=True)]),
                  bodyEffect=False if stop or kind == 'mp' else snap(True, False, 105 if last else 101, worn=bool(spec.get('active'))),
                  authorityCompletion=False, invalidation=False)
    if spec.get('worn'):
        result.update(wornRestoreCount=int(worn_restored), wornRestoreBeforeTail=bool(worn_restored))
    if spent and kind == 'mp':
        result['authorityCompletion'] = dict(transaction=1, kind='ISPutOutFire', token='12345678-1234-1234-1234-123456789abc',
                                              completed=True, nativeRemoved=True)
    if spec.get('laterPrimary'):
        from tests.test_queue_fire_later_primary import attach_later_evidence
        attach_later_evidence(prep, result)
    if spec.get('laterTransfer') or spec.get('laterWear'):
        transfer = bool(spec.get('laterTransfer'))
        before_order = [dict(type='ISPutOutFire', item=101, ref='body'), dict(type='ISReadABook', item=104, ref='reader')]
        after_order = before_order + ([dict(type='ISUnequipAction', item=101, ref='unequip'), dict(type='ISInventoryTransferAction', item=101, ref='transfer')] if transfer else [dict(type='ISWearClothing', item=108, ref='wear')])
        intent_snapshot = snap(False, True, 101, worn=False)
        result['laterWorn'] = dict(intent=dict(source='ISInventoryPaneContextMenu.onMoveItemsTo' if transfer else 'ISInventoryPaneContextMenu.onWearItems', bodyDelta=.01, bodyNative=True, bodyIndex=1, readerIndex=2, exactPrefixRetained=True, readerUnallocated=True, explicitUnallocated=True, selected=101 if transfer else 108, queueBefore=before_order, queueAfter=after_order, snapshot=intent_snapshot, afterSnapshot=copy.deepcopy(intent_snapshot), destination=dict(id=107, root=True, worn=True, available=True, allowed=True, room=True, empty=True) if transfer else False), explicitProgress=True, readerCompletedBeforeExplicit=True, manualUnequipProgress=transfer, manualUnequipSnapshot=snap(True, False, 101, True, worn=False) if transfer else False, explicitSnapshot=snap(True, False, False if transfer else 102, True, worn=False))
    receipt = dict(case=case, trial=1, before=before, after=after, authority=True)
    client = '[FIRE_TEST] SUPPRESSANT_DIAG ' + json.dumps(dict(case=case, trial=1, restoreCount=int(restored), toolSurvives=not last))
    selection = dict(kind=kind, mode='toolkit', cases=[case], mods=list(MODS), options={'mp_host': kind == 'mp'})
    return selection, result, [prep], [receipt], client, ''


def verify(args):
    return S.verify_case(args[1]['id'], *args)[0]


class FireSuppressantVerifierTests(unittest.TestCase):
    def test_exact_family_profiles_and_native_early_stop_without_lua_callback(self):
        for case in S.CASES:
            for kind in ('sp', 'mp'):
                args = evidence(case, kind)
                with self.subTest(case=case, kind=kind):
                    S.validate(args[0])
                    self.assertEqual(verify(args), [])
                    if S.PROFILES[case].get('stop'):
                        args[1]['boundaries'] = []
                        self.assertEqual(verify(args), [])
        args = evidence('extinguish-dirtbag-last', 'mp')
        args[1]['boundaries'] = [dict(phase='stop', succeeded=True)]
        self.assertEqual(verify(args), [])

    def test_stock_water_debit_and_each_real_fire_are_required(self):
        for mutation in ('one-litre-only', 'second-fire-burning', 'changed-fluid', 'wrong-source-id', 'foreign-fluid', 'missing-host-effect'):
            args = copy.deepcopy(evidence('extinguish-water-bucket', 'mp'))
            result = args[1]
            if mutation == 'one-litre-only': result['after']['resources'][0]['amount'] = 1.5
            elif mutation == 'second-fire-burning': result['after']['fire'][1]['burning'] = True
            elif mutation == 'changed-fluid': result['after']['resources'][0]['fluid'] = 'Water'
            elif mutation == 'wrong-source-id': result['after']['resources'][0]['id'] = 888
            elif mutation == 'foreign-fluid': result['before']['resources'][0]['fluid'] = 'Petrol'
            elif mutation == 'missing-host-effect': result['authorityCompletion'] = False
            with self.subTest(mutation=mutation): self.assertTrue(verify(args))
        args = evidence('extinguish-water-bucket')
        args[1]['after']['resources'][0]['amount'] = .4999998
        self.assertEqual(verify(args), [])
        args[1]['after']['resources'][0]['amount'] = float('nan')
        self.assertTrue(verify(args))

    def test_depleted_sack_requires_one_fresh_root_empty_sack_and_removes_input(self):
        for mutation in ('duplicate', 'stale', 'same-id', 'wrong-type', 'not-empty', 'not-root', 'condition', 'missing', 'input-survives'):
            args = copy.deepcopy(evidence('extinguish-dirtbag-last'))
            result = args[1]
            output = result['after']['outputs'][0]
            if mutation == 'duplicate': result['after']['outputs'].append(dict(output, id=106))
            elif mutation == 'stale': output['id'] = 99
            elif mutation == 'same-id': output['id'] = 101
            elif mutation == 'wrong-type': output['kind'] = 'Base.Bag_Sack'
            elif mutation == 'not-empty': output['empty'] = False
            elif mutation == 'not-root': output['root'] = False
            elif mutation == 'condition': output['condition'] = 0
            elif mutation == 'missing': result['after']['outputs'].clear()
            elif mutation == 'input-survives': result['after']['resources'][0]['count'] = 1
            with self.subTest(mutation=mutation): self.assertTrue(verify(args))

    def test_all_successes_require_old_grip_before_reader_and_stops_earn_no_restore(self):
        for case in S.CASES:
            args = copy.deepcopy(evidence(case))
            if S.PROFILES[case].get('stop'):
                args[1]['restoreCount'] = 1
            else:
                args[1]['tailSnapshot']['primary'] = 102 if S.PROFILES[case].get('active') or S.PROFILES[case].get('laterTransfer') else 101
            with self.subTest(case=case): self.assertTrue(verify(args))
        args = evidence('extinguish-water-bottle')
        args[1]['after']['resources'][0].update(count=0, root=False, condition=False)
        self.assertTrue(verify(args))

    def test_worn_return_is_exact_and_precedes_reader_without_losing_backpack_contents(self):
        for case in ('extinguish-water-worn-canteen', 'extinguish-water-worn-canteen-editor-off', 'extinguish-water-worn-hydration'):
            for field, value in (('slot', 'base:head'), ('slotItem', 999), ('worn', False), ('class', 'InventoryItem')):
                args = copy.deepcopy(evidence(case, 'mp'))
                args[1]['tailSnapshot']['worn'][field] = value
                with self.subTest(case=case, field=field): self.assertTrue(verify(args))
            for field, value in (('wornRestoreCount', 0), ('wornRestoreBeforeTail', False)):
                args = copy.deepcopy(evidence(case))
                args[1][field] = value
                with self.subTest(case=case, field=field): self.assertTrue(verify(args))
        for mutation in ('missing', 'replaced', 'condition', 'outside', 'duplicate', 'extra'):
            args = copy.deepcopy(evidence('extinguish-water-worn-hydration'))
            contents = args[1]['after']['worn']['contents']
            if mutation == 'missing': contents.clear()
            elif mutation == 'replaced': contents[0]['id'] = 999
            elif mutation == 'condition': contents[0]['condition'] = 0
            elif mutation == 'outside': contents[0]['inside'] = False
            elif mutation == 'duplicate': contents[0]['count'] = 2
            elif mutation == 'extra': contents.append(dict(contents[0], id=999))
            with self.subTest(mutation=mutation): self.assertTrue(verify(args))
        args = evidence('extinguish-water-worn-canteen-stop')
        args[1]['after']['worn'].update(slotItem=101, worn=True)
        self.assertTrue(verify(args))

    def test_foreign_p4_and_non_host_profiles_are_rejected(self):
        selection = evidence('extinguish-water-bottle')[0]
        for profile in (dict(selection, mode='native'), dict(selection, mods=MODS + ['P4TidyUpMeister']),
                        dict(selection, kind='mp', options={})):
            with self.assertRaises(ValueError): S.validate(profile)

    def test_full_fire_report_binds_all_new_profiles_to_placement_and_authority(self):
        from queue_checks.adapters import fire
        from tests.test_queue_fire_adapter import trial_placement
        for case in S.CASES:
            for kind in ('sp', 'mp'):
                selection, result, preparations, receipts, diagnostic, _ = evidence(case, kind)
                selection.update(suite='fire', clients=1, languages=['EN'])
                target = dict(x=19, y=30, z=0)
                preparations[0]['placement'] = target
                local, remote, admission = trial_placement(case, 1, target, kind)
                client, server = [], []
                def emit(marker, row, authority=False):
                    (server if authority and kind == 'mp' else client).append(marker + json.dumps(row))
                context = dict(suite='fire', kind=kind, mode='toolkit', actor='client1')
                emit('[QUEUE_CHECK] ', dict(context, event='setup', cases=[case], expected=1, queueEnabled=True, nativeDurations=True))
                emit('[FIRE_TEST] CLIENT_PLACEMENT ', local)
                emit('[FIRE_TEST] AUTHORITY_PLACEMENT ', remote, True)
                emit('[FIRE_TEST] PREPARED ', preparations[0], True)
                emit('[FIRE_TEST] ADMITTED ', admission)
                emit('[FIRE_TEST] AUTHORITY ', receipts[0], True)
                client.append(diagnostic)
                emit('[QUEUE_CHECK] ', dict(result, **context, event='case'))
                emit('[QUEUE_CHECK] ', dict(context, event='complete', cases=[case], expected=1, performed=1, failed=0, skipped=0))
                client.append('[FIRE_TEST] COMPLETE')
                with self.subTest(case=case, kind=kind), tempfile.TemporaryDirectory() as tmp:
                    root = Path(tmp)
                    (root / 'client1-launch.log').write_text('\n'.join(client))
                    (root / 'server-launch.log').write_text('\n'.join(server))
                    self.assertEqual(fire.verify(root, selection, {})['issues'], [])
