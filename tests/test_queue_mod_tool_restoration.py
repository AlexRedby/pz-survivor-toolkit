"""Reject false physical/native claims for the grouped no-P4 restoration bank."""
import copy
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from queue_checks import report
from queue_checks.adapters import mod_tool_restoration as a
from queue_checks.adapters import mod_tool_restoration_verifier as v

def selection():
    return dict(suite=a.SUITE, cases=list(a.CASES), kind='mp', mode='toolkit', clients=1,
                languages=['EN'], mods=list(a.MODS), options={'mp_host': True})

def medical(case='medical-stitch'):
    def item(ident, kind, container, **extra):
        return dict(id=ident,type=kind,container=container,favorite=True,condition=10,**extra)
    ids=dict(case=case,bagId=90,otherBagId=91,inputId=1,decoyId=2,tailId=4)
    rows=[item(1,'Base.Needle','bag'),item(2,'Base.SutureNeedle','root'),
          item(3,'Base.Thread','other',uses=20,delta=1),item(4,'Base.WaterBottle','root',amount=1,capacity=1)]
    ids['threadId']=3
    if case=='medical-disinfect':
        rows=[item(1,'Base.Disinfectant','bag',amount=.3,capacity=.5),item(2,'Base.Disinfectant','other',amount=.5,capacity=.5),rows[-1]]
        ids.pop('threadId')
    ids['baseline']=dict(case=case,bagId=90,otherBagId=91,worn=True,otherWorn=True,primary=False,secondary=False,
                         deep=case=='medical-stitch',stitched=False,alcohol=False,items=rows)
    result=copy.deepcopy(ids['baseline']);result['authority']=True
    result['items'][-1]['amount']=0
    if case=='medical-stitch': result['items'][2].update(uses=19,delta=.95);result['stitched']=True
    else: result['items'][0]['amount']=.15;result['alcohol']=True
    return ids,result

