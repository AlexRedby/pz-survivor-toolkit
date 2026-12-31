"""Reviewed upstream inputs, their Toolkit owners and focused source checks."""
import os
import re
from pathlib import Path
from typing import NamedTuple

try:
    from .queue_checks import native, pack
    from .queue_checks.mod_selection import mod_layers, game_version
except ImportError:
    from queue_checks import native, pack
    from queue_checks.mod_selection import mod_layers, game_version


class Source(NamedTuple):
    variable: str
    path: str
    optional: bool = False


# Composition checks that need only the game and Toolkit, even with a pack lock.
NATIVE_COMPOSITION_CHECKS = (
    'test_action_queue_borrowing_composition.lua',
    'test_action_queue_lamp_restoration.lua',
    'test_action_queue_tool_wear.lua',
)

GAME_SOURCES = {
    'native_mod_options': 'media/lua/client/PZAPI/ModOptions.lua',
    'native_inventory_pane': 'media/lua/client/ISUI/ISInventoryPane.lua',
    'native_inventory_context_menu': 'media/lua/client/ISUI/ISInventoryPaneContextMenu.lua',
    'native_radio_root': 'media/lua/client',
    'native_uninstall': 'media/lua/shared/Vehicles/TimedActions/ISUninstallVehiclePart.lua',
    'native_vehicles': 'media/lua/server/Vehicles/Vehicles.lua',
    'native_action_root': 'media/lua',
    'wishlist_game_root': '.',
}

CLEAN_PANE = Source('CleanUIInventoryPaneSource', 'ISUI/ISInventoryPane.lua')
CLEAN_ACTIVE_IDS = Source('CleanUIActiveIDsSource', 'CleanUI/CleanUI_ActiveIDs.lua', optional=True)
CLEAN_CONTEXT = Source('NativeCleanUIInventoryContextSource', 'ISUI/ISInventoryPaneContextMenu.lua')
CLEAN_RESTORATION_SOURCES = (
    Source('CleanUIInventoryPaneSource', 'ISUI/ISInventoryPane.lua', optional=True),
    Source('CleanUIInventoryContextMenuSource', 'ISUI/ISInventoryPaneContextMenu.lua', optional=True))
