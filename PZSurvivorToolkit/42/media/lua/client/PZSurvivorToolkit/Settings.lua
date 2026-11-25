require("PZAPI/ModOptions")

PZSurvivorToolkit = PZSurvivorToolkit or {}
PZSurvivorToolkit.Settings = PZSurvivorToolkit.Settings or {}

local Toolkit = PZSurvivorToolkit
local Settings = Toolkit.Settings

local DEFAULT_ENABLED = true
local DEFAULT_COLOR = { r = 1.0, g = 0.55, b = 0.05, a = 1.0 }
local DEFAULT_TOGGLE_KEY = Keyboard.KEY_F8
local DEFAULT_RADIUS = 15
local RADIUS_BY_INDEX = { 5, 10, 15, 20 }

local function notifyHighlightChanged()
    if Toolkit.Highlighter and Toolkit.Highlighter.settingsChanged then
        Toolkit.Highlighter.settingsChanged()
    end
end

local options = PZAPI.ModOptions:create(
    "PZSurvivorToolkit",
    getText("UI_options_PZSurvivorToolkit_name")
)

options:addTitle(getText("UI_options_PZSurvivorToolkit_title"))

local enabledOption = options:addTickBox(
    "Enabled",
    getText("UI_options_PZSurvivorToolkit_enabled"),
    DEFAULT_ENABLED,
    getText("UI_options_PZSurvivorToolkit_enabled_tooltip")
)

local sidebarOption = options:addTickBox(
    "ShowHighlightButton",
    getText("UI_options_PZSurvivorToolkit_sidebar_button"),
    true,
    getText("UI_options_PZSurvivorToolkit_sidebar_button_tooltip")
)

local colorOption = options:addColorPicker(
    "Color",
    getText("UI_options_PZSurvivorToolkit_color"),
    DEFAULT_COLOR.r,
    DEFAULT_COLOR.g,
    DEFAULT_COLOR.b,
    DEFAULT_COLOR.a,
    getText("UI_options_PZSurvivorToolkit_color_tooltip")
)

local toggleKeyOption = options:addKeyBind(
    "ToggleKey",
    getText("UI_options_PZSurvivorToolkit_toggle_key"),
    DEFAULT_TOGGLE_KEY,
    getText("UI_options_PZSurvivorToolkit_toggle_key_tooltip")
)

local radiusOption = options:addComboBox(
    "Radius",
    getText("UI_options_PZSurvivorToolkit_radius"),
    getText("UI_options_PZSurvivorToolkit_radius_tooltip")
)
radiusOption:addItem(getText("UI_options_PZSurvivorToolkit_radius_5"), false)
radiusOption:addItem(getText("UI_options_PZSurvivorToolkit_radius_10"), false)
radiusOption:addItem(getText("UI_options_PZSurvivorToolkit_radius_15"), true)
radiusOption:addItem(getText("UI_options_PZSurvivorToolkit_radius_20"), false)

options:addTitle(getText("UI_options_PZSurvivorToolkit_clothing_title"))
local clothingOption = options:addTickBox(
    "NeutralClothingComparisons",
    getText("UI_options_PZSurvivorToolkit_clothing_neutral"),
    true,
    getText("UI_options_PZSurvivorToolkit_clothing_neutral_tooltip")
)

local mediaWindowOption, vhsControlsOption, medicineSyncOption, medicineHerbsOption, navigatorOption
local contextMenusOption
if not getActivatedMods():contains("ContextMenuOrganizer") and not getActivatedMods():contains("ContextMenuOrganizerWorld") then
    options:addTitle(getText("UI_PZSurvivorToolkit_context_title"))
    contextMenusOption = options:addTickBox("ContextMenus", getText("UI_PZSurvivorToolkit_context_enabled"), true,
        getText("UI_PZSurvivorToolkit_context_tooltip"))
    options:addButton("ContextMenuEditor", getText("UI_PZSurvivorToolkit_context_editor"),
        getText("UI_PZSurvivorToolkit_context_editor_tooltip"), function()
            if Toolkit.ContextMenus then Toolkit.ContextMenus.openEditor() end
        end)
