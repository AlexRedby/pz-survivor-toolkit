require "PZSurvivorToolkit/BulkActions"
require "PZSurvivorToolkit/PackagedFood"
require "PZSurvivorToolkit/ActionQueue"
require "TimedActions/ISEatFoodAction"
require "TimedActions/ISWearClothing"

local Toolkit = PZSurvivorToolkit
local Actions, Operations = Toolkit.BulkActions, Toolkit.ActionQueueOperations
local Packaged = Toolkit.PackagedFood
local Bulk = {}
Toolkit.BulkFood = Bulk
local Membership = require "PZSurvivorToolkit/ActionQueueMembership"
local InventoryMembership = require "PZSurvivorToolkit/InventoryMembership"
local Settlement = require "PZSurvivorToolkit/ActionQueueSettlement"
local Lifecycle = require "PZSurvivorToolkit/ActionQueueLifecycle"
local commands, meals, cleanup, removals, openings, waits = {}, {}, {}, {}, {}, {}
local registries = {commands, meals, cleanup, removals, openings, waits}
local maskEffects = {}
local function portion(value) return value == 1 or value == 0.5 or value == 0.25 end
local pollMaskEffects

function Bulk.prune()
    if pollMaskEffects then pollMaskEffects() end
    local queued = Membership.find(registries)
    for _, registry in ipairs(registries) do
        for action in pairs(registry) do if not queued[action] then registry[action] = nil end end
    end
end
Events.OnTick.Add(Bulk.prune)
if Events.OnMainMenuEnter then Events.OnMainMenuEnter.Add(function()
    for _, registry in ipairs(registries) do for action in pairs(registry) do registry[action] = nil end end
    for action in pairs(maskEffects) do maskEffects[action] = nil end
end) end

local function edible(item)
    if not item or item:getCategory() ~= "Food" or item:isFavorite() then return false end
    local script, custom, required = item:getScriptItem(), item:getCustomMenuOption(), item:getRequireInHandOrInventory()
    -- Unverified opening recipes, smoking and tool-dependent foods keep their native commands.
    return ((Packaged and Packaged.recipe(item)) or (item:getHungChange() < 0 and not script:isCantEat() and not script:getOpeningRecipe()))
        and (not custom or custom == "" or custom == getText("ContextMenu_Eat"))
        and (not required or required:isEmpty())
end

local function available(player, item, containers, membership)
    local source = item and item:getContainer()
    if not source then return false end
    if membership then
        return (source == membership.inventory or InventoryMembership.containsContainer(membership, containers, source))
            and InventoryMembership.containsId(membership, source, item:getID())
    end
    -- Dispatch resolves membership and reachability live, after the queued wait.
    return source:getItemById(item:getID()) ~= nil
        and (source == player:getInventory() or containers:contains(source))
end

function Bulk.isCommand(action)
    local entry = commands[action]
    return entry ~= nil and Operations.isCommand(action) and action.item == entry.item
        and action.item:getID() == entry.id
end

function Bulk.isEat(action)
    local entry = meals[action]
    return entry ~= nil and action.Type == "ISEatFoodAction" and action.item
        and action.item:getID() == entry.id and action.percentage == entry.percentage
end

local function sameInputs(action, expected)
    if type(action.manualInputs) ~= "table" then return false end
    local seen = {}
    for index, items in pairs(action.manualInputs) do
        local ids = expected[index]
        if not ids or items:size() ~= #ids then return false end
        for i = 1, #ids do if items:get(i - 1):getID() ~= ids[i] then return false end end
        seen[index] = true
    end
    for index in pairs(expected) do if not seen[index] then return false end end
    return true
end

function Bulk.isOpening(action)
    local entry = openings[action]
    return entry ~= nil and Toolkit.ActionQueueCraft.supports(action) and action.character == entry.player
        and action.craftRecipe == entry.recipe and action.eatPercentage == 0
        and Packaged.supports(entry.recipe) and sameInputs(action, entry.inputs)
end

