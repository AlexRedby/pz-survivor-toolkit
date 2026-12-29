"""UI craft receipts preserve native callback ownership and exact authoritative effects."""
import copy
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))
from queue_checks.adapters import craft_ui
from queue_checks import scenarios


class CraftUIAdapterTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.selection = dict(suite='craft-ui', cases=list(craft_ui.SUCCESS_CASES), kind='sp', mode='toolkit',
                              languages=['EN'], mods=list(craft_ui.MODS), clients=1, options={})

    def assert_scenario_outcome(self, action, result):
        self.assertEqual([], result['issues'])
        observed = {row['case']: row['outcome'] for row in result['outcomes']}
        definition = craft_ui.definitions()['craft-ui']['scenario_actions'][action]
        for checks in definition['checks'].values():
            for case, fields in checks.items():
                self.assertEqual(fields, {key: observed[case].get(key) for key in fields})

    def test_scenario_profiles_choose_their_exact_case_mode_and_options(self):
        suite = craft_ui.definitions()['craft-ui']
        stock = dict(neat_stock_returns=True)
        cancel = dict(mp_host=True, cook_strict_cancel_pending=True)
        normal = dict(mp_host=True, cook_strict_cancel_pending=False)
        for action, scenario, case, kind, mode, options in (
            ('neat-batch-returns', 'return-items', 'neat-batch', 'sp', 'toolkit', {}),
            ('neat-stock-batch-control', 'return-items', 'neat-batch', 'sp', 'native', stock),
            ('neat-waiting-batch-move', 'move-independent', craft_ui.MOVE_BATCH_WAITING_CASE, 'mp', 'toolkit', stock),
            ('neat-waiting-cancel', 'cancel-waiting', craft_ui.WAITING_CASE, 'sp', 'toolkit', stock),
            ('neat-all-later-cancel', 'cancel-after-effect', craft_ui.BATCH_ALL_CASE, 'mp', 'toolkit', stock),
            ('project-cook-evolved-return', 'return-items', craft_ui.EVOLVED_CASE, 'sp', 'native', {}),
            ('project-cook-strict-ingredient', 'server-authority', craft_ui.STRICT_EVOLVED_CASE, 'mp', 'native', normal),
            ('project-cook-strict-cancel', 'cancel-waiting', craft_ui.STRICT_EVOLVED_CASE, 'mp', 'toolkit', cancel),
        ):
            with self.subTest(action=action):
                picked, _ = scenarios.select(suite, scenario, action, kind, mode, options)
                self.assertEqual([case], picked)
                craft_ui.validate(dict(self.selection, cases=picked, kind=kind, mode=mode, options=options))
        for action, scenario, kind, mode, options in (
            ('neat-batch-returns', 'return-items', 'sp', 'native', stock),
            ('neat-stock-batch-control', 'return-items', 'sp', 'toolkit', stock),
            ('neat-stock-batch-control', 'return-items', 'sp', 'native', {}),
            ('neat-waiting-batch-move', 'move-independent', 'sp', 'toolkit', {}),
            ('project-cook-strict-ingredient', 'server-authority', 'mp', 'toolkit', cancel),
            ('project-cook-strict-cancel', 'server-authority', 'mp', 'native', cancel),
            ('project-cook-strict-cancel', 'cancel-waiting', 'mp', 'toolkit', normal),
        ):
            with self.subTest(action=action, options=options), self.assertRaises(ValueError):
                scenarios.select(suite, scenario, action, kind, mode, options)
        for options in (dict(mp_host=True, cook_strict_cancel_pending=1),
                        dict(mp_host=True, cook_strict_cancel_pending='true')):
            with self.assertRaises(ValueError):
                craft_ui.validate(dict(self.selection, cases=[craft_ui.STRICT_EVOLVED_CASE], kind='mp', options=options))
        neat_order = [craft_ui.MOVE_BATCH_WAITING_CASE, craft_ui.WAITING_CASE, craft_ui.BATCH_ALL_CASE]
        craft_ui.validate(dict(self.selection, cases=neat_order, options=stock))
        with self.assertRaises(ValueError):
            craft_ui.validate(dict(self.selection, cases=list(reversed(neat_order)), options=stock))
        cook_order = [craft_ui.EVOLVED_CASE, craft_ui.STRICT_EVOLVED_CASE]
        craft_ui.validate(dict(self.selection, cases=cook_order, kind='mp', options=normal))
        with self.assertRaises(ValueError):
            craft_ui.validate(dict(self.selection, cases=cook_order, kind='mp', options=cancel))

    def test_neat_batch_return_evidence_names_the_stock_control_only_with_opt_in(self):
        self.selection.update(cases=['neat-batch'])
        ordinary = self.verify()
        self.assert_scenario_outcome('neat-batch-returns', ordinary)
        self.assertNotIn('stock', ordinary['outcomes'][0]['outcome'])

        self.selection.update(mode='native', options={'neat_stock_returns': True})
        rows, raw = self.evidence()
        tools = [item['id'] for item in raw[0][1]['toolMeta']]
        rows[1].update(stock=dict(p4Absent=True, progressive=True, direct=False, all=False, returnWorker=True),
                       pickupIds=tools, returnIds=tools)
        self.assert_scenario_outcome('neat-stock-batch-control', self.verify((rows, raw)))
        rows[1]['stock']['p4Absent'] = False
        self.assertTrue(self.verify((rows, raw))['issues'])

    def test_explicit_neat_keep_picker_requires_exact_tool_in_each_paid_iteration(self):
        options = dict(neat_stock_returns=True, neat_keep_picker=True)
        self.selection.update(cases=['neat-batch'], mode='native', options=options)
        craft_ui.validate(self.selection)
        for invalid in (dict(neat_keep_picker=True), dict(options, neat_keep_picker=1)):
            with self.assertRaises(ValueError):
                craft_ui.validate(dict(self.selection, options=invalid))
        with self.assertRaises(ValueError):
            craft_ui.validate(dict(self.selection, cases=['neat-cancel-active']))

        rows, raw = self.evidence()
        tools = [item['id'] for item in raw[0][1]['toolMeta']]
        rows[1].update(stock=dict(p4Absent=True, progressive=True, direct=False, all=False, returnWorker=True),
                       pickupIds=tools, returnIds=tools)
        issue = 'Neat Keep picker selection or iteration identity differs: neat-batch'
        self.assertIn(issue, self.verify((rows, raw))['issues'])

        chosen = tools[0]
        evidence = dict(callback='NC_InputSwitch_Panel.onItemGroupDoubleClick', id=chosen, kind='Base.Hammer',
                        snapshotId=chosen, iterationIds=[chosen, chosen])
        rows[1]['keepPicker'] = evidence
        result = self.verify((rows, raw))
        self.assertEqual([], result['issues'])
        self.assertEqual(evidence, result['outcomes'][0]['outcome']['keepPicker'])
        for change in (dict(snapshotId=tools[1]), dict(iterationIds=[chosen, tools[1]]), dict(iterationIds=[chosen])):
            with self.subTest(change=change):
                rows[1]['keepPicker'] = dict(evidence, **change)
                self.assertIn(issue, self.verify((rows, raw))['issues'])

    def test_neat_preparation_edit_is_a_narrow_toolkit_stock_profile(self):
        selection = dict(self.selection, cases=[craft_ui.PREPARATION_CASE],
                         options={'neat_stock_returns': True})
        craft_ui.validate(selection)
        craft_ui.validate(dict(selection, kind='mp'))
        group = [case for case in craft_ui.PREPARATION_CASES
                 if case not in craft_ui.MERGED_PICKUP_CASES or case in craft_ui.LATER_INPUT_READY_CASES]
        craft_ui.validate(dict(selection, cases=[case for case in group if case != craft_ui.ACTIVE_PLACED_SLOW_KEEP_CASE]))
        craft_ui.validate(dict(selection, kind='mp', cases=group))
        with self.assertRaises(ValueError):
            craft_ui.validate(dict(selection, cases=[craft_ui.ACTIVE_PLACED_SLOW_KEEP_CASE]))
        with self.assertRaises(ValueError):
            craft_ui.validate(dict(selection, cases=list(reversed(craft_ui.PREPARATION_CASES))))
        for change in ({'mode': 'native'}, {'options': {}},
                       {'options': {'neat_stock_returns': False}},
                       {'cases': ['neat-batch', craft_ui.PREPARATION_CASE]},
                       {'mods': list(craft_ui.MODS) + ['P4TidyUpMeister']}):
            with self.subTest(change=change), self.assertRaises(ValueError):
                craft_ui.validate(dict(selection, **change))
        controls = dict(selection, mode='native', cases=['neat-batch', 'neat-cancel-active'])
        craft_ui.validate(controls)
        case = next(row for row in craft_ui.definitions()['craft-ui']['cases']
                    if row['id'] == craft_ui.PREPARATION_CASE)
        self.assertEqual(['toolkit'], case['modes'])

    def test_merged_pickups_must_end_the_session_except_later_input_ready(self):
        for kind in ('sp', 'mp'):
            selection = dict(self.selection, kind=kind, options={'neat_stock_returns': True})
            later = list(craft_ui.LATER_INPUT_READY_CASES)
            craft_ui.validate(dict(selection, cases=later))
            for case in craft_ui.MERGED_PICKUP_CASES:
                if case in later:
                    continue
                with self.subTest(kind=kind, case=case):
                    cases = [craft_ui.PICKUP_CASE, case]
                    craft_ui.validate(dict(selection, cases=cases))
                    with self.assertRaisesRegex(ValueError, case + ' must be the last'):
                        craft_ui.validate(dict(selection, cases=cases + later))

    def test_neat_keep_materialized_return_audits_prepayment_and_exact_effect(self):
        self.selection.update(cases=[craft_ui.KEEP_RETURN_CASE], options={'neat_stock_returns': True})
        for kind in ('sp', 'mp'):
            with self.subTest(kind=kind):
                self.selection['kind'] = kind
                craft_ui.validate(self.selection)
                evidence = self.evidence()
                row, prep, receipt = evidence[0][1], evidence[1][0][1], evidence[1][1][1]
                first, second = [meta['id'] for meta in prep['toolMeta']]
                host = kind == 'mp'
                completed = dict(starts=1, performBegin=1, performFinish=1, stopBegin=0, stopFinish=0, succeeded=True)
                retained = dict(completed, performBegin=0, performFinish=0, stopBegin=1, stopFinish=1)
                receipt['resources'][0].update(sourceCount=int(host), rootCount=int(not host))
                receipt['toolsReturned'] = 2 if host else 1
                row.update({key: copy.deepcopy(value) for key, value in receipt.items() if key != 'case'})
                row.update(tailProgress=True, returnsBeforeRead=False,
                           pickupIds=[first, second], returnIds=[first, second],
                           stock=dict(p4Absent=True, progressive=True, direct=False, all=False, returnWorker=True))
                row['keepReturn'] = dict(first=dict(id=first, bag=prep['bags'][0]), transaction=7 if host else 0,
                                         progress=.2, currentNative=True, beforePerform=True, bodyPaid=True,
                                         outputId=receipt['outputIds'][0], readerPending=True,
                                         readerIndependent=True, readerRetained=True, outputMode='inventory',
                                         click=dict(source='ActionQueuePanel.row', header=False,
                                                    pressCaptured=not host, releaseAccepted=not host, rejected=host),
                                         order=[first, 'reader', second],
                                         transfers=[dict(id=tool, bag=bag, pickup=completed.copy(), putback=put_back.copy())
                                                    for tool, bag, put_back in zip((first, second), prep['bags'],
                                                        (completed if host else retained, completed))],
                                         **{'nativeContinued' if host else 'nativeRemoved': True})
                self.assertEqual([], self.verify(evidence)['issues'])
                for field, value in (('transaction', 0 if host else 7), ('outputId', 9999),
                                     ('readerRetained', False), ('beforePerform', False),
                                     ('order', ['reader', first, second])):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['keepReturn'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                changed = copy.deepcopy(evidence)
                changed[0][1]['keepReturn']['transfers'][0]['putback']['performFinish'] = 2
                self.assertTrue(self.verify(changed)['issues'])
                changed = copy.deepcopy(evidence)
                changed[0][1]['keepReturn']['click']['releaseAccepted'] = host
                self.assertTrue(self.verify(changed)['issues'])
                changed = copy.deepcopy(evidence)
                for target in (changed[0][1], changed[1][1][1]):
                    target['resources'][0].update(sourceCount=int(not host), rootCount=int(host))
                self.assertTrue(self.verify(changed)['issues'])

    def test_active_placed_keep_requires_native_progress_exact_origin_and_sibling_return(self):
        self.selection.update(options={'neat_stock_returns': True})
        for case, kind in ((craft_ui.ACTIVE_PLACED_KEEP_CASE, 'sp'),
                           (craft_ui.ACTIVE_PLACED_KEEP_CASE, 'mp'),
                           (craft_ui.ACTIVE_PLACED_SLOW_KEEP_CASE, 'mp')):
            with self.subTest(case=case, kind=kind):
                self.selection.update(cases=[case], kind=kind)
                craft_ui.validate(self.selection)
                evidence = self.evidence()
                row, prep, receipt = evidence[0][1], evidence[1][0][1], evidence[1][1][1]
                first, second = [meta['id'] for meta in prep['toolMeta']]
                host = kind == 'mp'
                pose = dict(x=1, y=2, z=0, offX=.23, offY=.34, offZ=.12, rotX=23, rotY=17, rotZ=37,
                            extendedPlacement=True, ignoreRemoveSandbox=True)
                prep['placement'] = dict(id=first, pose=pose)
                if case == craft_ui.ACTIVE_PLACED_SLOW_KEEP_CASE:
                    prep['placement']['timing'] = dict(actualWeight=1.5, allThumbs=True, dextrous=False)
                prep['playerId'] = 3 if host else 0
                receipt['placement'] = dict(id=first, rootCount=1, worldCount=0)
                receipt['resources'][0].update(sourceCount=0, rootCount=1)
                receipt['toolsReturned'] = 1
                client = dict(receipt['placement'], hint=dict(pose, version=1))
                row.update({key: copy.deepcopy(value) for key, value in receipt.items() if key != 'case'})
                row.update(tailProgress=True, returnsBeforeRead=False, pickupIds=[first, second],
                           returnIds=[first, second], placementClient=client,
                           stock=dict(p4Absent=True, progressive=True, direct=False, all=False, returnWorker=True))
                completed = dict(starts=1, performBegin=1, performFinish=1, stopBegin=0, stopFinish=0, succeeded=True)
                stopped = dict(completed, performBegin=0, performFinish=0, stopBegin=1, stopFinish=1)
                row['keepReturn'] = dict(first=dict(id=first, bag=prep['bags'][0]), transaction=-7 if host else 0,
                    progress=.2, currentNative=True, beforePerform=True, bodyPaid=True,
                    outputId=receipt['outputIds'][0], readerPending=True, readerIndependent=True,
                    readerRetained=True, outputMode='inventory',
                    placedRow=dict(id=first, kind='NC_ReturnPlacedItemAction', originalFloor=True,
                                   origin=dict(pose, version=1)),
                    click=dict(source='ActionQueuePanel.row', header=False,
                               pressCaptured=True, releaseAccepted=True, rejected=False),
                    order=[first, 'reader', second],
                    transfers=[dict(id=tool, bag=bag, pickup=completed.copy(), putback=put_back.copy())
                               for tool, bag, put_back in zip((first, second), prep['bags'],
                                                            (stopped, completed))],
                    readerTrace=completed.copy(), nativeRemoved=True)
                if case == craft_ui.ACTIVE_PLACED_SLOW_KEEP_CASE:
                    row['keepReturn']['placedRow']['nativeDuration'] = 15
                row['keepReturn']['manual'] = dict(source='NC_ReturnToPlace.onFillInventoryObjectContextMenu',
                        label='UI_NC_ReturnToOriginalPlace', id=first, enabled=True,
                        callbackBound=True, afterSaw=True, dispatched=False)
                if host:
                    token = '12345678-1234-1234-1234-000000000001'
                    row['keepReturn'].update(serverOutcome='canceled',
                        ack=dict(kind='NC_ReturnPlacedItemAction', transaction=-7, token=token, started=True),
                        outcomeTrace=[dict(protocol=1, player=3, transaction=-7,
                            kind='NC_ReturnPlacedItemAction', token=token, state=state)
                            for state in ('started', 'canceled')])
                self.assertEqual([], self.verify(evidence)['issues'])
                for field, value in (('progress', 0), ('progress', 1), ('progress', True), ('transaction', 0 if host else 7),
                                     ('beforePerform', False), ('bodyPaid', False), ('readerRetained', False),
                                     ('outputId', 9999), ('order', ['reader', first, second])):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['keepReturn'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                for field, value in (('id', second), ('kind', 'ISInventoryTransferAction'), ('originalFloor', False)):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['keepReturn']['placedRow'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                for index in (0, 1):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['keepReturn']['transfers'][index]['putback']['performFinish'] = 2
                    self.assertTrue(self.verify(changed)['issues'])
                changed = copy.deepcopy(evidence)
                changed[0][1]['keepReturn']['click']['releaseAccepted'] = False
                self.assertTrue(self.verify(changed)['issues'])
                changed = copy.deepcopy(evidence)
                changed[0][1]['keepReturn']['placedRow']['origin']['offZ'] = 0
                self.assertTrue(self.verify(changed)['issues'])
                for field, value in (('id', second), ('enabled', False), ('callbackBound', False),
                                     ('afterSaw', False), ('dispatched', True)):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['keepReturn']['manual'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                changed = copy.deepcopy(evidence)
                changed[0][1]['placementClient']['hint']['extendedPlacement'] = False
                self.assertTrue(self.verify(changed)['issues'])
                changed = copy.deepcopy(evidence)
                changed[0][1]['keepReturn']['readerTrace']['starts'] = 2
                self.assertTrue(self.verify(changed)['issues'])
                if host:
                    for field, value in (('state', 'completed'), ('kind', 'ISInventoryTransferAction'),
                                         ('transaction', 7), ('token', 'foreign'), ('player', 8)):
                        changed = copy.deepcopy(evidence)
                        changed[0][1]['keepReturn']['outcomeTrace'][1][field] = value
                        self.assertTrue(self.verify(changed)['issues'], field)
                    for trace in ([], row['keepReturn']['outcomeTrace'][:1],
                                  row['keepReturn']['outcomeTrace'][::-1],
                                  row['keepReturn']['outcomeTrace'] + row['keepReturn']['outcomeTrace'][1:]):
                        changed = copy.deepcopy(evidence)
                        changed[0][1]['keepReturn']['outcomeTrace'] = trace
                        self.assertTrue(self.verify(changed)['issues'])
                    for field, value in (('started', False), ('kind', 'ISInventoryTransferAction'),
                                         ('transaction', 7), ('token', 'foreign')):
                        changed = copy.deepcopy(evidence)
                        changed[0][1]['keepReturn']['ack'][field] = value
                        self.assertTrue(self.verify(changed)['issues'], field)
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['keepReturn']['serverOutcome'] = 'completed'
                    self.assertTrue(self.verify(changed)['issues'])
                    self.assertTrue(self.verify(evidence, extra='[CRAFT_UI_TEST] PLACED_OUTCOME {}')['issues'])
                    paid = copy.deepcopy(evidence)
                    paid_row, paid_receipt = paid[0][1], paid[1][1][1]
                    render = dict(before=copy.deepcopy(pose), after=copy.deepcopy(pose))
                    paid_receipt['placement'] = dict(id=first, pose=copy.deepcopy(pose), storedHintCleared=True,
                                                    renderOffsets=copy.deepcopy(render))
                    paid_receipt['resources'][0] = dict(prep['toolMeta'][0], sourceCount=0, rootCount=0, worldCount=1)
                    paid_receipt['toolsReturned'] = 2
                    paid_row.update({key: copy.deepcopy(value) for key, value in paid_receipt.items() if key != 'case'})
                    paid_row['placementClient'] = dict(id=first, pose=copy.deepcopy(pose), rootAbsent=True,
                        actionProgress=True, manual=False, renderOffsets=copy.deepcopy(render))
                    paid_row['keepReturn']['serverOutcome'] = 'completed'
                    paid_row['keepReturn']['outcomeTrace'][1]['state'] = 'completed'
                    del paid_row['keepReturn']['manual']
                    self.assertEqual([], self.verify(paid)['issues'])
                    # Server completion may beat the local stop, or local Done may win too.
                    local_done = copy.deepcopy(paid)
                    local_done[0][1]['keepReturn']['transfers'][0]['putback'] = completed.copy()
                    self.assertEqual([], self.verify(local_done)['issues'])
                    for field, value in (('rootAbsent', False), ('manual', True), ('actionProgress', False)):
                        changed = copy.deepcopy(paid)
                        changed[0][1]['placementClient'][field] = value
                        self.assertTrue(self.verify(changed)['issues'], field)
                    for role in ('placement', 'placementClient'):
                        changed = copy.deepcopy(paid)
                        changed[0][1][role]['renderOffsets']['after']['offZ'] = 0
                        self.assertTrue(self.verify(changed)['issues'], role)
                    changed = copy.deepcopy(paid)
                    changed[0][1]['keepReturn']['outcomeTrace'][1]['state'] = 'canceled'
                    self.assertTrue(self.verify(changed)['issues'])
                    changed = copy.deepcopy(paid)
                    changed[0][1]['keepReturn']['transfers'][0]['putback']['stopFinish'] = 2
                    self.assertTrue(self.verify(changed)['issues'])
                    if case == craft_ui.ACTIVE_PLACED_SLOW_KEEP_CASE:
                        for target, field, value in (('timing', 'actualWeight', .8), ('timing', 'allThumbs', False),
                                                     ('timing', 'dextrous', True), ('placedRow', 'nativeDuration', 30)):
                            changed = copy.deepcopy(evidence)
                            value_row = changed[1][0][1]['placement']['timing'] if target == 'timing' else changed[0][1]['keepReturn']['placedRow']
                            value_row[field] = value
                            self.assertTrue(self.verify(changed)['issues'], field)

    def test_active_placed_move_requires_same_stock_entry_after_reader_and_unchanged_host_return(self):
        self.selection.update(options={'neat_stock_returns': True})
        for case, kind, outcome in ((craft_ui.ACTIVE_PLACED_MOVE_CASE, 'sp', None),
                                    (craft_ui.ACTIVE_PLACED_MOVE_CASE, 'mp', 'completed'),
                                    (craft_ui.ACTIVE_PLACED_DEFER_CASE, 'sp', None),
                                    (craft_ui.ACTIVE_PLACED_DEFER_CASE, 'mp', 'canceled'),
                                    (craft_ui.ACTIVE_PLACED_DEFER_CASE, 'mp', 'completed')):
            with self.subTest(case=case, kind=kind, outcome=outcome):
                self.selection.update(cases=[case], kind=kind)
                craft_ui.validate(self.selection)
                evidence = self.evidence()
                row, prep, receipt = evidence[0][1], evidence[1][0][1], evidence[1][1][1]
                first, second = [meta['id'] for meta in prep['toolMeta']]
                host = kind == 'mp'
                host_defer = host and case == craft_ui.ACTIVE_PLACED_DEFER_CASE
                redispatched = not host or host_defer and outcome == 'canceled'
                refused = host and not host_defer
                pose = dict(x=1, y=2, z=0, offX=.23, offY=.34, offZ=.12, rotX=23, rotY=17, rotZ=37,
                            extendedPlacement=True, ignoreRemoveSandbox=True)
                prep.update(placement=dict(id=first, pose=pose), playerId=3 if host else 0)
                render = dict(before=copy.deepcopy(pose), after=copy.deepcopy(pose))
                receipt['placement'] = dict(id=first, pose=copy.deepcopy(pose), storedHintCleared=True,
                                            renderOffsets=copy.deepcopy(render))
                receipt['resources'][0] = dict(prep['toolMeta'][0], sourceCount=0, rootCount=0, worldCount=1)
                row.update({key: copy.deepcopy(value) for key, value in receipt.items() if key != 'case'})
                row.update(tailProgress=True, returnsBeforeRead=False, pickupIds=[first, second],
                           returnIds=[first, second], placementClient=dict(id=first, pose=copy.deepcopy(pose),
                            rootAbsent=True, actionProgress=True, manual=False, renderOffsets=copy.deepcopy(render)),
                           stock=dict(p4Absent=True, progressive=True, direct=False, all=False, returnWorker=True))
                completed = dict(starts=1, performBegin=1, performFinish=1, stopBegin=0, stopFinish=0, succeeded=True)
                stopped = dict(completed, performBegin=0, performFinish=0, stopBegin=1, stopFinish=1)
                transfers = [dict(id=tool, bag=bag, pickup=completed.copy(), putback=putback.copy())
                             for tool, bag, putback in zip((first, second), prep['bags'],
                                                          (completed if refused else stopped, completed))]
                proof = dict(first=dict(id=first, bag=prep['bags'][0]), transaction=-7 if host else 0,
                    progress=.2, currentNative=True, beforePerform=True, bodyPaid=True, outputId=receipt['outputIds'][0],
                    readerPending=True, readerIndependent=True, readerRetained=True, readerUnchanged=True,
                    outputMode='inventory', placedRow=dict(id=first, kind='NC_ReturnPlacedItemAction',
                        originalFloor=True, origin=dict(pose, version=1)),
                    move=dict(source='ActionQueuePanel.row', header=False, target='last-reader', after=not refused,
                        pressCaptured=True, releaseAccepted=not refused, rejected=refused),
                    order=[first, 'reader', *([first] if redispatched else []), second], transfers=transfers,
                    reading=dict(id=prep['book'], kind='Base.BookCarpentry1', title='Carpentry I: "A Guide to Nailing"',
                        skill='Carpentry', recipes=0, root=True, initialPages=219, total=220, minutesPerPage=2,
                        maxTime=300, trace=completed.copy()),
                    **{'nativeContinued' if refused else 'nativeRemoved': True})
                if host:
                    token = '12345678-1234-1234-1234-000000000001'
                    proof.update(serverOutcome=outcome,
                        ack=dict(kind='NC_ReturnPlacedItemAction', transaction=-7, token=token, started=True),
                        outcomeTrace=[dict(protocol=1, player=3, transaction=-7,
                            kind='NC_ReturnPlacedItemAction', token=token, state=state)
                            for state in ('started', outcome)])
                    if refused:
                        proof['originalPending'] = True
                    elif outcome == 'canceled':
                        proof['redispatchStates'] = [dict(protocol=1, player=3, transaction=-6,
                            kind='NC_ReturnPlacedItemAction', token='12345678-1234-1234-1234-000000000002', state=state)
                            for state in ('started', 'completed')]
                if redispatched:
                    proof['redispatch'] = dict(sameJob=True, sameEntry=True, freshAction=True,
                                                freshNative=True, readerCompleted=True, originSame=True)
                    transfers[0]['redispatch'] = completed.copy()
                row['activeReturnMove'] = proof
                verified = self.verify(evidence)
                self.assertEqual([], verified['issues'])
                if host_defer:
                    limitation = ' '.join(verified['evidence']['limits'])
                    self.assertIn('Host cancellation won' if outcome == 'canceled' else 'Host completion won', limitation)
                    if outcome == 'completed':
                        self.assertIn('does not qualify the canceled-and-redispatched Host branch', limitation)
                mutations = [('readerUnchanged', False), ('readerRetained', False), ('bodyPaid', False),
                             ('progress', 0), ('order', [first, first, 'reader', second]),
                             ('outputId', 9999)]
                for field, value in mutations:
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['activeReturnMove'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                for location in ('placement', 'placementClient'):
                    changed = copy.deepcopy(evidence)
                    for target in (changed[0][1], changed[1][1][1]) if location == 'placement' else (changed[0][1],):
                        target[location]['renderOffsets']['after']['offZ'] = 0
                    self.assertTrue(self.verify(changed)['issues'], location)
                for path, value in [(['placedRow', 'origin', 'rotZ'], 0),
                                    (['reading', 'trace', 'performFinish'], 2),
                                    (['transfers', 1, 'putback', 'performFinish'], 2),
                                    (['move', 'releaseAccepted'], refused),
                                    (['move', 'pressCaptured'], False),
                                    (['move', 'after'], refused)]:
                    changed = copy.deepcopy(evidence)
                    target = changed[0][1]['activeReturnMove']
                    for key in path[:-1]:
                        target = target[key]
                    target[path[-1]] = value
                    self.assertTrue(self.verify(changed)['issues'], path)
                if refused:
                    for path, value in [(['originalPending'], False), (['serverOutcome'], 'canceled'),
                                        (['outcomeTrace', 1, 'state'], 'canceled'),
                                        (['outcomeTrace', 1, 'transaction'], 7),
                                        (['ack', 'started'], False)]:
                        changed = copy.deepcopy(evidence)
                        target = changed[0][1]['activeReturnMove']
                        for key in path[:-1]:
                            target = target[key]
                        target[path[-1]] = value
                        self.assertTrue(self.verify(changed)['issues'], path)
                    self.assertTrue(self.verify(evidence, extra='[CRAFT_UI_TEST] PLACED_OUTCOME {}')['issues'])
                if redispatched:
                    for field in proof['redispatch']:
                        changed = copy.deepcopy(evidence)
                        changed[0][1]['activeReturnMove']['redispatch'][field] = False
                        self.assertTrue(self.verify(changed)['issues'], field)
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['activeReturnMove']['transfers'][0]['redispatch']['performFinish'] = 2
                    self.assertTrue(self.verify(changed)['issues'])

                if host_defer:
                    for field, value in (('serverOutcome', 'unknown'), ('nativeRemoved', False)):
                        changed = copy.deepcopy(evidence)
                        changed[0][1]['activeReturnMove'][field] = value
                        self.assertTrue(self.verify(changed)['issues'], field)
                    if outcome == 'canceled':
                        for path, value in [(['redispatchStates', 1, 'state'], 'canceled'),
                                            (['redispatchStates', 0, 'token'], token),
                                            (['redispatchStates', 1, 'token'], token),
                                            (['redispatchStates', 0, 'transaction'], -7)]:
                            changed = copy.deepcopy(evidence)
                            target = changed[0][1]['activeReturnMove']
                            for key in path[:-1]:
                                target = target[key]
                            target[path[-1]] = value
                            self.assertTrue(self.verify(changed)['issues'], path)
                        changed = copy.deepcopy(evidence)
                        changed[0][1]['activeReturnMove']['redispatchStates'].reverse()
                        self.assertTrue(self.verify(changed)['issues'])
                    else:
                        local_done = copy.deepcopy(evidence)
                        local_done[0][1]['activeReturnMove']['transfers'][0]['putback'] = completed.copy()
                        self.assertEqual([], self.verify(local_done)['issues'])
                        changed = copy.deepcopy(evidence)
                        changed[0][1]['activeReturnMove']['redispatch'] = dict(sameJob=True)
                        self.assertTrue(self.verify(changed)['issues'], 'completion winner may not replay')

    def test_pending_nested_and_cargo_returns_preserve_exact_sources_before_dispatch(self):
        self.selection.update(cases=[craft_ui.PENDING_NESTED_CARGO_CASE], options={'neat_stock_returns': True})
        for kind in ('sp', 'mp'):
            with self.subTest(kind=kind):
                self.selection['kind'] = kind
                craft_ui.validate(self.selection)
                evidence = self.evidence()
                row, prep, receipt = evidence[0][1], evidence[1][0][1], evidence[1][1][1]
                first, second = tools = [meta['id'] for meta in prep['toolMeta']]
                source = dict(outerBag=prep['bags'][0], innerBag=130, location='Back', vehicleId=7,
                              script='Base.CarNormal', part='TruckBed', containerType='TruckBed', x=10, y=12, z=0)
                prep['returnSources'] = source
                endpoints = dict(source, worn=True, nested=True, accessible=True, outsideVehicle=True)
                receipt['returnSources'] = endpoints.copy()
                row.update({key: copy.deepcopy(value) for key, value in receipt.items() if key != 'case'})
                row.update(tailProgress=True, returnsBeforeRead=False, pickupIds=tools, returnIds=tools,
                           stock=dict(p4Absent=True, progressive=True, direct=False, all=False, returnWorker=True))
                completed = dict(starts=1, performBegin=1, performFinish=1, stopBegin=0, stopFinish=0, succeeded=True)
                gesture = dict(source='ActionQueuePanel.pending', pressCaptured=True, releaseAccepted=True)
                row['pendingReturns'] = dict(before=tools, bodyPaid=True, noNativeBeforeEdit=True,
                    readerIndependent=True, readerUnchanged=True, liveJobSame=True, outputId=receipt['outputIds'][0],
                    position=dict(x=10, y=15, z=0, sameTile=True, walkingStarts=0), returnSources=endpoints.copy(),
                    moves=[gesture.copy() for _ in range(3)],
                    dragOrders=[[second, first], tools, [second, first]], order=['reader', second, first],
                    transfers=[dict(id=tool, bag=bag, pickup=completed.copy(), putback=completed.copy())
                               for tool, bag in zip(tools, prep['bags'])])
                self.assertEqual([], self.verify(evidence)['issues'])
                for field, value in (('outerBag', prep['bags'][1]), ('innerBag', 999), ('location', 'Belt'),
                                     ('vehicleId', 8), ('script', 'Base.PickUpVan'), ('part', 'GloveBox'),
                                     ('containerType', 'shelf'), ('x', None), ('y', 'unknown'), ('z', 1),
                                     ('worn', False), ('nested', False), ('accessible', False), ('outsideVehicle', False)):
                    changed = copy.deepcopy(evidence)
                    # Even matching fabricated client/authority endpoints must match PREPARED.
                    for target in (changed[0][1]['returnSources'], changed[1][1][1]['returnSources'],
                                   changed[0][1]['pendingReturns']['returnSources']):
                        target[field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                for field, value in (('noNativeBeforeEdit', False), ('readerUnchanged', False), ('bodyPaid', False),
                                     ('liveJobSame', False), ('order', ['reader', first, second]),
                                     ('dragOrders', [[second, first]] * 3)):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['pendingReturns'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                for field, value in (('sameTile', False), ('walkingStarts', 1)):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['pendingReturns']['position'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                for index in range(2):
                    for phase, value in (('starts', 2), ('performFinish', 0), ('stopBegin', 1)):
                        changed = copy.deepcopy(evidence)
                        changed[0][1]['pendingReturns']['transfers'][index]['putback'][phase] = value
                        self.assertTrue(self.verify(changed)['issues'], (index, phase))
                    changed = copy.deepcopy(evidence)
                    for target in (changed[0][1], changed[1][1][1]):
                        target['resources'][index].update(sourceCount=0, rootCount=1)
                    self.assertTrue(self.verify(changed)['issues'], 'missing native return')
                for value in (prep['bags'][1], first):
                    changed = copy.deepcopy(evidence)
                    changed[1][0][1]['returnSources']['innerBag'] = value
                    self.assertTrue(self.verify(changed)['issues'], 'aliased nested source')
                changed = copy.deepcopy(evidence)
                changed[0][1]['returnSources']['vehicleId'] = 999
                self.assertTrue(self.verify(changed)['issues'], 'client/authority disagreement')
                if kind == 'mp':
                    evidence[1][1][1]['returnSources']['x'] += 1
                    row['returnSources']['x'] += 1
                    self.assertEqual([], self.verify(evidence)['issues'])

    def test_neat_pending_returns_edit_live_worker_before_native_dispatch(self):
        self.selection.update(cases=[craft_ui.PENDING_RETURN_CASE], options={'neat_stock_returns': True})
        for kind in ('sp', 'mp'):
            with self.subTest(kind=kind):
                self.selection['kind'] = kind
                craft_ui.validate(self.selection)
                evidence = self.evidence()
                row, prep, receipt = evidence[0][1], evidence[1][0][1], evidence[1][1][1]
                first, second = [meta['id'] for meta in prep['toolMeta']]
                completed = dict(starts=1, performBegin=1, performFinish=1, stopBegin=0, stopFinish=0, succeeded=True)
                untouched = dict(completed, starts=0, performBegin=0, performFinish=0)
                receipt['resources'][0].update(sourceCount=0, rootCount=1)
                receipt['toolsReturned'] = 1
                row.update({key: copy.deepcopy(value) for key, value in receipt.items() if key != 'case'})
                row.update(tailProgress=True, returnsBeforeRead=False, pickupIds=[first, second], returnIds=[second],
                           stock=dict(p4Absent=True, progressive=True, direct=False, all=False, returnWorker=True))
                gesture = dict(source='ActionQueuePanel.pending', pressCaptured=True, releaseAccepted=True)
                row['pendingReturns'] = dict(before=[first, second], reordered=[second, first], kept=first,
                    remaining=second, bodyPaid=True, noNativeBeforeEdit=True, readerIndependent=True,
                    readerUnchanged=True, liveJobSame=True, outputId=receipt['outputIds'][0],
                    move=gesture.copy(), keep=gesture.copy(), order=['reader', second],
                    transfers=[dict(id=tool, bag=bag, pickup=completed.copy(), putback=put_back.copy())
                               for tool, bag, put_back in zip((first, second), prep['bags'], (untouched, completed))])
                self.assertEqual([], self.verify(evidence)['issues'])
                for field, value in (('reordered', [first, second]), ('kept', second), ('outputId', 9999),
                                     ('noNativeBeforeEdit', False), ('readerUnchanged', False),
                                     ('liveJobSame', False), ('order', [second, 'reader'])):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['pendingReturns'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                for phase in ('starts', 'performFinish', 'stopBegin'):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['pendingReturns']['transfers'][0]['putback'][phase] = 1
                    self.assertTrue(self.verify(changed)['issues'], phase)
                changed = copy.deepcopy(evidence)
                for target in (changed[0][1], changed[1][1][1]):
                    target['resources'][0].update(sourceCount=1, rootCount=0)
                self.assertTrue(self.verify(changed)['issues'])
                changed = copy.deepcopy(evidence)
                changed[1][1][1]['tailRead'] = False
                self.assertTrue(self.verify(changed)['issues'])

    def test_neat_pending_placed_keep_preserves_exact_manual_recovery_hint(self):
        case = craft_ui.PENDING_PLACED_KEEP_CASE
        self.selection.update(cases=[case], options={'neat_stock_returns': True})
        for kind in ('sp', 'mp'):
            with self.subTest(kind=kind):
                self.selection['kind'] = kind
                craft_ui.validate(self.selection)
                evidence = self.evidence()
                row, prep, receipt = evidence[0][1], evidence[1][0][1], evidence[1][1][1]
                first, second = [meta['id'] for meta in prep['toolMeta']]
                pose = dict(x=1, y=2, z=0, offX=.23, offY=.34, offZ=.12, rotX=23, rotY=17, rotZ=37,
                            extendedPlacement=True, ignoreRemoveSandbox=True)
                prep['placement'] = dict(id=first, pose=pose)
                snapshot = dict(id=first, rootCount=1, worldCount=0, hint=dict(pose, version=1))
                receipt['placement'] = {key: value for key, value in snapshot.items() if key != 'hint'}
                receipt['resources'][0].update(sourceCount=0, rootCount=1)
                receipt['toolsReturned'] = 1
                row.update({key: copy.deepcopy(value) for key, value in receipt.items() if key != 'case'})
                row.update(tailProgress=True, returnsBeforeRead=False, pickupIds=[first, second], returnIds=[second],
                           placementClient=copy.deepcopy(snapshot),
                           stock=dict(p4Absent=True, progressive=True, direct=False, all=False, returnWorker=True))
                completed = dict(starts=1, performBegin=1, performFinish=1, stopBegin=0, stopFinish=0, succeeded=True)
                untouched = dict(completed, starts=0, performBegin=0, performFinish=0)
                row['pendingReturns'] = dict(before=[first, second], kept=first, remaining=second,
                    bodyPaid=True, noNativeBeforeEdit=True, readerIndependent=True, readerUnchanged=True,
                    liveJobSame=True, outputId=receipt['outputIds'][0], nativePlacedReturns=0,
                    placedRow=dict(id=first, placed=True, originalFloor=True, origin=dict(pose, version=1)),
                    manual=dict(source='NC_ReturnToPlace.onFillInventoryObjectContextMenu',
                                label='UI_NC_ReturnToOriginalPlace', id=first, enabled=True,
                                callbackBound=True, afterSaw=True, dispatched=False),
                    keep=dict(source='ActionQueuePanel.pending', pressCaptured=True, releaseAccepted=True),
                    order=['reader', second],
                    transfers=[dict(id=tool, bag=bag, pickup=completed.copy(), putback=put_back.copy())
                               for tool, bag, put_back in zip((first, second), prep['bags'], (untouched, completed))])
                self.assertEqual([], self.verify(evidence)['issues'])
                for field, value in (('kept', second), ('before', [second, first]), ('nativePlacedReturns', 1),
                                     ('noNativeBeforeEdit', False), ('readerUnchanged', False), ('liveJobSame', False)):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['pendingReturns'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                for field, value in (('id', second), ('enabled', False), ('callbackBound', False),
                                     ('afterSaw', False), ('dispatched', True)):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['pendingReturns']['manual'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                for field, value in (('offZ', 0), ('rotY', 0), ('extendedPlacement', False), ('version', 2)):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['placementClient']['hint'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                changed = copy.deepcopy(evidence)
                for target in (changed[0][1]['placement'], changed[1][1][1]['placement']):
                    target['rootCount'] = 0
                    target['worldCount'] = 1
                self.assertTrue(self.verify(changed)['issues'])
                for field, value in (('placed', False), ('id', second), ('originalFloor', False)):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['pendingReturns']['placedRow'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                changed = copy.deepcopy(evidence)
                changed[0][1]['pendingReturns']['transfers'][0]['putback']['starts'] = 1
                self.assertTrue(self.verify(changed)['issues'])
                changed = copy.deepcopy(evidence)
                changed[0][1]['pendingReturns']['transfers'][1]['putback']['performFinish'] = 0
                self.assertTrue(self.verify(changed)['issues'])
                changed = copy.deepcopy(evidence)
                changed[0][1]['pendingReturns']['reordered'] = [second, first]
                self.assertTrue(self.verify(changed)['issues'])

    def test_neat_pending_placed_move_requires_exact_stock_order_pose_and_once_only_returns(self):
        case = craft_ui.PENDING_PLACED_MOVE_CASE
        self.selection.update(cases=[case], options={'neat_stock_returns': True})
        for kind in ('sp', 'mp'):
            with self.subTest(kind=kind):
                self.selection['kind'] = kind
                craft_ui.validate(self.selection)
                evidence = self.evidence()
                row, prep, receipt = evidence[0][1], evidence[1][0][1], evidence[1][1][1]
                first, second = [meta['id'] for meta in prep['toolMeta']]
                pose = dict(x=1, y=2, z=0, offX=.23, offY=.34, offZ=.12, rotX=23, rotY=17, rotZ=37,
                            extendedPlacement=True, ignoreRemoveSandbox=True)
                prep['placement'] = dict(id=first, pose=pose)
                render = dict(before=copy.deepcopy(pose), after=copy.deepcopy(pose))
                receipt['placement'] = dict(id=first, pose=copy.deepcopy(pose), storedHintCleared=True,
                                            renderOffsets=copy.deepcopy(render), sameTile=True)
                receipt['resources'][0] = dict(prep['toolMeta'][0], sourceCount=0, rootCount=0, worldCount=1)
                row.update({key: copy.deepcopy(value) for key, value in receipt.items() if key != 'case'})
                row.update(tailProgress=True, returnsBeforeRead=False, pickupIds=[first, second], returnIds=[first, second],
                           placementClient=dict(id=first, pose=copy.deepcopy(pose), rootAbsent=True,
                                                actionProgress=True, manual=False, renderOffsets=copy.deepcopy(render)),
                           stock=dict(p4Absent=True, progressive=True, direct=False, all=False, returnWorker=True))
                completed = dict(starts=1, performBegin=1, performFinish=1, stopBegin=0, stopFinish=0, succeeded=True)
                gesture = dict(source='ActionQueuePanel.pending', pressCaptured=True, releaseAccepted=True)
                row['pendingReturns'] = dict(before=[first, second], bodyPaid=True, noNativeBeforeEdit=True,
                    readerIndependent=True, readerUnchanged=True, liveJobSame=True,
                    outputId=receipt['outputIds'][0], nativePlacedReturns=1, sourceDirect=True,
                    position=dict(x=1, y=2, z=0, sameTile=True, walkingStarts=0),
                    placedRow=dict(id=first, placed=True, movable=True, originalFloor=True, origin=dict(pose, version=1)),
                    moves=[gesture.copy() for _ in range(3)],
                    dragOrders=[[second, first], [first, second], [second, first]], order=['reader', second, first],
                    transfers=[dict(id=tool, bag=bag, pickup=completed.copy(), putback=completed.copy())
                               for tool, bag in zip((first, second), prep['bags'])])
                self.assertEqual([], self.verify(evidence)['issues'])
                for field, value in (('before', [second, first]), ('nativePlacedReturns', 0), ('sourceDirect', False),
                                     ('bodyPaid', False), ('readerIndependent', False), ('readerUnchanged', False),
                                     ('noNativeBeforeEdit', False), ('liveJobSame', False), ('outputId', 9999),
                                     ('order', ['reader', first, second]), ('kept', first),
                                     ('dragOrders', [[second, first], [second, first], [second, first]])):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['pendingReturns'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                for field, value in (('id', second), ('placed', False), ('movable', False), ('originalFloor', False)):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['pendingReturns']['placedRow'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                for field, value in (('walkingStarts', 1), ('sameTile', False), ('x', 2)):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['pendingReturns']['position'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                for index in range(3):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['pendingReturns']['moves'][index]['releaseAccepted'] = False
                    self.assertTrue(self.verify(changed)['issues'], index)
                for index in range(2):
                    for field, value in (('starts', 2), ('performFinish', 0), ('stopBegin', 1), ('succeeded', False)):
                        changed = copy.deepcopy(evidence)
                        changed[0][1]['pendingReturns']['transfers'][index]['putback'][field] = value
                        self.assertTrue(self.verify(changed)['issues'], (index, field))
                for role in ('placement', 'placementClient'):
                    for field, value in (('offZ', 0), ('rotY', 0), ('extendedPlacement', False), ('ignoreRemoveSandbox', False)):
                        changed = copy.deepcopy(evidence)
                        changed[0][1][role]['pose'][field] = value
                        if role == 'placement': changed[1][1][1][role]['pose'][field] = value
                        self.assertTrue(self.verify(changed)['issues'], (role, field))
                    changed = copy.deepcopy(evidence)
                    changed[0][1][role]['renderOffsets']['after']['offZ'] = 0
                    if role == 'placement': changed[1][1][1][role]['renderOffsets']['after']['offZ'] = 0
                    self.assertTrue(self.verify(changed)['issues'], role)
                for field in ('sameTile', 'storedHintCleared'):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['placement'][field] = changed[1][1][1]['placement'][field] = False
                    self.assertTrue(self.verify(changed)['issues'], field)
                changed = copy.deepcopy(evidence)
                changed[1][1][1]['resources'][0]['worldCount'] = 2
                self.assertTrue(self.verify(changed)['issues'])
                changed = copy.deepcopy(evidence)
                changed[1][1][1]['tailRead'] = False
                self.assertTrue(self.verify(changed)['issues'])

    def test_neat_preparation_receipts_require_paid_pickups_and_preserved_reader(self):
        case = craft_ui.PREPARATION_CASE
        selection = dict(self.selection, cases=[case], options={'neat_stock_returns': True})
        tools = [dict(id=31, kind='Base.Hammer', condition=10, uses=0),
                 dict(id=32, kind='Base.Saw', condition=10, uses=0)]
        material = dict(id=11, kind='Base.Plank', condition=10, uses=0)
        prep = dict(case=case, materials=[11], bags=[21, 22], toolMeta=tools, book=41,
                    baselineOutputIds=[], materialMeta=[material], sparePlanks=[], playerId=0)
        receipt = dict(case=case, materialIds=[11], consumed=0, outputIds=[], outputs=0,
                       resources=[dict(meta, sourceCount=0, rootCount=1) for meta in tools],
                       toolsReturned=0, bookId=41, tailRead=True,
                       materialStates=[dict(material, state='surviving')], sparePlanks=[])
        row = dict(receipt, requested=1, actions=0, progressIds=[], callbackClass='NC_CraftActionPanel',
                   callbacksUnchanged=True, callbackSafe=True, nativeDuration=150, localDeferrals=0,
                   sharedPerformCount=0, sharedCompleteCount=0, ownerIdle=True, remaining=0,
                   pickupIds=[31, 32], returnIds=[], returnsBeforeRead=False,
                   stock=dict(p4Absent=True, progressive=True, direct=False, all=False, returnWorker=False),
                   tailProgress=True, tokenCancelled=True, playerId=0, interrupted=True,
                   outcomeTrace=[], status='passed', reason=None,
                   preparation=dict(groupToken='group', pickupTokens=[dict(id=i, token='group') for i in (31, 32)],
                                    waitToken='group', tailToken='reader', completedPickupIds=[31, 32],
                                    waitCurrent=True, waitType='NC_InputTransferWait', bodyAbsent=True,
                                    cancelAllowed=True, panelCleared=True))
        self.assertEqual(([], None), craft_ui._case(selection, case, row, prep, receipt))
        for changes in (dict(actions=1), dict(progressIds=[1]), dict(consumed=1), dict(outputs=1),
                        dict(returnIds=[31]), dict(tailRead=False), dict(tailProgress=False),
                        dict(ownerIdle=False), dict(tokenCancelled=False), dict(outcomeTrace=[{}]),
                        dict(resources=[dict(meta, sourceCount=1, rootCount=0) for meta in tools]),
                        dict(stock=dict(row['stock'], returnWorker=True))):
            with self.subTest(changes=changes):
                self.assertTrue(craft_ui._case(selection, case, dict(row, **changes), prep, receipt)[0])
        for changes in (dict(waitToken='other'), dict(tailToken='group'), dict(completedPickupIds=[31]),
                        dict(pickupTokens=[dict(id=31, token='group'), dict(id=32, token='other')]),
                        dict(bodyAbsent=False), dict(waitType='ISHandcraftAction'), dict(panelCleared=False),
                        dict(cancelAllowed=False)):
            with self.subTest(proof=changes):
                changed = dict(row, preparation=dict(row['preparation'], **changes))
                self.assertTrue(craft_ui._case(selection, case, changed, prep, receipt)[0])

    def test_neat_batch_cancellation_waiting_and_after_first(self):
        self.selection.update(cases=[craft_ui.BATCH_WAITING_CASE, craft_ui.BATCH_AFTER_CASE], options={'neat_stock_returns': True})
        for kind in ('sp', 'mp'):
            self.selection['kind'] = kind
            craft_ui.validate(self.selection)
            evidence = self.evidence()
            row, prep, receipt = evidence[0][2], evidence[1][2][1], evidence[1][3][1]
            tools = sorted(meta['id'] for meta in prep['toolMeta'])
            # Native selection may allocate either original; prove the actual applied ID.
            for first in prep['materials']:
                paid = copy.deepcopy(evidence)
                row, receipt = paid[0][2], paid[1][3][1]
                receipt.update(consumed=1, outputs=1, outputIds=[5010],
                               materialStates=[dict(meta, state='spent' if meta['id'] == first else 'surviving')
                                               for meta in prep['materialMeta']])
                row.update({key: copy.deepcopy(value) for key, value in receipt.items() if key != 'case'})
                if kind == 'mp':
                    row['outcomeTrace'][1]['state'] = 'completed'
                row.update(actions=1, progressIds=[1], sharedPerformCount=1, sharedCompleteCount=int(kind == 'sp'),
                           pickupIds=tools, returnIds=tools, returnsBeforeRead=False, tokenCancelled=False,
                           stock=dict(p4Absent=True, progressive=True, direct=False, all=False, returnWorker=True),
                           preparation=dict(groupToken='group', pickupTokens=[dict(id=i, token='group') for i in tools],
                                            waitToken='group', tailToken='reader', completedPickupIds=tools,
                                            waitCurrent=True, waitType='NC_InputTransferWait', bodyAbsent=True,
                                            bodyToken='group', cancelAllowed=True, panelCleared=True,
                                            batch=dict(firstMaterial=first, inputIds=sorted([first] + tools), progress=.1,
                                                       nativeContinued=True, performFinish=1, completeFinish=int(kind == 'sp'),
                                                       succeeded=True, tailPending=True, canonicalInputsAtRoot=True, outputMode='inventory',
                                                       operationClick=craft_ui._operation_click(header=False))))
                with self.subTest(kind=kind, first=first):
                    self.assertEqual([], self.verify(paid)['issues'])
                    for field, value in (('nativeContinued', False), ('performFinish', 0), ('performFinish', 2),
                                         ('completeFinish', 1 if kind == 'mp' else 0), ('succeeded', False),
                                         ('tailPending', False), ('canonicalInputsAtRoot', False), ('inputIds', tools), ('firstMaterial', 9999),
                                         ('progress', 0), ('progress', 1), ('progress', True), ('operationClick', {})):
                        changed = copy.deepcopy(paid)
                        changed[0][2]['preparation']['batch'][field] = value
                        self.assertTrue(self.verify(changed)['issues'], field)
                    for field, value in (('actions', 2), ('progressIds', [1, 2]), ('tokenCancelled', True),
                                         ('tailRead', False), ('tailProgress', False), ('returnIds', []),
                                         ('toolsReturned', 1), ('outputs', 2), ('consumed', 2),
                                         ('materialStates', [dict(meta, state='surviving') for meta in prep['materialMeta']])):
                        changed = copy.deepcopy(paid)
                        changed[0][2][field] = value
                        if field in receipt:
                            changed[1][3][1][field] = value
                        self.assertTrue(self.verify(changed)['issues'], field)
                    changed = copy.deepcopy(paid)
                    changed[0][1]['preparation']['operationClick']['header'] = False
                    self.assertTrue(self.verify(changed)['issues'])
                    changed = copy.deepcopy(paid)
                    changed[0][1]['requested'] = 1
                    self.assertTrue(self.verify(changed)['issues'])
                    if kind == 'mp':
                        changed = copy.deepcopy(paid)
                        changed[0][2]['outcomeTrace'][1]['state'] = 'canceled'
                        self.assertTrue(self.verify(changed)['issues'])

    def test_neat_later_batch_requires_two_native_payments_and_fresh_second_identity(self):
        case = craft_ui.BATCH_LATER_CASE
        self.selection.update(cases=[case], options={'neat_stock_returns': True})
        self.assertEqual(3, craft_ui.COUNTS[case])
        for kind in ('sp', 'mp'):
            self.selection['kind'] = kind
            craft_ui.validate(self.selection)
            evidence = self.evidence()
            prep = evidence[1][0][1]
            tools = sorted(meta['id'] for meta in prep['toolMeta'])
            for previous in prep['materials']:
                for active in set(prep['materials']) - {previous}:
                    paid = copy.deepcopy(evidence)
                    row, receipt = paid[0][1], paid[1][1][1]
                    receipt.update(consumed=2, outputs=2, outputIds=[5010, 5011],
                                   materialStates=[dict(meta, state='spent' if meta['id'] in (previous, active) else 'surviving')
                                                   for meta in prep['materialMeta']])
                    row.update({key: copy.deepcopy(value) for key, value in receipt.items() if key != 'case'})
                    row.update(actions=2, progressIds=[1, 2], sharedPerformCount=2, sharedCompleteCount=2 * int(kind == 'sp'),
                               pickupIds=tools, returnIds=tools, returnsBeforeRead=False, tokenCancelled=False,
                               stock=dict(p4Absent=True, progressive=True, direct=False, all=False, returnWorker=True),
                               preparation=dict(groupToken='group', pickupTokens=[dict(id=i, token='group') for i in tools],
                                                waitToken='group', tailToken='reader', completedPickupIds=tools,
                                                waitCurrent=True, waitType='NC_InputTransferWait', bodyAbsent=True,
                                                bodyToken='group', cancelAllowed=True, panelCleared=True,
                                                batch=dict(activeMaterial=active, inputIds=sorted([active] + tools), progress=.1,
                                                           nativeContinued=True, performFinish=1, completeFinish=int(kind == 'sp'),
                                                           succeeded=True, tailPending=True, canonicalInputsAtRoot=True, outputMode='inventory',
                                                           operationClick=craft_ui._operation_click(header=False), iteration=2,
                                                           sameOperation=True, readerEnqueuedWhileSecondCurrent=True,
                                                           previous=dict(material=previous, inputIds=sorted([previous] + tools),
                                                                         progress=.1, performFinish=1, completeFinish=int(kind == 'sp'),
                                                                         succeeded=True, consumedBeforeCancel=True, outputId=5010))))
                    if kind == 'mp':
                        row['outcomeTrace'][1]['state'] = 'completed'
                        row['outcomeTrace'] += [dict(entry, transaction=entry['transaction'] + 1,
                                                    token='12345678-1234-1234-1234-000000000099')
                                                for entry in row['outcomeTrace'].copy()]
                    with self.subTest(kind=kind, previous=previous, active=active):
                        self.assertEqual([], self.verify(paid)['issues'])
                        for field, value in (('nativeContinued', False), ('iteration', 1), ('sameOperation', False),
                                             ('readerEnqueuedWhileSecondCurrent', False), ('performFinish', 0),
                                             ('performFinish', 2), ('completeFinish', int(kind == 'mp')),
                                             ('succeeded', False), ('tailPending', False), ('canonicalInputsAtRoot', False),
                                             ('inputIds', tools), ('activeMaterial', previous), ('progress', 0),
                                             ('progress', True), ('operationClick', craft_ui._operation_click())):
                            changed = copy.deepcopy(paid)
                            changed[0][1]['preparation']['batch'][field] = value
                            self.assertTrue(self.verify(changed)['issues'], field)
                        for field, value in (('material', active), ('material', 9999), ('inputIds', tools),
                                             ('performFinish', 0), ('performFinish', 2), ('completeFinish', int(kind == 'mp')),
                                             ('succeeded', False), ('consumedBeforeCancel', False), ('outputId', 9999),
                                             ('progress', 0), ('progress', True)):
                            changed = copy.deepcopy(paid)
                            changed[0][1]['preparation']['batch']['previous'][field] = value
                            self.assertTrue(self.verify(changed)['issues'], 'previous.' + field)
                        for field, value in (('requested', 2), ('actions', 3), ('progressIds', [1, 2, 3]),
                                             ('sharedPerformCount', 1), ('tokenCancelled', True), ('tailRead', False),
                                             ('tailProgress', False), ('returnIds', []), ('toolsReturned', 1),
                                             ('outputIds', [5010, 5010]), ('outputs', 3), ('consumed', 3),
                                             ('materialStates', [dict(meta, state='spent') for meta in prep['materialMeta']])):
                            changed = copy.deepcopy(paid)
                            changed[0][1][field] = value
                            if field in receipt:
                                changed[1][1][1][field] = value
                            self.assertTrue(self.verify(changed)['issues'], field)
                        if kind == 'mp':
                            for trace in (row['outcomeTrace'][:2], row['outcomeTrace'][:2] * 2,
                                          [dict(entry, state='canceled') if i == 3 else entry
                                           for i, entry in enumerate(row['outcomeTrace'])],
                                          [dict(entry, token='12345678-1234-1234-1234-000000000088') if i == 3 else entry
                                           for i, entry in enumerate(row['outcomeTrace'])]):
                                changed = copy.deepcopy(paid)
                                changed[0][1]['outcomeTrace'] = trace
                                self.assertTrue(self.verify(changed)['issues'])

    def test_neat_all_later_scenario_preserves_both_paid_iterations(self):
        case = craft_ui.BATCH_ALL_CASE
        self.selection.update(cases=[case], options={'neat_stock_returns': True})
        for kind in ('sp', 'mp'):
            self.selection['kind'] = kind
            evidence = self.evidence()
            row, prep, receipt = evidence[0][1], evidence[1][0][1], evidence[1][1][1]
            previous, active, unused = prep['materials']
            for material in prep['materialMeta'][1:]:
                material['kind'] = 'Base.TreeBranch2'
            tools = sorted(meta['id'] for meta in prep['toolMeta'])
            receipt.update(consumed=2, outputs=2, outputIds=[5010, 5011],
                           materialStates=[dict(meta, state='surviving' if meta['id'] == unused else 'spent')
                                           for meta in prep['materialMeta']])
            row.update({key: copy.deepcopy(value) for key, value in receipt.items() if key != 'case'})
            row.update(actions=2, progressIds=[1, 2], sharedPerformCount=2, sharedCompleteCount=2 * int(kind == 'sp'),
                       pickupIds=tools, returnIds=tools, returnsBeforeRead=False, tokenCancelled=False,
                       stock=dict(p4Absent=True, progressive=True, direct=False, all=True, returnWorker=True),
                       preparation=dict(groupToken='group', pickupTokens=[dict(id=i, token='group') for i in tools],
                                        waitToken='group', tailToken='reader', completedPickupIds=tools,
                                        waitCurrent=True, waitType='NC_InputTransferWait', bodyAbsent=True,
                                        bodyToken='group', cancelAllowed=True, panelCleared=True,
                                        batch=dict(activeMaterial=active, inputIds=sorted([active] + tools), progress=.1,
                                                   nativeContinued=True, performFinish=1, completeFinish=int(kind == 'sp'),
                                                   succeeded=True, tailPending=True, canonicalInputsAtRoot=True, outputMode='inventory',
                                                   operationClick=craft_ui._operation_click(header=False), iteration=2,
                                                   sameOperation=True, readerEnqueuedWhileSecondCurrent=True,
                                                   previous=dict(material=previous, inputIds=sorted([previous] + tools),
                                                                 progress=.1, performFinish=1, completeFinish=int(kind == 'sp'),
                                                                 succeeded=True, consumedBeforeCancel=True, outputId=5010),
                                                   all=dict(allButtonNative=True, selectedTypeCount=1, compatibleCount=3,
                                                            initialMaterial=previous, preferredType='Base.Plank', selectedRemaining=0,
                                                            activeType='Base.TreeBranch2', unusedMaterial=unused, queuedCrafts=2,
                                                            allocatedCrafts=2, thirdAbsent=True, originalTail=True, tailStarts=1,
                                                            tailFinish=1, tailSucceeded=True))))
            if kind == 'mp':
                row['outcomeTrace'][1]['state'] = 'completed'
                row['outcomeTrace'] += [dict(entry, transaction=entry['transaction'] + 1,
                                            token='12345678-1234-1234-1234-000000000099') for entry in row['outcomeTrace']]
            with self.subTest(kind=kind):
                self.assert_scenario_outcome('neat-all-later-cancel', self.verify(evidence))
                row['preparation']['batch']['all']['thirdAbsent'] = False
                self.assertTrue(self.verify(evidence)['issues'])

    def test_neat_waiting_cancellation_keeps_started_reader_and_unallocated_preparation(self):
        self.selection.update(cases=[craft_ui.WAITING_CASE], options={'neat_stock_returns': True})
        for kind in ('sp', 'mp'):
            self.selection['kind'] = kind
            craft_ui.validate(self.selection)
            evidence = self.evidence()
            with self.subTest(kind=kind):
                self.assert_scenario_outcome('neat-waiting-cancel', self.verify(evidence))
                # No approach row is required when the native route has nothing to walk to.
                without_approach = copy.deepcopy(evidence)
                members = without_approach[0][1]['preparation']['pendingMembers']
                members[:] = [member for member in members if member['kind'] != 'ISQueueActionsAction']
                self.assertEqual([], self.verify(without_approach)['issues'])
                for field, value in (('readerCurrent', False), ('readerStarted', False), ('readerProgress', 0),
                                     ('readerProgress', 1), ('readerProgress', True), ('waitToken', 'other'),
                                     ('tailToken', 'group'), ('completedPickupIds', [120]), ('bodyAbsent', False),
                                     ('cancelAllowed', False), ('panelCleared', False), ('pendingMembers', []), ('outputMode', 'ground')):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['preparation'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                for index in range(len(evidence[0][1]['preparation']['pendingMembers'])):
                    for field, value in (('allocated', True), ('started', True), ('token', 'foreign')):
                        changed = copy.deepcopy(evidence)
                        changed[0][1]['preparation']['pendingMembers'][index][field] = value
                        self.assertTrue(self.verify(changed)['issues'], (index, field))
                for change in ('missing-wait', 'duplicate-pickup', 'foreign-pickup', 'body', 'dangling-approach'):
                    changed = copy.deepcopy(evidence)
                    members = changed[0][1]['preparation']['pendingMembers']
                    if change == 'missing-wait': members.pop()
                    elif change == 'duplicate-pickup': members[3]['id'] = members[1]['id']
                    elif change == 'foreign-pickup': members[1]['id'] = 999
                    elif change == 'body': members[-1]['kind'] = 'ISHandcraftAction'
                    else: members[-1]['kind'] = 'ISQueueActionsAction'
                    self.assertTrue(self.verify(changed)['issues'], change)
                for field, value in (('actions', 1), ('progressIds', [1]), ('pickupIds', [120]), ('returnIds', [120]),
                                     ('tailProgress', False), ('tokenCancelled', False), ('ownerIdle', False),
                                     ('outcomeTrace', [dict(state='started')])):
                    changed = copy.deepcopy(evidence)
                    changed[0][1][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                for field, value in (('consumed', 1), ('outputs', 1), ('tailRead', False), ('toolsReturned', 1)):
                    changed = copy.deepcopy(evidence)
                    changed[0][1][field] = changed[1][1][1][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                changed = copy.deepcopy(evidence)
                for row in (changed[0][1], changed[1][1][1]):
                    row['resources'][0].update(sourceCount=0, rootCount=1)
                    row['toolsReturned'] = 1
                self.assertTrue(self.verify(changed)['issues'])

    def test_neat_waiting_placed_cancellation_keeps_exact_world_item_without_native_work(self):
        self.selection.update(cases=[craft_ui.PLACED_WAITING_CASE], options={'neat_stock_returns': True})
        self.assertEqual(1, craft_ui.COUNTS[craft_ui.PLACED_WAITING_CASE])
        for kind in ('sp', 'mp'):
            self.selection['kind'] = kind
            craft_ui.validate(self.selection)
            evidence = self.evidence()
            self.assertEqual([], self.verify(evidence)['issues'])
            for field, value in (('id', 999), ('rootAbsent', False), ('worldCount', 0), ('worldCount', True)):
                for location in ('placement', 'placementClient', 'before', 'after'):
                    changed = copy.deepcopy(evidence)
                    row = changed[0][1]
                    snapshot = row[location] if location in ('placement', 'placementClient') else row['preparation']['placedTool'][location]
                    snapshot[field] = value
                    if location == 'placement': changed[1][1][1]['placement'][field] = value
                    with self.subTest(kind=kind, location=location, field=field):
                        self.assertTrue(self.verify(changed)['issues'])
            for location in ('placement', 'placementClient', 'before', 'after'):
                for field, value in (('x', 2), ('offZ', 0), ('rotY', 0), ('extendedPlacement', False),
                                     ('ignoreRemoveSandbox', False), ('offX', True)):
                    changed = copy.deepcopy(evidence)
                    row = changed[0][1]
                    snapshot = row[location] if location in ('placement', 'placementClient') else row['preparation']['placedTool'][location]
                    snapshot['pose'][field] = value
                    if location == 'placement': changed[1][1][1]['placement']['pose'][field] = value
                    with self.subTest(kind=kind, location=location, field=field):
                        self.assertTrue(self.verify(changed)['issues'])
            for field, value in (('actions', 1), ('progressIds', [1]), ('pickupIds', [120]), ('returnIds', [120]),
                                 ('sharedPerformCount', 1), ('sharedCompleteCount', 1), ('tailRead', False),
                                 ('tailProgress', False), ('outcomeTrace', [dict(state='started')])):
                changed = copy.deepcopy(evidence)
                changed[0][1][field] = value
                self.assertTrue(self.verify(changed)['issues'], field)
            for change in ('missing-placement', 'extra-snapshot', 'wrong-header', 'allocated', 'wrong-source',
                           'duplicate-world', 'material-changed', 'output', 'different-tool', 'all-on'):
                changed = copy.deepcopy(evidence)
                row, receipt = changed[0][1], changed[1][1][1]
                if change == 'missing-placement': del changed[1][0][1]['placement']
                elif change == 'extra-snapshot': row['placementClient']['renderOffsets'] = {}
                elif change == 'wrong-header': row['preparation']['operationClick']['header'] = False
                elif change == 'allocated': row['preparation']['pendingMembers'][0]['allocated'] = True
                elif change == 'different-tool': row['preparation']['pendingMembers'][0]['id'] = 999
                elif change == 'all-on': row['stock']['all'] = True
                elif change == 'wrong-source':
                    for target in (row, receipt): target['resources'][0].update(sourceCount=1, worldCount=0)
                elif change == 'duplicate-world':
                    for target in (row, receipt): target['resources'][0]['worldCount'] = 2
                elif change == 'material-changed':
                    for target in (row, receipt): target['materialStates'][0]['condition'] = 9
                else:
                    for target in (row, receipt): target.update(consumed=1, outputs=1, outputIds=[5000])
                with self.subTest(kind=kind, change=change):
                    self.assertTrue(self.verify(changed)['issues'])

    def test_neat_waiting_output_bag_cancellation_keeps_preference_without_router_work(self):
        self.selection.update(cases=[craft_ui.OUTPUT_BAG_WAITING_CASE], options={'neat_stock_returns': True})
        for kind in ('sp', 'mp'):
            self.selection['kind'] = kind
            craft_ui.validate(self.selection)
            evidence = self.evidence()
            with self.subTest(kind=kind):
                self.assertEqual([], self.verify(evidence)['issues'])
                for field, value in (('id', 999), ('kind', 'Base.Bag_DuffelBag'), ('worn', False),
                                     ('captureAbsent', False), ('pendingAbsent', False), ('selectionRetained', False)):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['preparation']['outputBag'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                for field, value in (('outputMode', 'inventory'), ('operationClick', {}), ('outputBag', {})):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['preparation'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                for field, value in (('actions', 1), ('pickupIds', [120]), ('tokenCancelled', False)):
                    changed = copy.deepcopy(evidence)
                    changed[0][1][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                changed = copy.deepcopy(evidence)
                for row in (changed[0][1], changed[1][1][1]):
                    row.update(consumed=1, outputs=1)
                self.assertTrue(self.verify(changed)['issues'])

    def test_neat_waiting_fluid_cancellation_proves_exact_untouched_nested_input(self):
        self.selection.update(cases=[craft_ui.FLUID_WAITING_CASE], options={'neat_stock_returns': True})
        for kind in ('sp', 'mp'):
            self.selection['kind'] = kind
            craft_ui.validate(self.selection)
            evidence = self.evidence()
            with self.subTest(kind=kind):
                self.assertEqual([], self.verify(evidence)['issues'])
                # Reject both dishonest agreement and client/authority divergence.
                for field, value in (('id', 999), ('kind', 'Base.Whiskey'), ('bag', 999), ('amount', .4),
                                     ('capacity', 1), ('pureRubbingAlcohol', False), ('sourceCount', 0),
                                     ('rootCount', 1), ('totalCount', 2)):
                    changed = copy.deepcopy(evidence)
                    for target in (changed[0][1]['fluidInput'], changed[1][1][1]['fluidInput']):
                        target[field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                for snapshot in ('before', 'after'):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['preparation']['fluidInput'][snapshot]['amount'] = .4
                    self.assertTrue(self.verify(changed)['issues'], snapshot)
                for field, value in (('nestedFluid', False), ('amount', .2), ('selectedId', 999)):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['preparation']['fluidInput']['recipe'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                changed = copy.deepcopy(evidence)
                changed[0][1]['fluidClient']['bag'] = 999
                self.assertTrue(self.verify(changed)['issues'])
                changed = copy.deepcopy(evidence)
                changed[0][1]['preparation']['operationClick'] = {}
                self.assertTrue(self.verify(changed)['issues'])
                changed = copy.deepcopy(evidence)
                members = changed[0][1]['preparation']['pendingMembers']
                members[:] = [member for member in members if member.get('id') != changed[1][0][1]['fluidInput']['id']]
                self.assertTrue(self.verify(changed)['issues'])
                changed = copy.deepcopy(evidence)
                changed[1][0][1]['fluidInput']['id'] = changed[1][0][1]['toolMeta'][0]['id']
                self.assertTrue(self.verify(changed)['issues'])

    def test_neat_pending_move_keeps_original_members_current_and_native_effects(self):
        self.selection.update(cases=[craft_ui.MOVE_WAITING_CASE], options={'neat_stock_returns': True})
        for kind in ('sp', 'mp'):
            self.selection['kind'] = kind
            craft_ui.validate(self.selection)
            evidence = self.evidence()
            row, prep, receipt = evidence[0][1], evidence[1][0][1], evidence[1][1][1]
            tools = [meta['id'] for meta in prep['toolMeta']]
            prep['activeBook'] = 999
            receipt.update(activeBookId=999, activeRead=True)
            members = [dict(member=index, kind='ISInventoryTransferAction', id=identity,
                            token='group', allocated=False, started=False) for index, identity in enumerate(tools, 1)]
            members.append(dict(member=3, kind='NC_InputTransferWait', token='group', allocated=False, started=False))
            row.update(pickupIds=tools, returnIds=tools, returnsBeforeRead=False, activeBookId=999, activeRead=True,
                       stock=dict(p4Absent=True, progressive=True, direct=False, all=False, returnWorker=True),
                       tailProgress=True, tokenCancelled=False,
                       preparation=dict(groupToken='group', waitToken='group', bodyToken='group', tailToken='reader',
                                        currentToken='current', pendingMembers=members, bodyAbsent=True,
                                        outputMode='inventory', bodyBeforeRead=True, panelCleared=True, currentProgress=True,
                                        pickupTokens=[dict(id=identity, token='group') for identity in sorted(tools)],
                                        moves=[dict(after=after, allowed=True, memberOrder=[1, 2, 3], currentSame=True,
                                                    currentNativeSame=True, currentStarted=True, currentProgress=.1,
                                                    readerPending=True, bodyAbsent=True, unpaid=True, groupToken='group')
                                               for after in (True, False)],
                                        nativeTransfers=[dict(id=identity, pickup=dict(begin=1, finish=1, succeeded=True,
                                                                                      original=True, token='group'),
                                                              putback=dict(begin=1, finish=1, succeeded=True)) for identity in tools]))
            with self.subTest(kind=kind):
                self.assertEqual([], self.verify(evidence)['issues'])
                for field, value in (('waitToken', 'other'), ('bodyToken', 'other'), ('tailToken', 'group'),
                                     ('currentToken', 'reader'), ('bodyBeforeRead', False), ('panelCleared', False),
                                     ('currentProgress', False), ('outputMode', 'ground'), ('pendingMembers', [])):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['preparation'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                for index in (0, 1):
                    for field, value in (('after', index != 0), ('allowed', False),
                                         ('memberOrder', [1, 3, 2]), ('currentSame', False), ('currentNativeSame', False),
                                         ('currentStarted', False), ('currentProgress', 0), ('readerPending', False),
                                         ('bodyAbsent', False), ('unpaid', False), ('groupToken', 'foreign')):
                        changed = copy.deepcopy(evidence)
                        changed[0][1]['preparation']['moves'][index][field] = value
                        self.assertTrue(self.verify(changed)['issues'], (index, field))
                for index in range(len(members)):
                    for field, value in (('member', 99), ('allocated', True), ('started', True), ('token', 'foreign')):
                        changed = copy.deepcopy(evidence)
                        changed[0][1]['preparation']['pendingMembers'][index][field] = value
                        self.assertTrue(self.verify(changed)['issues'], (index, field))
                for direction in ('pickup', 'putback'):
                    for field, value in (('begin', 2), ('finish', 0), ('succeeded', False)):
                        changed = copy.deepcopy(evidence)
                        changed[0][1]['preparation']['nativeTransfers'][0][direction][field] = value
                        self.assertTrue(self.verify(changed)['issues'], (direction, field))
                for field, value in (('activeRead', False), ('activeBookId', prep['book']), ('consumed', 0),
                                     ('outputs', 0), ('tailRead', False), ('toolsReturned', 1)):
                    changed = copy.deepcopy(evidence)
                    changed[0][1][field] = changed[1][1][1][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)

    def test_neat_moved_create_all_requires_every_distinct_native_payment_before_reader(self):
        self.selection.update(options={'neat_stock_returns': True})
        for case in craft_ui.MOVE_BATCH_WAITING_CASES:
            for kind in ('sp', 'mp'):
                with self.subTest(case=case, kind=kind):
                    self.selection.update(cases=[case], kind=kind)
                    craft_ui.validate(self.selection)
                    evidence = self.evidence()
                    row, prep, receipt = evidence[0][1], evidence[1][0][1], evidence[1][1][1]
                    tools = [meta['id'] for meta in prep['toolMeta']]
                    prep['activeBook'] = 999
                    receipt.update(activeBookId=999, activeRead=True)
                    enabled_all = case == craft_ui.MOVE_ALL_WAITING_CASE
                    members = [dict(member=index, kind='ISInventoryTransferAction', id=identity,
                                    token='group', allocated=False, started=False)
                               for index, identity in enumerate(tools, 1)]
                    members.append(dict(member=3, kind='NC_InputTransferWait', token='group', allocated=False, started=False))
                    iterations = [dict(starts=1, performBegin=1, performFinish=1,
                                       completeFinish=1 if kind == 'sp' else 0, succeeded=True,
                                       material=material, kind='Base.TreeBranch2' if enabled_all and index else 'Base.Plank',
                                       inputIds=sorted([material] + tools), token='group', progress=.1, outputId=output)
                                  for index, (material, output) in enumerate(zip(prep['materials'], receipt['outputIds']))]
                    row.update(pickupIds=tools, returnIds=tools, returnsBeforeRead=False, activeBookId=999, activeRead=True,
                               stock=dict(p4Absent=True, progressive=True, direct=False, all=enabled_all, returnWorker=True),
                               tailProgress=True, tokenCancelled=False,
                               preparation=dict(groupToken='group', waitToken='group', bodyToken='group', tailToken='reader',
                                                currentToken='current', pendingMembers=members, bodyAbsent=True,
                                                outputMode='inventory', bodyBeforeRead=True, panelCleared=True, currentProgress=True,
                                                pickupTokens=[dict(id=identity, token='group') for identity in sorted(tools)],
                                                moves=[dict(after=after, allowed=True, memberOrder=[1, 2, 3], currentSame=True,
                                                            currentNativeSame=True, currentStarted=True, currentProgress=.1,
                                                            readerPending=True, bodyAbsent=True, unpaid=True, groupToken='group')
                                                       for after in (True, False)],
                                                nativeTransfers=[dict(id=identity, pickup=dict(begin=1, finish=1, succeeded=True,
                                                                                              original=True, token='group'),
                                                                      putback=dict(begin=1, finish=1, succeeded=True)) for identity in tools],
                                                batch=dict(all=enabled_all, allButtonNative=enabled_all,
                                                           selectedTypeCount=1 if enabled_all else len(iterations),
                                                           compatibleCount=len(iterations), iterations=iterations,
                                                           readerStarts=1, readerFinish=1, readerSucceeded=True, allCraftsBeforeReader=True)))
                    result = self.verify(evidence)
                    self.assertEqual([], result['issues'])
                    if case == craft_ui.MOVE_BATCH_WAITING_CASE:
                        self.assert_scenario_outcome('neat-waiting-batch-move', result)
                    for field, value in (('all', not enabled_all), ('allButtonNative', not enabled_all),
                                         ('selectedTypeCount', 0), ('compatibleCount', 0), ('readerStarts', 2),
                                         ('readerFinish', 0), ('readerSucceeded', False), ('allCraftsBeforeReader', False),
                                         ('iterations', iterations[:1])):
                        changed = copy.deepcopy(evidence)
                        changed[0][1]['preparation']['batch'][field] = value
                        self.assertTrue(self.verify(changed)['issues'], field)
                    for field, value in (('material', iterations[0]['material']), ('outputId', iterations[0]['outputId']),
                                         ('kind', 'Base.Hammer'), ('token', 'reader'), ('starts', 2), ('performBegin', 0),
                                         ('performFinish', 0), ('completeFinish', 0 if kind == 'sp' else 1),
                                         ('succeeded', False), ('progress', 0), ('inputIds', tools)):
                        changed = copy.deepcopy(evidence)
                        changed[0][1]['preparation']['batch']['iterations'][1][field] = value
                        self.assertTrue(self.verify(changed)['issues'], field)

    def test_neat_output_bag_pending_move_keeps_exact_router_and_created_item(self):
        case = craft_ui.MOVE_OUTPUT_BAG_WAITING_CASE
        self.selection.update(cases=[case], options={'neat_stock_returns': True})
        for kind in ('sp', 'mp'):
            self.selection['kind'] = kind
            craft_ui.validate(self.selection)
            evidence = self.evidence()
            row, prep, receipt = evidence[0][1], evidence[1][0][1], evidence[1][1][1]
            tools = [meta['id'] for meta in prep['toolMeta']]
            prep['activeBook'] = 999
            receipt.update(activeBookId=999, activeRead=True)
            unpaid = dict(id=prep['bags'][0], kind='Base.Bag_Schoolbag', worn=True, selectionRetained=True,
                          captureAbsent=True, pendingAbsent=True, outputsAbsent=True)
            members = [dict(member=index, kind='ISInventoryTransferAction', id=identity,
                            token='group', allocated=False, started=False) for index, identity in enumerate(tools, 1)]
            members.append(dict(member=3, kind='NC_InputTransferWait', token='group', allocated=False, started=False))
            row.update(pickupIds=tools, returnIds=tools, returnsBeforeRead=False, activeBookId=999, activeRead=True,
                       stock=dict(p4Absent=True, progressive=True, direct=False, all=False, returnWorker=True),
                       tailProgress=True, tokenCancelled=False,
                       preparation=dict(groupToken='group', waitToken='group', bodyToken='group', tailToken='reader',
                                        currentToken='current', pendingMembers=members, bodyAbsent=True,
                                        outputMode='bag', bodyBeforeRead=True, panelCleared=True, currentProgress=True,
                                        outputBag=copy.deepcopy(unpaid),
                                        pickupTokens=[dict(id=identity, token='group') for identity in sorted(tools)],
                                        moves=[dict(after=after, allowed=True, memberOrder=[1, 2, 3], currentSame=True,
                                                    currentNativeSame=True, currentStarted=True, currentProgress=.1,
                                                    readerPending=True, bodyAbsent=True, unpaid=True, groupToken='group',
                                                    outputBag=copy.deepcopy(unpaid)) for after in (True, False)],
                                        nativeTransfers=[dict(id=identity, pickup=dict(begin=1, finish=1, succeeded=True,
                                                                                      original=True, token='group'),
                                                              putback=dict(begin=1, finish=1, succeeded=True)) for identity in tools]))
            endpoint = dict(id=prep['bags'][0], kind='Base.Bag_Schoolbag', worn=True, sourceToolId=tools[0],
                            outputs=[dict(id=identity, kind='Base.WoodenStick2', sourceCount=1, rootCount=0, totalCount=1)
                                     for identity in receipt['outputIds']])
            receipt['outputBag'] = copy.deepcopy(endpoint)
            row['outputBag'] = copy.deepcopy(endpoint)
            row['outputBagClient'] = dict(routerSourceBound=True, routerUnchanged=True, selectionRetained=True,
                captureAbsent=True, pendingAbsent=True, endpoint=copy.deepcopy(endpoint),
                transfers=[dict(id=identity, begin=1, finish=1, succeeded=True, rootObserved=True,
                                bag=prep['bags'][0], singleton=True) for identity in receipt['outputIds']])
            with self.subTest(kind=kind):
                self.assertEqual([], self.verify(evidence)['issues'])
                for where in ('preparation', 'move-before', 'move-after'):
                    for field, value in (('id', prep['bags'][1]), ('kind', 'Base.Bag_DuffelBag'), ('worn', False),
                                         ('selectionRetained', False), ('captureAbsent', False),
                                         ('pendingAbsent', False), ('outputsAbsent', False)):
                        changed = copy.deepcopy(evidence)
                        proof = changed[0][1]['preparation']
                        target = proof['outputBag'] if where == 'preparation' else proof['moves'][where == 'move-after']['outputBag']
                        target[field] = value
                        self.assertTrue(self.verify(changed)['issues'], (where, field))
                for field, value in (('id', prep['bags'][1]), ('kind', 'Base.Bag_DuffelBag'), ('worn', False),
                                     ('sourceToolId', tools[1]), ('outputs', [])):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['outputBag'][field] = value
                    changed[1][1][1]['outputBag'][field] = value
                    changed[0][1]['outputBagClient']['endpoint'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                for field, value in (('routerSourceBound', False), ('routerUnchanged', False), ('selectionRetained', False),
                                     ('captureAbsent', False), ('pendingAbsent', False)):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['outputBagClient'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                for field, value in (('id', 800), ('begin', 2), ('finish', 0), ('succeeded', False),
                                     ('rootObserved', False), ('bag', prep['bags'][1]), ('singleton', False)):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['outputBagClient']['transfers'][0][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)

    def test_neat_smart_store_and_ground_pending_moves_keep_stock_router_and_exact_world_output(self):
        for case in craft_ui.ROUTED_OUTPUT_WAITING_CASES:
            self.selection.update(cases=[case], options={'neat_stock_returns': True})
            for kind in ('sp', 'mp'):
                self.selection['kind'] = kind
                craft_ui.validate(self.selection)
                evidence = self.evidence()
                row, prep, receipt = evidence[0][1], evidence[1][0][1], evidence[1][1][1]
                tools = [meta['id'] for meta in prep['toolMeta']]
                mode = 'external' if case == craft_ui.MOVE_SMART_OUTPUT_WAITING_CASE else 'ground'
                route = dict(mode=mode, x=100, y=100, z=0, floorBaseline=[700])
                if mode == 'external':
                    route.update(seed=701, source=dict(x=100, y=99, z=0, index=2, slot=0, kind='shelf', id=701))
                prep['outputRouting'] = copy.deepcopy(route)
                prep['activeBook'] = 999
                receipt.update(activeBookId=999, activeRead=True)
                unpaid = dict(mode=mode, selectionRetained=True, captureAbsent=True, pendingAbsent=True,
                              outputsAbsent=True, destinationRetained=True)
                members = [dict(member=index, kind='ISInventoryTransferAction', id=identity,
                                token='group', allocated=False, started=False) for index, identity in enumerate(tools, 1)]
                members.append(dict(member=3, kind='NC_InputTransferWait', token='group', allocated=False, started=False))
                row.update(pickupIds=tools, returnIds=tools, returnsBeforeRead=False, activeBookId=999, activeRead=True,
                           stock=dict(p4Absent=True, progressive=True, direct=False, all=False, returnWorker=True),
                           tailProgress=True, tokenCancelled=False,
                           preparation=dict(groupToken='group', waitToken='group', bodyToken='group', tailToken='reader',
                                            currentToken='current', pendingMembers=members, bodyAbsent=True,
                                            outputMode=mode, bodyBeforeRead=True, panelCleared=True, currentProgress=True,
                                            outputRouting=copy.deepcopy(unpaid),
                                            pickupTokens=[dict(id=identity, token='group') for identity in sorted(tools)],
                                            moves=[dict(after=after, allowed=True, memberOrder=[1, 2, 3], currentSame=True,
                                                        currentNativeSame=True, currentStarted=True, currentProgress=.1,
                                                        readerPending=True, bodyAbsent=True, unpaid=True, groupToken='group',
                                                        outputRouting=copy.deepcopy(unpaid)) for after in (True, False)],
                                            nativeTransfers=[dict(id=identity, pickup=dict(begin=1, finish=1, succeeded=True,
                                                                                          original=True, token='group'),
                                                                  putback=dict(begin=1, finish=1, succeeded=True)) for identity in tools]))
                endpoint = dict(mode=mode, destination=copy.deepcopy(route),
                                outputs=[dict(id=identity, kind='Base.WoodenStick2', rootCount=0,
                                              destinationCount=1, totalCount=1) for identity in receipt['outputIds']])
                receipt['outputRouting'] = copy.deepcopy(endpoint)
                row['outputRouting'] = copy.deepcopy(endpoint)
                row['outputRoutingClient'] = dict(routerSourceBound=True, routerUnchanged=True, selectionRetained=True,
                    captureAbsent=True, pendingAbsent=True, sameTile=True, walkingStarts=0, endpoint=copy.deepcopy(endpoint),
                    transfers=[dict(id=identity, begin=1, finish=1, succeeded=True, rootObserved=True, singleton=True)
                               for identity in receipt['outputIds']])
                with self.subTest(case=case, kind=kind):
                    self.assertEqual([], self.verify(evidence)['issues'])
                    for field, value in (('mode', 'inventory'), ('destinationRetained', False), ('selectionRetained', False),
                                         ('captureAbsent', False), ('pendingAbsent', False), ('outputsAbsent', False)):
                        for target in ('before', 'after', 'preparation'):
                            changed = copy.deepcopy(evidence)
                            proof = changed[0][1]['preparation']
                            (proof if target == 'preparation' else proof['moves'][target == 'after'])['outputRouting'][field] = value
                            self.assertTrue(self.verify(changed)['issues'], (target, field))
                    for field, value in (('routerSourceBound', False), ('routerUnchanged', False), ('selectionRetained', False),
                                         ('captureAbsent', False), ('pendingAbsent', False), ('sameTile', False), ('walkingStarts', 1)):
                        changed = copy.deepcopy(evidence)
                        changed[0][1]['outputRoutingClient'][field] = value
                        self.assertTrue(self.verify(changed)['issues'], field)
                    for field, value in (('id', 800), ('begin', 2), ('finish', 0), ('succeeded', False),
                                         ('rootObserved', False), ('singleton', False)):
                        changed = copy.deepcopy(evidence)
                        changed[0][1]['outputRoutingClient']['transfers'][0][field] = value
                        self.assertTrue(self.verify(changed)['issues'], field)
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['outputRouting']['outputs'][0].update(rootCount=1, destinationCount=0)
                    changed[1][1][1]['outputRouting'] = copy.deepcopy(changed[0][1]['outputRouting'])
                    changed[0][1]['outputRoutingClient']['endpoint'] = copy.deepcopy(changed[0][1]['outputRouting'])
                    self.assertTrue(self.verify(changed)['issues'])
                    changed = copy.deepcopy(evidence)
                    del changed[1][0][1]['outputRouting']['floorBaseline']
                    self.assertTrue(self.verify(changed)['issues'])
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['outputIds'] = changed[1][1][1]['outputIds'] = [700]
                    self.assertTrue(self.verify(changed)['issues'])

    def test_neat_placed_input_pending_move_preserves_world_pose_and_native_return(self):
        case = craft_ui.MOVE_PLACED_WAITING_CASE
        self.selection.update(cases=[case], options={'neat_stock_returns': True})
        for kind in ('sp', 'mp'):
            self.selection['kind'] = kind
            craft_ui.validate(self.selection)
            evidence = self.evidence()
            row, prep, receipt = evidence[0][1], evidence[1][0][1], evidence[1][1][1]
            tools = [meta['id'] for meta in prep['toolMeta']]
            pose = dict(x=1, y=2, z=0, offX=.23, offY=.34, offZ=.12, rotX=23, rotY=17, rotZ=37,
                        extendedPlacement=True, ignoreRemoveSandbox=True)
            prep.update(activeBook=999, placement=dict(id=tools[0], pose=copy.deepcopy(pose)))
            receipt.update(activeBookId=999, activeRead=True,
                           placement=dict(id=tools[0], pose=copy.deepcopy(pose), storedHintCleared=True,
                                          renderOffsets=dict(before=copy.deepcopy(pose), after=copy.deepcopy(pose))))
            receipt['resources'][0] = dict(prep['toolMeta'][0], sourceCount=0, rootCount=0, worldCount=1)
            unpaid = dict(id=tools[0], pose=copy.deepcopy(pose), rootAbsent=True, worldCount=1)
            members = [dict(member=index, kind='ISInventoryTransferAction', id=identity,
                            token='group', allocated=False, started=False) for index, identity in enumerate(tools, 1)]
            members.append(dict(member=3, kind='NC_InputTransferWait', token='group', allocated=False, started=False))
            row.update({key: copy.deepcopy(value) for key, value in receipt.items() if key != 'case'})
            row.update(pickupIds=tools, returnIds=tools, returnsBeforeRead=False,
                       stock=dict(p4Absent=True, progressive=True, direct=False, all=False, returnWorker=True),
                       placementClient=dict(id=tools[0], pose=copy.deepcopy(pose), rootAbsent=True, actionProgress=True,
                                            manual=False, renderOffsets=dict(before=copy.deepcopy(pose), after=copy.deepcopy(pose))),
                       tailProgress=True, tokenCancelled=False,
                       preparation=dict(groupToken='group', waitToken='group', bodyToken='group', tailToken='reader',
                                        currentToken='current', pendingMembers=members, bodyAbsent=True,
                                        outputMode='inventory', bodyBeforeRead=True, panelCleared=True, currentProgress=True,
                                        placedTool=dict(before=copy.deepcopy(unpaid), position=dict(sameTile=True, walkingStarts=0)),
                                        pickupTokens=[dict(id=identity, token='group') for identity in sorted(tools)],
                                        moves=[dict(after=after, allowed=True, memberOrder=[1, 2, 3], currentSame=True,
                                                    currentNativeSame=True, currentStarted=True, currentProgress=.1,
                                                    readerPending=True, bodyAbsent=True, unpaid=True, groupToken='group',
                                                    placedTool=copy.deepcopy(unpaid)) for after in (True, False)],
                                        nativeTransfers=[dict(id=identity, pickup=dict(begin=1, finish=1, succeeded=True,
                                                                                      original=True, token='group'),
                                                              putback=dict(begin=1, finish=1, succeeded=True)) for identity in tools]))
            with self.subTest(kind=kind):
                self.assertEqual([], self.verify(evidence)['issues'])
                for where in ('preparation', 'move-before', 'move-after'):
                    for field, value in (('id', tools[1]), ('rootAbsent', False), ('worldCount', 0)):
                        changed = copy.deepcopy(evidence)
                        proof = changed[0][1]['preparation']
                        target = proof['placedTool']['before'] if where == 'preparation' else proof['moves'][where == 'move-after']['placedTool']
                        target[field] = value
                        self.assertTrue(self.verify(changed)['issues'], (where, field))
                    for field in pose:
                        changed = copy.deepcopy(evidence)
                        proof = changed[0][1]['preparation']
                        target = proof['placedTool']['before'] if where == 'preparation' else proof['moves'][where == 'move-after']['placedTool']
                        target['pose'][field] = False if type(pose[field]) is bool else pose[field] + 1
                        self.assertTrue(self.verify(changed)['issues'], (where, field))
                for field, value in (('sameTile', False), ('walkingStarts', 1)):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['preparation']['placedTool']['position'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                for role in ('placement', 'placementClient'):
                    changed = copy.deepcopy(evidence)
                    changed[0][1][role]['pose']['rotX'] = 0
                    if role == 'placement':
                        changed[1][1][1][role]['pose']['rotX'] = 0
                    self.assertTrue(self.verify(changed)['issues'], role)
                for field, value in (('begin', 2), ('finish', 0), ('succeeded', False)):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['preparation']['nativeTransfers'][0]['putback'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)

    def test_neat_fluid_pending_move_keeps_native_debit_and_unpaid_drag(self):
        self.selection.update(cases=[craft_ui.MOVE_FLUID_WAITING_CASE], options={'neat_stock_returns': True})
        for kind in ('sp', 'mp'):
            self.selection['kind'] = kind
            craft_ui.validate(self.selection)
            evidence = self.evidence()
            row, prep, receipt = evidence[0][1], evidence[1][0][1], evidence[1][1][1]
            tools = [meta['id'] for meta in prep['toolMeta']]
            prep['fluidInput'] = dict(id=777, kind='Base.Disinfectant', bag=prep['bags'][0], amount=.5, capacity=.5, pureRubbingAlcohol=True)
            before = dict(prep['fluidInput'], sourceCount=1, rootCount=0, totalCount=1)
            receipt['fluidInput'] = dict(before, amount=.4000000059604645)
            row['fluidClient'] = copy.deepcopy(receipt['fluidInput'])
            row['fluidInput'] = copy.deepcopy(receipt['fluidInput'])
            inputs = tools + [777]
            prep['activeBook'] = 999
            receipt.update(activeBookId=999, activeRead=True)
            members = [dict(member=index, kind='ISInventoryTransferAction', id=identity,
                            token='group', allocated=False, started=False) for index, identity in enumerate(inputs, 1)]
            members.append(dict(member=4, kind='NC_InputTransferWait', token='group', allocated=False, started=False))
            row.update(pickupIds=tools, returnIds=tools, returnsBeforeRead=False, activeBookId=999, activeRead=True,
                       stock=dict(p4Absent=True, progressive=True, direct=False, all=False, returnWorker=True),
                       tailProgress=True, tokenCancelled=False,
                       preparation=dict(groupToken='group', waitToken='group', bodyToken='group', tailToken='reader',
                                        currentToken='current', pendingMembers=members, bodyAbsent=True,
                                        outputMode='inventory', bodyBeforeRead=True, panelCleared=True, currentProgress=True,
                                        pickupTokens=[dict(id=identity, token='group') for identity in sorted(inputs)],
                                        moves=[dict(after=after, allowed=True, memberOrder=[1, 2, 3, 4], currentSame=True,
                                                    currentNativeSame=True, currentStarted=True, currentProgress=.1,
                                                    readerPending=True, bodyAbsent=True, unpaid=True, groupToken='group')
                                               for after in (True, False)],
                                        nativeTransfers=[dict(id=identity, pickup=dict(begin=1, finish=1, succeeded=True,
                                                                                      original=True, token='group'),
                                                              putback=dict(begin=1, finish=1, succeeded=True)) for identity in inputs]))
            row['preparation']['fluidInput'] = dict(before=before, recipe=dict(nestedFluid=True, selectedId=777, amount=.10000000149011612))
            for move in row['preparation']['moves']:
                move['fluidInput'] = copy.deepcopy(before)
            with self.subTest(kind=kind):
                self.assertEqual([], self.verify(evidence)['issues'])
                for field, value in (('waitToken', 'other'), ('bodyToken', 'other'), ('tailToken', 'group'),
                                     ('currentToken', 'reader'), ('bodyBeforeRead', False), ('panelCleared', False),
                                     ('currentProgress', False), ('outputMode', 'ground'), ('pendingMembers', [])):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['preparation'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                for index in (0, 1):
                    for field, value in (('after', index != 0), ('allowed', False),
                                         ('memberOrder', [1, 3, 2]), ('currentSame', False), ('currentNativeSame', False),
                                         ('currentStarted', False), ('currentProgress', 0), ('readerPending', False),
                                         ('bodyAbsent', False), ('unpaid', False), ('groupToken', 'foreign')):
                        changed = copy.deepcopy(evidence)
                        changed[0][1]['preparation']['moves'][index][field] = value
                        self.assertTrue(self.verify(changed)['issues'], (index, field))
                for index in range(len(members)):
                    for field, value in (('member', 99), ('allocated', True), ('started', True), ('token', 'foreign')):
                        changed = copy.deepcopy(evidence)
                        changed[0][1]['preparation']['pendingMembers'][index][field] = value
                        self.assertTrue(self.verify(changed)['issues'], (index, field))
                for direction in ('pickup', 'putback'):
                    for field, value in (('begin', 2), ('finish', 0), ('succeeded', False)):
                        changed = copy.deepcopy(evidence)
                        changed[0][1]['preparation']['nativeTransfers'][0][direction][field] = value
                        self.assertTrue(self.verify(changed)['issues'], (direction, field))
                for field, value in (('activeRead', False), ('activeBookId', prep['book']), ('consumed', 0),
                                     ('outputs', 0), ('tailRead', False), ('toolsReturned', 1)):
                    changed = copy.deepcopy(evidence)
                    changed[0][1][field] = changed[1][1][1][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)

                for field, value in (('id', 888), ('kind', 'Base.Whiskey'), ('bag', 888), ('amount', .5), ('capacity', 1), ('pureRubbingAlcohol', False), ('sourceCount', 0), ('rootCount', 1), ('totalCount', 2)):
                    changed = copy.deepcopy(evidence)
                    for target in (changed[0][1]['fluidInput'], changed[1][1][1]['fluidInput']):
                        target[field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                for index in (0, 1):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['preparation']['moves'][index]['fluidInput']['amount'] = .4
                    self.assertTrue(self.verify(changed)['issues'])
                for direction in ('pickup', 'putback'):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['preparation']['nativeTransfers'][-1][direction]['finish'] = 0
                    self.assertTrue(self.verify(changed)['issues'])
                changed = copy.deepcopy(evidence)
                changed[0][1]['fluidClient']['amount'] = .5
                self.assertTrue(self.verify(changed)['issues'])
                changed = copy.deepcopy(evidence)
                changed[0][1]['preparation']['fluidInput']['recipe']['amount'] = .2
                self.assertTrue(self.verify(changed)['issues'])

    def reading_evidence(self, kind):
        evidence = self.evidence()
        row, prep, receipt = evidence[0][1], evidence[1][0][1], evidence[1][1][1]
        prep['reading'] = dict(initialPages=188, total=200)
        receipt.update(bookPages=200, characterPages=200)
        tools = [meta['id'] for meta in prep['toolMeta']]
        members = [dict(member=index, kind='ISInventoryTransferAction', id=identity,
                        token='group', allocated=False, started=False) for index, identity in enumerate(tools, 1)]
        members.append(dict(member=3, kind='NC_InputTransferWait', token='group', allocated=False, started=False))
        original = dict(starts=1, stopRequested=True, nativeRemoved=True, performBegin=0, performFinish=0, succeeded=True)
        resumed = dict(starts=1, performBegin=1, performFinish=1, succeeded=True,
                       nativeProgress=True, sameBook=True, sameToken=True, bodyCompleted=True,
                       startPage=196, pages=196, characterPages=196 if kind == 'sp' else 188)
        if kind == 'mp':
            original['outcome'], resumed['outcome'] = 'canceled', 'completed'
            for index, record in enumerate((original, resumed), 1):
                record['ack'] = dict(kind='ISReadABook', transaction=index,
                                     token=f'12345678-1234-1234-1234-{index:012x}', started=True)
        row.update(pickupIds=tools, returnIds=tools, returnsBeforeRead=False, bookPages=200, characterPages=200,
                   stock=dict(p4Absent=True, progressive=True, direct=False, all=False, returnWorker=True),
                   tailProgress=True, tokenCancelled=False,
                   preparation=dict(groupToken='group', waitToken='group', bodyToken='group', tailToken='reader',
                                    pendingMembers=members, bodyAbsent=True, outputMode='inventory',
                                    bodyBeforeRead=True, panelCleared=True,
                                    move=dict(after=False, allowed=True, originalCurrent=True, bodyAbsent=True, unpaid=True),
                                    pickupTokens=[dict(id=identity, token='group') for identity in sorted(tools)],
                                    nativeTransfers=[dict(id=identity, pickup=dict(begin=1, finish=1, succeeded=True,
                                                                                  original=True, token='group'),
                                                          putback=dict(begin=1, finish=1, succeeded=True)) for identity in tools],
                                    reading=dict(memberStarts=[1, 2, 3], original=original, resumed=resumed,
                                                 checkpoint=dict(id=prep['book'], fullType='Base.BookCarpentry1',
                                                                 stage='before-stop', pages=196, total=200,
                                                                 characterPages=196 if kind == 'sp' else 188,
                                                                 delta=.981, policyObserved=True))))
        return evidence

    def test_neat_shelf_volume_requires_native_order_exact_effect_and_original_return(self):
        case = craft_ui.VOLUME_READING_CASE
        for kind in ('sp', 'mp'):
            self.selection.update(cases=[case], kind=kind, options={'neat_stock_returns': True})
            craft_ui.validate(self.selection)
            evidence = self.reading_evidence(kind)
            row, prep, receipt = evidence[0][1], evidence[1][0][1], evidence[1][1][1]
            prep['shelf'] = dict(x=1, y=2, z=0, index=4, tail=999, variant='normal')
            prep['volume'] = dict(x=0, y=3, z=0, index=5, initial=.5, target=.25)
            row['preparation']['move']['after'] = kind == 'mp'
            reading = row['preparation']['reading']
            reading['shelf'] = dict(producer='ISInventoryPaneContextMenu.onLiteratureItems/readItem', sourceBound=True,
                                    pickup=dict(begin=1, finish=1, succeeded=True), putback=dict(begin=1, finish=1, succeeded=True),
                                    returnOriginalAtMove=True, returnOriginalAtResume=True, canonicalRootBeforeMove=True,
                                    returnOriginalAtAdmission=True, returnAfterRead=True, intervention=False,
                                    independentStarts=1, independentAfterRead=True, debtAbsent=True, borrowingObserved=True,
                                    readerCancelled=False, returnRetired=True)
            reading['volume'] = dict(producer='RWMVolume.onVolumeChange', sourceBound=True, nativeDuration=30,
                                    pendingAtMove=True, sameAction=True, sameToken=True, starts=1, performBegin=1, performFinish=1,
                                    succeeded=True, producerUnchanged=True, observedVolume=.25, powered=True,
                                    order=['approach', 'volume', 'craft', 'reader', 'return', 'tail'] if kind == 'mp'
                                    else ['craft', 'reader', 'return', 'approach', 'volume', 'tail'],
                                    sameTile=True, walkingStarts=0,
                                    approach=dict(sourceBound=True, pendingAtMove=True, originalIndex=3, volumeIndex=4,
                                                  starts=1, sameAction=True, sameToken=True))
            result = dict(bookCount=1, bookContainer='world', sourcePresent=True, independentBookId=999,
                          independentRead=True, intervention=False)
            row['shelfResult'], receipt['shelfResult'] = copy.deepcopy(result), copy.deepcopy(result)
            row['volumeResult'], receipt['volumeResult'] = dict(volume=.25, powered=True), dict(volume=.25, powered=True)
            with self.subTest(kind=kind):
                self.assertEqual([], self.verify(evidence)['issues'])
                for field, value in (('starts', 2), ('performBegin', 0), ('performFinish', 0), ('succeeded', False),
                                     ('sourceBound', False), ('sameAction', False), ('sameToken', False), ('pendingAtMove', False),
                                     ('producerUnchanged', False), ('observedVolume', .5), ('powered', False),
                                     ('sameTile', False), ('walkingStarts', 1),
                                     ('order', ['craft', 'volume', 'reader', 'return', 'tail'])):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['preparation']['reading']['volume'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                for field, value in (('sourceBound', False), ('pendingAtMove', False), ('originalIndex', 4), ('volumeIndex', 3),
                                     ('starts', 2), ('sameAction', False), ('sameToken', False)):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['preparation']['reading']['volume']['approach'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                for field, value in (('volume', .5), ('powered', False)):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['volumeResult'][field] = changed[1][1][1]['volumeResult'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                for field in ('returnOriginalAtMove', 'returnOriginalAtResume', 'returnOriginalAtAdmission', 'returnAfterRead'):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['preparation']['reading']['shelf'][field] = False
                    self.assertTrue(self.verify(changed)['issues'], field)
                changed = copy.deepcopy(evidence)
                changed[0][1]['preparation']['nativeTransfers'][0]['putback']['finish'] = 0
                self.assertTrue(self.verify(changed)['issues'], 'stock tool PutBack missing')
                changed = copy.deepcopy(evidence)
                changed[1][1][1]['volumeResult']['volume'] = .5
                self.assertTrue(self.verify(changed)['issues'], 'authority volume mismatch')

    def test_neat_shelf_reading_requires_original_native_return_and_late_authority_refusal(self):
        for case in craft_ui.SHELF_READING_CASES:
            for kind in ('sp', 'mp'):
                self.selection.update(cases=[case], kind=kind, options={'neat_stock_returns': True})
                craft_ui.validate(self.selection)
                evidence = self.reading_evidence(kind)
                row, prep, receipt = evidence[0][1], evidence[1][0][1], evidence[1][1][1]
                variant = 'full' if case.endswith('-full') else 'unavailable' if case.endswith('-unavailable') else 'normal'
                normal = variant == 'normal'
                prep['shelf'] = dict(x=1, y=2, z=0, index=4, tail=999, variant=variant)
                proof = dict(producer='ISInventoryPaneContextMenu.onLiteratureItems/readItem', sourceBound=True,
                             pickup=dict(begin=1, finish=1, succeeded=True),
                             putback=dict(begin=int(normal), finish=int(normal), succeeded=True),
                             returnOriginalAtMove=True, returnOriginalAtResume=True, canonicalRootBeforeMove=True,
                             independentStarts=1, independentAfterRead=True, debtAbsent=True, borrowingObserved=True,
                             readerCancelled=False, returnRetired=True)
                if normal:
                    proof.update(returnOriginalAtAdmission=True, returnAfterRead=True, intervention=False)
                else:
                    proof.update(returnOriginalAtAdmission=variant!='unavailable', returnAfterRead=variant!='unavailable',
                                 blocked=dict(id=1, itemId=prep['book'], itemType='Base.BookCarpentry1', title='Book',
                                              reason='pre-admission' if variant=='unavailable' else 'server' if kind=='mp' else 'admission',
                                              state='blocked'),
                                 keep=dict(source='ActionQueuePanel.KeepReturn', visible=True, tailCompletedBeforeKeep=True,
                                           activeDebtBefore=True, activeDebtAfter=False, pressCaptured=True, cleared=True, bookRetained=True,
                                           returnNativeAllocated=variant!='unavailable', returnAdmissionObserved=variant!='unavailable', transaction=0),
                                 interventionObserved=True, interventionWhileReading=True,
                                 intervention=dict(variant=variant, bookRoot=True, pages=197, sourcePresent=variant != 'unavailable',
                                                   roomBefore=True, roomAfter=False, authority=True))
                result = dict(bookCount=1, bookContainer='world' if normal else 'root', sourcePresent=variant != 'unavailable',
                              independentBookId=999, independentRead=True, intervention=proof['intervention'])
                row['preparation']['reading']['shelf'] = proof
                if normal and kind == 'mp': row['preparation']['move']['after'] = True
                row['shelfResult'] = copy.deepcopy(result)
                receipt['shelfResult'] = copy.deepcopy(result)
                with self.subTest(case=case, kind=kind):
                    self.assertEqual([], self.verify(evidence)['issues'])
                    for field, value in (('returnOriginalAtMove', False), ('returnOriginalAtResume', False), ('canonicalRootBeforeMove', False),
                                         ('independentStarts', 2), ('independentAfterRead', False), ('debtAbsent', False),
                                         ('borrowingObserved', False), ('readerCancelled', True), ('returnRetired', False)):
                        changed = copy.deepcopy(evidence)
                        changed[0][1]['preparation']['reading']['shelf'][field] = value
                        self.assertTrue(self.verify(changed)['issues'], field)
                    for direction in ('pickup', 'putback'):
                        changed = copy.deepcopy(evidence)
                        changed[0][1]['preparation']['reading']['shelf'][direction]['finish'] += 1
                        self.assertTrue(self.verify(changed)['issues'], direction)
                    for field, value in (('bookCount', 2), ('bookContainer', 'other'), ('independentRead', False),
                                         ('sourcePresent', variant == 'unavailable')):
                        changed = copy.deepcopy(evidence)
                        changed[0][1]['shelfResult'][field] = changed[1][1][1]['shelfResult'][field] = value
                        self.assertTrue(self.verify(changed)['issues'], field)
                    if variant == 'full':
                        changed = copy.deepcopy(evidence)
                        failed = changed[0][1]['preparation']['reading']['shelf']
                        failed['blocked']['reason'] = 'admission' if kind == 'mp' else 'unmoved'
                        if kind == 'sp':
                            failed['putback'].update(begin=1, finish=1)
                        self.assertEqual([], self.verify(changed)['issues'])
                    if not normal:
                        for field, value in (('activeDebtBefore', False), ('activeDebtAfter', True), ('pressCaptured', False),
                                             ('bookRetained', False), ('returnNativeAllocated', variant=='unavailable'), ('transaction', 1)):
                            changed = copy.deepcopy(evidence)
                            changed[0][1]['preparation']['reading']['shelf']['keep'][field] = value
                            self.assertTrue(self.verify(changed)['issues'], field)
                        for field, value in (('pages', 188), ('pages', 200), ('roomAfter', True), ('bookRoot', False), ('authority', False)):
                            changed = copy.deepcopy(evidence)
                            changed[0][1]['preparation']['reading']['shelf']['intervention'][field] = value
                            self.assertTrue(self.verify(changed)['issues'], field)

    def test_neat_worn_bag_reading_preserves_original_source_and_native_return_in_both_gestures(self):
        case = craft_ui.WORN_BAG_READING_CASE
        for kind in ('sp', 'mp'):
            self.selection.update(cases=[case], kind=kind, options={'neat_stock_returns': True})
            craft_ui.validate(self.selection)
            evidence = self.reading_evidence(kind)
            row, prep, receipt = evidence[0][1], evidence[1][0][1], evidence[1][1][1]
            bag = prep['bags'][0]
            prep['shelf'] = dict(bag=bag, location='base:back', tail=999, variant='normal')
            proof = dict(producer='ISInventoryPaneContextMenu.onLiteratureItems/readItem', sourceBound=True,
                         pickup=dict(begin=1, finish=1, succeeded=True), putback=dict(begin=1, finish=1, succeeded=True),
                         returnOriginalAtMove=True, returnOriginalAtResume=True, canonicalRootBeforeMove=True,
                         returnOriginalAtAdmission=True, returnAfterRead=True, independentStarts=1, independentAfterRead=True,
                         debtAbsent=True, borrowingObserved=True, readerCancelled=False, returnRetired=True, intervention=False,
                         bagSource=dict(id=bag, location='base:back', wornAtStart=True, wornAtMove=True,
                                        wornAtResume=True, wornAtReturn=True))
            row['preparation']['reading']['shelf'] = proof
            row['preparation']['move']['after'] = kind == 'mp'
            result = dict(bookCount=1, bookContainer='bag', sourcePresent=True, sourceBagId=bag, sourceWorn=True,
                          sourceCount=1, rootCount=0, independentBookId=999, independentRead=True, intervention=False)
            row['shelfResult'], receipt['shelfResult'] = copy.deepcopy(result), copy.deepcopy(result)
            proof['clientEndpoint'] = {key: result[key] for key in ('bookCount', 'sourceBagId', 'sourceWorn', 'sourceCount', 'rootCount')}
            with self.subTest(kind=kind):
                self.assertEqual([], self.verify(evidence)['issues'])
                for field, value in (('bag', prep['bags'][1]), ('location', ''), ('tail', prep['book']), ('variant', 'full')):
                    changed = copy.deepcopy(evidence)
                    changed[1][0][1]['shelf'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                for field, value in (('id', prep['bags'][1]), ('location', 'other'), ('wornAtStart', False),
                                     ('wornAtMove', False), ('wornAtResume', False), ('wornAtReturn', False)):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['preparation']['reading']['shelf']['bagSource'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                for field, value in (('bookContainer', 'root'), ('bookCount', 2), ('sourcePresent', False),
                                     ('sourceBagId', prep['bags'][1]), ('sourceWorn', False), ('sourceCount', 0),
                                     ('rootCount', 1), ('independentBookId', prep['book']), ('independentRead', False)):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['shelfResult'][field] = changed[1][1][1]['shelfResult'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                changed = copy.deepcopy(evidence)
                changed[1][1][1]['shelfResult']['sourceWorn'] = False
                self.assertTrue(self.verify(changed)['issues'], 'client/authority disagreement')
                changed = copy.deepcopy(evidence)
                changed[0][1]['preparation']['reading']['shelf']['clientEndpoint']['rootCount'] = 1
                self.assertTrue(self.verify(changed)['issues'], 'client book did not return')
                for direction in ('pickup', 'putback'):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['preparation']['reading']['shelf'][direction]['finish'] = 2
                    self.assertTrue(self.verify(changed)['issues'], direction)
                for field in ('returnOriginalAtMove', 'returnOriginalAtResume', 'returnOriginalAtAdmission',
                              'returnAfterRead', 'independentAfterRead', 'debtAbsent'):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['preparation']['reading']['shelf'][field] = False
                    self.assertTrue(self.verify(changed)['issues'], field)
                changed = copy.deepcopy(evidence)
                changed[0][1]['preparation']['reading']['resumed']['startPage'] = 188
                self.assertTrue(self.verify(changed)['issues'], 'paid pages lost')
                changed = copy.deepcopy(evidence)
                changed[0][1]['preparation']['move']['after'] = kind != 'mp'
                self.assertTrue(self.verify(changed)['issues'], 'wrong gesture')
                changed = copy.deepcopy(evidence)
                changed[0][1]['resources'][0]['sourceCount'] = changed[1][1][1]['resources'][0]['sourceCount'] = 0
                changed[0][1]['resources'][0]['rootCount'] = changed[1][1][1]['resources'][0]['rootCount'] = 1
                self.assertTrue(self.verify(changed)['issues'], 'tool left in root')

    def test_neat_nested_bag_reading_preserves_exact_inner_outer_and_native_return_in_both_gestures(self):
        case = craft_ui.NESTED_BAG_READING_CASE
        for kind in ('sp', 'mp'):
            self.selection.update(cases=[case], kind=kind, options={'neat_stock_returns': True})
            craft_ui.validate(self.selection)
            evidence = self.reading_evidence(kind)
            row, prep, receipt = evidence[0][1], evidence[1][0][1], evidence[1][1][1]
            outer = prep['bags'][0]
            bag = 998
            prep['shelf'] = dict(bag=bag, outerBag=outer, location='base:back', tail=999, variant='normal')
            proof = dict(producer='ISInventoryPaneContextMenu.onLiteratureItems/readItem', sourceBound=True,
                         pickup=dict(begin=1, finish=1, succeeded=True), putback=dict(begin=1, finish=1, succeeded=True),
                         returnOriginalAtMove=True, returnOriginalAtResume=True, canonicalRootBeforeMove=True,
                         returnOriginalAtAdmission=True, returnAfterRead=True, independentStarts=1, independentAfterRead=True,
                         debtAbsent=True, borrowingObserved=True, readerCancelled=False, returnRetired=True, intervention=False,
                         bagSource=dict(id=bag, outerId=outer, location='base:back', wornAtStart=True, wornAtMove=True,
                                        wornAtResume=True, wornAtReturn=True))
            row['preparation']['reading']['shelf'] = proof
            row['preparation']['move']['after'] = kind == 'mp'
            result = dict(bookCount=1, bookContainer='bag', sourcePresent=True, sourceBagId=bag, sourceWorn=True,
                          sourceCount=1, rootCount=0, outerBagId=outer, sourceNested=True, independentBookId=999, independentRead=True, intervention=False)
            row['shelfResult'], receipt['shelfResult'] = copy.deepcopy(result), copy.deepcopy(result)
            proof['clientEndpoint'] = {key: result[key] for key in ('bookCount', 'sourceBagId', 'sourceWorn', 'sourceCount', 'rootCount', 'outerBagId', 'sourceNested')}
            with self.subTest(kind=kind):
                self.assertEqual([], self.verify(evidence)['issues'])
                for field, value in (('bag', prep['bags'][1]), ('outerBag', prep['bags'][1]), ('bag', prep['book']), ('location', ''), ('tail', prep['book']), ('variant', 'full')):
                    changed = copy.deepcopy(evidence)
                    changed[1][0][1]['shelf'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                for field, value in (('id', prep['bags'][1]), ('outerId', prep['bags'][1]), ('location', 'other'), ('wornAtStart', False),
                                     ('wornAtMove', False), ('wornAtResume', False), ('wornAtReturn', False)):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['preparation']['reading']['shelf']['bagSource'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                for field, value in (('bookContainer', 'root'), ('outerBagId', prep['bags'][1]), ('sourceNested', False), ('bookCount', 2), ('sourcePresent', False),
                                     ('sourceBagId', prep['bags'][1]), ('sourceWorn', False), ('sourceCount', 0),
                                     ('rootCount', 1), ('independentBookId', prep['book']), ('independentRead', False)):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['shelfResult'][field] = changed[1][1][1]['shelfResult'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                changed = copy.deepcopy(evidence)
                changed[1][1][1]['shelfResult']['sourceWorn'] = False
                self.assertTrue(self.verify(changed)['issues'], 'client/authority disagreement')
                changed = copy.deepcopy(evidence)
                changed[0][1]['preparation']['reading']['shelf']['clientEndpoint']['rootCount'] = 1
                self.assertTrue(self.verify(changed)['issues'], 'client book did not return')
                for direction in ('pickup', 'putback'):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['preparation']['reading']['shelf'][direction]['finish'] = 2
                    self.assertTrue(self.verify(changed)['issues'], direction)
                for field in ('returnOriginalAtMove', 'returnOriginalAtResume', 'returnOriginalAtAdmission',
                              'returnAfterRead', 'independentAfterRead', 'debtAbsent'):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['preparation']['reading']['shelf'][field] = False
                    self.assertTrue(self.verify(changed)['issues'], field)
                changed = copy.deepcopy(evidence)
                changed[0][1]['preparation']['reading']['resumed']['startPage'] = 188
                self.assertTrue(self.verify(changed)['issues'], 'paid pages lost')
                changed = copy.deepcopy(evidence)
                changed[0][1]['preparation']['move']['after'] = kind != 'mp'
                self.assertTrue(self.verify(changed)['issues'], 'wrong gesture')
                changed = copy.deepcopy(evidence)
                changed[0][1]['resources'][0]['sourceCount'] = changed[1][1][1]['resources'][0]['sourceCount'] = 0
                changed[0][1]['resources'][0]['rootCount'] = changed[1][1][1]['resources'][0]['rootCount'] = 1
                self.assertTrue(self.verify(changed)['issues'], 'tool left in root')

    def test_neat_floor_reading_preserves_original_command_once_only_placement_and_pose(self):
        case = craft_ui.FLOOR_READING_CASE
        for kind in ('sp', 'mp'):
            self.selection.update(cases=[case], kind=kind, options={'neat_stock_returns': True})
            craft_ui.validate(self.selection)
            evidence = self.reading_evidence(kind)
            row, prep, receipt = evidence[0][1], evidence[1][0][1], evidence[1][1][1]
            pose = dict(x=100, y=200, z=0, offX=.23, offY=.34, offZ=0,
                        rx=23, ry=17, rz=37, extended=True, persistent=False)
            prep['shelf'] = dict(floor=True, x=100, y=200, z=0, book=prep['book'], tail=999,
                                 variant='normal', pose=pose)
            endpoint = dict(bookId=prep['book'], worldCount=1, rootCount=0, pose=pose, sameSquare=True)
            floor_return = dict(commandStarts=1, placementStarts=1, sameToken=True, afterRead=True,
                                nativeOriginUnchanged=True, originSame=True, sameSquare=True)
            proof = dict(producer='ISInventoryPaneContextMenu.onLiteratureItems/readItem', sourceBound=True,
                         pickup=dict(begin=1, finish=1, succeeded=True), putback=dict(begin=1, finish=1, succeeded=True),
                         returnOriginalAtMove=True, returnOriginalAtResume=True, canonicalRootBeforeMove=True,
                         returnOriginalAtAdmission=True, returnAfterRead=True, independentStarts=1, independentAfterRead=True,
                         debtAbsent=True, readerCancelled=False, returnRetired=True, intervention=False,
                         floorReturn=floor_return, clientEndpoint=copy.deepcopy(endpoint))
            row['preparation']['reading']['shelf'] = proof
            row['preparation']['move']['after'] = kind == 'mp'
            result = dict(bookCount=1, bookContainer='world', sourcePresent=True, independentBookId=999,
                          independentRead=True, intervention=False, floorEndpoint=copy.deepcopy(endpoint))
            row['shelfResult'], receipt['shelfResult'] = copy.deepcopy(result), copy.deepcopy(result)
            with self.subTest(kind=kind):
                self.assertEqual([], self.verify(evidence)['issues'])
                for field, value in (('floor', False), ('book', 999), ('variant', 'full'), ('x', 101)):
                    changed = copy.deepcopy(evidence)
                    changed[1][0][1]['shelf'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                for field, value in (('commandStarts', 2), ('placementStarts', 2), ('sameToken', False),
                                     ('afterRead', False), ('nativeOriginUnchanged', False), ('originSame', False),
                                     ('sameSquare', False)):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['preparation']['reading']['shelf']['floorReturn'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                for field, value in (('bookId', 999), ('worldCount', 0), ('rootCount', 1), ('sameSquare', False),
                                     ('pose', dict(pose, offX=.5)), ('pose', dict(pose, rx=0))):
                    for target in ('client', 'authority'):
                        changed = copy.deepcopy(evidence)
                        if target == 'client':
                            changed[0][1]['preparation']['reading']['shelf']['clientEndpoint'][field] = value
                        else:
                            changed[0][1]['shelfResult']['floorEndpoint'][field] = value
                            changed[1][1][1]['shelfResult']['floorEndpoint'][field] = value
                        self.assertTrue(self.verify(changed)['issues'], (field, target))
                changed = copy.deepcopy(evidence)
                changed[0][1]['preparation']['reading']['shelf']['putback']['finish'] = 2
                self.assertTrue(self.verify(changed)['issues'], 'native placement replay')
                changed = copy.deepcopy(evidence)
                changed[0][1]['preparation']['reading']['resumed']['startPage'] = 188
                self.assertTrue(self.verify(changed)['issues'], 'paid pages lost')

    def test_neat_promotion_requires_paid_checkpoint_fresh_resume_and_exact_native_effects(self):
        self.selection.update(cases=[craft_ui.BEFORE_READING_CASE], options={'neat_stock_returns': True})
        for kind in ('sp', 'mp'):
            self.selection['kind'] = kind
            craft_ui.validate(self.selection)
            evidence = self.reading_evidence(kind)
            prep = evidence[1][0][1]
            with self.subTest(kind=kind):
                self.assertEqual([], self.verify(evidence)['issues'])
                for field, value in (('waitToken', 'foreign'), ('bodyToken', 'foreign'), ('tailToken', 'group'),
                                     ('bodyBeforeRead', False), ('panelCleared', False), ('pendingMembers', [])):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['preparation'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                for field, value in (('after', True), ('allowed', False), ('originalCurrent', False), ('unpaid', False)):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['preparation']['move'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                for field, value in (('pages', 188), ('pages', 200), ('characterPages', 187), ('delta', .94),
                                     ('delta', 1), ('id', 999), ('policyObserved', False), ('stage', 'after-stop')):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['preparation']['reading']['checkpoint'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], (field, value))
                for side, field, value in [('original', 'starts', 2), ('original', 'performBegin', 1),
                                          ('original', 'stopRequested', False), ('original', 'nativeRemoved', False),
                                          ('resumed', 'starts', 2),
                                          ('resumed', 'startPage', 195), ('resumed', 'pages', 195),
                                          ('resumed', 'characterPages', 187), ('resumed', 'sameBook', False),
                                          ('resumed', 'sameToken', False), ('resumed', 'nativeProgress', False),
                                          ('resumed', 'bodyCompleted', False), ('resumed', 'performFinish', 2)]:
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['preparation']['reading'][side][field] = value
                    self.assertTrue(self.verify(changed)['issues'], (side, field))
                if kind == 'mp':
                    for side, value in (('original', 'completed'), ('resumed', 'canceled')):
                        changed = copy.deepcopy(evidence)
                        changed[0][1]['preparation']['reading'][side]['outcome'] = value
                        self.assertTrue(self.verify(changed)['issues'], side)
                    for side in ('original', 'resumed'):
                        for field, value in (('started', False), ('kind', 'ISHandcraftAction'), ('transaction', 0), ('token', 'fake')):
                            changed = copy.deepcopy(evidence)
                            changed[0][1]['preparation']['reading'][side]['ack'][field] = value
                            self.assertTrue(self.verify(changed)['issues'], (side, field))
                    changed = copy.deepcopy(evidence)
                    reading = changed[0][1]['preparation']['reading']
                    reading['resumed']['ack'] = copy.deepcopy(reading['original']['ack'])
                    self.assertTrue(self.verify(changed)['issues'])
                for order in ([1, 3, 2], [1, 2, 2, 3], [1, 2]):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['preparation']['reading']['memberStarts'] = order
                    self.assertTrue(self.verify(changed)['issues'], order)
                for direction in ('pickup', 'putback'):
                    for field, value in (('begin', 2), ('finish', 0), ('succeeded', False)):
                        changed = copy.deepcopy(evidence)
                        changed[0][1]['preparation']['nativeTransfers'][0][direction][field] = value
                        self.assertTrue(self.verify(changed)['issues'], (direction, field))
                for field, value in (('bookPages', 199), ('characterPages', 195), ('consumed', 0),
                                     ('outputs', 0), ('toolsReturned', 1), ('tailRead', False)):
                    changed = copy.deepcopy(evidence)
                    changed[0][1][field] = changed[1][1][1][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)

    def test_neat_active_body_cancels_without_native_recipe_completion(self):
        self.selection.update(cases=[craft_ui.BODY_CASE], options={'neat_stock_returns': True})
        for kind in ('sp', 'mp'):
            self.selection['kind'] = kind
            evidence = self.evidence()
            row, prep, receipt = evidence[0][1], evidence[1][0][1], evidence[1][1][1]
            tools = sorted(meta['id'] for meta in prep['toolMeta'])
            resources = [dict(meta, sourceCount=0, rootCount=1) for meta in prep['toolMeta']]
            receipt.update(resources=resources, toolsReturned=0)
            row.update(resources=resources, toolsReturned=0, pickupIds=tools, returnIds=[], returnsBeforeRead=False,
                       stock=dict(p4Absent=True, progressive=True, direct=False, all=False, returnWorker=False),
                       preparation=dict(groupToken='group', pickupTokens=[dict(id=i, token='group') for i in tools],
                                        waitToken='group', tailToken='reader', completedPickupIds=tools,
                                        waitCurrent=True, waitType='NC_InputTransferWait', bodyAbsent=True,
                                        bodyToken='group', bodyInputIds=sorted(prep['materials'] + tools),
                                        canonicalInputsAtRoot=True, cancelAllowed=True, panelCleared=True))
            with self.subTest(kind=kind):
                self.assertEqual([], self.verify(evidence)['issues'])
                for field, value in (('bodyToken', 'other'), ('bodyInputIds', tools),
                                     ('canonicalInputsAtRoot', False), ('panelCleared', False),
                                     ('cancelAllowed', False)):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['preparation'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                changed = copy.deepcopy(evidence)
                changed[0][1]['sharedPerformCount'] = 1
                self.assertTrue(self.verify(changed)['issues'])
                if kind == 'mp':
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['outcomeTrace'][1]['state'] = 'completed'
                    self.assertTrue(self.verify(changed)['issues'])

    def test_neat_first_pickup_finishes_naturally_after_unpaid_cancellation(self):
        self.selection.update(options={'neat_stock_returns': True})
        for case, kind in ((case, kind) for case in craft_ui.PICKUP_CASES for kind in ('sp', 'mp')):
            self.selection.update(cases=[case], kind=kind)
            craft_ui.validate(self.selection)
            evidence = self.evidence()
            row, prep, receipt = evidence[0][1], evidence[1][0][1], evidence[1][1][1]
            identity = prep['toolMeta'][0]['id']
            resources = [dict(meta, sourceCount=int(meta['id'] != identity), rootCount=int(meta['id'] == identity))
                         for meta in prep['toolMeta']]
            receipt.update(resources=resources, toolsReturned=1)
            row.update(resources=resources, toolsReturned=1, actions=0, progressIds=[], pickupIds=[identity],
                       returnIds=[], returnsBeforeRead=False, outcomeTrace=[],
                       stock=dict(p4Absent=True, progressive=True, direct=False, all=False, returnWorker=False),
                       preparation=dict(groupToken='group', pickupTokens=[dict(id=identity, token='group')],
                                        waitToken='group', tailToken='reader', completedPickupIds=[identity],
                                        pickupId=identity, sourceBag=prep['bags'][0], physicallyUnpaid=True,
                                        bodyAbsent=True, cancelAllowed=True, panelCleared=True,
                                        transactionAtCancel=7 if kind == 'mp' else 0,
                                        nativeTrace=[dict(stage='begin', transaction=7 if kind == 'mp' else 0,
                                                          done=kind == 'mp', rejected=False, inRoot=kind == 'mp'),
                                                     dict(stage='finish', transaction=0, done=False, rejected=False,
                                                          inRoot=True, succeeded=True)]))
            if case == craft_ui.OUTPUT_BAG_PICKUP_CASE:
                bag = dict(id=prep['bags'][0], kind='Base.Bag_Schoolbag', worn=True,
                           selectionRetained=True, captureAbsent=True, pendingAbsent=True, outputsAbsent=True)
                row['preparation'].update(outputBag=bag, outputBagAfter=copy.deepcopy(bag))
                endpoint = dict(id=prep['bags'][0], kind='Base.Bag_Schoolbag', worn=True,
                                sourceToolId=prep['toolMeta'][0]['id'], outputs=[])
                row['outputBag'] = copy.deepcopy(endpoint)
                receipt['outputBag'] = copy.deepcopy(endpoint)
            if case == craft_ui.FLUID_PICKUP_CASE:
                prep['fluidInput'] = dict(id=130, kind='Base.Disinfectant', bag=prep['bags'][0],
                                         amount=.5, capacity=.5, pureRubbingAlcohol=True)
                fluid = dict(prep['fluidInput'], sourceCount=1, rootCount=0, totalCount=1)
                receipt['fluidInput'] = copy.deepcopy(fluid)
                row.update(fluidInput=copy.deepcopy(fluid), fluidClient=copy.deepcopy(fluid))
                row['preparation']['fluidInput'] = dict(before=copy.deepcopy(fluid), after=copy.deepcopy(fluid),
                    recipe=dict(nestedFluid=True, amount=.10000000149011612, selectedId=prep['fluidInput']['id']))
            with self.subTest(case=case, kind=kind):
                self.assertEqual([], self.verify(evidence)['issues'])
                for field, value in (('physicallyUnpaid', False), ('sourceBag', prep['bags'][1]),
                                     ('completedPickupIds', []), ('cancelAllowed', False)):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['preparation'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                for stage, field, value in ((1, 'succeeded', False), (1, 'inRoot', False),
                                            (0, 'done', kind != 'mp'), (0, 'rejected', True)):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['preparation']['nativeTrace'][stage][field] = value
                    self.assertTrue(self.verify(changed)['issues'], (stage, field))
                changed = copy.deepcopy(evidence)
                for target in (changed[0][1], changed[1][1][1]):
                    target['resources'][1].update(sourceCount=0, rootCount=1)
                    target['toolsReturned'] = 0
                self.assertTrue(self.verify(changed)['issues'])

                if case == craft_ui.OUTPUT_BAG_PICKUP_CASE:
                    for location in ('outputBag', 'outputBagAfter'):
                        for field in ('worn', 'selectionRetained', 'captureAbsent', 'pendingAbsent', 'outputsAbsent'):
                            changed = copy.deepcopy(evidence)
                            changed[0][1]['preparation'][location][field] = False
                            self.assertTrue(self.verify(changed)['issues'], (location, field))
                    changed = copy.deepcopy(evidence)
                    for target in (changed[0][1], changed[1][1][1]):
                        target['outputBag']['outputs'] = [dict(id=5010, kind='Base.WoodenStick2', sourceCount=1, rootCount=0, totalCount=1)]
                    self.assertTrue(self.verify(changed)['issues'], 'no hidden output in selected bag')
                if case == craft_ui.FLUID_PICKUP_CASE:
                    for location in ('fluidInput', 'fluidClient'):
                        changed = copy.deepcopy(evidence)
                        changed[0][1][location]['amount'] = .4
                        self.assertTrue(self.verify(changed)['issues'], location)
                    for location in ('before', 'after'):
                        changed = copy.deepcopy(evidence)
                        changed[0][1]['preparation']['fluidInput'][location]['sourceCount'] = 0
                        self.assertTrue(self.verify(changed)['issues'], location)

    def test_neat_successful_preparation_keeps_body_before_reader_and_exact_stock_returns(self):
        self.selection.update(cases=[craft_ui.PREPARATION_COMPLETE], options={'neat_stock_returns': True})
        for kind in ('sp', 'mp'):
            self.selection['kind'] = kind
            evidence = self.evidence()
            row = evidence[0][1]
            tools = sorted(meta['id'] for meta in evidence[1][0][1]['toolMeta'])
            row.update(pickupIds=tools, returnIds=tools, returnsBeforeRead=False,
                       stock=dict(p4Absent=True, progressive=True, direct=False, all=False, returnWorker=True),
                       tailProgress=True, tokenCancelled=False,
                       preparation=dict(groupToken='group', pickupTokens=[dict(id=i, token='group') for i in tools],
                                        waitToken='group', tailToken='reader', completedPickupIds=tools,
                                        waitCurrent=True, waitType='NC_InputTransferWait', bodyAbsent=True,
                                        bodyToken='group', bodyBeforeRead=True, panelCleared=True))
            with self.subTest(kind=kind):
                self.assertEqual([], self.verify(evidence)['issues'])
                for field, value in (('bodyToken', 'other'), ('bodyBeforeRead', False), ('waitToken', 'other'),
                                     ('panelCleared', False), ('completedPickupIds', tools[:1])):
                    changed = copy.deepcopy(evidence)
                    changed[0][1]['preparation'][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                for field, value in (('tailProgress', False), ('tokenCancelled', True), ('returnIds', [])):
                    changed = copy.deepcopy(evidence)
                    changed[0][1][field] = value
                    self.assertTrue(self.verify(changed)['issues'], field)
                changed = copy.deepcopy(evidence)
                for target in (changed[0][1], changed[1][1][1]):
                    target['resources'][0].update(sourceCount=0, rootCount=1)
                    target['toolsReturned'] = 1
                self.assertTrue(self.verify(changed)['issues'])

    def joined_selection(self):
        return dict(self.selection, cases=list(craft_ui.JOINED_CASES), kind='mp', clients=2,
                    languages=['EN', 'RU'], actor='client2', options={'mp_host': True})

    def test_placed_returns_require_exact_flags_and_survive_native_recalculation_on_both_roles(self):
        pose = dict(x=1, y=2, z=0, offX=.23, offY=.34, offZ=.12, rotX=23, rotY=17, rotZ=37,
                    extendedPlacement=True, ignoreRemoveSandbox=True)
        for case in craft_ui.PLACED_CASES:
            recovery = case == 'neat-placed-recovery'
            prep = {'placement': {'id': 42, 'pose': pose, **({'ballast': 43} if recovery else {})}}
            render_offsets = dict(before=pose, after=pose)
            blocked = dict(id=42, ballast=43, weight=55, toolWeight=1) if recovery else None
            row = dict(placement=dict(id=42, pose=pose, storedHintCleared=True,
                                      blocked=blocked, renderOffsets=render_offsets),
                       placementClient=dict(id=42, pose=pose, renderOffsets=render_offsets, blocked=blocked,
                                            actionProgress=True, rootAbsent=True, manual=recovery))
            with self.subTest(case=case):
                self.assertEqual([], craft_ui._placement_issues(case, row, prep))
                self.assertTrue(craft_ui._placement_issues(case, {}, prep))
                for role in ('placement', 'placementClient'):
                    for field, value in (('extendedPlacement', False), ('offZ', 0), ('rotY', 0),
                                         ('ignoreRemoveSandbox', False)):
                        changed = copy.deepcopy(row)
                        changed[role]['pose'] = dict(pose, **{field: value})
                        self.assertTrue(craft_ui._placement_issues(case, changed, prep), (role, field))
                    for observations in (None, {}, dict(before=pose), dict(after=pose),
                                         dict(before=dict(pose, extendedPlacement=False), after=pose),
                                         dict(before=pose, after=dict(pose, offZ=0))):
                        changed = copy.deepcopy(row)
                        changed[role]['renderOffsets'] = observations
                        self.assertTrue(craft_ui._placement_issues(case, changed, prep), (role, observations))

    def test_joined_cases_declare_an_opt_in_menu_host_topology(self):
        cases = {entry['id']: entry for entry in craft_ui.definitions()['craft-ui']['cases']}
        for case in craft_ui.JOINED_CASES:
            self.assertEqual((2, 'client2', ['mp'], ['EN', 'RU']),
                             tuple(cases[case][key] for key in ('clients', 'actor', 'kinds', 'languages')))
        self.assertNotIn('clients', cases['context'])
        craft_ui.validate(self.joined_selection())
        for change in ({'kind': 'sp'}, {'clients': 1}, {'clients': True}, {'actor': 'client1'},
                       {'actor': None}, {'languages': ['EN']}, {'languages': ['RU', 'EN']},
                       {'options': {}}, {'options': {'mp_host': False}},
                       {'cases': ['context', *craft_ui.JOINED_CASES]}):
            with self.subTest(change=change), self.assertRaises(ValueError):
                craft_ui.validate(dict(self.joined_selection(), **change))

    def test_joined_completion_requires_each_owned_role_and_its_exact_marker(self):
        selection = self.joined_selection()
        for role in ('client1', 'client2'):
            marker = '[CRAFT_UI_TEST] COMPLETE actor=' + role + '\n'
            self.assertTrue(craft_ui.complete(selection, role, marker))
            for wrong in ('[CRAFT_UI_TEST] COMPLETE\n', marker + marker,
                          '[CRAFT_UI_TEST] COMPLETE actor=' + ('client2' if role == 'client1' else 'client1')):
                with self.subTest(role=role, marker=wrong):
                    self.assertFalse(craft_ui.complete(selection, role, wrong))
        self.assertFalse(craft_ui.complete(selection, 'server', '[CRAFT_UI_TEST] COMPLETE actor=server\n'))

    def test_joined_evidence_uses_its_dedicated_verifier_and_sealed_source(self):
        expected = {'issues': [], 'outcomes': [{'actor': 'client2'}]}
        from types import SimpleNamespace
        from unittest.mock import Mock
        verify = Mock(return_value=expected)
        module = SimpleNamespace(verify=verify)
        selection = self.joined_selection()
        with patch.object(craft_ui, 'import_module', return_value=module) as load:
            self.assertIs(expected, craft_ui.verify(self.root, selection, {'suites': {}}))
            load.assert_called_once_with('.craft_ui_sandwich', craft_ui.__package__)
            verify.assert_called_once_with(self.root, selection, {'suites': {}})
        sources = craft_ui.sources(ROOT, selection)
        self.assertIn(Path(craft_ui.__file__).with_name('craft_ui_sandwich.py'), sources)
        self.assertNotIn(Path(craft_ui.__file__).with_name('craft_ui_sandwich.py'), craft_ui.sources(ROOT, self.selection))

    @unittest.skipUnless(shutil.which('luajit'), 'LuaJIT is required for the native server protocol check')
    def test_joined_server_waits_for_independent_host_receipts_before_start_and_completion(self):
        script = r'''
local joined = arg[2] == 'joined'
local cases = {'first', 'second'}
local requests, checkpoints, previousSeen = {}, {}, nil
local callback, tick
Events = {OnClientCommand={Add=function(fn) callback=fn end}, OnTick={Add=function(fn) tick=fn end}}
function isServer() return true end
function getTimestampMs() return 100 end
function sendServerCommand(player,module,command,value)
 requests[#requests+1]={player=player.name,command=command,value=value}
end
local function player(name,id)
 return {name=name,getUsername=function(self)return self.name end,getOnlineID=function()return id end,
  setGhostMode=function()end}
end
local host, actor=player('client1',1),player(joined and 'client2' or 'client1',2)
package.loaded.QueueTestSelection={cases=cases,actor=joined and 'client2' or nil}
package.loaded.QueueHealthEvents={encode=function()return '{}'end}
package.loaded.QueueCraftUIFixture={
 prepare=function(p,case,previous)previousSeen=previous;return {player=p,case=case}end,
 descriptor=function(state)return {case=state.case,source={ownerToken='shared-crate'}}end,
 verify=function(state)return {case=state.case,authoritative=true}end}
package.loaded.QueueCookSandwichFixture={checkpoint=function(state,stage,args)
 checkpoints[#checkpoints+1]={state=state,stage=stage,args=args};return {stage=stage,actual=true}
end}
assert(loadfile(arg[1]))()
local function call(p,command,case,snapshot,stage)
 callback('CraftUITest',command,p,{case=case or 'first',snapshot=snapshot,stage=stage})
end
local function count(command)
 local n=0;for _,request in ipairs(requests)do if request.command==command then n=n+1 end end;return n
end
call(actor,'Prepare')
assert(count('Prepared')==1 and count('Start')==0 and count('Verified')==0)
if joined then
 call(actor,'Verify');assert(count('Failed')==1)
 call(host,'ObserverReady');assert(count('ObservePrepared')==1)
 call(actor,'ObservedBefore',nil,{case='first'});assert(count('Failed')==2 and count('Start')==0)
 call(host,'ObservedBefore',nil,{case='first',items={{id=77,hunger=-.12}}})
 assert(count('Start')==1 and requests[#requests].player=='client2')
 call(actor,'ActorCheckpoint',nil,nil,'BreadAdded')
 assert(#checkpoints==1 and checkpoints[1].stage=='BreadAdded')
 assert(requests[#requests].value.snapshot.actual and requests[#requests].player=='client2')
end
call(actor,'Verify');tick()
if joined then
 assert(count('Verified')==0 and count('Observe')==1 and requests[#requests].player=='client1')
 call(host,'Observed',nil,{case='first',items={{id=77,hunger=-.06}}})
 assert(count('Verified')==1 and count('Done')==1)
 assert(requests[#requests-1].player=='client2' and requests[#requests].player=='client1')
else assert(count('Verified')==1 and count('Observe')==0)end
call(actor,'Prepare','second')
assert(count('Prepared')==2 and previousSeen.case=='first' and previousSeen.player==actor)
print('server role barrier passed')
'''
        for mode in ('joined', 'existing'):
            with self.subTest(mode=mode):
                result = subprocess.run([shutil.which('luajit'), '-', str(ROOT / 'tests/native_queue/craft-ui/server/ZZCraftUIServer.lua'), mode],
                                        input=script, text=True, capture_output=True)
                self.assertEqual(0, result.returncode, result.stdout + result.stderr)
                self.assertIn('server role barrier passed', result.stdout)

    def evidence(self):
        enabled, cases = self.selection['mode'] == 'toolkit', self.selection['cases']
        rows = [dict(event='setup', cases=cases, expected=len(cases), queueEnabled=enabled, nativeDurations=True)]
        raw = []
        for index, case in enumerate(cases):
            count, base = craft_ui.COUNTS[case], 100 + index * 100
            if case in (craft_ui.EVOLVED_CASE, craft_ui.STRICT_EVOLVED_CASE):
                prep = dict(case=case, bags=[base + 10, base + 11], book=base + 12,
                            base=dict(id=base, kind='Base.Bowl'),
                            ingredient=dict(id=base + 1, kind='Base.Tomato', hunger=-.12),
                            spice=dict(id=base + 2, kind='Base.Pepper', hunger=-.005), baselineDishIds=[800], cookingLevel=0)
                dish = dict(id=5000 + index * 10, kind='Base.Salad', totalCount=1, rootCount=0, sourceCount=1,
                            extras=['Base.Tomato'], spices=['Base.Pepper'])
                receipt = dict(case=case, bags=prep['bags'].copy(), base=dict(id=base, totalCount=0),
                               ingredient=dict(id=base + 1, kind='Base.Tomato', hunger=-.06,
                                               sourceCount=1, rootCount=0, totalCount=1),
                               spice=dict(id=base + 2, kind='Base.Pepper', totalCount=0),
                               dishes=[dish], outputIds=[dish['id']], outputs=1, bookId=prep['book'], tailRead=True)
                raw += [('PREPARED', prep), ('VERIFIED', receipt)]
                row = dict(event='case', id=case, status='passed', reason=None, requested=2, actions=2,
                           actionInputIds=[base + 1, base + 2], progressIds=[1, 2], nativeDurations=[100, 100], cookingLevel=0,
                           sourceMethodsUnchanged=True, callbackClass='PJCK_EvoPanel', sourceDeferred=True,
                           sourceVerified=True, tokensGrouped=enabled, tailIndependent=True, tailProgress=True,
                           returnsBeforeRead=True, selectedDishId=dish['id'])
                if case == craft_ui.STRICT_EVOLVED_CASE:
                    rival = dict(id=base - 1, kind='Base.Tomato', hunger=-.12)
                    prep['rival'] = rival
                    receipt['rival'] = dict(rival, sourceCount=1, totalCount=1)
                    receipt['spice'].update(totalCount=1, sourceCount=1, hunger=-.005)
                    dish['spices'] = []
                    selected = dict(displayItemId=base + 1, preferredItemId=base + 1, strictInstance=True, groupKey='tomatoes')
                    row.update(requested=1, actions=1, actionInputIds=[base + 1], progressIds=[1], nativeDurations=[100],
                               rivalSlotId=base - 1, plusButtonNative=True, cookButtonNative=True,
                               plusCook=dict(selected, selectedCount=1, recipeUse=6, baseItemHandling='return_source',
                                             cookButtonVisible=True, cookButtonEnabled=True),
                               requestProvenance=[dict(selected, panelType='Ingredient')])
                    if self.selection.get('options', {}).get('cook_strict_cancel_pending'):
                        prep['blocker'] = base + 13
                        receipt['blocker'] = dict(id=prep['blocker'], read=True)
                        receipt['base'].update(totalCount=1, sourceCount=1)
                        receipt['ingredient']['hunger'] = -.12
                        receipt.update(dishes=[], outputIds=[], outputs=0)
                        row.update(actions=0, actionInputIds=[], progressIds=[], nativeDurations=[], selectedDishId=base,
                                   returnsBeforeRead=False,
                                   cancelProof=dict(blockerId=prep['blocker'], tailId=prep['book'], members=3,
                                                    pending=True, operationRetired=True, tailRetained=True))
                row.update({key: copy.deepcopy(value) for key, value in receipt.items() if key != 'case'})
                rows.append(row)
                continue
            prep = dict(case=case, materials=list(range(base, base + count)), bags=[base + 10, base + 11],
                        book=base + 12, baselineOutputIds=[800],
                        toolMeta=[dict(id=base + 20 + n, kind=kind, condition=10, uses=0)
                                  for n, kind in enumerate(('Base.Hammer', 'Base.Saw'))])
            receipt = dict(case=case, materialIds=prep['materials'].copy(), consumed=count, outputs=count,
                           outputIds=list(range(5000 + index * 10, 5000 + index * 10 + count)),
                           resources=[dict(meta, sourceCount=1, rootCount=0) for meta in prep['toolMeta']],
                           toolsReturned=2, bookId=prep['book'], tailRead=True)
            raw += [('PREPARED', prep), ('VERIFIED', receipt)]
            transfers = [meta['id'] for meta in prep['toolMeta']] if case.startswith('context') or case.startswith('vanilla-') else []
            row = dict(event='case', id=case, status='passed', reason=None, requested=count, actions=count,
                       progressIds=list(range(1, count + 1)), callbackClass=craft_ui.OWNERS[case],
                       callbacksUnchanged=True, callbackSafe=True, nativeDuration=150, localDeferrals=0,
                       sharedPerformCount=count if enabled else 0,
                       sharedCompleteCount=count if enabled and self.selection['kind'] == 'sp' else 0,
                       ownerIdle=True, remaining=0, pickupIds=transfers.copy(), returnIds=transfers.copy(),
                       returnsBeforeRead=True)
            if case.endswith('-auto'):
                row.update(manualSelect=False, manualInputTypes=['nil'] * count,
                           automaticToolIds=[[meta['id'] for meta in prep['toolMeta']]] * count)
            if case in craft_ui.FAILURE_CASES:
                prep.update(materialMeta=[dict(id=id, kind='Base.Plank', condition=10, uses=0) for id in prep['materials']],
                            sparePlanks=[dict(id=9000 + index, kind='Base.Plank', condition=10, uses=0)],
                            playerId=3 if self.selection['kind'] == 'mp' else 0)
                receipt.update(consumed=0, outputs=0, outputIds=[],
                               materialStates=[dict(meta, state='surviving') for meta in prep['materialMeta']],
                               sparePlanks=copy.deepcopy(prep['sparePlanks']))
                trace = [dict(protocol=1, player=3, transaction=index + 1, kind='ISHandcraftAction',
                              token=f'12345678-1234-1234-1234-{index + 1:012x}', state=state)
                         for state in ('started', 'canceled')] if self.selection['kind'] == 'mp' else []
                row.update(progressIds=[1], sharedPerformCount=0, sharedCompleteCount=0,
                           interrupted=True, interruptionProgress=.1, outcomeTrace=trace, playerId=prep['playerId'],
                           tailProgress=True, tokenCancelled=enabled)
            if case in (craft_ui.WAITING_CASE, craft_ui.OUTPUT_BAG_WAITING_CASE, craft_ui.FLUID_WAITING_CASE, craft_ui.PLACED_WAITING_CASE, craft_ui.BATCH_WAITING_CASE):
                tools = sorted(meta['id'] for meta in prep['toolMeta'])
                receipt.update(resources=[dict(meta, sourceCount=1, rootCount=0) for meta in prep['toolMeta']],
                               toolsReturned=2)
                if case == craft_ui.FLUID_WAITING_CASE:
                    prep['fluidInput'] = dict(id=base + 30, kind='Base.Disinfectant', bag=prep['bags'][0],
                                             amount=.5, capacity=.5, pureRubbingAlcohol=True)
                    receipt['fluidInput'] = dict(prep['fluidInput'], sourceCount=1, rootCount=0, totalCount=1)
                    tools = sorted(tools + [prep['fluidInput']['id']])
                    row['fluidClient'] = copy.deepcopy(receipt['fluidInput'])
                members = []
                for identity in tools:
                    members.extend([dict(kind='ISQueueActionsAction', token='group', allocated=False, started=False),
                                    dict(kind='ISInventoryTransferAction', id=identity, token='group',
                                         allocated=False, started=False)])
                members.append(dict(kind='NC_InputTransferWait', token='group', allocated=False, started=False))
                row.update(actions=0, progressIds=[], pickupIds=[], returnIds=[], outcomeTrace=[],
                           stock=dict(p4Absent=True, progressive=True, direct=False, all=False, returnWorker=False),
                           preparation=dict(groupToken='group', waitToken='group', tailToken='reader',
                                            completedPickupIds=[], pendingMembers=members, readerCurrent=True,
                                            readerStarted=True, readerProgress=.1, bodyAbsent=True,
                                            cancelAllowed=True, panelCleared=True, outputMode='inventory'))
            if case == craft_ui.PLACED_WAITING_CASE:
                pose = dict(x=1, y=2, z=0, offX=.23, offY=.34, offZ=.12, rotX=23, rotY=17, rotZ=37,
                            extendedPlacement=True, ignoreRemoveSandbox=True)
                prep['placement'] = dict(id=tools[0], pose=pose)
                snapshot = dict(id=tools[0], pose=pose, rootAbsent=True, worldCount=1)
                receipt['placement'] = {key: value for key, value in snapshot.items() if key != 'hint'}
                receipt['resources'][0] = dict(prep['toolMeta'][0], sourceCount=0, rootCount=0, worldCount=1)
                row['placementClient'] = copy.deepcopy(snapshot)
                row['preparation']['placedTool'] = dict(before=copy.deepcopy(snapshot), after=copy.deepcopy(snapshot))
                # Native floor transfer has no walkToContainer approach action.
                del row['preparation']['pendingMembers'][0]
            if case == craft_ui.OUTPUT_BAG_WAITING_CASE:
                row['preparation'].update(outputMode='bag', outputBag=dict(id=prep['bags'][0], kind='Base.Bag_Schoolbag',
                    worn=True, captureAbsent=True, pendingAbsent=True, selectionRetained=True))
            if case == craft_ui.FLUID_WAITING_CASE:
                row['preparation']['fluidInput'] = dict(before=copy.deepcopy(receipt['fluidInput']),
                    after=copy.deepcopy(receipt['fluidInput']),
                    recipe=dict(nestedFluid=True, amount=.10000000149011612, selectedId=prep['fluidInput']['id']))
            if case in (craft_ui.BATCH_WAITING_CASE, craft_ui.OUTPUT_BAG_WAITING_CASE, craft_ui.FLUID_WAITING_CASE, craft_ui.PLACED_WAITING_CASE):
                row['preparation']['operationClick'] = craft_ui._operation_click()
            if case in craft_ui.POOL_CASES:
                introduced = dict(id=9500 + index, kind='Base.Plank', condition=10, uses=0)
                receipt.update(introducedSpare=introduced, outputs=1, outputIds=[5000 + index * 10], outputPlankCounts=[1],
                               materialStates=[dict(meta, state='removed') for meta in prep['materialMeta']],
                               spentMaterials=[], survivingMaterials=[], removedMaterials=copy.deepcopy(prep['materialMeta']))
                raw.insert(len(raw) - 1, ('REMOVED', dict(case=case, removedMaterials=copy.deepcopy(prep['materialMeta']), introducedSpare=copy.deepcopy(introduced))))
                if trace:
                    trace[1]['state'] = 'completed'
                row.update(sharedPerformCount=int(enabled), sharedCompleteCount=int(enabled and self.selection['kind'] == 'sp'),
                           manualMaterialIds=[prep['materials'].copy()] * 2,
                           manualMaterialIdsAfterRemoval=[prep['materials'].copy()] * 2,
                           poolPhaseProof=dict(secondAllocatedAtRequest=False, secondAllocatedAtRemoval=False,
                                               observedBeforeSecondAllocation=True), secondAllocated=False, secondStarted=False)
            row.update({key: copy.deepcopy(value) for key, value in receipt.items() if key != 'case'})
            rows.append(row)
        rows.append(dict(event='complete', cases=cases, expected=len(cases), performed=len(cases), failed=0, skipped=0))
        return ([dict(row, suite='craft-ui', kind=self.selection['kind'], mode=self.selection['mode'], actor='client1')
                 for row in rows], raw)

    def verify(self, evidence=None, marker='[CRAFT_UI_TEST] COMPLETE', extra='', wrong_authority=False):
        rows, raw = self.evidence() if evidence is None else evidence
        text = '\n'.join('[QUEUE_CHECK] ' + json.dumps(row) for row in rows) + '\n' + marker + '\n' + extra
        text += '\n' + '\n'.join('[CRAFT_UI_TEST] OUTCOME ' + json.dumps(dict(case=row['id'], receipt=entry))
                                 for row in rows if row.get('id') in craft_ui.FAILURE_CASES
                                 for entry in row.get('outcomeTrace', []))
        text += '\n' + '\n'.join('[CRAFT_UI_TEST] PLACED_OUTCOME ' + json.dumps(dict(case=row['id'], receipt=entry))
                                 for row in rows if row.get('id') in craft_ui.ACTIVE_PLACED_CASES
                                 for proof in [row.get('activeReturnMove' if row.get('id') in craft_ui.ACTIVE_PLACED_MOVE_CASES
                                                      else 'keepReturn', {})]
                                 for entry in proof.get('outcomeTrace', []) + proof.get('redispatchStates', []))
        authority = '\n'.join('[CRAFT_UI_TEST] ' + name + ' ' + json.dumps(value) for name, value in raw)
        if self.selection['kind'] == 'mp':
            (self.root / 'server-launch.log').write_text('' if wrong_authority else authority)
            if wrong_authority:
                text += '\n' + authority
        else:
            text += '\n' + authority
        (self.root / 'client1-launch.log').write_text(text)
        return craft_ui.verify(self.root, self.selection, {})

    def test_evolved_gate_shares_ordered_sessions_in_sp_host_both_modes(self):
        for kind in ('sp', 'mp'):
            for mode in ('native', 'toolkit'):
                self.selection.update(kind=kind, mode=mode, cases=['cook-batch', craft_ui.EVOLVED_CASE])
                with self.subTest(kind=kind, mode=mode):
                    craft_ui.validate(self.selection)
                    result = self.verify()
                    self.assert_scenario_outcome('project-cook-evolved-return', result)
                    self.assertEqual(self.selection['cases'], [row['case'] for row in result['outcomes']])
        with self.assertRaises(ValueError):
            craft_ui.validate(dict(self.selection, cases=[craft_ui.EVOLVED_CASE, 'cook-batch']))

    def test_evolved_effect_source_and_native_phase_falsifications_fail(self):
        self.selection['cases'] = [craft_ui.EVOLVED_CASE]
        changes = [('requested', 1), ('actions', 1), ('actionInputIds', [102, 101]),
                   ('progressIds', [1]), ('nativeDurations', [1, 1]), ('nativeDurations', [True, 100]),
                   ('cookingLevel', True), ('sourceMethodsUnchanged', False), ('sourceDeferred', False),
                   ('sourceVerified', False), ('tokensGrouped', False), ('tailIndependent', False),
                   ('tailProgress', False), ('returnsBeforeRead', False), ('selectedDishId', 999)]
        for key, value in changes:
            evidence = self.evidence()
            evidence[0][1][key] = value
            with self.subTest(key=key):
                self.assertTrue(self.verify(evidence)['issues'])
        for change in ('base-present', 'spice-survivor', 'wrong-leftover', 'changed-input-id', 'changed-spice-id',
                       'dish-at-root', 'duplicate-dish', 'missing-extra', 'duplicate-spice', 'old-dish-id', 'missing-reader'):
            rows, raw = self.evidence()
            row, receipt = rows[1], raw[1][1]
            if change == 'base-present': receipt['base']['totalCount'] = 1
            elif change == 'spice-survivor': receipt['spice']['totalCount'] = 1
            elif change == 'wrong-leftover': receipt['ingredient']['hunger'] = -.01
            elif change == 'changed-input-id': receipt['ingredient']['id'] = 999
            elif change == 'changed-spice-id': receipt['spice']['id'] = 999
            elif change == 'dish-at-root': receipt['dishes'][0].update(sourceCount=0, rootCount=1)
            elif change == 'duplicate-dish': receipt['dishes'][0]['totalCount'] = 2
            elif change == 'missing-extra': receipt['dishes'][0]['extras'] = []
            elif change == 'duplicate-spice': receipt['dishes'][0]['spices'] *= 2
            elif change == 'old-dish-id':
                receipt['dishes'][0]['id'] = 800
                receipt['outputIds'] = [800]
                row['selectedDishId'] = 800
            else: receipt['tailRead'] = False
            row.update({key: copy.deepcopy(value) for key, value in receipt.items() if key != 'case'})
            with self.subTest(change=change):
                self.assertTrue(self.verify((rows, raw))['issues'])

    def test_evolved_receipt_must_be_authoritative_and_preparation_exact(self):
        self.selection.update(kind='mp', cases=[craft_ui.EVOLVED_CASE])
        self.assertTrue(self.verify(wrong_authority=True)['issues'])
        for key, value in [('base', dict(id=100, kind='Base.Salad')),
                           ('ingredient', dict(id=101, kind='Base.Tomato', hunger=-.01)),
                           ('spice', dict(id=102, kind='Base.Pepper', hunger=0)),
                           ('bags', [110, 110]), ('book', True), ('baselineDishIds', [100])]:
            rows, raw = self.evidence()
            raw[0][1][key] = value
            with self.subTest(key=key):
                self.assertTrue(self.verify((rows, raw))['issues'])
        rows, raw = self.evidence()
        raw[1][1]['ingredient']['hunger'] = -.01
        self.assertTrue(self.verify((rows, raw))['issues'])

    def test_expanded_slot_requires_same_physical_id_through_request_and_authority(self):
        self.selection.update(kind='mp', cases=[craft_ui.STRICT_EVOLVED_CASE], options={'mp_host': True})
        craft_ui.validate(self.selection)
        self.assert_scenario_outcome('project-cook-strict-ingredient', self.verify())
        for change in ('logical-request', 'wrong-physical-id', 'rival-spent', 'rival-not-returned'):
            rows, raw = self.evidence()
            row, receipt = rows[1], raw[1][1]
            if change == 'logical-request':
                row['requestProvenance'][0]['strictInstance'] = False
            elif change == 'wrong-physical-id':
                row['actionInputIds'] = [receipt['rival']['id']]
            else:
                receipt['rival'].update(**({'hunger': -.06} if change == 'rival-spent' else {'sourceCount': 0}))
                row['rival'] = copy.deepcopy(receipt['rival'])
            with self.subTest(change=change):
                self.assertTrue(self.verify((rows, raw))['issues'])

    def test_expanded_slot_cancellation_protects_both_readers_and_source_items(self):
        self.selection.update(kind='mp', cases=[craft_ui.STRICT_EVOLVED_CASE],
                              options={'mp_host': True, 'cook_strict_cancel_pending': True})
        craft_ui.validate(self.selection)
        self.assert_scenario_outcome('project-cook-strict-cancel', self.verify())
        for field in ('pending', 'operationRetired', 'tailRetained'):
            rows, raw = self.evidence()
            rows[1]['cancelProof'][field] = False
            with self.subTest(field=field):
                self.assertTrue(self.verify((rows, raw))['issues'])
        rows, raw = self.evidence()
        raw[1][1]['ingredient']['hunger'] = -.06
        rows[1]['ingredient'] = raw[1][1]['ingredient']
        self.assertTrue(self.verify((rows, raw))['issues'])

    def test_evolved_native_deviations_remain_failed_controls(self):
        self.selection.update(mode='native', cases=[craft_ui.EVOLVED_CASE])
        rows, raw = self.evidence()
        raw[1][1]['dishes'][0].update(sourceCount=0, rootCount=1)
        rows[1].update({key: copy.deepcopy(value) for key, value in raw[1][1].items() if key != 'case'})
        rows[1].update(status='failed', reason='native-evolved-effect-differs', returnsBeforeRead=False)
        rows[-1]['failed'] = 1
        result = self.verify((rows, raw))
        self.assertEqual(['native-evolved-effect-differs'], result['issues'])
        self.assertEqual('failed', result['outcomes'][0]['status'])

    def test_sp_host_native_and_toolkit_accept_exact_receipts(self):
        for kind in ('sp', 'mp'):
            for mode in ('native', 'toolkit'):
                self.selection.update(kind=kind, mode=mode)
                with self.subTest(kind=kind, mode=mode):
                    craft_ui.validate(self.selection)
                    result = self.verify()
                    self.assertEqual([], result['issues'])
                    self.assertEqual(craft_ui.SUCCESS_CASES, [row['case'] for row in result['outcomes']])
                    self.assertTrue(all(row['status'] == 'passed' for row in result['outcomes']))
                    self.assertEqual([craft_ui.COUNTS[case] for case in craft_ui.SUCCESS_CASES],
                                     [row['outcome']['consumed'] for row in result['outcomes']])
                    self.assertTrue(result['evidence']['limits'])

    def test_automatic_mode_requires_absent_manual_inputs(self):
        for key, value in [('manualSelect', True), ('manualSelect', 0), ('manualInputTypes', ['boolean', 'boolean']),
                           ('manualInputTypes', ['table', 'nil']), ('manualInputTypes', ['nil']),
                           ('automaticToolIds', []), ('automaticToolIds', [[320, 321], [999, 321]])]:
            rows, raw = self.evidence()
            next(row for row in rows if row.get('id') == 'vanilla-auto')[key] = value
            with self.subTest(key=key, value=value):
                self.assertTrue(self.verify((rows, raw))['issues'])

    def test_selection_and_registration_are_exact(self):
        self.assertEqual(craft_ui.MODS, craft_ui.definitions()['craft-ui']['default_mods'])
        self.assertEqual(craft_ui.CASES, [row['id'] for row in craft_ui.definitions()['craft-ui']['cases']])
        craft_ui.validate(dict(self.selection, cases=['context', 'cook-batch']))
        for change in ({'cases': []}, {'cases': ['unknown']}, {'cases': ['context', 'context']},
                       {'cases': ['cook-batch', 'context']}, {'kind': 'coop'}, {'mode': 'other'},
                       {'languages': ['RU']}, {'clients': True}, {'clients': 2},
                       {'mods': craft_ui.MODS[:-1]}, {'options': {'world_template': '/old/world'}}):
            with self.subTest(change=change), self.assertRaises(ValueError):
                craft_ui.validate(dict(self.selection, **change))

    def test_sources_and_stage_share_only_native_setup(self):
        project = self.root / 'project'
        paths = ['craft-ui/client/UI.lua', 'craft-ui/shared/Fixture.lua', 'craft-ui/server/Server.lua',
                 'craft/scripts/queue_craft.txt', 'health/shared/QueueHealthEvents.lua',
                 'startup/client/ZZStartup.lua', 'startup/server/ZZStartupServer.lua']
        for name in paths + ['craft-ui/ignored.txt', 'craft/client/Old.lua']:
            path = project / 'tests/native_queue' / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text('fixture')
        expected = [Path(craft_ui.craft.__file__), Path(craft_ui.__file__).with_name('craft_ui_water.py'), *(project / 'tests/native_queue' / name for name in paths)]
        self.assertCountEqual(expected,
                              craft_ui.sources(project, self.selection))
        runtime = {'roles': {'client1': {'cache': str(self.root / 'client1')}}}
        with patch.object(craft_ui.craft, 'stage_common', create=True) as common:
            craft_ui.stage(project, self.root, 'game', 'jdk', self.selection, {'mod': 'path'}, runtime)
            common.assert_called_once_with(project, self.root, 'game', 'jdk', self.selection, {'mod': 'path'}, runtime)
            common.reset_mock()
            with self.assertRaises(ValueError):
                craft_ui.stage(project, self.root, 'game', 'jdk', dict(self.selection, clients=2), {}, runtime)
            common.assert_not_called()

    def test_marker_events_and_context_cannot_be_missing_duplicated_or_reordered(self):
        for marker in ('', '[CRAFT_UI_TEST] COMPLETE_PENDING', '[CRAFT_UI_TEST] COMPLETE\n[CRAFT_UI_TEST] COMPLETE'):
            self.assertFalse(craft_ui.complete(self.selection, 'client1', marker))
            self.assertTrue(self.verify(marker=marker)['issues'])
        self.assertTrue(craft_ui.complete(self.selection, 'client1', '[CRAFT_UI_TEST] COMPLETE\n'))
        self.assertFalse(craft_ui.complete(self.selection, 'server', '[CRAFT_UI_TEST] COMPLETE\n'))
        for change in ('missing', 'duplicate', 'order', 'unknown', 'context', 'complete-count', 'error'):
            rows, raw = self.evidence()
            if change == 'missing': rows.pop(1)
            elif change == 'duplicate': rows.insert(2, rows[1])
            elif change == 'order': rows[1], rows[2] = rows[2], rows[1]
            elif change == 'unknown': rows[1]['id'] = 'unknown'
            elif change == 'context': rows[1]['actor'] = 'client2'
            elif change == 'complete-count': rows[-1]['performed'] = True
            else: rows[1]['event'] = 'error'
            with self.subTest(change=change):
                self.assertTrue(self.verify((rows, raw))['issues'])
        with self.assertRaises(ValueError):
            self.verify(extra='[QUEUE_CHECK] []')
        self.assertTrue(self.verify(extra='[QUEUE_TEST] FAIL UI')['issues'])

    def test_native_callback_and_shared_phase_claims_are_strict(self):
        changes = [('requested', 1), ('actions', 1), ('progressIds', [1]), ('progressIds', [2, 1]),
                   ('progressIds', [True, 2]), ('callbackClass', 'custom'), ('callbacksUnchanged', False),
                   ('callbackSafe', False), ('callbackSafe', 1), ('nativeDuration', 1), ('nativeDuration', True),
                   ('localDeferrals', 1), ('sharedPerformCount', 0), ('sharedCompleteCount', 0),
                   ('ownerIdle', 1), ('remaining', True), ('remaining', -1), ('returnsBeforeRead', 1)]
        for key, value in changes:
            evidence = self.evidence()
            evidence[0][2][key] = value
            with self.subTest(key=key, value=value):
                self.assertTrue(self.verify(evidence)['issues'])
        for kind, mode, key in [('mp', 'toolkit', 'sharedCompleteCount'), ('sp', 'native', 'sharedPerformCount'),
                                ('mp', 'native', 'sharedCompleteCount')]:
            self.selection.update(kind=kind, mode=mode)
            evidence = self.evidence()
            evidence[0][1][key] = 1
            with self.subTest(kind=kind, mode=mode, key=key):
                self.assertTrue(self.verify(evidence)['issues'])

    def test_authority_must_be_independent_exact_unique_and_ordered(self):
        for kind in ('sp', 'mp'):
            self.selection['kind'] = kind
            for change in ('missing', 'duplicate', 'order', 'wrong-marker', 'extra-field', 'missing-field', 'disagree'):
                rows, raw = self.evidence()
                if change == 'missing': raw.pop()
                elif change == 'duplicate': raw.append(copy.deepcopy(raw[-1]))
                elif change == 'order': raw[0], raw[1] = raw[1], raw[0]
                elif change == 'wrong-marker': raw[-1] = ('AUTHORITY', raw[-1][1])
                elif change == 'extra-field': raw[-1][1]['extra'] = 1
                elif change == 'missing-field': del raw[-1][1]['outputs']
                else: raw[-1][1]['tailRead'] = False
                with self.subTest(kind=kind, change=change):
                    self.assertTrue(self.verify((rows, raw))['issues'])
            if kind == 'mp':
                self.assertTrue(self.verify(wrong_authority=True)['issues'])
        (self.root / 'server-launch.log').unlink()
        self.assertTrue(craft_ui.verify(self.root, self.selection, {})['issues'])
        with self.assertRaises(ValueError):
            self.verify(extra='[QUEUE_CHECK] {not-json}')

    def test_prepared_materials_tools_baseline_and_outputs_are_distinct_strict_ids(self):
        changes = [('materials', []), ('materials', [True]), ('materials', [100, 100]), ('materials', [120]),
                   ('bags', [110, 110]), ('bags', [110.0, 111]), ('book', True),
                   ('baselineOutputIds', [100]), ('baselineOutputIds', [800, 800]), ('baselineOutputIds', [True])]
        for key, value in changes:
            evidence = self.evidence()
            evidence[1][0][1][key] = value
            with self.subTest(key=key, value=value):
                self.assertTrue(self.verify(evidence)['issues'])
        for value in ([], [800], [100], [120], [True], [5000, 5000]):
            evidence = self.evidence()
            evidence[0][1]['outputIds'] = value
            evidence[1][1][1]['outputIds'] = copy.deepcopy(value)
            with self.subTest(outputIds=value):
                self.assertTrue(self.verify(evidence)['issues'])
        for key, value in [('materialIds', [999]), ('consumed', True), ('outputs', 0), ('bookId', 999)]:
            evidence = self.evidence()
            for row in (evidence[0][1], evidence[1][1][1]):
                row[key] = value
            with self.subTest(key=key, value=value):
                self.assertTrue(self.verify(evidence)['issues'])
        evidence = self.evidence()
        evidence[0][2]['outputIds'][0] = evidence[0][1]['outputIds'][0]
        evidence[1][3][1]['outputIds'] = evidence[0][2]['outputIds'].copy()
        self.assertTrue(self.verify(evidence)['issues'])

    def test_tool_identity_conservation_and_observed_transfer_subsets_are_exact(self):
        for key, value in [('id', 999), ('kind', 'Base.Wrench'), ('condition', 0), ('uses', True),
                           ('sourceCount', True), ('sourceCount', 2), ('sourceCount', 0), ('rootCount', 1)]:
            evidence = self.evidence()
            for row in (evidence[0][1], evidence[1][1][1]):
                row['resources'][0][key] = value
            with self.subTest(key=key, value=value):
                self.assertTrue(self.verify(evidence)['issues'])
        for value in (None, [], [120], [120, 120], [121, 120], [120, 999], [True, 121]):
            for key in ('pickupIds', 'returnIds'):
                evidence = self.evidence()
                evidence[0][1][key] = value
                with self.subTest(key=key, value=value):
                    self.assertTrue(self.verify(evidence)['issues'])
        evidence = self.evidence()
        neat = next(row for row in evidence[0] if row.get('id') == 'neat-batch')
        tool = neat['resources'][0]['id']
        neat.update(pickupIds=[tool], returnIds=[tool])
        self.assertEqual([], self.verify(evidence)['issues'])
        neat['returnIds'] = [999]
        self.assertTrue(self.verify(evidence)['issues'])

    def test_native_failures_keep_observed_precedence_without_waiving_resources(self):
        self.selection['mode'] = 'native'
        for owner, remaining, tail, returned, reason in [
                (False, 0, False, False, 'owner-still-busy'),
                (True, 1, True, True, 'owner-still-busy'),
                (True, 0, False, False, 'native-independent-tail-not-preserved'),
                (True, 0, True, False, 'native-returns-not-before-tail')]:
            evidence = self.evidence()
            row = evidence[0][1]
            row.update(status='failed', reason=reason, ownerIdle=owner, remaining=remaining,
                       tailRead=tail, returnsBeforeRead=returned)
            evidence[1][1][1]['tailRead'] = tail
            evidence[0][-1]['failed'] = 1
            with self.subTest(reason=reason):
                result = self.verify(evidence)
                self.assertEqual([reason], result['issues'])
                self.assertEqual(reason, result['outcomes'][0]['reason'])
                self.assertTrue(all(row['status'] == 'passed' for row in result['outcomes'][1:]))
                row['reason'] = 'wrong'
                self.assertIn('Craft UI observed native status differs: context', self.verify(evidence)['issues'])
                row['reason'] = reason
                for record in (row, evidence[1][1][1]):
                    record['resources'][0]['id'] = 999
                self.assertIn('Craft UI exact tool conservation/endpoint differs: context', self.verify(evidence)['issues'])

    def test_active_cancellation_requires_real_early_progress_state_and_exact_materials(self):
        self.selection['cases'] = list(craft_ui.CANCEL_CASES)
        for kind in ('sp', 'mp'):
            for mode in ('native', 'toolkit'):
                self.selection.update(kind=kind, mode=mode)
                with self.subTest(kind=kind, mode=mode):
                    self.assertEqual([], self.verify()['issues'])
        self.selection.update(kind='mp', mode='toolkit')
        for key, value in [('interruptionProgress', 0), ('interruptionProgress', .251),
                           ('interruptionProgress', True), ('interruptionProgress', float('inf')),
                           ('interrupted', False), ('progressIds', [1, 2]), ('tailProgress', False),
                           ('tokenCancelled', False), ('outcomeTrace', []), ('playerId', -1)]:
            evidence = self.evidence()
            evidence[0][1][key] = value
            with self.subTest(key=key, value=value):
                self.assertTrue(self.verify(evidence)['issues'])
        for key, value in [('consumed', 1), ('outputs', 1), ('materialStates', []), ('sparePlanks', [])]:
            rows, raw = self.evidence()
            rows[1][key] = copy.deepcopy(value); raw[1][1][key] = value
            with self.subTest(authority_key=key):
                self.assertTrue(self.verify((rows, raw))['issues'])
        for key, value in [('condition', 9), ('kind', 'Base.Log'), ('uses', True), ('id', 999)]:
            rows, raw = self.evidence()
            rows[1]['materialStates'][0][key] = value; raw[1][1]['materialStates'][0][key] = value
            with self.subTest(material_key=key):
                self.assertTrue(self.verify((rows, raw))['issues'])
        rows, raw = self.evidence()
        rows[1]['outcomeTrace'][1]['token'] = '00000000-0000-0000-0000-000000000000'
        self.assertTrue(self.verify((rows, raw))['issues'])
        self.assertTrue(self.verify(extra='[CRAFT_UI_TEST] OUTCOME {}')['issues'])

    def test_cancellation_native_tail_failure_keeps_tool_conservation_and_neat_stays_in_bags(self):
        self.selection.update(cases=list(craft_ui.CANCEL_CASES), mode='native')
        rows, raw = self.evidence()
        row = rows[1]
        row.update(status='failed', reason='native-independent-tail-not-preserved', tailRead=False,
                   tailProgress=False, returnsBeforeRead=False, returnIds=[], toolsReturned=0)
        raw[1][1].update(tailRead=False, toolsReturned=0)
        for record in (row, raw[1][1]):
            for resource in record['resources']:
                resource.update(sourceCount=0, rootCount=1)
        rows[-1]['failed'] = 1
        for cancelled in (False, True):
            row['tokenCancelled'] = cancelled
            self.assertEqual(['native-independent-tail-not-preserved'], self.verify((rows, raw))['issues'])
        row['tokenCancelled'] = 1
        self.assertTrue(self.verify((rows, raw))['issues'])
        row['tokenCancelled'] = True
        for target in (rows[3], raw[5][1]):
            target['resources'][0].update(sourceCount=0, rootCount=1)
            target['toolsReturned'] = 1
        self.assertTrue(self.verify((rows, raw))['issues'])

    def test_pool_receipts_preserve_removed_identity_and_prestart_proof(self):
        self.selection['cases'] = list(craft_ui.POOL_CASES)
        for kind in ('sp', 'mp'):
            self.selection['kind'] = kind
            self.assertEqual([], self.verify()['issues'])
        for key, value in [('manualMaterialIds', [[100], [101]]), ('manualMaterialIds', [[100, 101], [100, 999]]),
                           ('poolPhaseProof', {}), ('secondAllocated', True), ('secondStarted', True),
                           ('progressIds', [1, 2]), ('consumed', 1), ('spentMaterials', [{'id': 100}]),
                           ('survivingMaterials', [{'id': 100}]), ('removedMaterials', []), ('outputPlankCounts', [True])]:
            rows, raw = self.evidence()
            rows[1][key] = copy.deepcopy(value)
            if key in craft_ui.POOL_RECEIPT_KEYS or key == 'consumed':
                raw[2][1][key] = copy.deepcopy(value)
            with self.subTest(key=key, value=value):
                self.assertTrue(self.verify((rows, raw))['issues'])
        for phase in ('secondAllocatedAtRequest', 'secondAllocatedAtRemoval', 'observedBeforeSecondAllocation'):
            rows, raw = self.evidence()
            rows[1]['poolPhaseProof'][phase] = phase != 'observedBeforeSecondAllocation'
            with self.subTest(phase=phase):
                self.assertTrue(self.verify((rows, raw))['issues'])
        for change in ('missing', 'duplicate', 'late', 'wrong-id', 'wrong-metadata'):
            rows, raw = self.evidence()
            if change == 'missing': raw.pop(1)
            elif change == 'duplicate': raw.insert(1, copy.deepcopy(raw[1]))
            elif change == 'late': raw[1], raw[2] = raw[2], raw[1]
            elif change == 'wrong-id': raw[1][1]['removedMaterials'][0]['id'] = 999
            else: raw[1][1]['removedMaterials'][0]['condition'] = 9
            with self.subTest(removal=change):
                self.assertTrue(self.verify((rows, raw))['issues'])

    def test_previous_owned_outputs_cannot_reappear_as_later_baseline(self):
        self.selection['cases'] = ['context', 'vanilla-batch']
        rows, raw = self.evidence()
        self.assertEqual([], self.verify((rows, raw))['issues'])
        raw[2][1]['baselineOutputIds'].append(raw[1][1]['outputIds'][0])
        self.assertTrue(self.verify((rows, raw))['issues'])

    def test_cancel_then_pool_does_not_retain_owned_materials_as_spares(self):
        self.selection['cases'] = ['vanilla-cancel-active', 'vanilla-missing-batch-pool']
        rows, raw = self.evidence()
        # The unrelated pre-existing spare/baseline persist; canceled owned Planks do not.
        unrelated = copy.deepcopy(raw[0][1]['sparePlanks'])
        for target in (raw[2][1], raw[4][1], rows[2]):
            target['sparePlanks'] = copy.deepcopy(unrelated)
        self.assertEqual([], self.verify((rows, raw))['issues'])
        for meta in raw[0][1]['materialMeta']:
            bad_rows, bad_raw = copy.deepcopy((rows, raw))
            for target in (bad_raw[2][1], bad_raw[4][1], bad_rows[2]):
                target['sparePlanks'].append(copy.deepcopy(meta))
                target['sparePlanks'].sort(key=lambda entry: entry['id'])
            self.assertTrue(self.verify((bad_rows, bad_raw))['issues'])
        # Previous cancellation receipts still prove survival, before fixture cleanup.
        self.assertEqual(['surviving', 'surviving'], [entry['state'] for entry in raw[1][1]['materialStates']])
        self.assertEqual([800], raw[2][1]['baselineOutputIds'])

    def test_pool_probe_is_nonvacuous_with_no_preexisting_spares(self):
        self.selection['cases'] = list(craft_ui.POOL_CASES)
        for kind in ('sp', 'mp'):
            for mode in ('native', 'toolkit'):
                self.selection.update(kind=kind, mode=mode)
                rows, raw = self.evidence()
                for row in rows[1:-1]:
                    row['sparePlanks'] = []
                for marker, value in raw:
                    if marker in ('PREPARED', 'VERIFIED'):
                        value['sparePlanks'] = []
                with self.subTest(kind=kind, mode=mode):
                    self.assertEqual([], self.verify((rows, raw))['issues'])
                    del rows[1]['introducedSpare']
                    self.assertTrue(self.verify((rows, raw))['issues'])

    def test_introduced_pool_spare_is_exact_distinct_and_removed_before_next_case(self):
        self.selection['cases'] = list(craft_ui.POOL_CASES)
        for change in ('missing', 'metadata', 'bool-id', 'selected-id', 'spare-id', 'output-id',
                       'after-pool-expanded', 'after-pool-missing', 'next-prep-retains', 'cross-case-reused'):
            rows, raw = self.evidence()
            row, removal, receipt = rows[1], raw[1][1], raw[2][1]
            if change == 'missing':
                del removal['introducedSpare']
            elif change == 'metadata':
                row['introducedSpare']['condition'] = receipt['introducedSpare']['condition'] = 9
            elif change in ('bool-id', 'selected-id', 'spare-id', 'output-id'):
                value = {'bool-id': True, 'selected-id': 100, 'spare-id': 9000, 'output-id': 5000}[change]
                for target in (row, removal, receipt):
                    target['introducedSpare']['id'] = value
            elif change == 'after-pool-expanded':
                row['manualMaterialIdsAfterRemoval'][0].append(removal['introducedSpare']['id'])
            elif change == 'after-pool-missing':
                del row['manualMaterialIdsAfterRemoval']
            elif change == 'next-prep-retains':
                raw[3][1]['sparePlanks'].append(copy.deepcopy(removal['introducedSpare']))
                rows[2]['sparePlanks'] = raw[5][1]['sparePlanks'] = copy.deepcopy(raw[3][1]['sparePlanks'])
            else:
                for target in (rows[2], raw[4][1], raw[5][1]):
                    target['introducedSpare'] = copy.deepcopy(removal['introducedSpare'])
            with self.subTest(change=change):
                self.assertTrue(self.verify((rows, raw))['issues'])

    def test_pool_native_actual_extra_output_or_second_start_is_failure_never_a_toolkit_waiver(self):
        self.selection.update(cases=list(craft_ui.POOL_CASES), mode='native')
        for outputs, allocated, started, reason in [
                (0, False, False, 'native-retained-input-effect-differs'),
                (2, False, False, 'native-retained-input-effect-differs'),
                (1, True, False, 'native-second-craft-allocated'),
                (2, True, True, 'native-second-craft-allocated')]:
            rows, raw = self.evidence()
            rows[1].update(status='failed', reason=reason, secondAllocated=allocated, secondStarted=started,
                           progressIds=[1, 2] if started else [1])
            for target in (rows[1], raw[2][1]):
                target.update(outputs=outputs, outputIds=list(range(5000, 5000 + outputs)), outputPlankCounts=[1] * outputs)
            rows[-1]['failed'] = 1
            with self.subTest(outputs=outputs, allocated=allocated, started=started):
                self.assertEqual([reason], self.verify((rows, raw))['issues'])
                self.selection['mode'] = 'toolkit'
                for row in rows:
                    row['mode'] = 'toolkit'
                rows[0]['queueEnabled'] = True
                for row in rows[1:-1]:
                    row.update(tokenCancelled=True, sharedPerformCount=1, sharedCompleteCount=1)
                self.assertTrue(self.verify((rows, raw))['issues'])
                self.selection['mode'] = 'native'


if __name__ == '__main__':
    unittest.main()