CLEAN_PAGES = (
    Source('CleanUIInventoryPageSource', 'ISUI/ISInventoryPage.lua'),
    Source('CleanUIVanillaInventoryPageSource', 'CleanUI/Vanilla/CleanUI_Vanilla_ISInventoryPage.lua'),
)
BC_CATEGORY_SOURCES = (
    Source('NativeBCInventoryCategorySource', 'Categorize/InventoryCategory.lua'),
    Source('NativeBCCategoryStoreSource', 'Categorize/CategoryStore.lua'),
    Source('NativeBCFluidCategoriesSource', 'Categorize/FluidCategories.lua'),
)
BC_TRANSFER = Source('NativeBCTransferSource', 'Proximity/Proximity_ISInventoryTransferAction.lua')
CART_BINDING_SOURCES = (
    Source('CartBindingCoreSource', 'shared/SaucedCarts/Core.lua'),
    Source('CartBindingDataSource', 'shared/SaucedCarts/CartData.lua'),
    Source('CartBindingNetworkSource', 'shared/SaucedCarts/Network.lua'),
    Source('CartBindingActionSource', 'shared/SaucedCarts/TimedActions/ISCartTransferAction.lua'),
    Source('CartBindingInterceptorSource', 'shared/SaucedCarts/CartTransferInterceptor.lua'),
    Source('CartBindingRestrictionsSource', 'client/SaucedCarts/Restrictions/TransferRestrictions.lua'),
    Source('CartBindingVisualSource', 'client/SaucedCarts/CartState/VisualUpdateQueue.lua'),
)
CART_CONTRACT_SOURCES = CART_BINDING_SOURCES + (
    Source('CartContainerRestrictionsSource', 'shared/SaucedCarts/ContainerRestrictions.lua'),
    Source('CartCapacityOverrideSource', 'shared/SaucedCarts/CapacityOverride.lua'),
)
COOK_BALANCE_SOURCES = (
    Source('NativeCookCraftPanelSource', 'client/Project_Cook/HandCraftPanel/PJCK_CraftActionPanel.lua'),
    Source('NativeCookUIScaleSource', 'client/Project_Cook/PJCK_UIScale.lua'),
    Source('NativeCookConfigSource', 'client/Project_Cook/PJCK_Config.lua'),
    Source('NativeCookViewportSource', 'client/Project_Cook/PJCK_Viewport.lua'),
    Source('NativeCookFrozenSource', 'shared/Project_Cook/PJCK_FrozenCooking.lua'),
    Source('NativeCookActionOverridesSource', 'client/Project_Cook/EvolvedRecipePanel/OverrideFoodRelatedAction.lua'),
    Source('NativeCookReturnSource', 'client/Project_Cook/PJCK_ReturnToWorld.lua'),
    Source('NativeCookPlacedReturnSource', 'shared/Project_Cook/PJCK_ReturnPlacedItemAction.lua'),
    Source('NativeCookUiHelperSource', 'client/Project_Cook/CommonUnit/PJCK_UIHelper.lua'),
)
COOK_EVOLVED_SOURCES = COOK_BALANCE_SOURCES + (
    Source('NativeCookEvoPanelSource', 'client/Project_Cook/EvolvedRecipePanel/PJCK_EvoPanel.lua'),
    Source('NativeCookInputPanelSource', 'client/Project_Cook/EvolvedRecipePanel/PJCK_InputPanel.lua'),
    Source('NativeCookInfoSource', 'client/Project_Cook/EvolvedRecipePanel/PJCK_CookingInfo.lua'),
    Source('NativeCookEligibilitySource', 'client/Project_Cook/PJCK_CookingEligibility.lua'),
    Source('NativeCookCompatSource', 'client/Project_Cook/Compatibility/PJCK_Compat.lua'),
    Source('NativeCookSpiceSource', 'shared/Project_Cook/PJCK_EvolvedSpiceGuard.lua'),
    Source('NativeCookSpiceServerSource', 'server/Project_Cook/PJCK_EvolvedSpiceGuardServer.lua'),
)
NEAT_CRAFT_PANEL = Source('NativeNeatCraftPanelSource', 'client/Neat_Crafting/NC_CraftActionPanel.lua')
NEAT_BATCH_SOURCES = (
    NEAT_CRAFT_PANEL,
    Source('NativeNeatTransferSource', 'client/Neat_Crafting/NC_VanillaInputTransfer.lua'),
    Source('NativeNeatOutputSource', 'client/Neat_Crafting/NC_OutputDestination.lua'),
    Source('NativeNeatSpeedSource', 'client/Neat_Crafting/NC_BatchGameSpeed.lua'),
)
NEAT_TESTS = {
    'test_action_queue_current_craft_providers.lua': (NEAT_CRAFT_PANEL,),
    'test_action_queue_craft.lua': (NEAT_CRAFT_PANEL,),
    'test_action_queue_batches.lua': NEAT_BATCH_SOURCES,
    'test_action_queue_batch_controller.lua': NEAT_BATCH_SOURCES,
}
INTEGRATIONS = {
    'SmartRadialMenu': {
        'owners': ['client/PZSurvivorToolkit/ActionQueueRadialAlarm.lua'],
        'option': 'smart_radial_source', 'root': '.',
        'tests': {'test_action_queue_smart_radial_alarm.lua': (
            Source('SmartRadialAlarmSource', 'media/lua/client/SRMSliceActions.lua'),)},
        'game_inputs': {'test_action_queue_smart_radial_alarm.lua': ('native_action_root',)},
    },
    'MiniHealthPlus': {
        'owners': ['client/PZSurvivorToolkit/ActionQueueHealth.lua'],
        'option': 'minihealth_source', 'root': '.',
        'path_inputs': ('MiniHealthTreatmentSource', 'MiniHealthSandboxSource'),
        'tests': {'test_action_queue_minihealth_restoration.lua': (
            Source('MiniHealthTreatmentSource', 'media/lua/client/MiniHealthPlus/MiniHealthTreatments.lua'),
            Source('MiniHealthSandboxSource', 'media/lua/shared/MHP_Sandbox.lua'))},
        'game_inputs': {'test_action_queue_minihealth_restoration.lua': ('native_action_root',)},
    },
    'Project_Cook': {
        'owners': ['client/PZSurvivorToolkit/ActionQueueCompat.lua'],
        'option': 'project_cook_source', 'root': 'media/lua',
        'path_inputs': tuple(source.variable for source in COOK_EVOLVED_SOURCES),
        'tests': {test: COOK_EVOLVED_SOURCES for test in (
            'test_project_cook_balance.lua', 'test_project_cook_evolved.lua', 'test_action_queue_current_craft_providers.lua')},
        'game_inputs': {test: ('native_action_root',) for test in (
            'test_project_cook_balance.lua', 'test_project_cook_evolved.lua', 'test_action_queue_current_craft_providers.lua')},
    },
    'Neat_Crafting': {
        'owners': ['client/PZSurvivorToolkit/ActionQueueCompat.lua'],
        'option': 'neat_crafting_source', 'root': 'media/lua',
        'path_inputs': (NEAT_CRAFT_PANEL.variable,),
        'tests': NEAT_TESTS,
        'game_inputs': {test: ('native_action_root',) for test in NEAT_TESTS},
    },
    'VehicleRepairOverhaul': {
        'owners': ['shared/PZSurvivorToolkit/VehicleGlass.lua',
                   'shared/000ToolkitVROGlassCompatibility.lua', 'client/000ToolkitVROGlassRecipes.lua',
                   'client/PZSurvivorToolkit/ActionQueueVRORepair.lua',
                   'client/PZSurvivorToolkit/ActionQueuePaidVehicleTools.lua',
                   'client/PZSurvivorToolkit/ActionQueueToolIntegrations.lua',
                   'client/PZSurvivorToolkit/ActionQueueWorldScrap.lua'],
        'option': 'vro_source', 'root': '.',
        'tests': {'test_vro_tool_catalog.lua': (
            Source('VRORecipesSource', 'media/lua/client/VRO_Recipes.lua'),
            Source('VROPartListsSource', 'media/lua/client/VRO_PartLists.lua'),
        ), 'test_vehicle_glass.lua': (
            Source('VRORecipesSource', 'media/lua/client/VRO_Recipes.lua'),
            Source('VROPartListsSource', 'media/lua/client/VRO_PartLists.lua'),
            Source('VROFixingRegistrationSource', 'media/lua/shared/FixingRecipeHandler.lua'),
            Source('VROScriptFixingsSource', 'media/scripts/vehicles/vehiclesfixing.txt'),
        ), 'test_action_queue_vro_materials.lua': (
            Source('VROFixingSource', 'media/lua/client/zzz_VRO_Fixing.lua'),
            Source('VRORecipesSource', 'media/lua/client/VRO_Recipes.lua'),
            Source('VROCoreSource', 'media/lua/shared/VRO/Core.lua'),
            Source('VRONearbySource', 'media/lua/client/VRO_NearbyInventory.lua'),
            Source('VRODoFixSource', 'media/lua/shared/TimedActions/VRO_DoFixAction.lua'),
            Source('VROCommandSource', 'media/lua/server/VRO_VehicleCommands.lua'),
        ), 'test_action_queue_vro_special.lua': (
            Source('VROHeaterMenuSource', 'media/lua/client/Vehicles/ISUI/EHR_ISVehicleMechanics_AddContextMenu.lua'),
            Source('VROLightbarMenuSource', 'media/lua/client/Vehicles/ISUI/ELR_ISVehicleMechanics_AddContextMenu.lua'),
            Source('VROEngineMenuSource', 'media/lua/client/Vehicles/ISUI/EER_ISVehicleMechanics_AddContextMenu.lua'),
            Source('VROHeaterActionSource', 'media/lua/shared/TimedActions/EHRRepairHeater.lua'),
            Source('VROLightbarActionSource', 'media/lua/shared/TimedActions/ELRRepairLightbar.lua'),
            Source('VROEngineActionSource', 'media/lua/shared/TimedActions/ISRebuildEngine.lua'),
            Source('VROEngineCommandSource', 'media/lua/server/EER_VehicleCommands.lua'),
            Source('VROLightbarCommandSource', 'media/lua/server/ELR_VehicleCommands.lua'),
            Source('VROHeaterCommandSource', 'media/lua/server/EHR_VehicleCommands.lua'),
        )},
        'game_inputs': {'test_action_queue_vro_special.lua': ('native_action_root',),
                        'test_action_queue_vro_materials.lua': ('native_action_root',)},
    },
    'VehicleSalvageOverhaulB42': {
        'owners': ['client/PZSurvivorToolkit/ActionQueuePaidVehicleTools.lua',
                   'client/PZSurvivorToolkit/ActionQueueToolIntegrations.lua',
                   'client/PZSurvivorToolkit/ActionQueueWorldScrap.lua'],
        'option': 'vso_source', 'root': '.',
        'tests': {'test_vro_tool_catalog.lua': (
            Source('VSOCraftRecipes', 'media/scripts/VROSalvageParts_B42.txt'),
            Source('VSOCraftInputs', 'media/lua/shared/PartSalvageRecipeHandler.lua'),
            Source('VSOCraftRewards', 'media/lua/shared/VRO_SalvageOnCreate.lua'),
        ), 'test_action_queue_vso_paid.lua': (
            Source('VSOVehicleMenuSource', 'media/lua/client/Vehicles/ISUI/VRO Vehicle Salvage.lua'),
            Source('VSOVehicleActionSource', 'media/lua/shared/TimedActions/ISVehicleSalvage.lua'),
            Source('VSOVehicleCommandSource', 'media/lua/server/VRO_SalvageCommands.lua'),
        )},
        'game_inputs': {'test_vro_tool_catalog.lua': ('native_action_root',),
                        'test_action_queue_vso_paid.lua': ('native_action_root',)},
    },
    'CleanUI': {
        'owners': ['client/PZSurvivorToolkit/InventoryClasses.lua', 'client/PZSurvivorToolkit/InventoryFilter.lua',
                   'client/PZSurvivorToolkit/BCInventoryCompatibility.lua',
                   'client/PZSurvivorToolkit/InventorySearch.lua',
                   'client/PZSurvivorToolkit/InventoryLayout.lua', 'client/PZSurvivorToolkit/InventoryInteraction.lua',
                   'client/PZSurvivorToolkit/InventoryTags.lua',
                   'client/PZSurvivorToolkit/ActionQueueOperations.lua',
                   'client/PZSurvivorToolkit/ActionQueueWearMenu.lua',
                   'client/PZSurvivorToolkit/ActionQueueRestoration.lua',
                   'client/PZSurvivorToolkit/ContainerConfigurationMenus.lua',
                   'client/PZSurvivorToolkit/SmartDeposit.lua'],
        'option': 'cleanui_inventory_pane', 'root': 'media/lua/client', 'argument': 'ISUI/ISInventoryPane.lua',
        'path_inputs': (CLEAN_CONTEXT.variable,),
        # Native action-family contracts bind the selected CleanUI provider when
        # requested, without pulling their unrelated Workshop families into the inventory profile.
        'explicit_tests': ('test_action_queue_fire.lua', 'test_action_queue_generators.lua', 'test_action_queue_health.lua',
                           'test_action_queue_vehicle_fuel_restoration.lua', 'test_action_queue_wring.lua',
                           'test_action_queue_vro_special.lua', 'test_action_queue_vro_materials.lua', 'test_action_queue_vso_paid.lua',
                           'test_action_queue_world_scrap_restoration.lua', 'test_action_queue_clean_restoration.lua', 'test_action_queue_ground_restoration.lua',
                           'test_action_queue_inventory_repair_pending.lua', 'test_action_queue_vehicle_repair.lua',
                           'test_action_queue_selected_transfer.lua'),
        'tests': {
            'test_action_queue_selected_transfer.lua': (CLEAN_PANE, CLEAN_CONTEXT),
            'test_action_queue_inventory_repair_pending.lua': (
                Source('CleanUIRepairContextSource', 'ISUI/ISInventoryPaneContextMenu.lua'),
                Source('CleanUIRepairActionSource', '../shared/TimedActions/ISFixAction.lua'),
                Source('CleanUIRepairHelperSource', '../shared/CleanUI/CleanUI_FixingHelper.lua')),
            'test_action_queue_vehicle_repair.lua': (
                Source('CleanUIRepairContextSource', 'ISUI/ISInventoryPaneContextMenu.lua'),
                Source('CleanUIVehicleRepairActionSource', '../shared/Vehicles/TimedActions/ISFixVehiclePartAction.lua'),
                Source('CleanUIRepairHelperSource', '../shared/CleanUI/CleanUI_FixingHelper.lua')),
            'test_action_queue_fire.lua': (CLEAN_CONTEXT,),
            'test_action_queue_generators.lua': (CLEAN_CONTEXT,),
            'test_action_queue_health.lua': (CLEAN_CONTEXT,),
            'test_action_queue_wring.lua': (CLEAN_CONTEXT,),
            'test_action_queue_world_scrap_restoration.lua': CLEAN_RESTORATION_SOURCES,
            'test_action_queue_vehicle_fuel_restoration.lua': CLEAN_RESTORATION_SOURCES,
            'test_action_queue_vro_special.lua': CLEAN_RESTORATION_SOURCES,
            'test_action_queue_vro_materials.lua': CLEAN_RESTORATION_SOURCES,
            'test_action_queue_vso_paid.lua': CLEAN_RESTORATION_SOURCES,
            'test_action_queue_minihealth_restoration.lua': CLEAN_RESTORATION_SOURCES,
            'test_action_queue_clean_restoration.lua': CLEAN_RESTORATION_SOURCES,
            'test_action_queue_ground_restoration.lua': CLEAN_RESTORATION_SOURCES,
            'test_action_queue_fishing_restoration.lua': CLEAN_RESTORATION_SOURCES,
            'test_action_queue_farming_restoration.lua': CLEAN_RESTORATION_SOURCES,
            'test_action_queue_tire_restoration.lua': CLEAN_RESTORATION_SOURCES,
            'test_action_queue_dye_restoration.lua': CLEAN_RESTORATION_SOURCES,
            'test_action_queue_generator_fuel_restoration.lua': CLEAN_RESTORATION_SOURCES,
            'test_action_queue_vehicle_part_restoration.lua': CLEAN_RESTORATION_SOURCES,
            'test_action_queue_construction.lua': CLEAN_RESTORATION_SOURCES,
            'test_action_queue_animal_restoration.lua': CLEAN_RESTORATION_SOURCES,
            'test_action_queue_animal_care_restoration.lua': CLEAN_RESTORATION_SOURCES,
            'test_action_queue_ground_actions.lua': CLEAN_RESTORATION_SOURCES,
            'test_action_queue_weapon_upgrades.lua': CLEAN_RESTORATION_SOURCES,
            'test_action_queue_weapon_upgrade_bulk.lua': CLEAN_RESTORATION_SOURCES,
            'test_action_queue_firearm_restoration.lua': CLEAN_RESTORATION_SOURCES,
            'test_action_queue_restoration_composition.lua': CLEAN_RESTORATION_SOURCES,
            'test_inventory_tags.lua': (CLEAN_PANE, CLEAN_ACTIVE_IDS),
            'test_inventory_category_groups.lua': (CLEAN_PANE,),
            'test_inventory_filter.lua': (CLEAN_PANE, Source('CleanUIInventoryTransferHandlerSource',
                                                          'ISUI/ISInventoryPageTransferHandler.lua', optional=True)),
            'test_inventory_search.lua': (CLEAN_PANE, CLEAN_ACTIVE_IDS),
            'test_inventory_layout.lua': (CLEAN_PANE,),
            'test_inventory_interaction.lua': (CLEAN_PANE,),
            'test_inventory_transfer_operations.lua': (CLEAN_PANE, Source('CleanUIVanillaInventoryPaneSource',
                                                                       'CleanUI/Vanilla/CleanUI_Vanilla_ISInventoryPane.lua')),
            'test_container_configuration_menus.lua': CLEAN_PAGES,
            'test_smart_deposit.lua': CLEAN_PAGES,
            'test_inventory_refresh.lua': CLEAN_PAGES,
            'test_warehouse_workload_affinity.lua': (
                CLEAN_PANE,
                Source('CleanUIInventoryPageSource', 'ISUI/ISInventoryPage.lua'),
                Source('CleanUIInventoryTransferHandlerSource', 'ISUI/ISInventoryPageTransferHandler.lua'),
                Source('CleanUIInventoryModOptionsSource', 'ISUI/CleanUI_ModOptions.lua')),
            'test_bc_inventory_classes.lua': (CLEAN_PANE, Source('CleanUIVanillaInventoryPaneSource',
                                                               'CleanUI/Vanilla/CleanUI_Vanilla_ISInventoryPane.lua')),
        },
        'game_inputs': {
            'test_action_queue_inventory_repair_pending.lua': ('native_action_root',),
            'test_action_queue_vehicle_repair.lua': ('native_action_root',),
            **{test: ('native_inventory_pane',) for test in ('test_inventory_tags.lua', 'test_inventory_filter.lua',
                                                           'test_inventory_layout.lua', 'test_inventory_interaction.lua',
                                                           'test_inventory_category_groups.lua')},
            **{test: ('native_action_root',) for test in ('test_inventory_transfer_operations.lua',
                                                        'test_container_configuration_menus.lua', 'test_smart_deposit.lua',
                                                        'test_inventory_refresh.lua', 'test_warehouse_workload_affinity.lua')},
        },
    },
    'Navigator': {
        'owners': ['client/PZSurvivorToolkit/Navigator.lua'],
        'option': 'navigator_source', 'root': 'media/lua/client/NavigatorRadio',
        'tests': {'test_navigator.lua': (Source('NativeNavigatorConfig', 'MonitorConfig.lua'),
                                         Source('NativeNavigatorRender', 'MonitorRender.lua'),
                                         Source('NativeNavigatorDrag', 'NavigatorMonitorDrag.lua'))},
    },
    'TVRadio_ReInvented': {
        'owners': ['client/PZSurvivorToolkit/TVRadio.lua', 'JavaPatches/src/net/alexredby/pztoolkitjavapatches/TVVideoPaths.kt',
                   'client/PZSurvivorToolkit/TVDeviceResolver.lua',
                   'client/PZSurvivorToolkit/TVRadioIdentity.lua'],
        'option': 'tv_source', 'root': 'media/lua/client/RadioCom',
        'argument': 'RadioWindowModules/RWMMergedTV.lua',
        'tests': {'test_tv_controls.lua': (Source('TVSource', 'RadioWindowModules/RWMMergedTV.lua'),
                                           Source('NativeTVWindowSource', 'ISRadioWindow.lua'),
                                           Source('RadioSource', 'RadioWindowModules/RWMMergedRadio.lua'),
                                           Source('CarRadioSource', 'RadioWindowModules/RWMMergedCarRadio.lua'),
                                           Source('HAMSource', 'RadioWindowModules/RWMMergedHAM.lua'),
                                           Source('WalkieTalkieSource', 'RadioWindowModules/RWMMergedWalkieTalkie.lua')),
                  'test_tv_videos.lua': (Source('TVSource', 'RadioWindowModules/RWMMergedTV.lua'),)},
        'game_inputs': {'test_tv_controls.lua': ('native_radio_root',)},
    },
    'MoodleFramework': {
        'owners': ['client/PZSurvivorToolkit/MedicineMoodles.lua',
                   'shared/PZSurvivorToolkit/MedicineEffects.lua',
                   'server/PZSurvivorToolkit/MedicineMoodles.lua'],
        'option': 'medicine_framework_source', 'root': 'media/lua/client', 'argument': 'MF_ISMoodle.lua',
        'tests': {'test_medicine_moodles.lua': (Source('NativeMedicineFrameworkSource', 'MF_ISMoodle.lua'),)},
    },
    'MPFastForward': {
        'owners': ['server/000ToolkitMPFFCompatibility.lua', 'client/PZSurvivorToolkit/AlarmClock.lua'],
        'option': 'mpff_source', 'root': 'media/lua',
        'tests': {'test_mpff_compat.lua': (Source('NativeMPFFConfigSource', 'shared/MPFastForward_Config.lua'),
                                          Source('NativeMPFFServerSource', 'server/MPFastForward_Server.lua')),
                  'test_alarm_clock.lua': (Source('NativeMPFFConfigSource', 'shared/MPFastForward_Config.lua'),
                                           Source('NativeMPFFClientSource', 'client/MPFastForward_Client.lua'),
                                           Source('NativeMPFFPanelSource', 'client/ui/MPFF_Panel.lua'))},
    },
    'EURY_CONTAINERS': {
        'owners': ['client/000ToolkitBCCompatibility.lua', 'client/000ToolkitBCSmartDepositCompatibility.lua',
                   'client/000ToolkitBCInventoryCompatibility.lua', 'client/PZSurvivorToolkit/BCInventoryCompatibility.lua',
                   'client/000ToolkitBCFreshnessCompatibility.lua', 'client/PZSurvivorToolkit/InventoryFreshness.lua',
                   'client/PZSurvivorToolkit/ContainerConfigurationMenus.lua'],
        'option': 'bc_filter_source', 'root': 'media/lua/client/BetterContainers',
        'argument': 'Categorize/CategoryFilters.lua',
        'path_inputs': (BC_TRANSFER.variable,),
        'explicit_tests': ('test_action_queue_selected_transfer.lua',),
        'tests': {'test_action_queue_carts.lua': (BC_TRANSFER._replace(optional=True),),
                  'test_action_queue_selected_transfer.lua': (
                      Source('NativeBCProximitySource', 'Proximity.lua'),
                      Source('NativeBCNestedSource', 'Nested.lua'),
                      BC_TRANSFER,
                      Source('NativeBCHelpersSource', '../../shared/BetterContainers/Helpers.lua')),
                  'test_bc_filter_compat.lua': BC_CATEGORY_SOURCES + (
                      Source('NativeBCFilterSource', 'Categorize/CategoryFilters.lua'),
                      Source('NativeBCIniWriterSource', '_IO/IniWriter.lua'),
                      Source('NativeBCIOSource', '_IO/_IO.lua'),
                      Source('NativeBCStorageSource', '_IO/Storage.lua'),
                      Source('NativeBCMigrationSource', '_IO/Migration.lua')),
                  'test_inventory_search.lua': BC_CATEGORY_SOURCES,
                  'test_inventory_tags.lua': BC_CATEGORY_SOURCES,
                  'test_inventory_freshness.lua': (Source('NativeBCFreshnessSource', 'Upgrades/FoodFreshness.lua'),),
                  'test_smart_deposit.lua': (Source('NativeBCSmartDepositSource', 'Proximity/Proximity_SmartDeposit.lua'),),
                  'test_inventory_refresh.lua': (Source('NativeBCProximitySource', 'Proximity.lua'),
                                                 Source('NativeBCProximityPaneSource', 'Proximity/Proximity_ISInventoryPane.lua')),
                  'test_bc_inventory_classes.lua': (Source('NativeBCProximityPaneSource', 'Proximity/Proximity_ISInventoryPane.lua'),
                                                    Source('NativeBCProximityPageSource', 'Proximity/Proximity_ISInventoryPage.lua')),
                  'test_container_configuration_menus.lua': (Source('NativeBCPageCustomizerSource',
                                                                    'Customize/Customize_ISInventoryPage.lua'),)},
        'game_inputs': {test: ('native_action_root',) for test in ('test_smart_deposit.lua',
                                                                 'test_container_configuration_menus.lua', 'test_inventory_refresh.lua')},
    },
    'SaucedCarts': {
        'owners': ['client/PZSurvivorToolkit/ActionQueueCarts.lua'],
        'option': 'saucedcarts_source', 'root': 'media/lua', 'argument': 'shared/SaucedCarts',
        'path_inputs': tuple(source.variable for source in CART_CONTRACT_SOURCES),
        'explicit_tests': ('test_action_queue_carts.lua', 'test_action_queue_selected_transfer.lua'),
        'tests': {'test_action_queue_carts.lua': CART_CONTRACT_SOURCES,
                  'test_action_queue_cart_transfer_binding.lua': CART_BINDING_SOURCES,
                  'test_action_queue_selected_transfer.lua': CART_BINDING_SOURCES},
        'game_inputs': {test: ('native_action_root',) for test in (
            'test_action_queue_carts.lua', 'test_action_queue_cart_transfer_binding.lua',
            'test_action_queue_selected_transfer.lua')},
    },
}