end
options:addTitle(getText("UI_options_PZSurvivorToolkit_inventory_title"))
local queueOption = options:addTickBox("ActionQueue",
    getText("UI_options_PZSurvivorToolkit_queue"), true,
    getText("UI_options_PZSurvivorToolkit_queue_tooltip"))
local openingOutputs, dismantleOutputs, forceReequipOption, restorationContextOption, restorationDebugOption
local p4Selected = getActivatedMods():contains("P4TidyUpMeister")
if not p4Selected then
    restorationContextOption = options:addTickBox("RestorationContextMenu", getText("UI_PZST_RestorationContextMenu"), true,
        getText("UI_PZST_RestorationContextMenuTooltip"))
    restorationDebugOption = options:addComboBox("RestorationDebugOutput", getText("UI_PZST_RestorationDebugOutput"),
        getText("UI_PZST_RestorationDebugOutputTooltip"))
    restorationDebugOption:addItem(getText("UI_PZST_RestorationDebugOff"), true)
    restorationDebugOption:addItem(getText("UI_PZST_RestorationDebugLog"), false)
    restorationDebugOption:addItem(getText("UI_PZST_RestorationDebugHalo"), false)
    forceReequipOption = options:addTickBox("ForceReequip", getText("UI_PZST_ForceReequip"), false,
        getText("UI_PZST_ForceReequipTooltip"))
    openingOutputs = options:addTickBox("RestoreOpeningOutputs", getText("UI_PZST_ReturnOpeningOutputs"), false,
        getText("UI_PZST_ReturnOpeningOutputsTooltip"))
    dismantleOutputs = options:addTickBox("RestoreDismantleOutputs", getText("UI_PZST_ReturnDismantleOutputs"), false,
        getText("UI_PZST_ReturnDismantleOutputsTooltip"))
end
local craftChainsOption = options:addTickBox("CraftChains",
    getText("UI_PZST_CraftChainOption"), true, getText("UI_PZST_CraftChainOptionTooltip"))
local inventoryFilterOption = options:addTickBox(
    "InventoryFilters",
    getText("UI_options_PZSurvivorToolkit_inventory_filters"),
    true,
    getText("UI_options_PZSurvivorToolkit_inventory_filters_tooltip")
)
local itemTagsOption = options:addTickBox("ItemTags", getText("UI_PZST_TagsOption"), true,
    getText("UI_PZST_TagsTooltip"))

local quantityOption
if not getActivatedMods():contains("TakeAnyAmount") then
    quantityOption = options:addTickBox("QuantityTransfers",
        getText("UI_options_PZSurvivorToolkit_quantity"), true,
        getText("UI_options_PZSurvivorToolkit_quantity_tooltip"))
end
local groundOption = options:addTickBox("UninstallToGround",
    getText("UI_options_PZSurvivorToolkit_uninstall_ground"), true,
    getText("UI_options_PZSurvivorToolkit_uninstall_ground_tooltip"))
local bulkDismantleOption = options:addTickBox(
    "BulkDismantle",
    getText("UI_options_PZSurvivorToolkit_bulk_dismantle"),
    true,
    getText("UI_options_PZSurvivorToolkit_bulk_dismantle_tooltip")
)


local bulkCutClothingOption = options:addTickBox(
    "BulkCutClothing",
    getText("UI_options_PZSurvivorToolkit_bulk_cut_clothing"),
    true,
    getText("UI_options_PZSurvivorToolkit_bulk_cut_clothing_tooltip")
)

local bulkRemoveBatteriesOption = options:addTickBox(
    "BulkRemoveBatteries",
    getText("UI_options_PZSurvivorToolkit_bulk_remove_batteries"),
    true,
    getText("UI_options_PZSurvivorToolkit_bulk_remove_batteries_tooltip")
)

