local Toolkit = PZSurvivorToolkit
local Operations = Toolkit.ActionQueueOperations
local Definitions = Toolkit.ActionQueueDefinitions
local Proof = require "PZSurvivorToolkit/SourceProof"

local Neat = {}
local panelName = "NC_CraftActionPanel"
local panelSource = panelName .. ".lua"
local transferSource = "NC_VanillaInputTransfer.lua"
local pendingType = "NC_InputTransferWait"
local mod = "Neat_Crafting"
local checksums = {
    NC_CraftActionPanel = 1329549922, NC_VanillaInputTransfer = 1623575564,
    NC_BatchInputSelection = 3526739166, NC_ExtendedCraftCount = 154902424,
    NC_InputUseFilter = 2667664749, NC_RecipeAtHandBenefit = 1292584508,
    NC_OutputDestination = 61980807, NC_BatchGameSpeed = 2798358632, NC_ReturnToPlace = 1726696580,
}
local actionKey = {}
local panelClass, panelMethods, scopeIsCurrent
local nativeForceCancel = ISBaseTimedAction.forceCancel

local function capturePanelMethods(panel)
    local methods = {}
    -- Quartermaster wraps rendering and the button dispatcher. Admission
    -- starts inside startHandcraft, where these native callbacks own the work.
    for _, name in ipairs({"startHandcraft", "isBatchCraftQueued", "queueNextProgressiveCraft",
        "onNCInputTransfersReady", "registerAndQueueCraftAction", "finishProgressiveCraftBatchEarly",
        "onHandcraftActionStart", "onHandcraftActionComplete", "onHandcraftActionCancelled",
        "onNCInputTransferCancelled", "refreshAfterCraftBatch", "updateCraftAction"}) do
        methods[name] = panel[name]
    end
    return methods
end

local function panelIsCurrent(panel)
    if not scopeIsCurrent() or getmetatable(panel) ~= panelClass then return false end
    for name, method in pairs(panelMethods) do
        if panelClass[name] ~= method or panel[name] ~= method then return false end
    end
    return true
end

local function currentBatch(batch)
    return not batch.aborted and batch.panel.progressiveCraftBatch == batch.state
        and ISTimedActionQueue.queues[batch.actor] == batch.queue and batch.queue.queue == batch.list
end

local function abort(batch)
    if not currentBatch(batch) or not panelIsCurrent(batch.panel) then return end
    batch.aborted = true
    batch.panel:onNCInputTransferCancelled()
end

local function actionRecord(action)
    local record = rawget(action, actionKey)
    if record and record.action == action then return record end
end

local function waitArgsMatch(args, panel)
    if type(args) ~= "table" or args[1] ~= panel then return false end
    for key in pairs(args) do if key ~= 1 then return false end end
    return true
end

local enroll
local function wrapWait(action, record)
    local batch = record.batch
    local perform, stop, continuation = action.perform, action.stop, action.onCompleteFunc
    action.forceCancel = function(self)
        nativeForceCancel(self)
        if self == action then abort(batch) end
    end
    action.stop = function(self, ...)
        local result = stop(self, ...)
        if self == action then abort(batch) end
        return result
    end
    action.onCompleteFunc = function(panel, ...)
        if record.continued or panel ~= batch.panel or not currentBatch(batch)
            or batch.queue.current ~= action or batch.queue.queue[1] ~= action then return end
        record.continued = true
        local request = batch.queue.toolkitGroupCancel
        if request and request.action == action then abort(batch); return end
        return continuation(panel, ...)
    end
    action.perform = function(self, ...)
        if self ~= action or not currentBatch(batch) or not Toolkit.Settings.actionQueue()
            or batch.token.toolkitCancelled or not panelIsCurrent(batch.panel) then return perform(self, ...) end
        return Operations.performNativeContinuation(self, function(member, ...)
            if batch.queue.current ~= member or batch.list[1] ~= member then return end
            member:beginAddingActions()
            local ok, result = pcall(Operations.runWith, batch.token, perform, member, ...)
            local added = member._numAddedActions
            member:endAddingActions()
            if not ok then error(result, 0) end
            if currentBatch(batch) then enroll(batch, 2, 1 + added) end
            return result
        end, ...)
    end
