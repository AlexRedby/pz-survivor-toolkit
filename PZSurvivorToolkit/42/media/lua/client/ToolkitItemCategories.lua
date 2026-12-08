require "ISUI/ISInventoryPane"
local Classes = require "PZSurvivorToolkit/InventoryClasses"
local Legacy = require "PZSurvivorToolkit/LegacyItemCategories"
local Groups = require "PZSurvivorToolkit/InventoryCategoryGroups"
local Presentation = require "PZSurvivorToolkit/InventoryPresentation"
local Selection = require "PZSurvivorToolkit/InventorySelection"
local installed = {}

local function install(class)
    if not class or installed[class] or not class.refreshContainer then return end
    installed[class] = true
    if class.restoreSelection then Selection.setCategorySplitter(class, Groups.split) end
    Presentation.enableCategoryPreparation(class)
end

local function installClasses()
    Classes.panes(install)
end

local booted = false
Events.OnGameBoot.Add(function()
    booted = true
    installClasses()
end)
Events.OnGameStart.Add(function() Legacy.reset();installClasses() end)
Events.OnCreatePlayer.Add(installClasses)
-- CleanUI calls subscribers immediately. BC still replaces restoreSelection
-- during top-level load, so capture class methods only after all mods load.
Classes.onToggle(function() if booted then installClasses() end end)
