require "PZSurvivorToolkit/BulkActions"
require "ISUI/ISInventoryPaneContextMenu"
require "TimedActions/ISEquipWeaponAction"
require "TimedActions/ISUnequipAction"
require "TimedActions/ISUnloadBulletsFromFirearm"
require "TimedActions/ISUnloadBulletsFromMagazine"
require "TimedActions/ISRemoveWeaponUpgrade"

local Toolkit = PZSurvivorToolkit
local Actions = Toolkit.BulkActions
local Preparation = require "PZSurvivorToolkit/ActionQueueToolPreparation"
local Bulk = {}
Toolkit.BulkFirearms = Bulk

-- Each bulk unload guard carries its own immutable identity receipt. No
-- registry retains actions, and inspection never calls the isValidStart guard.
local Proof = require "PZSurvivorToolkit/SourceProof"
local bindingType,bindingPairs,bindingEqual = type,pairs,rawequal
local bindingRaw,bindingActualMeta = rawget,toolkitLuaMetatableMatches
local bindingGlobals,bindingFilename,bindingLine = _G,getFilenameOfClosure,getFirstLineOfClosure
local bindingInstanceof,bindingClosure = instanceof,Proof and Proof.closure
local receiptKey,receiptChallenge,receiptProof = {},{},{}
local queueUnloadBinding,magazineUnloadBinding,magazineRootBinding
local function own(owner,key)
    if bindingType(owner) ~= "table" then return end
    local count = 0
    for name,value in bindingPairs(owner) do
        count = count + 1
        if count > 128 then return end
        if bindingEqual(name,key) then return value end
    end
end
local equipClass,unloadClass = ISEquipWeaponAction,ISUnloadBulletsFromFirearm
local firearmUnloadBinding
-- Only a private execution check can supply a live replacement. Public
-- pending inspections still require the exact constructor input.
local function selectedInput(value,selected,live)
    return bindingEqual(value,selected) or live ~= nil and bindingEqual(value,live) and isClient()
end

local function receiptFor(action,callback,player,item,id,entry,guard,checkEquip,state)
    local kind = entry.kind
    return function(challenge,equip,live)
        if not bindingEqual(challenge,receiptChallenge) then return end
        if kind == "gun" and (not checkEquip or not checkEquip(equip,player,item,live)) then return end
        return receiptProof,action,callback,player,item,id,entry,guard,kind,state
    end
