-- The native wreck action owns salvage rolls, torch payment and removal.
-- Restore only preparation earned by that exact paid native action.
local Toolkit = PZSurvivorToolkit
local Proof = require 'PZSurvivorToolkit/SourceProof'
local Wreck = {}
local qualification
local methods = {'new', 'isValid', 'start', 'serverStart', 'update', 'stop', 'perform', 'complete', 'getDuration', 'checkAddItem'}

local function reference(item)
    return {item = item, id = item:getID(), kind = item:getFullType(), source = item:getContainer()}
end

local function same(item, expected)
    return item and item:getID() == expected.id and item:getFullType() == expected.kind
        and (isClient() or item == expected.item)
end

local function rootItem(target, expected)
    local item = target.root:getItemById(expected.id)
    if same(item, expected) and item:getContainer() == target.root then return item end
end

local function torchPredicate(item)
    return item and (item:hasTag(ItemTag.BLOW_TORCH) or item:getType() == 'BlowTorch')
        and item:getCurrentUses() >= 10
end

local function maskPredicate(item)
    return item:hasTag(ItemTag.WELDING_MASK) or item:getType() == 'WeldingMask'
end

local function ordinaryTorch(item)
    return item and item:getFullType() == 'Base.BlowTorch' and getClassSimpleName(item) == 'DrainableComboItem'
        and item:getAttachedSlot() == -1 and not item:isRequiresEquippedBothHands() and not item:isForceDropHeavyItem()
        and not item:canBeActivated() and item:getWorldItem() == nil and not item:getIsCraftingConsumed()
        and not item:hasTag(ItemTag.REPLACE_PRIMARY) and not item:hasTag(ItemTag.WEARABLE)
        and item:isKeepOnDeplete() and math.abs(item:getUseDelta() - 0.1) < 0.000001
end

local function selectedVehicle(target)
    local vehicle, square = target.object, target.square
    return not vehicle:isRemovedFromWorld() and vehicle:getSquare() == square
        and vehicle:getScript() == target.script and vehicle:getScript():getName() == target.scriptName
        and getCell():getGridSquare(square:getX(), square:getY(), square:getZ()) == square
end

local function preparation(action, target)
    local kind = action.Type
    if kind == 'ISWalkToTimedAction' or kind == 'ISPathFindAction'
        or kind == 'ISQueueActionsAction' and Toolkit.ActionQueueOperations.isCommand(action) then return 'ignore' end
    local torch = same(action.item, target.torch)
    local selected = torch and target.torch or same(action.item, target.mask) and target.mask
    if not selected then return end
    if kind == 'ISInventoryTransferAction' then
        if action.srcContainer == selected.source and action.destContainer == target.root then return 'gear' end
    elseif torch and kind == 'ISEquipWeaponAction' and action.primary == true
        and not action.twoHands and not action.fromHotbar and not action.alwaysTurnOn then return 'gear'
    elseif not torch and kind == 'ISWearClothing' then return 'gear' end
end

local function matchesBody(action, target)
    if action.character ~= target.actor or action.vehicle ~= target.object
        or action.item and not same(action.item, target.torch) then return false end
    if not target.body then target.body = action end
    return target.body == action
end

local function funded(action, target, admitting)
    if not matchesBody(action, target) or not selectedVehicle(target) then return end
    local torch, mask = rootItem(target, target.torch), rootItem(target, target.mask)
    -- complete validates the current primary but debits serverStart's item.
    -- Require both to be the selected root item, including Host replicas.
    local pendingStart = admitting and action.item == nil and action.action == nil
    if not ordinaryTorch(torch) or not torchPredicate(torch) or not (pendingStart or same(action.item, target.torch))
        or not same(target.actor:getPrimaryHandItem(), target.torch)
        or not mask or not target.actor:getWornItems():contains(mask) then return end
    return torch
end

