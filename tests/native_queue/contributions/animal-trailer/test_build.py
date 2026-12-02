"""Offline admission/metadata checks; no game classes, decoders or subprocesses run."""
import copy
import hashlib
import json
from pathlib import Path
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import Mock, patch
import zipfile

import build as builder


class EngineInputTests(unittest.TestCase):
    def setUp(self):
        self.manifest = json.loads((builder.HERE / 'manifest.json').read_text())

    def fixture_profile(self, build):
        manifest = copy.deepcopy(self.manifest)
        profile = manifest['engine_inputs'][build]
        values = {name: (build + name).encode() for name in profile['class_sha256']}
        profile['class_sha256'] = {name: hashlib.sha256(value).hexdigest() for name, value in values.items()}
        return manifest, SimpleNamespace(read=lambda name: values[name])

    def test_historical_probe_guards_and_bounds_remain_pinned(self):
        legacy = self.manifest['engine_inputs']['42.21.0']
        self.assertEqual((legacy['revision'], legacy['version_min'], legacy['version_max']), ('4a0e9546ec', '42.21', '42.21'))
        self.assertEqual(legacy['class_sha256'], {
            'zombie/vehicles/BaseVehicle.class': 'e7ade19e1e6f66450bef2bd37e52b2afccc7377c4e4571d0fa39435ecdb55661',
            'zombie/characters/NetworkPlayerAI.class': '46df5ede124384e10a848fe9eb6f6ba06cccbb3cc74f51e5e9b0306cd80a628a',
            'zombie/network/packets/EquipPacket.class': '35e25895c725c3154d0f1e4b3217c7e19795ed1296441dbcea9283026ec5da89',
        })
        for key in ('ghost', 'timer'):
            self.assertEqual(self.manifest['probes'][key]['engine_inputs'], ['42.21.0'])
        self.assertEqual(self.manifest['probes']['equipment']['engine_inputs'], ['42.22.2'])

    def test_only_reviewed_equipment_and_session_admit_new_engine(self):
        manifest, engine = self.fixture_profile('42.22.2')
        keys = builder.selected_probes(manifest, 'equipment', ['equipment-host'])
        self.assertEqual(builder.engine_inputs(manifest, keys, engine)['build'], '42.22.2')
        for scenario in ('ghost', 'timer'):
            with self.subTest(scenario=scenario), self.assertRaisesRegex(ValueError, 'Unsupported game bytecode'):
                builder.engine_inputs(manifest, builder.selected_probes(manifest, scenario), engine)

    def test_mixed_cases_and_common_session_must_all_approve_same_inputs(self):
        manifest, engine = self.fixture_profile('42.22.2')
        for scenario, cases in [('combined', None), ('equipment', ['equipment-fixed', 'ghost']), ('timer', ['timer-starved', 'equipment-fixed'])]:
            with self.subTest(cases=cases), self.assertRaisesRegex(ValueError, 'no jointly supported engine inputs'):
                builder.engine_inputs(manifest, builder.selected_probes(manifest, scenario, cases), engine)
        manifest['probes']['session']['engine_inputs'] = ['42.21.0']
        with self.assertRaisesRegex(ValueError, 'session=42.21.0'):
            builder.engine_inputs(manifest, builder.selected_probes(manifest, 'equipment'), engine)

    def test_historical_timer_build_retains_original_mod_bounds(self):
        manifest, engine = self.fixture_profile('42.21.0')
        self.assertEqual(builder.engine_inputs(manifest, ['timer', 'session'], engine)['build'], '42.21.0')
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary);source = root / 'source';source.mkdir();(source / 'lua/shared').mkdir(parents=True)
            (source / 'manifest.json').write_text(json.dumps(manifest))
            game = root / 'game';game.mkdir()
            with zipfile.ZipFile(game / 'projectzomboid.jar', 'w') as archive:
                for name in manifest['engine_inputs']['42.21.0']['class_sha256']:
                    archive.writestr(name, engine.read(name))
            (game / 'ZombieBuddy.jar').touch();patch_jar = root / 'patch.jar';patch_jar.touch()
            processes = Mock();processes.check_output.return_value = 'javac 25.0.1'
            with patch.object(builder, 'HERE', source):
                builder.build(game, root / 'jdk', patch_jar, root / 'output', 'timer', processes=processes)
            infos = list((root / 'output/mods').rglob('mod.info'))
            self.assertTrue(infos)
            for info in infos:
                self.assertIn('versionMin=42.21\nversionMax=42.21\n', info.read_text())
            self.assertFalse(any('GhostDecoderChecks' in str(call) for call in processes.run.call_args_list))

    def test_new_engine_refuses_historical_probe_before_output_or_subprocess(self):
        manifest, engine = self.fixture_profile('42.22.2')
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary);game = root / 'game';game.mkdir()
            with zipfile.ZipFile(game / 'projectzomboid.jar', 'w') as archive:
                for name in manifest['engine_inputs']['42.22.2']['class_sha256']:
                    archive.writestr(name, engine.read(name))
            (game / 'ZombieBuddy.jar').touch();patch_jar = root / 'patch.jar';patch_jar.touch()
            processes = Mock()
            for scenario in ('ghost', 'timer', 'combined'):
                output = root / scenario
                with self.subTest(scenario=scenario), self.assertRaises(ValueError):
                    builder.build(game, root / 'jdk', patch_jar, output, scenario, processes=processes)
                self.assertFalse(output.exists())
            self.assertEqual(processes.mock_calls, [])
