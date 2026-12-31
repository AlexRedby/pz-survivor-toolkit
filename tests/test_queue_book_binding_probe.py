"""Receipt integrity and optional stock Kahlua execution for the live binding probe."""
import copy
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))
from queue_checks.adapters import book_binding_probe as probe, book_controls as adapter


class BookBindingProbeTests(unittest.TestCase):
    CASE = 'world.move-volume'

    def setUp(self):
        self.selection = dict(kind='sp', mode='toolkit', cases=[self.CASE], languages=['EN'], clients=1,
            mods=adapter.MODS, options={'book_controls': True, 'native_binding_probe': True, 'precise_timing': True})

    def evidence(self):
        environment = dict.fromkeys(probe.ENVIRONMENT, True)
        sites = dict.fromkeys(probe.SITES, True)
        counts = {name: {site: dict.fromkeys(probe.COUNTS, 0) for site in probe.SITES}
                  for name in probe.WORK + probe.SOURCES}
        for group in counts.values():
            group['NativeLifecycle']['transferStopFallbacks'] = 0
        counts['evaluateCancel']['NativeLifecycle'].update(eligible=1, fallbacks=1, transferStopFallbacks=1)
        counts['evaluateMove']['NativeHelpers'].update(factoryCalls=1, hits=1, fallbacks=1, eligible=1, inputRejected=1)
        counts['cartStatus']['Carts'].update(hits=1, eligible=1)
        receipt = dict(case=self.CASE, kind='sp', mode='toolkit', schema=2, scope='disposable-same-frame-native-checkers',
            queueCount=2, current='ISReadABook 0x1234 {fields}', currentNative='native-identity', beforeTiming=True,
            readOnly=True, restored=True, environmentBefore=environment, environmentAfter=dict(environment), factorySites=sites,
            entrypoints=counts)
        return [('NATIVE_BINDING_PROBE', receipt), ('PERFORMANCE', dict(case=self.CASE, queueCount=2,
                 metrics=[dict(name='evaluateMove', decisionClass='allowed')])), ('BOUNDARY', dict(case=self.CASE,
                 reader='ISReadABook 0x1234 {later}', native='native-identity', queue=[{}, {}]))]

    def analyze(self, values):
        log = '\n'.join('[BOOK_CONTROLS] ' + mark + ' ' + json.dumps(row) for mark, row in values)
        return probe.analyze(log, self.selection, self.selection['cases'])

    def test_scopes_and_unexercised_sites(self):
        errors, summary = self.analyze(self.evidence())
        self.assertEqual(errors, [])
        self.assertEqual(summary['naturalHits'], ['NativeHelpers'])
        self.assertEqual(summary['sourceDiagnosticHits'], ['Carts'])
        self.assertIn('Fridge', summary['sitesWithoutHits'])
        self.assertEqual(summary['assessment'], 'not-assessed')

    def test_malformed_receipts_are_rejected(self):
        for mutate in (
                lambda rows: rows.insert(0, rows[0]),
                lambda rows: rows.reverse(),
                lambda rows: rows[0][1].update(restored=False),
                lambda rows: rows[0][1].update(currentNative='different-native-action'),
                lambda rows: rows[0][1]['environmentBefore'].update(linkedHashMap=False),
                lambda rows: rows[0][1]['factorySites'].update(Radio=False),
                lambda rows: rows[0][1]['entrypoints']['transferSource']['Fridge'].update(eligible=1, hits=1),
                lambda rows: rows[0][1]['entrypoints']['evaluateCancel']['NativeLifecycle'].update(eligible=0, inputRejected=1),
                lambda rows: rows[0][1]['entrypoints']['evaluateCancel']['NativeLifecycle'].update(transferStopFallbacks=2),
                lambda rows: rows[0][1]['entrypoints']['evaluateCancel']['NativeHelpers'].update(transferStopFallbacks=1),
                lambda rows: rows[0][1]['entrypoints']['evaluateCancel']['NativeLifecycle'].pop('transferStopFallbacks'),
                lambda rows: rows[0][1]['entrypoints']['evaluateMove']['NativeHelpers'].update(eligible=0),
                lambda rows: rows[0][1]['entrypoints']['evaluateMove']['NativeHelpers'].update(hits=True),
                lambda rows: rows[0][1]['entrypoints'].pop('previewMove'),
                lambda rows: rows[1][1].update(queueCount=32)):
            with self.subTest(mutation=mutate):
                evidence = self.evidence()
                mutate(evidence)
                self.assertTrue(self.analyze(evidence)[0])

    def test_probe_is_opt_in_and_disallows_overlapping_instrumentation(self):
        adapter.validate(self.selection)
        for setting in (dict(precise_timing=False), dict(native_binding_probe='true'), dict(panel_frames=True),
                        dict(profileCounts=True)):
            selection = copy.deepcopy(self.selection)
            selection['options'].update(setting)
            with self.assertRaises(ValueError):
                adapter.validate(selection)
        self.selection['options'].pop('native_binding_probe')
        self.assertTrue(self.analyze(self.evidence())[0])
        self.assertEqual(self.analyze(self.evidence()[1:]), ([], {}))

    def test_native_kahlua_restoration_and_fallback(self):
        paths = [os.environ.get(name) for name in ('PZ_GAME_JAVA_DIR', 'PZ_JDK_HOME', 'PZ_PATCH_JAR')]
        if not all(paths):
            self.skipTest('Set PZ_GAME_JAVA_DIR, PZ_JDK_HOME and PZ_PATCH_JAR for the optional stock Kahlua check')
        game, jdk, patch = (Path(value).resolve() for value in paths)
        suffix = '.exe' if os.name == 'nt' else ''
        java, javac = (jdk / 'bin' / (name + suffix) for name in ('java', 'javac'))
        jars = [game / 'projectzomboid.jar', game / 'ZombieBuddy.jar', patch]
        sources = ROOT / 'tests/native_queue/book-controls/java'
        lua = Path(os.environ.get('PZ_BINDING_LUA_ROOT', ROOT / 'PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit')).resolve()
        classpath = os.pathsep.join(map(str, jars))
        with tempfile.TemporaryDirectory(prefix='book-binding-probe-') as output:
            build = subprocess.run([str(javac), '--release', '25', '-cp', classpath, '-d', output,
                str(sources / 'BindingProbe.java'), str(sources / 'BindingProbeChecks.java')], capture_output=True, text=True, timeout=60)
            self.assertEqual(build.returncode, 0, build.stdout + build.stderr)
            result = subprocess.run([str(java), '-cp', os.pathsep.join((output, classpath)),
                'net.alexredby.bookcontrolsprobe.BindingProbeChecks', str(lua)], cwd=game, capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('BOOK_CONTROLS_BINDING_PROBE_PASS', result.stdout)
