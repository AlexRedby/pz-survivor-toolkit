local Toolkit = PZSurvivorToolkit
local Proof = require 'PZSurvivorToolkit/SourceProof'
local Corpse = {}
local installed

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

local function preparation(action, target)
    if action.Type == 'ISWalkToTimedAction' or action.Type == 'ISPathFindAction'
        or action.Type == 'ISQueueActionsAction' and Toolkit.ActionQueueOperations.isCommand(action) then
        return 'ignore'
    end
    local primary = same(action.item, target.starter)
    local selected = primary and target.starter or same(action.item, target.can) and target.can
    if not selected then return end
    if action.Type == 'ISInventoryTransferAction' then
        if action.srcContainer == selected.source and action.destContainer == target.root then return 'gear' end
    elseif action.Type == 'ISEquipWeaponAction' and action.primary == (selected == target.starter)
        and not action.twoHands and not action.fromHotbar and not action.alwaysTurnOn then
        return 'gear'
    end
end

local function loadedSquare(square)
    return getCell():getGridSquare(square:getX(), square:getY(), square:getZ()) == square
end

local function selectedCorpse(target)
    return loadedSquare(target.square) and target.object:getSquare() == target.square
        and target.object:getStaticMovingObjectIndex() >= 0
        and target.square:getStaticMovingObjects():contains(target.object)
end

local function fireAt(square)
    if not square:has(IsoFlagType.burning) then return end
    local objects = square:getObjects()
    for i = 0, objects:size() - 1 do
        local object = objects:get(i)
        if instanceof(object, 'IsoFire') and object:getSquare() == square then return object end
    end
end

local function matchesBody(action, target)
    return action.character == target.actor and action.corpse == target.object
        and same(action.lighter, target.starter) and same(action.petrol, target.can)
end

local function funded(action, target)
    if not matchesBody(action, target) or not selectedCorpse(target) then return end
    local starter, can = rootItem(target, target.starter), rootItem(target, target.can)
    if not starter or starter:getReplaceOnDeplete() or not can or target.actor:getPrimaryHandItem() ~= starter
        or target.actor:getSecondaryHandItem() ~= can then return end
    local fluid, dose = can:getFluidContainer(), ZomboidGlobals.BurnCorpsePetrolAmount
    if fluid and fluid:contains(Fluid.Petrol) and type(dose) == 'number' and dose > 0
        and fluid:getAmount() >= dose and starter:getCurrentUses() > 0 then
        return fluid, dose, starter:getCurrentUses(), starter:isDisappearOnUse() and not starter:isKeepOnDeplete()
    end
end

local function observeStarted(action, target)
    local fluid, dose, uses, disappears = funded(action, target)
    if fluid then return {amount = fluid:getAmount(), dose = dose, uses = uses, disappears = disappears} end
end

local function observeCompleting(action, target, snapshot)
    local fluid, dose, uses, disappears = funded(action, target)
    snapshot.completing = fluid and dose == snapshot.dose and uses == snapshot.uses and disappears == snapshot.disappears
        and fluid:getAmount() == snapshot.amount and not target.square:has(IsoFlagType.burning)
end

local function paidEffects(action, target, snapshot)
    if not matchesBody(action, target) or not loadedSquare(target.square)
        or not isClient() and not fireAt(target.square) then return false end
    local can = rootItem(target, target.can)
    local fluid = can and can:getFluidContainer()
    local after = fluid and fluid:getAmount()
    if not after or after >= snapshot.amount or math.abs(after - (snapshot.amount - snapshot.dose)) > 0.00001
        or after > 0 and not fluid:contains(Fluid.Petrol) then return false end

    local expectedUses = snapshot.uses - 1
    if expectedUses == 0 and snapshot.disappears then
        if target.root:getItemWithIDRecursiv(target.starter.id)
            or same(target.actor:getPrimaryHandItem(), target.starter) then return false end
        snapshot.spent = target.starter
    else
        local starter = rootItem(target, target.starter)
        if not starter or starter:getCurrentUses() ~= expectedUses then return false end
    end
    return true
end