class CallbackLine(NamedTuple):
    name: str
    approval: str
    first_statement: str


class ReviewedInput(NamedTuple):
    feature: str
    mod: str
    path: str
    consumer: str
    approval: str
    tests: tuple[str, ...]
    callbacks: tuple[CallbackLine, ...] = ()
    guard: str = ''
    guard_count: int = 1
    # Delegates can depend on a proof kept by a separate installer.
    delegates: tuple[str, ...] = ()


def _toolkit_module(name):
    layer, _, module = name.rpartition('/')
    return f'media/lua/{layer or "client"}/PZSurvivorToolkit/{module}.lua'


def _clothing_callbacks(module, owner, methods):
    """Match the observer's role table to each Lua body's first line, ignoring comments."""
    # The source checker masks comments and string contents without shifting lines.
    # This is a structural check. The runtime still checks the actual closure metadata.
    return tuple(CallbackLine(
        f'{module}.{method}',
        rf"""\{{\s*{owner}\.{method}\s*,\s*(\d+)\s*,\s*['"]ActionQueue{module}\.lua['"]\s*,""",
        rf'(?m)^[ \t]*function[ \t]+{module}\.{method}\s*\([^)\n]*\)[ \t]*\n\s*(\S)',
    ) for method in methods)


def _toolkit_input(feature, source, consumer, tests, *, matcher='Proof.matches',
                   callbacks=(), constant='', approval='', uses=1):
    """Match the actual reader and Adler argument as well as the approved value."""
    path = _toolkit_module(source)
    owner = 'PZSurvivorToolkit/42/' + _toolkit_module(consumer)
    prefix = r'(?<![\w.:])' + re.escape(matcher) + r'\(\s*'
    if matcher == 'api.call':
        prefix += r'explicitEquipmentMatches\s*,\s*'
    value = re.escape(constant) if constant else r'(\d+)'
    call = prefix + rf"""['"]{re.escape(path)}['"]\s*,\s*{value}\s*,\s*['"]PZSurvivorToolkit['"]\s*"""
    guard = ''
    if matcher == 'pinned':
        # Item adapters forward the algorithm argument inside their local helper.
        call += r'\)'
        guard = r'Proof\.matches\(\s*path\s*,\s*checksum\s*,\s*mod\s*,\s*true\s*\)'
    else:
        call += r',\s*true\s*\)'
    return ReviewedInput(feature, 'PZSurvivorToolkit', path, owner, approval or call,
                         tests, callbacks, call if constant else guard, uses)