local function observeStarted(action, target)
    -- Lifecycle.started runs before native begin allocates the action and
    -- start/serverStart bind self.item. Snapshot the selected primary there;
    -- completion still requires the bound exact item and paid physical result.
    local torch = funded(action, target, true)
    if torch then
        return {uses = torch:getCurrentUses(), amount = torch:getCurrentUsesFloat(), dose = torch:getUseDelta() * 10}
    end
end

local function observeCompleting(action, target, snapshot)
    local torch = funded(action, target)
    snapshot.completing = torch ~= nil and torch:getCurrentUses() == snapshot.uses
        and math.abs(torch:getCurrentUsesFloat() - snapshot.amount) < 0.000001
end

local function observedDebit(action, target, snapshot)
    local torch = rootItem(target, target.torch)
    if not matchesBody(action, target) or not same(action.item, target.torch) or not ordinaryTorch(torch) then return end
    local uses = snapshot.uses - torch:getCurrentUses()
    if uses < 1 or uses > 10 then return end
    local amount = math.max(0, snapshot.amount - uses * (snapshot.dose / 10))
    if math.abs(torch:getCurrentUsesFloat() - amount) < 0.000001 then return uses end
end

local function paidEffects(action, target, snapshot)
    return observedDebit(action, target, snapshot) == 10 and target.object:isRemovedFromWorld() == true
end

local function observeCompleted(action, target, snapshot, succeeded)
    snapshot.paid = succeeded == true and snapshot.completing and paidEffects(action, target, snapshot)
end

local function paid(action, target, snapshot, outcome)
    if not target.binding.current() then return false, true end
    if not isClient() then return snapshot.paid == true, true end
    return outcome == 'completed' and paidEffects(action, target, snapshot), false
end

local function resultVisible(action, target, snapshot)
    -- Each replicated use can invalidate the client before stock Done, as
    -- can vehicle removal. Either can preserve the wait for the real terminal.
    return matchesBody(action, target) and (observedDebit(action, target, snapshot) ~= nil
        or target.object:isRemovedFromWorld() == true)
end