local function observeCompleted(action, target, snapshot, succeeded)
    snapshot.paid = succeeded == true and snapshot.completing and paidEffects(action, target, snapshot)
end

local function paid(action, target, snapshot, outcome, receipt)
    if not isClient() then return snapshot.paid == true, true end
    if outcome ~= 'completed' then return false, false end
    if Toolkit.ActionQueueAcknowledgements.petrolOutcome(action, receipt) ~= 'completed' then return false, true end
    return paidEffects(action, target, snapshot), false
end

local function petrol(item)
    local fluid = item:getFluidContainer()
    return fluid and fluid:contains(Fluid.Petrol) and fluid:getAmount() >= 0.099
end

function Corpse.install()
    if installed then return true end
    local menu, class = ISWorldObjectContextMenu, ISBurnCorpseAction
    if not menu or not class or P4TidyUpMeister or getActivatedMods():contains('P4TidyUpMeister')
        or not Toolkit.ActionQueueRestoration.prepareOwnHandIntent() then return end
    local callback = Proof.own(menu, 'onBurnCorpse')
    if not Proof.closure(callback, 'ISWorldObjectContextMenu.lua')
        or not Proof.closure(menu.equip, 'ISWorldObjectContextMenu.lua')
        or not Proof.closure(menu.transferIfNeeded, 'ISWorldObjectContextMenu.lua')
        or not Proof.matches('media/lua/client/ISUI/ISWorldObjectContextMenu.lua', 3294329449, nil, true)
        or not Proof.matches('media/lua/shared/TimedActions/ISBurnCorpseAction.lua', 1196404013, nil, true) then return end
    local methods = {'new', 'isValid', 'start', 'update', 'stop', 'perform', 'complete', 'getDuration'}
    for _, name in ipairs(methods) do
        if not Proof.closure(class[name], 'ISBurnCorpseAction.lua') then return end
    end
    local binding = {
        callback = callback, class = class, body = 'ISBurnCorpseAction', methods = methods,
        preparation = preparation, matchesBody = matchesBody, observeStarted = observeStarted,
        observeCompleting = observeCompleting, observeCompleted = observeCompleted, paid = paid,
    }
    local watch
    local function wrapper(objects, player, corpse)
        local actor, restoration = getSpecificPlayer(player), Toolkit.ActionQueueWorldScrap
        if not actor or not restoration or not corpse or not instanceof(corpse, 'IsoDeadBody')
            or not binding.current() or not Toolkit.Settings.automaticRestoration(actor) then
            return callback(objects, player, corpse)
        end
        local square, root = corpse:getSquare(), actor:getInventory()
        -- Match the source-checked menu's recursive selection and slot priority.
        -- The shared observer still requires both exact inputs on the real body.
        local starter = root:getFirstTagRecurse(ItemTag.START_FIRE)
            or root:getFirstTypeRecurse('Lighter') or root:getFirstTypeRecurse('Matches')
        local secondary = actor:getSecondaryHandItem()
        local can = secondary and petrol(secondary) and secondary or root:getFirstEvalRecurse(petrol)
        if not square or not starter or not instanceof(starter, 'DrainableComboItem')
            or starter:getReplaceOnDeplete()
            or not can or not starter:getContainer() or not can:getContainer() then
            return callback(objects, player, corpse)
        end
        local target = {actor = actor, root = root, object = corpse, square = square,
            starter = reference(starter), can = reference(can)}
        if not selectedCorpse(target) or square:has(IsoFlagType.burning) then return callback(objects, player, corpse) end
        return restoration.corpseBurn(callback, actor, target, binding, objects, player, corpse)
    end
    menu.onBurnCorpse = wrapper
    watch = Proof.captureBindings({
        {owner = _G, keys = {'ISBurnCorpseAction', 'ISWorldObjectContextMenu', 'P4TidyUpMeister', 'getCell', 'ZomboidGlobals'}},
        {owner = menu, keys = {'onBurnCorpse', 'equip', 'transferIfNeeded'}},
        {owner = class, keys = methods},
    })
    if not watch then menu.onBurnCorpse = callback; return end
    binding.current = function() return menu.onBurnCorpse == wrapper and watch() end
    installed = true
    return true
end

return Corpse