# These are source-proof dependencies, rather than test-loader inputs. Approved
# values stay in their production consumers; the checker only reads them. Enrol
# new consumers explicitly so every diagnostic names meaningful focused checks.
_TOOLKIT_LUA = 'PZSurvivorToolkit/42/media/lua/'
_RAZOR = _TOOLKIT_LUA + 'client/PZSurvivorToolkit/ActionQueueRazorProducer.lua'
_GROOMING_TESTS = ('test_action_queue_razor_producer.lua', 'test_action_queue_razor_restoration.lua')
_CLOTHING_TESTS = ('test_action_queue_lifecycle.lua', 'test_action_queue_wring.lua')
_EQUIP_TESTS = ('test_action_queue_equip.lua', 'test_action_queue_hands.lua')
_SPATIAL_TESTS = ('test_action_queue_spatial_edit_policy.lua', 'test_action_queue_spatial_execution.lua')
_WRING_TESTS = ('test_action_queue_wring.lua', 'test_action_queue_restoration_composition.lua')
_ANIMAL_STOPS = _TOOLKIT_LUA + 'client/PZSurvivorToolkit/ActionQueueAnimalStops.lua'
_MILKING = _TOOLKIT_LUA + 'client/PZSurvivorToolkit/ActionQueueMilking.lua'
REVIEWED_INPUTS = (
    *(ReviewedInput('animal-stops', 'game', path, _ANIMAL_STOPS,
                    r"(?<![\w.:])Proof\.matches\(\s*['\"]" + re.escape(path) + r"['\"]\s*,\s*(\d+)\s*,\s*nil\s*,\s*true\s*\)",
                    ('test_action_queue_animal_stops.lua',), delegates=delegates)
      for path, delegates in (
        ('media/lua/shared/TimedActions/ISBaseTimedAction.lua', (_MILKING,)),
        ('media/lua/shared/TimedActions/Animals/ISPetAnimal.lua', ()),
        ('media/lua/shared/TimedActions/Animals/ISMilkAnimal.lua', (_MILKING,)),
    )),
    _toolkit_input('grooming', 'ActionQueueOperations', 'ActionQueueRazorProducer', _GROOMING_TESTS,
                   matcher='matches', callbacks=(
                      CallbackLine('run', r'firstLine\(run\)\s*~=\s*(\d+)',
                                   r'local function run\(token, producer, callback, \.\.\.\)\s*\n([ \t]*local previous, previousTitle, previousProducer = scope, titleScope, producerScope)'),
                      CallbackLine('Operations.producer', r'firstLine\(operations\.producer\)\s*~=\s*(\d+)',
                                   r'function Operations\.producer\(action\)\s*\n([ \t]*local producer = producerScope)'),
                  )),
    *(ReviewedInput('grooming', 'game', path, _RAZOR,
                    r"\{\s*['\"]" + path.replace('.', r'\.') + r"['\"]\s*,\s*(\d+)\s*\}",
                    _GROOMING_TESTS, guard=r'matches\(entry\[1\],entry\[2\],nil,true\)') for path in (
        'media/lua/client/XpSystem/ISUI/ISCharacterScreen.lua',
        'media/lua/client/ISUI/ISWorldObjectContextMenu.lua',
        'media/lua/shared/luautils.lua',
        'media/lua/shared/TimedActions/ISInventoryTransferUtil.lua',
    )),
    _toolkit_input('clothing-restoration', 'ActionQueue', 'ActionQueueLifecycle', _CLOTHING_TESTS,
                   matcher='proof.matches', callbacks=(
                      CallbackLine('begin', r'local controllerHookLines\s*=\s*\{\s*begin\s*=\s*(\d+)\s*,',
                                   r'(?m)^[ \t]*ISBaseTimedAction\.begin\s*=\s*function\(action\)[ \t]*\n\s*'
                                   r'(if Toolkit\.ActionQueueRecovery then Toolkit\.ActionQueueRecovery\.started\(action\) end)[ \t]*$'),
                      CallbackLine('stop', r'local controllerHookLines\s*=\s*\{\s*begin\s*=\s*\d+\s*,\s*stop\s*=\s*(\d+)\s*\}',
                                   r'(?m)^[ \t]*ISBaseTimedAction\.stop\s*=\s*function\(action\)[ \t]*\n\s*'
                                   r'(local approach = Toolkit\.ActionQueueApproach)[ \t]*$'),
                  )),
    _toolkit_input('clothing-restoration', 'ActionQueueLifecycle', 'ActionQueueClothing', _CLOTHING_TESTS,
                   callbacks=_clothing_callbacks('Lifecycle', 'lifecycle', (
                       'registerObserver', 'started', 'begin', 'finish', 'flush', 'reset'))),
    _toolkit_input('clothing-restoration', 'ActionQueueClothing', 'ActionQueuePolicy', _CLOTHING_TESTS,
                   matcher='clothingMatches'),
    _toolkit_input('clothing-ack', 'ActionQueueAcknowledgements', 'ActionQueueClothing', _CLOTHING_TESTS,
                   callbacks=_clothing_callbacks('Acknowledgements', 'acks', ('capture', 'observe', 'reset'))),
    _toolkit_input('equipment', 'ActionQueueEquip', 'ActionQueuePolicy', _EQUIP_TESTS),
    _toolkit_input('equipment', 'ActionQueueHands', 'ActionQueueEquip', _EQUIP_TESTS, matcher='matches'),
    _toolkit_input('equipment', 'ActionQueueHandEffects', 'ActionQueueEquip', _EQUIP_TESTS, matcher='matches'),
    *(_toolkit_input('equipment', source, 'ActionQueueHandEffects',
                     ('test_action_queue_hand_effects.lua', 'test_action_queue_hand_events.lua'), matcher='matches')
      for source in ('ActionQueueHandEventRecipes', 'ActionQueueHandEvents')),
    _toolkit_input('equipment-intent', 'ActionQueueTidyIntent', 'ActionQueueRestoration',
                   ('test_action_queue_tidy_intent.lua', 'test_action_queue_restoration_composition.lua'),
                   matcher='sourceMatches', callbacks=(
                       CallbackLine('Intent.install', r'firstLine\(install\)\s*~=\s*(\d+)',
                                    r'function Intent\.install\(valid,approvedWrapper,deferEquip\)\s*\n'
                                    r'([ \t]*if installed then return end)'),
                       CallbackLine('Intent.pollOwn', r'firstLine\(poll\)\s*~=\s*(\d+)',
                                    r'function Intent\.pollOwn\(player\)\s*\n([ \t]*local bucket=ownPending\[player\])'),
                   )),
    _toolkit_input('equipment-intent', 'ActionQueueTidyIntent', 'ActionQueueSettlement',
                   ('test_action_queue_tidy_intent.lua', 'test_action_queue_settlement.lua'),
                   matcher='api.call', constant='explicitEquipmentRole.adler',
                   approval=r'local explicitEquipmentRole\s*=\s*\{\s*adler\s*=\s*(\d+)\s*,',
                   callbacks=(CallbackLine('Intent.confirmedEquipmentIntent',
                       r'local explicitEquipmentRole\s*=\s*\{\s*adler\s*=\s*\d+\s*,\s*line\s*=\s*(\d+)',
                       r'function Intent\.confirmedEquipmentIntent\(action,receipt\)\s*\n([ \t]*local record=watching\[action\])'),)),
    _toolkit_input('fitness', 'ActionQueueFitness', 'ActionQueuePolicy', ('test_action_queue_fitness.lua',),
                   matcher='fitnessEquipment.matches', constant='fitnessEquipment.source',
                   approval=r'local fitnessEquipment\s*=\s*\{\s*line\s*=\s*\d+\s*,\s*source\s*=\s*(\d+)\s*,',
                   callbacks=(CallbackLine('Fitness.nativeEquipmentContract',
                       r'local fitnessEquipment\s*=\s*\{\s*line\s*=\s*(\d+)',
                       r'function Fitness\.nativeEquipmentContract\(action\)\s*\n([ \t]*if not equipmentProof\.watch or)'),)),
    _toolkit_input('spatial', 'ActionQueueApproach', 'ActionQueuePolicy', _SPATIAL_TESTS,
                   matcher='spatialMatches', constant='SPATIAL_SOURCE_ADLER', uses=2,
                   approval=r'(?m)^local SPATIAL_PREPARE_LINE\s*,\s*SPATIAL_SOURCE_ADLER\s*=\s*\d+\s*,\s*(\d+)[ \t]*$',
                   callbacks=(CallbackLine('Approach.prepareSpatialLease',
                       r'local SPATIAL_PREPARE_LINE\s*,\s*SPATIAL_SOURCE_ADLER\s*=\s*(\d+)',
                       r'function Approach\.prepareSpatialLease\(action\)\s*\n([ \t]*local watch,description=prepareSpatialRequest\(action\))'),)),
    _toolkit_input('spatial', 'ActionQueueItemEditAdapters', 'ActionQueueApproach', _SPATIAL_TESTS, matcher='p.matches'),
    _toolkit_input('wring', 'ActionQueueItemEditAdapters', 'ActionQueueWring', _WRING_TESTS),
    _toolkit_input('wring', 'ActionQueueWring', 'ActionQueuePolicy', _WRING_TESTS),
    _toolkit_input('wring', 'ActionQueueWring', 'ActionQueueRestoration', _WRING_TESTS, matcher='sourceMatches'),
    *(_toolkit_input('item-edits', 'shared/' + source, 'ActionQueueItemEditAdapters',
                     ('test_action_queue_item_edit_adapters.lua',), matcher='pinned')
      for source in ('DrinkFluidAction', 'DrinkFluidCompletion', 'EmptyFluidAction')),
    _toolkit_input('item-edits', 'shared/DrinkFluidAction', 'shared/DrinkFluidCompletion',
                   ('test_drink_fluid_boundary.lua',), matcher='matches'),
    _toolkit_input('item-edits', 'BulkActions', 'ActionQueueItemEditAdapters',
                   ('test_bulk_transfer_binding.lua', 'test_action_queue_item_edit_adapters.lua'), matcher='pinned'),
    _toolkit_input('craft-loans', 'BulkActions', 'ActionQueueCraftLoans',
                   ('test_action_queue_craft_loans.lua',), matcher='source'),
    *(_toolkit_input('vehicle-parts', module, 'ActionQueueVehicleParts',
                     ('test_action_queue_vehicle_part_restoration.lua',))
      for module in ('VehicleMechanics', 'shared/UninstallToGround')),
    *(_toolkit_input('media', module, 'ActionQueueMedia', ('test_action_queue_media.lua',))
      for module in ('shared/DeviceActionTarget', 'shared/TVMediaAction')),
    *(_toolkit_input('magazine', module, 'ActionQueueMagazine',
                     ('test_action_queue_magazine.lua', 'test_action_queue_firearms.lua'))
      for module in ('ActionQueueFirearms', 'BulkFirearms')),
    ReviewedInput('cart-repair', 'SaucedCarts',
                  'media/lua/shared/SaucedCarts/TimedActions/ISCartRepairAction.lua',
                  _TOOLKIT_LUA + 'shared/000ToolkitCartRepairCompatibility.lua',
                  r"Proof\.matches\(\s*['\"]media/lua/shared/SaucedCarts/TimedActions/ISCartRepairAction\.lua['\"]\s*,\s*(\d+)\s*,\s*['\"]SaucedCarts['\"]\s*,\s*true\s*\)",
                  ('tests.test_source_compatibility.CartRepairHook',)),
)


