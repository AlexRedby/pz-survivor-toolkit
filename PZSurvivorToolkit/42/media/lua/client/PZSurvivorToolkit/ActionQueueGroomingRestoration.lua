require 'TimedActions/ISCutHair'
require 'TimedActions/ISDyeHair'

local Toolkit = PZSurvivorToolkit
local Proof = require 'PZSurvivorToolkit/SourceProof'
local Grooming = {}
Toolkit.ActionQueueGroomingRestoration = Grooming

local methods = {'new', 'isValid', 'start', 'update', 'stop', 'perform', 'complete', 'getDuration'}
local haircutSource = 'media/lua/client/XpSystem/ISUI/ISCharacterScreen.lua'
local dyeMenuSource = 'media/lua/client/ISUI/ISInventoryPaneContextMenu.lua'
local haircutBinding, dyeBinding

local function removalSlot(action, target)
    local item = action.item
    local slot = item and target.removed[item]
    if action.character == target.actor and slot and action.maxTimeInit == 50 then return slot end
end

local function preparation(action, target)
    if action.Type == 'ISUnequipAction' and removalSlot(action, target) then return 'worn-removal' end
    if action.Type == 'ISInventoryTransferAction' or action.Type == 'ISEquipWeaponAction'
        or action.Type == 'ISWalkToTimedAction' or action.Type == 'ISWalkToTimedActionF'
        or action.Type == 'ISPathFindAction' or action.Type == 'ISQueueActionsAction' then return 'ignore' end
end

local function selectedDye(target)
    local item = target.root:getItemById(target.dyeId)
    if item and item:getFullType() == target.dyeType and item:getContainer() == target.root
        and (item == target.object or isClient()) then return item end
end

local function matchesBody(action, target)
    if action.character ~= target.actor then return false end
    if target.style then return action.hairStyle == target.style and action.maxTimeInit == target.duration end
    local item = action.hairDye
    return action.beard == target.beard and item and item:getID() == target.dyeId
        and item:getFullType() == target.dyeType and (item == target.object or item == selectedDye(target))
end

local function observeStarted(action, target)
    if not matchesBody(action, target) then return end
    if target.style then return {} end
    local item = selectedDye(target)
    local fluid = item and item:getFluidContainer()
    local amount = fluid and fluid:getAmount()
    local color = amount and amount > 0 and fluid:getColor()
    if color then
        return {amount=amount, red=color:getR(), green=color:getG(), blue=color:getB()}
    end
end

local function observeCompleting(action, target, snapshot)
    if target.style then snapshot.completing = matchesBody(action, target); return end
    local current = observeStarted(action, target)
    snapshot.completing = current and current.amount == snapshot.amount
        and current.red == snapshot.red and current.green == snapshot.green and current.blue == snapshot.blue
end

local function visible(action, target, snapshot)
    if not matchesBody(action, target) then return false end
    local visual = target.actor:getHumanVisual()
    if target.style then return visual:getHairModel() == target.style end
    local item = selectedDye(target)
    local fluid = item and item:getFluidContainer()
    if not fluid or math.abs(fluid:getAmount() - math.max(0, snapshot.amount - .5)) > .00001 then return false end
    local color = target.beard and visual:getBeardColor() or visual:getHairColor()
    -- HumanVisual crosses the wire as byte channels.
    local quantization = isClient() and 2 / 255 or .00001
    return math.abs(color:getRedFloat() - snapshot.red) <= quantization
        and math.abs(color:getGreenFloat() - snapshot.green) <= quantization
        and math.abs(color:getBlueFloat() - snapshot.blue) <= quantization
end

local function observeCompleted(action, target, snapshot, succeeded)
    snapshot.completed = succeeded == true and snapshot.completing and visible(action, target, snapshot)
end

local function paid(action, target, snapshot, outcome)
    if not isClient() then return snapshot.completed == true, true end
    return outcome == 'completed' and visible(action, target, snapshot), false
end

