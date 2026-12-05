"""Medical observation must retain the selected pack and use owned role caches."""
from copy import deepcopy
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from queue_checks import health_visual_trace as trace


class HealthVisualTraceTests(unittest.TestCase):
    def selection(self):
        return {'suite': 'health', 'kind': 'mp', 'clients': 2,
                'mods': ['ZombieBuddy', 'PZSurvivorToolkit'],
                'options': {'health_visual_trace': True, 'pack_lock': '/pack.lock.json'}}

    def test_refuses_unsupported_scope_and_non_boolean_options(self):
        for changes in ({'suite': 'startup'}, {'kind': 'sp'}, {'clients': 1},
                        {'mods': ['PZSurvivorToolkit']},
                        {'mods': ['ZombieBuddy', trace.MOD]}):
            with self.subTest(changes=changes), self.assertRaises(ValueError):
                trace.enabled(dict(self.selection(), **changes))
        for value in (1, 'true', None):
            selection = self.selection()
            selection['options']['health_visual_trace'] = value
            with self.subTest(value=value), self.assertRaises(ValueError):
                trace.enabled(selection)

    def test_disabled_has_no_source_build_or_runtime_changes(self):
        selection = self.selection()
        selection['options']['health_visual_trace'] = False
        runtime = {'fixture': {'mods': []}}
        with patch.object(trace.preparation_process, 'run') as compiler:
            trace.stage('/project', '/output', '/game', '/jdk', selection, runtime)
        compiler.assert_not_called()
        self.assertEqual([], trace.sources('/project', selection))
        self.assertEqual({'fixture': {'mods': []}}, runtime)

    def test_outfit_requires_the_diagnostic_scope_and_boolean_input(self):
        selection = self.selection()
        selection['options']['health_visual_outfit'] = True
        self.assertTrue(trace.enabled(selection))
        selection['options']['health_visual_trace'] = False
        with self.assertRaises(ValueError):
            trace.enabled(selection)
        for value in (1, 'true', None):
            selection = self.selection()
            selection['options']['health_visual_outfit'] = value
            with self.subTest(value=value), self.assertRaises(ValueError):
                trace.enabled(selection)

    def test_stages_identical_fixture_in_each_role_without_changing_pack(self):
        selection = self.selection()
        original = deepcopy(selection)
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            runtime = {'fixture': {'mods': ['ActionProbe']},
                       'roles': {role: {'cache': str(root / role)}
                                 for role in ('server', 'client1', 'client2')}}

            def compile_probe(command, **kwargs):
                classes = Path(command[command.index('-d') + 1])
                target = classes / 'net/alexredby/visualtrace/Main.class'
                target.parent.mkdir(parents=True)
                target.write_bytes(b'compiled observer')

            with patch.object(trace.preparation_process, 'run', side_effect=compile_probe):
                trace.stage(root, root / 'output', root / 'game', root / 'jdk', selection, runtime)
            self.assertEqual(original, selection)
            self.assertEqual(['ActionProbe', trace.MOD], runtime['fixture']['mods'])
            expected = (root / 'output/health-visual-trace-build' / (trace.MOD + '.jar')).read_bytes()
            for role in runtime['roles'].values():
                layer = Path(role['cache']) / 'mods' / trace.MOD / '42'
                self.assertEqual(expected, (layer / 'media/java' / (trace.MOD + '.jar')).read_bytes())
                metadata = (layer / 'mod.info').read_text()
                self.assertIn('require=\\ZombieBuddy\n', metadata)
                self.assertIn('versionMax=42.22\n', metadata)
                with zipfile.ZipFile(layer / 'media/java' / (trace.MOD + '.jar')) as archive:
                    self.assertEqual(['net/alexredby/visualtrace/Main.class'], archive.namelist())
            self.assertEqual([root / trace.SOURCE], trace.sources(root, selection))


if __name__ == '__main__':
    unittest.main()