local function qualify(callback)
    if qualification then
        if qualification.callback == callback and qualification.current() then return qualification end
        return
    end
    local scrap, menu, class, world = Toolkit.ActionQueueWorldScrap, ISVehicleMenu, ISRemoveBurntVehicle, ISWorldObjectContextMenu
    if not scrap or not menu or not class or not world or not luautils
        or not Proof.closure(scrap.wreck, 'ActionQueueWorldScrap.lua') then return end
    local walk, approach = luautils.walkAdj, Toolkit.ActionQueueApproach
    local nativeWalk = walk
    if not Proof.closure(walk, 'luautils.lua') then
        if not approach or not Proof.closure(approach.nativeHelper, 'ActionQueueApproach.lua') then return end
        nativeWalk = approach.nativeHelper(luautils, 'walkAdj', walk)
    end
    if not Proof.closure(callback, 'ISVehicleMenu.lua') or type(getFirstLineOfClosure) ~= 'function'
        or getFirstLineOfClosure(callback) ~= 884
        or not Proof.matches('media/lua/client/Vehicles/ISUI/ISVehicleMenu.lua', 3352346051, nil, true)
        or not Proof.matches('media/lua/shared/Vehicles/TimedActions/ISRemoveBurntVehicle.lua', 1374894181, nil, true)
        or not Proof.matches('media/lua/client/ISUI/ISWorldObjectContextMenu.lua', 3294329449, nil, true)
        or not Proof.matches('media/scripts/generated/items/drainable.txt', 1151888892, nil, true)
        or not Proof.closure(world.equip, 'ISWorldObjectContextMenu.lua')
        or not Proof.closure(world.transferIfNeeded, 'ISWorldObjectContextMenu.lua')
        or not Proof.closure(nativeWalk, 'luautils.lua')
        or not Proof.closure(luautils.getCorrectSquareForWall, 'luautils.lua')
        or not Proof.matches('media/lua/shared/luautils.lua', 937393183, nil, true) then return end
    for _, key in ipairs(methods) do
        if not Proof.closure(class[key], 'ISRemoveBurntVehicle.lua') then return end
    end
    local routing = Toolkit.ActionQueueWorld
    local direct = menu.onRemoveBurntVehicle == callback
    if not direct and (not routing or not Proof.closure(routing.nativeWreckCallback, 'ActionQueueWorld.lua')
        or not routing.nativeWreckCallback(callback)) then return end
    local specifications = {
        {owner = _G, keys = {'ISVehicleMenu', 'ISRemoveBurntVehicle', 'ISWorldObjectContextMenu', 'luautils',
            'P4TidyUpMeister', 'getActivatedMods', 'getSpecificPlayer', 'getCell', 'getClassSimpleName', 'getFirstLineOfClosure', 'ItemTag'}},
        -- VVA replaces unrelated menu methods (headlights); those methods do
        -- not participate in this callback and need no restoration exemption.
        {owner = menu, keys = {'onRemoveBurntVehicle'}}, {owner = class, keys = methods},
        {owner = world, keys = {'equip', 'transferIfNeeded'}}, {owner = luautils, keys = {'walkAdj', 'getCorrectSquareForWall'}},
        {owner = Toolkit, keys = {'ActionQueueWorld', 'ActionQueueWorldScrap', 'ActionQueueApproach'}},
        {owner = scrap, keys = {'wreck'}},
    }
    if not direct then specifications[#specifications + 1] = {owner = routing, keys = {'nativeWreckCallback'}} end
    if walk ~= nativeWalk then specifications[#specifications + 1] = {owner = approach, keys = {'nativeHelper'}} end
    local watch = Proof.captureBindings(specifications)
    local function current()
        return watch and watch() and (direct or routing.nativeWreckCallback(callback))
            and (walk == nativeWalk or approach.nativeHelper(luautils, 'walkAdj', walk) == nativeWalk)
    end
    if not current() then return end
    qualification = {callback = callback, class = class, current = current}
    return qualification
end

function Wreck.run(callback, actor, vehicle)
    local scrap = Toolkit.ActionQueueWorldScrap
    if not scrap or not actor or not vehicle or P4TidyUpMeister or getActivatedMods():contains('P4TidyUpMeister')
        or not Toolkit.Settings.automaticRestoration(actor) then return callback(actor, vehicle) end
    local producer = qualify(callback)
    if not producer then return callback(actor, vehicle) end
    local root = actor:getInventory()
    -- Match stock equip's preference for an already qualified primary torch.
    -- A custom tagged selection keeps its complete native fallback behavior.
    local torch = actor:getPrimaryHandItem()
    if not torchPredicate(torch) then torch = root:getFirstEvalRecurse(torchPredicate) end
    local mask = root:getFirstEvalRecurse(maskPredicate)
    local square, script = vehicle:getSquare(), vehicle:getScript()
    if not square or not script or not ordinaryTorch(torch) or not torch:getContainer()
        or not mask or mask:getFullType() ~= 'Base.WeldingMask' or not mask:IsClothing() or not mask:getContainer()
        or actor:isEquippedClothing(torch) then return callback(actor, vehicle) end
    local name = script:getName()
    if not string.match(name, 'Burnt') and not string.match(name, 'Smashed') then return callback(actor, vehicle) end
    local target = {actor = actor, root = root, object = vehicle, square = square, script = script, scriptName = name,
        torch = reference(torch), mask = reference(mask)}
    if not selectedVehicle(target) then return callback(actor, vehicle) end
    local binding = {callback = callback, class = producer.class, body = 'ISRemoveBurntVehicle', methods = methods,
        preparation = preparation, matchesBody = matchesBody, observeStarted = observeStarted,
        observeCompleting = observeCompleting, observeCompleted = observeCompleted, paid = paid,
        resultVisible = resultVisible, current = producer.current}
    return scrap.wreck(callback, actor, target, binding, actor, vehicle)
end

return Wreck
