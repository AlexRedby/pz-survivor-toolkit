"""Small source-census checks; no installed game or Workshop is required."""
from pathlib import Path
import hashlib
import json
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
from tests.support.game_version import write_game_jar
from tools import audit_action_queue as audit
from tools.queue_checks import action_ledger as ledger


class ActionQueueAuditTests(unittest.TestCase):
    def write(self, path, text):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)

    def test_common_mod_with_future_branch_uses_active_id_and_ignores_legacy_root_lua(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory).resolve()
            mod = root / 'differently-named-folder'
            self.write(root / 'selected.ini', 'Mods=Selected\n')
            self.write(mod / 'common/mod.info', 'id=Selected\n')
            self.write(mod / '42.22/mod.info', 'id=Future\n')
            self.write(mod / 'mod.info', 'id=Legacy\n')
            for layer, action in ((mod, 'LegacyAction'), (mod / 'common', 'CurrentAction')):
                self.write(layer / 'media/lua/action.lua', action + ' = ISBaseTimedAction:derive("' + action + '")')
            roots, mods = audit.source_roots(root, None, None, root / 'selected.ini', (42, 21))
            self.assertEqual([('Selected', mod / 'common/media/lua')], roots)
            self.assertEqual('found', mods[0]['status'])
            self.assertEqual(['CurrentAction'], [row['type'] for row in audit.census(roots)])

    def test_unusable_or_ambiguous_local_sources_are_not_scanned(self):
        cases = [
            ({'Selected/42': 'Other'}, 'missing-or-ambiguous'),
            ({'one/42': 'Selected', 'two/42': 'Selected'}, 'missing-or-ambiguous'),
            ({'one/common': 'Selected', 'one/42': 'Other'}, 'different-mod-id'),
            ({'one/42.13': 'Selected', 'one/42.21': None}, 'different-mod-id'),
            ({'one/43': 'Selected'}, 'missing-compatible-version'),
        ]
        for layers, status in cases:
            with self.subTest(layers=layers), tempfile.TemporaryDirectory() as directory:
                root = Path(directory).resolve()
                self.write(root / 'selected.ini', 'Mods=Selected\n')
                for layer, identifier in layers.items():
                    (root / layer).mkdir(parents=True, exist_ok=True)
                    if identifier:
                        self.write(root / layer / 'mod.info', 'id=' + identifier + '\n')
                roots, mods = audit.source_roots(root, None, None, root / 'selected.ini', (42, 21))
                self.assertEqual([], roots)
                self.assertEqual(status, mods[0]['status'])

    def test_workshop_metadata_is_used_when_local_folder_name_is_misleading(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory).resolve()
            self.write(root / 'selected.ini', 'Mods=Selected\nWorkshopItems=123\n')
            self.write(root / 'Selected/42/mod.info', 'id=Other\n')
            mod = root / 'workshop/123/mods/folder/42'
            self.write(mod / 'mod.info', 'id=Selected\n')
            roots, mods = audit.source_roots(root, None, root / 'workshop', root / 'selected.ini', (42, 21))
            self.assertEqual([('Selected', mod / 'media/lua')], roots)
            self.assertEqual('found', mods[0]['status'])

    def test_source_census_inheritance_and_comments(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "actions.lua").write_text('''
ISBaseTimedAction = ISBaseObject:derive("ISBaseTimedAction")
Later = Parent:derive("Later")
Parent = ISBaseTimedAction:derive("Parent")
-- Ignored = Parent:derive("Ignored")
Widget = ISPanel:derive("Widget")
''')
            rows = audit.census([("native", root)])
            self.assertEqual({row["type"] for row in rows}, {"Parent", "Later"})
            self.assertTrue(all(len(row["sha256"]) == 64 for row in rows))

    def test_selected_version_replaces_common_in_same_mod(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for layer in ("common", "42.19", "42.21", "43"):
                target = root / layer / "media/lua"
                target.mkdir(parents=True)
                (target / "action.lua").write_text('ISBaseTimedAction = X:derive("ISBaseTimedAction")\n'
                    + 'Chosen = ISBaseTimedAction:derive("' + layer + '")\n')
            layers = audit.mod_layers(root, (42, 21))
            self.assertEqual([path.name for path in layers], ["common", "42.21"])
            rows = audit.census([("mod", path / "media/lua") for path in layers])
            self.assertEqual([row["type"] for row in rows], ["42.21"])

    def test_audit_uses_the_installed_layer_or_the_current_project_target(self):
        with tempfile.TemporaryDirectory() as directory, patch.object(audit, 'registry', return_value={}):
            root = Path(directory)
            ini = root / 'selected.ini'
            self.write(ini, 'Mods=LayerProbe\nWorkshopItems=123\n')
            for layer in ('42.21', '42.22', '42.23', '42.24'):
                mod = root / 'workshop/123/mods/probe' / layer
                self.write(mod / 'mod.info', 'id=LayerProbe\n')
                self.write(mod / 'media/lua/action.lua',
                           'Probe = ISBaseTimedAction:derive("' + layer + '")')

            def chosen(native=None, **options):
                report = audit.audit(ROOT, native, root / 'workshop', ini, **options)
                return [row['type'] for row in report['actions']]

            self.assertEqual(chosen(), ['42.23'])
            native = root / 'media/lua'
            native.mkdir(parents=True)
            self.assertEqual(chosen(native), ['42.23'])
            jar = root / 'projectzomboid.jar'
            self.write(jar, 'unreadable')
            # An explicit version also works with a preserved, source-only tree.
            self.assertEqual(chosen(native, version=(42, 21)), ['42.21'])
            with self.assertRaisesRegex(ValueError, 'Cannot determine engine'):
                chosen(native)
            write_game_jar(root, minor=22)
            self.assertEqual(chosen(native), ['42.22'])
            self.assertEqual(chosen(native, version=(42, 23)), ['42.23'])

    def test_missing_game_is_explicit_skip(self):
        try:
            result = audit.audit(ROOT)
        except RuntimeError as error:
            self.skipTest(str(error))
        self.assertTrue(result["native_status"].startswith("SKIP"))
        self.assertEqual(result["errors"], [])
        self.assertGreaterEqual(result["registry_types"], 278)
        self.assertTrue(all(row["game_mp"] == "not-run" for row in result["actions"]))

    def test_declaration_hints_only_include_literal_types(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            path = root / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueFixture.lua'
            self.write(path, """local x = {types = {"Left", pendingType, 'Right'}, prototypes = {"Wrong"}}
                for _, name in ipairs({'First', "Last"}) do registerNative(name) end""")
            self.assertEqual(audit.declared_behavior(root), {'Left', 'Right', 'First', 'Last'})

    def test_scoped_ledger_keeps_unregistered_and_unreviewed_routes(self):
        data = ledger.build(ROOT, {'actions': [{'type': 'SourceOnly'}]}, {'LabelOnly': {}}, {'HintOnly'}, [])
        group = data['groups']['no-run']
        for kind in ('SourceOnly', 'HintOnly', 'LabelOnly'):
            self.assertEqual(group['actions'][kind]['review'], 'review-required')
            self.assertEqual(group['actions'][kind]['registrations'], {'sp': None, 'mp': None})
        self.assertTrue(group['actions']['HintOnly']['declaration_hint'])
        for kind in ('ISFeedAnimalFromHand', 'ISMilkAnimal'):
            scenarios = {scenario for scope in group['actions'][kind]['scopes']
                         for scenario in data['scopes'][scope]['scenarios']}
            self.assertIn('mod-tool-restoration/milking-feed', scenarios)
        self.assertNotIn('mod-tool-restoration/milking-feed', data['scopes']['shearing-overlap']['scenarios'])
        for scope in data['scopes'].values():
            for name in scope['scenarios']:
                self.assertIn(name, group['scenario_evidence'])
            for name in scope['focused_tests']:
                self.assertTrue((ROOT / 'tests' / (name + '.lua')).is_file(), name)
        checks = group['scenario_evidence']['queue-recovery/untouched-consumption']['scenarios']
        self.assertEqual(checks['cancel-active']['sp/toolkit'], 'not-run')
        self.assertEqual(checks['cancel-active']['sp/native'], 'not-applicable')

    def test_observed_route_is_not_permission_or_gameplay_coverage(self):
        def capture(kind, ids, clean=True):
            return dict(selection=dict(suite='startup', kind=kind, mode='toolkit', cases=['loaded'],
                                       options=dict(queue_registry=True)),
                        functional=dict(evidence=dict(queue_registry={k: dict(types=['RuntimeOnly']) for k in ids})),
                        settings_fingerprint='example', status='passed' if clean else 'failed')
        runs = [capture('sp', ['left', 'right']), capture('mp', ['foreign'], False)]
        with patch.object(ledger, '_clean', side_effect=lambda r: r['status'] == 'passed'):
            observed = ledger.group({'suites': {}}, runs, {'SourceOnly'}, {}, set())
            unknown = observed['actions']['RuntimeOnly']
            self.assertEqual(unknown['registrations'], dict(sp=['left', 'right'], mp=None))
            self.assertEqual(unknown['review'], 'review-required')
            self.assertEqual(observed['actions']['SourceOnly']['registrations']['sp'], [])
            self.assertFalse(observed['scenario_evidence'])
            with self.assertRaisesRegex(ValueError, 'conflicting'):
                ledger.group({'suites': {}}, runs+[capture('sp', ['different'])], set(), {}, set())

    def test_distinct_pack_files_cannot_complete_each_others_control_matrix(self):
        with patch.object(ledger, 'read_run', side_effect=[('one', 1), ('two', 2)]), \
                patch.object(ledger, 'group', side_effect=lambda catalog, runs, *rest: runs):
            value = ledger.build(ROOT, {'actions': []}, {}, set(), ['first', 'second', 'first'])
        self.assertEqual(value['groups'], {'one': [1], 'two': [2]})

    def test_earned_book_and_peer_effects_do_not_fill_the_whole_bank(self):
        from tools.queue_checks.adapters import book_controls, queue_transfer_peers
        catalog = {'suites': {**book_controls.definitions(), **queue_transfer_peers.definitions()}}

        def capture(suite, cases, clients, **options):
            selection = dict(kind='mp', mode='toolkit', suite=suite, mods=book_controls.MODS,
                             cases=cases, options=dict(mp_host=True, **options))
            coverage = [dict(kind='mp', mode='toolkit', actor='client' + str(actor), suite=suite,
                             case=case, status='passed', outcome=dict(effectsVerified=True, serverAuthorityVerified=True))
                        for case in cases for actor in range(1, clients + 1)]
            return dict(status='passed', selection=selection, functional=dict(status='passed'), coverage=coverage,
                        provenance=dict(verified=True), runtime=dict(status='clean'), execution_issues=[], execution={}, run='/')

        def scenarios(run, action):
            key = run['selection']['suite'] + '/' + action
            return ledger._evidence(catalog, [run])[key]['scenarios']

        with patch.object(ledger.report, 'execution_issues', return_value=[]):
            books = capture('book-controls', ['worn-bag.move-equip', 'world.move-equip'], 1,
                            book_controls=True, precise_timing=True, equipment_loan_profile=True)
            rows = scenarios(books, 'source-bound-book-controls')
            self.assertEqual(rows['move-independent']['mp/toolkit'], 'passed')
            self.assertEqual(rows['move-independent']['mp/native'], 'not-applicable')
            self.assertEqual(rows['return-items']['mp/toolkit'], 'passed')
            self.assertEqual(rows['cancel-active']['mp/toolkit'], 'not-run')
            self.assertEqual(rows['success-queued']['mp/toolkit'], 'not-run')
            books['coverage'].pop()
            self.assertEqual(scenarios(books, 'source-bound-book-controls')['move-independent']['mp/toolkit'], 'not-run')

            peers = capture('queue-transfer-peers', ['disjoint-returns', 'shared-capacity', 'contested-pickup'], 2,
                            peer_contention_cost=True)
            rows = scenarios(peers, 'peer-transfers')
            self.assertEqual(rows['multiplayer-contention']['mp/toolkit'], 'passed')
            self.assertEqual(rows['capacity']['mp/toolkit'], 'passed')
            self.assertEqual(rows['success-queued']['mp/toolkit'], 'not-run')
            self.assertEqual(scenarios(peers, 'independent-pickup')['multiplayer-contention']['mp/toolkit'], 'not-run')
            peers['coverage'].pop()
            self.assertEqual(scenarios(peers, 'peer-transfers')['multiplayer-contention']['mp/toolkit'], 'partial')

    def test_pass_requires_menu_host_clean_runtime_and_exact_verified_outcomes(self):
        from tools.queue_checks.adapters import food_cooling as cooling
        catalog = {'suites': cooling.definitions()}
        selected = dict(kind='mp', mode='toolkit', suite=cooling.SUITE, mods=cooling.MODS,
                        cases=[cooling.REPLACEMENT], options={'mp_host': True})
        case = dict(kind='mp', mode='toolkit', actor='client1', suite=cooling.SUITE, case=cooling.REPLACEMENT,
                    status='passed', outcome=dict(effectsVerified=True, tailCompleted=True, pendingEditsVerified=True))
        value = dict(status='passed', selection=selected, functional=dict(status='passed'), coverage=[case],
                     provenance=dict(verified=True), runtime=dict(status='clean'), execution_issues=[], execution={}, run='/')
        def scenarios():
            return ledger._evidence(catalog, [value])['food-cooling/world-food-replacement']['scenarios']
        with patch.object(ledger.report, 'execution_issues', return_value=[]):
            self.assertEqual(scenarios()['replaced-target']['mp/toolkit'], 'passed')
            self.assertEqual(scenarios()['return-items']['mp/native'], 'not-run')
            self.assertEqual(scenarios()['move-dependent']['mp/native'], 'not-applicable')
            self.assertEqual(scenarios()['server-authority']['mp/toolkit'], 'missing-evidence')
            case['outcome']['tailCompleted'] = 1
            self.assertEqual(scenarios()['replaced-target']['mp/toolkit'], 'missing-evidence')
            value['runtime']['status'] = 'background-only'
            self.assertEqual(scenarios()['move-dependent']['mp/toolkit'], 'needs-review')
            value['runtime']['status'] = 'clean'
            selected['options']['mp_host'] = False
            self.assertEqual(scenarios()['move-dependent']['mp/toolkit'], 'needs-review')

    def test_report_cannot_add_routes_or_outcomes_to_a_sealed_capture(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory).resolve()
            selection = dict(suite='startup', kind='sp', mode='toolkit', mods=['PZSurvivorToolkit'],
                             options={'queue_registry': True})
            inputs = dict(mods={}, game_inputs=dict(trees={}))
            fingerprint = hashlib.sha256(json.dumps(inputs, sort_keys=True).encode()).hexdigest()
            files = {'selection.json': selection, 'settings-fingerprint.json': dict(inputs=inputs, sha256=fingerprint)}
            for name, value in files.items():
                self.write(root/name, json.dumps(value))
            self.write(root/'snapshot-hashes.json', json.dumps({f: ledger.provenance.digest(root/f) for f in files}))
            self.write(root/'execution.json', '{}')
            observed = dict(status='passed', evidence={'queue_registry': {'original': {'types': ['A']}}})
            run = dict(run=str(root), selection=selection, execution={}, settings_fingerprint=fingerprint,
                       functional=observed, coverage=[dict(verified=True)])
            path = root/'report.json'
            self.write(path, json.dumps(run))
            with patch.object(ledger.provenance, 'observation_issues', return_value=[]), \
                    patch.object(ledger, '_clean', return_value=True), \
                    patch.object(ledger.report, 'audit_logs', return_value={}), \
                    patch.object(ledger.report, 'functional', return_value=(observed, run['coverage'])):
                self.assertEqual(ledger.read_run(path, {})[1], run)
                for change in (dict(coverage=[dict(verified=1)]),
                               dict(functional=dict(status='passed', evidence={'queue_registry': {}})),
                               dict(execution={'changed': True})):
                    self.write(path, json.dumps({**run, **change}))
                    with self.assertRaises(ValueError):
                        ledger.read_run(path, {})


if __name__ == "__main__":
    unittest.main()
