require "PZSurvivorToolkit/BulkActions"
require "ISUI/ISInventoryPaneContextMenu"
require "TimedActions/ISEquipWeaponAction"
require "TimedActions/ISUnequipAction"
require "TimedActions/ISUnloadBulletsFromFirearm"
require "TimedActions/ISUnloadBulletsFromMagazine"
require "TimedActions/ISRemoveWeaponUpgrade"

local Toolkit = PZSurvivorToolkit
local Actions = Toolkit.BulkActions
local Bulk = {}
Toolkit.BulkFirearms = Bulk

-- Each owned magazine guard carries its own immutable identity receipt. No
-- registry retains actions, and inspection never calls the isValidStart guard.
local Proof = require "PZSurvivorToolkit/SourceProof"
local bindingType,bindingPairs,bindingEqual = type,pairs,rawequal
local bindingMeta,bindingRaw,bindingActualMeta = getmetatable,rawget,toolkitLuaMetatableMatches
local bindingGlobals,bindingFilename,bindingLine = _G,getFilenameOfClosure,getFirstLineOfClosure
local bindingInstanceof,bindingClosure = instanceof,Proof and Proof.closure
local receiptKey,receiptChallenge,receiptProof = {},{},{}
local queueUnloadBinding,magazineUnloadBinding
local function own(owner,key)
    if bindingType(owner) ~= "table" then return end
    local count = 0
    for name,value in bindingPairs(owner) do
        count = count + 1
        if count > 128 then return end
        if bindingEqual(name,key) then return value end
    end
end
local function receiptFor(action,callback,player,item,id,entry,guard)
    return function(challenge)
        if bindingEqual(challenge,receiptChallenge) then
            return receiptProof,action,callback,player,item,id,entry,guard
        end
    end
end
local sampleReceipt = receiptFor()
magazineUnloadBinding = function(action,callback)
    if bindingType(bindingActualMeta) ~= "function" or not bindingActualMeta(bindingGlobals,nil)
        or not bindingEqual(bindingRaw(bindingGlobals,"toolkitLuaMetatableMatches"),bindingActualMeta)
        or not bindingEqual(bindingRaw(bindingGlobals,"PZSurvivorToolkit"),Toolkit)
        or not bindingActualMeta(Toolkit,nil) or not bindingActualMeta(Bulk,nil)
        or not bindingEqual(bindingRaw(Toolkit,"BulkFirearms"),Bulk)
        or not bindingEqual(bindingRaw(Bulk,"magazineUnloadBinding"),magazineUnloadBinding)
        or not bindingEqual(bindingRaw(Bulk,"queueUnload"),queueUnloadBinding)
        or not bindingEqual(bindingRaw(bindingGlobals,"instanceof"),bindingInstanceof)
        or not bindingEqual(bindingRaw(bindingGlobals,"getFilenameOfClosure"),bindingFilename)
        or not bindingEqual(bindingRaw(bindingGlobals,"getFirstLineOfClosure"),bindingLine)
        or bindingType(Proof) ~= "table" or not bindingActualMeta(Proof,nil)
        or not bindingEqual(bindingRaw(Proof,"closure"),bindingClosure)
        or bindingType(bindingFilename) ~= "function" or bindingType(bindingLine) ~= "function"
        or bindingType(bindingClosure) ~= "function" or bindingType(callback) ~= "function"
        or not bindingEqual(own(action,"isValidStart"),callback) then return false end
    local actionGuard = own(action,"toolkitMagazineUnloadGuard")
    if bindingType(actionGuard) ~= "table" or not bindingActualMeta(actionGuard,nil) then return false end
    local receipt = bindingRaw(actionGuard,receiptKey)
    if bindingType(receipt) ~= "function" or not bindingClosure(receipt,"BulkFirearms.lua")
        or bindingFilename(receipt) ~= bindingFilename(sampleReceipt)
        or bindingLine(receipt) ~= bindingLine(sampleReceipt) then return false end
    local proof,savedAction,savedCallback,player,item,id,entry,guard = receipt(receiptChallenge)
    if not bindingEqual(proof,receiptProof) or not bindingEqual(savedAction,action)
        or not bindingEqual(savedCallback,callback) or not bindingEqual(own(action,"character"),player)
        or not bindingEqual(own(action,"magazine"),item) or own(action,"toolkitIndependentBulk") ~= true
        or not bindingEqual(actionGuard,guard)
        or not bindingActualMeta(entry,nil) or not bindingEqual(bindingRaw(entry,"item"),item)
        or bindingRaw(entry,"kind") ~= "magazine" or not bindingActualMeta(guard,nil)
        or bindingRaw(guard,"equipping") ~= nil then return false end
    return true,id
end
Bulk.magazineUnloadBinding = magazineUnloadBinding