end
local sampleReceipt = receiptFor(nil,nil,nil,nil,nil,{},nil,nil)
local function unloadBinding(action,callback,kind,field,guardField,equip,live,requireRoot)
    if bindingType(bindingActualMeta) ~= "function" or not bindingActualMeta(bindingGlobals,nil)
        or not bindingEqual(bindingRaw(bindingGlobals,"toolkitLuaMetatableMatches"),bindingActualMeta)
        or not bindingEqual(bindingRaw(bindingGlobals,"PZSurvivorToolkit"),Toolkit)
        or not bindingActualMeta(Toolkit,nil) or not bindingActualMeta(Bulk,nil)
        or not bindingEqual(bindingRaw(Toolkit,"BulkFirearms"),Bulk)
        or not bindingEqual(bindingRaw(Bulk,"queueUnload"),queueUnloadBinding)
        or kind == "magazine" and not bindingEqual(bindingRaw(Bulk,"magazineUnloadBinding"),magazineUnloadBinding)
        or kind == "gun" and (not bindingEqual(bindingRaw(Bulk,"firearmUnloadBinding"),firearmUnloadBinding)
            or bindingType(unloadClass) ~= "table" or bindingType(equipClass) ~= "table"
            or not bindingEqual(bindingRaw(bindingGlobals,"ISUnloadBulletsFromFirearm"),unloadClass)
            or not bindingActualMeta(action,unloadClass))
        or not bindingEqual(bindingRaw(bindingGlobals,"instanceof"),bindingInstanceof)
        or not bindingEqual(bindingRaw(bindingGlobals,"getFilenameOfClosure"),bindingFilename)
        or not bindingEqual(bindingRaw(bindingGlobals,"getFirstLineOfClosure"),bindingLine)
        or bindingType(Proof) ~= "table" or not bindingActualMeta(Proof,nil)
        or not bindingEqual(bindingRaw(Proof,"closure"),bindingClosure)
        or bindingType(bindingFilename) ~= "function" or bindingType(bindingLine) ~= "function"
        or bindingType(bindingClosure) ~= "function" or bindingType(callback) ~= "function"
        or not bindingEqual(own(action,"isValidStart"),callback) then return false end
    local actionGuard = own(action,guardField)
    if bindingType(actionGuard) ~= "table" or not bindingActualMeta(actionGuard,nil) then return false end
    local receipt = bindingRaw(actionGuard,receiptKey)
    if bindingType(receipt) ~= "function" or not bindingClosure(receipt,"BulkFirearms.lua","transient")
        or bindingFilename(receipt) ~= bindingFilename(sampleReceipt)
        or bindingLine(receipt) ~= bindingLine(sampleReceipt) then return false end
    local proof,savedAction,savedCallback,player,item,id,entry,guard,savedKind,state = receipt(receiptChallenge,equip,live)
    if not bindingEqual(proof,receiptProof) or not bindingEqual(savedAction,action)
        or not bindingEqual(savedCallback,callback) or not bindingEqual(own(action,"character"),player)
        or not selectedInput(own(action,field),item,live) or own(action,"toolkitIndependentBulk") ~= true
        or not bindingEqual(actionGuard,guard) or savedKind ~= kind
        or not bindingActualMeta(entry,nil) or not bindingEqual(bindingRaw(entry,"item"),item)
        or bindingRaw(entry,"kind") ~= kind then return false end
    if live then
        if not bindingEqual(bindingRaw(guard,"preparation"),equip)
            or state.resolve(action,item,kind == "gun") ~= live then return false end
        return true,id,state
    end
    if bindingRaw(guard,"equipping") ~= nil then return false end
    if requireRoot then
        if not state.selectedRoot then return false end
        return true,id,state.selectedRoot
    end
    return true,id
end
magazineUnloadBinding = function(action,callback)
    return unloadBinding(action,callback,"magazine","magazine","toolkitMagazineUnloadGuard",nil)
end
Bulk.magazineUnloadBinding = magazineUnloadBinding
magazineRootBinding = function(action,callback)
    if Bulk.magazineRootBinding ~= magazineRootBinding then return false end
    return unloadBinding(action,callback,"magazine","magazine","toolkitMagazineUnloadGuard",nil,nil,true)
end
Bulk.magazineRootBinding = magazineRootBinding

-- Only a pending pair emitted together is eligible for inspection. This says
-- nothing about native hand validity, side effects or permission to edit.
firearmUnloadBinding = function(action,equip)
    return unloadBinding(action,own(action,"isValidStart"),"gun","gun","toolkitFirearmUnloadGuard",equip)
end
Bulk.firearmUnloadBinding = firearmUnloadBinding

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

-- A pickup on Host can replace the selected replica. Native equip resolves
-- by ID alone, so check both its input and the actual member of this root.
local function selection(player,item,kind)
    local inventory,saved,ammo = player:getInventory(),Preparation.reference(item),item:getAmmoType()
    return function(action,input,ownEquip)
        if action.character ~= player or player:getInventory() ~= inventory
            or not Preparation.matches(input,saved) then return end
        local current = Preparation.inRoot(inventory,saved)
        if not current or current:getAmmoType() ~= ammo or unloadTargetKind(current) ~= kind
            or current:isFavorite() or player:isEquippedClothing(current) then return end
        if not ownEquip and (player:getPrimaryHandItem() == current or player:getSecondaryHandItem() == current) then return end
        return current
    end
end