function Bulk.openingResources(action)
    local entry = openings[action]
    if not Bulk.isOpening(action) then return end
    -- Manual inputs bind every tool and can; their native scripts still determine break/use effects.
    for _, items in pairs(action.manualInputs) do
        for i = 0, items:size() - 1 do
            local script = items:get(i):getScriptItem()
            if script:isItemType(ItemType.CONTAINER) or script:getReplaceOnUse()
                or script:getReplaceOnDeplete() or script:getOnBreak() then return end
        end
    end
    return {dynamicInputs = {}, outputTypes = {[entry.outputType] = true}, equipment = action.character}
end

local function openingValid(entry)
    return Toolkit.Settings.actionQueue() and not entry.player:isDead()
        and ISTimedActionQueue.queues[entry.player] == entry.queue
        and (entry.queue.toolkitOperationGeneration or 0) == entry.generation
        and not entry.command.toolkitQueueOperation.toolkitCancelled
        and waits[entry.wait] == entry and entry.queue:indexOf(entry.wait) ~= -1
end

local function openingReady(player, entry)
    if not openingValid(entry) or entry.failed then return true end
    entry.deadline = entry.deadline or getTimestampMs() + 30000
    if entry.outputId and player:getInventory():getItemById(entry.outputId) then return true end
    return not isClient() or getTimestampMs() >= entry.deadline
end

function Bulk.isOpeningWait(action)
    local entry = waits[action]
    return entry ~= nil and Operations.isCommand(action) and action.character == entry.player
        and action.toolkitQueueCommand.ready == openingReady
end

local function eatOpened(player, entry)
    local item = entry.outputId and player:getInventory():getItemById(entry.outputId)
    if not openingValid(entry) or not item or item:getFullType() ~= entry.outputType or not edible(item)
        or player:getMoodles():getMoodleLevel(MoodleType.FOOD_EATEN) >= 3 then
        Toolkit.ActionQueueBatch.discard(entry.command)
        return
    end
    local action = ISEatFoodAction:new(player, item, entry.percentage)
    meals[action] = {id = item:getID(), percentage = entry.percentage}
    ISTimedActionQueue.add(action)
end

if Packaged then
    Packaged.onOpened = function(player, args)
        for _, entry in pairs(waits) do
            if entry.player == player and not entry.outputId and openingValid(entry)
                and args.sourceID == entry.id and args.recipe == entry.recipe:getName()
                and args.outputType == entry.outputType and type(args.outputID) == "number"
                and args.outputID ~= entry.id then entry.outputId = args.outputID; return end
        end
    end
    Events.OnServerCommand.Add(function(module, command, args)
        if module ~= "PZSurvivorToolkitFood" or command ~= "Opened" or type(args) ~= "table" then return end
        local player = getPlayerByOnlineID(args.onlineID)
        if player and getSpecificPlayer(player:getPlayerNum()) == player then Packaged.onOpened(player, args) end
    end)
end