def describe():
    return {id: {**spec, 'tests': {test: [source._asdict() for source in sources]
                                  for test, sources in spec['tests'].items()}}
            for id, spec in INTEGRATIONS.items()}


def _effective_file(layers, relative):
    return next((layer / relative for layer in reversed(layers) if (layer / relative).is_file()), None)


def source_path(root, relative, optional=False, *, version):
    """Resolve one effective file. A version file overrides common independently."""
    path = _effective_file(mod_layers(root, version), relative)
    if path is None and not optional:
        raise ValueError('Missing upstream source: ' + str(root / relative))
    return path


def manual_source(spec, value, source):
    value = Path(value)
    argument = spec.get('argument')
    if not argument:
        return value / source.path
    if not Path(argument).suffix:
        # Directory anchors may have a different basename from the upstream
        # directory. Resolve every declared file relative to the anchor itself.
        return Path(os.path.normpath(value / os.path.relpath(source.path, argument)))
    if source.path == argument:
        return value
    relative = os.path.relpath(source.path, str(Path(argument).parent))
    return Path(os.path.normpath(value.parent / relative))


def configure_neat_workshop(args, selected):
    """Keep the existing Workshop-root path for stock crafting callbacks."""
    tests = NEAT_TESTS.keys() & set(selected)
    if not tests or args.pack_lock or args.neat_crafting_source or not args.wishlist_workshop_root:
        return
    folder = args.wishlist_workshop_root / '3502080466/mods/Neat_Crafting'
    if not folder.is_dir():
        return
    # Native-root-only checks historically use common. With a game build,
    # use the same per-file overrides as a locked selection.
    layers = mod_layers(folder, game_version(args.game)) if args.game else [folder / 'common']
    args.integration_sources = {}
    for test in tests:
        args.integration_sources[test] = {
            source.variable: _effective_file(layers, Path('media/lua') / source.path)
            for source in NEAT_TESTS[test]
        }


