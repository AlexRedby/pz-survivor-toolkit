local Toolkit = PZSurvivorToolkit
local Operations = Toolkit.ActionQueueOperations
local Definitions = Toolkit.ActionQueueDefinitions
local Proof = require "PZSurvivorToolkit/SourceProof"
local TransferOutcome = require "PZSurvivorToolkit/ActionQueueTransferOutcome"

local pickupAuthority = TransferOutcome.authorityReader(isItemTransactionDone, isItemTransactionRejected)
local Neat = {}
local Weights = require "PZSurvivorToolkit/ActionQueueWeights"
local panelName = "NC_CraftActionPanel"
local panelSource = panelName .. ".lua"
local transferSource = "NC_VanillaInputTransfer.lua"
local pendingType = "NC_InputTransferWait"
local placedReturnType = "NC_ReturnPlacedItemAction"
local mod = "Neat_Crafting"
local checksums = {
    NC_CraftActionPanel = 4110353009, NC_VanillaInputTransfer = 2310616250,
    NC_BatchInputSelection = 2354531807, NC_ExtendedCraftCount = 154902424,
    NC_InputUseFilter = 3553695535, NC_RecipeAtHandBenefit = 1292584508,
    NC_OutputDestination = 61980807, NC_BatchGameSpeed = 2798358632, NC_ReturnToPlace = 1726696580,
}
local actionKey, resumedReaderKey, progressiveBatchKey, deferredPutBackKey = {}, {}, {}, {}
local panelClass, panelMethods, scopeIsCurrent, stockReturnJobs, mergeObserverInstalled
local placedReturnClass, placedReturnMethods, placementBindingsCurrent
local nativeForceCancel = ISBaseTimedAction.forceCancel
local routedOutputModes = {bag = true, external = true, ground = true}
local deferredOutputModes = {external = true, ground = true}