local bulkUnloadOption = options:addTickBox(
    "BulkUnload",
    getText("UI_options_PZSurvivorToolkit_bulk_unload"),
    true,
    getText("UI_options_PZSurvivorToolkit_bulk_unload_tooltip")
)

local bulkRemoveAttachmentsOption = options:addTickBox(
    "BulkRemoveAttachments",
    getText("UI_options_PZSurvivorToolkit_bulk_remove_attachments"),
    true,
    getText("UI_options_PZSurvivorToolkit_bulk_remove_attachments_tooltip")
)

if getActivatedMods():contains("Navigator") then
    navigatorOption = options:addTickBox("NavigatorDashboard",
        getText("UI_options_PZSurvivorToolkit_navigator"), true,
        getText("UI_options_PZSurvivorToolkit_navigator_tooltip"))
end

if getActivatedMods():contains("MoodleFramework") and not getActivatedMods():contains("MedicineMoodlesB42") then
    options:addTitle(getText("UI_options_PZSurvivorToolkit_medicine_title"))
    medicineSyncOption = options:addTickBox("MedicineMoodleSync",
        getText("UI_options_PZSurvivorToolkit_medicine_sync"), true,
        getText("UI_options_PZSurvivorToolkit_medicine_sync_tooltip"))
    medicineHerbsOption = options:addTickBox("MedicineHerbs",
        getText("UI_options_PZSurvivorToolkit_medicine_herbs"), true,
        getText("UI_options_PZSurvivorToolkit_medicine_herbs_tooltip"))
end

if getActivatedMods():contains("TVRadio_ReInvented") then
    options:addTitle(getText("UI_options_PZSurvivorToolkit_media_title"))
    mediaWindowOption = options:addTickBox(
        "KeepMediaWindowOpen",
        getText("UI_options_PZSurvivorToolkit_media_window"),
        true,
        getText("UI_options_PZSurvivorToolkit_media_window_tooltip")
    )
    vhsControlsOption = options:addTickBox(
        "ImproveVHSControls",
        getText("UI_options_PZSurvivorToolkit_vhs_controls"),
        true,
        getText("UI_options_PZSurvivorToolkit_vhs_controls_tooltip")
    )
end

-- Native controls call onChangeApply only for changed values, before storing them.
-- Record affected consumers here; notify only after every control has committed.
local highlightChanged, inventoryChanged, mediaChanged, menusChanged = false, false, false, false
local function markHighlightChanged() highlightChanged = true end
enabledOption.onChangeApply = markHighlightChanged
colorOption.onChangeApply = markHighlightChanged
radiusOption.onChangeApply = markHighlightChanged
inventoryFilterOption.onChangeApply = function() inventoryChanged = true end
itemTagsOption.onChangeApply = function()
    inventoryChanged, menusChanged = true, true
end
if mediaWindowOption then
    mediaWindowOption.onChangeApply = function() mediaChanged = true end
end
if contextMenusOption then
    contextMenusOption.onChangeApply = function() menusChanged = true end
end

options.apply = function()
    local highlight, inventory, media, menus = highlightChanged, inventoryChanged, mediaChanged, menusChanged
    highlightChanged, inventoryChanged, mediaChanged, menusChanged = false, false, false, false
    if highlight then notifyHighlightChanged() end
    if inventory and Toolkit.InventoryFilter then Toolkit.InventoryFilter.settingsChanged() end
    if media and Toolkit.TVRadio then Toolkit.TVRadio.settingsChanged() end
    if menus and Toolkit.ContextMenus then Toolkit.ContextMenus.settingsChanged() end
end

function Settings.showHighlightButton()
    return sidebarOption:getValue() == true
end

function Settings.contextMenus()
    return contextMenusOption ~= nil and contextMenusOption:getValue() == true
end

function Settings.navigatorDashboard()
    return navigatorOption ~= nil and navigatorOption:getValue() == true
end

function Settings.medicineMoodleSync()
    return medicineSyncOption ~= nil and medicineSyncOption:getValue() == true
end

function Settings.medicineHerbs()
    return medicineHerbsOption ~= nil and medicineHerbsOption:getValue() == true
