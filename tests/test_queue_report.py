"""Structured reports fail closed on incomplete or incomparable native evidence."""
import copy
import sys
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch


ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / 'tools'))
from queue_checks import report
from tests.test_queue_health_placement import health_logs


class ViewportEvidenceTests(unittest.TestCase):
    def test_optimizer_requires_measured_owned_logical_and_framebuffer_contract(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            selection = {'suite': 'health', 'kind': 'sp', 'window_size': [1600, 900],
                         'options': {'optimizer_archive': '/explicit/reviewed.zip'}}
            (root / 'execution.json').write_text(json.dumps({'processes': {'client1': {'pid': 123}}}))
            path = root / 'client1-launch.log'
            sha = 'da78691b554a0341827f841abc73a34b776ecf0fde845b15703cb855a8847d57'
            prefix = '[QUEUE_TEST] WINDOW_ROUTED pid=123 glfw=456 mode=aerospace\n'
            size = '[QUEUE_TEST] WINDOW_SIZE width=3200 height=1800\n'
            receipt = ('[QUEUE_TEST] WINDOW_VIEWPORT pid=123 glfw=456 contract=framebuffer '
                       f'display_sha256={sha} window=1600x900 framebuffer=3200x1800 '
                       'display=3200x1800 core=3200x1800\n')
            path.write_text(prefix + size + receipt)
            result = report.window_size_evidence(root, selection)
            self.assertFalse(result['issues'])
            self.assertEqual(result['observed']['client1'], [3200, 1800])
            self.assertEqual(result['geometry']['client1'][0]['logical'], [1600, 900])
            # No scale factor is assumed: only actual measured relationships matter.
            path.write_text((prefix + size + receipt).replace('3200', '2400').replace('1800', '1350'))
            self.assertFalse(report.window_size_evidence(root, selection)['issues'])
            for changed in ('', receipt + receipt, receipt.replace('pid=123', 'pid=999'),
                            receipt.replace('glfw=456', 'glfw=999'), receipt.replace('window=1600', 'window=800'),
                            receipt.replace('framebuffer=3200x1800', 'framebuffer=1600x900'),
                            receipt.replace('display=3200', 'display=1600'), receipt.replace('core=3200', 'core=1600'),
                            receipt.replace(sha, '0'*64), receipt.replace('contract=framebuffer', 'contract=logical')):
                with self.subTest(receipt=changed):
                    path.write_text(prefix + size + changed)
                    self.assertTrue(report.window_size_evidence(root, selection)['issues'])
            path.write_text(size + receipt)
            self.assertTrue(report.window_size_evidence(root, selection)['issues'], 'unrouted observation accepted')
            path.write_text(prefix + size + receipt)
            (root / 'execution.json').unlink()
            self.assertTrue(report.window_size_evidence(root, selection)['issues'], 'missing process proof accepted')

    def test_archive_free_stage_benchmark_requires_current_display_and_owned_window(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            current = {'suite': 'optimizer-benchmark', 'kind': 'sp', 'window_size': [1600, 900],
                       'options': {'optimizer_enabled': False, 'stage_profile': True}}
            legacy = dict(current, options={**current['options'], 'optimizer_archive': '/explicit/reviewed.zip'})
            unrelated = dict(current, suite='health')
            (root / 'execution.json').write_text(json.dumps({'processes': {'client1': {'pid': 123}}}))
            path = root / 'client1-launch.log'
            size = '[QUEUE_TEST] WINDOW_SIZE width=1600 height=900\n'
            routed = '[QUEUE_TEST] WINDOW_ROUTED pid=123 glfw=456 mode=aerospace\n'
            sha = '3b49c8639b52dcfe11daa70c3d397ea8b55c22fb09b9ede2f7b523fee3b7b525'
            viewport = ('[QUEUE_TEST] WINDOW_VIEWPORT pid=123 glfw=456 contract=logical '
                        f'display_sha256={sha} window=1600x900 framebuffer=3200x1800 '
                        'display=1600x900 core=1600x900\n')
            path.write_text(size + routed + viewport)
            self.assertFalse(report.window_size_evidence(root, current)['issues'])
            self.assertTrue(report.window_size_evidence(root, legacy)['issues'])
            path.write_text(size + routed + viewport.replace('glfw=456', 'glfw=789'))
            self.assertTrue(report.window_size_evidence(root, current)['issues'])
            path.write_text(size)
            self.assertTrue(report.window_size_evidence(root, current)['issues'])
            self.assertFalse(report.window_size_evidence(root, unrelated)['issues'])

    def test_only_explicit_native_benchmark_accepts_exact_native_logical_contract(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            selection = {'suite': 'optimizer-benchmark', 'kind': 'sp', 'window_size': [1600, 900],
                         'options': {'optimizer_archive': '/explicit/reviewed.zip', 'optimizer_enabled': False}}
            (root / 'execution.json').write_text(json.dumps({'processes': {'client1': {'pid': 123}}}))
            path = root / 'client1-launch.log'
            sha = '15a0c0a3646d4340cd96c47d143a5605bfbae7543410ddaa018e83f45ae1a578'
            prefix = '[QUEUE_TEST] WINDOW_ROUTED pid=123 glfw=456 mode=aerospace\n'
            size = '[QUEUE_TEST] WINDOW_SIZE width=1600 height=900\n'
            receipt = ('[QUEUE_TEST] WINDOW_VIEWPORT pid=123 glfw=456 contract=logical '
                       f'display_sha256={sha} window=1600x900 framebuffer=1600x900 '
                       'display=1600x900 core=1600x900\n')
            path.write_text(prefix + size + receipt)
            result = report.window_size_evidence(root, selection)
            self.assertFalse(result['issues'])
            self.assertEqual(result['geometry']['client1'][0]['contract'], 'logical')
            self.assertIn('cannot be accepted as a performance comparison', result['limits'][0])
            # Preserve measured physical pixels even when native Display/Core use logical pixels.
            path.write_text(prefix + size + receipt.replace('framebuffer=1600x900', 'framebuffer=3200x1800'))
            result = report.window_size_evidence(root, selection)
            self.assertFalse(result['issues'])
            self.assertEqual(result['geometry']['client1'][0]['framebuffer'], [3200, 1800])
            for changed in ('', receipt + receipt, receipt.replace('pid=123', 'pid=999'),
                            receipt.replace('glfw=456', 'glfw=999'), receipt.replace('window=1600', 'window=800'),
                            receipt.replace('framebuffer=1600x900', 'framebuffer=0x900'),
                            receipt.replace('display=1600', 'display=3200'), receipt.replace('core=1600', 'core=3200'),
                            receipt.replace(sha, '0'*64), receipt.replace('contract=logical', 'contract=framebuffer')):
                with self.subTest(receipt=changed):
                    path.write_text(prefix + size + changed)
                    self.assertTrue(report.window_size_evidence(root, selection)['issues'])
            path.write_text(size + receipt)
            self.assertTrue(report.window_size_evidence(root, selection)['issues'])
            path.write_text(prefix + size + receipt)
            for flag in (True, None, 'false', 0):
                changed = copy.deepcopy(selection)
                changed['options']['optimizer_enabled'] = flag
                with self.subTest(flag=flag):
                    self.assertTrue(report.window_size_evidence(root, changed)['issues'])
            changed = copy.deepcopy(selection)
            changed['suite'] = 'health'
            self.assertTrue(report.window_size_evidence(root, changed)['issues'])
            (root / 'execution.json').unlink()
            self.assertTrue(report.window_size_evidence(root, selection)['issues'])

    def test_all_clients_need_one_matching_startup_size(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            selection = {'suite': 'health', 'kind': 'mp', 'window_size': [1920, 1080]}
            for role in ('client1', 'client2'):
                (root / (role + '-launch.log')).write_text('[QUEUE_TEST] WINDOW_SIZE width=1920 height=1080\n')
            evidence = report.window_size_evidence(root, selection)
            self.assertFalse(evidence['issues'])
            self.assertEqual(evidence['observed'], {'client1': [1920, 1080], 'client2': [1920, 1080]})
            for text in ('', '[QUEUE_TEST] WINDOW_SIZE width=1280 height=720\n',
                         '[QUEUE_TEST] WINDOW_SIZE width=1920 height=1080\n' * 2):
                with self.subTest(text=text):
                    (root / 'client2-launch.log').write_text(text)
                    self.assertTrue(report.window_size_evidence(root, selection)['issues'])

    def test_declared_native_rejoin_requires_exactly_two_matching_guest_starts(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            selection = {'suite': 'warehouse-manifest', 'cases': ['persist-seed'], 'kind': 'mp',
                         'mode': 'toolkit', 'clients': 2, 'languages': ['EN', 'RU'],
                         'options': {'mp_host': True}, 'window_size': [1280, 900]}
            marker = '[QUEUE_TEST] WINDOW_SIZE width=1280 height=900\n'
            (root / 'client1-launch.log').write_text(marker)
            guest = root / 'client2-launch.log'
            guest.write_text(marker * 2)
            evidence = report.window_size_evidence(root, selection)
            self.assertFalse(evidence['issues'])
            self.assertEqual([[1280, 900], [1280, 900]], evidence['startup_observations']['client2'])
            self.assertEqual([1280, 900], evidence['observed']['client2'])
            for count in (0, 1, 3):
                guest.write_text(marker * count)
                with self.subTest(count=count):
                    self.assertTrue(report.window_size_evidence(root, selection)['issues'])
            wrong = '[QUEUE_TEST] WINDOW_SIZE width=1280 height=720\n'
            for markers in (marker + wrong, wrong + marker):
                guest.write_text(markers)
                with self.subTest(markers=markers):
                    self.assertTrue(report.window_size_evidence(root, selection)['issues'])
            guest.write_text(marker * 2)
            (root / 'client1-launch.log').write_text(marker * 2)
            self.assertTrue(report.window_size_evidence(root, selection)['issues'], 'owner inherited guest rejoin allowance')
            (root / 'client1-launch.log').write_text(marker)
            for changes in ({'cases': ['persist-reload']}, {'cases': ['snapshot']}, {'cases': ['persist-seed', 'snapshot']},
                            {'suite': 'health'}, {'mode': 'native'}, {'options': {'mp_host': False}},
                            {'languages': ['RU', 'EN']}):
                with self.subTest(changes=changes):
                    self.assertTrue(report.window_size_evidence(root, dict(selection, **changes))['issues'])
            (root / 'client1-launch.log').write_text(marker * 2)
            self.assertTrue(report.window_size_evidence(root, dict(selection, kind='sp', clients=1))['issues'])

    def test_cart_lifecycle_rejoin_checks_both_guest_viewports_and_isolates_other_cases(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            selection = {'suite': 'wooden_cart_multiplayer', 'cases': ['lease_lifecycle'], 'kind': 'mp',
                         'mode': 'toolkit', 'clients': 2, 'languages': ['EN', 'RU'],
                         'options': {'mp_host': True}, 'window_size': [1600, 900]}
            marker = '[QUEUE_TEST] WINDOW_SIZE width=1600 height=900\n'
            host, guest = root/'client1-launch.log', root/'client2-launch.log'
            host.write_text(marker); guest.write_text(marker*2)
            evidence = report.window_size_evidence(root, selection)
            self.assertFalse(evidence['issues'])
            self.assertEqual(evidence['startup_observations']['client2'], [[1600, 900], [1600, 900]])
            for text in ('', marker, marker*3, marker+'[QUEUE_TEST] WINDOW_SIZE width=1280 height=900\n',
                         '[QUEUE_TEST] WINDOW_SIZE width=1280 height=900\n'+marker):
                guest.write_text(text)
                with self.subTest(text=text):
                    self.assertTrue(report.window_size_evidence(root, selection)['issues'])
            self.assertEqual({}, report.adapters.get(selection['suite']).window_start_counts(dict(selection, clients=True)))
            guest.write_text(marker*2); host.write_text(marker*2)
            self.assertTrue(report.window_size_evidence(root, selection)['issues'])
            host.write_text(marker)
            for changes in ({'cases': ['owner_observer_motion']}, {'cases': ['lease_lifecycle', 'owner_observer_motion']},
                            {'suite': 'wooden_cart_motion'}, {'kind': 'sp'}, {'mode': 'native'}, {'clients': 3},
                            {'languages': ['RU', 'EN']}, {'options': {'mp_host': False}},
                            {'options': {'mp_host': True, 'cart_actions': True}},
                            {'options': {'mp_host': True, 'cart_variant': 'metal-wheelbarrow'}},
                            {'options': {'mp_host': True, 'cart_wall_exit': 'front'}}):
                with self.subTest(changes=changes):
                    self.assertTrue(report.window_size_evidence(root, dict(selection, **changes))['issues'])

    def test_adapter_start_count_declaration_cannot_disable_or_misroute_viewport_checks(self):
        from types import SimpleNamespace
        selection = {'suite': 'health', 'kind': 'mp', 'window_size': [1280, 900]}
        for counts in ({'client2': 0}, {'client2': True}, {'server': 2}, {'client3': 2}, []):
            adapter = SimpleNamespace(window_start_counts=lambda selection: counts)
            with self.subTest(counts=counts), patch.object(report.adapters, 'get', return_value=adapter):
                self.assertTrue(report.window_size_evidence(Path('/unused'), selection)['issues'])

    def test_legacy_snapshot_does_not_claim_observed_size(self):
        self.assertEqual(report.window_size_evidence(Path('/unused'), {}),
                         {'expected': None, 'observed': {}, 'issues': []})


class QueueReportTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.base = Path(self.directory.name).resolve()
        self.source = self.base / "source.lua"
        self.source.write_text("real source", encoding="utf-8")
        self.catalog = {"suites": {"health": {"status": "ready", "cases": [
            {"id": "bandageApply", "producer": "menu", "capability": "effect", "kinds": ["sp", "mp"], "modes": ["toolkit", "native"]}]},
            "crafting": {"status": "not-migrated", "cases": []}}}

    def test_wrong_or_missing_viewport_prevents_otherwise_passing_report(self):
        root = self.fixture()
        selection = report.read_json(root / 'selection.json')
        selection['window_size'] = [1920, 1080]
        report.write_json(root / 'selection.json', selection)
        self.freeze(root)
        path = root / 'client1-launch.log'
        baseline = path.read_text()
        for marker, expected in [('', 'failed'),
                                 ('[QUEUE_TEST] WINDOW_SIZE width=1280 height=720\n', 'failed'),
                                 ('[QUEUE_TEST] WINDOW_SIZE width=1920 height=1080\n', 'passed')]:
            with self.subTest(marker=marker):
                path.write_text(baseline + marker)
                result = report.build_report(root, self.catalog)
                self.assertEqual(result['functional']['status'], 'passed')
                self.assertEqual(result['status'], expected)

    def test_late_case_stage_setup_failure_invalidates_report_and_comparison(self):
        root = self.fixture()
        runtime = report.read_json(root / 'runtime.json')
        runtime['fixture'] = dict(case_stages={'version': 1}, preflight={'token': 'a' * 32})
        report.write_json(root / 'runtime.json', runtime)
        log = root / 'client1-launch.log'
        def receipt(status, **fields):
            return '[QUEUE_CASE_STAGE] ' + json.dumps(dict(token='a' * 32, suite='health', role='client1',
                case='bandageApply', stage='setup', status=status, **fields)) + '\n'
        log.write_text(log.read_text() + receipt('started') + receipt('failed', reason='late fixture failure'))
        self.freeze(root)
        value = report.build_report(root, self.catalog)
        self.assertEqual('failed', value['status'])
        self.assertEqual('passed', value['functional']['status'])
        self.assertEqual('fixture-case-setup', value['setup_failure']['kind'])
        self.assertNotIn('setup_failure', value['execution'], 'sealed execution must not be rewritten by audit')
        control = report.build_report(self.fixture('control', mode='native'), self.catalog)
        self.assertFalse(report.compare(value, control)['compatible'])

    def digest(self, path):
        return report.hashlib.sha256(path.read_bytes()).hexdigest()

    def freeze(self, root):
        paths = [path for path in root.iterdir() if path.is_file() and path.name in
                 ("selection.json", "runtime.json", "settings-fingerprint.json", "source-manifest.json", "manifest.json", "initial-settings.json", "game-inputs.json")]
        for role in ("server", "client1", "client2"):
            for sub in ("mods", "classes", "Lua"):
                paths += [path for path in (root / role / sub).rglob("*") if path.is_file()]
        report.write_json(root / "snapshot-hashes.json", {path.relative_to(root).as_posix(): self.digest(path) for path in paths})

    def fixture(self, name="run", kind="sp", mode="toolkit", status="passed"):
        root = self.base / name
        root.mkdir()
        selection = {"schema_version": 1, "suite": "health", "kind": kind, "mode": mode, "cases": ["bandageApply"],
                     "mods": ["PZSurvivorToolkit"], "languages": ["EN"] if kind == "sp" else ["EN", "RU"], "expected_checks": 3}
        report.write_json(root / "selection.json", selection)
        report.write_json(root / "source-manifest.json", {str(self.source): self.digest(self.source)})
        report.write_json(root / "runtime.json", {"kind": kind, 'game': str(self.base / 'game')})
        report.write_json(root / 'game-inputs.json', report.game_inputs(self.base / 'game'))
        report.write_json(root / "settings-fingerprint.json", {"sha256": "a" * 64})
        report.write_json(root / "manifest.json", {"mods": []})
        report.write_json(root / "initial-settings.json", {"voiceEnable": False})
        roles = ["client1"] if kind == "sp" else ["server", "client1", "client2"]
        clients = [role for role in roles if role != "server"]
        records_by_role = {}
        readiness_by_role = {}
        for role in roles:
            for sub in ("mods", "classes", "Lua"):
                directory = root / role / sub
                directory.mkdir(parents=True)
                (directory / "input").write_text("frozen", encoding="utf-8")
            if role == "server":
                continue
            context = {"actor": role, "suite": "health", "kind": kind, "mode": mode}
            records = [dict(context, event="setup", cases=selection["cases"], expected=1,
                            queueEnabled=mode == "toolkit", nativeDurations=True, language="RU" if role == "client2" else "EN"),
                       dict(context, event="case", id="bandageApply", status=status,
                            outcome={'nativeCompletion': dict(perform=int(mode == 'toolkit'),
                                     complete=int(mode == 'toolkit' and kind == 'sp'), flush=int(mode == 'toolkit'))}),
                       dict(context, event="complete", cases=selection["cases"], expected=1,
                            performed=int(status != "skipped"), skipped=int(status == "skipped"), failed=int(status == "failed"))]
            if status == "skipped":
                records[1]["reason"] = "unsupported native prerequisite"
            markers = "".join("[QUEUE_TEST] " + marker + "\n" for marker in
                              ("VOICE_DISABLED", "DISPLAY_READY", "PREFLIGHT_COMPLETE mods=1 mode=" + mode, "TRUE_SP" if kind == "sp" else "NATIVE_CONNECTED"))
            records_by_role[role] = records
            readiness_by_role[role] = markers
        specs = {case['id']: case for case in self.catalog['suites']['health']['cases']}
        for role, text in health_logs(selection, specs, records_by_role).items():
            (root / (role + '-launch.log')).write_text(readiness_by_role.get(role, '[QUEUE_TEST] SERVER_READY\n') + text, encoding='utf-8')
        report.write_json(root / "execution.json", {"status": "completed", "processes": {
            role: {'pid': 1000 + index, 'exit_code': -15} for index, role in enumerate(roles)}})
        self.freeze(root)
        return root

    def mutate_event(self, root, event_name, **changes):
        path = root / "client1-launch.log"
        lines = path.read_text().splitlines()
        for index, line in enumerate(lines):
            if line.startswith(report.MARKER):
                event = json.loads(line[len(report.MARKER):])
                if event["event"] == event_name:
                    lines[index] = report.MARKER + json.dumps(dict(event, **changes))
        path.write_text("\n".join(lines) + "\n", encoding="utf-8")

    def test_complete_sp_and_concurrent_mp_reports_pass(self):
        for kind in ("sp", "mp"):
            with self.subTest(kind=kind):
                result = report.build_report(self.fixture(kind, kind), self.catalog)
                self.assertEqual(result["status"], "passed", result)
                self.assertEqual(len(result["coverage"]), 1 if kind == "sp" else 2)
                self.assertIn("Execution: completed", report.summary(result))
                self.assertEqual(['media/lua', 'media/scripts'], result['provenance']['game_input_trees'])
                del result['provenance']['game_input_trees']
                self.assertIn('Live game trees: unsealed (legacy report)', report.summary(result))

    def test_old_health_claims_without_centered_placement_fail(self):
        for kind in ('sp', 'mp'):
            root = self.fixture(kind, kind=kind)
            for role in ('client1', 'client2', 'server'):
                path = root / (role + '-launch.log')
                if path.exists():
                    path.write_text('\n'.join(line for line in path.read_text().splitlines()
                                              if '[HEALTH_PLACEMENT]' not in line) + '\n')
            result = report.build_report(root, self.catalog)
            with self.subTest(kind=kind):
                self.assertEqual('failed', result['functional']['status'])
                self.assertTrue(any('Health centered placement:' in issue for issue in result['functional']['issues']))

    def test_health_parent_completion_requires_exact_typed_sp_host_and_control_phases(self):
        index = 0
        for kind in ('sp', 'mp'):
            for mode in ('toolkit', 'native'):
                count = int(mode == 'toolkit')
                expected = dict(perform=count, complete=count if kind == 'sp' else 0, flush=count)
                mutations = [None, [], {}, dict(expected, stop=0)]
                for key in expected:
                    mutations += [dict(expected, **{key: value}) for value in (True, 1.0, '1', -1, expected[key] + 1)]
                    mutations.append({name: value for name, value in expected.items() if name != key})
                for phases in mutations:
                    index += 1
                    root = self.fixture('health-phases-' + str(index), kind, mode)
                    self.mutate_event(root, 'case', outcome={'nativeCompletion': phases})
                    result = report.build_report(root, self.catalog)
                    with self.subTest(kind=kind, mode=mode, phases=phases):
                        self.assertEqual(result['functional']['status'], 'failed')
                        self.assertTrue(any('native medical completion phases differ' in issue for issue in result['functional']['issues']))
        for outcome in (None, [], {}, {'nativeCompletion': None}):
            index += 1
            root = self.fixture('health-outcome-' + str(index))
            self.mutate_event(root, 'case', outcome=outcome)
            self.assertEqual(report.build_report(root, self.catalog)['functional']['status'], 'failed')

    def test_missing_native_input_seal_or_added_input_cannot_pass_report(self):
        for change in ('legacy', 'added'):
            root = self.fixture(change)
            if change == 'legacy':
                (root / 'game-inputs.json').unlink()
                self.freeze(root)
            else:
                script = self.base / 'game/media/scripts/added.txt'
                script.parent.mkdir(parents=True)
                script.write_text('module Changed {}\n')
            with self.subTest(change=change):
                result = report.build_report(root, self.catalog)
                self.assertEqual('failed', result['status'])
                self.assertFalse(result['provenance']['verified'])

    def test_setup_identity_settings_and_case_list_are_required(self):
        changes = [{"actor": "client2"}, {"suite": "wrong"}, {"mode": "native"}, {"kind": "mp"},
                   {"cases": []}, {"queueEnabled": False}, {"nativeDurations": False}, {"language": "RU"}]
        for index, values in enumerate(changes):
            root = self.fixture(str(index))
            self.mutate_event(root, "setup", **values)
            with self.subTest(values=values):
                self.assertEqual(report.build_report(root, self.catalog)["functional"]["status"], "failed")
        root = self.fixture("no-setup")
        path = root / "client1-launch.log"
        path.write_text("\n".join(line for line in path.read_text().splitlines() if '"event": "setup"' not in line))
        self.assertEqual(report.build_report(root, self.catalog)["status"], "failed")

    def test_wrong_actual_patient_or_receipt_error_fails(self):
        root = self.fixture(kind="mp")
        path = root / "server-launch.log"
        text = path.read_text()
        for invalid in (text.replace("patient=client2", "patient=client1"), text.replace("error=nil", "error=unexpected")):
            path.write_text(invalid)
            self.assertEqual(report.build_report(root, self.catalog)["functional"]["status"], "failed")

    def test_inventory_treatment_requires_exact_self_patient_receipt(self):
        self.catalog["suites"]["health"]["cases"][0]["producer"] = "inventory"
        for mode in ("native", "toolkit"):
            root = self.fixture(mode, kind="mp", mode=mode)
            path = root / "server-launch.log"
            receipts = ["[QUEUE_TEST] HEALTH_AUTH_RECEIPT " + role
                        + " phase=bandageApply ok=true patient=" + role + " error=nil\n"
                        for role in ("client1", "client2")]
            valid = path.read_text()
            path.write_text(valid)
            self.assertEqual(report.build_report(root, self.catalog)["functional"]["status"], "passed")
            for invalid in (valid.replace("patient=client1", "patient=client2"),
                            valid.replace("error=nil", "error=unexpected"), valid + receipts[0]):
                with self.subTest(mode=mode, receipt=invalid):
                    path.write_text(invalid)
                    self.assertEqual(report.build_report(root, self.catalog)["functional"]["status"], "failed")

    def test_native_only_skip_is_honest_but_not_a_supported_capability(self):
        self.catalog["suites"]["health"]["cases"][0]["modes"] = ["toolkit"]
        root = self.fixture(mode="native", status="skipped")
        result = report.build_report(root, self.catalog)
        self.assertEqual(result["functional"]["status"], "passed")
        row = next(row for row in report.matrix(self.catalog, [result])["rows"] if row.get("mode") == "native")
        self.assertEqual(row["status"], "unsupported")

    def test_case_and_complete_identity_counters_cases_and_order_are_checked(self):
        changes = [("case", {"actor": "wrong"}), ("case", {"suite": "wrong"}), ("complete", {"mode": "native"}),
                   ("complete", {"cases": []}), ("complete", {"performed": 2}), ("complete", {"performed": True})]
        for index, (name, values) in enumerate(changes):
            root = self.fixture(str(index))
            self.mutate_event(root, name, **values)
            with self.subTest(name=name, values=values):
                self.assertEqual(report.build_report(root, self.catalog)["status"], "failed")
        root = self.fixture("order")
        path = root / "client1-launch.log"
        lines = path.read_text().splitlines()
        complete = next(line for line in lines if '"event": "complete"' in line)
        lines.remove(complete)
        lines.insert(0, complete)
        path.write_text("\n".join(lines))
        self.assertEqual(report.build_report(root, self.catalog)["status"], "failed")

    def test_error_event_fails_and_performed_includes_failed_cases(self):
        root = self.fixture(status="failed")
        result = report.build_report(root, self.catalog)
        self.assertEqual(result["status"], "failed")
        self.assertFalse(any("completion counters" in issue for issue in result["functional"]["issues"]))
        root = self.fixture("error")
        self.mutate_event(root, "case", event="error", reason="deadline")
        self.assertEqual(report.build_report(root, self.catalog)["status"], "failed")

    def test_manifest_rejects_empty_missing_metadata_extra_and_escaped_files(self):
        root = self.fixture()
        self.assertEqual(report.verify_manifest(root, "snapshot-hashes.json"), [])
        manifest = report.read_json(root / "snapshot-hashes.json")
        (root / "client1/mods/extra.lua").write_text("new behavior")
        self.assertTrue(any("file set" in error for error in report.verify_manifest(root, "snapshot-hashes.json")))
        (root / "client1/mods/extra.lua").unlink()
        del manifest["selection.json"]
        manifest["../source.lua"] = self.digest(self.source)
        report.write_json(root / "snapshot-hashes.json", manifest)
        errors = report.verify_manifest(root, "snapshot-hashes.json")
        self.assertTrue(any("metadata missing" in error for error in errors))
        self.assertTrue(any("escapes run" in error for error in errors))
        report.write_json(root / "source-manifest.json", {})
        self.assertTrue(report.verify_manifest(root, "source-manifest.json", True))

    def test_execution_failed_or_missing_cannot_be_hidden_by_passing_logs(self):
        root = self.fixture()
        report.write_json(root / "execution.json", {"status": "failed", "error": "display guard stopped"})
        result = report.build_report(root, self.catalog)
        self.assertEqual(result["functional"]["status"], "passed")
        self.assertEqual(result["status"], "failed")
        self.assertIn("display guard stopped", report.summary(result))
        (root / "execution.json").unlink()
        self.assertEqual(report.build_report(root, self.catalog)["status"], "failed")

    def test_completed_execution_requires_all_stopped_direct_process_records(self):
        for kind in ('sp', 'mp'):
            root = self.fixture(kind, kind=kind)
            valid = report.read_json(root / 'execution.json')
            invalid = [None, [], {}, {'processes': valid['processes']}, dict(valid, status=None), dict(valid, status=True),
                       {'status': 'completed'}, dict(valid, processes=None),
                       dict(valid, processes=[]), dict(valid, processes={}),
                       dict(valid, processes=dict(valid['processes'], unexpected={'pid': 2000, 'exit_code': 0}))]
            for role in valid['processes']:
                missing = copy.deepcopy(valid)
                del missing['processes'][role]
                invalid.append(missing)
                for process in (None, [], {}, {'pid': None, 'exit_code': 0}, {'pid': True, 'exit_code': 0},
                                {'pid': 0, 'exit_code': 0}, {'pid': -1, 'exit_code': 0}, {'pid': 1000},
                                {'pid': 1000, 'exit_code': None}, {'pid': 1000, 'exit_code': False}):
                    altered = copy.deepcopy(valid)
                    altered['processes'][role] = process
                    invalid.append(altered)
            for execution in invalid:
                with self.subTest(kind=kind, execution=execution):
                    report.write_json(root / 'execution.json', execution)
                    result = report.build_report(root, self.catalog)
                    self.assertEqual('failed', result['status'])
                    self.assertTrue(result['execution_issues'])
                    self.assertIn(result['execution_issues'][0], report.summary(result))
                    self.assertEqual(execution, report.read_json(root / 'execution.json'))

    def test_abnormal_exit_cannot_pass_after_successful_fixture_completion(self):
        for kind in ('sp', 'mp'):
            root = self.fixture(kind, kind=kind)
            execution = report.read_json(root / 'execution.json')
            for role in execution['processes']:
                for code in (1, 139, -11, -6):
                    with self.subTest(kind=kind, role=role, code=code):
                        altered = copy.deepcopy(execution)
                        altered['processes'][role]['exit_code'] = code
                        report.write_json(root / 'execution.json', altered)
                        result = report.build_report(root, self.catalog)
                        self.assertEqual(result['functional']['status'], 'passed')
                        self.assertEqual(result['status'], 'failed')
                        self.assertTrue(any('unexpected process exit code' in issue for issue in result['execution_issues']))
                        cells = [r for r in report.matrix(self.catalog, [result])['rows'] if r.get('kind') == kind and r['mode'] == 'toolkit']
                        self.assertEqual(cells[0]['status'], 'failed')
            for code in (0, -15, -9, 143, 137):
                with self.subTest(kind=kind, normal_exit=code):
                    altered = copy.deepcopy(execution)
                    for process in altered['processes'].values():
                        process['exit_code'] = code
                    report.write_json(root / 'execution.json', altered)
                    self.assertEqual(report.build_report(root, self.catalog)['status'], 'passed')

    def test_host_server_requires_owned_parent_cache_and_empty_cleanup_audit(self):
        root = self.fixture(kind='mp')
        selection = report.read_json(root / 'selection.json')
        selection['options'] = {'mp_host': True}
        report.write_json(root / 'selection.json', selection)
        self.freeze(root)
        valid = report.read_json(root / 'execution.json')
        valid['processes']['server'] = {'pid': 2000, 'parent_role': 'client1', 'cache': str(root / 'client1')}
        valid['host_cleanup'] = {'remaining_pids': []}
        report.write_json(root / 'execution.json', valid)
        result = report.build_report(root, self.catalog)
        self.assertEqual('passed', result['status'], result)
        self.assertEqual(valid, result['execution'])
        self.assertEqual('passed', next(row for row in report.matrix(self.catalog, [result])['rows']
                                       if row.get('kind') == 'mp' and row.get('mode') == 'toolkit')['status'])
        invalid = []
        missing = copy.deepcopy(valid)
        del missing['host_cleanup']
        invalid.append(missing)
        for cleanup in (None, [], {}, {'remaining_pids': None}, {'remaining_pids': False}, {'remaining_pids': [2000]}):
            invalid.append(dict(valid, host_cleanup=cleanup))
        for changes in ({'parent_role': None}, {'parent_role': 'client2'}, {'cache': None},
                        {'cache': str(self.base / 'unowned-cache')}, {'pid': True}):
            altered = copy.deepcopy(valid)
            altered['processes']['server'].update(changes)
            invalid.append(altered)
        altered = copy.deepcopy(valid)
        del altered['processes']['client1']['exit_code']
        invalid.append(altered)
        for execution in invalid:
            with self.subTest(execution=execution):
                report.write_json(root / 'execution.json', execution)
                result = report.build_report(root, self.catalog)
                self.assertEqual('failed', result['status'])
                self.assertTrue(result['execution_issues'])
        selection['options']['mp_host'] = False
        report.write_json(root / 'selection.json', selection)
        report.write_json(root / 'execution.json', valid)
        self.freeze(root)
        self.assertEqual('failed', report.build_report(root, self.catalog)['status'])

    def test_audit_keeps_preamble_errors_and_deduplicates_mirrors_with_counts(self):
        root = self.fixture()
        path = root / "client1-launch.log"
        path.write_text("java.lang.IllegalStateException: preamble\nLOG  : General > normal\n")
        self.assertEqual(len(report.audit_log(path, root / "client1")[0]), 1)
        error = "ERROR : General > failed native action\njava.lang.RuntimeException: cause\n at fixture.run(Fixture.java:12)\n"
        path.write_text(error * 2)
        (root / "client1/console.txt").write_text(error * 2)
        logs = root / "client1/Logs"
        logs.mkdir()
        (logs / "DebugLog.txt").write_text(error)
        result = report.audit_logs(root, ["client1"])["client1"]
        self.assertEqual(result["error_count"], 2)
        self.assertEqual(len(result["issues"]), 1)

    def test_missing_server_logs_fail_even_when_all_cases_were_skipped(self):
        root = self.fixture(kind="mp", status="skipped")
        (root / "server-launch.log").unlink()
        result = report.build_report(root, self.catalog)
        self.assertEqual(result["functional"]["status"], "failed")
        self.assertEqual(result["runtime"]["status"], "unavailable")
        self.assertEqual(result["status"], "failed")

    def test_general_logger_embedded_errors_remain_visible_and_mirrors_keep_counts(self):
        root = self.fixture()
        error = ('LOG  : General      f:0 st:0> ERROR: template "VVA_StepVan_Decor_Trunk" '
                 'not found in: media/scripts/generated/vehicles/vehicle_stepvan.txt\n')
        original = (root / 'client1-launch.log').read_text()
        (root / 'client1-launch.log').write_text(error * 2 + original)
        (root / 'client1/console.txt').write_text(error * 2)
        logs = root / 'client1/Logs'
        logs.mkdir()
        (logs / 'DebugLog.txt').write_text('[20-10-26 12:00:00.000] ' + error.rstrip() + '.\n')
        result = report.build_report(root, self.catalog)
        self.assertEqual(result['functional']['status'], 'passed')
        self.assertEqual(result['status'], 'needs-review')
        self.assertEqual(result['runtime']['status'], 'unclassified-errors')
        audit = result['runtime']['roles']['client1']
        self.assertEqual(audit['error_count'], 2)
        self.assertEqual(audit['unclassified_count'], 2)
        self.assertEqual(len(audit['issues']), 1)
        self.assertIn('VVA_StepVan_Decor_Trunk', audit['issues'][0]['message'])
        path = root / 'non-errors.log'
        path.write_text('LOG : General > Loading error messages: ERROR: example\n'
                        'LOG : General > [fixture] expected ERROR: example\n'
                        'LOG : Lua > print("ERROR: example")\n')
        self.assertEqual(report.audit_log(path, root / 'client1')[0], [])

    def test_native_duplicate_item_stdout_and_debug_log_mirror_require_review(self):
        root = self.fixture(kind='mp')
        path = root / 'client2-launch.log'
        message = 'Error: Dupe item ID. id = -314'
        with path.open('a') as log:
            log.write('LOG  : Network > received packet\n' + (message + '\n') * 2)
        mirror = root / 'client2/console.txt'
        mirror.write_text('[12-11-26 13:15:00.000] LOG  : General      f:81> ' + message + '.\n')
        mirrored, = report.audit_log(mirror, root / 'client2')[0]

        result = report.build_report(root, self.catalog)
        self.assertEqual(result['functional']['status'], 'passed')
        self.assertEqual(result['runtime']['status'], 'unclassified-errors')
        self.assertEqual(result['status'], 'needs-review')
        audit = result['runtime']['roles']['client2']
        self.assertEqual(audit['error_count'], 2)
        self.assertEqual(audit['unclassified_count'], 2)
        issue, = audit['issues']
        self.assertEqual(issue['count'], 2)
        self.assertEqual(issue['fingerprint'], mirrored['fingerprint'])
        self.assertEqual(issue['category'], 'native')
        self.assertEqual(issue['message'].rstrip('.'), message)
        source_line = Path(issue['file']).read_text().splitlines()[issue['line'] - 1]
        self.assertIn(message, source_line)

        path.write_text(f'LOG : Lua > {message}\n'
                        f'LOG : General > expected {message}\n'
                        f'{message} in the test description\n')
        self.assertEqual(report.audit_log(path, root / 'client2')[0], [])

    def test_matching_controls_compare_and_unsafe_or_incomplete_controls_do_not(self):
        current = report.build_report(self.fixture("toolkit"), self.catalog)
        control = report.build_report(self.fixture("native", mode="native"), self.catalog)
        self.assertTrue(report.compare(current, control)["compatible"])
        crashed = copy.deepcopy(control["execution"])
        crashed["processes"]["client1"]["exit_code"] = 1
        changes = [("settings_fingerprint", "b" * 64), ("execution", {"status": "failed"}), ("execution", crashed),
                   ("provenance", {"verified": False}), ("functional", {"status": "failed"})]
        for key, value in changes:
            altered = dict(control, **{key: value})
            with self.subTest(key=key):
                self.assertFalse(report.compare(current, altered)["compatible"])
        altered = copy.deepcopy(control)
        altered["runtime"]["microphone"] = True
        self.assertFalse(report.compare(current, altered)["compatible"])
        altered = copy.deepcopy(control)
        altered["coverage"][0]["status"] = "skipped"
        self.assertFalse(report.compare(current, altered)["compatible"])

    def test_control_with_missing_stopped_process_evidence_cannot_be_accepted(self):
        root = self.fixture('toolkit')
        native = self.fixture('native', mode='native')
        report.write_json(native / 'execution.json', {'status': 'completed'})
        control = report.build_report(native, self.catalog)
        result = report.build_report(root, self.catalog, control)
        self.assertEqual('failed', control['status'])
        self.assertEqual('needs-review', result['status'])
        self.assertFalse(result['comparison']['compatible'])

    def test_cached_reports_revalidate_execution_without_derived_issues(self):
        current = report.build_report(self.fixture('toolkit'), self.catalog)
        control = report.build_report(self.fixture('native', mode='native'), self.catalog)
        for value in (current, control):
            del value['execution_issues']
            value['status'] = 'needs-review'
        def cell(value):
            return next(row for row in report.matrix(self.catalog, [value])['rows']
                        if row.get('kind') == 'sp' and row.get('mode') == value['selection']['mode'])
        self.assertEqual('passed', cell(current)['status'])
        self.assertTrue(report.compare(current, control)['compatible'])
        for key, value in (('execution', {'status': 'completed'}), ('execution', None),
                           ('run', None), ('run', 'relative/run')):
            with self.subTest(key=key, value=value):
                cached = copy.deepcopy(control)
                cached['status'] = 'passed'
                cached[key] = value
                self.assertEqual('failed', cell(cached)['status'])
                self.assertFalse(report.compare(current, cached)['compatible'])
                cached['selection']['mode'] = 'toolkit'
                self.assertFalse(report.compare(cached, control)['compatible'])

    def test_shared_unknown_errors_stay_in_review_and_new_errors_are_identified(self):
        toolkit = self.fixture("toolkit")
        native = self.fixture("native", mode="native")
        error = "ERROR: General > unknown fixture error\n"
        for root in (toolkit, native):
            with (root / "client1-launch.log").open("a") as stream:
                stream.write(error)
        control = report.build_report(native, self.catalog)
        self.assertEqual(control["status"], "needs-review")
        current = report.build_report(toolkit, self.catalog, control)
        self.assertEqual(current["runtime"]["status"], "unclassified-errors")
        self.assertEqual(current["status"], "needs-review")
        self.assertTrue(current["comparison"]["errors"]["client1"]["shared"])
        with (toolkit / "client1-launch.log").open("a") as stream:
            stream.write("ERROR: General > different unknown failure\n")
        current = report.build_report(toolkit, self.catalog, control)
        self.assertEqual(current["runtime"]["status"], "new-errors")
        self.assertEqual(current["status"], "needs-review")

    def test_fatal_errors_fail_with_or_without_a_matching_control(self):
        errors = ["java.lang.RuntimeException: same failure", "se.krka.kahlua.vm.KahluaException: same failure",
                  "java.lang.OutOfMemoryError: Java heap space", "java.sql.SQLException: database disk image is malformed",
                  "Failed to bind server port", "Unable to save world", "Cannot write players.db", "checksum mismatch", "# SIGSEGV"]
        for index, message in enumerate(errors):
            with self.subTest(message=message):
                toolkit = self.fixture("toolkit" + str(index))
                native = self.fixture("native" + str(index), mode="native")
                for root in (toolkit, native):
                    with (root / "client1-launch.log").open("a") as stream:
                        stream.write("ERROR: General > " + message + "\n")
                control = report.build_report(native, self.catalog)
                self.assertEqual(control["status"], "failed")
                current = report.build_report(toolkit, self.catalog, control)
                self.assertEqual(current["status"], "failed")
                self.assertEqual(current["runtime"]["status"], "failed")
                self.assertEqual(current["runtime"]["fatal_count"], 1)
                self.assertTrue(current["comparison"]["errors"]["client1"]["shared"])
        path = self.base / 'crash.log'
        path.write_text('# SIGSEGV (0xb) at pc=0x123\n')
        self.assertEqual(report.audit_log(path, self.base)[0][0]['severity'], 'fatal')

    def test_background_requires_exact_verified_profile_and_pinned_engine(self):
        root = self.fixture()
        game = self.base / "game"
        game.mkdir()
        jar = game / "projectzomboid.jar"
        jar.write_bytes(b"known engine")
        report.write_json(root / "runtime.json", {"game": str(game)})
        report.write_json(root / "source-manifest.json", {str(jar): self.digest(jar)})
        selection = {"suite": "animal-trailer", "kind": "mp", "clients": 1, "languages": ["EN"],
                     "cases": ["equipment-missing"], "mods": ["ZombieBuddy", "PZSurvivorToolkit"]}
        with patch.object(report, "BACKGROUND_GAME_SHA256", self.digest(jar)):
            self.assertTrue(report.background_profile(root, selection, True))
            self.assertFalse(report.background_profile(root, selection, False))
            for change in ({"suite": "health"}, {"cases": ["ghost"]}, {"kind": "sp"}, {"clients": 2},
                           {"languages": ["RU"]}, {"mods": [*selection["mods"], "UnknownMod"]}):
                self.assertFalse(report.background_profile(root, dict(selection, **change), True), change)
            report.write_json(root / "source-manifest.json", {str(jar): "0" * 64})
            self.assertFalse(report.background_profile(root, selection, True))
        (root / "runtime.json").unlink()
        self.assertFalse(report.background_profile(root, selection, True))

    def test_background_stays_visible_and_must_be_before_readiness_with_bounded_counts(self):
        root = self.fixture()
        message = "ERROR: General at FluidContainerScript.load > Sanitizing container name 'Large Bucket', name may not contain whitespaces.\n"
        ready = "LOG: Lua > [ANIMAL_TRAILER] CLIENT INGAME\n"
        path = root / "client1-launch.log"
        functional = path.read_text()
        path.write_text(message + ready + functional)
        with patch.object(report, "background_profile", return_value=True):
            value = report.build_report(root, self.catalog)
            self.assertEqual(value["status"], "passed")
            self.assertEqual(value["runtime"]["status"], "background-only")
            self.assertEqual(value["runtime"]["background_count"], 1)
            self.assertEqual(value["runtime"]["roles"]["client1"]["error_count"], 1)
            self.assertIn("1 background", report.summary(value))
            for text in (message * 3 + ready + functional, ready + message + functional, message + functional,
                         message.replace("Large Bucket", "Modded Bucket") + ready + functional,
                         message.replace("FluidContainerScript.load", "UnknownMod.load") + ready + functional):
                path.write_text(text)
                self.assertEqual(report.build_report(root, self.catalog)["status"], "needs-review")
            path.write_text(message + "java.lang.NullPointerException: hidden\n" + ready + functional)
            self.assertEqual(report.build_report(root, self.catalog)["status"], "failed")

    def test_known_property_fallback_requires_complete_original_stack_and_cannot_mask_fatal_mirror(self):
        root = self.fixture(kind="mp")
        path = root / "server-launch.log"
        error = ("ERROR: WorldGen > IsoPropertyType.lookupOrDefaultStr> Exception thrown\n"
                 "zombie.core.properties.IsoPropertyType$IsoPropertyTypeNotFoundException: Property Name not found: ladderW at IsoPropertyType.lookup(IsoPropertyType.java:273). Message: Property Name not found: ladderW\n"
                 "Stack trace:\n"
                 "zombie.core.properties.IsoPropertyType.lookup(IsoPropertyType.java:273)\n"
                 "zombie.core.properties.IsoPropertyType.lookupOrDefaultStr(IsoPropertyType.java:281)\n"
                 "zombie.core.TilePropertyAliasMap.register(TilePropertyAliasMap.java:54)\n"
                 "zombie.core.TilePropertyAliasMap.Generate(TilePropertyAliasMap.java:27)\n"
                 "zombie.iso.IsoWorld.GenerateTilePropertyLookupTables(IsoWorld.java:1337)\n"
                 "zombie.iso.IsoWorld.init(IsoWorld.java:2257)\n"
                 "zombie.network.GameServer.main(GameServer.java:817)\n")
        ready = "LOG: Lua > [ANIMAL_TRAILER] SERVER READY\n"
        original = path.read_text()
        path.write_text(error + ready + original)
        self.assertEqual(report.audit_logs(root, ["server"], True)["server"]["background_count"], 1)
        for changed in (error.replace("ladderW", "newProperty"), error.replace("GameServer.java:817", "GameServer.java:999"),
                        error + "java.lang.OutOfMemoryError: hidden\n"):
            path.write_text(changed + ready + original)
            self.assertEqual(report.audit_logs(root, ["server"], True)["server"]["fatal_count"], 1)
        logs = root / "server/Logs"
        logs.mkdir()
        (logs / "DebugLog.txt").write_text(error + ready)
        path.write_text(ready + error)
        merged = report.audit_logs(root, ["server"], True)["server"]
        self.assertEqual(merged["error_count"], 1)
        self.assertEqual(merged["fatal_count"], 1)

    def test_map_defects_and_fonts_remain_unclassified_even_with_background_enabled(self):
        root = self.fixture()
        path = root / "client1-launch.log"
        original = path.read_text()
        for message in ("duplicate RoomDef.metaID for room at 10707,9484,0",
                        "ERROR: Mannequin zone missing properties in media/maps/Muldraugh, KY/objects.lua coords: 13583, 1299, 0",
                        "AngelCodeFont failed to load page 0 texture media/mainfont_0.png"):
            path.write_text("ERROR: General > " + message + "\nLOG: Lua > [ANIMAL_TRAILER] CLIENT INGAME\n" + original)
            with patch.object(report, "background_profile", return_value=True):
                value = report.build_report(root, self.catalog)
            self.assertEqual(value["status"], "needs-review")
            self.assertEqual(value["runtime"]["unclassified_count"], 1)

    @staticmethod
    def known_room_message():
        return ('ERROR: General f:0 at Basements.mergeRoomsOntoMetaCell > '
                'duplicate RoomDef.metaID for room at 10707,9484,0\n')

    def test_known_room_log_policy_keeps_uncapped_mirror_counts_visible_in_any_phase(self):
        root = self.fixture()
        message = self.known_room_message()
        path = root / 'client1-launch.log'
        text = (message * 20 + 'LOG: Lua > [STARTUP_TEST] SERVER_READY\n' + message * 20
                + 'LOG: Lua > [QUEUE_SESSION] BEGIN case=loaded epoch=1 actor=client1\n' + message * 20)
        path.write_text(text)
        logs = root / 'client1/Logs'; logs.mkdir()
        (logs / 'DebugLog.txt').write_text(('[17-10-26 11:22:33.444] ' + message.rstrip('\n') + '..\n') * 3)
        value = report.audit_logs(root, ['client1'], native_game_sha256=report.KNOWN_ROOM_GAME_SHA256)['client1']
        self.assertEqual(value['error_count'], 60)
        self.assertEqual(value['background_count'], 60)
        self.assertEqual(value['unclassified_count'], 0)
        self.assertEqual(len(value['issues']), 1)
        self.assertEqual(value['issues'][0]['background_rule'], 'known-upstream-b42.21-room-metaid')
        self.assertIsNone(value['issues'][0]['background_limit'])
        self.assertIn('duplicate RoomDef.metaID for room at 10707,9484,0', value['issues'][0]['message'])
        self.assertEqual(path.read_text(), text)
        for role in ('server', 'client1', 'client2'):
            with self.subTest(role=role):
                rows, _ = report.audit_log(path, root / role, native_game_sha256=report.KNOWN_ROOM_GAME_SHA256)
                self.assertTrue(all(row['severity'] == 'background' for row in rows))

    def test_known_room_log_policy_rejects_other_versions_origins_and_attached_diagnostics(self):
        path = self.base / 'known-errors.log'
        message = self.known_room_message()
        changed = [(message, None, 'unclassified'), (message, '0' * 64, 'unclassified'),
                   (message.replace('10707,9484,0', '10708,9484,0'), report.KNOWN_ROOM_GAME_SHA256, 'unclassified'),
                   (message.replace('Basements.mergeRoomsOntoMetaCell', 'OtherMod.mergeRoomsOntoMetaCell'), report.KNOWN_ROOM_GAME_SHA256, 'unclassified'),
                   (message.replace(' > ', ' > changed '), report.KNOWN_ROOM_GAME_SHA256, 'unclassified'),
                   (message + '\tat zombie.example.Foo.bar(Foo.java:1)\n', report.KNOWN_ROOM_GAME_SHA256, 'unclassified'),
                   (message + 'java.lang.RuntimeException: attached\n', report.KNOWN_ROOM_GAME_SHA256, 'fatal'),
                   (message + 'OutOfMemoryError\n', report.KNOWN_ROOM_GAME_SHA256, 'fatal')]
        for text, game_hash, severity in changed:
            with self.subTest(text=text, game_hash=game_hash):
                path.write_text(text)
                rows, _ = report.audit_log(path, self.base, background=True, native_game_sha256=game_hash)
                self.assertEqual(len(rows), 1)
                self.assertEqual(rows[0]['severity'], severity)
                self.assertIsNone(rows[0]['background_rule'])

    def test_known_room_log_policy_requires_verified_actual_game_and_snapshot_without_suite_restriction(self):
        game = self.base / 'game'; game.mkdir()
        jar = game / 'projectzomboid.jar'; jar.write_bytes(b'known engine log-policy fixture')
        expected = self.digest(jar)
        with patch.object(report, 'KNOWN_ROOM_GAME_SHA256', expected):
            for kind in ('sp', 'mp'):
                root = self.fixture(kind, kind)
                report.write_json(root / 'runtime.json', {'game': str(game)})
                report.write_json(root / 'source-manifest.json', {str(jar): expected})
                self.freeze(root)
                path = root / 'client1-launch.log'
                original = path.read_text(); path.write_text(original + self.known_room_message() * 5)
                self.assertEqual(report.verified_game_sha256(root, True), expected)
                self.assertIsNone(report.verified_game_sha256(root, False))
                result = report.build_report(root, self.catalog)
                self.assertEqual(result['status'], 'passed', result)
                self.assertEqual(result['runtime']['background_count'], 5)
                self.assertFalse(report.background_profile(root, report.read_json(root / 'selection.json'), True))
                (root / 'settings-fingerprint.json').write_text('{"sha256":"changed"}')
                result = report.build_report(root, self.catalog)
                self.assertFalse(result['provenance']['verified'])
                self.assertEqual(result['runtime']['unclassified_count'], 5)
            root = self.fixture('wrong-engine')
            jar.write_bytes(b'changed engine version')
            report.write_json(root / 'runtime.json', {'game': str(game)})
            report.write_json(root / 'source-manifest.json', {str(jar): self.digest(jar)})
            self.freeze(root)
            path = root / 'client1-launch.log'; path.write_text(path.read_text() + self.known_room_message())
            result = report.build_report(root, self.catalog)
            self.assertTrue(result['provenance']['verified'])
            self.assertEqual(result['status'], 'needs-review')
            self.assertEqual(result['runtime']['unclassified_count'], 1)

    def test_error_like_setting_names_are_not_exceptions_and_indented_errors_are_audited(self):
        root = self.fixture()
        path = root / "client1-launch.log"
        path.write_text("LOG: General > WARN:MISSING in SettingsTable: AntiCheatPacketException\n"
                        "WARN: General > Failed sysctl call: Error code: 12.\n")
        self.assertEqual(report.audit_log(path, root / "client1")[0], [])
        for head in ("LOG: General > normal\n",
                     "ERROR: General at FluidContainerScript.load > Sanitizing container name 'Large Bucket', name may not contain whitespaces.\n"):
            for prefix in ("\t", "\t[16-10-26 06:21:54.733] "):
                path.write_text(head + prefix + "ERROR: Native > unexpected world metadata failure\nLOG: Lua > [ANIMAL_TRAILER] CLIENT INGAME\n")
                rows = report.audit_log(path, root / "client1", background=True)[0]
                self.assertTrue(any(row['message'] == 'unexpected world metadata failure' and row['severity'] == 'unclassified' for row in rows))
        path.write_text("ERROR: General at FluidContainerScript.load > Sanitizing container name 'Large Bucket', name may not contain whitespaces.\n"
                        "unrecognized continuation\nLOG: Lua > [ANIMAL_TRAILER] CLIENT INGAME\n")
        self.assertEqual(report.audit_log(path, root / "client1", background=True)[0][0]['severity'], 'unclassified')

    def test_matrix_requires_verified_complete_actor_coverage_and_preserves_skips(self):
        complete = report.build_report(self.fixture(kind="mp"), self.catalog)
        def cell(value):
            return next(row for row in report.matrix(self.catalog, [value])["rows"]
                        if row.get("kind") == "mp" and row["mode"] == "toolkit")
        self.assertEqual(cell(complete)["status"], "passed")
        for key, value in (("functional", {"status": "failed"}), ("provenance", {"verified": False}), ("status", "failed")):
            self.assertEqual(cell(dict(complete, **{key: value}))["status"], "failed")
        partial = copy.deepcopy(complete)
        partial["coverage"].pop()
        self.assertEqual(cell(partial)["status"], "partial")
        partial["coverage"] = copy.deepcopy(complete["coverage"])
        partial["coverage"][1]["status"] = "skipped"
        self.assertEqual(cell(partial)["status"], "partial")
        for row in partial["coverage"]:
            row["status"] = "skipped"
        self.assertEqual(cell(partial)["status"], "skipped")

    def test_selected_scene_capture_never_establishes_full_coverage(self):
        full = report.build_report(self.fixture(), self.catalog)
        selected = copy.deepcopy(full)
        for row in selected['coverage']:
            row.update(status='captured', outcome={'partialCoverage': True, 'selectedScenes': ['probe']})
        def cell(reports):
            return next(row for row in report.matrix(self.catalog, reports)['rows']
                        if row.get('kind') == 'sp' and row['mode'] == 'toolkit')
        self.assertEqual(cell([selected])['status'], 'partial')
        self.assertEqual(cell([selected, selected])['status'], 'partial')
        self.assertEqual(cell([selected, full])['status'], 'passed')
        selected.update(status='failed', functional={'status':'failed'})
        self.assertEqual(cell([selected])['status'], 'failed')
        self.assertEqual(cell([selected, full])['status'], 'passed')


    def test_generated_user_data_is_allowed_but_prepared_inputs_stay_pinned(self):
        root = self.fixture()
        (root / "client1/Lua/ModOptions.ini").write_text("generated native options")
        (root / "client1/Lua/layout.ini").write_text("generated native layout")
        self.assertEqual(report.verify_manifest(root, "snapshot-hashes.json"), [])
        (root / "client1/Lua/input").write_text("changed prepared input")
        self.assertTrue(any("Changed input" in error for error in report.verify_manifest(root, "snapshot-hashes.json")))

    def test_timestamped_debug_log_matches_launch_without_warning_false_positives(self):
        root = self.fixture()
        plain = 'ERROR: General > engine failure\n\tjava.lang.RuntimeException: actual cause\n'
        (root / 'client1-launch.log').write_text(plain * 2)
        logs = root / 'client1/Logs'
        logs.mkdir()
        stamped = 'SLF4J(W): No SLF4J providers were found.\n16-10-2026 06:21:59.\n'
        stamped += '[16-10-26 06:21:59.959] WARN : General > Failed sysctl call: MemorySegment{address: 0x123}, Error code: 12.\n'
        stamped += ('[16-10-26 06:21:54.733] ' + plain.replace('engine failure', 'engine failure.')) * 2
        (logs / '2026_DebugLog.txt').write_text(stamped)
        result = report.audit_logs(root, ['client1'])['client1']
        self.assertEqual(result['error_count'], 2)
        self.assertEqual(len(result['issues']), 1)

    @staticmethod
    def anticheat_warning(counter='4/4', action='Kick'):
        return ('WARN : Multiplayer  f:848 st:398,067,426 at AntiCheat.log > '
                'Anti-cheat="Speed" is triggered for connection="client1" server-option="AntiCheatSpeed" '
                'reason="PlayerPacketReliable: speed=21.973301 > limit=20.000000" counter=' + counter +
                ' action="' + action + '" ping=0\n')

    def test_anticheat_kick_warn_requires_a_valid_reached_threshold(self):
        path = self.base / 'warning.log'
        for counter in ('4/4', '5/4', '1/1', '7/7'):
            with self.subTest(counter=counter):
                path.write_text(self.anticheat_warning(counter))
                findings, microphone = report.audit_log(path, self.base)
                self.assertEqual(1, len(findings))
                self.assertEqual('native', findings[0]['category'])
                self.assertEqual([], microphone)
        ignored = [self.anticheat_warning(counter) for counter in ('0/4', '1/4', '2/4', '3/4', '4/0', '4/x', '-1/4')]
        ignored += [self.anticheat_warning(action='Log'), self.anticheat_warning().replace(' counter=4/4', ''),
                    self.anticheat_warning().replace('Multiplayer', 'General'),
                    self.anticheat_warning().replace('AntiCheat.log', 'PacketTypes.onServerPacket'),
                    'WARN : Packet > The packet PlayerUpdateReliable is not valid\n',
                    'WARN : General > Failed sysctl call, Error code: 12\n']
        for text in ignored:
            with self.subTest(text=text):
                path.write_text(text)
                self.assertEqual([], report.audit_log(path, self.base)[0])

    def test_anticheat_terminal_warn_mirrors_keep_max_counts_and_native_schema(self):
        root = self.fixture()
        warning = self.anticheat_warning()
        (root / 'client1-launch.log').write_text(warning * 2)
        (root / 'client1/console.txt').write_text(warning * 2)
        logs = root / 'client1/Logs'
        logs.mkdir()
        (logs / '2026_DebugLog.txt').write_text('[16-10-26 06:21:59.959] ' + warning.rstrip('\n') + '.\n')
        audit = report.audit_logs(root, ['client1'])['client1']
        self.assertEqual(2, audit['error_count'])
        self.assertEqual(1, len(audit['issues']))
        self.assertEqual('native', audit['issues'][0]['category'])
        self.assertEqual(2, audit['issues'][0]['count'])

    def test_anticheat_terminal_warn_is_placed_in_its_local_session_epoch(self):
        root = self.fixture(kind='mp')
        def marker(event, case, epoch):
            return 'LOG: Lua > [QUEUE_SESSION] ' + event + ' case=' + case + ' epoch=' + str(epoch) + ' actor=server\n'
        (root / 'server-launch.log').write_text(
            'WARN : General > ordinary startup warning\n' + marker('BEGIN', 'timer-shared', 1) +
            marker('START', 'timer-shared', 1) + self.anticheat_warning('1/4') + marker('FINISH', 'timer-shared', 1) +
            marker('JOINT_CLEAN', 'timer-shared', 1) + marker('BEGIN', 'combined-shared', 2) +
            marker('START', 'combined-shared', 2) + self.anticheat_warning('2/4') + self.anticheat_warning('3/4') +
            self.anticheat_warning('4/4'))
        audit = report.audit_logs(root, ['server'])['server']
        self.assertEqual(1, audit['error_count'])
        windows = audit['diagnostic_windows']
        self.assertEqual(0, windows['startup']['error_count'])
        self.assertEqual(0, windows['between_cases']['error_count'])
        self.assertEqual([('timer-shared', 1, 0, 0), ('combined-shared', 2, 1, 0)],
                         [(case['case'], case['epoch'], case['run']['error_count'], case['cleanup']['error_count'])
                          for case in windows['cases']])
        finding = windows['cases'][1]['run']['issues'][0]
        self.assertIn('counter=4/4', Path(finding['file']).read_text().splitlines()[finding['line'] - 1])

    def test_grouped_diagnostics_keep_same_fingerprint_in_each_phase_and_max_mirrors(self):
        root = self.fixture()
        error = 'ERROR: General > same engine failure\njava.lang.RuntimeException: same cause\n'
        def marker(event, case, epoch):
            return 'LOG: General > [QUEUE_SESSION] ' + event + ' case=' + case + ' epoch=' + str(epoch) + ' actor=client1\n'
        def session(counts):
            startup, first_run, first_cleanup, between, second_run, second_cleanup, after = counts
            return (error * startup + marker('BEGIN', 'first', 1) + marker('START', 'first', 1) + error * first_run +
                    marker('FINISH', 'first', 1) + error * first_cleanup + marker('CLEANUP', 'first', 1) +
                    marker('JOINT_CLEAN', 'first', 1) + error * between + marker('BEGIN', 'second', 2) +
                    marker('START', 'second', 2) + error * second_run + marker('FINISH', 'second', 2) +
                    error * second_cleanup + marker('CLEANUP', 'second', 2) + marker('JOINT_CLEAN', 'second', 2) +
                    marker('COMPLETE', 'second', 2) + error * after)
        launch = root / 'client1-launch.log'
        launch.write_text(session([1, 2, 3, 1, 4, 2, 1]))
        (root / 'client1/console.txt').write_text(launch.read_text())
        logs = root / 'client1/Logs'
        logs.mkdir()
        mirrored = session([1, 1, 2, 1, 2, 1, 1])
        stamped = ''.join('[16-10-26 06:21:59.959] ' + line + '\n' for line in mirrored.splitlines())
        (logs / '2026_DebugLog.txt').write_text(stamped)
        (root / 'client1-probes.log').write_text(error * 3)
        audit = report.audit_logs(root, ['client1'])['client1']
        self.assertEqual(14, audit['error_count'])
        self.assertEqual(1, len(audit['issues']))
        windows = audit['diagnostic_windows']
        self.assertEqual(1, windows['startup']['error_count'])
        self.assertEqual(2, windows['between_cases']['error_count'])
        self.assertEqual(3, windows['unassigned']['error_count'])
        self.assertEqual([('first', 1, 2, 3), ('second', 2, 4, 2)],
                         [(case['case'], case['epoch'], case['run']['error_count'], case['cleanup']['error_count']) for case in windows['cases']])
        for bucket in [windows['startup'], windows['between_cases'], windows['unassigned'],
                       *[case[phase] for case in windows['cases'] for phase in ('run', 'cleanup')]]:
            self.assertEqual(audit['issues'][0]['fingerprint'], bucket['issues'][0]['fingerprint'])
            finding = bucket['issues'][0]
            self.assertIn('same engine failure', Path(finding['file']).read_text().splitlines()[finding['line'] - 1])
        self.assertEqual('File-local', windows['interpretation'].split()[0])

    def test_grouped_windows_do_not_change_verdict_comparison_or_total_audit(self):
        toolkit = self.fixture('grouped-toolkit')
        native = self.fixture('grouped-native', mode='native')
        error = 'ERROR: General > shared startup failure\njava.lang.RuntimeException: shared cause\n'
        markers = ('LOG: General > [QUEUE_SESSION] BEGIN case=bandageApply epoch=1 actor=client1\n'
                   'LOG: General > [QUEUE_SESSION] START case=bandageApply epoch=1 actor=client1\n'
                   'LOG: General > [QUEUE_SESSION] FINISH case=bandageApply epoch=1 actor=client1\n'
                   'LOG: General > [QUEUE_SESSION] CLEANUP case=bandageApply epoch=1 actor=client1\n'
                   'LOG: General > [QUEUE_SESSION] JOINT_CLEAN case=bandageApply epoch=1 actor=client1\n'
                   'LOG: General > [QUEUE_SESSION] COMPLETE case=bandageApply epoch=1 actor=client1\n')
        for root in (toolkit, native):
            path = root / 'client1-launch.log'
            path.write_text(error + path.read_text())
        legacy_control = report.build_report(native, self.catalog)
        legacy = report.build_report(toolkit, self.catalog, legacy_control)
        self.assertNotIn('diagnostic_windows', legacy['runtime']['roles']['client1'])
        for root in (toolkit, native):
            with (root / 'client1-launch.log').open('a') as stream:
                stream.write(markers)
        control = report.build_report(native, self.catalog)
        grouped = report.build_report(toolkit, self.catalog, control)
        self.assertEqual(legacy['status'], grouped['status'])
        self.assertEqual(legacy['runtime']['status'], grouped['runtime']['status'])
        self.assertEqual(legacy['comparison'], grouped['comparison'])
        self.assertEqual(legacy['runtime']['roles']['client1']['issues'], grouped['runtime']['roles']['client1']['issues'])
        windows = grouped['runtime']['roles']['client1']['diagnostic_windows']
        self.assertEqual(1, windows['startup']['error_count'])
        self.assertEqual(0, windows['cases'][0]['run']['error_count'])
        self.assertEqual(0, windows['cases'][0]['cleanup']['error_count'])
        self.assertIn('bandageApply epoch=1 diagnostic errors: run=0, cleanup=0', report.summary(grouped))

    def test_server_finish_receipts_and_quarantine_remain_diagnostic_cleanup(self):
        root = self.fixture(kind='mp')
        (root / 'server-launch.log').write_text(
            'LOG: General > [QUEUE_SESSION] BEGIN case=first epoch=1 actor=server\n'
            'LOG: General > [QUEUE_SESSION] START case=first epoch=1 actor=server\n'
            'LOG: General > [QUEUE_SESSION] FINISH case=first epoch=1 actor=client1\n'
            'ERROR: General > server cleanup failure\n'
            'LOG: General > [QUEUE_SESSION] QUARANTINE case=first epoch=1 actor=server reason=cleanup\n'
            'ERROR: General > uncertain cleanup failure\n')
        audits = report.audit_logs(root, ['server', 'client1'])
        windows = audits['server']['diagnostic_windows']
        self.assertEqual(0, windows['cases'][0]['run']['error_count'])
        self.assertEqual(2, windows['cases'][0]['cleanup']['error_count'])
        self.assertNotIn('diagnostic_windows', audits['client1'])


if __name__ == "__main__":
    unittest.main()