local function unloadTargetKind(item)
    if not item:getAmmoType() then return end
    if instanceof(item, "HandWeapon") then
        -- Native unloading leaves chambered rounds and inserted magazines to their own actions.
        if not item:getMagazineType() then return "gun" end
    elseif item:getMaxAmmo() > 0 then
        return "magazine"
    end
end

-- Menu selection offers loaded inputs. Start admission is separate: native
-- unload actions complete retained empty inputs without another ammo effect.
local function unloadKind(item)
    if not (item:getCurrentAmmoCount() > 0) then return end
    return unloadTargetKind(item)
end

local function unloadEntries(player, selected)
    local entries = {}
    for _, item in ipairs(selected) do
        local kind = unloadKind(item)
        if kind and Actions.safeItem(player, item) then
            entries[#entries + 1] = {item = item, kind = kind}
        end
    end
    return entries
end

function Bulk.unloadEntries(player, rows)
    return unloadEntries(player, Actions.selectedItems(rows))
end

local function attachmentEntries(player, selected)
    local entries = {}
    for _, item in ipairs(selected) do
        if instanceof(item, "HandWeapon") and Actions.safeItem(player, item) then
            local detachable, parts = item:getDetachableWeaponParts(player), {}
            for i = 0, detachable:size() - 1 do parts[#parts + 1] = detachable:get(i) end
            if #parts > 0 then entries[#entries + 1] = {item = item, parts = parts} end
        end
    end
    return entries
end

function Bulk.attachmentEntries(player, rows)
    return attachmentEntries(player, Actions.selectedItems(rows))
end

-- Native callbacks may be wrapped by TidyUpMeister; retain them and intercept only their queued actions.
local function nativeQueue(player, moved, decorate, callback, ...)
    local add = ISTimedActionQueue.add
    ISTimedActionQueue.add = function(action)
        if action.Type == "ISEquipWeaponAction" or action.Type == "ISUnequipAction" then
            action.toolkitBulkPreparation = true
        end
        if action.Type == "ISInventoryTransferAction" and action.destContainer == player:getInventory() then
            local id = action.item:getID()
            if moved[id] then return end
            moved[id] = true
            Actions.guardTransfer(action)
        end
        decorate(action)
        return add(action)
    end
    local ok, result = pcall(callback, ...)
    ISTimedActionQueue.add = add
    if not ok then error(result) end
end

local function safeStart(player, item, ownEquip)
    if not item or not item:getContainer() or item:isFavorite() or player:isEquippedClothing(item) then
        return false
    end
    return ownEquip or (player:getPrimaryHandItem() ~= item and player:getSecondaryHandItem() ~= item)
end

function Bulk.queueUnload(player, entries)
    if not Toolkit.Settings.bulkUnload() or not player or player:isDead() then return end
    local count, moved = 0, {}
    for _, entry in ipairs(entries) do
        local item, guard = entry.item, {}
        if Actions.safeItem(player, item) and unloadKind(item) == entry.kind then
            local id = item:getID()
            nativeQueue(player, moved, function(action)
                if action.Type == "ISEquipWeaponAction" and action.item:getID() == id then
                    action.isValidStart = function(self)
                        return self:isValid() and Actions.safeItem(player, self.item)
                    end
                    local start = action.start
                    action.start = function(self)
                        -- The first action in a native queue skips isValidStart.
                        if not Actions.safeItem(player, self.item) then self:forceStop(); return end
                        guard.equipping = true
                        return start(self)
                    end
                elseif action.Type == "ISUnloadBulletsFromFirearm" or action.Type == "ISUnloadBulletsFromMagazine" then
                    action.toolkitIndependentBulk = true
                    -- Check before starting only: MP sends ammo changes before client completion.
                    action.isValidStart = function(self)
                        local current = player:getInventory():getItemById(id)
                        if not safeStart(player, current, guard.equipping) then return false end
                        local kind = unloadTargetKind(current)
                        local count = current:getCurrentAmmoCount()
                        if not kind or kind ~= entry.kind or not (count >= 0) then
                            return false
                        end
                        if entry.kind == "gun" then self.gun = current else self.magazine = current end
                        return self:isValid()
                    end
                    if entry.kind == "magazine" then
                        guard[receiptKey] = receiptFor(action,action.isValidStart,player,item,id,entry,guard)
                        action.toolkitMagazineUnloadGuard = guard
                    end
                end
            end, entry.kind == "gun" and ISInventoryPaneContextMenu.onUnloadBulletsFromFirearm
                or ISInventoryPaneContextMenu.onUnloadBulletsFromMagazine, player, item)
            count = count + 1
        end
    end
    return count
end

queueUnloadBinding = Bulk.queueUnload

function Bulk.queueAttachments(player, entries)
    if not Toolkit.Settings.bulkRemoveAttachments() or not player or player:isDead() then return end
    local restoration=Toolkit.ActionQueueWeaponUpgrades
    if restoration and restoration.queueAttachments then
        local handled,count=restoration.queueAttachments(player,entries)
        if handled then return count end
    end
    local count, moved = 0, {}
    for _, entry in ipairs(entries) do
        local weapon = entry.item
        if Actions.safeItem(player, weapon) then
            for _, part in ipairs(entry.parts) do
                local partType, partID = part:getPartType(), part:getID()
                local current = weapon:getWeaponPart(partType)
                if current and current:getID() == partID and current:canDetach(player, weapon) then
                    local id = weapon:getID()
                    nativeQueue(player, moved, function(action)
                        if action.Type ~= "ISRemoveWeaponUpgrade" then return end
                        action.toolkitIndependentBulk = true
                        action.isValidStart = function(self)
                            local item = player:getInventory():getItemById(id)
                            if not Actions.safeItem(player, item) then return false end
                            local attached = item:getWeaponPart(partType)
                            if not attached or attached:getID() ~= partID or not attached:canDetach(player, item) then
                                return false
                            end
                            self.weapon = item
                            return self:isValid()
                        end
                    end, ISInventoryPaneContextMenu.onRemoveUpgradeWeapon, weapon, current, player)
                    count = count + 1
                end
            end
        end
    end
    return count
end

local function findOptions(menu, matches, found)
    for _, option in ipairs(menu.options) do
        if matches(option) then found[#found + 1] = {menu = menu, option = option}
        else
            local child = menu:getSubMenu(option.subOption)
            if child then findOptions(child, matches, found) end
        end
    end
end

local function fillMenu(playerIndex, context, rows)
    local player = getSpecificPlayer(playerIndex)
    if not player or player:isDead() then return end
    local unloadEnabled, attachmentsEnabled = Toolkit.Settings.bulkUnload(), Toolkit.Settings.bulkRemoveAttachments()
    if not unloadEnabled and not attachmentsEnabled then return end
    local selected = Actions.selectedItems(rows)
    if unloadEnabled then
        local entries = unloadEntries(player, selected)
        if #entries >= 2 then
            local found = {}
            findOptions(context, function(option)
                return option.toolkitBulkUnload or option.onSelect == ISInventoryPaneContextMenu.onUnloadBulletsFromFirearm
                    or option.onSelect == ISInventoryPaneContextMenu.onUnloadBulletsFromMagazine
            end, found)
            if #found == 0 then
                local entry = entries[1]
                local gun = entry.kind == "gun"
                local option = context:addOption(gun and getText("ContextMenu_UnloadRounds", entry.item:getDisplayName())
                    or getText("ContextMenu_UnloadMagazine"), player,
                    gun and ISInventoryPaneContextMenu.onUnloadBulletsFromFirearm
                        or ISInventoryPaneContextMenu.onUnloadBulletsFromMagazine, entry.item)
                found[1] = {menu = context, option = option}
            end
            local row = found[1]
            local alreadyAdded = false
            for _, entry in ipairs(found) do alreadyAdded = alreadyAdded or entry.option.toolkitBulkUnload end
            if not alreadyAdded then
                local child = Actions.submenu(row.menu, row.option, getText("UI_PZSurvivorToolkit_action_one"))
                local option = child:addOption(getText("UI_PZSurvivorToolkit_unload_selected", #entries),
                    player, Bulk.queueUnload, entries)
                option.iconTexture = row.option.iconTexture
                option.itemForTexture = row.option.itemForTexture
                row.option.toolkitBulkUnload = true
            end
        end
    end
    if attachmentsEnabled then
        local entries = attachmentEntries(player, selected)
        if #entries == 0 then return end
        local found = {}
        findOptions(context, function(option)
            return option.toolkitBulkAttachments or option.name == getText("ContextMenu_Remove_Weapon_Upgrade")
        end, found)
        if #found == 0 then
            local entry = entries[1]
            local option = context:addOption(getText("ContextMenu_Remove_Weapon_Upgrade"), rows, nil)
            local child = context:getNew(context)
            context:addSubMenu(option, child)
            for _, part in ipairs(entry.parts) do
                child:addOption(part:getName(), entry.item, ISInventoryPaneContextMenu.onRemoveUpgradeWeapon, part, player)
            end
            found[1] = {menu = context, option = option}
        end
        local row = found[1]
        local alreadyAdded = false
        for _, entry in ipairs(found) do alreadyAdded = alreadyAdded or entry.option.toolkitBulkAttachments end
        if not alreadyAdded then
            local child = Actions.submenu(row.menu, row.option, getText("UI_PZSurvivorToolkit_action_one"))
            child:addOption(getText("UI_PZSurvivorToolkit_remove_attachments_selected", #entries),
                player, Bulk.queueAttachments, entries)
            row.option.toolkitBulkAttachments = true
        end
    end
end

Events.OnFillInventoryObjectContextMenu.Add(fillMenu)