def has_required_input(name, option, args):
    """An explicit anchor or every required locked file satisfies one source option."""
    if getattr(args, option, None):
        return True
    declared = [source for spec in INTEGRATIONS.values() if spec['option'] == option
                for source in spec['tests'].get(name, ())]
    required = [source for source in declared if not source.optional]
    locked = getattr(args, 'integration_sources', {}).get(name, {})
    return bool(declared) and all(locked.get(source.variable) is not None for source in required)


def bind_sources(lua, name, args):
    """Use the same per-test declarations for explicit inputs and locked files."""
    locked = getattr(args, 'integration_sources', {}).get(name, {})
    inputs = []
    for identifier, spec in INTEGRATIONS.items():
        value = getattr(args, spec['option'], None)
        for source in spec['tests'].get(name, ()):
            if source.variable in locked:
                path = locked[source.variable]
            elif value is not None:
                path = manual_source(spec, value, source)
                if source.optional and not path.is_file():
                    path = None
            else:
                path = None
            if path is not None:
                lua.globals()[source.variable] = path.read_text(encoding='utf-8')
                if source.variable in spec.get('path_inputs', ()):
                    lua.globals()[source.variable + 'Path'] = str(path)
            inputs.append({'integration': identifier, 'variable': source.variable,
                           'required': not source.optional,
                           'status': 'bound' if path is not None else 'not-applicable' if source.optional else 'missing'})
    return inputs