local function bind(owner, method, callback, wrapper, class, body, pin)
    if not class or getmetatable(class) ~= ISBaseTimedAction or class.Type ~= body then return end
    local source = body .. '.lua'
    if not Proof.matches('media/lua/shared/TimedActions/'..source, pin, nil, true) then return end
    for _, name in ipairs(methods) do
        if not Proof.closure(Proof.own(class, name), source) then return end
    end
    local watch = Proof.captureBindings({
        {owner=_G, keys={body, 'ISBaseTimedAction', 'ISUnequipAction', 'ItemBodyLocation'}},
        {owner=owner, keys={method}}, {owner=class, keys=methods},
    })
    if not watch or not watch() then return end
    return {
        callback=callback, body=body, class=class, methods=methods, preparation=preparation, removalSlot=removalSlot,
        matchesBody=matchesBody, observeStarted=observeStarted, observeCompleting=observeCompleting,
        observeCompleted=observeCompleted, paid=paid,
        current=function() return Proof.own(owner, method) == wrapper and watch() end,
    }
end

function Grooming.haircut(producer, actor, style, duration, ...)
    local callback, menu = producer.callback, producer.owner
    local item = actor and actor:getClothingItem_Head()
    local scrap = Toolkit.ActionQueueWorldScrap
    if not item or not scrap or type(style) ~= 'string' or type(duration) ~= 'number'
        or not Toolkit.Settings.automaticRestoration(actor) then
        return callback(actor, style, duration, ...)
    end
    if not haircutBinding and menu == ISCharacterScreen and producer.method == 'onCutHair'
        and Proof.closure(callback, 'ISCharacterScreen.lua') and getFirstLineOfClosure(callback) == 547
        and Proof.matches(haircutSource, 4277275709, nil, true) then
        haircutBinding = bind(menu, producer.method, callback, producer.wrapper, ISCutHair, 'ISCutHair', 1007133567)
    end
    local slot = item:getBodyLocation()
    if not slot or not haircutBinding or haircutBinding.callback ~= callback or not haircutBinding.current() then
        return callback(actor, style, duration, ...)
    end
    local target = {actor=actor, object=actor, root=actor:getInventory(),
        style=style, duration=duration, removed={[item]=slot}}
    return scrap.grooming(callback, actor, target, haircutBinding, actor, style, duration, ...)
end

local function collect(actor, removed, slot)
    local item = slot and actor:getWornItem(slot)
    if not item then return false end
    removed[item] = slot
    return true
end

local function dye(callback, item, actor, beard, ...)
    local scrap = Toolkit.ActionQueueWorldScrap
    if not scrap or not actor or not item or not dyeBinding or not dyeBinding.current()
        or not Toolkit.Settings.automaticRestoration(actor) then return callback(item, actor, beard, ...) end
    local removed, locations = {}, ItemBodyLocation
    local hasRemoval = collect(actor, removed, locations.FULL_HAT)
    if beard then
        hasRemoval = collect(actor, removed, locations.MASK) or hasRemoval
        hasRemoval = collect(actor, removed, locations.MASK_EYES) or hasRemoval
        hasRemoval = collect(actor, removed, locations.MASK_FULL) or hasRemoval
    else
        hasRemoval = collect(actor, removed, locations.HAT) or hasRemoval
    end
    if not hasRemoval then return callback(item, actor, beard, ...) end

    local target = {actor=actor, object=item, root=actor:getInventory(),
        dyeId=item:getID(), dyeType=item:getFullType(), beard=beard, removed=removed}
    return scrap.grooming(callback, actor, target, dyeBinding, item, actor, beard, ...)
end

local function installDye()
    if dyeBinding or P4TidyUpMeister or getActivatedMods():contains('P4TidyUpMeister') then return end
    local menu = ISInventoryPaneContextMenu
    local callback = Proof.own(menu, 'onDyeHair')
    if not Proof.closure(callback, 'ISInventoryPaneContextMenu.lua') then return end
    local line = getFirstLineOfClosure(callback)
    if not (line == 2532 and Proof.matches(dyeMenuSource, 3980587789)
        or line == 2931 and Proof.matches(dyeMenuSource, 1708080922)) then return end
    local wrapper = function(...) return dye(callback, ...) end
    menu.onDyeHair = wrapper
    dyeBinding = bind(menu, 'onDyeHair', callback, wrapper, ISDyeHair, 'ISDyeHair', 1341745692)
    if not dyeBinding then menu.onDyeHair = callback end
end

if Events and Events.OnGameStart then Events.OnGameStart.Add(installDye) end
return Grooming