end

function Settings.itemTags()
    return itemTagsOption:getValue()
end

function Settings.inventoryFilters()
    return inventoryFilterOption:getValue() == true
end

function Settings.quantityTransfers()
    return quantityOption ~= nil and quantityOption:getValue() == true
end

function Settings.actionQueue()
    return queueOption:getValue() == true
end

-- The saved character decision is independent of which mod owns general returns.
function Settings.personalRestoration(actor)
    if not actor then return false end
    local state = actor:getModData().P4TidyUpMeister
    return state == nil or type(state) == "table" and state.doNotReequip ~= true
end

function Settings.automaticRestoration(actor)
    if p4Selected or P4TidyUpMeister ~= nil then return false end
    return Settings.personalRestoration(actor)
end

function Settings.restorationContextMenu()
    return restorationContextOption ~= nil and restorationContextOption:getValue() == true
end

function Settings.restorationDebugLevel()
    local level = restorationDebugOption and restorationDebugOption:getValue()
    return (level == 2 or level == 3) and level or 1
end

function Settings.forceReequip()
    return forceReequipOption ~= nil and forceReequipOption:getValue() == true
end

function Settings.restoreOpeningOutputs()
    return openingOutputs ~= nil and openingOutputs:getValue() == true
end

function Settings.restoreDismantleOutputs()
    return dismantleOutputs ~= nil and dismantleOutputs:getValue() == true
end

function Settings.uninstallToGround()
    return groundOption:getValue() == true
end

function Settings.bulkCutClothing()
    return bulkCutClothingOption:getValue() == true
end

function Settings.bulkDismantle()
    return bulkDismantleOption:getValue() == true
end

function Settings.neutralClothingComparisons()
    return clothingOption:getValue() == true
end

function Settings.keepMediaWindowOpen()
    return mediaWindowOption ~= nil and mediaWindowOption:getValue() == true
end

function Settings.improveVHSControls()
    return vhsControlsOption ~= nil and vhsControlsOption:getValue() == true
end

function Settings.isEnabled()
    if enabledOption and enabledOption.getValue then
        return enabledOption:getValue() == true
    end
    return DEFAULT_ENABLED
end

function Settings.getColor()
    local color = colorOption and colorOption.getValue and colorOption:getValue()
    if not color then
        return {
            r = DEFAULT_COLOR.r,
            g = DEFAULT_COLOR.g,
            b = DEFAULT_COLOR.b,
            a = DEFAULT_COLOR.a,
        }
    end
    return {
        r = tonumber(color.r) or DEFAULT_COLOR.r,
        g = tonumber(color.g) or DEFAULT_COLOR.g,
        b = tonumber(color.b) or DEFAULT_COLOR.b,
        a = tonumber(color.a) or DEFAULT_COLOR.a,
    }
end

function Settings.getRadius()
    local index = radiusOption and radiusOption.getValue and tonumber(radiusOption:getValue())
    return RADIUS_BY_INDEX[index or 3] or DEFAULT_RADIUS
end

function Settings.getToggleKey()
    local key = toggleKeyOption and toggleKeyOption.getValue and tonumber(toggleKeyOption:getValue())
    return key or DEFAULT_TOGGLE_KEY
end

function Settings.toggle()
    if not enabledOption or not enabledOption.setValue then
        return
    end
    enabledOption:setValue(not Settings.isEnabled())
    PZAPI.ModOptions:save()
    notifyHighlightChanged()
end

function Settings.bulkRemoveBatteries()
    return bulkRemoveBatteriesOption:getValue() == true
end

function Settings.craftChains()
    return craftChainsOption:getValue() == true
end

function Settings.bulkUnload()
    return bulkUnloadOption:getValue() == true
end

function Settings.bulkRemoveAttachments()
    return bulkRemoveAttachmentsOption:getValue() == true
end

if not p4Selected and Events and Events.OnGameBoot then
    require("PZSurvivorToolkit/RestorationSettingsMigration").install(options)
end