def configure(args, project, requested):
    checks = set(requested)
    for id in args.integration:
        # Optional sources enrich requested consumers without broadening a profile.
        checks.update(test for test, sources in INTEGRATIONS[id]['tests'].items()
                      if any(not source.optional for source in sources)
                      and test not in INTEGRATIONS[id].get('explicit_tests', ()))
    selected = set(args.integration)
    if args.pack_lock:
        selected.update(id for id, spec in INTEGRATIONS.items() if checks.intersection(spec['tests']))
    if not args.pack_lock or not args.game:
        raise ValueError('Integration source checks require --pack-lock and --game')
    native_composition = bool(checks.intersection(NATIVE_COMPOSITION_CHECKS))
    if not selected and not native_composition:
        raise ValueError('Select --integration or a mapped --test with --pack-lock; see --list-integrations')
    identifiers = native._metadata(project / 'SurvivorQoL-selected.ini')['Mods'].split(';')
    locations = pack.validate(args.pack_lock.resolve(), project, args.game.resolve(), identifiers)
    version = game_version(args.game)
    if native_composition or checks.intersection({
                            'test_action_queue_smart_radial_alarm.lua', 'test_action_queue_restoration_composition.lua',
                            'test_action_queue_minihealth_restoration.lua',
                            'test_action_queue_dye_restoration.lua',
                            'test_action_queue_generator_fuel_restoration.lua',
                            'test_action_queue_vro_special.lua', 'test_action_queue_vro_materials.lua',
                            'test_action_queue_vso_paid.lua'}):
        if 'PZSurvivorToolkit' not in locations:
            raise ValueError('Source-backed composition requires PZSurvivorToolkit in the locked pack')
        toolkit = Path(locations['PZSurvivorToolkit']).resolve()
        previous = getattr(args, 'toolkit_source', None)
        if previous is not None and previous.resolve() != toolkit:
            raise ValueError('--toolkit-source differs from locked integration inputs')
        args.toolkit_source = toolkit
    if native_composition:
        root = args.game.resolve() / GAME_SOURCES['native_action_root']
        previous = getattr(args, 'native_action_root', None)
        if previous is not None and previous.resolve() != root:
            raise ValueError('--native-action-root differs from --game')
        args.native_action_root = root
    args.integration_sources = {}
    for id in sorted(selected):
        spec = INTEGRATIONS[id]
        if id not in locations:
            requested_sources = [source for test in checks.intersection(spec['tests']) for source in spec['tests'][test]]
            if id not in args.integration and requested_sources and all(source.optional for source in requested_sources):
                continue
            raise ValueError('Integration mod is absent from the locked pack: ' + id)
        for test in sorted(checks.intersection(spec['tests'])):
            resolved = args.integration_sources.setdefault(test, {})
            for source in spec['tests'][test]:
                relative = os.path.normpath(str(Path(spec['root']) / source.path))
                path = source_path(Path(locations[id]), relative, source.optional, version=version)
                previous = getattr(args, spec['option'], None)
                if previous is not None:
                    manual = manual_source(spec, previous, source)
                    if (path is not None and manual.resolve() != path.resolve()
                            or path is None and manual.is_file()):
                        raise ValueError('--' + spec['option'].replace('_', '-') + ' differs from locked integration inputs')
                if source.variable in resolved and resolved[source.variable] != path:
                    raise ValueError('Conflicting locked input: ' + source.variable)
                resolved[source.variable] = path
            for option in spec.get('game_inputs', {}).get(test, ()):
                value = args.game.resolve() / GAME_SOURCES[option]
                previous = getattr(args, option, None)
                if previous and previous.resolve() != value:
                    raise ValueError('--' + option.replace('_', '-') + ' differs from --game')
                setattr(args, option, value)
        print('Upstream ' + id + ' -> ' + ', '.join(spec['owners']) + ' -> '
              + ', '.join(test for test in spec['tests'] if test in checks))
    requested.update(checks)
