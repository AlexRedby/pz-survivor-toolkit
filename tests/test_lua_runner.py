"""Focused selection must retain each test's setup and variants."""

from contextlib import redirect_stderr, redirect_stdout
import io
import json
from pathlib import Path
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from tests.support.game_version import write_game_jar
from tools import run_tests
from tools.queue_checks import pack


class LuaRunner(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.names = set(run_tests.discover_tests(run_tests.ROOT))
        self.names.add("test_wishlist_model.lua")
        for name in self.names:
            path = self.root / "tests" / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(name)
        (self.root / "PZSurvivorToolkit").mkdir()
        (self.root / "PZSurvivorToolkit" / "module.lua").write_text("return {}")
        (self.root / "PZSurvivorWishlist").mkdir()
        (self.root / "PZSurvivorWishlist" / "module.lua").write_text("return {}")
        for language in ("EN", "RU"):
            path = self.root / "PZSurvivorToolkit/42/media/lua/shared/Translate" / language
            path.mkdir(parents=True)
            (path / "UI.json").write_text("{}")
        self.owned_root = str(self.root / "PZSurvivorToolkit/42/media/lua")
        self.executions = []
        self.output = io.StringIO()

    def invoke(self, *arguments):
        executions = self.executions

        class Globals(SimpleNamespace):
            def __setitem__(self, key, value):
                setattr(self, key, value)

        class Runtime:
            def __init__(self, **kwargs):
                self.variables = Globals()

            def globals(self):
                return self.variables

            def execute(self, source, *args):
                executions.append((source, vars(self.variables).copy()))
                # These filename fixtures model a successfully completed script.
                for check in run_tests.SOURCE_CHECKS.get(source, ()):
                    self.variables.TestCoverage(check, 'passed')

            def table_from(self, value, **kwargs):
                return value

        with patch.object(run_tests, "ROOT", self.root), \
                patch.object(sys, "argv", ["run_tests.py", *arguments]), \
                patch.dict(sys.modules, {"lupa.lua51": SimpleNamespace(LuaRuntime=Runtime)}), \
                redirect_stdout(self.output), redirect_stderr(self.output):
            run_tests.main()

    def test_selection_skips_unrelated_sources_and_full_syntax_scan(self):
        self.invoke("--test", "test_tv_controls", "--test", "test_wishlist_model.lua",
                    "--mpff-source", "/nonexistent/unrelated-source")
        self.assertEqual([name for name, _ in self.executions],
                         ["test_tv_controls.lua", "test_wishlist_model.lua"])

    def test_new_top_level_check_is_discovered_and_executed_without_registration(self):
        name = "test_new_extra.lua"
        (self.root / "tests" / name).write_text(name)
        self.invoke("--test", name)
        self.assertEqual(self.executions, [(name, {"ProjectRoot": str(self.root), "NativeQuartermasterLuaRoot": self.owned_root})])

    def test_borrowing_composition_requires_native_and_uses_candidate_toolkit_layers(self):
        name = 'test_action_queue_borrowing_composition'
        native = self.root / 'native'
        native.mkdir()
        with self.assertRaises(SystemExit):
            self.invoke('--test', name)
        candidate = self.root / 'candidate'
        for layer in ('common', '42.20', '43'):
            path = candidate / layer
            path.mkdir(parents=True)
            (path / 'mod.info').write_text('id=PZSurvivorToolkit\n')
        write_game_jar(self.root / 'game')
        self.invoke('--test', name, '--test', 'test_action_queue_lamp_restoration',
                    '--test', 'test_action_queue_tool_wear',
                    '--native-action-root', str(native), '--toolkit-source', str(candidate),
                    '--game', str(self.root / 'game'), '--require-complete')
        self.assertEqual([name + '.lua', 'test_action_queue_lamp_restoration.lua', 'test_action_queue_tool_wear.lua'],
                         [script for script, _ in self.executions])
        for _, values in self.executions:
            self.assertEqual([str(candidate.resolve() / layer / 'media/lua') for layer in ('common', '42.20')],
                             values['ToolkitLuaRoots'])

        # Optional selected UI sources must not become a requirement of the
        # native composition, including --require-complete.
        self.executions.clear()
        arguments = ('--test', 'test_action_queue_restoration_composition',
                     '--native-action-root', str(native),
                     '--toolkit-source', str(candidate), '--game', str(self.root / 'game'), '--require-complete')
        self.invoke(*arguments)
        self.assertNotIn('CleanUIInventoryPaneSource', self.executions[0][1])
        clean = self.root / 'clean/media/lua/client/ISUI'
        clean.mkdir(parents=True)
        (clean / 'ISInventoryPane.lua').write_text('actual selected pane')
        (clean / 'ISInventoryPaneContextMenu.lua').write_text('actual complete selected context')
        self.executions.clear()
        self.invoke(*arguments, '--cleanui-inventory-pane', str(clean / 'ISInventoryPane.lua'))
        values = self.executions[0][1]
        self.assertEqual('actual selected pane', values['CleanUIInventoryPaneSource'])
        self.assertEqual('actual complete selected context', values['CleanUIInventoryContextMenuSource'])

    def test_bc_class_check_requires_both_integrations_and_binds_actual_hooks(self):
        clean = self.root / 'clean/media/lua/client'
        bc = self.root / 'bc/media/lua/client/BetterContainers'
        for base, names in ((clean, ('ISUI/ISInventoryPane.lua', 'CleanUI/Vanilla/CleanUI_Vanilla_ISInventoryPane.lua')),
                            (bc, ('Categorize/CategoryFilters.lua', 'Proximity/Proximity_ISInventoryPane.lua',
                                  'Proximity/Proximity_ISInventoryPage.lua'))):
            for name in names:
                path = base / name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(name)
        arguments = ['--cleanui-inventory-pane', str(clean / 'ISUI/ISInventoryPane.lua'),
                     '--bc-filter-source', str(bc / 'Categorize/CategoryFilters.lua')]
        for missing in ([], arguments[:2], arguments[2:]):
            with self.assertRaises(SystemExit):
                self.invoke('--test', 'test_bc_inventory_classes', *missing)
        self.invoke('--test', 'test_bc_inventory_classes', *arguments)
        self.assertEqual(len(self.executions), 1)
        bound = self.executions[0][1]
        self.assertEqual(bound['CleanUIVanillaInventoryPaneSource'], 'CleanUI/Vanilla/CleanUI_Vanilla_ISInventoryPane.lua')
        self.assertEqual(bound['NativeBCProximityPaneSource'], 'Proximity/Proximity_ISInventoryPane.lua')
        self.assertEqual(bound['NativeBCProximityPageSource'], 'Proximity/Proximity_ISInventoryPage.lua')

    def locked_bc_class_inputs(self):
        game = self.root / 'game'
        game.mkdir()
        write_game_jar(game)
        (self.root / 'SurvivorQoL-selected.ini').write_text('Mods=CleanUI;EURY_CONTAINERS\n')
        sources = {
            'CleanUI/common/mod.info': 'id=CleanUI\n',
            'CleanUI/common/media/lua/client/ISUI/ISInventoryPane.lua': 'common clean pane',
            'CleanUI/42.21/media/lua/client/ISUI/ISInventoryPane.lua': 'active clean pane',
            'CleanUI/common/media/lua/client/CleanUI/Vanilla/CleanUI_Vanilla_ISInventoryPane.lua': 'common vanilla pane',
            'BetterContainers/42.21/mod.info': 'id=EURY_CONTAINERS\n',
            'BetterContainers/common/media/lua/client/BetterContainers/Proximity/Proximity_ISInventoryPane.lua': 'common BC pane',
            'BetterContainers/42.21/media/lua/client/BetterContainers/Proximity/Proximity_ISInventoryPage.lua': 'active BC page',
        }
        for relative, content in sources.items():
            path = self.root / relative
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(content)
        lock = (self.root / 'pack.json').resolve()
        pack.create(self.root.resolve(), lock, game)
        return game, lock

    def test_locked_bc_class_check_accepts_complete_effective_inputs_without_manual_anchors(self):
        game, lock = self.locked_bc_class_inputs()
        self.invoke('--test', 'test_bc_inventory_classes', '--pack-lock', str(lock), '--game', str(game))
        self.assertEqual([name for name, _ in self.executions], ['test_bc_inventory_classes.lua'])
        bound = self.executions[0][1]
        self.assertEqual(bound['CleanUIInventoryPaneSource'], 'active clean pane')
        self.assertEqual(bound['CleanUIVanillaInventoryPaneSource'], 'common vanilla pane')
        self.assertEqual(bound['NativeBCProximityPaneSource'], 'common BC pane')
        self.assertEqual(bound['NativeBCProximityPageSource'], 'active BC page')

    def test_locked_bc_class_check_still_rejects_conflicting_missing_and_changed_sources(self):
        game, lock = self.locked_bc_class_inputs()
        arguments = ('--test', 'test_bc_inventory_classes', '--pack-lock', str(lock), '--game', str(game))
        with self.assertRaises(SystemExit):
            self.invoke(*arguments, '--cleanui-inventory-pane', str(self.root / 'unlocked/ISInventoryPane.lua'))
        self.assertIn('differs from locked', self.output.getvalue())
        source = self.root / 'BetterContainers/42.21/media/lua/client/BetterContainers/Proximity/Proximity_ISInventoryPage.lua'
        source.write_text('changed source')
        with self.assertRaises(SystemExit):
            self.invoke(*arguments)
        self.assertIn('changed locked mod', self.output.getvalue())
        source.unlink()
        lock.unlink()
        pack.create(self.root.resolve(), lock, game)
        with self.assertRaises(SystemExit):
            self.invoke(*arguments)
        self.assertIn('Missing upstream source', self.output.getvalue())
        self.assertEqual([], self.executions)

    def test_default_keeps_all_checks_and_reconnect_variants(self):
        report = self.root / 'default-report.json'
        self.invoke('--report', str(report))
        names = [name for name, _ in self.executions]
        conditional = {"test_action_queue_spatial_execution.lua", "test_torch_refill.lua",
                       "test_quartermaster_craft_ui.lua", "native_tags/check_transfer_source.lua",
                       "native_tags/check_placement.lua"}
        self.assertEqual(set(names) - {"assert(loadstring(...))"}, self.names - conditional)
        self.assertEqual(names.count("assert(loadstring(...))"), 1)
        self.assertEqual(names.count("native_tags/check_reconnect.lua"), 4)
        spatial = [row for row in json.loads(report.read_text())['results']
                   if row['test'] == 'test_action_queue_spatial_execution.lua']
        self.assertEqual(len(spatial), 1)
        self.assertEqual(spatial[0]['status'], 'skipped')
        self.assertTrue(spatial[0]['skip_reasons'])

    def test_spatial_execution_requires_inputs_and_runs_with_sources_in_both_selections(self):
        name = 'test_action_queue_spatial_execution.lua'
        with self.assertRaises(SystemExit) as failure:
            self.invoke('--test', name)
        self.assertEqual(failure.exception.code, 2)
        self.assertEqual(self.executions, [])
        native = self.root / 'native'
        native.mkdir()
        for selected in (False, True):
            self.executions.clear()
            arguments = ['--native-action-root', str(native)]
            if selected:
                arguments += ['--test', name]
            with self.subTest(selected=selected), \
                    patch.object(run_tests, 'discover_tests', return_value=[name]):
                self.invoke(*arguments)
                spatial = [variables for source, variables in self.executions if source == name]
                self.assertEqual(len(spatial), 1)
                self.assertEqual(Path(spatial[0]['NativeActionRoot']).resolve(), native.resolve())

    def test_selection_retains_tv_sources_without_reading_other_test_inputs(self):
        source = self.root / "tv/RadioWindowModules/RWMMergedTV.lua"
        source.parent.mkdir(parents=True)
        source.write_text("upstream TV")
        (source.parent.parent / "ISRadioWindow.lua").write_text("native window")
        modules = ("Radio", "CarRadio", "HAM", "WalkieTalkie")
        for module in modules:
            (source.parent / ("RWMMerged" + module + ".lua")).write_text(module)
        self.invoke("--test", "test_tv_controls", "--tv-source", str(source),
                    "--native-mod-options", "/nonexistent/unrelated-options.lua")
        self.assertEqual(self.executions, [("test_tv_controls.lua",
                         {"ProjectRoot": str(self.root), "NativeQuartermasterLuaRoot": self.owned_root,
                          "TVSource": "upstream TV",
                          "NativeTVWindowSource": "native window",
                          **{module + "Source": module for module in modules}})])

    def test_unrelated_source_paths_do_not_block_any_test_group(self):
        options = ("--medicine-framework-source", "--mpff-source", "--bc-filter-source",
                   "--native-inventory-context-menu", "--navigator-source", "--cleanui-inventory-pane",
                   "--native-inventory-pane", "--native-action-root")
        arguments = [value for option in options for value in (option, "/nonexistent/unrelated")]
        for name in ("test_ui_style", "test_item_tags", "test_tv_controls", "test_wishlist_model"):
            self.executions.clear()
            with self.subTest(name=name):
                self.invoke("--test", name, *arguments)
                self.assertEqual([source for source, _ in self.executions], [name + ".lua"])

    def test_source_consumers_keep_their_inputs_and_missing_inputs_fail(self):
        source = self.root / "source"
        inputs = {
            "pane.lua": "inventory pane", "clean.lua": "CleanUI pane", "context.lua": "native transfers",
            "ISTextBox.lua": "text box", "client/ISUI/ISTextBox.lua": "native text box",
            "client/ISUI/ISModalDialog.lua": "native modal", "medicine.lua": "moodles",
            "Categorize/CategoryFilters.lua": "BC filters", "Categorize/InventoryCategory.lua": "BC categories",
            "Categorize/CategoryStore.lua": "BC category store", "_IO/IniWriter.lua": "BC INI writer",
            "Categorize/FluidCategories.lua": "BC fluid categories", "_IO/_IO.lua": "BC IO",
            "_IO/Storage.lua": "BC storage", "_IO/Migration.lua": "BC migration",
            "shared/MPFastForward_Config.lua": "MPFF config", "server/MPFastForward_Server.lua": "MPFF server",
            "MonitorConfig.lua": "navigator config", "MonitorRender.lua": "navigator render",
            "NavigatorMonitorDrag.lua": "navigator drag",
        }
        for name, value in inputs.items():
            path = source / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(value)
        cases = [
            (("test_inventory_tags", "test_inventory_filter", "test_inventory_layout", "test_inventory_interaction"),
             "--native-inventory-pane", source / "pane.lua", {"NativeInventoryPaneSource": "inventory pane"}),
            (("test_inventory_tags", "test_inventory_filter", "test_inventory_layout", "test_inventory_interaction"),
             "--cleanui-inventory-pane", source / "clean.lua", {"CleanUIInventoryPaneSource": "CleanUI pane"}),
            (("test_action_queue_operations",), "--native-inventory-context-menu", source / "context.lua",
             {"NativeInventoryContextMenuSource": "native transfers"}),
            (("test_quantity_transfers",), "--native-inventory-context-menu", source / "context.lua",
             {"NativeInventoryContextMenuSource": "native transfers", "NativeTextBoxSource": "text box"}),
            (("test_tag_filter_presets_menu",), "--native-action-root", source,
             {"NativeTextBoxSource": "native text box", "NativeModalDialogSource": "native modal"}),
            (("test_medicine_moodles",), "--medicine-framework-source", source / "medicine.lua", {"NativeMedicineFrameworkSource": "moodles"}),
            (("test_bc_filter_compat",), "--bc-filter-source", source / "Categorize/CategoryFilters.lua",
             {"NativeBCFilterSource": "BC filters", "NativeBCInventoryCategorySource": "BC categories",
              "NativeBCCategoryStoreSource": "BC category store", "NativeBCIniWriterSource": "BC INI writer",
              "NativeBCFluidCategoriesSource": "BC fluid categories", "NativeBCIOSource": "BC IO",
              "NativeBCStorageSource": "BC storage", "NativeBCMigrationSource": "BC migration"}),
            (("test_mpff_compat",), "--mpff-source", source,
             {"NativeMPFFConfigSource": "MPFF config", "NativeMPFFServerSource": "MPFF server"}),
            (("test_navigator",), "--navigator-source", source,
             {"NativeNavigatorConfig": "navigator config", "NativeNavigatorRender": "navigator render", "NativeNavigatorDrag": "navigator drag"}),
        ]
        for names, option, path, expected in cases:
            for name in names:
                self.executions.clear()
                with self.subTest(name=name, option=option):
                    self.invoke("--test", name, option, str(path))
                    variables = self.executions[0][1]
                    self.assertEqual({key: variables.get(key) for key in expected}, expected)
                    self.executions.clear()
                    with self.assertRaises(FileNotFoundError):
                        self.invoke("--test", name, option, "/nonexistent/required")
                    self.assertEqual(self.executions, [])

        (source / "ISTextBox.lua").unlink()
        self.invoke("--test", "test_action_queue_operations", "--native-inventory-context-menu", str(source / "context.lua"))

    def test_selection_retains_reconnect_variants_and_native_setup(self):
        self.invoke("--test", "native_tags/check_reconnect")
        self.assertEqual(len(self.executions), 4)
        self.assertTrue(self.executions[1][1]["BaselineTagReconnect"])
        self.assertTrue(self.executions[2][1]["RestartTagReconnect"])
        self.assertTrue(self.executions[3][1]["PlantingTagReconnect"])
        self.executions.clear()
        self.invoke("--test", "test_quartermaster_craft_ui", "--native-action-root", "/native")
        self.assertEqual(self.executions, [("test_quartermaster_craft_ui.lua",
                         {"ProjectRoot": str(self.root), "NativePZLuaRoot": "/native", "NativeActionRoot": "/native",
                          "NativeQuartermasterLuaRoot": str(self.root / "PZSurvivorToolkit/42/media/lua")})])

    def test_quartermaster_checks_use_owned_sources_without_external_options(self):
        self.invoke("--test", "test_quartermaster_tag_rules", "--test", "test_action_queue_manifest")
        self.assertEqual({source for source, _ in self.executions},
                         {"test_quartermaster_tag_rules.lua", "test_action_queue_manifest.lua"})
        for _, variables in self.executions:
            self.assertEqual(variables["NativeQuartermasterLuaRoot"],
                             str(self.root / "PZSurvivorToolkit/42/media/lua"))
        self.executions.clear()
        with self.assertRaises(SystemExit):
            self.invoke("--quartermaster-source", "/external")
        self.assertEqual(self.executions, [])

    def test_game_supplies_selected_native_sources_and_preserves_explicit_overrides(self):
        game = self.root / 'game'
        native = game / 'media/lua'
        native.mkdir(parents=True)
        write_game_jar(game)
        sources = {
            'client/ISUI/ISInventoryPane.lua': 'game inventory',
            'shared/Vehicles/TimedActions/ISUninstallVehiclePart.lua': 'game uninstall',
            'server/Vehicles/Vehicles.lua': 'game vehicle items',
            'client/RadioCom/RadioWindowModules/RWMMedia.lua': 'game media',
            'client/RadioCom/ISUIRadio/ISItemDropBox.lua': 'game dropbox',
        }
        for relative, content in sources.items():
            path = native / relative
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(content)
        override = self.root / 'candidate-pane.lua'
        override.write_text('candidate inventory')
        self.invoke('--game', str(game), '--native-inventory-pane', str(override),
                    '--test', 'test_inventory_tags', '--test', 'test_vehicle_ground',
                    '--test', 'test_tv_controls', '--test', 'test_wishlist_model',
                    '--test', 'native_tags/check_placement')
        selected = dict(self.executions)
        self.assertEqual(set(selected), {'test_inventory_tags.lua', 'test_vehicle_ground.lua',
                                        'test_tv_controls.lua', 'test_wishlist_model.lua',
                                        'native_tags/check_placement.lua'})
        self.assertEqual(selected['test_inventory_tags.lua']['NativeInventoryPaneSource'], 'candidate inventory')
        self.assertEqual(selected['test_vehicle_ground.lua']['NativeUninstallSource'], 'game uninstall')
        self.assertEqual(selected['test_vehicle_ground.lua']['NativeVehicleItemsSource'], 'game vehicle items')
        self.assertEqual(selected['test_tv_controls.lua']['NativeMediaSource'], 'game media')
        self.assertEqual(selected['test_tv_controls.lua']['NativeDropBoxSource'], 'game dropbox')
        self.assertEqual(selected['test_wishlist_model.lua']['NativeWishlistGameRoot'], str(game.resolve()))
        self.assertEqual(selected['native_tags/check_placement.lua']['NativePZLuaRoot'], str(native.resolve()))

    def test_game_reads_only_selected_inputs_and_missing_required_sources_fail(self):
        game = self.root / 'game'
        game.mkdir()
        with self.assertRaises(SystemExit) as failure:
            self.invoke('--game', str(game), '--test', 'test_ui_style')
        self.assertEqual(failure.exception.code, 2)
        self.assertEqual(self.executions, [])
        write_game_jar(game)
        self.invoke('--game', str(game), '--test', 'test_ui_style')
        self.assertEqual([source for source, _ in self.executions], ['test_ui_style.lua'])
        self.executions.clear()
        with self.assertRaises(FileNotFoundError):
            self.invoke('--game', str(game), '--test', 'test_inventory_tags')
        self.assertEqual(self.executions, [])

    def test_invalid_or_unconfigured_selection_fails_before_execution(self):
        for arguments in (("--test", "test_tv_controls", "--test", "missing"),
                          ("--test", "native_tags/check_placement"),
                          ("--test", "test_quartermaster_craft_ui"),
                          ('--integration', 'Navigator'),
                          ('--test', 'test_tv_videos', '--pack-lock', '/missing/pack.json')):
            with self.subTest(arguments=arguments), self.assertRaises(SystemExit) as failure:
                self.invoke(*arguments)
            self.assertEqual(failure.exception.code, 2)
        self.assertEqual(self.executions, [])

    def test_list_is_available_without_running_checks(self):
        self.invoke("--list")
        self.assertEqual(set(self.output.getvalue().splitlines()), self.names)

    def test_locked_integration_runs_only_real_navigator_source_branch(self):
        game = self.root / 'game'
        game.mkdir()
        write_game_jar(game)
        (self.root / 'SurvivorQoL-selected.ini').write_text('Mods=Navigator\n')
        layer = self.root / 'Navigator/42'
        layer.mkdir(parents=True)
        (layer / 'mod.info').write_text('id=Navigator\n')
        source = layer / 'media/lua/client/NavigatorRadio'
        source.mkdir(parents=True)
        for name in ('MonitorConfig.lua', 'MonitorRender.lua', 'NavigatorMonitorDrag.lua'):
            (source / name).write_text(name)
        lock = (self.root / 'pack.json').resolve()
        pack.create(self.root.resolve(), lock, game)
        self.invoke('--integration', 'Navigator', '--pack-lock', str(lock), '--game', str(game))
        self.assertEqual([name for name, _ in self.executions], ['test_navigator.lua'])
        variables = self.executions[0][1]
        self.assertEqual('MonitorConfig.lua', variables['NativeNavigatorConfig'])
        self.assertEqual('MonitorRender.lua', variables['NativeNavigatorRender'])
        self.assertEqual('NavigatorMonitorDrag.lua', variables['NativeNavigatorDrag'])

    def test_explicit_deposit_paths_read_only_the_consumed_files(self):
        # The option names an anchor; this test needs neither its filter file nor
        # the container customizer. The anchor directory need not even exist.
        bc = self.root / 'bc'
        clean = self.root / 'clean'
        sources = {
            bc / 'Proximity/Proximity_SmartDeposit.lua': 'actual BC deposit',
            clean / 'ISUI/ISInventoryPage.lua': 'enhanced page',
            clean / 'CleanUI/Vanilla/CleanUI_Vanilla_ISInventoryPage.lua': 'vanilla page',
        }
        for path, content in sources.items():
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(content)
        self.invoke('--test', 'test_smart_deposit',
                    '--bc-filter-source', str(bc / 'Categorize/CategoryFilters.lua'),
                    '--cleanui-inventory-pane', str(clean / 'ISUI/ISInventoryPane.lua'))
        self.assertEqual([name for name, _ in self.executions], ['test_smart_deposit.lua'])
        variables = self.executions[0][1]
        self.assertEqual(variables['NativeBCSmartDepositSource'], 'actual BC deposit')
        self.assertEqual(variables['CleanUIInventoryPageSource'], 'enhanced page')
        self.assertEqual(variables['CleanUIVanillaInventoryPageSource'], 'vanilla page')
        self.assertNotIn('NativeBCFilterSource', variables)
        self.assertNotIn('NativeBCPageCustomizerSource', variables)

    def test_locked_deposit_combines_effective_files_from_both_mods(self):
        game = self.root / 'game'
        game.mkdir()
        write_game_jar(game)
        (self.root / 'SurvivorQoL-selected.ini').write_text('Mods=CleanUI;EURY_CONTAINERS\n')
        sources = {
            'CleanUI/common/mod.info': 'id=CleanUI\n',
            'CleanUI/common/media/lua/client/ISUI/ISInventoryPage.lua': 'old enhanced page',
            'CleanUI/42.21/media/lua/client/ISUI/ISInventoryPage.lua': 'active enhanced page',
            'CleanUI/common/media/lua/client/CleanUI/Vanilla/CleanUI_Vanilla_ISInventoryPage.lua': 'common vanilla page',
            'BetterContainers/42.20/mod.info': 'id=EURY_CONTAINERS\n',
            'BetterContainers/42.20/media/lua/client/BetterContainers/Proximity/Proximity_SmartDeposit.lua': 'active BC deposit',
            'game/media/lua/client/ISUI/ISInventoryPage.lua': 'native page',
        }
        for relative, content in sources.items():
            path = self.root / relative
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(content)
        lock = (self.root / 'pack.json').resolve()
        pack.create(self.root.resolve(), lock, game)
        arguments = ('--test', 'test_smart_deposit', '--pack-lock', str(lock), '--game', str(game))
        self.invoke(*arguments)
        self.assertEqual([name for name, _ in self.executions], ['test_smart_deposit.lua'])
        variables = self.executions[0][1]
        self.assertEqual(variables['NativeBCSmartDepositSource'], 'active BC deposit')
        self.assertEqual(variables['CleanUIInventoryPageSource'], 'active enhanced page')
        self.assertEqual(variables['CleanUIVanillaInventoryPageSource'], 'common vanilla page')
        self.assertEqual(variables['NativeInventoryPageSource'], 'native page')
        self.executions.clear()
        with self.assertRaises(SystemExit):
            self.invoke(*arguments, '--native-action-root', str(self.root / 'other-game/media/lua'))
        self.assertEqual(self.executions, [])

    def test_discovery_does_not_admit_nested_native_scenarios_or_helper_files(self):
        for name in ("helper.lua", "native_queue/test_scenario.lua", "native_tags/check_unregistered.lua"):
            path = self.root / "tests" / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text("must not execute")
        (self.root / "tests/test_directory.lua").mkdir()
        self.invoke("--list")
        self.assertEqual(set(self.output.getvalue().splitlines()), self.names)
        self.assertEqual(self.executions, [])

    def test_neat_callbacks_use_effective_workshop_files_and_require_all_dependencies(self):
        game = self.root / 'game'
        game.mkdir()
        write_game_jar(game)
        folder = self.root / '3502080466/mods/Neat_Crafting'
        for layer, name in [('common', 'NC_CraftActionPanel'), ('common', 'NC_VanillaInputTransfer'),
                            ('common', 'NC_OutputDestination'), ('42', 'NC_VanillaInputTransfer')]:
            path = folder / layer / 'media/lua/client/Neat_Crafting' / (name + '.lua')
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(layer + '/' + name)
        args = ('--test', 'test_action_queue_batches', '--game', str(game),
                '--wishlist-workshop-root', str(self.root), '--require-complete')
        with self.assertRaises(SystemExit):
            self.invoke(*args)
        self.assertEqual(self.executions, [])
        (folder / 'common/media/lua/client/Neat_Crafting/NC_BatchGameSpeed.lua').write_text('speed')
        self.invoke(*args)
        variables = self.executions[0][1]
        self.assertEqual(variables['NativeNeatTransferSource'], '42/NC_VanillaInputTransfer')
        self.assertEqual(variables['NativeNeatCraftPanelSource'], 'common/NC_CraftActionPanel')

    def test_fire_variants_are_isolated_and_keep_the_same_source_paths(self):
        self.invoke("--test", "test_action_queue_fire", "--native-action-root", "/native",
                    "--wishlist-workshop-root", "/workshop", "--saucedcarts-source", "/carts")
        flags = ["FireTestBCPreinstalled", "FireTestBCForeignPredecessor", "FireTestQMBeforeBC",
                 "FireTestQMPreloaded", "FireTestQMForeignPredecessor", "FireTestQMForeignGather"]
        self.assertEqual(len(self.executions), 7)
        for index, (name, variables) in enumerate(self.executions):
            with self.subTest(index=index):
                self.assertEqual(name, "test_action_queue_fire.lua")
                self.assertEqual(variables["NativeActionRoot"], "/native")
                self.assertEqual(variables["NativeWishlistWorkshopRoot"], "/workshop")
                self.assertEqual(variables["SaucedCartsSource"], "/carts")
                self.assertEqual(variables["NativeQuartermasterLuaRoot"], self.owned_root)
                self.assertEqual({flag for flag in flags if variables.get(flag)},
                                 set() if index == 0 else {flags[index - 1]})
        self.executions.clear()
        self.invoke("--test", "test_action_queue_fire", "--native-action-root", "/native")
        self.assertEqual(len(self.executions), 1)

    def test_common_source_paths_are_available_to_new_checks_without_new_dispatch(self):
        name = "test_new_paths.lua"
        (self.root / "tests" / name).write_text(name)
        self.invoke("--test", name, "--native-action-root", "/native",
                    "--wishlist-game-root", "/game", "--wishlist-workshop-root", "/workshop",
                    "--saucedcarts-source", "/carts")
        self.assertEqual(self.executions, [(name, {
            "ProjectRoot": str(self.root), "NativeQuartermasterLuaRoot": self.owned_root,
            "NativeActionRoot": "/native", "NativeWishlistGameRoot": "/game",
            "NativeWishlistWorkshopRoot": "/workshop", "SaucedCartsSource": "/carts",
        })])

    def test_profile_listing_needs_no_lua_execution(self):
        self.invoke('--list-integrations')
        self.assertNotIn('Quartermaster', self.output.getvalue())
        self.assertIn('Navigator.lua', self.output.getvalue())
        self.assertEqual([], self.executions)
        self.assertEqual(self.executions, [])


if __name__ == "__main__":
    unittest.main()