local function guardEquip(action,resolve,guard,grip)
    guard.preparation = action
    local start = action.start
    local primary,twoHands = action.primary,action.twoHands
    local function valid(self)
        local current = resolve(self,self.item)
        return current ~= nil and self:isValid() and self.item == current
    end
    local function begin(self)
        -- The first action in a native queue skips isValidStart.
        local current = resolve(self,self.item)
        if not current then self:forceStop(); return end
        self.item = current
        guard.equipping = true
        grip.item = current
        return start(self)
    end
    action.isValidStart,action.start = valid,begin
    -- Keep this witness private. In particular, never call either start
    -- callback to establish which unload owns the equipment preparation.
    return function(equip,actor,item,live)
        return bindingEqual(equip,action) and bindingActualMeta(equip,equipClass)
            and bindingEqual(bindingRaw(bindingGlobals,"ISEquipWeaponAction"),equipClass)
            and bindingEqual(own(equipClass,"start"),start) and bindingClosure(start,"ISEquipWeaponAction.lua")
            and bindingEqual(own(equip,"character"),actor) and selectedInput(own(equip,"item"),item,live)
            and own(equip,"toolkitBulkPreparation") == true and primary == true
            and own(equip,"primary") == primary and own(equip,"twoHands") == twoHands
            and bindingEqual(own(equip,"isValidStart"),valid) and bindingEqual(own(equip,"start"),begin)
    end
end

local function unloadDecorator(player,entry,item)
    local id,guard,kind = item:getID(),{},entry.kind
    local resolve = selection(player,item,kind)
    local field = kind == "gun" and "gun" or "magazine"
    local state = {resolve=resolve}
    if kind == "magazine" and Toolkit.Settings.actionQueue() then
        local root = player:getInventory()
        if item:getContainer() == root and root:getItemById(id) == item then state.selectedRoot = root end
    end
    local checkEquip
    return function(action)
        if kind == "gun" and action.Type == "ISEquipWeaponAction" and action.item:getID() == id then
            checkEquip = guardEquip(action,resolve,guard,state)
        elseif action.Type == "ISUnloadBulletsFromFirearm" or action.Type == "ISUnloadBulletsFromMagazine" then
            action.toolkitIndependentBulk = true
            -- Check before starting only: MP sends ammo changes before client completion.
            action.isValidStart = function(self)
                local current = resolve(self,self[field],guard.equipping)
                if not current or entry.kind ~= kind or not (current:getCurrentAmmoCount() >= 0) then return false end
                self[field] = current
                local accepted = self:isValid()
                if accepted and self == action and (state.item == current or state.held) then
                    state.admitted = current
                end
                return accepted
            end
            guard[receiptKey] = receiptFor(action,action.isValidStart,player,item,id,entry,guard,checkEquip,state)
            if entry.kind == "gun" then action.toolkitFirearmUnloadGuard = guard
            else action.toolkitMagazineUnloadGuard = guard end
        end
    end
end

-- Carry evidence from one completed native action to its immediate
-- successor. Only an owned magazine unload can extend it without an equip.
local function boundGrip(action,equip,gun)
    local owned,_,state = unloadBinding(action,own(action,"isValidStart"),"gun","gun",
        "toolkitFirearmUnloadGuard",equip,gun)
    if owned and Actions.canFinish(action) then return state end
end

local function onlyGuardCallbacks(action,allowStart)
    for key,value in bindingPairs(action) do
        if bindingType(value) == "function" and key ~= "isValidStart"
            and not (allowStart and key == "start") then return false end
    end
    return true
end

local function boundMagazine(action)
    if action.Type ~= "ISUnloadBulletsFromMagazine" or not action.toolkitMagazineUnloadGuard
        or not action.magazine or not Actions.canFinish(action) or not onlyGuardCallbacks(action,false)
        or not bindingActualMeta or not bindingActualMeta(action,ISUnloadBulletsFromMagazine) then return end
    local owned,_,state = unloadBinding(action,own(action,"isValidStart"),"magazine","magazine",
        "toolkitMagazineUnloadGuard",nil,action.magazine)
    if owned then return state end
end