end

local function enrollAction(batch, action)
    local kind = action.Type
    if kind == "ISInventoryTransferAction" then
        local item = action.item
        if getmetatable(action) ~= ISInventoryTransferAction or not item or not batch.resources.items[item:getID()]
            or action.destContainer ~= batch.root or not Proof.closure(action.stop, transferSource)
            or action.onCompleteFunc or action.onStartFunc or action.onCancelFunc then return false end
    elseif kind == pendingType then
        if not Proof.closure(action.perform, transferSource) or not Proof.closure(action.stop, transferSource)
            or action.onCompleteFunc ~= panelMethods.onNCInputTransfersReady
            or not waitArgsMatch(action.onCompleteArgs, batch.panel) then return false end
    elseif kind == "ISHandcraftAction" then
        if getmetatable(action) ~= ISHandcraftAction or action.craftRecipe ~= batch.recipe
            or action.onStartTarget ~= batch.panel or action.onCompleteTarget ~= batch.panel
            or action.onCancelTarget ~= batch.panel
            or action.onStartFunc ~= panelMethods.onHandcraftActionStart
            or action.onCompleteFunc ~= panelMethods.onHandcraftActionComplete
            or action.onCancelFunc ~= panelMethods.onHandcraftActionCancelled then return false end
    else
        return false
    end
    local record = {action = action, batch = batch, kind = kind, item = action.item,
        source = action.srcContainer, destination = action.destContainer, args = action.onCompleteArgs}
    if kind == pendingType then wrapWait(action, record) end
    record.stop, record.perform, record.forceCancel = action.stop, action.perform, action.forceCancel
    record.onComplete = action.onCompleteFunc
    action[actionKey] = record
    return true
end

enroll = function(batch, first, last)
    local approach = Toolkit.ActionQueueApproach
    local containerApproach = approach and approach.isContainer
    local canCheckApproach = Proof.closure(containerApproach, "ActionQueueApproach.lua")
    for index = first, last do
        local action = batch.list[index]
        if not action or action.character ~= batch.actor or action.toolkitQueueOperation ~= batch.token
            or action.forceCancel ~= nativeForceCancel then batch.unreviewed = true; return end
        if action.Type == "ISQueueActionsAction" then
            local transfer = index < last and batch.list[index + 1]
            if not transfer or transfer.Type ~= "ISInventoryTransferAction" or not canCheckApproach
                or not containerApproach(action, transfer.srcContainer, batch.actor) then
                batch.unreviewed = true
                return
            end
        elseif not enrollAction(batch, action) then
            batch.unreviewed = true
            return
        end
    end
end

local function ordinaryInputs(panel)
    local logic, actor = panel.logic, panel.player
    if not logic or not actor or logic:getPlayer() ~= actor or logic:isCraftActionInProgress() then return end
    local recipe = logic:getRecipe()
    local inputs = recipe and recipe:getInputs()
    local data = inputs and logic:getRecipeData()
    local applied = data and data:getAllInputItems()
    if not applied or applied:size() == 0 then return end
    for index = 0, inputs:size() - 1 do
        local input = inputs:get(index)
        if input:getResourceType() ~= ResourceType.Item or input:hasConsumeFromItem() then return end
    end
    local items, itemTypes = {}, {}
    local resources = {items = items, itemTypes = itemTypes, targets = {}}
    for index = 0, applied:size() - 1 do
        local item = applied:get(index)
        if not instanceof(item, "InventoryItem") then return end
        local container = item:getContainer()
        if not container or container:getType() == "floor" or item:getWorldItem() then return end
        items[item:getID()], itemTypes[item:getFullType()] = true, true
        Toolkit.ActionQueuePolicy.addContainerResources(resources, container)
        if resources.knownInputs == false then return end
    end
    return recipe, resources
end