class ModToolRestorationChecks(unittest.TestCase):
    def test_animal_peers_require_separate_host_and_matching_actor_receipts(self):
        chosen = dict(selection(), cases=[a.PEER_CASE], clients=2, languages=['EN', 'RU'])
        a.validate(chosen)
        for override in (dict(kind='sp'), dict(clients=1), dict(cases=['animal-feed', a.PEER_CASE]),
                         dict(options={'mp_host': True, 'queue_editor_enabled': False})):
            with self.assertRaises(ValueError):
                a.validate(dict(chosen, **override))
        authority = dict(targetId=101, owner=1, peer=2, foodId=5, shearId=6, heldDuringPeer=True,
                         released=True, woolBefore=5, woolAfter=5)
        owner = dict(targetId=101, actor=1, item=6, body='ISShearAnimal', denial='edit_animal_care',
                     queued=True, afterStop=False)
        peer = dict(owner, actor=2, item=5, body='ISFeedAnimalFromHand', walk='ISWalkToTimedAction',
                    afterStop=True, afterOwner=True)
        with tempfile.TemporaryDirectory() as directory:
            def write(role, key, row):
                log = a.PREFIX + key + ' ' + json.dumps(row) + '\n'
                if role != 'server':
                    log += a.PREFIX + 'COMPLETE ' + json.dumps(dict(cases=chosen['cases']))
                (Path(directory) / (role + '-launch.log')).write_text(log)

            write('server', 'PEER_AUTHORITY', authority)
            write('client1', 'PEER_CLIENT', owner)
            write('client2', 'PEER_CLIENT', peer)
            result = v.verify(directory, chosen, {})
            self.assertEqual([], result['issues'])
            self.assertIs(result['evidence']['authority']['released'], True)
            self.assertIs(result['evidence']['clients']['client2']['afterOwner'], True)
            coverage = [dict(row, suite=a.SUITE, kind='mp', mode='toolkit') for row in result['outcomes']]
            recorded = dict(status='passed', functional={'status': 'passed'}, selection=chosen,
                            provenance={'verified': True}, coverage=coverage)

            def statuses():
                with patch.object(report, 'execution_issues', return_value=[]):
                    rows = report.matrix({'suites': a.definitions()}, [recorded])['scenarios']
                return {(r['action'], r['scenario']): r['status'] for r in rows
                        if r['kind'] == 'mp' and r['mode'] == 'toolkit'}

            rows = statuses()
            self.assertEqual(rows[a.PEER_CASE, 'multiplayer-contention'], 'passed')
            self.assertEqual(rows[a.PEER_CASE, 'server-authority'], 'passed')
            self.assertEqual(rows['milking-feed', 'server-authority'], 'not-run')
            coverage[1]['outcome'].pop('feedApproachInterrupted')
            self.assertEqual(statuses()[a.PEER_CASE, 'server-authority'], 'missing-evidence')
            coverage.pop()
            self.assertEqual(statuses()[a.PEER_CASE, 'multiplayer-contention'], 'partial')
            for change in (dict(actor=1), dict(item=6), dict(targetId=102), dict(afterOwner=False)):
                write('client2', 'PEER_CLIENT', dict(peer, **change))
                self.assertTrue(v.verify(directory, chosen, {})['issues'])
            write('client2', 'PEER_CLIENT', peer)
            for change in (dict(heldDuringPeer=False), dict(woolAfter=True), dict(woolAfter=0)):
                write('server', 'PEER_AUTHORITY', dict(authority, **change))
                self.assertTrue(v.verify(directory, chosen, {})['issues'])

    def test_selection_rejects_p4_seed_non_host_and_false_editor_type(self):
        a.validate(selection())
        for mutate in (lambda s:s['mods'].append('P4TidyUpMeister'),lambda s:s['options'].update(mp_host=False),
                       lambda s:s['options'].update(queue_editor_enabled=0),lambda s:s['options'].update(seed_run='old'),
                       lambda s:s['cases'].reverse()):
            s=selection();mutate(s)
            with self.assertRaises(ValueError):a.validate(s)
        s=selection();s['cases'].remove(a.REPAIR_DEPLETION_PENDING)
        s['options']['queue_editor_enabled']=False;a.validate(s)

    def test_pending_repair_depletion_requires_editor_after_native_control(self):
        pending = a.REPAIR_DEPLETION_PENDING
        chosen = dict(selection(), cases=['repair-deplete', pending])
        a.validate(chosen)
        a.validate(dict(chosen, cases=[pending], kind='sp', options={}))
        a.validate(dict(chosen, cases=['repair-deplete'], options=dict(mp_host=True, queue_editor_enabled=False)))
        with self.assertRaisesRegex(ValueError, 'requires the queue editor'):
            a.validate(dict(chosen, options=dict(mp_host=True, queue_editor_enabled=False)))
        with self.assertRaises(ValueError):
            a.validate(dict(chosen, cases=[pending, 'repair-deplete']))

    def test_pending_repair_depletion_requires_no_cancel_effect_and_exact_paid_return_before_tail(self):
        case = a.REPAIR_DEPLETION_PENDING
        target = dict(id=1, kind='Base.GloveBox1', condition=10, repairs=0, container='bag')
        tape = dict(id=2, kind='Base.DuctTape', uses=2, container='other')
        base = dict(case=case, target=target, tape=tape, spare=dict(tape, id=6, uses=4), water=1,
                    worldPresent=False, bagWorn=True, otherWorn=True, primary=False, secondary=False)
        readers = [dict(id=7, type='Base.BookCarpentry1', pages=220), dict(id=8, type='Base.BookFirstAid1', pages=220)]
        ids = dict(case=case, inputId=1, tapeId=2, tailId=3, bagId=4, otherBagId=5, spareId=6, readers=readers,
                   baseline=base)
        after = dict(base, target=dict(target, condition=20, repairs=1), tape=False, water=0)
        authority = dict(after, authority=True)

        def move(item, source, destination):
            return dict(itemId=item, source=source, destination=destination, performed=True, nativeRef='native',
                        startedSourceCount=1, startedDestinationCount=0, finishSourceCount=0, finishDestinationCount=1)

        actions = [dict(type=kind, itemId=item) for kind, item in
                   [('ISReadABook', 7), ('ISQueueActionsAction', 1), ('ISReadABook', 8), ('ISDrinkFluidAction', 3)]]
        evidence = dict(case=case, producer='CleanUI.addFixerSubOption/onFix', bodyType='ISFixAction', bodyItemId=1,
                        dose=2, before=base, after=after, authority=authority, editor=True, nativeDuration=60,
                        bodyDuration=60, bodyProgress=True, tailProgress=True, nativeOutcome='completed',
                        outcomeAtTail='completed', beforeTail=dict(after, water=1), actions=actions,
                        atBody=dict(base, target=dict(target, container='root'), tape=dict(tape, container='root')),
                        diagnostics=dict(blocked=[], transfers=[move(1, 'bag', 'root'), move(2, 'other', 'root'),
                                                                move(1, 'root', 'bag')]),
                        pendingEdit=dict(target=1, donor=2, spareId=6, queueOn=True, canceled=True, moved=True,
                                         activeReader=7, waitingReader=8, readerPages=[220, 220],
                                         readerAtBody=[220, 219], afterCancel=copy.deepcopy(base)))
        chosen = dict(selection(), cases=[case])
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)

            def verify(row, result=authority, seed=ids):
                (root / 'server-launch.log').write_text(''.join(
                    v.PREFIX + key + ' ' + json.dumps(value) + '\n' for key, value in
                    [('PREPARED', seed), ('AUTHORITY', result)]))
                (root / 'client1-launch.log').write_text(''.join(
                    v.PREFIX + key + ' ' + json.dumps(value) + '\n' for key, value in
                    [('EVIDENCE', row), ('COMPLETE', dict(cases=[case]))]))
                return v.verify(root, chosen, {})['issues']

            self.assertEqual([], verify(evidence))
            unpaid = dict(after, tape=tape)
            unpaid_authority = dict(unpaid, authority=True)
            self.assertTrue(verify(dict(evidence, after=unpaid, authority=unpaid_authority, beforeTail=dict(unpaid, water=1)),
                                   unpaid_authority))
            self.assertTrue(verify(evidence, seed=dict(ids, baseline=dict(base, tape=dict(tape, uses=4)))))
            for change in (
                lambda row: row['pendingEdit']['afterCancel']['target'].update(condition=11),
                lambda row: row['pendingEdit'].update(readerAtBody=[220, 220]),
                lambda row: row['actions'].reverse(),
                lambda row: row['atBody']['tape'].update(id=6),
                lambda row: row['beforeTail'].update(target=dict(target, container='root')),
                lambda row: row['beforeTail'].update(water=0),
                lambda row: row['diagnostics']['transfers'].append(dict(itemId=2, progress=False)),
                lambda row: row['diagnostics']['transfers'][2].update(performed=False),
                lambda row: row.update(outcomeAtTail='started'),
            ):
                row = copy.deepcopy(evidence)
                change(row)
                self.assertTrue(verify(row))

    def test_carried_reload_is_a_separate_host_only_template_run(self):
        seed = dict(selection(), cases=[a.SEED])
        reload = dict(selection(), cases=[a.RELOAD], options=dict(mp_host=True, world_template='/template'))
        a.validate(seed)
        a.validate(reload)
        for invalid in (dict(seed, kind='sp'), dict(reload, kind='sp'), dict(seed, options=reload['options']),
                        dict(reload, options=seed['options']), dict(seed, cases=[a.SEED, a.RELOAD])):
            with self.assertRaises(ValueError):
                a.validate(invalid)

    def test_reload_binds_both_host_caches_and_receipts_to_the_saved_pickup(self):
        def log(path, **records):
            path.write_text(''.join(v.PREFIX + name + ' ' + json.dumps(row) + '\n'
                                    for name, row in records.items()))

        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            seed, template = root / 'seed', root / 'template'
            seed.mkdir()
            template.mkdir()
            initial = dict(selection(), cases=[a.SEED])
            reload = dict(selection(), cases=[a.RELOAD],
                          options=dict(mp_host=True, world_template=str(template)))
            world = dict(source_run=str(seed), source_suite=a.SUITE, source_cases=[a.SEED],
                         kind='mp', mp_host=True, roles=['server', 'client1'])
            (template / 'world.json').write_text(json.dumps(world))
            (seed / 'selection.json').write_text(json.dumps(initial))
            (seed / 'report.json').write_text(json.dumps(dict(status='passed', provenance=dict(verified=True),
                                                              functional=dict(status='passed'))))
            (seed / 'execution.json').write_text(json.dumps(dict(status='completed', host_save=dict(exit_code=0))))
            before = dict(case=a.SEED, tool=7, food=-.08, carrot=True, fed=False, carrier=False,
                          animal=False, online=False, registered=False)
            held = dict(before, carrier=31, animal=27, online=4, registered=True)
            ids = dict(case=a.SEED, toolId=7, targetId=27, baseline=before, host=True)
            picked = dict(case=a.SEED, producer='onPickupAnimal', bodyType='ISPickupAnimal', pickupStarted=True,
                          before=before, after=held, authority=dict(held, authority=True), editor=True,
                          bodyProgress=True, bodyDuration=50, diagnostics=dict(transfers=[]))
            log(seed / 'server-launch.log', PREPARED=ids, AUTHORITY=picked['authority'])
            log(seed / 'client1-launch.log', EVIDENCE=picked, COMPLETE=dict(cases=[a.SEED]))
            roles = {role: dict(cache=root / role) for role in world['roles']}
            lua = Path('mods/ActionQueueTest/42/media/lua')
            for role in roles:
                for layer in ('shared', 'server', 'client'):
                    (root / role / lua / layer).mkdir(parents=True)
            with patch('queue_checks.report.verify_manifest', return_value=[]), patch.object(a, 'audit_bridge'):
                a.stage(Path(__file__).resolve().parents[1], root, None, None, reload, {}, dict(roles=roles))
                for role in roles:
                    self.assertEqual('return {carrier=31,animal=27,tool=7}',
                                     (root / role / lua / 'server/QueueCarriedSeed.lua').read_text().strip())
                # A new network ID is valid. Matching client/server receipts
                # from a different carried item must still fail.
                for carrier in (31, 32):
                    restored = dict(held, case=a.RELOAD, online=19, carrier=carrier)
                    loaded = dict(ids, case=a.RELOAD, baseline=restored, carrierId=carrier)
                    after = dict(restored, tool=False, food=False, carrot=False, fed=True)
                    row = dict(case=a.RELOAD, producer='onFeedAnimalFood', bodyType='ISFeedAnimalFromHand',
                               before=restored, picked=restored, after=after, authority=dict(after, authority=True),
                               editor=True, denial='edit_carried_feed', usedTool=7, usedAnimal=27,
                               bodyProgress=True, bodyDuration=150, diagnostics=dict(transfers=[]), terminals=['completed'])
                    log(root / 'server-launch.log', PREPARED=loaded, AUTHORITY=row['authority'])
                    log(root / 'client1-launch.log', LOADED=restored, EVIDENCE=row, COMPLETE=dict(cases=[a.RELOAD]))
                    issues = a.verify(root, reload, {})['issues']
                    self.assertEqual(bool(issues), carrier != 31, issues)
                (seed / 'execution.json').write_text(json.dumps(dict(status='completed')))
                with self.assertRaises(ValueError):
                    a.carried_seed(reload)
                (template / 'world.json').write_text(json.dumps(dict(world, origin='imported')))
                with self.assertRaises(ValueError):
                    a.carried_seed(reload)

    def test_stitch_rejects_wrong_bag_unpaid_thread_and_changed_decoy(self):
        ids,result=medical();self.assertEqual([],v.seed_errors(ids));self.assertEqual([],v.result_errors(ids,result,authority=True))
        for mutate in (lambda r:r['items'][0].update(container='root'),lambda r:r['items'][2].update(container='bag'),
                       lambda r:r['items'][2].update(uses=20),lambda r:r['items'][1].update(container='bag'),
                       lambda r:r.update(stitched=False),lambda r:r['items'].append(copy.deepcopy(r['items'][0]))):
            value=copy.deepcopy(result);mutate(value);self.assertTrue(v.result_errors(ids,value,authority=True))

    def test_disinfect_rejects_unpaid_dose_wrong_exact_return_and_no_treatment(self):
        ids,result=medical('medical-disinfect');self.assertEqual([],v.seed_errors(ids));self.assertEqual([],v.result_errors(ids,result,authority=True))
        for mutate in (lambda r:r['items'][0].update(amount=.3),lambda r:r['items'][0].update(container='root'),
                       lambda r:r['items'][1].update(amount=.35),lambda r:r.update(alcohol=False)):
            value=copy.deepcopy(result);mutate(value);self.assertTrue(v.result_errors(ids,value,authority=True))

    def test_short_native_return_uses_lifecycle_or_exact_paired_physical_effect(self):
        ids,result=medical();after={key:value for key,value in result.items() if key!='authority'}
        def move(source,destination,progress):return dict(itemId=1,source=source,destination=destination,progress=progress)
        row=dict(authority=result,after=after,diagnostics=dict(transfers=[move('bag','root',True),move('root','bag',False)]))
        self.assertEqual([],v.loan_transfer_errors(row,ids,[1]))
        native=dict(nativeRef='genuine',performed=True,startedSourceCount=1,startedDestinationCount=0,finishSourceCount=0,finishDestinationCount=1)
        row['diagnostics']['transfers'][1].update(native)
        self.assertEqual([],v.loan_transfer_errors(row,ids,[1]))
        for mutate in (lambda r:r['diagnostics']['transfers'][0].update(progress=False),
                       lambda r:r['diagnostics']['transfers'][1].update(performed=False),
                       lambda r:r['diagnostics']['transfers'][1].update(startedSourceCount=0),
                       lambda r:r['diagnostics']['transfers'][1].update(destination='foreign'),
                       lambda r:r['diagnostics']['transfers'].append(move('root','bag',False))):
            value=copy.deepcopy(row);mutate(value);self.assertTrue(v.loan_transfer_errors(value,ids,[1]))
        legacy=copy.deepcopy(row)
        for key in native:legacy['diagnostics']['transfers'][1].pop(key)
        legacy['after']['items'][0]['container']='root'
        self.assertTrue(v.loan_transfer_errors(legacy,ids,[1]))


    def test_tree_return_requires_exact_hands_and_bag_before_the_queued_drink(self):
        case = 'cut-tree-return'
        base = dict(case=case, toolId=2, kind='Base.HandAxe', toolLocation='bag', bagWorn=True,
                    primary=3, secondary=4, targetPresent=True, grass=False, tufts=0, floorCount=0, water=1)
        ids = dict(case=case, toolId=2, oldPrimaryId=3, oldSecondaryId=4, bagId=5, tailId=6,
                   initialHealth=100, baseline=base)
        restored = dict(base, targetPresent=False, floorCount=2)
        final = dict(restored, water=0, authority=True)
        actions = [dict(type='ISChopTreeAction'), dict(type='ISDrinkFluidAction', itemId=6)]
        moves = [dict(itemId=2, source=a, destination=b, progress=True) for a,b in [('bag','root'),('root','bag')]]
        row = dict(case=case, producer='doChopTree', bodyType='ISChopTreeAction', bodyDuration=-1,
                   actions=actions, before=base, atHit=dict(base, toolLocation='root', primary=2),
                   paid=dict(case=case, toolId=2, health=80), beforeDrink=restored,
                   bodyProgress=True, tailProgress=True, diagnostics=dict(blocked=[], transfers=moves))
        self.assertEqual([], v.seed_errors(ids))
        self.assertEqual([], v.result_errors(ids, final, authority=True))
        self.assertEqual([], v.evidence_errors(row, ids, selection()))
        for change in (dict(toolLocation='root'), dict(targetPresent=True), dict(primary=2), dict(secondary=3)):
            self.assertTrue(v.result_errors(ids, dict(final, **change), authority=True))
            self.assertTrue(v.evidence_errors(dict(row, beforeDrink=dict(restored, **change)), ids, selection()))
        for wrong in (moves[:1], moves + moves[1:], [moves[0], dict(moves[1], itemId=9)]):
            bad = dict(row, diagnostics=dict(blocked=[], transfers=wrong))
            self.assertTrue(v.evidence_errors(bad, ids, selection()))
        self.assertTrue(v.evidence_errors(dict(row, actions=actions[::-1]), ids, selection()))

    def test_bad_case_preserves_independent_completed_case(self):
        plan = dict(selection(), cases=['worksite-metal-control', 'worksite-metal'])
        records = []
        for case, uses in zip(plan['cases'], (10, 9)):
            seed = dict(case=case, baseline=dict(uses=10))
            after = dict(case=case, uses=uses)
            authority = dict(after, authority=True)
            evidence = dict(case=case, after=after, authority=authority)
            records.extend([('PREPARED', seed), ('AUTHORITY', authority), ('EVIDENCE', evidence)])
        records.append(('COMPLETE', dict(cases=plan['cases'])))
        with tempfile.TemporaryDirectory() as root:
            log = ''.join(v.PREFIX + name + ' ' + json.dumps(row) + '\n' for name, row in records)
            for role in ('client1', 'server'):
                Path(root, role + '-launch.log').write_text(log)
            # The physical predicates have their own tests. Here the two valid
            # receipts disagree only on the effect of enabling restoration.
            with patch.object(v, 'seed_errors', return_value=[]), \
                 patch.object(v, 'result_errors', return_value=[]), \
                 patch.object(v, 'evidence_errors', return_value=[]):
                result = v.verify(root, plan, {})
        self.assertEqual(['passed', 'failed'], [row['status'] for row in result['outcomes']])
        self.assertIn('Torch debit differs', result['outcomes'][1]['reason'])

    def test_missing_native_evidence_never_passes(self):
        with tempfile.TemporaryDirectory() as root:
            Path(root,'client1-launch.log').write_text('');Path(root,'server-launch.log').write_text('')
            result=v.verify(root,selection(),{})
        self.assertTrue(result['issues']);self.assertTrue(all(row['status']=='failed' for row in result['outcomes']))

    def test_medical_outcome_delay_rejects_early_release_or_return(self):
        ids,result=medical('medical-disinfect')
        held=copy.deepcopy(ids['baseline']);held['items'][0]['container']='root'
        row=dict(case=ids['case'],producer=v.PRODUCERS[ids['case']],bodyType='ISDisinfect',bodyItemId=1,
                 before=ids['baseline'],bodyProgress=True,tailProgress=True,editor=True,editorTicks=3,
                 bodyDuration=120,actions=[dict(type='HealthPanelAction')],
                 diagnostics=dict(blocked=[],transfers=[dict(itemId=1,source='bag',destination='root',progress=True),dict(itemId=1,source='root',destination='bag',progress=True)]),
                 inventoryDelay=dict(milliseconds=1000,observed=True,
                    held=dict(case=ids['case'],inputId=1,amount=.15,container='root',capturedAt=10),
                    released=dict(case=ids['case'],inputId=1,amount=.15,capturedAt=10,releasedAt=1010,bindingRestored=True,
                                  observed=dict(case=ids['case'],inputId=1,amount=.3,container='root',tailStarted=False)),
                    samples=[dict(ack='completed',amount=.3,container='root',tailStarted=False)]))
        self.assertEqual([],v.evidence_errors(row,ids,selection()))
        for mutate in (lambda r:r['inventoryDelay']['released'].update(releasedAt=11),lambda r:r['inventoryDelay']['samples'][0].update(tailStarted=True),
                       lambda r:r['inventoryDelay']['samples'][0].update(ack='started'),
                       lambda r:r['inventoryDelay']['samples'][0].update(container='bag'),
                       lambda r:r['diagnostics']['transfers'].pop()):
            value=copy.deepcopy(row);mutate(value);self.assertTrue(v.evidence_errors(value,ids,selection()))

if __name__=='__main__':unittest.main()