local function pending(action)
    return not action.action and not action.started and not action._isAddingActions and action.ammoCountStart == nil
        and not action.toolkitNativeTransaction and not action.toolkitQueueLinked
        and not action.toolkitQueueReturn and not action.retriggerLastAction
        and not action.onStartFunc and not action.onCompleteFunc and not action.onCancelFunc
        and not action.onFailFunc and not action.additionalTest and not action.additionalContext
end

local function completedGrip(queue,finished)
    local guard,gun = finished.toolkitFirearmUnloadGuard,finished.gun
    if gun and bindingType(guard) == "table" and guard.equipping == true then
        local previous = guard.preparation
        local prior = boundGrip(finished,previous,gun)
        if prior and prior.admitted == gun and prior.item == gun then
            return {item=gun,twoHands=previous.twoHands,resolve=prior.resolve,
                queue=queue,list=queue.queue,generation=queue.toolkitOperationGeneration}
        end
    else
        local state = boundMagazine(finished)
        local held = state and state.held
        if state then state.held = nil end
        if held and state.admitted == finished.magazine and finished.magazine:getCurrentAmmoCount() == 0
            and held.queue == queue and held.list == queue.queue and held.generation == queue.toolkitOperationGeneration
            and held.resolve(finished,held.item,true) == held.item then return held end
    end
end

-- Don't collapse requests on submission: either can still be cancelled.
-- Native equip rejects an already-held weapon, resetting the queue. Consume
-- only a redundant preparation and let vanilla admit the empty unload.
function Bulk.skipRedundantEquip(queue,finished)
    local list,player = queue.queue,queue.character
    local nextAction,again,native = list[2],list[3],finished.action
    if not nextAction or not again or not player or not pending(nextAction)
        or not (nextAction.toolkitMagazineUnloadGuard or nextAction.toolkitBulkPreparation)
        or queue.current ~= finished or list[1] ~= finished or ISTimedActionQueue.queues[player] ~= queue
        or finished.character ~= player or nextAction.character ~= player
        or not native or not native.getTable or native:getTable() ~= finished
        or not native.hasStalled or native:hasStalled() or not finished.ammoCountStart then return end
    local primary = player:getPrimaryHandItem()
    if not primary then return end
    local held = completedGrip(queue,finished)
    if not held or primary ~= held.item
        or (player:getSecondaryHandItem() == held.item) ~= held.twoHands
        or held.item:getCurrentAmmoCount() ~= 0 then return end
    if nextAction.toolkitMagazineUnloadGuard then
        local magazine = boundMagazine(nextAction)
        if magazine and not magazine.admitted then magazine.held = held end
        return
    end
    local equip,guard = nextAction,again.toolkitFirearmUnloadGuard
    if bindingType(guard) ~= "table" or guard.equipping ~= nil or again.character ~= player or not pending(again)
        or equip.Type ~= "ISEquipWeaponAction" or equip.twoHands ~= held.twoHands or equip.fromHotbar or equip.alwaysTurnOn
        or not bindingClosure(equip.isValid,"ISEquipWeaponAction.lua")
        or not bindingClosure(equip.complete,"ISEquipWeaponAction.lua") then return end
    local nextGrip = boundGrip(again,equip,held.item)
    if not nextGrip or nextGrip.item or nextGrip.admitted or not onlyGuardCallbacks(equip,true) then return end
    nextGrip.item = held.item
    guard.equipping = true
    table.remove(list,2)
end

function Bulk.queueUnload(player, entries)
    if not Toolkit.Settings.bulkUnload() or not player or player:isDead() then return end
    local count, moved = 0, {}
    for _, entry in ipairs(entries) do
        local item = entry.item
        if Actions.safeItem(player,item) and unloadKind(item) == entry.kind then
            local callback = entry.kind == "gun" and ISInventoryPaneContextMenu.onUnloadBulletsFromFirearm
                or ISInventoryPaneContextMenu.onUnloadBulletsFromMagazine
            nativeQueue(player,moved,unloadDecorator(player,entry,item),callback,player,item)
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
