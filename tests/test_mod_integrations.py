"""Locked integration checks consume the same effective files as Build 42."""
from contextlib import redirect_stdout
import io
import json
from pathlib import Path
import sys
import tempfile
from types import SimpleNamespace
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from tools import mod_integrations, run_tests
from tools.queue_checks import pack
from tests.support.game_version import write_game_jar


class ModIntegrations(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name).resolve()
        self.game = self.root / 'game'
        self.game.mkdir()
        write_game_jar(self.game)
        (self.root / 'SurvivorQoL-selected.ini').write_text('Mods=Navigator;TVRadio_ReInvented\n')
        self.nav = self.root / 'Navigator/42.13/media/lua/client/NavigatorRadio'
        for folder, id in [('Navigator/42.13', 'Navigator'), ('TVRadio_ReInvented/common', 'TVRadio_ReInvented')]:
            self.write(self.root / folder / 'mod.info', 'id=' + id + '\n')
        for name in ('MonitorConfig.lua', 'MonitorRender.lua', 'NavigatorMonitorDrag.lua'):
            self.write(self.nav / name, name)
        self.tv = self.root / 'TVRadio_ReInvented/common/media/lua/client/RadioCom/RadioWindowModules/RWMMergedTV.lua'
        self.write(self.tv, 'upstream TV')
        self.write(self.tv.parent.parent / 'ISRadioWindow.lua', 'upstream window')
        for name in ('Radio', 'CarRadio', 'HAM', 'WalkieTalkie'):
            self.write(self.tv.parent / ('RWMMerged' + name + '.lua'), 'upstream ' + name)
        self.lock = self.root / 'pack.json'

    def write(self, path, text):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
        return path

    def select(self, identifier, folder):
        self.write(self.root / folder / 'mod.info', 'id=' + identifier + '\n')
        ini = self.root / 'SurvivorQoL-selected.ini'
        ini.write_text(ini.read_text().strip() + ';' + identifier + '\n')

    def cleanui(self, full=False):
        self.select('CleanUI', 'CleanUI/42.19')
        root = self.root / 'CleanUI/42.19/media/lua/client'
        self.write(root / 'ISUI/ISInventoryPane.lua', 'CleanUI pane')
        if full:
            for relative, text in (
                    ('ISUI/ISInventoryPageTransferHandler.lua', 'CleanUI transfer handler'),
                    ('ISUI/ISInventoryPaneContextMenu.lua', 'CleanUI context'),
                    ('ISUI/CleanUI_ModOptions.lua', 'CleanUI options'),
                    ('CleanUI/CleanUI_ActiveIDs.lua', 'CleanUI active IDs'),
                    ('ISUI/ISInventoryPage.lua', 'CleanUI page'),
                    ('CleanUI/Vanilla/CleanUI_Vanilla_ISInventoryPane.lua', 'CleanUI vanilla pane'),
                    ('CleanUI/Vanilla/CleanUI_Vanilla_ISInventoryPage.lua', 'CleanUI vanilla page')):
                self.write(root / relative, text)
        return root

    def containers(self, full=False):
        self.select('EURY_CONTAINERS', 'BetterContainers/42.20')
        root = self.root / 'BetterContainers/42.20/media/lua/client/BetterContainers'
        for relative, text in (
                ('Categorize/CategoryFilters.lua', 'category filters'),
                ('Categorize/InventoryCategory.lua', 'inventory category'),
                ('Categorize/CategoryStore.lua', 'category store'),
                ('Categorize/FluidCategories.lua', 'fluid categories'),
                ('_IO/IniWriter.lua', 'INI writer'),
                ('_IO/_IO.lua', 'INI IO'),
                ('_IO/Storage.lua', 'storage'),
                ('_IO/Migration.lua', 'migration')):
            self.write(root / relative, text)
        if full:
            self.write(root / 'Upgrades/FoodFreshness.lua', 'BC freshness')
            self.write(root / 'Proximity/Proximity_SmartDeposit.lua', 'BC smart deposit')
            self.write(root / 'Proximity.lua', 'BC proximity')
            self.write(root / 'Proximity/Proximity_ISInventoryPane.lua', 'BC proximity pane')
            self.write(root / 'Proximity/Proximity_ISInventoryPage.lua', 'BC proximity page')
            self.write(root / 'Customize/Customize_ISInventoryPage.lua', 'BC page customizer')
        return root

    def configure(self, integrations=(), requested=(), **overrides):
        args = SimpleNamespace(integration=list(integrations), pack_lock=self.lock, game=self.game,
                               navigator_source=None, tv_source=None,
                               native_radio_root=None, native_action_root=None, native_inventory_pane=None,
                               cleanui_inventory_pane=None, mpff_source=None, bc_filter_source=None,
                               medicine_framework_source=None)
        for key, value in overrides.items():
            setattr(args, key, value)
        requested = set(requested)
        with redirect_stdout(io.StringIO()):
            mod_integrations.configure(args, self.root, requested)
        return args, requested

    def bound(self, args, test):
        values = {}
        mod_integrations.bind_sources(SimpleNamespace(globals=lambda: values), test, args)
        return values

    def lock_sources(self):
        pack.create(self.root, self.lock, self.game)

    def test_tv_controls_bind_stock_window_and_all_identity_sensitive_modules(self):
        self.lock_sources()
        args, _ = self.configure(requested=['test_tv_controls.lua'])
        self.assertEqual({'TVSource': 'upstream TV', 'NativeTVWindowSource': 'upstream window',
                          **{name + 'Source': 'upstream ' + name
                             for name in ('Radio', 'CarRadio', 'HAM', 'WalkieTalkie')}},
                         self.bound(args, 'test_tv_controls.lua'))

    def test_borrowing_composition_locks_native_and_toolkit_without_external_restoration(self):
        self.select('PZSurvivorToolkit', 'Toolkit/42')
        self.lock_sources()
        for name in ('test_action_queue_borrowing_composition.lua', 'test_action_queue_lamp_restoration.lua',
                     'test_action_queue_tool_wear.lua'):
            args, requested = self.configure(requested=[name])
            self.assertEqual({name}, requested)
            self.assertEqual(self.root / 'Toolkit', args.toolkit_source)
            self.assertEqual(self.game / 'media/lua', args.native_action_root)
            self.assertEqual({}, args.integration_sources)
            with self.assertRaisesRegex(ValueError, 'toolkit-source differs'):
                self.configure(requested=[name], toolkit_source=self.root / 'other-candidate')
            with self.assertRaisesRegex(ValueError, 'native-action-root differs'):
                self.configure(requested=[name], native_action_root=self.root / 'other-game')

    def test_restoration_composition_keeps_cleanui_optional_and_binds_its_actual_context(self):
        self.select('PZSurvivorToolkit', 'Toolkit/42')
        name = 'test_action_queue_restoration_composition.lua'
        self.lock_sources()
        args, _ = self.configure(requested=[name])
        self.assertNotIn('CleanUIInventoryPaneSource', self.bound(args, name))
        self.assertTrue(mod_integrations.has_required_input(name, 'cleanui_inventory_pane', args))
        self.assertFalse(mod_integrations.has_required_input(name, 'undeclared_option', args))

        clean = self.cleanui()
        context = self.write(clean / 'ISUI/ISInventoryPaneContextMenu.lua', 'selected complete context')
        self.write(self.root / 'CleanUI/common/media/lua/client/ISUI/ISInventoryPaneContextMenu.lua', 'common context')
        self.lock.unlink()
        self.lock_sources()
        args, _ = self.configure(requested=[name], cleanui_inventory_pane=clean / 'ISUI/ISInventoryPane.lua')
        values = self.bound(args, name)
        self.assertEqual('CleanUI pane', values['CleanUIInventoryPaneSource'])
        self.assertEqual('selected complete context', values['CleanUIInventoryContextMenuSource'])
        self.assertEqual(context, args.integration_sources[name]['CleanUIInventoryContextMenuSource'])

    def test_minihealth_restoration_binds_selected_treatment_and_candidate(self):
        self.select('MiniHealthPlus', 'MiniHealthPlus/42.20')
        self.select('PZSurvivorToolkit', 'Toolkit/42')
        name = 'test_action_queue_minihealth_restoration.lua'
        sources = mod_integrations.INTEGRATIONS['MiniHealthPlus']['tests'][name]
        for source in sources:
            self.write(self.root / 'MiniHealthPlus/42.20' / source.path, source.variable)
        self.lock_sources()
        args, requested = self.configure(['MiniHealthPlus'])
        self.assertEqual({name}, requested)
        self.assertEqual(self.root / 'Toolkit', args.toolkit_source)
        self.assertEqual('MiniHealthTreatmentSource', self.bound(args, name)['MiniHealthTreatmentSource'])

    def test_smart_radial_alarm_locks_selected_builder_and_toolkit_candidate(self):
        self.select('SmartRadialMenu', 'SmartRadialMenu/common')
        self.select('PZSurvivorToolkit', 'Toolkit/42')
        self.write(self.root / 'SmartRadialMenu/42/mod.info', 'id=SmartRadialMenu\n')
        relative = 'media/lua/client/SRMSliceActions.lua'
        self.write(self.root / 'SmartRadialMenu/common' / relative, 'common builder')
        current = self.write(self.root / 'SmartRadialMenu/42' / relative, 'selected builder')
        self.lock_sources()
        name = 'test_action_queue_smart_radial_alarm.lua'
        args, requested = self.configure(['SmartRadialMenu'])
        self.assertEqual({name}, requested)
        self.assertEqual(self.root / 'Toolkit', args.toolkit_source)
        self.assertEqual(current, args.integration_sources[name]['SmartRadialAlarmSource'])
        self.assertEqual('selected builder', self.bound(args, name)['SmartRadialAlarmSource'])
        self.assertTrue(mod_integrations.has_required_input(name, 'smart_radial_source', args))
        with self.assertRaisesRegex(ValueError, 'smart-radial-source differs'):
            self.configure(['SmartRadialMenu'], smart_radial_source=self.root / 'other')

    def test_vro_repairs_bind_effective_workshop_sources(self):
        self.select('VehicleRepairOverhaul', 'VRO/common')
        self.select('PZSurvivorToolkit', 'Toolkit/42')
        self.write(self.root / 'VRO/42/mod.info', 'id=VehicleRepairOverhaul\n')
        names = ('test_action_queue_vro_materials.lua', 'test_action_queue_vro_special.lua')
        spec = mod_integrations.INTEGRATIONS['VehicleRepairOverhaul']
        for name in names:
            for source in spec['tests'][name]:
                self.write(self.root / 'VRO/common' / source.path, source.variable)
        relative = 'media/lua/client/VRO_NearbyInventory.lua'
        current = self.write(self.root / 'VRO/42' / relative, 'selected nearby inventory')
        self.lock_sources()
        args, _ = self.configure(requested=names)
        self.assertEqual(current, args.integration_sources[names[0]]['VRONearbySource'])
        self.assertEqual('selected nearby inventory', self.bound(args, names[0])['VRONearbySource'])
        self.assertEqual('VROHeaterCommandSource', self.bound(args, names[1])['VROHeaterCommandSource'])
        self.assertEqual(self.game / 'media/lua', args.native_action_root)
        self.assertEqual(self.root / 'Toolkit', args.toolkit_source)

    def test_one_profile_selects_its_exact_checks_and_source_layer(self):
        self.write(self.root / 'Navigator/43/media/lua/client/NavigatorRadio/MonitorRender.lua', 'unsupported')
        self.write(self.root / 'Navigator/common/media/lua/client/NavigatorRadio/MonitorRender.lua', 'common')
        self.lock_sources()
        args, requested = self.configure(['Navigator'])
        self.assertEqual({'test_navigator.lua'}, requested)
        self.assertEqual({'NativeNavigatorConfig': 'MonitorConfig.lua',
                          'NativeNavigatorRender': 'MonitorRender.lua',
                          'NativeNavigatorDrag': 'NavigatorMonitorDrag.lua'}, self.bound(args, 'test_navigator.lua'))
        self.assertEqual(self.nav / 'MonitorRender.lua', args.integration_sources['test_navigator.lua']['NativeNavigatorRender'])
        self.assertIsNone(args.native_action_root)
        self.assertEqual({}, self.bound(args, 'test_tv_videos.lua'))

    def test_profile_uses_engine_minor_for_newest_layer_and_common_fallback(self):
        write_game_jar(self.game, minor=22)
        current = self.root / 'Navigator/42.22/media/lua/client/NavigatorRadio'
        self.write(self.root / 'Navigator/42.22/mod.info', 'id=Navigator\n')
        self.write(current / 'MonitorRender.lua', '42.22 render')
        self.write(self.root / 'Navigator/42.23/media/lua/client/NavigatorRadio/MonitorRender.lua', 'future render')
        common = self.write(self.root / 'Navigator/common/media/lua/client/NavigatorRadio/MonitorConfig.lua', 'common config')
        self.write(self.root / 'Navigator/common/media/lua/client/NavigatorRadio/NavigatorMonitorDrag.lua', 'common drag')
        self.lock_sources()
        args, requested = self.configure(['Navigator'])
        self.assertEqual({'test_navigator.lua'}, requested)
        self.assertEqual({'NativeNavigatorConfig': 'common config', 'NativeNavigatorRender': '42.22 render',
                          'NativeNavigatorDrag': 'common drag'}, self.bound(args, 'test_navigator.lua'))
        self.assertEqual(common, args.integration_sources['test_navigator.lua']['NativeNavigatorConfig'])

    def test_locked_source_binding_accepts_only_v2_policy_and_ignores_git_metadata_drift(self):
        git = self.root / 'Navigator/.git'
        git.mkdir()
        (git / 'config').write_text('initial Git metadata')
        self.lock_sources()
        (git / 'config').write_text('changed Git metadata')
        args, _ = self.configure(['Navigator'])
        self.assertEqual(self.nav / 'MonitorRender.lua', args.integration_sources['test_navigator.lua']['NativeNavigatorRender'])
        value = json.loads(self.lock.read_text())
        value.update(schema_version=1)
        value.pop('input_policy')
        self.lock.write_text(json.dumps(value))
        with self.assertRaisesRegex(ValueError, 'schema 1.*regenerate.*lock-pack'):
            self.configure(['Navigator'])

    def test_common_only_tv_named_check_does_not_require_window_or_native_radio(self):
        (self.tv.parent.parent / 'ISRadioWindow.lua').unlink()
        self.lock_sources()
        args, requested = self.configure(requested=['test_tv_videos.lua'])
        self.assertEqual({'test_tv_videos.lua'}, requested)
        self.assertEqual({'TVSource': 'upstream TV'}, self.bound(args, 'test_tv_videos.lua'))
        self.assertEqual(self.tv, args.integration_sources['test_tv_videos.lua']['TVSource'])
        self.assertIsNone(args.native_radio_root)

    def test_b42_checks_cannot_fall_back_to_legacy_root_sources(self):
        for identifier, source, test in (
                ('Navigator', self.nav / 'MonitorConfig.lua', 'test_navigator.lua'),
                ('TVRadio_ReInvented', self.tv, 'test_tv_videos.lua')):
            with self.subTest(id=identifier):
                relative = source.relative_to(self.root / identifier).parts[1:]
                self.write(self.root.joinpath(identifier, *relative), source.read_text())
                source.unlink()
                self.lock_sources()
                with self.assertRaisesRegex(ValueError, 'Missing upstream source'):
                    self.configure(requested=[test])
                self.lock.unlink()

    def test_effective_source_uses_common_fallback_and_rejects_root_only_mods(self):
        source = self.nav / 'MonitorConfig.lua'
        relative = source.relative_to(self.root / 'Navigator/42.13')
        common = self.root / 'Navigator/common' / relative
        self.write(common, 'common fallback')
        source.unlink()
        self.assertEqual(common, mod_integrations.source_path(self.root / 'Navigator', relative, version=(42, 21)))
        self.write(self.root / 'Standalone' / relative, 'root-only mod')
        with self.assertRaisesRegex(ValueError, 'Missing upstream source'):
            mod_integrations.source_path(self.root / 'Standalone', relative, version=(42, 21))

    def test_owned_quartermaster_is_not_an_upstream_integration(self):
        self.assertNotIn('Quartermaster', mod_integrations.INTEGRATIONS)
        self.assertFalse(any(test.startswith('test_quartermaster_')
                             for spec in mod_integrations.INTEGRATIONS.values() for test in spec['tests']))

    def test_source_and_game_drift_are_rejected(self):
        self.lock_sources()
        self.write(self.nav / 'MonitorRender.lua', 'changed upstream')
        with self.assertRaisesRegex(ValueError, 'changed locked mod: Navigator'):
            self.configure(['Navigator'])
        (self.game / 'projectzomboid.jar').write_bytes(b'updated')
        with self.assertRaisesRegex(ValueError, 'Game build differs'):
            self.configure(['Navigator'])

    def test_missing_current_source_is_not_an_absent_mod_pass(self):
        (self.nav / 'MonitorRender.lua').unlink()
        self.lock_sources()
        with self.assertRaisesRegex(ValueError, 'Missing upstream source'):
            self.configure(['Navigator'])

    def test_conflicting_manual_source_and_native_root_are_rejected(self):
        self.lock_sources()
        self.configure(['Navigator'], navigator_source=self.nav)
        with self.assertRaisesRegex(ValueError, 'differs from locked'):
            self.configure(['Navigator'], navigator_source=self.root / 'other')
        with self.assertRaisesRegex(ValueError, 'differs from --game'):
            self.configure(['TVRadio_ReInvented'], native_radio_root=self.root / 'other')

    def test_layered_required_inputs_bind_every_effective_file(self):
        (self.nav / 'MonitorConfig.lua').unlink()
        common = self.write(self.root / 'Navigator/common/media/lua/client/NavigatorRadio/MonitorConfig.lua', 'common config')
        self.lock_sources()
        args, requested = self.configure(['Navigator'])
        self.assertEqual({'test_navigator.lua'}, requested)
        self.assertEqual(common, args.integration_sources['test_navigator.lua']['NativeNavigatorConfig'])
        self.assertEqual({'NativeNavigatorConfig': 'common config', 'NativeNavigatorRender': 'MonitorRender.lua',
                          'NativeNavigatorDrag': 'NavigatorMonitorDrag.lua'}, self.bound(args, 'test_navigator.lua'))
        # A directory override cannot describe this effective mixed-layer tree.
        with self.assertRaisesRegex(ValueError, 'differs from locked'):
            self.configure(['Navigator'], navigator_source=self.nav)

    def test_missing_pack_game_and_selection_are_explicit_errors(self):
        for overrides in ({'pack_lock': None}, {'game': None}):
            with self.subTest(overrides=overrides), self.assertRaisesRegex(ValueError, 'require --pack-lock and --game'):
                self.configure(['Navigator'], **overrides)
        with self.assertRaisesRegex(ValueError, 'Select --integration'):
            self.configure()

    def test_full_cleanui_profile_includes_transfer_and_page_consumers(self):
        clean = self.cleanui(full=True)
        self.containers(full=True)
        self.lock_sources()
        args, requested = self.configure(['CleanUI'])
        self.assertEqual({'test_inventory_tags.lua', 'test_inventory_filter.lua', 'test_inventory_search.lua',
                          'test_inventory_layout.lua', 'test_inventory_interaction.lua', 'test_inventory_category_groups.lua',
                          'test_inventory_transfer_operations.lua', 'test_container_configuration_menus.lua',
                          'test_smart_deposit.lua', 'test_inventory_refresh.lua', 'test_bc_inventory_classes.lua',
                          'test_warehouse_workload_affinity.lua'}, requested)
        self.assertEqual({'CleanUIInventoryPaneSource': 'CleanUI pane',
                          'CleanUIVanillaInventoryPaneSource': 'CleanUI vanilla pane'},
                         self.bound(args, 'test_inventory_transfer_operations.lua'))
        page = self.bound(args, 'test_container_configuration_menus.lua')
        self.assertEqual('CleanUI page', page['CleanUIInventoryPageSource'])
        self.assertEqual('CleanUI vanilla page', page['CleanUIVanillaInventoryPageSource'])
        self.assertEqual('BC page customizer', page['NativeBCPageCustomizerSource'])
        self.assertEqual(clean / 'ISUI/ISInventoryPane.lua',
                         args.integration_sources['test_inventory_filter.lua']['CleanUIInventoryPaneSource'])
        self.assertEqual({'CleanUIInventoryPaneSource': 'CleanUI pane'},
                         self.bound(args, 'test_inventory_category_groups.lua'))
        for test in ('test_inventory_search.lua', 'test_inventory_tags.lua'):
            self.assertEqual('CleanUI active IDs', self.bound(args, test)['CleanUIActiveIDsSource'])
        self.assertEqual(self.game / 'media/lua', args.native_action_root)
        self.assertEqual(self.game / 'media/lua/client/ISUI/ISInventoryPane.lua', args.native_inventory_pane)

    def test_named_pane_check_does_not_require_unrelated_cleanui_files(self):
        self.cleanui()
        self.lock_sources()
        args, requested = self.configure(requested=['test_inventory_filter.lua'])
        self.assertEqual({'test_inventory_filter.lua'}, requested)
        self.assertEqual({'CleanUIInventoryPaneSource': 'CleanUI pane'}, self.bound(args, 'test_inventory_filter.lua'))
        self.assertIsNone(args.native_action_root)

    def test_common_pane_does_not_select_stale_common_handler(self):
        root = self.cleanui()
        pane = root / 'ISUI/ISInventoryPane.lua'
        common = self.root / 'CleanUI/common/media/lua/client/ISUI'
        self.write(common / pane.name, pane.read_text())
        pane.unlink()
        self.write(common / 'ISInventoryPageTransferHandler.lua', 'stale common handler')
        current = self.write(root / 'ISUI/ISInventoryPageTransferHandler.lua', 'selected handler')
        self.lock_sources()
        args, _ = self.configure(requested=['test_inventory_filter.lua'])
        self.assertEqual(current, args.integration_sources['test_inventory_filter.lua']['CleanUIInventoryTransferHandlerSource'])
        self.assertEqual({'CleanUIInventoryPaneSource': 'CleanUI pane',
                          'CleanUIInventoryTransferHandlerSource': 'selected handler'},
                         self.bound(args, 'test_inventory_filter.lua'))
        with self.assertRaisesRegex(ValueError, 'differs from locked'):
            self.configure(requested=['test_inventory_filter.lua'], cleanui_inventory_pane=common / pane.name)

    def test_selected_pane_keeps_common_only_handler(self):
        self.cleanui()
        self.write(self.root / 'CleanUI/common/media/lua/client/ISUI/ISInventoryPageTransferHandler.lua', 'common handler')
        self.lock_sources()
        args, _ = self.configure(requested=['test_inventory_filter.lua'])
        self.assertEqual({'CleanUIInventoryPaneSource': 'CleanUI pane',
                          'CleanUIInventoryTransferHandlerSource': 'common handler'},
                         self.bound(args, 'test_inventory_filter.lua'))

    def test_cleanui_native_input_override_must_match_locked_game(self):
        clean = self.cleanui(full=True)
        self.containers(full=True)
        self.lock_sources()
        cases = [('test_inventory_filter.lua', 'native_inventory_pane',
                  self.game / 'media/lua/client/ISUI/ISInventoryPane.lua'),
                 ('test_inventory_transfer_operations.lua', 'native_action_root', self.game / 'media/lua'),
                 ('test_container_configuration_menus.lua', 'native_action_root', self.game / 'media/lua')]
        for test, option, path in cases:
            with self.subTest(test=test):
                self.configure(requested=[test], **{option: path})
                with self.assertRaisesRegex(ValueError, 'differs from --game'):
                    self.configure(requested=[test], **{option: self.root / 'other'})
        self.configure(requested=['test_inventory_filter.lua'], cleanui_inventory_pane=clean / 'ISUI/ISInventoryPane.lua')

    def test_full_container_profile_binds_smart_deposit_and_customizer(self):
        self.cleanui(full=True)
        self.containers(full=True)
        self.lock_sources()
        args, requested = self.configure(['EURY_CONTAINERS'])
        self.assertEqual({'test_bc_filter_compat.lua', 'test_smart_deposit.lua', 'test_container_configuration_menus.lua',
                          'test_inventory_refresh.lua', 'test_bc_inventory_classes.lua', 'test_inventory_freshness.lua',
                          'test_inventory_search.lua', 'test_inventory_tags.lua'}, requested)
        self.assertEqual({'NativeBCFreshnessSource': 'BC freshness'}, self.bound(args, 'test_inventory_freshness.lua'))
        for test in ('test_inventory_search.lua', 'test_inventory_tags.lua'):
            self.assertEqual('inventory category', self.bound(args, test)['NativeBCInventoryCategorySource'])
            self.assertEqual('category store', self.bound(args, test)['NativeBCCategoryStoreSource'])
            self.assertEqual('fluid categories', self.bound(args, test)['NativeBCFluidCategoriesSource'])
        self.assertEqual({'NativeBCFilterSource': 'category filters',
                          'NativeBCInventoryCategorySource': 'inventory category',
                          'NativeBCCategoryStoreSource': 'category store',
                          'NativeBCFluidCategoriesSource': 'fluid categories',
                          'NativeBCIniWriterSource': 'INI writer',
                          'NativeBCIOSource': 'INI IO',
                          'NativeBCStorageSource': 'storage',
                          'NativeBCMigrationSource': 'migration'}, self.bound(args, 'test_bc_filter_compat.lua'))
        smart = self.bound(args, 'test_smart_deposit.lua')
        self.assertEqual('BC smart deposit', smart['NativeBCSmartDepositSource'])
        refresh = self.bound(args, 'test_inventory_refresh.lua')
        self.assertEqual('BC proximity', refresh['NativeBCProximitySource'])
        self.assertEqual('BC proximity pane', refresh['NativeBCProximityPaneSource'])
        self.assertEqual('CleanUI page', refresh['CleanUIInventoryPageSource'])
        self.assertEqual('CleanUI page', smart['CleanUIInventoryPageSource'])
        self.assertEqual('BC page customizer',
                         self.bound(args, 'test_container_configuration_menus.lua')['NativeBCPageCustomizerSource'])
        self.assertEqual(self.game / "media/lua/client/ISUI/ISInventoryPane.lua", args.native_inventory_pane)

    def test_native_ui_family_binds_selected_context_without_expanding_inventory_profile(self):
        self.cleanui(full=True)
        self.lock_sources()
        for name in ('test_action_queue_fire.lua', 'test_action_queue_generators.lua', 'test_action_queue_health.lua'):
            with self.subTest(test=name):
                args, requested = self.configure(requested=[name])
                self.assertEqual({name}, requested)
                bound = self.bound(args, name)
                self.assertEqual('CleanUI context', bound['NativeCleanUIInventoryContextSource'])
                path = args.integration_sources[name]['NativeCleanUIInventoryContextSource']
                self.assertEqual(str(path), bound['NativeCleanUIInventoryContextSourcePath'])
                self.assertEqual('ISInventoryPaneContextMenu.lua', path.name)

    def test_named_container_filter_does_not_require_unrelated_sources(self):
        self.containers()
        self.lock_sources()
        args, requested = self.configure(requested=['test_bc_filter_compat.lua'])
        self.assertEqual({'test_bc_filter_compat.lua'}, requested)
        self.assertEqual({'NativeBCFilterSource': 'category filters',
                          'NativeBCInventoryCategorySource': 'inventory category',
                          'NativeBCCategoryStoreSource': 'category store',
                          'NativeBCFluidCategoriesSource': 'fluid categories',
                          'NativeBCIniWriterSource': 'INI writer',
                          'NativeBCIOSource': 'INI IO',
                          'NativeBCStorageSource': 'storage',
                          'NativeBCMigrationSource': 'migration'}, self.bound(args, 'test_bc_filter_compat.lua'))
        self.assertIsNone(args.native_action_root)

    def test_container_filter_helpers_use_per_file_layers_and_are_required(self):
        root = self.containers()
        helper = root / 'Categorize/InventoryCategory.lua'
        common = self.write(self.root / 'BetterContainers/common/media/lua/client/BetterContainers'
                            / 'Categorize/InventoryCategory.lua', 'common inventory category')
        helper.unlink()
        self.lock_sources()
        args, requested = self.configure(requested=['test_bc_filter_compat.lua'])
        sources = args.integration_sources['test_bc_filter_compat.lua']
        self.assertEqual({'test_bc_filter_compat.lua'}, requested)
        self.assertEqual(root / 'Categorize/CategoryFilters.lua', sources['NativeBCFilterSource'])
        self.assertEqual(common, sources['NativeBCInventoryCategorySource'])
        bound = self.bound(args, 'test_bc_filter_compat.lua')
        self.assertEqual('common inventory category', bound['NativeBCInventoryCategorySource'])
        (root / 'Categorize/CategoryStore.lua').unlink()
        self.lock.unlink()
        self.lock_sources()
        with self.assertRaisesRegex(ValueError, 'Missing upstream source: .*Categorize/CategoryStore.lua'):
            self.configure(requested=['test_bc_filter_compat.lua'])

    def test_speed_profile_binds_exact_sources_without_other_checks(self):
        self.select('MPFastForward', 'MPFastForward/42')
        mpff = self.root / 'MPFastForward/42/media/lua'
        for name in ('shared/MPFastForward_Config.lua', 'server/MPFastForward_Server.lua',
                     'client/MPFastForward_Client.lua', 'client/ui/MPFF_Panel.lua'):
            self.write(mpff / name, name)
        self.lock_sources()
        for named in (False, True):
            with self.subTest(named=named):
                args, requested = (self.configure(requested=['test_mpff_compat.lua']) if named
                                   else self.configure(['MPFastForward']))
                self.assertEqual({'test_mpff_compat.lua'} if named else {'test_mpff_compat.lua', 'test_alarm_clock.lua'}, requested)
                self.assertEqual({'NativeMPFFConfigSource': 'shared/MPFastForward_Config.lua',
                                  'NativeMPFFServerSource': 'server/MPFastForward_Server.lua'},
                                 self.bound(args, 'test_mpff_compat.lua'))
                self.assertIsNone(args.native_action_root)
        args, requested = self.configure(requested=['test_alarm_clock.lua'])
        self.assertEqual({'test_alarm_clock.lua'}, requested)
        self.assertEqual({'NativeMPFFConfigSource': 'shared/MPFastForward_Config.lua',
                          'NativeMPFFClientSource': 'client/MPFastForward_Client.lua',
                          'NativeMPFFPanelSource': 'client/ui/MPFF_Panel.lua'},
                         self.bound(args, 'test_alarm_clock.lua'))

    def test_moodle_framework_selects_active_source_without_unrelated_checks(self):
        self.select('MoodleFramework', 'MoodleFramework/42.13')
        for version in ('42.13', '42.20'):
            self.write(self.root / f'MoodleFramework/{version}/mod.info', 'id=MoodleFramework\n')
            self.write(self.root / f'MoodleFramework/{version}/media/lua/client/MF_ISMoodle.lua', version)
        self.write(self.root / 'MoodleFramework/common/media/lua/client/MF_ISMoodle.lua', 'common fallback')
        source = self.root / 'MoodleFramework/42.20/media/lua/client/MF_ISMoodle.lua'
        self.lock_sources()
        for named in (False, True):
            with self.subTest(named=named):
                selection = {'requested': ['test_medicine_moodles.lua']} if named else {'integrations': ['MoodleFramework']}
                args, requested = self.configure(**selection)
                self.assertEqual(source, args.integration_sources['test_medicine_moodles.lua']['NativeMedicineFrameworkSource'])
                self.assertEqual({'NativeMedicineFrameworkSource': '42.20'}, self.bound(args, 'test_medicine_moodles.lua'))
                self.assertEqual({'test_medicine_moodles.lua'}, requested)
                self.assertIsNone(args.native_action_root)
                self.assertIsNone(args.native_inventory_pane)
                self.configure(**selection, medicine_framework_source=source)
                with self.assertRaisesRegex(ValueError, 'differs from locked integration inputs'):
                    self.configure(**selection, medicine_framework_source=self.root / 'other/MF_ISMoodle.lua')

    def test_cart_named_check_binds_all_locked_inputs_without_a_manual_directory(self):
        self.select('SaucedCarts', 'SaucedCarts/42')
        name = 'test_action_queue_cart_transfer_binding.lua'
        spec = mod_integrations.INTEGRATIONS['SaucedCarts']
        cart_root = self.root / 'SaucedCarts/42/media/lua'
        for source in spec['tests'][name]:
            self.write(cart_root / source.path, source.path)
        # The locked per-file view can mix version and common directories.
        network = cart_root / 'shared/SaucedCarts/Network.lua'
        common = self.write(self.root / 'SaucedCarts/common/media/lua/shared/SaucedCarts/Network.lua', 'common network')
        network.unlink()
        self.lock_sources()
        args, requested = self.configure(requested=[name])
        self.assertEqual({name}, requested)
        self.assertIsNone(getattr(args, 'saucedcarts_source', None))
        self.assertEqual(self.game / 'media/lua', args.native_action_root)
        self.assertEqual(common, args.integration_sources[name]['CartBindingNetworkSource'])
        bound = self.bound(args, name)
        self.assertEqual(str(common), bound['CartBindingNetworkSourcePath'])
        self.assertEqual('common network', bound['CartBindingNetworkSource'])
        self.assertEqual('shared/SaucedCarts/TimedActions/ISCartTransferAction.lua', bound['CartBindingActionSource'])
        self.assertEqual('client/SaucedCarts/Restrictions/TransferRestrictions.lua', bound['CartBindingRestrictionsSource'])
        self.assertTrue(mod_integrations.has_required_input(name, 'saucedcarts_source', args))
        del args.integration_sources[name]['CartBindingVisualSource']
        self.assertFalse(mod_integrations.has_required_input(name, 'saucedcarts_source', args))

    def test_cart_contract_uses_effective_paths_for_capacity_hooks_and_better_containers(self):
        self.select('SaucedCarts', 'SaucedCarts/42')
        name = 'test_action_queue_carts.lua'
        sources = mod_integrations.INTEGRATIONS['SaucedCarts']['tests'][name]
        expected = {}
        for source in sources:
            layer = 'common' if source.variable == 'CartCapacityOverrideSource' else '42'
            path = self.write(self.root / f'SaucedCarts/{layer}/media/lua' / source.path, source.variable)
            expected[source.variable] = path
        relative = 'media/lua/client/BetterContainers/Proximity/Proximity_ISInventoryTransferAction.lua'
        workshop = self.root / 'workshop'
        self.write(workshop / '3586216562/mods/BetterContainers/42.20' / relative, 'unselected Workshop wrapper')
        self.lock_sources()
        args, _ = self.configure(requested=[name], wishlist_workshop_root=workshop,
                                 wishlist_game_root=None, saucedcarts_source=None)

        class LuaGlobals(dict):
            __setattr__ = dict.__setitem__

        values = LuaGlobals()
        run_tests.configure_test_sources(SimpleNamespace(globals=lambda: values), name, args)
        self.assertNotIn('NativeBCTransferSource', values)
        self.assertNotIn('NativeWishlistWorkshopRoot', values)

        self.select('EURY_CONTAINERS', 'BetterContainers/42.20')
        self.write(self.root / 'BetterContainers/common' / relative, 'common wrapper')
        expected['NativeBCTransferSource'] = self.write(
            self.root / 'BetterContainers/42.20' / relative, 'NativeBCTransferSource')
        self.lock.unlink()
        self.lock_sources()

        args, requested = self.configure(requested=[name])
        self.assertEqual({name}, requested)
        self.assertEqual(self.game / 'media/lua', args.native_action_root)
        self.assertEqual(expected, args.integration_sources[name])
        bound = self.bound(args, name)
        for variable, path in expected.items():
            self.assertEqual(variable, bound[variable])
            self.assertEqual(str(path), bound[variable + 'Path'])

    def test_cart_directory_argument_keeps_its_actual_basename_and_client_siblings(self):
        name = 'test_action_queue_cart_transfer_binding.lua'
        spec = mod_integrations.INTEGRATIONS['SaucedCarts']
        anchor = self.root / 'manual/media/lua/shared/custom-cart-directory'
        for source in spec['tests'][name]:
            relative = Path(source.path).relative_to('shared/SaucedCarts') if source.path.startswith('shared/') else None
            path = anchor / relative if relative else self.root / 'manual/media/lua' / source.path
            self.write(path, source.path)
            self.assertEqual(path, mod_integrations.manual_source(spec, anchor, source))
        args = SimpleNamespace(saucedcarts_source=anchor)
        bound = self.bound(args, name)
        for source in spec['tests'][name]:
            self.assertEqual(source.path, bound[source.variable])
            self.assertEqual(str(mod_integrations.manual_source(spec, anchor, source)), bound[source.variable + 'Path'])

    def test_cart_client_hook_is_a_required_locked_input(self):
        self.select('SaucedCarts', 'SaucedCarts/42')
        name = 'test_action_queue_cart_transfer_binding.lua'
        spec = mod_integrations.INTEGRATIONS['SaucedCarts']
        for source in spec['tests'][name]:
            if source.variable != 'CartBindingVisualSource':
                self.write(self.root / 'SaucedCarts/42/media/lua' / source.path, source.path)
        self.lock_sources()
        with self.assertRaisesRegex(ValueError, 'Missing upstream source: .*VisualUpdateQueue.lua'):
            self.configure(requested=[name])

    def test_named_pending_inventory_repair_binds_shared_cleanui_files_from_common(self):
        root = self.cleanui(full=True)
        name = 'test_action_queue_inventory_repair_pending.lua'
        sources = mod_integrations.INTEGRATIONS['CleanUI']['tests'][name]
        for source in sources:
            self.write(root / source.path, source.variable)
        helper = root.parent / 'shared/CleanUI/CleanUI_FixingHelper.lua'
        common = self.write(self.root / 'CleanUI/common/media/lua/shared/CleanUI/CleanUI_FixingHelper.lua',
                            'reviewed common helper')
        helper.unlink()
        self.assertFalse((self.root / 'CleanUI/common/media/lua/client').exists())
        self.lock_sources()
        args, requested = self.configure(requested=[name])
        self.assertEqual({name}, requested)
        self.assertEqual(common, args.integration_sources[name]['CleanUIRepairHelperSource'])
        self.assertEqual('reviewed common helper', self.bound(args, name)['CleanUIRepairHelperSource'])
        self.assertEqual(self.game / 'media/lua', args.native_action_root)
        self.assertTrue(mod_integrations.has_required_input(name, 'cleanui_inventory_pane', args))
        del args.integration_sources[name]['CleanUIRepairActionSource']
        self.assertFalse(mod_integrations.has_required_input(name, 'cleanui_inventory_pane', args))
