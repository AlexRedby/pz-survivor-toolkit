import json
from pathlib import Path
import shutil
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from queue_checks import pack, mod_inputs
from tests.support.game_version import write_game_jar


class PackLockTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name).resolve()
        self.game = self.root / 'game'
        self.game.mkdir()
        write_game_jar(self.game)
        self.ini = self.root / 'SurvivorQoL-selected.ini'
        self.ini.write_text('Mods=First;Second\nWorkshopItems=1;2\n')
        for id in ('First', 'Second'):
            path = self.root / id / '42'
            path.mkdir(parents=True)
            (path / 'mod.info').write_text('id=' + id + '\nversion=1.2.3\n')
            (path / 'source.lua').write_text('return true\n')
        self.output = self.root / 'pack.json'

    def create(self):
        return pack.create(self.root, self.output, self.game)

    def validate(self, mods=None):
        return pack.validate(self.output, self.root, self.game, mods or ['First', 'Second'])

    def test_isolated_repair_loads_only_its_profile_but_checks_every_locked_source(self):
        from queue_checks.adapters import vehicle_part_restoration as vehicle

        self.ini.write_text('Mods=' + ';'.join(vehicle.MODS) + '\n')
        for name in vehicle.MODS:
            layer = self.root / name / '42'
            layer.mkdir(parents=True)
            (layer / 'mod.info').write_text('id=' + name + '\n')
        self.create()
        cache = {}
        for source, mods in vehicle.REPAIR_MODS.items():
            selection = dict(suite=vehicle.SUITE, cases=[vehicle.REPAIR_IDENTITY], kind='sp', mode='toolkit',
                             clients=1, languages=['EN'], mods=mods, options={vehicle.REPAIR_SOURCE: source})
            selected = pack.validate_selection(self.output, self.root, self.game, selection, cache=cache)
            self.assertEqual(list(selected), mods)
            self.assertEqual(selected, {name: str(self.root / name) for name in mods})
            for other in (mods[:-1], list(reversed(mods)), vehicle.MODS):
                with self.assertRaisesRegex(ValueError, 'exact stock or cleanui'):
                    pack.validate_selection(self.output, self.root, self.game, dict(selection, mods=other), cache=cache)
            with self.assertRaisesRegex(ValueError, 'ordered Mod IDs differ'):
                pack.validate_selection(self.output, self.root, self.game, dict(selection, suite='startup'), cache=cache)
        # A fresh launch must also detect changes to a mod omitted from both profiles.
        (self.root / 'VehicleRepairOverhaul/42/extra.lua').write_text('return true\n')
        with self.assertRaisesRegex(ValueError, 'changed locked mod: VehicleRepairOverhaul'):
            pack.validate_selection(self.output, self.root, self.game, selection)

    def test_lock_preserves_actual_order_versions_settings_and_exact_sources(self):
        value = self.create()
        self.assertEqual(2, value['schema_version'])
        self.assertEqual(mod_inputs.POLICY, value['input_policy'])
        self.assertEqual(['First', 'Second'], [row['id'] for row in value['mods']])
        self.assertEqual(['1', '2'], value['workshop_ids'])
        self.assertEqual(['1.2.3', '1.2.3'], [row['version'] for row in value['mods']])
        self.assertEqual(str(self.root / 'First'), self.validate()['First'])
        with self.assertRaises(FileExistsError):
            self.create()

    def test_lock_records_engine_and_selected_layer_and_rejects_wrong_or_legacy_context(self):
        write_game_jar(self.game, 22)
        current = self.root / 'First/42.22'
        current.mkdir()
        (current / 'mod.info').write_text('id=First\nversion=2.0\n')
        value = self.create()
        self.assertEqual([42, 22], value['game_version'])
        self.assertEqual('42.22', value['mods'][0]['selected_layer'])
        self.assertEqual('2.0', value['mods'][0]['version'])
        self.validate()
        for change in ({'game_version': [42, 21]}, {'game_version': None}):
            self.output.write_text(json.dumps(dict(value, **change)))
            with self.assertRaisesRegex(ValueError, 'engine version'):
                self.validate()
        self.output.write_text(json.dumps(value))
        value['mods'][0]['selected_layer'] = '42'
        self.output.write_text(json.dumps(value))
        with self.assertRaisesRegex(ValueError, 'Selected mod layer'):
            self.validate()

    def test_invalid_selected_ids_are_rejected_before_resolving_sources(self):
        for value in ('First;First', 'First;;Second', 'First;', 'First;../Second', 'First; Second', ''):
            with self.subTest(value=value):
                self.ini.write_text('Mods=' + value + '\n')
                with self.assertRaisesRegex(ValueError, 'invalid or duplicate Mod IDs'):
                    self.create()
                self.assertFalse(self.output.exists())

    def test_missing_mod_blocks_lock_without_output(self):
        self.ini.write_text('Mods=Missing\n')
        with self.assertRaisesRegex(ValueError, 'Missing'):
            self.create()
        self.assertFalse(self.output.exists())

    def test_lock_output_cannot_mutate_its_selected_source(self):
        alias = self.root / 'source-alias'
        alias.symlink_to(self.root / 'First', target_is_directory=True)
        for destination in (self.root / 'First/pack.json', alias / 'nested/pack.json'):
            with self.subTest(destination=destination):
                self.output = destination
                with self.assertRaisesRegex(ValueError, 'outside selected mod sources'):
                    self.create()
                self.assertFalse(destination.exists())
                self.assertFalse((self.root / 'First/nested').exists())
        self.assertEqual((self.root / 'First/42/source.lua').read_text(), 'return true\n')

    def test_linked_inputs_are_rejected_when_creating_and_validating_locks(self):
        outside = self.root / 'external'
        outside.mkdir()
        (outside / 'source.lua').write_text('external content')
        self.create()
        for target in (outside, outside / 'source.lua', outside / 'missing'):
            with self.subTest(target=target):
                link = self.root / 'First/42/linked'
                link.symlink_to(target, target_is_directory=target == outside)
                try:
                    with self.assertRaisesRegex(ValueError, 'symlinks are unsupported'):
                        self.validate()
                    fresh = self.root / 'fresh-lock.json'
                    with self.assertRaisesRegex(ValueError, 'symlinks are unsupported'):
                        pack.create(self.root, fresh, self.game)
                    self.assertFalse(fresh.exists())
                finally:
                    link.unlink()
        self.assertEqual((outside / 'source.lua').read_text(), 'external content')
        self.validate()

    def test_common_only_b42_metadata_precedes_root_b41_id_and_version(self):
        root = self.root / 'First'
        shutil.rmtree(root / '42')
        (root / 'common').mkdir()
        (root / 'common/mod.info').write_text('id=First\nmodversion=1.1.5\n')
        (root / 'mod.info').write_text('id=LegacyFirst\nversion=1.0.5\n')
        value = self.create()
        self.assertEqual('First', value['mods'][0]['id'])
        self.assertEqual('1.1.5', value['mods'][0]['version'])
        self.assertEqual(str(root), self.validate()['First'])
        self.assertFalse((root / '42.0').exists())

    def test_numeric_layer_metadata_keeps_precedence_over_common_and_root(self):
        root = self.root / 'First'
        (root / 'common').mkdir()
        (root / 'common/mod.info').write_text('id=OlderCommonFirst\nversion=0.5\n')
        (root / 'mod.info').write_text('id=LegacyFirst\nversion=0.1\n')
        value = self.create()
        self.assertEqual('1.2.3', value['mods'][0]['version'])

    def test_root_metadata_cannot_make_a_versioned_mod_loadable(self):
        root = self.root / 'First'
        (root / '42/mod.info').rename(root / 'mod.info')
        with self.assertRaisesRegex(ValueError, 'Missing B42 version/common mod.info'):
            self.create()
        self.assertFalse(self.output.exists())

    def test_added_removed_and_changed_mod_files_invalidate_lock(self):
        self.create()
        path = self.root / 'First/42/source.lua'
        for change in ('add', 'remove', 'modify'):
            original = path.read_bytes()
            extra = path.parent / 'extra.lua'
            if change == 'add': extra.write_text('extra')
            elif change == 'remove': path.unlink()
            else: path.write_text('changed')
            with self.subTest(change=change), self.assertRaisesRegex(ValueError, 'First'):
                self.validate()
            if extra.exists(): extra.unlink()
            path.write_bytes(original)

    def test_mod_order_selected_settings_and_game_drift_are_rejected(self):
        self.create()
        with self.assertRaisesRegex(ValueError, 'ordered'):
            self.validate(['Second', 'First'])
        original = self.ini.read_bytes()
        self.ini.write_text('Mods=Second;First\n')
        with self.assertRaisesRegex(ValueError, 'INI'):
            self.validate()
        self.ini.write_bytes(original)
        (self.game / 'projectzomboid.jar').write_bytes(b'new engine')
        with self.assertRaisesRegex(ValueError, 'Game build'):
            self.validate()

    def test_malformed_lock_is_rejected(self):
        for value in ([], {}, {'schema_version': 1, 'mods': [{'id': '../escape'}]}):
            self.output.write_text(json.dumps(value))
            with self.subTest(value=value), self.assertRaises(ValueError):
                self.validate()

    def test_lock_cannot_claim_a_different_pack_under_the_same_ini_hash(self):
        value = self.create()
        value['selected_settings']['Mods'] = 'First'
        value['mods'] = value['mods'][:1]
        self.output.write_text(json.dumps(value))
        with self.assertRaisesRegex(ValueError, 'actual selected INI'):
            self.validate(['First'])

    def test_git_metadata_is_excluded_but_other_hidden_artifacts_remain_locked(self):
        source = self.root / 'First'
        for relative in ('.git/objects/data', '42/.git/config', '.github/runtime.yml', '.gitignore', '.gitkeep', 'notes.git'):
            path = source / relative
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text('original artifact')
        value = self.create()
        files = value['mods'][0]['files']
        self.assertFalse(any('.git' in Path(name).parts for name in files))
        for relative in ('.github/runtime.yml', '.gitignore', '.gitkeep', 'notes.git'):
            self.assertIn(relative, files)
        (source / '.git/objects/data').write_text('changed Git object')
        (source / '42/.git/config').write_text('changed Git config')
        self.validate()
        for relative in ('.github/runtime.yml', '.gitignore', '.gitkeep', 'notes.git'):
            path = source / relative
            path.write_text('changed runtime artifact')
            with self.subTest(relative=relative), self.assertRaisesRegex(ValueError, 'changed locked mod'):
                self.validate()
            path.write_text('original artifact')

    def test_git_pointer_file_and_git_symlink_are_never_opened_as_artifacts(self):
        git = self.root / 'First/.git'
        git.write_text('gitdir: /unavailable/private/metadata')
        self.create()
        git.write_text('gitdir: /different/metadata')
        self.validate()
        git.unlink()
        git.symlink_to(self.root / 'missing-git-data')
        self.validate()

    def test_schema_one_and_unknown_policies_require_explicit_lock_regeneration(self):
        original = self.create()
        legacy = dict(original, schema_version=1)
        legacy.pop('input_policy')
        self.output.write_text(json.dumps(legacy))
        for check in (lambda: pack.read(self.output), self.validate):
            with self.assertRaisesRegex(ValueError, 'schema 1.*regenerate.*lock-pack'):
                check()
        for policy in (None, 'whole-tree', 'future-policy'):
            self.output.write_text(json.dumps(dict(original, input_policy=policy)))
            with self.subTest(policy=policy), self.assertRaisesRegex(ValueError, 'input_policy.*regenerate'):
                self.validate()

    def test_v2_lock_cannot_include_git_entries_despite_its_declared_policy(self):
        value = self.create()
        value['mods'][0]['files']['.git/config'] = 'a' * 64
        self.output.write_text(json.dumps(value))
        with self.assertRaisesRegex(ValueError, 'mod file entry'):
            pack.read(self.output)