local function capturePanelMethods(panel)
    local methods = {}
    -- Quartermaster wraps rendering and the button dispatcher. Admission
    -- starts inside startHandcraft, where these native callbacks own the work.
    for _, name in ipairs({"startHandcraft", "isBatchCraftQueued", "queueNextProgressiveCraft",
        "onNCProgressiveResolveReady", "resolveNCProgressiveInputs", "onNCInputTransfersReady", "registerAndQueueCraftAction",
        "finishProgressiveCraftBatchEarly",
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
        and batch.state.allCompatible == batch.allCompatible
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

local function settlingPickupCancellation(batch, action)
    if not batch.finishPickupOnly or action ~= batch.wait or action.action or not batch.token.toolkitCancelled then
        return false
    end
    local current = batch.queue.current
    local request = batch.queue.toolkitGroupCancel
    if not current or batch.list[1] ~= current or not request or not request.settlement
        or request.action ~= current or request.token ~= batch.token then return false end
    local pickup = actionRecord(current)
    return pickup and pickup.batch == batch and pickup.kind == "ISInventoryTransferAction"
        and current.toolkitQueueOperation == batch.token
end

local enroll
local function wrapWait(action, record, cleanupOnly)
    local batch = record.batch
    local perform, stop, continuation = action.perform, action.stop, action.onCompleteFunc
    action.forceCancel = function(self)
        nativeForceCancel(self)
        if self == action and (not batch.waitingCancelOnly or not batch.token.toolkitStarted
            or settlingPickupCancellation(batch, action)) then abort(batch) end
    end
    -- After allocation, the stock pickup stop or continuation owns cleanup.
    if batch.waitingCancelOnly and not batch.fluidBody and not batch.outputBag and not batch.routeSelection then return end
    if cleanupOnly then
        action.onCompleteFunc = function(panel, ...)
            local request = batch.queue.toolkitGroupCancel
            if panel == batch.panel and request and request.action == action and request.token == batch.token
                and batch.token.toolkitCancelled and batch.queue.current == action and batch.list[1] == action then
                abort(batch)
                return
            end
            return continuation(panel, ...)
        end
        return
    end
    if not batch.waitingCancelOnly then
        action.stop = function(self, ...)
            local result = stop(self, ...)
            if self == action then abort(batch) end
            return result
        end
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
            if currentBatch(batch) then
                enroll(batch, 2, 1 + added)
                -- Once stock consumes the first snapshot, only the native
                -- craft and later iteration's own inputs qualify further edits.
                if not batch.panel.ncIterationInputs then batch.initialInputs = nil end
            end
            return result
        end, ...)
    end
end

local function craftOwnerMatches(action, batch)
    return action.craftRecipe == batch.recipe
        and action.onStartTarget == batch.panel and action.onCompleteTarget == batch.panel
        and action.onCancelTarget == batch.panel
        and action.onStartFunc == panelMethods.onHandcraftActionStart
        and action.onCompleteFunc == panelMethods.onHandcraftActionComplete
        and action.onCancelFunc == panelMethods.onHandcraftActionCancelled
end

local function fixedWorldSource(source, actor)
    local adapters = Toolkit.ActionQueueItemEditAdapters
    local checker = adapters and adapters.worldContainer
    if not Proof.closure(checker, "ActionQueueItemEditAdapters.lua") then return false end
    local chain = checker(source, actor)
    if not chain or #chain ~= 1 or chain[1] ~= source then return false end
    local current, square = actor:getCurrentSquare(), source:getSourceGrid()
    return current and square and (current == square or current:canReachTo(square))
end

local function captureWorldOrigin(source, actor)
    if not fixedWorldSource(source, actor) then return end
    local parent = source:getParent()
    local objectIndex, slot = parent:getObjectIndex(), parent:getContainerIndex(source)
    if objectIndex < 0 or slot < 0 then return end
    return {source = source, parent = parent, square = parent:getSquare(), objectIndex = objectIndex, slot = slot}
end

local function worldOriginMatches(source, origin)
    local parent = origin.parent
    return source == origin.source and source:getParent() == parent and parent:getSquare() == origin.square
        and parent:getObjectIndex() == origin.objectIndex and parent:getContainerByIndex(origin.slot) == source
end

local function stationaryWorldStorage(source, actor)
    local adapters = Toolkit.ActionQueueItemEditAdapters
    local fixed = adapters and adapters.fixedStorage
    if not Proof.closure(fixed, "ActionQueueItemEditAdapters.lua") or actor:getVehicle() then return false end
    local parent, square = fixed(source, actor)
    local here = actor:getCurrentSquare()
    -- This is the early native walkToContainer branch for nearby non-vehicle
    -- storage. A matching approach alone proves ownership, not no movement.
    return parent and square and here and not source:getVehiclePart() and square:DistToProper(here) < 2
end

local function allPickupSource(batch, source, item)
    if not source then return false end
    local input = batch.worldInputs and batch.worldInputs[item:getID()]
    if not input then return source:isInCharacterInventory(batch.actor) end
    return input.item == item and not item:getIsCraftingConsumed()
        and worldOriginMatches(source, input.origin) and fixedWorldSource(source, batch.actor)
end

local function enrollAction(batch, action, cleanupOnly)
    local kind = action.Type
    if kind == "ISInventoryTransferAction" then
        local item = action.item
        if getmetatable(action) ~= ISInventoryTransferAction or not item or not batch.resources.items[item:getID()]
            or action.destContainer ~= batch.root or not Proof.closure(action.stop, transferSource, "transient")
            or batch.allCompatible and not allPickupSource(batch, action.srcContainer, item)
            or action.onCompleteFunc or action.onStartFunc or action.onCancelFunc then return false end
    elseif kind == pendingType then
        if not Proof.closure(action.perform, transferSource) or not Proof.closure(action.stop, transferSource)
            or action.onCompleteFunc ~= panelMethods.onNCInputTransfersReady
            or not waitArgsMatch(action.onCompleteArgs, batch.panel) then return false end
    elseif kind == "ISHandcraftAction" then
        if getmetatable(action) ~= ISHandcraftAction or not craftOwnerMatches(action, batch) then return false end
    else
        return false
    end
    local record = {action = action, batch = batch, kind = kind, item = action.item,
        source = action.srcContainer, destination = action.destContainer, args = action.onCompleteArgs,
        remaining = kind == "ISHandcraftAction" and batch.panel.craftTimes or nil}
    if kind == pendingType then
        batch.wait = action
        wrapWait(action, record, cleanupOnly)
    end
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
            batch.approaches[action] = transfer
        elseif not enrollAction(batch, action) then
            batch.unreviewed = true
            return
        end
    end
end

local function placedSquare(item, world, source, actor)
    if not world or source:getType() ~= "floor"
        or source ~= ISInventoryPage.GetFloorContainer(actor:getPlayerNum())
        or not (world:isExtendedPlacement() or world:isIgnoreRemoveSandbox()) then return end
    local square = world:getSquare()
    if not square or square ~= actor:getCurrentSquare() or world:getItem() ~= item
        or not square:getWorldObjects():contains(world) then return end
    return square
end

local function exactItemInputs(panel, trackOrigins, allowFixedWorld, allowWaitingOnly, selectedInputs)
    local logic, actor = panel.logic, panel.player
    if not logic or not actor or logic:getPlayer() ~= actor or logic:isCraftActionInProgress() then return end
    local recipe = logic:getRecipe()
    local inputs = recipe and recipe:getInputs()
    local data = inputs and logic:getRecipeData()
    local applied = data and data:getAllInputItems()
    if not applied or applied:size() == 0 then return end
    local waitingOnlyInputs
    for index = 0, inputs:size() - 1 do
        local input = inputs:get(index)
        if input:getResourceType() ~= ResourceType.Item then return end
        if input:hasConsumeFromItem() then
            local consume = allowWaitingOnly and input:getConsumeFromItemScript()
            if not consume or consume:getResourceType() ~= ResourceType.Fluid then return end
            waitingOnlyInputs = waitingOnlyInputs or {}
            local fluids = waitingOnlyInputs.fluids or {}
            fluids[input] = consume
            waitingOnlyInputs.fluids = fluids
        end
    end
    local resources = {items = {}, itemTypes = {}, targets = {}}
    local inputTypes, carriedOrigins = {}, trackOrigins and {} or nil
    local worldInputs, worldOrigins
    for index = 0, applied:size() - 1 do
        local item = applied:get(index)
        if not instanceof(item, "InventoryItem") then return end
        local container, world = item:getContainer(), item:getWorldItem()
        if not container then return end
        local id, fullType = item:getID(), item:getFullType()
        if world or container:getType() == "floor" then
            local square = allowWaitingOnly and placedSquare(item, world, container, actor)
            if not square then return end
            waitingOnlyInputs = waitingOnlyInputs or {}
            local placed = waitingOnlyInputs.placed or {}
            placed[id] = {source = container, world = world, square = square}
            waitingOnlyInputs.placed = placed
            resources.targets[world] = true
        elseif carriedOrigins then
            if container:isInCharacterInventory(actor) then
                carriedOrigins[container] = true
            else
                if not allowFixedWorld then return end
                worldInputs, worldOrigins = worldInputs or {}, worldOrigins or {}
                local origin = worldOrigins[container] or captureWorldOrigin(container, actor)
                if not origin then return end
                worldInputs[id], worldOrigins[container] = {item = item, origin = origin}, origin
            end
        end
        resources.items[id], resources.itemTypes[fullType] = true, true
        inputTypes[id] = fullType
        if selectedInputs then selectedInputs[id] = item end
        Toolkit.ActionQueuePolicy.addContainerResources(resources, container)
        if resources.knownInputs == false then return end
    end
    return recipe, resources, inputTypes, carriedOrigins, worldInputs, waitingOnlyInputs
end

local function captureIterationInputs(panel, selectedInputs, root)
    -- Neat can reselect consumables and Keep tools during a refresh. Preserve
    -- the exact root items that will not have pickup records to revalidate.
    local snapshot = panel.ncIterationInputs
    if type(snapshot) ~= "table" or getmetatable(snapshot) ~= nil then return end
    local seen, rootItems = {}, {}
    for _, input in ipairs(snapshot) do
        if type(input) ~= "table" or getmetatable(input) ~= nil
            or type(input.items) ~= "table" or getmetatable(input.items) ~= nil then return end
        for _, selected in ipairs(input.items) do
            if type(selected) ~= "table" or getmetatable(selected) ~= nil then return end
            local id, item = selected.id, selected.item
            if type(id) ~= "number" or not item or not rawequal(selectedInputs[id], item) then return end
            local world, source = item:getWorldItem(), item:getContainer()
            local canonical
            if world then canonical = world:getItem()
            elseif source then canonical = source:getItemById(id) end
            if not rawequal(item, canonical) then return end
            if not world and source == root then rootItems[id] = item end
            seen[id] = true
        end
    end
    for id in pairs(selectedInputs) do
        if not seen[id] then return end
    end
    return {snapshot = snapshot, rootItems = rootItems}
end

local function iterationInputsCurrent(batch, inputs)
    local root = batch.root
    if not inputs or batch.panel.ncIterationInputs ~= inputs.snapshot
        or batch.actor:getInventory() ~= root then return false end
    for id, item in pairs(inputs.rootItems) do
        if item:getContainer() ~= root or not rawequal(root:getItemById(id), item)
            or item:getIsCraftingConsumed() then return false end
    end
    return true
end

local function recordMatches(record, batch, action, mergedExecutor)
    if not record or record.batch ~= batch or action.character ~= batch.actor or action.Type ~= record.kind
        or action.toolkitQueueOperation ~= batch.token or action.stop ~= record.stop or action.perform ~= record.perform
        or action.forceCancel ~= record.forceCancel or action.onCompleteFunc ~= record.onComplete
        or action.onCompleteArgs ~= record.args then return false end
    if record.kind == "ISInventoryTransferAction" then
        return action.srcContainer == record.source and action.destContainer == record.destination
            and (mergedExecutor or action.item == record.item)
    end
    return record.kind ~= pendingType or waitArgsMatch(record.args, batch.panel)
end

local function trackedPickup(action, record, batch)
    local source, item = record.source, record.item
    local policy = Toolkit.ActionQueuePolicy
    if record.kind ~= "ISInventoryTransferAction" or record.destination ~= batch.root
        or batch.actor:getInventory() ~= batch.root or not source or source == batch.root
        or item:getContainer() ~= source or source:getItemById(item:getID()) ~= item
        or action.allowMissingItems then return false end
    local placed = batch.placedInputs and batch.placedInputs[item:getID()]
    if placed then
        local world = item:getWorldItem()
        if placed.source ~= source or placed.world ~= world or action.dontAdd or item:getIsCraftingConsumed()
            or placedSquare(item, world, source, batch.actor) ~= placed.square then return false end
    elseif not policy.isOrdinaryTransfer(action) then return false end
    return policy.matchesNeatTransferBinding(action, record.stop, placed ~= nil)
end

local function carriedPickup(action, record, batch)
    return trackedPickup(action, record, batch) and record.source:isInCharacterInventory(batch.actor)
end

local function allCompatiblePickup(action, record, batch)
    return trackedPickup(action, record, batch) and allPickupSource(batch, record.source, record.item)
end

local function singletonTransfer(action, item)
    local queueList = action.queueList
    local entry = queueList and queueList[1]
    if not entry or not entry.items or entry.items[1] ~= item then return false end
    for key in pairs(queueList) do if key ~= 1 then return false end end
    for key in pairs(entry.items) do if key ~= 1 then return false end end
    return true
end

local function pendingPreparationMatches(batch, first, last, original, skipped, ids)
    local list = batch.list
    skipped = skipped or 0
    local approach = Toolkit.ActionQueueApproach
    local containerApproach = approach and approach.isContainer
    local canCheckApproach = Proof.closure(containerApproach, "ActionQueueApproach.lua")
    for index = first, last do
        local member = list[index]
        if not member or member.character ~= batch.actor or member.toolkitQueueOperation ~= batch.token
            or member.action or member.started or member._isAddingActions then return false end
        if original and (original[index - first + 1 + skipped] ~= member or member.onStartFunc
            or member.onCancelFunc or member.onFailFunc) then return false end
        if member == batch.wait then
            return (not original or index == last) and recordMatches(actionRecord(member), batch, member)
                and (not list[index + 1] or list[index + 1].toolkitQueueOperation ~= batch.token)
        end
        local transfer = batch.approaches[member]
        if transfer then
            if list[index + 1] ~= transfer or member.forceCancel ~= nativeForceCancel or not canCheckApproach
                or not containerApproach(member, transfer.srcContainer, batch.actor) then return false end
        else
            local record = actionRecord(member)
            if not recordMatches(record, batch, member) or not singletonTransfer(member, record.item)
                or ids and ids[index - first + 1 + skipped] ~= record.item:getID() then return false end
            if original then
                local pickup = batch.allCompatible and allCompatiblePickup or trackedPickup
                if (member.transactionId and member.transactionId ~= 0)
                    or not pickup(member, record, batch) then return false end
            elseif not carriedPickup(member, record, batch) then return false end
        end
    end
    return false
end

local function idleOutputMode(panel)
    if panel._ncOutputCapture or panel._ncOutputPending then return end
    if not panel.outputDestination then return "inventory" end
    return panel.outputDestination.mode
end

local function inventoryOutput(panel)
    return idleOutputMode(panel) == "inventory"
end

-- The stock barrier restores the captured item IDs after the transfers.
local function captureWaitingFluid(batch, scripts)
    local snapshot = batch.panel.ncIterationInputs
    if not scripts or batch.placedInputs or type(snapshot) ~= "table" then return end
    local binding
    for index, entry in ipairs(snapshot) do
        if type(entry) ~= "table" then return end
        local consume = scripts[entry.script]
        if consume then
            local items = entry.items
            local selected = type(items) == "table" and #items == 1 and items[1]
            local item = type(selected) == "table" and selected.item
            if binding or not instanceof(item, "InventoryItem") or item:getID() ~= selected.id
                or not batch.resources.items[selected.id] then return end
            local source, fluid = item:getContainer(), item:getFluidContainer()
            if not fluid or not source or not source:isInCharacterInventory(batch.actor) then return end
            binding = {index = index, input = entry.script, items = items, consume = consume,
                item = item, id = selected.id, source = source, fluid = fluid}
        end
    end
    for input in pairs(scripts) do if not binding or binding.input ~= input then return end end
    batch.fluidBinding, batch.fluidScripts, batch.fluidSnapshot = binding, scripts, snapshot
    batch.fluidSnapshotSize = #snapshot
end

local function fluidAvailable(consume, fluid)
    local amount = consume:getAmount()
    return amount > 0 and amount < math.huge and fluid:getAmount() >= amount
        and not fluid:isMixture() and consume:isFluidMatch(fluid)
end

local function fluidBodyEffectsKnown(batch)
    if not batch.fluidBinding then return false end
    local craft = Toolkit.ActionQueueCraft
    local qualify = craft and craft.plainHandcraftResources
    if not Proof.closure(qualify, "ActionQueueCraft.lua") or not qualify(batch.recipe, batch.fluidScripts) then return false end
    local inputs, outputs = batch.recipe:getInputs(), batch.recipe:getOutputs()
    for i = 0, inputs:size() - 1 do
        local input = inputs:get(i)
        if input:isApplyOnTick() or input:isVariableAmount() or input:getCreateToItemScript()
            or input:isReplace() then return false end
    end
    for i = 0, outputs:size() - 1 do
        local output = outputs:get(i)
        if output:isApplyOnTick() or output:isVariableAmount() or output:isReplaceInput() then return false end
    end
    return true
end

local function waitingFluidIsCurrent(batch)
    local binding = batch.fluidBinding
    local item, source, consume = binding.item, binding.source, binding.consume
    local snapshot = batch.panel.ncIterationInputs
    if snapshot ~= batch.fluidSnapshot or #snapshot ~= batch.fluidSnapshotSize
        or batch.logic:getRecipe() ~= batch.recipe
        or batch.actor:getInventory() ~= batch.root or item:getWorldItem() or item:getIsCraftingConsumed()
        or item:getID() ~= binding.id or item:getContainer() ~= source or source:getItemById(binding.id) ~= item
        or not source:isInCharacterInventory(batch.actor) or item:getFluidContainer() ~= binding.fluid then return false end
    local entry = snapshot[binding.index]
    if type(entry) ~= "table" or entry.script ~= binding.input or entry.items ~= binding.items
        or #binding.items ~= 1 then return false end
    local selected = binding.items[1]
    if type(selected) ~= "table" or selected.id ~= binding.id or selected.item ~= item then return false end
    return fluidAvailable(consume, binding.fluid)
end

local function captureInitialPreparation(batch, first, last)
    local ids = batch.allCompatible and batch.panel.ncPendingTransferIds
    if batch.allCompatible and not ids then return end
    local original, pickup = {}, 0
    local placedPickups = batch.placedInputs and {}
    for index = first, last do
        local action = batch.list[index]
        if action.Type == "ISInventoryTransferAction" then
            local id = action.item:getID()
            if ids then
                pickup = pickup + 1
                if ids[pickup] ~= id then return end
                actionRecord(action).observeSingletonPickup = true
            end
            local source = action.srcContainer
            if placedPickups and batch.placedInputs[id] then placedPickups[id] = true
            elseif batch.quantity == 1 and not source:isInCharacterInventory(batch.actor)
                and stationaryWorldStorage(source, batch.actor) then
                local origin = captureWorldOrigin(source, batch.actor)
                if origin then
                    batch.waitingWorldOrigins = batch.waitingWorldOrigins or {}
                    batch.waitingWorldOrigins[action] = origin
                end
            end
        end
        original[#original + 1] = action
    end
    if ids and pickup ~= #ids then return end
    if placedPickups then
        for id in pairs(batch.placedInputs) do if not placedPickups[id] then return end end
    end
    batch.initialPreparation, batch.initialTransferIds = original, ids
end

local function originalPreparation(batch)
    local original, panel = batch.initialPreparation, batch.panel
    if not original or panel.logic ~= batch.logic or panel.craftTimes ~= batch.quantity
        or not iterationInputsCurrent(batch, batch.initialInputs) then return end
    if batch.allCompatible and (not batch.state.useVanillaTransfers
        or panel.logic:getRecipe() ~= batch.recipe or not inventoryOutput(panel)
        or panel.ncPendingTransferIds ~= batch.initialTransferIds) then return end
    for _ in pairs(panel.queuedCraftActions or {}) do return end
    return original
end

local function waitingCanCancel(batch)
    local original = not batch.token.toolkitStarted and originalPreparation(batch)
    if not original then return false end
    local first, last = Operations.bounds(batch.queue, batch.wait)
    return first and first > 1 and last - first + 1 == #original
        and pendingPreparationMatches(batch, first, last, original)
end

local function settledPreparationPrefix(batch, original, ids, current)
    local pickup = 0
    for index, member in ipairs(original) do
        if not batch.approaches[member] then
            pickup = pickup + 1
            local record = actionRecord(member)
            local id = ids[pickup]
            if not recordMatches(record, batch, member) or record.kind ~= "ISInventoryTransferAction"
                or record.item:getID() ~= id then return end
            if member == current then return index end
            -- A removed or merged row is not a completed native pickup.
            if not record.pickupPaid or record.item:getIsCraftingConsumed() or record.item:getContainer() ~= batch.root
                or batch.root:getItemById(id) ~= record.item then return end
        end
    end
end

local function denseSequence(values, size)
    if type(values) ~= "table" or getmetatable(values) or #values ~= size then return false end
    local count = 0
    for key in pairs(values) do
        if type(key) ~= "number" or key % 1 ~= 0 or key < 1 or key > size then return false end
        count = count + 1
    end
    return count == size
end

local function laterIterationOwner(panel)
    local state = panel.progressiveCraftBatch
    local batch = state and rawget(state, progressiveBatchKey)
    local episode = batch and batch.nextIteration
    if not episode or batch.token.toolkitCancelled or not currentBatch(batch)
        or not Toolkit.Settings.actionQueue() or not panelIsCurrent(panel) or not inventoryOutput(panel)
        or panel.craftTimes ~= episode.remaining or batch.queue.toolkitOperationGeneration ~= episode.generation
        or panel.logic ~= batch.logic or batch.actor:getInventory() ~= batch.root then return end
    return batch, episode
end

local function laterPreparationCurrent(batch, preparation)
    local panel = batch.panel
    return batch.laterPreparation == preparation and laterIterationOwner(panel) == batch
        and preparation.episode == batch.nextIteration and preparation.wait == batch.wait
        and panel.ncPendingTransferIds == preparation.ids and panel.logic:getRecipe() == batch.recipe
        and not panel.logic:isCraftActionInProgress() and denseSequence(preparation.ids, #preparation.actions - 1)
        and iterationInputsCurrent(batch, preparation.inputs)
end

local function pendingAfterRun(batch, run, first)
    local preparation = run.preparation
    local last = first + #preparation.actions - run.last - 1
    return pendingPreparationMatches(batch, first, last, preparation.actions, run.last, preparation.ids)
end

local function nativeMergeBoundary(batch, run, nextIndex)
    local actions = run.preparation.actions
    local nextAction = batch.list[nextIndex]
    return nextAction == actions[run.last + 1]
        and (nextAction == batch.wait or nextAction.srcContainer ~= run.executor.srcContainer)
        and batch.list[nextIndex + #actions - run.last - 1] == batch.wait
        and recordMatches(actionRecord(batch.wait), batch, batch.wait)
end

local function originalTransferGroup(group, pickup)
    return type(group) == "table" and not getmetatable(group)
        and group.type == pickup.fullType and group.time == pickup.time
        and denseSequence(group.items, 1) and group.items[1] == pickup.record.item
end

local function groupMatches(group, snapshot)
    if not snapshot or group ~= snapshot.group or getmetatable(group) or group.items ~= snapshot.items
        or group.type ~= snapshot.members[1].fullType or group.time ~= snapshot.members[1].time
        or not denseSequence(group.items, #snapshot.members) then return false end
    for index, member in ipairs(snapshot.members) do
        if group.items[index] ~= member.record.item then return false end
    end
    return true
end

local function mergedGroupsMatch(preparation)
    local groups, layout, cursor = preparation.groups, preparation.layout, preparation.cursor
    if not layout or not denseSequence(groups, #layout - cursor + 1) then return false end
    for index, group in ipairs(groups) do
        if not groupMatches(group, layout[cursor + index - 1]) then return false end
    end
    return true
end

local function mergedSourceMatches(batch, preparation)
    local first = preparation.pickups[1].record
    -- Every original pickup in this executor came from the same container.
    return preparation.executor.srcContainer == first.source and allPickupSource(batch, first.source, first.item)
end

local function mergedInputsAtEndpoints(batch, run)
    for index, member in ipairs(run.pickups) do
        if index > 1 then
            -- A genuine native merge removes and wipes the original child.
            for _ in pairs(member.record.action) do return false end
        end
        local item, source = member.record.item, member.record.source
        local endpoint = member.group < run.cursor and batch.root or source
        if run.preparation.ids[run.first + index - 1] ~= member.id or item:getID() ~= member.id
            or item:getFullType() ~= member.fullType
            or item:getIsCraftingConsumed() or item:getContainer() ~= endpoint
            or endpoint:getItemById(member.id) ~= item then return false end
    end
    return true
end

local function mergedRunPaid(batch, run)
    local executor = run.executor
    return run.layout and run.cursor == #run.layout + 1 and executor.started == false
        and (executor.transactionId or 0) == 0 and executor.action == run.native
        and executor.queueList == run.groups and denseSequence(run.groups, 0)
        and recordMatches(run.pickups[1].record, batch, executor, true) and mergedInputsAtEndpoints(batch, run)
end

local function laterRunsPaid(batch, preparation, last)
    for index = 1, last do
        local run = preparation.runs[index]
        if run.first ~= run.last then
            if not mergedRunPaid(batch, run) then return false end
        else
            local action = run.executor
            local record = actionRecord(action)
            local id = preparation.ids[run.first]
            if not recordMatches(record, batch, action) or not record.pickupPaid or action.action ~= record.pickupPaid
                or action.started ~= false or (action.transactionId or 0) ~= 0 or not denseSequence(action.queueList, 0)
                or record.item:getID() ~= id or record.item:getFullType() ~= batch.inputTypes[id]
                or record.item:getIsCraftingConsumed() or record.item:getContainer() ~= batch.root
                or batch.root:getItemById(id) ~= record.item then return false end
        end
    end
    return true
end

local function mergedPickupCanFinish(batch, run)
    local action, preparation = run.executor, run.preparation
    local list, queue = batch.list, batch.queue
    local head = run.layout and run.layout[run.cursor]
    local item = head and head.members[1].record.item
    local native, transaction = action.action, action.transactionId
    if not item or queue.current ~= action or list[1] ~= action
        or not native or not action.started or not native:isStarted()
        or native ~= run.native or run.transaction ~= nil and transaction ~= run.transaction
        or action.item ~= item or action.queueList ~= run.groups
        or action.allowMissingItems or not recordMatches(run.pickups[1].record, batch, action, true)
        or not Toolkit.ActionQueuePolicy.matchesNeatTransferBinding(action, run.pickups[1].record.stop)
        or not laterPreparationCurrent(batch, preparation) or not mergedSourceMatches(batch, run) then return false end
    if isClient() and (type(transaction) ~= "number" or transaction % 1 ~= 0 or transaction == 0
        or isItemTransactionDone(transaction) or isItemTransactionRejected(transaction)) then return false end
    if not laterRunsPaid(batch, preparation, run.index - 1) or not mergedInputsAtEndpoints(batch, run)
        or not pendingAfterRun(batch, run, 2) then return false end
    return currentBatch(batch) and not batch.token.toolkitCancelled and queue.current == action and list[1] == action
        and list[2] == preparation.actions[run.last + 1] and not preparation.wait.action
        and action.item == item and action.action == native
        and action.transactionId == transaction and action.queueList == run.groups and mergedGroupsMatch(run)
end

function Neat.commitPickupGroupCancellation(queue, action, decision)
    local record = actionRecord(action)
    local batch = record and record.batch
    local run = record and record.mergedPreparation
    if not batch or not run or run.executor ~= action or batch.queue ~= queue
        or decision.mode ~= "finish-neat-pickup-group" or not decision.allowed or decision.first ~= 1
        or decision.last ~= #run.preparation.actions - run.last + 1
        or not mergedPickupCanFinish(batch, run) or not Toolkit.ActionQueuePolicy.editUnchanged(queue, decision.snapshot)
        or not mergedGroupsMatch(run) then return false end
    -- Keep the submitted payload. Native perform owns payment and release;
    -- the normal operation drain retires following native rows.
    for index = #run.groups, 2, -1 do run.groups[index] = nil end
    return true
end

local function pickupCanFinish(batch)
    local action, list = batch.queue.current, batch.list
    local record = action and actionRecord(action)
    local pickup = batch.allCompatible and allCompatiblePickup or carriedPickup
    if action ~= list[1] or not recordMatches(record, batch, action)
        or not action.action or not action.started or not action.action:isStarted()
        or not pickup(action, record, batch) or not singletonTransfer(action, record.item) then return false end
    if isClient() then
        local transaction = action.transactionId
        if type(transaction) ~= "number" or transaction == 0
            or isItemTransactionDone(transaction) or isItemTransactionRejected(transaction) then return false end
    end
    local run = record.laterRun
    if run then
        return run.first == run.last and laterPreparationCurrent(batch, run.preparation)
            and run.preparation.ids[run.first] == record.item:getID()
            and laterRunsPaid(batch, run.preparation, run.index - 1) and pendingAfterRun(batch, run, 2)
    end
    -- Initial world pickups can run side by side only with distinct sources.
    local nextAction = list[2]
    if nextAction ~= batch.wait and not batch.approaches[nextAction] then
        local nextRecord = nextAction and actionRecord(nextAction)
        if not batch.worldInputs or not nextRecord or nextRecord.kind ~= "ISInventoryTransferAction"
            or nextRecord.source == record.source then return false end
    end
    if not batch.allCompatible then
        return iterationInputsCurrent(batch, batch.initialInputs) and pendingPreparationMatches(batch, 2, #list)
    end

    local original = originalPreparation(batch)
    if not original then return false end
    local currentIndex = settledPreparationPrefix(batch, original, batch.initialTransferIds, action)
    return currentIndex
        and pendingPreparationMatches(batch, 2, #original - currentIndex + 1, original, currentIndex)
end

local function preparationMode(batch, context, allowActive)
    local current = batch.queue.current
    if not current or current ~= batch.list[1] then return false end
    local cache = context and context.neatPreparation
    if not cache and context then cache = {}; context.neatPreparation = cache end
    local mode = cache and cache[batch]
    if mode ~= nil then return mode end
    if current.toolkitQueueOperation == batch.token then
        mode = allowActive and (batch.quantity == 1 or batch.allCompatible)
            and pickupCanFinish(batch) and "finish-pickup" or false
    else
        mode = waitingCanCancel(batch) and "cancel-waiting" or false
    end
    if cache then cache[batch] = mode end
    return mode
end

local function exactCarriedInputs(items, batch)
    if not items then return false end
    local seen = {}
    local root = batch.root
    for index = 0, items:size() - 1 do
        local item = items:get(index)
        if not instanceof(item, "InventoryItem") then return false end
        local id = item:getID()
        if batch.inputTypes[id] ~= item:getFullType() or item:getContainer() ~= root
            or root:getItemById(id) ~= item or item:getIsCraftingConsumed() then return false end
        seen[id] = true
    end
    for id in pairs(batch.inputTypes) do
        if not seen[id] then return false end
    end
    return true
end

local function fluidBodyIsCurrent(batch, data)
    local binding, root = batch.fluidBinding, batch.root
    local input = data and data:getDataForInputScript(binding.input)
    local item = input and input:getAppliedItemsCount() == 1 and input:getAppliedItem(0)
    if not instanceof(item, "InventoryItem") or item:getID() ~= binding.id
        or item:getContainer() ~= root or root:getItemById(binding.id) ~= item then return false end
    -- Host can replace the wrapper during pickup. The new native logic must
    -- bind the same physical ID to this exact script and a live component.
    local fluid = item:getFluidContainer()
    return instanceof(fluid, "FluidContainer") and fluid:getOwner() == item
        and fluidAvailable(binding.consume, fluid)
end

local function craftCanStop(action, batch)
    local nextAction = batch.list[2]
    local craft = Toolkit.ActionQueueCraft
    if nextAction and nextAction.toolkitQueueOperation == batch.token then return false end
    if not action.craftStarted or not action.action or not action.action:isStarted()
        or action.force or action.recipeItem or action.retriggerLastAction or action.onFailFunc or action.additionalTest
        or not craft or not craft.matchesHandcraftBinding(action) or not craftOwnerMatches(action, batch) then return false end
    local receipt
    if isClient() then
        local acks = Toolkit.ActionQueueAcknowledgements
        receipt = acks and acks.capture(action)
        if not receipt or acks.state(action, receipt) ~= "started" then return false end
    end
    local logic = action.logic
    if not logic or logic:getPlayer() ~= batch.actor or logic:getRecipe() ~= batch.recipe
        or batch.actor:getInventory() ~= batch.root then return false end
    local data = logic:getRecipeData()
    local applied = data and data:getAllInputItems()
    return exactCarriedInputs(applied, batch) and (action.items == applied or exactCarriedInputs(action.items, batch))
        and (not batch.fluidBody or fluidBodyIsCurrent(batch, data)), receipt
end

local function canFinishIteration(action, record)
    local batch = record.batch
    if record.remaining <= 1 or batch.worldInputs or batch.finishRequest or batch.panel.craftTimes ~= record.remaining
        or not inventoryOutput(batch.panel) then return false end
    if batch.carriedOrigins then
        for container in pairs(batch.carriedOrigins) do
            if not container:isInCharacterInventory(batch.actor) then return false end
        end
    end
    return craftCanStop(action, batch)
end

function Neat.requestStopAfterCraft(queue, action, decision)
    local record = actionRecord(action)
    if not record or record.kind ~= "ISHandcraftAction" then return end
    local batch = record.batch
    if batch.queue ~= queue or batch.unreviewed or not currentBatch(batch) or not panelIsCurrent(batch.panel)
        or queue.current ~= action or batch.list[1] ~= action or batch.token.toolkitCancelled
        or not decision.allowed or decision.first ~= 1 or decision.last ~= 1
        or not Toolkit.ActionQueuePolicy.editUnchanged(queue, decision.snapshot)
        or not recordMatches(record, batch, action) or not canFinishIteration(action, record) then return false end
    -- Keep native execution and its receipt live. This request affects only
    -- the next iteration decision made by the stock completion callback.
    batch.finishRequest = {action = action, native = action.action, generation = queue.toolkitOperationGeneration}
    return true
end

local function completingIteration(panel)
    local queue = ISTimedActionQueue.queues[panel.player]
    local action = queue and queue.current
    local record = action and actionRecord(action)
    local batch = record and record.batch
    if not record or record.kind ~= "ISHandcraftAction" or batch.panel ~= panel or batch.unreviewed
        or batch.token.toolkitCancelled or queue.toolkitCancel or queue.toolkitGroupCancel or queue.toolkitResume
        or not currentBatch(batch) or not panelIsCurrent(panel) or not recordMatches(record, batch, action)
        or not craftOwnerMatches(action, batch) or not inventoryOutput(panel)
        or batch.list[1] ~= action or panel.craftTimes ~= record.remaining - 1
        or Toolkit.ActionQueueLifecycle.current(batch.actor) ~= action then return end
    return batch
end

local function keepsQueuePosition(batch)
    return batch.orderedGeneration == (batch.queue.toolkitOperationGeneration or 0)
        and Toolkit.Settings.actionQueue()
end

-- The validated stock callback creates its own native children. Give it the
-- existing queue insertion scope for this parent, preserving Lua/native order.
local function insertIterationChildren(batch, parent, stock, panel, ...)
    parent:beginAddingActions()
    local ok, result = pcall(Operations.runWith, batch.token, stock, panel, ...)
    local added = parent._numAddedActions
    parent:endAddingActions()
    if not ok then error(result, 0) end
    return result, added
end

local function queueNextIteration(stock, panel, ...)
    local batch = completingIteration(panel)
    if not batch then return stock(panel, ...) end
    local request, action = batch.finishRequest, batch.queue.current
    batch.finishRequest = nil
    if request and request.action == action and request.native == action.action
        and request.generation == batch.queue.toolkitOperationGeneration then
        -- Stock completion takes its early-finish path, including delayed PutBack.
        return false
    end
    local queued, added
    if keepsQueuePosition(batch) then
        queued, added = insertIterationChildren(batch, action, stock, panel, ...)
    else
        queued = stock(panel, ...)
    end
    if queued and currentBatch(batch) then
        batch.nextIteration = {remaining = panel.craftTimes, generation = batch.queue.toolkitOperationGeneration,
            resolve = added == 1 and batch.list[2] or nil}
    end
    return queued
end

local function includePendingReturns(batch, resources, carriedOrigins)
    for _, entry in ipairs(batch.panel.ncReturnEntries or {}) do
        local item = batch.root:getItemById(entry.itemId)
        if item and item:getContainer() == batch.root then
            local destination = entry.originalContainer
            if entry.worldOrigin or not destination or destination:getType() == "floor"
                or batch.allCompatible and not destination:isInCharacterInventory(batch.actor) then return false end
            resources.items[entry.itemId] = true
            resources.itemTypes[item:getFullType()] = true
            if carriedOrigins then carriedOrigins[destination] = true end
            Toolkit.ActionQueuePolicy.addContainerResources(resources, destination)
            if resources.knownInputs == false then return false end
        end
    end
    return true
end

local function laterIterationWait(batch, callback)
    local wait = batch.queue.current
    local record = wait and actionRecord(wait)
    local preparation = record and record.laterPreparation
    local enrolled = callback == panelMethods.onNCInputTransfersReady and preparation
        and preparation.wait == wait and recordMatches(record, batch, wait)
    if wait and batch.list[1] == wait and wait.Type == pendingType
        and (enrolled or wait.onCompleteFunc == callback) and waitArgsMatch(wait.onCompleteArgs, batch.panel)
        and Proof.closure(wait.perform, transferSource) and Proof.closure(wait.stop, transferSource)
        and Toolkit.ActionQueueLifecycle.current(batch.actor) == wait then return wait end
end

local function enrollLaterPreparation(batch, first, last, episode)
    local list, panel = batch.list, batch.panel
    local ids, wait = panel.ncPendingTransferIds, list[last]
    if last - first < 2 or not denseSequence(ids, last - first)
        or not wait or wait.Type ~= pendingType or wait.character ~= batch.actor
        or wait.toolkitQueueOperation ~= batch.token or wait.forceCancel ~= nativeForceCancel
        or wait.action or wait.started or wait.onStartFunc or wait.onCancelFunc or wait.onFailFunc
        or not Proof.closure(wait.perform, transferSource) or not Proof.closure(wait.stop, transferSource)
        or wait.onCompleteFunc ~= panelMethods.onNCInputTransfersReady or not waitArgsMatch(wait.onCompleteArgs, panel) then return end
    local selectedInputs = {}
    local recipe, resources, inputTypes, origins, worldInputs = exactItemInputs(panel, true, true, false, selectedInputs)
    if recipe ~= batch.recipe or not includePendingReturns(batch, resources, origins) then return end
    local inputs = captureIterationInputs(panel, selectedInputs, batch.root)
    if not inputs then return end
    local policy, seen = Toolkit.ActionQueuePolicy, {}
    local preparation = {episode = episode, wait = wait, ids = ids, inputs = inputs, actions = {}, runs = {}}
    local sourceRun, previousSource
    for index = first, last - 1 do
        local action = list[index]
        local item, source = action and action.item, action and action.srcContainer
        local id = ids[index - first + 1]
        local world = worldInputs and worldInputs[id]
        if not item or not source or seen[id] or id ~= item:getID() or not inputTypes[id]
            or (world or not source:isInCharacterInventory(batch.actor))
                and (not world or world.item ~= item or world.origin.source ~= source)
            or action.Type ~= "ISInventoryTransferAction" or action.character ~= batch.actor
            or action.toolkitQueueOperation ~= batch.token or action.forceCancel ~= nativeForceCancel
            or action.action or action.started or action.onStartFunc or action.onCancelFunc or action.onFailFunc
            or action.onCompleteFunc or action.destContainer ~= batch.root
            or item:getContainer() ~= source or source:getItemById(id) ~= item or action.allowMissingItems
            or not singletonTransfer(action, item) or not policy.matchesNeatTransferBinding(action, action.stop) then return end
        seen[id] = true
        local ordinal = index - first + 1
        preparation.actions[ordinal] = action
        if source ~= previousSource then
            local runIndex = #preparation.runs + 1
            sourceRun = {preparation = preparation, index = runIndex, first = ordinal, executor = action}
            preparation.runs[runIndex] = sourceRun
        elseif not mergeObserverInstalled then return end
        sourceRun.last = ordinal
        previousSource = source
    end
    preparation.actions[#preparation.actions + 1] = wait

    batch.resources, batch.inputTypes, batch.carriedOrigins, batch.worldInputs = resources, inputTypes, origins, worldInputs
    for _, action in ipairs(preparation.actions) do
        if not enrollAction(batch, action, action == wait) then return end
        actionRecord(action).laterPreparation = preparation
    end
    for _, run in ipairs(preparation.runs) do
        local record = actionRecord(run.executor)
        record.laterRun = run
        if run.first == run.last then
            record.observeSingletonPickup = true
        else
            local executor = run.executor
            run.groups, run.head = executor.queueList, executor.queueList[1]
            run.headItems, run.cursor, run.pickups, run.byItem = run.head.items, 1, {}, {}
            for ordinal = run.first, run.last do
                local action = preparation.actions[ordinal]
                local pickup = {record = actionRecord(action), id = ids[ordinal], fullType = action.item:getFullType(),
                    time = action.queueList[1].time, ordinal = ordinal - run.first + 1}
                run.pickups[pickup.ordinal] = pickup
                run.byItem[action.item] = pickup
            end
            record.mergedPreparation = run
        end
    end
    batch.laterPreparation = preparation
end

local function laterIterationResolve(stock, panel, ...)
    local batch, episode = laterIterationOwner(panel)
    local resolve = batch and laterIterationWait(batch, panelMethods.onNCProgressiveResolveReady)
    local ordered = resolve and keepsQueuePosition(batch) and episode.resolve == resolve
        and resolve.toolkitQueueOperation == batch.token
    if not resolve or not (ordered or batch.allCompatible) then return stock(panel, ...) end
    local list = batch.list
    local count, nextAction = #list, list[2]
    local result
    if ordered then result = insertIterationChildren(batch, resolve, stock, panel, ...)
    else result = stock(panel, ...) end
    -- The operation router inserts synchronous continuation work directly
    -- behind the current resolve, ahead of any unrelated pre-existing tail.
    local last = 1 + #list - count
    if currentBatch(batch) and list[1] == resolve and list[last + 1] == nextAction
        and panel.craftTimes == episode.remaining then
        local ready = list[last]
        if ordered and last > 1 and ready.toolkitQueueOperation == batch.token then episode.ready = ready end
        if batch.allCompatible then enrollLaterPreparation(batch, 2, last, episode) end
    end
    return result
end

local function laterIterationReady(stock, panel, ...)
    local batch, episode = laterIterationOwner(panel)
    local ready = batch and laterIterationWait(batch, panelMethods.onNCInputTransfersReady)
    if not ready then return stock(panel, ...) end
    local ordered = keepsQueuePosition(batch) and episode.ready == ready
        and ready.toolkitQueueOperation == batch.token
    local confirmed = NC_VanillaInputTransfer.arePendingTransfersInMain(panel)
    if not confirmed then
        if not ordered then return stock(panel, ...) end
        local result, added = insertIterationChildren(batch, ready, stock, panel, ...)
        -- The stock wait may retry once inventory replication catches up.
        episode.ready = added == 1 and batch.list[2] or nil
        return result
    end
    local list = batch.list
    batch.laterPreparation, batch.nextIteration = nil, nil
    -- Let the stock barrier restore the exact IDs selected for this iteration.
    local count, nextAction = #list, list[2]
    local result
    if ordered then result = insertIterationChildren(batch, ready, stock, panel, ...)
    else result = Operations.runWith(batch.token, stock, panel, ...) end
    local inserted = list[2] ~= nextAction and list[3] == nextAction
    local action = list[inserted and 2 or count + 1]
    if currentBatch(batch) and #list == count + 1 and action.Type == "ISHandcraftAction"
        and action.toolkitQueueOperation == batch.token then
        local recipe, resources, inputTypes, carriedOrigins = exactItemInputs(panel, batch.allCompatible)
        if recipe == batch.recipe and includePendingReturns(batch, resources, carriedOrigins) and enrollAction(batch, action) then
            batch.resources, batch.inputTypes, batch.carriedOrigins = resources, inputTypes, carriedOrigins
        end
    end
    return result
end

local function exactWornOutput(batch)
    if idleOutputMode(batch.panel) ~= "bag" then return end
    local selection = batch.panel.outputDestination
    local id, fullType = selection.bagId, selection.bagType
    if type(id) ~= "number" or type(fullType) ~= "string" or fullType == "" then return end
    local actor, root = batch.actor, batch.root
    if actor:getInventory() ~= root or actor:getVehicle() then return end
    local bag = root:getItemWithID(id)
    if not instanceof(bag, "InventoryContainer") or bag:getFullType() ~= fullType
        or bag:getContainer() ~= root then return end
    local container = bag:getInventory()
    local adapters = Toolkit.ActionQueueItemEditAdapters
    local worn = adapters and adapters.directWornContainer
    if Proof.closure(worn, "ActionQueueItemEditAdapters.lua") and worn(container, actor) then
        return container
    end
end

local function recipeOutputWeight(recipe)
    -- Check a worst-case load of fresh plain outputs. Replacements, prepared
    -- containers and equipped results need separate native weight evidence.
    local inputs, outputs = recipe:getInputs(), recipe:getOutputs()
    for i = 0, inputs:size() - 1 do
        local input = inputs:get(i)
        if input:isReplace() or input:getCreateToItemScript() then return end
    end
    local total = 0
    for i = 0, outputs:size() - 1 do
        local output = outputs:get(i)
        if output:getResourceType() ~= ResourceType.Item or output:isVariableAmount() or output:isApplyOnTick()
            or output:isReplaceInput() or output:hasFlag(OutputFlag.EquipSecondary)
            or output:hasFlag(OutputFlag.SetActivated) then return end
        local count = output:getIntAmount()
        if count < 0 or count ~= output:getAmount() then return end
        local weight, items = 0, output:getPossibleResultItems()
        for j = 0, items:size() - 1 do
            local item = items:get(j)
            local kind, actual = tostring(item:getItemType()), item:getActualWeight()
            if (kind ~= "base:normal" and not (kind == "base:weapon" and not item:getAmmoType()))
                or item:getCount() ~= 1 or item:getObsolete() or item:hasComponents()
                or item:getLuaCreate() or item:getItemConfig() or item:getItemConfigKey()
                or type(actual) ~= "number" or actual ~= actual or actual < 0 or actual == math.huge then return end
            weight = math.max(weight, actual)
        end
        total = total + weight * count
    end
    if total < math.huge then return total end
end

local function outputBagFits(batch)
    local container = exactWornOutput(batch)
    if container ~= batch.outputBag then return false end
    local extra = recipeOutputWeight(batch.recipe)
    if not extra then return false end
    local occupied, capacity = Weights.capacity(container, batch.actor), container:getEffectiveCapacity(batch.actor)
    -- Ignore space that any later preparation transfer may free in this bag.
    return occupied ~= nil and type(capacity) == "number" and capacity < math.huge
        and occupied + extra + 0.01 <= capacity
end

local function routeSelectionCurrent(batch)
    local panel = batch.panel
    return batch.routeSelection ~= nil and panel.outputDestination == batch.routeSelection
        and panel.outputDestination.mode == batch.routeMode
end

local function routedCapture(batch)
    local panel = batch.panel
    local capture = panel._ncOutputCapture
    if batch.routeSelection and capture and capture.recipe == batch.recipe and capture.selection
        and capture.selection.mode == batch.routeMode and panel.craftTimes == 1
        and not panel._ncOutputPending then return capture end
end

local function routedCraftCanStop(action, batch)
    local capture = routedCapture(batch)
    if not capture then return end
    local lifecycle = Toolkit.ActionQueueLifecycle
    if isClient() and (not lifecycle or not lifecycle.hasNativeStopBridge or not lifecycle.hasNativeStopBridge()) then return end
    local allowed, receipt = craftCanStop(action, batch)
    if allowed then return capture, receipt end
end

local function waitingMoveResources(batch, context)
    local routed = not batch.outputBag and routeSelectionCurrent(batch) and not batch.actor:getVehicle()
        and idleOutputMode(batch.panel) == batch.routeMode
    if not batch.outputBag and not routed and ((batch.waitingCancelOnly and not batch.fluidBinding and not batch.placedInputs)
        or not inventoryOutput(batch.panel)) then return false end
    local cache = context.neatMoveResources
    if not cache then cache = {}; context.neatMoveResources = cache end
    if cache[batch] ~= nil then return cache[batch] end
    cache[batch] = false
    for _, action in ipairs(batch.initialPreparation) do
        if action.Type == "ISInventoryTransferAction"
            and not action.srcContainer:isInCharacterInventory(batch.actor) then
            -- Waiting preparation already revalidates the exact same-square
            -- placed object, floor projection and native pickup binding.
            if not (batch.placedInputs and batch.placedInputs[action.item:getID()]) then
                local origin = batch.waitingWorldOrigins and batch.waitingWorldOrigins[action]
                if not origin or not worldOriginMatches(action.srcContainer, origin)
                    or not stationaryWorldStorage(action.srcContainer, batch.actor) then return false end
            end
        end
    end
    local craft = Toolkit.ActionQueueCraft
    local qualify = craft and craft.plainHandcraftResources
    if not Proof.closure(qualify, "ActionQueueCraft.lua") then return false end
    if batch.fluidBinding and not waitingFluidIsCurrent(batch) then return false end
    local resources = qualify(batch.recipe, batch.fluidScripts)
    if not resources or batch.outputBag and not outputBagFits(batch)
        or routed and not recipeOutputWeight(batch.recipe) then return false end
    cache[batch] = resources
    return resources
end

-- Read only private producer identity before choosing the demotion verifier.
function Neat.keepMovedBatchPosition(queue, anchor)
    local record = actionRecord(anchor)
    local batch = record and record.batch
    if batch and batch.queue == queue and batch.wait == anchor and batch.quantity > 1
        and currentBatch(batch) and not batch.token.toolkitStarted and not batch.token.toolkitCancelled then
        batch.orderedGeneration = queue.toolkitOperationGeneration or 0
        return true
    end
    return false
end

function Neat.ownsWaitingAnchor(queue, anchor)
    local record = actionRecord(anchor)
    local batch = record and record.batch
    return batch ~= nil and queue == batch.queue and anchor == batch.wait
end

function Neat.waitingCraftFits(queue, anchor, context, weights)
    local record = actionRecord(anchor)
    local batch = record and record.batch
    if not batch or queue ~= batch.queue or anchor ~= batch.wait or not currentBatch(batch)
        or batch.actor:getVehicle() or batch.actor:getInventory() ~= batch.root
        or batch.root:getAcceptItemFunction() or batch.root:getOnlyAcceptCategory()
        or not waitingMoveResources(batch, context) then return false end
    local extra = recipeOutputWeight(batch.recipe)
    if not extra then return false end
    for _, action in ipairs(batch.initialPreparation) do
        if action.Type == "ISInventoryTransferAction" then
            local weight = weights.unequipped(action.item)
            if not weight then return false end
            extra = extra + weight
        end
    end
    -- The book is still in the live carried load. Credit neither ingredient
    -- removal, reduced bag contents, nor the later return to the shelf.
    local carried, capacity = weights.capacity(batch.root, batch.actor), batch.root:getEffectiveCapacity(batch.actor)
    return carried ~= nil and type(capacity) == "number" and capacity < math.huge
        and carried + extra + 0.01 <= capacity
end

-- The local wait can finish without starting the next craft. Its only
-- remaining effect is the continuation, which the admitted cancellation skips.
local function laterInputReady(batch, preparation)
    local wait = preparation.wait
    if batch.queue.current ~= wait
        or batch.list[1] ~= wait or not wait.action or wait._isAddingActions
        or wait.onStartFunc or wait.onCancelFunc or wait.onFailFunc
        or (batch.list[2] and batch.list[2].toolkitQueueOperation == batch.token)
        or not laterPreparationCurrent(batch, preparation) then return false end
    return laterRunsPaid(batch, preparation, #preparation.runs)
end

local function inspect(action, context)
    local record = actionRecord(action)
    local batch = record and record.batch
    local preparation = record and record.laterPreparation
    if not batch or batch.unreviewed or not currentBatch(batch) or not panelIsCurrent(batch.panel)
        or batch.token.toolkitCancelled or not recordMatches(record, batch, action, record.mergedPreparation ~= nil) then return end
    local single = batch.quantity == 1
    local active = batch.queue.current == action and batch.list[1] == action
    local routedBody = single and active and record.kind == "ISHandcraftAction" and routedCraftCanStop(action, batch)
    local output = idleOutputMode(batch.panel)
    local fullContract = output == "inventory" and not batch.waitingCancelOnly
    if not fullContract and not routedBody and (not single or batch.allCompatible
        or not (output == "inventory" or routedOutputModes[output])) then return end
    if preparation then
        local cache = context and context.neatPreparation
        if context and not cache then cache = {}; context.neatPreparation = cache end
        local allowed = cache and cache[preparation]
        local current = batch.queue.current
        if allowed == nil then
            local activeRecord = current and actionRecord(current)
            local run = activeRecord and activeRecord.mergedPreparation
            if current == preparation.wait then
                allowed = laterInputReady(batch, preparation) and "ready" or false
            elseif run then
                allowed = mergedPickupCanFinish(batch, run) and "merged" or false
            else
                allowed = pickupCanFinish(batch) and "pickup" or false
            end
            if cache then cache[preparation] = allowed end
        end
        local activePickup = action == current and (allowed == "pickup" or allowed == "merged")
        local ready = allowed == "ready" and preparation.wait == action
        local canCancel = allowed == "merged" or allowed == "pickup" or ready
        return {items = batch.resources.items, itemTypes = batch.resources.itemTypes,
            containerOwners = batch.resources.containerOwners, targets = batch.resources.targets,
            knownInputs = false, unknownOutputs = true, callbacksSafe = true, forceCancel = record.forceCancel,
            cancelAsOperation = true, cancelOperation = canCancel, cancelWaiting = canCancel,
            preparationFinish = activePickup or ready, finishPickupGroup = activePickup and allowed == "merged"}
    end
    local prepared = fullContract and single and active and record.kind == pendingType
        and iterationInputsCurrent(batch, batch.initialInputs)
        and NC_VanillaInputTransfer.arePendingTransfersInMain(batch.panel) == true
    local mode = record.kind ~= "ISHandcraftAction" and not prepared
        and preparationMode(batch, context, fullContract or batch.finishPickupOnly)
    local waiting = mode == "cancel-waiting"
    local allow = prepared or mode == "finish-pickup" or waiting
    local move = waiting and context and context.movePlanning and waitingMoveResources(batch, context)
    local crafting = (fullContract or batch.fluidBody and output == "inventory")
        and active and record.kind == "ISHandcraftAction"
    local startedCraft = not not routedBody or single and crafting and craftCanStop(action, batch)
    local finishIteration = not single and crafting and canFinishIteration(action, record)
    return {items = batch.resources.items, itemTypes = batch.resources.itemTypes,
        containerOwners = batch.resources.containerOwners, targets = batch.resources.targets,
        knownInputs = false, unknownOutputs = true, callbacksSafe = true, cancelOperation = allow or startedCraft or finishIteration,
        waitingOrder = not not move,
        waitingOnlyMove = move and (not single or batch.waitingCancelOnly or batch.waitingWorldOrigins ~= nil) or nil,
        movedBatchAnchor = move and not single and batch.wait or nil,
        dynamicInputs = move and move.dynamicInputs or nil,
        outputTypes = move and move.outputTypes or nil,
        cancelWaiting = allow or finishIteration, cancelAsOperation = true, forceCancel = record.forceCancel,
        finishRequested = batch.finishRequest ~= nil,
        routedStop = routedBody and isClient() or nil,
        preparationFinish = active and (mode == "finish-pickup" or finishIteration),
        -- The craft owns its native cancel and completion notifications.
        -- Inventory transfers instead settle through their item transaction.
        interrupt = (prepared or startedCraft) and "audited-stop" or finishIteration and "finish-step" or nil}
end

local function ownedPutBack(action)
    local job = stockReturnJobs and stockReturnJobs[action.character]
    local pending = job and job.pending
    if pending and pending.action == action then return job, pending end
end

local function directlyCarriedDestination(root, destination)
    local bag = destination and destination:getContainingItem()
    return bag and bag:getItemContainer() == destination and bag:getContainer() == root
        and root:getItemById(bag:getID()) == bag
end

local vehicleCargo = {TruckBed = true, TruckBedOpen = true, TrailerTrunk = true}

local function putBackDestination(actor, root, destination, item)
    if directlyCarriedDestination(root, destination) then return true end
    if not destination or destination == root then return end
    local saved = NC_ReturnToPlace.getSavedContainerOrigin(item)
    local origins = NC_ReturnToPlace.liveContainerOrigins
    if not saved or type(origins) ~= "table" or origins[item:getID()] ~= destination then return end

    local bag = destination:getContainingItem()
    if bag then
        local adapters = Toolkit.ActionQueueItemEditAdapters
        local carried = adapters and adapters.pendingCarriedContainer
        if saved.kind ~= "bag" or saved.bagId ~= bag:getID()
            or not Proof.closure(carried, "ActionQueueItemEditAdapters.lua") then return end
        local _, owners = carried(destination, actor)
        if not owners then return end
        local containers = {}
        for _, owner in pairs(owners) do containers[#containers + 1] = owner.item:getItemContainer() end
        return {owners = owners, containers = containers}
    end

    local part = destination.getVehiclePart and destination:getVehiclePart()
    if not part or not vehicleCargo[part:getId()] or part:getItemContainer() ~= destination
        or saved.kind ~= "session" or saved.containerType ~= destination:getType() or actor:getVehicle()
        or not destination:isExistYet() or destination:getAcceptItemFunction()
        or destination:getOnlyAcceptCategory() then return end
    local vehicle, index = part:getVehicle(), part:getIndex()
    if not vehicle or not instanceof(vehicle, "BaseVehicle") or destination:getParent() ~= vehicle
        or vehicle:getPartById(part:getId()) ~= part or getVehicleById(vehicle:getId()) ~= vehicle
        or not vehicle:isStopped() then return end
    local square, here, area = vehicle:getCurrentSquare(), actor:getCurrentSquare(), part:getArea()
    if not square or not here or square:getZ() ~= here:getZ() or not area
        or not vehicle:isInArea(area, actor) or not vehicle:canAccessContainer(index, actor) then return end
    return {vehicle = vehicle, part = part, index = index, square = square, containers = {destination}}
end

local function samePutBackDestination(left, right)
    if left == right then return true end
    if type(left) ~= "table" or type(right) ~= "table" then return false end
    if left.vehicle or right.vehicle then
        return left.vehicle == right.vehicle and left.part == right.part
            and left.index == right.index and left.square == right.square
    end
    for id, owner in pairs(left.owners) do
        local current = right.owners[id]
        if not current or current.item ~= owner.item or current.location ~= owner.location then return false end
    end
    for id in pairs(right.owners) do if not left.owners[id] then return false end end
    return true
end

Neat.samePutBackDestination = samePutBackDestination

local function containerPutBackBinding(action, wrappedStop, originalStop)
    local job, pending = ownedPutBack(action)
    if not job or not NC_VanillaInputTransfer or NC_VanillaInputTransfer.activeReturnJobs ~= stockReturnJobs then return end
    local entry = pending.entry
    local actor, item, destination = action.character, action.item, action.destContainer
    local callback = NC_ReturnToPlace.onContainerTransferComplete
    local args = action.onCompleteArgs
    if not entry or job.entries[job.index] ~= entry or job.panel.player ~= actor
        or job.panel.ncReturnEntries ~= job.entries or not panelIsCurrent(job.panel)
        or entry.worldOrigin or entry.originalContainer ~= destination or not action.allowMissingItems
        or not item or item:getID() ~= entry.itemId or action.dontAdd or not singletonTransfer(action, item)
        or type(args) ~= "table" or getmetatable(args) or args[1] ~= item or args[2] ~= destination
        or not Toolkit.ActionQueuePolicy.matchesTransferCompletionBinding(action, callback, wrappedStop, originalStop) then return end
    for index in pairs(args) do if index ~= 1 and index ~= 2 then return end end
    local root = actor:getInventory()
    if action.srcContainer ~= root or item:getContainer() ~= root or root:getItemById(entry.itemId) ~= item then return end
    return job, pending
end

local function containerPutBack(action, wrappedStop, originalStop)
    local job, pending = containerPutBackBinding(action, wrappedStop, originalStop)
    if not job then return end
    local actor, item, destination = action.character, action.item, action.destContainer
    if putBackDestination(actor, action.srcContainer, destination, item) then return job, pending end
    if not stationaryWorldStorage(destination, actor) then return end
    local saved = NC_ReturnToPlace.getSavedContainerOrigin(item)
    local origins = NC_ReturnToPlace.liveContainerOrigins
    if not saved or saved.kind ~= "session" or type(origins) ~= "table" or origins[item:getID()] ~= destination then return end
    local storage = captureWorldOrigin(destination, actor)
    if storage then return job, pending, nil, storage end
end

local function waitingPutBack(actor)
    local job = actor and stockReturnJobs and stockReturnJobs[actor]
    local panel = job and job.panel
    if not panel or panel.player ~= actor or panel.ncReturnEntries ~= job.entries
        or type(panel.ncReturnEntryItems) ~= "table" or not panelIsCurrent(panel)
        or NC_VanillaInputTransfer.activeReturnJobs ~= stockReturnJobs
        or not Toolkit.Settings.actionQueue() or actor:isDead() or actor:isAsleep() then return end
    local index = job.index
    if type(index) ~= "number" or index < 1 or index > #job.entries then return end
    local pending = job.pending
    if pending and (pending.entry ~= job.entries[index] or not pending.action
        or pending.action.character ~= actor) then return end
    -- Even if the native row is gone, stock still owns settlement of this slot.
    return job, pending and index + 1 or index, actor:getInventory()
end

local placementCoordinates = {"x", "y", "z", "offX", "offY", "offZ", "rotX", "rotY", "rotZ"}
local function samePlacedOrigin(origin, saved)
    if type(origin) ~= "table" or type(saved) ~= "table" or origin.version ~= 1 or saved.version ~= 1
        or type(origin.extendedPlacement) ~= "boolean" or type(origin.ignoreRemoveSandbox) ~= "boolean"
        or not (origin.extendedPlacement or origin.ignoreRemoveSandbox)
        or origin.extendedPlacement ~= saved.extendedPlacement
        or origin.ignoreRemoveSandbox ~= saved.ignoreRemoveSandbox then return false end
    for _, key in ipairs(placementCoordinates) do
        local value = origin[key]
        if type(value) ~= "number" or value ~= saved[key] or math.abs(value) == math.huge then return false end
    end
    return true
end

local function waitingPutBackItem(job, root, entry, allowPlaced)
    if not entry or type(entry.itemId) ~= "number"
        or job.panel.ncReturnEntryItems[entry.itemId] ~= true then return end
    local item = root:getItemById(entry.itemId)
    if not item or item:getContainer() ~= root or item:getIsCraftingConsumed() then return end
    local saved = NC_ReturnToPlace.getSavedOrigin(item)
    local destination, origin = entry.originalContainer, entry.worldOrigin
    if origin then
        if allowPlaced and destination and destination:getType() == "floor" and not item:getWorldItem()
            and samePlacedOrigin(origin, saved) then return item, origin end
    elseif not saved then
        local proof = putBackDestination(job.panel.player, root, destination, item)
        if proof then return item, nil, proof end
    end
end

local function stationaryPutBackSquare(actor, item, origin)
    if actor:getVehicle() or actor:isEquipped(item) or instanceof(item, "InventoryContainer") then return end
    local here = actor:getCurrentSquare()
    local square = here and getCell():getGridSquare(origin.x, origin.y, origin.z)
    -- Same reach checks as the stock placement branch that never queues a walk.
    if square and square:isAdjacentTo(here) and not square:isBlockedTo(here) then return square end
end

function Neat.pendingPutBack(actor)
    local job, first, root = waitingPutBack(actor)
    if not root or first > #job.entries then return end
    local rows, segment, placementsBefore = {}, 1, 0
    for index = first, #job.entries do
        local entry = job.entries[index]
        local item, origin, destinationProof = waitingPutBackItem(job, root, entry, true)
        local movable = item and (not origin or stationaryPutBackSquare(actor, item, origin) ~= nil)
        if item then
            rows[#rows + 1] = {job = job, entry = entry, item = item, entryIndex = index,
                destination = entry.originalContainer, destinationProof = destinationProof,
                segment = segment, placed = origin ~= nil, origin = origin, movable = movable,
                placementsBefore = placementsBefore}
        end
        if not movable then segment, placementsBefore = segment + 1, 0
        elseif origin then placementsBefore = placementsBefore + 1 end
    end
    return rows
end

local function waitingPutBackIndex(job, first, root, row, allowPlaced)
    if type(row) ~= "table" or row.job ~= job or not row.entry or not row.item then return end
    for index = first, #job.entries do
        local entry = job.entries[index]
        if entry == row.entry and entry.originalContainer == row.destination then
            local item, origin, destinationProof = waitingPutBackItem(job, root, entry, allowPlaced)
            if item == row.item and origin == row.origin
                and samePutBackDestination(row.destinationProof, destinationProof) then return index end
            return
        end
    end
end

function Neat.keepPendingPutBack(actor, row)
    local job, first, root = waitingPutBack(actor)
    local index = root and waitingPutBackIndex(job, first, root, row, true)
    if not index then return false end
    -- Preserve the saved manual origin. The stock worker never sees this slot.
    job.panel.ncReturnEntryItems[row.entry.itemId] = nil
    table.remove(job.entries, index)
    return true
end

local function addFloorWeight(floors, square, item)
    local load = floors[square] or square:getTotalWeightOfItemsOnFloor()
    local weight = item:getUnequippedWeight()
    if type(weight) ~= "number" or not (weight >= 0 and load + weight <= 50) then return false end
    floors[square] = load + weight
    return true
end

local function putBackTargets(transfer)
    return type(transfer.proof) == "table" and transfer.proof.containers or {transfer.destination}
end

local function sharedPutBackCapacity(actor, job, root, first, transfers)
    local seen, shared, hasShared = {}, {}, false
    for _, transfer in ipairs(transfers) do
        for _, container in ipairs(putBackTargets(transfer)) do
            if seen[container] then
                shared[container] = {amount = 0, count = 0}
                hasShared = true
            end
            seen[container] = true
        end
    end
    if not hasShared then return true end
    local function add(transfer)
        local weight
        for _, container in ipairs(putBackTargets(transfer)) do
            local load = shared[container]
            if load then
                weight = weight or Weights.unequipped(transfer.item)
                if not weight then return false end
                load.amount, load.count = load.amount + weight, load.count + 1
            end
        end
        return true
    end
    for _, transfer in ipairs(transfers) do if not add(transfer) then return false end end
    -- Include unchanged earlier stock jobs when they can spend the same room.
    -- A paid transfer is already reflected in live capacity, not counted again.
    for index = job.index, first - 1 do
        local entry = job.entries[index]
        if root:getItemById(entry.itemId) and not entry.worldOrigin then
            local item, _, proof = waitingPutBackItem(job, root, entry)
            if not item or not add({item = item, destination = entry.originalContainer, proof = proof}) then return false end
        end
    end
    for container, load in pairs(shared) do
        local occupied = Weights.capacity(container, actor)
        local capacity = container:getEffectiveCapacity(actor)
        local total = occupied and Weights.shiftedCapacity(occupied, load.amount, load.count)
        if not total or type(capacity) ~= "number" or not (total <= capacity) then return false end
    end
    return true
end

local function waitingPutBackSpan(actor, job, root, from, to)
    local floors, fromPlaced, extended
    local placements = 0
    local carried = {}
    local first, last = math.min(from, to), math.max(from, to)
    for index = first, last do
        local entry = job.entries[index]
        local item, origin, destinationProof = waitingPutBackItem(job, root, entry, true)
        if not item then return false end
        if origin then
            local square = stationaryPutBackSquare(actor, item, origin)
            if not square then return false end
            floors = floors or {}
            if not addFloorWeight(floors, square, item) then return false end
            placements = placements + 1
            fromPlaced = fromPlaced or index == from
        else
            carried[#carried + 1] = {item = item, destination = entry.originalContainer, proof = destinationProof}
            extended = extended or type(destinationProof) == "table"
        end
    end
    if not floors and not extended then return true end
    -- Moving a placed return preserves the order of the container transfers.
    -- A container transfer crossing placements must preserve that order too.
    if floors and not fromPlaced and #carried > 1 then return false end
    if placements > 1 then
        -- An earlier pending or submitted placement can use the same space
        -- before the swapped returns. Do not ignore that unchanged prefix.
        for index = job.index, first - 1 do
            local entry = job.entries[index]
            local item, origin = waitingPutBackItem(job, root, entry, true)
            if not item and root:getItemById(entry.itemId) then return false end
            if origin then
                local square = stationaryPutBackSquare(actor, item, origin)
                if not square or floors[square] and not addFloorWeight(floors, square, item) then return false end
            end
        end
    end
    for _, transfer in ipairs(carried) do
        local item, destination = transfer.item, transfer.destination
        if instanceof(item, "InventoryContainer") or actor:isEquipped(item) or destination:getAcceptItemFunction()
            or not root:isRemoveItemAllowed(item) or not destination:hasRoomFor(actor, item) then return false end
    end
    return not extended or sharedPutBackCapacity(actor, job, root, first, carried)
end

function Neat.movePendingPutBack(actor, row, target, after)
    local job, first, root = waitingPutBack(actor)
    if not root or type(after) ~= "boolean" then return false end
    local from = waitingPutBackIndex(job, first, root, row, true)
    local to = waitingPutBackIndex(job, first, root, target, true)
    if not from or not to or from == to then return false end
    if from < to then to = to - 1 end
    if after then to = to + 1 end
    if from == to or not waitingPutBackSpan(actor, job, root, from, to) then return false end
    table.insert(job.entries, to, table.remove(job.entries, from))
    return true
end

local function capturePlacedReturn()
    local class, drop = NC_ReturnPlacedItemAction, ISDropWorldItemAction
    if not class or not drop or getmetatable(class) ~= drop
        or not Proof.matches("media/lua/shared/Neat_Crafting/" .. placedReturnType .. ".lua", 1912816228, mod, true)
        or not Proof.matches("media/lua/shared/TimedActions/ISDropWorldItemAction.lua", 3502657450, nil, true) then return end
    local owners = {
        {class, placedReturnType, {"new", "isValid", "complete"}},
        -- SaucedCarts wraps base new, isValid and complete, including after
        -- install. None owns the stop of an already allocated placement.
        {drop, "ISDropWorldItemAction", {"start", "update", "stop", "perform"}},
        {ISBaseTimedAction, "ISBaseTimedAction", {"forceStop"}},
    }
    local watch = {{owner = _G, keys = {placedReturnType, "ISDropWorldItemAction", "ISBaseTimedAction"}}}
    for _, spec in ipairs(owners) do
        for _, name in ipairs(spec[3]) do
            if not Proof.closure(spec[1][name], spec[2] .. ".lua") then return end
        end
        watch[#watch + 1] = {owner = spec[1], keys = spec[3]}
    end
    local current = Proof.captureBindings(watch)
    if current then
        placedReturnClass, placementBindingsCurrent = class, current
        placedReturnMethods = {start = drop.start, update = drop.update, stop = drop.stop,
            perform = drop.perform, isValid = class.isValid, complete = class.complete, forceStop = ISBaseTimedAction.forceStop}
    end
end

local function placedPutBackBinding(action, wrappedStop, originalStop)
    local job, pending = ownedPutBack(action)
    if not job or not placementBindingsCurrent or getmetatable(action) ~= placedReturnClass
        or not placementBindingsCurrent() or NC_VanillaInputTransfer.activeReturnJobs ~= stockReturnJobs then return end
    local panel, entry, actor = job.panel, pending.entry, action.character
    if not entry or job.entries[job.index] ~= entry or panel.player ~= actor
        or panel.ncReturnEntries ~= job.entries or type(panel.ncReturnEntryItems) ~= "table"
        or not panelIsCurrent(panel) or action.onCompleteFunc or action.isPlaceItem ~= true
        or action.isMultiple ~= false then return end
    for name, method in pairs(placedReturnMethods) do
        if name == "stop" and wrappedStop then
            if action.stop ~= wrappedStop or originalStop ~= method then return end
        elseif action[name] ~= method then return end
    end
    local origin = entry.worldOrigin
    if type(origin) ~= "table" or not action.item or action.item:getID() ~= entry.itemId or not action.sq
        or action.sq ~= getCell():getGridSquare(origin.x, origin.y, origin.z)
        or action.xoffset ~= origin.offX or action.yoffset ~= origin.offY or action.zoffset ~= origin.offZ
        or action.ncRotX ~= origin.rotX or action.ncRotY ~= origin.rotY or action.rotation ~= origin.rotZ
        or action.ncIgnoreRemoveSandbox ~= origin.ignoreRemoveSandbox
        or action.ncExtendedPlacement ~= origin.extendedPlacement
        or action.ncClearContainerOrigin ~= (origin.clearContainerOrigin == true) then return end
    return job, pending
end

local function placedPutBack(action, wrappedStop, originalStop)
    local job, pending = placedPutBackBinding(action, wrappedStop, originalStop)
    if not pending then return end
    local item, origin = waitingPutBackItem(job, action.character:getInventory(), pending.entry, true)
    if origin and action.item == item then return job, pending, origin end
end

local function canDeferPutBack(action, job, pending, origin, storage)
    if storage then
        local item, actor, destination = action.item, action.character, action.destContainer
        return not item:isFavorite() and not actor:isEquipped(item) and not instanceof(item, "InventoryContainer")
            and action.srcContainer:isRemoveItemAllowed(item) and destination:hasRoomFor(actor, item)
    end
    if not origin then
        return waitingPutBackItem(job, action.srcContainer, pending.entry) == action.item
    end
    local item = action.item
    local square = stationaryPutBackSquare(action.character, item, origin)
    return square and square == action.sq
        and square:getTotalWeightOfItemsOnFloor() + item:getUnequippedWeight() <= 50
end

local function startedPlacementReceipt(action)
    if action.Type ~= placedReturnType then return end
    local acknowledgements = Toolkit.ActionQueueAcknowledgements
    local receipt = acknowledgements and acknowledgements.capture and acknowledgements.capture(action)
    if receipt and receipt.kind == placedReturnType and receipt.state == "started" then return receipt end
end

local function canStopPutBack(action, receipt)
    local lifecycle = Toolkit.ActionQueueLifecycle
    if isClient() and not receipt or not action.action or not lifecycle.hasNativeStopBridge or not lifecycle.hasNativeStopBridge()
        or action.Type == "ISInventoryTransferAction" and (action.transactionId ~= 0 or not action.started) then
        return false
    end
    local native = action.action
    local queue = ISTimedActionQueue.queues[action.character]
    return queue and queue.current == action and queue.queue[1] == action
        and native:isStarted() and not native:finished() and not native:isForceComplete()
end

local function inspectPutBack(action, context)
    local receipt = isClient() and startedPlacementReceipt(action)
    if not canStopPutBack(action, receipt) then
        return {cancelOperation = false, waitingOrder = false}
    end
    local placed = action.Type == placedReturnType
    local validate = placed and placedPutBack or containerPutBack
    local job, pending, origin, storage = validate(action)
    if not job then
        return {cancelOperation = false, waitingOrder = false}
    end
    local resources = {items = {[action.item:getID()] = true}, itemTypes = {[action.item:getFullType()] = true},
        targets = {}, cancelAsOperation = true, cancelOperation = true, callbacksSafe = true,
        waitingOrder = false, interrupt = "audited-stop"}
    if context and context.movePlanning then
        resources.deferPutBack = canDeferPutBack(action, job, pending, origin, storage)
    end
    if placed then resources.targets[action.sq] = true
    else Toolkit.ActionQueuePolicy.addContainerResources(resources, action.destContainer) end
    return resources
end

local function requestPutBackStop(queue, action, decision, evaluateAdmission)
    local policy = Toolkit.ActionQueuePolicy
    if not evaluateAdmission and (not decision or not decision.allowed or decision.first ~= 1 or decision.last ~= 1
        or not policy.editUnchanged(queue, decision.snapshot)) then return false end
    if not action or queue.current ~= action then return false end
    local receipt = isClient() and startedPlacementReceipt(action)
    if not canStopPutBack(action, receipt) then return false end
    local placed = action.Type == placedReturnType
    local validate = placed and placedPutBack or containerPutBack
    local job, pending, placement, storage = validate(action)
    if not job or evaluateAdmission and not canDeferPutBack(action, job, pending, placement, storage) then
        return false
    end
    local deferred, denial
    local function admit()
        local fresh = evaluateAdmission()
        local currentJob, currentPending = ownedPutBack(action)
        if not fresh.allowed or fresh.mode ~= "defer-neat-putback" or queue.current ~= action
            or currentJob ~= job or currentPending ~= pending then
            denial = fresh.reason
            return false
        end
        local members = {}
        for index = 2, #queue.queue do
            local member = queue.queue[index]
            members[member] = {token = member.toolkitQueueOperation}
        end
        deferred = {entry = pending.entry, members = members, list = queue.queue,
            queue = queue, generation = queue.toolkitOperationGeneration or 0}
        return true
    end
    local lifecycle = Toolkit.ActionQueueLifecycle
    local originalStop, ownStop = action.stop, rawget(action, "stop")
    local function wrappedStop(candidate, ...)
        if candidate ~= action then return originalStop(candidate, ...) end
        return lifecycle.runStop(candidate, originalStop, ...)
    end
    local function release()
        if rawget(action, "stop") == wrappedStop then action.stop = ownStop end
    end
    local validateStop = receipt and placedPutBackBinding or storage and containerPutBackBinding or validate
    local entry, item, square = pending.entry, action.item, action.sq
    local origin
    if placement and (receipt or evaluateAdmission) then
        origin = {version = placement.version, extendedPlacement = placement.extendedPlacement,
            ignoreRemoveSandbox = placement.ignoreRemoveSandbox, clearContainerOrigin = placement.clearContainerOrigin}
        for _, key in ipairs(placementCoordinates) do origin[key] = placement[key] end
    end
    local function stillOwned(candidate)
        local currentJob, currentPending = validateStop(candidate, wrappedStop, originalStop)
        return (not not receipt) == isClient() and (placed or candidate.transactionId == 0)
            and currentJob == job and currentPending == pending and currentPending.entry == entry
            and (not storage or candidate.destContainer == storage.source)
            and (not origin or candidate.item == item and candidate.sq == square
                and samePlacedOrigin(entry.worldOrigin, origin)
                and entry.worldOrigin.clearContainerOrigin == origin.clearContainerOrigin)
    end
    local function settleStop(candidate, outcome)
        if not stillOwned(candidate) then return end
        -- Placement can win on the server while the native local stop is
        -- draining. Only a canceled receipt and a retained item can change the worker cursor.
        if receipt and (outcome ~= "canceled" or placedPutBack(candidate, wrappedStop, originalStop) ~= job) then return end
        -- Keep skips the entry and preserves the manual hint. Move leaves
        -- the exact entry at the worker's cursor for normal native admission.
        job.pending = nil
        local destination = candidate.destContainer
        if deferred and (not storage or worldOriginMatches(destination, storage)
            and stationaryWorldStorage(destination, candidate.character)) then
            job[deferredPutBackKey] = deferred
        else
            job.index = job.index + 1
        end
        job.busyTicks, job.prepareTicks = 0, 0
    end
    if not lifecycle.prepareStop(queue, action, "cancel", "action",
        {guarded = true, admit = evaluateAdmission and admit or nil,
            startedReceipt = receipt or nil, validate = stillOwned, cleanup = settleStop, release = release}) then return false, denial end
    action.stop = wrappedStop
    action:forceStop()
    return true
end

function Neat.requestKeepPutBack(queue, action, decision)
    return requestPutBackStop(queue, action, decision)
end

function Neat.requestDeferPutBack(queue, action, target, after)
    local accepted, reason = requestPutBackStop(queue, queue.current, nil, function()
        return Toolkit.ActionQueuePolicy.evaluateMove(queue, action, target, after)
    end)
    if accepted then return true end
    return false, reason or "unavailable"
end

function Neat.linkReader(reader, anchor, returned)
    if not anchor or reader.Type ~= "ISReadABook" then return end
    local record = actionRecord(anchor)
    local batch = record and record.batch
    if not batch or record.kind ~= pendingType or not currentBatch(batch) or not panelIsCurrent(batch.panel)
        or reader.character ~= batch.actor or not recordMatches(record, batch, anchor) then return end
    local resume = {reader = reader, batch = batch, token = reader.toolkitQueueOperation,
        generation = batch.queue.toolkitOperationGeneration or 0}
    batch.resumedReader = resume
    reader[resumedReaderKey] = resume
    if returned and batch.list[batch.queue:indexOf(anchor) + 1] == returned
        and returned.Type == "ISInventoryTransferAction" and returned.item == reader.item
        and returned.toolkitQueueOperation == resume.token and returned.character == batch.actor
        and returned.srcContainer == batch.root and not returned.action then
        resume.returnAction, resume.destination = returned, returned.destContainer
        returned[resumedReaderKey] = resume
    end
end

local function readerStillOwned(resume)
    local batch, reader = resume.batch, resume.reader
    local queue = batch.queue
    return Toolkit.Settings.actionQueue() and ISTimedActionQueue.queues[batch.actor] == queue
        and queue.queue == batch.list and (queue.toolkitOperationGeneration or 0) == resume.generation
        and not queue.toolkitCancel and not queue.toolkitGroupCancel and not batch.token.toolkitCancelled
        and reader.character == batch.actor and reader.toolkitQueueOperation == resume.token
        and not (type(resume.token) == "table" and resume.token.toolkitCancelled)
        and not batch.actor:isDead() and batch.actor:getInventory() == batch.root
end

local function beginSingletonPickup(record, action)
    record.pickupPerform, record.pickupPaid = nil, nil
    local batch = record.batch
    if (record.laterPreparation and record.laterPreparation ~= batch.laterPreparation)
        or (not record.laterPreparation and not batch.initialPreparation) or not currentBatch(batch) or batch.token.toolkitCancelled
        or batch.queue.current ~= action or batch.list[1] ~= action or not action.action
        or not recordMatches(record, batch, action) or not singletonTransfer(action, record.item) then return end
    local client = isClient()
    if client and pickupAuthority(client, action.transactionId) ~= "completed" then return end
    record.pickupPerform = action.action
    return true
end

local function finishSingletonPickup(record, action, succeeded)
    local native = record.pickupPerform
    record.pickupPerform = nil
    local batch = record.batch
    if succeeded and native == action.action and currentBatch(batch) and not batch.token.toolkitCancelled
        and recordMatches(record, batch, action) and action.started == false and (action.transactionId or 0) == 0
        and type(action.queueList) == "table"
        and record.item:getContainer() == batch.root and batch.root:getItemById(record.item:getID()) == record.item then
        for _ in pairs(action.queueList) do return end
        record.pickupPaid = native
    end
end

local function unmergedPreparation(action)
    local record = actionRecord(action)
    local run = record and record.mergedPreparation
    if run and not run.layout and run.executor == action then return run, record end
end

local function beforeNativeMerge(action)
    local run, record = unmergedPreparation(action)
    if not run then return end
    local batch = record.batch
    local groups, list = run.groups, batch.list
    if batch.laterPreparation ~= run.preparation or not currentBatch(batch) or batch.token.toolkitCancelled
        or batch.queue.current ~= action or list[1] ~= action or not action.action
        or action.queueList ~= groups or not denseSequence(groups, 1)
        or groups[1] ~= run.head or groups[1].items ~= run.headItems
        or not nativeMergeBoundary(batch, run, #run.pickups + 1)
        or not mergedSourceMatches(batch, run) then return end
    local policy = Toolkit.ActionQueuePolicy
    for index, pickup in ipairs(run.pickups) do
        local member, item = pickup.record.action, pickup.record.item
        if list[index] ~= member or not recordMatches(pickup.record, batch, member)
            or not policy.matchesNeatTransferBinding(member, pickup.record.stop)
            or not originalTransferGroup(member.queueList and member.queueList[1], pickup)
            or not denseSequence(member.queueList, 1)
            or index > 1 and (member.started or member.action or (member.transactionId or 0) ~= 0)
            or item:getContainer() ~= pickup.record.source or pickup.record.source:getItemById(pickup.id) ~= item then return end
    end
    return {run = run, native = action.action}
end

local function afterNativeMerge(action, observation)
    local run, record = unmergedPreparation(action)
    if not run or not observation or observation.run ~= run
        or observation.native ~= action.action or not recordMatches(record, record.batch, action) then return end
    local batch, groups = record.batch, run.groups
    if not currentBatch(batch) or batch.token.toolkitCancelled or batch.queue.current ~= action or batch.list[1] ~= action
        or not nativeMergeBoundary(batch, run, 2) or action.queueList ~= groups or #groups == 0
        or not denseSequence(groups, #groups) or groups[1] ~= run.head or groups[1].items ~= run.headItems then return end
    -- Native has removed the original children. Its groups may contain
    -- nonadjacent producer items, so match the whole cohort by identity once.
    for index = 2, #run.pickups do
        for _ in pairs(run.pickups[index].record.action) do return end
    end
    local layout, membership, count, previousFirst = {}, {}, 0, 0
    for index, group in ipairs(groups) do
        if type(group) ~= "table" or getmetatable(group) then return end
        local items = group.items
        if type(items) ~= "table" or #items == 0 or not denseSequence(items, #items) then return end
        local members, previousItem = {}, 0
        for _, item in ipairs(items) do
            local pickup = run.byItem[item]
            if not pickup or membership[pickup] or pickup.fullType ~= group.type or pickup.ordinal <= previousItem then return end
            previousItem = pickup.ordinal
            members[#members + 1] = pickup
            membership[pickup], count = index, count + 1
        end
        local first = members[1]
        if first.ordinal <= previousFirst or group.time ~= first.time then return end
        previousFirst = first.ordinal
        layout[index] = {group = group, items = items, members = members}
    end
    if count ~= #run.pickups then return end
    for pickup, index in pairs(membership) do pickup.group = index end
    run.layout, run.native = layout, observation.native
end

local function observeNativeMerge(action)
    return unmergedPreparation(action) ~= nil
end

local mergeEvents = {merging = beforeNativeMerge}
local captureMergeBindings = Proof.captureBindings

function Neat.transferListenerBinding(action, merged, candidate, events)
    if merged ~= afterNativeMerge or candidate ~= observeNativeMerge or events ~= mergeEvents
        or type(captureMergeBindings) ~= "function" or Proof.captureBindings ~= captureMergeBindings then return end
    local record = rawget(action, actionKey)
    if record and record.mergedPreparation then return end
    local bindings = {{owner = action, keys = {actionKey}}, {owner = mergeEvents, exact = true},
        {owner = Toolkit, keys = {"ActionQueueNeatCraft"}}, {owner = Neat, keys = {"transferListenerBinding"}}}
    if record then bindings[#bindings + 1] = {owner = record, keys = {"action", "mergedPreparation"}} end
    return captureMergeBindings(bindings)
end

local function installMergeObserver()
    local settlement, transfers = Toolkit.ActionQueueSettlement, Toolkit.ActionQueueTransfers
    local adapters = Toolkit.ActionQueueItemEditAdapters
    if not settlement or not transfers or not adapters
        or not Proof.closure(settlement.observePlannedReturns, "ActionQueueSettlement.lua")
        or not Proof.closure(transfers.observeTransfers, "ActionQueueTransfers.lua")
        or not Proof.closure(adapters.registerSourceFactory, "ActionQueueItemEditAdapters.lua")
        or not settlement.observePlannedReturns()
        or not adapters.registerSourceFactory(Neat, "transferListenerBinding", Neat.transferListenerBinding) then return end
    transfers.observeTransfers(afterNativeMerge, observeNativeMerge, mergeEvents, Neat.transferListenerBinding)
    mergeObserverInstalled = true
end

local function beginMergedPickup(record, action)
    local batch, run = record.batch, record.mergedPreparation
    if run.executor ~= action then return end
    run.perform = nil
    if batch.laterPreparation ~= run.preparation or not currentBatch(batch) or batch.token.toolkitCancelled
        or batch.queue.current ~= action or batch.list[1] ~= action or not action.action
        or action.queueList ~= run.groups or not recordMatches(record, batch, action, true)
        or not Toolkit.ActionQueuePolicy.matchesNeatTransferBinding(action, record.stop) then return end
    local client = isClient()
    local layout = run.layout
    if layout then
        local head = layout[run.cursor]
        if not groupMatches(action.queueList[1], head) or action.item ~= head.members[1].record.item then return end
    elseif client or action.queueList[1] ~= run.head or run.head.items ~= run.headItems
        or not originalTransferGroup(run.head, run.pickups[1])
        or action.item ~= run.pickups[1].record.item then return end
    if client and pickupAuthority(client, action.transactionId) ~= "completed" then return end
    run.perform = action.action
    return true
end

local function finishMergedPickup(record, action, succeeded)
    local batch, run = record.batch, record.mergedPreparation
    local native = run.perform
    run.perform = nil
    local layout, cursor = run.layout, run.cursor
    if not succeeded or not native or not layout or not layout[cursor] or native ~= action.action
        or action.queueList ~= run.groups or not currentBatch(batch) or batch.token.toolkitCancelled
        or not recordMatches(record, batch, action, true) then return end
    local nextGroup = layout[cursor + 1]
    if nextGroup then
        if not groupMatches(action.queueList[1], nextGroup) then return end
    elseif action.started ~= false or (action.transactionId or 0) ~= 0
        or not denseSequence(action.queueList, 0) then return end
    for _, pickup in ipairs(layout[cursor].members) do
        local item = pickup.record.item
        if item:getContainer() ~= batch.root or batch.root:getItemById(pickup.id) ~= item then return end
    end
    run.cursor = cursor + 1
    run.native, run.transaction = native, action.transactionId
end

local function followingReturnReader(batch)
    local panel, reader = batch.panel, batch.list[2]
    local capture, entries = panel._ncOutputCapture, panel.ncReturnEntries
    if batch.outputBag or batch.routeSelection then
        if not capture or capture.recipe ~= batch.recipe then return end
    elseif not keepsQueuePosition(batch) or not inventoryOutput(panel) then return end
    if not entries or #entries == 0
        or not reader or reader.character ~= batch.actor or reader.action or reader.started
        or reader[resumedReaderKey] then return end
    local first, last = Operations.bounds(batch.queue, reader)
    local check = Toolkit.ActionQueuePolicy.isIndependentSkillReader
    if first ~= 2 or last ~= 2 or not Proof.closure(check, "ActionQueuePolicy.lua") or not check(reader) then return end
    return {reader = reader, batch = batch, token = reader.toolkitQueueOperation,
        generation = batch.queue.toolkitOperationGeneration or 0,
        routedCapture = capture, returnEntries = entries}
end

local function readerOwnsReturnJob(resume, job)
    if resume.returnJob then return resume.returnJob == job end
    local panel = resume.batch.panel
    -- The stock router creates the worker asynchronously. Its original entry
    -- list stays in the panel until the worker finishes or the batch is reset.
    if resume.routedCapture and job.panel == panel and job.entries == resume.returnEntries
        and panel.ncReturnEntries == job.entries and not panel._ncOutputPending and not panel.craftTimes
        and panelIsCurrent(panel) then
        resume.returnJob = job
        return true
    end
    return false
end

local function retainReturnReader(batch, resume)
    if not resume or not readerStillOwned(resume) or not panelIsCurrent(batch.panel) then return end
    local job, task = stockReturnJobs[batch.actor], batch.panel._ncOutputPending
    if resume.routedCapture and not job then
        if task and task.panel == batch.panel and task.capture == resume.routedCapture
            and resume.returnEntries == batch.panel.ncReturnEntries then
            resume.reader[resumedReaderKey] = resume
        end
    elseif job and job.panel == batch.panel and job.entries == batch.panel.ncReturnEntries then
        resume.returnJob, resume.returnEntries = job, job.entries
        resume.reader[resumedReaderKey] = resume
    end
end

function Neat.requestRoutedCraftStop(queue, action, decision)
    local record = actionRecord(action)
    local batch = record and record.batch
    local policy, lifecycle = Toolkit.ActionQueuePolicy, Toolkit.ActionQueueLifecycle
    if not isClient() or not batch or batch.unreviewed or record.kind ~= "ISHandcraftAction" or record.routedStop
        or batch.queue ~= queue or batch.list[1] ~= action or queue.current ~= action
        or not decision.allowed or decision.first ~= 1 or decision.last ~= 1
        or not policy.editUnchanged(queue, decision.snapshot)
        or not currentBatch(batch) or not panelIsCurrent(batch.panel) or not recordMatches(record, batch, action) then return false end
    local capture, receipt = routedCraftCanStop(action, batch)
    if not capture or not receipt then return false end

    local panel, native = batch.panel, action.action
    local originalStop, ownStop = action.stop, rawget(action, "stop")
    local onCancel, onComplete = action.onCancelFunc, action.onCompleteFunc
    local episode = {capture = capture, native = native}
    local wrappedStop
    local function stillOwned(candidate)
        local cancel, complete = onCancel, onComplete
        if episode.stopping then cancel, complete = nil, nil end
        return candidate == action and candidate.stop == wrappedStop and candidate.action == native
            and candidate.character == batch.actor and candidate.toolkitQueueOperation == batch.token
            and candidate.perform == record.perform and candidate.forceCancel == record.forceCancel
            and candidate.onCancelFunc == cancel and candidate.onCompleteFunc == complete
            and candidate.onCancelTarget == panel and candidate.onCompleteTarget == panel
            and candidate.craftRecipe == batch.recipe and panelIsCurrent(panel)
            and (episode.completed or currentBatch(batch) and routedCapture(batch) == capture)
    end
    episode.stillOwned = stillOwned
    local function settle(outcome)
        if episode.settled or episode.completed or not panelIsCurrent(panel) or routedCapture(batch) ~= capture then return end
        episode.settled = true
        if outcome == "completed" then
            local resume = followingReturnReader(batch)
            onComplete(panel)
            retainReturnReader(batch, resume)
        else
            onCancel(panel)
        end
    end
    local function nativeStop(candidate, ...)
        -- Vanilla stop calls both panel callbacks. Keep the original stop for
        -- animation, sound and networking, and choose one panel callback only
        -- after the matching server outcome has arrived.
        if not stillOwned(candidate) then return originalStop(candidate, ...) end
        episode.stopping, episode.suppressed = true, true
        candidate.onCancelFunc, candidate.onCompleteFunc = nil, nil
        local ok, problem = pcall(originalStop, candidate, ...)
        candidate.onCancelFunc, candidate.onCompleteFunc = onCancel, onComplete
        episode.stopping = false
        if not ok then error(problem, 0) end
    end
    wrappedStop = function(candidate, ...)
        if candidate ~= action then return originalStop(candidate, ...) end
        return lifecycle.runStop(candidate, nativeStop, ...)
    end
    local function release()
        if rawget(action, "stop") == wrappedStop then action.stop = ownStop end
        record.routedStop = nil
        if episode.suppressed then settle() end
    end
    if not lifecycle.prepareStop(queue, action, "cancel", "action", {
        guarded = true, startedReceipt = receipt, validate = stillOwned,
        cleanup = function(candidate, outcome)
            if stillOwned(candidate) then settle(outcome) end
        end,
        release = release,
    }) then return false end
    record.routedStop, action.stop = episode, wrappedStop
    action:forceStop()
    return true
end

local function installLifecycleObservers(transfer)
    local jobs, returnTick = transfer.activeReturnJobs, transfer.onReturnTick
    Toolkit.ActionQueueLifecycle.registerObserver("toolkit.neat-reader-returns", {
        begin = function(action, phase)
            local record = actionRecord(action)
            if not record then return end
            if phase == "perform" and record.observeSingletonPickup then return beginSingletonPickup(record, action) end
            if phase == "perform" and record.mergedPreparation then return beginMergedPickup(record, action) end
            if record.kind ~= "ISHandcraftAction" or phase ~= (isClient() and "perform" or "complete") then return end
            local batch = record.batch
            local stopping = record.routedStop
            local matches = stopping and stopping.stillOwned(action) or recordMatches(record, batch, action)
            if not currentBatch(batch) or not panelIsCurrent(batch.panel) or batch.queue.current ~= action
                or not matches then return end
            if stopping then stopping.performing = true end
            if jobs[batch.actor] then return stopping ~= nil end
            local resume = batch.resumedReader or followingReturnReader(batch)
            if resume and not resume.returnJob and readerStillOwned(resume) then
                record.readerReturn, record.readerReturnPhase = resume, phase
                return true
            end
            return stopping ~= nil
        end,
        finish = function(action, phase, succeeded)
            local record = actionRecord(action)
            if not record then return end
            if phase == "perform" and record.pickupPerform then return finishSingletonPickup(record, action, succeeded) end
            if phase == "perform" and record.mergedPreparation and record.mergedPreparation.perform
                and record.mergedPreparation.executor == action then return finishMergedPickup(record, action, succeeded) end
            local stopping = record.routedStop
            if phase == "perform" and stopping and stopping.performing then
                local task = record.batch.panel._ncOutputPending
                stopping.completed = succeeded and task and task.capture == stopping.capture
                stopping.performing = nil
            end
            if record.readerReturnPhase ~= phase then return end
            local resume = record.readerReturn
            record.readerReturn, record.readerReturnPhase = nil, nil
            if succeeded then retainReturnReader(record.batch, resume) end
        end,
    })
    -- Neat's native tick is already registered. Its idle gate stays in charge
    -- of every transfer. The exact reader selected for this craft, and its
    -- still-owned attached return if present, consume no busy grace.
    Events.OnTick.Add(function()
        if transfer.activeReturnJobs ~= jobs or transfer.onReturnTick ~= returnTick
            or transfer.ncPriorReturnTick ~= returnTick then return end
        for actor, job in pairs(jobs) do
            local queue = ISTimedActionQueue.queues[actor]
            local action = queue and queue.current
            local deferred = job[deferredPutBackKey]
            if deferred then
                local member = action and deferred.members[action]
                local token = member and member.token
                if queue ~= deferred.queue or queue.queue ~= deferred.list
                    or (queue.toolkitOperationGeneration or 0) ~= deferred.generation
                    or job.pending or job.entries[job.index] ~= deferred.entry
                    or not Toolkit.Settings.actionQueue() or not panelIsCurrent(job.panel)
                    or actor:isDead() or actor:isAsleep() or queue.toolkitCancel or queue.toolkitGroupCancel
                    or not member or action.character ~= actor or queue.queue[1] ~= action
                    or action.toolkitQueueOperation ~= token or (type(token) == "table" and token.toolkitCancelled) then
                    job[deferredPutBackKey] = nil
                elseif action.action and job.busyTicks > 0 then
                    -- Only the exact actions crossed by the edit get grace.
                    job.busyTicks = job.busyTicks - 1
                end
            end
            local resume = not deferred and action and rawget(action, resumedReaderKey)
            if resume and queue.queue[1] == action and action.action
                and not job.pending and job.index <= #job.entries and job.entries == resume.returnEntries
                and job.busyTicks > 0 and readerStillOwned(resume) and readerOwnsReturnJob(resume, job) then
                local ownedReader = action == resume.reader and action:isStarted()
                local ownedReturn = action == resume.returnAction and action.character == actor
                    and action.toolkitQueueOperation == resume.token and action.item == resume.reader.item
                    and action.srcContainer == resume.batch.root and action.destContainer == resume.destination
                if ownedReader or ownedReturn then
                    local field = ownedReader and "native" or "returnNative"
                    if not resume[field] then resume[field] = action.action end
                    if action.action == resume[field] then job.busyTicks = job.busyTicks - 1 end
                end
            end
        end
    end)
end

function Neat.install()
    if _G[panelName] then return false end
    for name, checksum in pairs(checksums) do
        if not Proof.matches("media/lua/client/Neat_Crafting/" .. name .. ".lua", checksum, mod, true) then return false end
    end
    if not pcall(require, "Neat_Crafting/" .. panelName) then return false end
    local class = _G[panelName]
    if not class or not Proof.closure(class.startHandcraft, panelSource)
        or not Proof.closure(class.resolveNCProgressiveInputs, panelSource) then return false end
    local transfer = NC_VanillaInputTransfer
    if not transfer or type(transfer.activeReturnJobs) ~= "table" or type(transfer.onReturnTick) ~= "function"
        or transfer.ncPriorReturnTick ~= transfer.onReturnTick then return false end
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
    local start, queueNext = class.startHandcraft, class.queueNextProgressiveCraft
    local inputsReady, resolve = class.onNCInputTransfersReady, class.onNCProgressiveResolveReady
    class.queueNextProgressiveCraft = function(panel, ...)
        return queueNextIteration(queueNext, panel, ...)
    end
    class.onNCInputTransfersReady = function(panel, ...)
        return laterIterationReady(inputsReady, panel, ...)
    end
    class.onNCProgressiveResolveReady = function(panel, ...)
        return laterIterationResolve(resolve, panel, ...)
    end
    class.startHandcraft = function(panel, force, quantity)
        local recipe, resources, inputTypes, carriedOrigins, worldInputs, waitingOnlyInputs
        local selectedInputs
        local requested = quantity or 1
        local allCompatible = panel.allCompatibleConsumables == true
        local output = idleOutputMode(panel)
        local singleSelected = requested == 1 and not allCompatible
        local routedOutput = singleSelected and routedOutputModes[output]
        if Toolkit.Settings.actionQueue() and not force and type(requested) == "number"
            and requested >= 1 and requested % 1 == 0
            and (not panel.allCompatibleConsumables or allCompatible and requested > 1)
            and not panel:isBatchCraftQueued()
            and (output == "inventory" or routedOutput)
            and panelIsCurrent(panel) and not NC_VanillaInputTransfer.isDirectCraftEnabled()
            and not NC_VanillaInputTransfer.isReturningInputs(panel.player) then
            -- Fluid and placed inputs qualify only before any pickup or recipe allocation.
            local allowWaitingOnly = singleSelected and output == "inventory"
            selectedInputs = {}
            recipe, resources, inputTypes, carriedOrigins, worldInputs, waitingOnlyInputs =
                exactItemInputs(panel, allCompatible, allCompatible, allowWaitingOnly, selectedInputs)
            if recipe and requested > 1 then
                local craft = Toolkit.ActionQueueCraft
                local plain = craft and craft.plainHandcraftResources
                if not Proof.closure(plain, "ActionQueueCraft.lua") or not plain(recipe) then recipe = nil end
            end
        end
        if not recipe then return start(panel, force, quantity) end
        local actor, logic, token = panel.player, panel.logic, {}
        local root = actor:getInventory()
        local result = Operations.runWith(token, start, panel, force, quantity)
        local state = panel.progressiveCraftBatch
        local queue = ISTimedActionQueue.queues[actor]
        if queue and state and state.useVanillaTransfers and state.allCompatible == allCompatible
            and panel.craftTimes == requested and panel.player == actor and panel.logic == logic
            and logic:getRecipe() == recipe and actor:getInventory() == root and panelIsCurrent(panel) then
            local initialInputs = captureIterationInputs(panel, selectedInputs, root)
            if not initialInputs then return result end
            -- Native startup can replace the original list. Claim only the
            -- suffix stamped by this exact producer invocation.
            local list = queue.queue
            local last = #list
            local first = last
            while first > 0 and list[first].toolkitQueueOperation == token do first = first - 1 end
            if first < last then
                local batch = {panel = panel, actor = actor, token = token, queue = queue, list = list,
                    state = state, allCompatible = allCompatible, root = root, recipe = recipe,
                    logic = logic, quantity = requested,
                    resources = resources, inputTypes = inputTypes, initialInputs = initialInputs, carriedOrigins = carriedOrigins,
                    worldInputs = worldInputs, placedInputs = waitingOnlyInputs and waitingOnlyInputs.placed,
                    finishPickupOnly = routedOutput or waitingOnlyInputs and waitingOnlyInputs.fluids and not waitingOnlyInputs.placed,
                    waitingCancelOnly = routedOutput or waitingOnlyInputs ~= nil, approaches = {}}
                if routedOutput and deferredOutputModes[output] and panel.outputDestination
                    and panel.outputDestination.mode == output then
                    batch.routeMode, batch.routeSelection = output, panel.outputDestination
                end
                if waitingOnlyInputs then
                    captureWaitingFluid(batch, waitingOnlyInputs.fluids)
                    batch.fluidBody = fluidBodyEffectsKnown(batch)
                end
                if first > 0 and output == "bag" then batch.outputBag = exactWornOutput(batch) end
                enroll(batch, first + 1, last)
                if requested > 1 and not batch.unreviewed then state[progressiveBatchKey] = batch end
                if (first > 0 or allCompatible) and not batch.unreviewed and batch.wait == list[last] then
                    -- Initial cancellation needs the original preparation, even
                    -- when ALL starts its first pickup immediately.
                    captureInitialPreparation(batch, first + 1, last)
                end
                if batch.initialPreparation and batch.outputBag then
                    Toolkit.ActionQueuePolicy.addContainerResources(batch.resources, batch.outputBag)
                else
                    batch.outputBag = nil
                end
            end
        end
        return result
    end
    panelMethods = capturePanelMethods(class)
    Definitions.registerBehavior("compat.neat-progressive-single", {
        types = {"ISInventoryTransferAction", pendingType, "ISHandcraftAction"},
        matches = function(action) return actionRecord(action) ~= nil end, inspect = inspect,
    })
    capturePlacedReturn()
    Definitions.registerBehavior("compat.neat-putback", {
        types = {"ISInventoryTransferAction", placedReturnType},
        matches = function(action) return ownedPutBack(action) ~= nil end,
        inspect = inspectPutBack,
    })
    stockReturnJobs = transfer.activeReturnJobs
    Toolkit.ActionQueueNeatCraft = Neat
    installMergeObserver()
    installLifecycleObservers(transfer)
    return true
end

return Neat