local function inspect(action)
    local record = actionRecord(action)
    local batch = record and record.batch
    if not batch or batch.unreviewed or not currentBatch(batch) or not panelIsCurrent(batch.panel)
        or batch.token.toolkitCancelled or action.character ~= batch.actor or action.Type ~= record.kind
        or action.toolkitQueueOperation ~= batch.token or action.stop ~= record.stop or action.perform ~= record.perform
        or action.forceCancel ~= record.forceCancel or action.onCompleteFunc ~= record.onComplete
        or action.onCompleteArgs ~= record.args then return end
    if record.kind == "ISInventoryTransferAction" and (action.srcContainer ~= record.source
        or action.destContainer ~= record.destination or action.item ~= record.item) then return end
    if record.kind == pendingType and not waitArgsMatch(record.args, batch.panel) then return end
    local active = batch.queue.current == action and batch.list[1] == action
    local activeWait = active and record.kind == pendingType
    local prepared = activeWait and NC_VanillaInputTransfer.arePendingTransfersInMain(batch.panel)
    local allow = prepared == true
    return {items = batch.resources.items, itemTypes = batch.resources.itemTypes,
        containerOwners = batch.resources.containerOwners, targets = batch.resources.targets,
        knownInputs = false, unknownOutputs = true, callbacksSafe = true, cancelOperation = allow,
        cancelWaiting = allow, cancelAsOperation = true, forceCancel = record.forceCancel,
        interrupt = prepared and "audited-stop" or nil}
end

function Neat.install()
    if _G[panelName] then return false end
    for name, checksum in pairs(checksums) do
        if not Proof.matches("media/lua/client/Neat_Crafting/" .. name .. ".lua", checksum, mod, true) then return false end
    end
    if not pcall(require, "Neat_Crafting/" .. panelName) then return false end
    local class = _G[panelName]
    if not class or not Proof.closure(class.startHandcraft, panelSource) then return false end
    local globals = {panelName}
    local watch = {{owner = _G, keys = globals}}
    for name in pairs(checksums) do
        local owner = _G[name]
        -- Modules providing global helpers are pinned separately from the panel.
        if name ~= panelName and type(owner) == "table" then
            local keys = {}
            for key, value in pairs(owner) do
                if type(value) == "function" then
                    if not Proof.closure(value, name .. ".lua") then return false end
                    keys[#keys + 1] = key
                end
            end
            if #keys > 0 then
                globals[#globals + 1] = name
                watch[#watch + 1] = {owner = owner, keys = keys}
            end
        end
    end
    scopeIsCurrent = Proof.captureBindings(watch)
    if not scopeIsCurrent then return false end
    panelClass = class
    local start = class.startHandcraft
    class.startHandcraft = function(panel, force, quantity)
        local recipe, resources
        if Toolkit.Settings.actionQueue() and not force and (quantity == nil or quantity == 1)
            and not panel.allCompatibleConsumables and not panel:isBatchCraftQueued()
            and (not panel.outputDestination or panel.outputDestination.mode == "inventory")
            and panelIsCurrent(panel) and not NC_VanillaInputTransfer.isDirectCraftEnabled()
            and not NC_VanillaInputTransfer.isReturningInputs(panel.player) then
            recipe, resources = ordinaryInputs(panel)
        end
        if not recipe then return start(panel, force, quantity) end
        local actor, token = panel.player, {}
        local result = Operations.runWith(token, start, panel, force, quantity)
        local state = panel.progressiveCraftBatch
        local queue = ISTimedActionQueue.queues[actor]
        if queue and state and state.useVanillaTransfers and panel.craftTimes == 1 then
            -- Native startup can replace the original list. Claim only the
            -- suffix stamped by this exact producer invocation.
            local list = queue.queue
            local last = #list
            local first = last
            while first > 0 and list[first].toolkitQueueOperation == token do first = first - 1 end
            if first < last then
                local batch = {panel = panel, actor = actor, token = token, queue = queue, list = list,
                    state = state, root = actor:getInventory(), recipe = recipe, resources = resources}
                enroll(batch, first + 1, last)
            end
        end
        return result
    end
    panelMethods = capturePanelMethods(class)
    Definitions.registerBehavior("compat.neat-progressive-single", {
        types = {"ISInventoryTransferAction", pendingType, "ISHandcraftAction"},
        matches = function(action) return actionRecord(action) ~= nil end, inspect = inspect,
    })
    return true
end

return Neat