local function captureOpening(action, entry)
    if action.Type ~= "ISHandcraftAction" or action.character ~= entry.player
        or action.craftRecipe ~= entry.recipe or action.eatPercentage ~= 0
        or not Toolkit.ActionQueueCraft.supports(action) or type(action.manualInputs) ~= "table" then return false end
    local source, inputs = 0, {}
    for index, items in pairs(action.manualInputs) do
        inputs[index] = {}
        for i = 0, items:size() - 1 do
            local id = items:get(i):getID()
            inputs[index][#inputs[index] + 1] = id
            if id == entry.id then source = source + 1 end
        end
    end
    if source ~= 1 then return false end
    local logic = action.onCompleteTarget
    local output = logic and entry.recipe:getOutputs():get(0):getItem(logic:getRecipeData())
    if not output then return false end
    entry.inputs, entry.outputType = inputs, output:getFullName()
    action.item = entry.item
    entry.queue = ISTimedActionQueue.getTimedActionQueue(entry.player)
    entry.generation = entry.queue.toolkitOperationGeneration or 0
    local wait = Operations.command(entry.player, eatOpened, entry, {ready = openingReady, fields = {item = entry.item}})
    entry.wait, openings[action], waits[wait] = wait, entry, entry
    return true
end

function Bulk.isCleanup(action)
    local entry = cleanup[action]
    return entry ~= nil and action.Type == "ISWearClothing" and action.character == entry.player
        and action.item and action.item:getID() == entry.maskId
end

function Bulk.isMaskRemoval(action)
    local entry = removals[action]
    return entry ~= nil and action.Type == "ISUnequipAction"
        and action.character == entry.player and action.item and action.item:getID() == entry.maskId
end

local function sameMask(item, record)
    return item and item:getID() == record.maskId and item:getFullType() == record.maskType
end

local function maskSource(action, record)
    local policy, carts = Toolkit.ActionQueuePolicy, Toolkit.ActionQueueCarts
    return action == record.action and getmetatable(action) == record.class and record.class == ISUnequipAction
        and action.Type == 'ISUnequipAction' and action.character == record.player
        and action.toolkitQueueOperation == record.token and sameMask(action.item, record)
        and action.item:IsClothing() and not action.fromHotbar and not action.reason
        and not isForceDropHeavyItem(action.item) and not record.player:isDead()
        and ISTimedActionQueue.queues[record.player] == record.queue
        and (record.queue.toolkitOperationGeneration or 0) == record.generation
        and ((policy and policy.matchesNative and policy.matchesNative(action))
            or (carts and carts.isNonCartUnequip and carts.isNonCartUnequip(action)))
end

local function maskRemoved(record)
    if not record.beforeWorn or not maskSource(record.action, record) then return false end
    local player = record.player
    local item = player:getInventory():getItemById(record.maskId)
    return sameMask(item, record) and item:getContainer() == player:getInventory()
        and not sameMask(player:getWornItem(record.location), record)
        and not sameMask(player:getPrimaryHandItem(), record)
        and not sameMask(player:getSecondaryHandItem(), record)
end

function Bulk.maskStarted(action)
    local record = maskEffects[action]
    if not record or record.started or not maskSource(action, record) then return false end
    record.started, record.location = true, action.item:getBodyLocation()
    record.beforeWorn = record.location ~= nil and sameMask(record.player:getWornItem(record.location), record)
    return record.beforeWorn == true
end

function Bulk.maskBegin(action, phase)
    local record = maskEffects[action]
    if not record or phase ~= 'perform' or not record.beforeWorn or not maskSource(action, record) then return false end
    if isClient() and (action.toolkitNativeTransaction == nil or action.toolkitNativeKind ~= 'ISUnequipAction') then return false end
    -- Enqueue only reserves ownership. Native allocation/transaction binding must
    -- precede this capture, and replication may already have removed the mask.
    if not record.proof then
        record.proof = Settlement.captureEffect(action)
        Settlement.bindEffect(record.handle, record.proof)
    end
    return true
end

pollMaskEffects = function()
    for action, record in pairs(maskEffects) do
        if record.failed or not maskSource(action, record)
            or not record.finished and record.queue:indexOf(action) == -1 then maskEffects[action] = nil
        elseif record.finished and record.proof then
            local observed = maskRemoved(record)
            local state = Settlement.effectState(record.proof, observed)
            if state == 'completed' then
                if Settlement.earn(record.handle, record.proof, observed) then record.earned = true end
                maskEffects[action] = nil
            elseif state ~= 'waiting' then maskEffects[action] = nil end
        end
    end
end

function Bulk.maskFinish(action, phase, succeeded)
    local record = maskEffects[action]
    if not record or (phase ~= 'complete' and not (isClient() and phase == 'perform')) then return end
    if not succeeded then record.failed = true else record.finished = true end
    pollMaskEffects()
end

-- Cancellation may keep only the wear action that the original meal queued.
-- The removal receipt proves what happened, not that the slot is still free.
local function retainMask(action, current, queue)
    local entry = cleanup[action]
    local record = entry and entry.maskEffect
    if not record or record.queue ~= queue or action.toolkitQueueOperation ~= record.token
        or not record.earned or not Settlement.earned(record.handle)
        or current.toolkitQueueOperation ~= record.token or record.player:isDead()
        or not Bulk.isCleanup(action) or not sameMask(action.item, record)
        or action.action or action.started or action.onStartFunc or action.onCompleteFunc
        or action.onCancelFunc or action.retriggerLastAction then return false end

    local player, location = record.player, record.location
    local inventory = player:getInventory()
    local item = inventory:getItemById(record.maskId)
    if not sameMask(item, record) or item:getContainer() ~= inventory
        or not isClient() and (item ~= record.item or action.item ~= item)
        or item:isBroken() or item:getBodyLocation() ~= location
        or player:getWornItem(location) or ISInventoryPaneContextMenu.getEatingMask(player, false)
        or sameMask(player:getPrimaryHandItem(), record) or sameMask(player:getSecondaryHandItem(), record)
        or not Toolkit.ActionQueueClothing.clothingWornState(action, location) then return false end

    -- A new choice can already be queued behind the interrupted meal.
    local group = player:getBodyLocationGroup()
    for _, pending in ipairs(queue.queue) do
        if pending.toolkitQueueOperation ~= record.token and pending.Type == 'ISWearClothing' then
            local other = pending.item
            local slot = other and other:getBodyLocation()
            if not slot or slot == location or not group:getLocation(slot)
                or group:isExclusive(location, slot) ~= false then return false end
        end
    end
    return true
end

local function installMaskObserver()
    Lifecycle = Lifecycle or Toolkit.ActionQueueLifecycle
    if Lifecycle and Lifecycle.registerObserver then
        Lifecycle.registerObserver('bulk-food-mask', {
            started = Bulk.maskStarted, begin = Bulk.maskBegin, finish = Bulk.maskFinish,
        })
    end
end
installMaskObserver()
Events.OnGameStart.Add(installMaskObserver)

local function installCleanupContract()
    if not Toolkit.ActionQueuePolicy then return end
    Toolkit.ActionQueuePolicy.registerNative("ISWearClothing", function(action)
        if not Bulk.isCleanup(action) then return end
        return {items = {[action.item:getID()] = true}, itemTypes = {[action.item:getFullType()] = true},
            targets = {}, hands = action.character, preparationFinish = true, cancelWaiting = true,
            cancelOperation = not Settlement.isCleanup(action), interrupt = "finish-step"}
    end, nil, Bulk.isCleanup)
end
installCleanupContract()
Events.OnGameStart.Add(installCleanupContract)

function Bulk.missing(action)
    if Bulk.isOpening(action) then
        local entry, inventory = openings[action], action.character:getInventory()
        for _, ids in pairs(entry.inputs) do
            for _, id in ipairs(ids) do
                if not inventory:containsID(id) then entry.failed = true; return true end
            end
        end
        if action.logic and not action.logic:canPerformCurrentRecipe() then entry.failed = true; return true end
        return false
    end
    if not (Bulk.isEat(action) or Bulk.isCleanup(action)) or not Toolkit.ActionQueuePolicy.inspect(action) then return false end
    local inventory = action.character:getInventory()
    if isClient() then return not inventory:containsID(action.item:getID()) end
    return not inventory:contains(action.item)
end

function Bulk.skipUnavailable(queue)
    local action = queue.queue[2]
    -- Preparation may outlive the item or change satiety; preserve its native cleanup actions.
    while action and not action.action and (Bulk.isEat(action) or Bulk.isCleanup(action) or Bulk.isOpening(action)) and Toolkit.ActionQueuePolicy.inspect(action)
        and ((Bulk.isOpening(action) and Bulk.missing(action))
            or (Bulk.isEat(action) and (Bulk.missing(action) or action.character:getMoodles():getMoodleLevel(MoodleType.FOOD_EATEN) >= 3))
            or (Bulk.isCleanup(action) and (Bulk.missing(action) or action.item:isBroken()))) do
        table.remove(queue.queue, 2)
        action:forceCancel()
        if Bulk.isEat(action) then Toolkit.ActionQueueBatch.discard(action) end
        if Bulk.isOpening(action) then
            Toolkit.ActionQueueCraft.cancelWaiting(action)
            Toolkit.ActionQueueBatch.discard(openings[action].command)
        end
        action = queue.queue[2]
    end
end

local function reserved(player)
    local used = {}
    local queue = ISTimedActionQueue.queues[player]
    for _, action in ipairs(queue and queue.queue or {}) do
        if action.item and (action.Type == "ISEatFoodAction" or Bulk.isCommand(action) or Bulk.isOpeningWait(action)) then
            used[action.item:getID()] = true
        end
        if Bulk.isOpening(action) then used[openings[action].id] = true end
    end
    return used
end

local function entries(player, selected, limit)
    local result, used = {}, reserved(player)
    local containers = ISInventoryPaneContextMenu.getContainers(player)
    local membership = {inventory = player:getInventory()}
    for _, item in ipairs(selected) do
        if not used[item:getID()] and edible(item) and available(player, item, containers, membership) then
            result[#result + 1] = item
            if limit and #result >= limit then break end
        end
    end
    return result
end

function Bulk.entries(player, rows)
    return entries(player, Actions.selectedItems(rows))
end

local function dispatch(player, entry)
    local item = player:getInventory():getItemById(entry.id) or entry.source:getItemById(entry.id)
    local container = item and item:getContainer()
    if player:isDead() or not edible(item)
        or (entry.recipe and Packaged.recipe(item) ~= entry.recipe)
        or (container ~= entry.source and container ~= player:getInventory())
        or not available(player, item, ISInventoryPaneContextMenu.getContainers(player))
        or player:getMoodles():getMoodleLevel(MoodleType.FOOD_EATEN) >= 3 then
        Toolkit.ActionQueueBatch.discard(entry.command)
        return
    end
    local add, candidates = ISTimedActionQueue.add, {}
    ISTimedActionQueue.add = function(action)
        if entry.recipe and action.character == player and action.Type == "ISHandcraftAction"
            and action.craftRecipe == entry.recipe then
            candidates[#candidates + 1] = action
        end
        if action.character == player and action.Type == "ISEatFoodAction"
            and action.item == item and action.percentage == entry.percentage then meals[action] = entry end
        if action.character == player and action.Type == "ISUnequipAction" then
            entry.unequip, entry.maskId = action, action.item:getID()
            removals[action] = {player = player, maskId = entry.maskId}
        elseif action.character == player and action.Type == "ISWearClothing" and entry.unequip
            and action.item == entry.unequip.item then cleanup[action] = entry end
        if action.character == player and action.Type == "ISInventoryTransferAction"
            and not action.toolkitTransferGuard and not action.onCompleteFunc then Actions.guardTransfer(action) end
        local result = add(action)
        if action.character == player and action == entry.unequip and action.item then
            local handle = Settlement.track(action, 'prepare')
            if handle then
                local queue = ISTimedActionQueue.getTimedActionQueue(player)
                local record = {action = action, class = ISUnequipAction, player = player, queue = queue,
                    generation = queue.toolkitOperationGeneration or 0, token = action.toolkitQueueOperation,
                    item = action.item, maskId = entry.maskId, maskType = action.item:getFullType(), handle = handle}
                entry.maskEffect = record
                maskEffects[action] = record
            end
        elseif cleanup[action] == entry and entry.maskEffect then
            Settlement.cleanup(action, entry.maskEffect.handle, retainMask)
        end
        return result
    end
    -- Keep the game's mask, utensil, transfer and return handling, including mod integrations.
    local ok, err = pcall(ISInventoryPaneContextMenu.eatItem, item, entry.percentage, player:getPlayerNum(), entry.recipe, entry.recipe and 0)
    ISTimedActionQueue.add = add
    if not ok then error(err, 0) end
    -- OnNewCraft attaches its logic callback only after HandcraftStart has enqueued the action.
    if entry.recipe then
        local action = #candidates == 1 and candidates[1]
        if action and captureOpening(action, entry) then
            action.toolkitBatchUnit = nil
            add(entry.wait)
            local queue = entry.queue
            table.remove(queue.queue, queue:indexOf(entry.wait))
            table.insert(queue.queue, queue:indexOf(action) + 1, entry.wait)
        else
            for _, candidate in ipairs(candidates) do candidate.eatPercentage = entry.percentage * 100 end
            Toolkit.ActionQueueBatch.discard(entry.command)
        end
    end
end

-- Prepared selections stay private to one synchronous callback. Later clicks
-- enter through the public collectors; native dispatch/start validation stays live.
local function enqueue(player, items, percentage)
    return Operations.run(function()
        for _, item in ipairs(items) do
            local entry = {item = item, id = item:getID(), source = item:getContainer(), player = player, percentage = percentage}
            entry.recipe = Packaged and Packaged.recipe(item)
            local command = Operations.command(player, dispatch, entry, {fields = {item = item}})
            entry.command, commands[command] = command, entry
            ISTimedActionQueue.add(command)
        end
        return #items
    end)
end

function Bulk.queue(player, selected, percentage)
    percentage = percentage or 1
    if not portion(percentage) then return 0 end
    if not Toolkit.Settings.actionQueue() or not player or player:isDead() then return 0 end
    return enqueue(player, Bulk.entries(player, selected), percentage)
end

function Bulk.queueOne(rows, percentage, playerIndex, openingRecipe, eatPercentage)
    if not Toolkit.Settings.actionQueue() or not portion(percentage)
        or (openingRecipe and not (Packaged and Packaged.supports(openingRecipe))) then
        return ISInventoryPaneContextMenu.onEatItems(rows, percentage, playerIndex, openingRecipe, eatPercentage)
    end
    local player = getSpecificPlayer(playerIndex)
    if not player or player:isDead() then return 0 end
    local selected = entries(player, Actions.selectedItems(rows), 1)
    return selected[1] and enqueue(player, {selected[1]}, percentage) or 0
end

local function eatMenu(context)
    for _, option in ipairs(context.options) do
        if option.toolkitBulkFood then return context, option end
        if option.onSelect == ISInventoryPaneContextMenu.onEatItems
            and option.param1 == 1 and (not option.param3 or (Packaged and Packaged.supports(option.param3)))
            and not option.ES_EatSmart then return context, option end
        local submenu = context:getSubMenu(option.subOption)
        if submenu then
            local menu, found = eatMenu(submenu)
            if found then return menu, found end
        end
    end
end

local function fillMenu(playerIndex, context, rows)
    if not Toolkit.Settings.actionQueue() then return end
    local player = getSpecificPlayer(playerIndex)
    if not player or player:isDead() then return end
    local menu, option = eatMenu(context)
    if not option or option.toolkitBulkFood then return end
    local items = Actions.selectedItems(rows)
    if not edible(items[1]) then return end
    local selected = entries(player, items)
    local labels = {[1] = "eat_selected", [0.5] = "eat_selected_half", [0.25] = "eat_selected_quarter"}
    local count = #menu.options
    for i = 1, count do
        local native = menu.options[i]
        local percentage = native.param1
        -- Eat Smart computes its own first-item portion; its public callback remains untouched.
        if native.onSelect == ISInventoryPaneContextMenu.onEatItems and portion(percentage)
            and (not native.param3 or (Packaged and Packaged.supports(native.param3))) and not native.ES_EatSmart then
            native.toolkitBulkFood, native.toolkitOriginalOnSelect = true, native.onSelect
            native.onSelect = Bulk.queueOne
            if #selected == 0 then native.notAvailable = true end
            if #selected >= 2 then
                local bulk = menu:addOption(getText("UI_PZSurvivorToolkit_" .. labels[percentage], #selected), player, Bulk.queue, selected, percentage)
                bulk.itemForTexture = selected[1]
                bulk.toolTip = ISInventoryPaneContextMenu.addToolTip()
                bulk.toolTip.description = getText("UI_PZSurvivorToolkit_eat_selected_tooltip")
            end
        end
    end
end

-- Let mods that find the native Eat callback populate their menus first.
local menuRegistered = false
Events.OnGameStart.Add(function()
    if menuRegistered then return end
    Events.OnFillInventoryObjectContextMenu.Add(fillMenu)
    menuRegistered = true
end)

return Bulk
