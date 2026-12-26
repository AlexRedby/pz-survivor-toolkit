require "PZSurvivorToolkit/Settings"
require "TimedActions/ISTimedActionQueue"
require "TimedActions/ISBaseTimedAction"
require "TimedActions/ISInventoryTransferAction"
require "TimedActions/ISQueueActionsAction"
require "ISUI/ISContextMenu"
require "ISUI/ISButton"
require "ISUI/ISInventoryPaneContextMenu"
require "ISUI/ISInventoryPane"
require "RadioCom/RadioWindowModules/RWMVolume"
local InventoryClasses = require "PZSurvivorToolkit/InventoryClasses"
local groomingScopes, observeGrooming
local razorInstalled

local Operations = {}
PZSurvivorToolkit.ActionQueueOperations = Operations
local scope
local titleScope
local producerScope
local completionScope
local continuationScope
local continuationMarker = {}
local producers = {}
local commandMarker = {}
local commandLifecycle = {"new", "isValid", "isValidStart", "start", "waitToStart", "update", "stop", "perform", "complete", "forceComplete", "forceStop", "forceCancel"}
local commandClass = ISQueueActionsAction
local commandMethods = {}
for _, name in ipairs(commandLifecycle) do commandMethods[name] = commandClass and commandClass[name] end
local returnClass = ISInventoryTransferAction
local returnMethods = {}
local returnHelperGuards = {}
for _, name in ipairs({"new", "isValid", "isValidStart", "start", "update", "stop", "perform", "complete", "forceStop", "forceCancel"}) do
    returnMethods[name] = returnClass[name]
end

-- Bind the actual owner before later mod callbacks can replace its public factory.
-- Bulk has no queue hooks; its receipt authenticates only its own stop/completion layer.
local Bulk = require "PZSurvivorToolkit/BulkActions"
local bulkBinding = Bulk and Bulk.transferBinding
local bulkGuard, bulkGuarded = Bulk and Bulk.guardTransfer, Bulk and Bulk.isGuardedTransfer
local returnGlobals, returnToolkit = _G, PZSurvivorToolkit
local returnSettings = returnToolkit.Settings
local returnEnabled = returnSettings and returnSettings.actionQueue; local independentGuardedReturn
local returnType, returnMeta, returnPairs, returnCall = type, getmetatable, pairs, pcall
local function returnOwn(action, wanted)
    for key, value in returnPairs(action) do if key == wanted then return value end end
end
local function guardedReturn(action)
    -- Reject foreign owner metatables before reading fields or invoking a factory.
    if returnMeta(returnGlobals) or returnMeta(returnToolkit) or returnType(Bulk) ~= "table" or returnMeta(Bulk)
        or returnType(returnSettings) ~= "table" or returnMeta(returnSettings)
        or returnGlobals.PZSurvivorToolkit ~= returnToolkit or returnToolkit.Settings ~= returnSettings
        or returnToolkit.BulkActions ~= Bulk or returnSettings.actionQueue ~= returnEnabled
        or returnType(returnEnabled) ~= "function" or returnType(bulkBinding) ~= "function"
        or Bulk.transferBinding ~= bulkBinding or Bulk.guardTransfer ~= bulkGuard or Bulk.isGuardedTransfer ~= bulkGuarded
        or returnEnabled() ~= true and not (returnType(independentGuardedReturn) == "function" and independentGuardedReturn(action)) then return end
    local ok, lease, layer = returnCall(bulkBinding, action, returnMethods.stop)
    if not ok or returnType(lease) ~= "function" or returnType(layer) ~= "table" or returnMeta(layer)
        or layer.stop ~= returnMethods.stop or layer.wrappedStop ~= returnOwn(action, "stop")
        or layer.onComplete ~= returnOwn(action, "onCompleteFunc") then return end
    local args = returnOwn(action, "onCompleteArgs")
    if returnType(args) ~= "table" or returnMeta(args) then return end
    for _ in returnPairs(args) do return end
    return lease
end
local function nativeReturn(action)
    if returnMeta(returnGlobals) or returnMeta(returnToolkit) or returnGlobals.PZSurvivorToolkit ~= returnToolkit then return false end
    local carts = returnToolkit.ActionQueueCarts
    if carts and carts.isReturn(action) then return true end
    if getmetatable(action) ~= returnClass or action.Type ~= returnClass.Type or not action.allowMissingItems
        or action.srcContainer ~= action.character:getInventory() or action.destContainer == action.srcContainer
        or action.onStartFunc or action.onCancelFunc then return false end
    -- Execution adds an owned singleton completion and stop guard before enqueue.
    -- Only its immutable Bulk receipt may relax those exact two method differences.
    local decorated = action.onCompleteFunc ~= nil or action.stop ~= returnMethods.stop
    local lease = decorated and guardedReturn(action)
    if decorated and not lease then return false end
    for name, method in pairs(returnMethods) do
        if action[name] ~= method and not (lease and name == "stop") then return false end
    end
    for _, guard in ipairs(returnHelperGuards) do if not guard() then return false end end
    if lease then local ok, valid = pcall(lease); return ok and valid == true end
    return true
end

Operations.isNativeReturn = nativeReturn

function Operations.isTransfer(action)
    local carts = PZSurvivorToolkit.ActionQueueCarts
    return action.Type == "ISInventoryTransferAction" or (carts and carts.isTransfer(action))
end

function Operations.adoptReturnHooks(previous, replacement, guard)
    if type(guard) ~= "function" then return false,"missing_guard" end
    local available,reason=guard()
    if not available then return false,reason or "guard_changed" end
    if ISInventoryTransferAction ~= returnClass then return false,"return_class_changed" end
    for _, name in ipairs({"new", "perform"}) do
        if returnMethods[name] ~= previous[name] then return false,"previous_"..name end
        if returnClass[name] ~= replacement[name] then return false,"current_"..name end
        if type(replacement[name]) ~= "function" then return false,"invalid_"..name end
    end
    for _, name in ipairs({"new", "perform"}) do returnMethods[name] = replacement[name] end
    returnHelperGuards[#returnHelperGuards + 1] = guard
    return true
end

function Operations.adoptReturnMethods(previous, replacement, helpersUnchanged)
    if type(previous) ~= "table" or type(replacement) ~= "table" or type(helpersUnchanged) ~= "function"
        or ISInventoryTransferAction ~= returnClass or not helpersUnchanged() then return false end
    for _, name in ipairs({"isValid", "start", "perform", "stop"}) do
        if type(previous[name]) ~= "function" or type(replacement[name]) ~= "function"
            or returnMethods[name] ~= previous[name] or returnClass[name] ~= replacement[name] then return false end
    end
    for _, name in ipairs({"isValid", "start", "perform", "stop"}) do returnMethods[name] = replacement[name] end
    returnHelperGuards[#returnHelperGuards + 1] = helpersUnchanged
    return true
end

local function pack(...)
    return {n = select("#", ...), ...}
end

local function run(token, producer, callback, ...)
    local previous, previousTitle, previousProducer = scope, titleScope, producerScope
    scope, producerScope = token, producer
    titleScope = titleScope or {}
    local results = pack(pcall(callback, ...))
    scope, titleScope, producerScope = previous, previousTitle, previousProducer
    if not results[1] then error(results[2], 0) end
    return unpack(results, 2, results.n)
end

function Operations.run(callback, ...)
    return run(scope or {}, nil, callback, ...)
end

function Operations.runWith(token, callback, ...)
    -- Native completion and cleanup must still execute after cancellation; async adapters use runContinuation.
    return run(token or scope or {}, nil, callback, ...)
end

function Operations.invalidate(token)
    if type(token) == "table" then token.toolkitCancelled = true end
end

function Operations.invalidateQueue(queue, retireNative)
    if not queue then return end
    if not queue.queue then queue = ISTimedActionQueue.queues[queue] end
    if queue then
        queue.toolkitOperationGeneration = (queue.toolkitOperationGeneration or 0) + 1
        for _, action in ipairs(queue.queue) do
            if retireNative then retireNative(action) end
            Operations.invalidate(action.toolkitQueueOperation)
        end
    end
end

function Operations.attachContinuation(token, character)
    if type(token) ~= "table" or token.toolkitCancelled then return end
    local queue = ISTimedActionQueue.getTimedActionQueue(character)
    token.toolkitContinuations = (token.toolkitContinuations or 0) + 1
    return {marker = continuationMarker, token = token, character = character, queue = queue,
        generation = queue.toolkitOperationGeneration or 0}
end

function Operations.finishContinuation(continuation)
    if not continuation or continuation.marker ~= continuationMarker or continuation.finished then return end
    continuation.finished = true
    local token = continuation.token
    token.toolkitContinuations = token.toolkitContinuations - 1
end

function Operations.isContinuationPending(token)
    return type(token) == "table" and (token.toolkitContinuations or 0) > 0
end

local function continuationValid(continuation)
    if not continuation or continuation.marker ~= continuationMarker or continuation.finished
        or continuation.token.toolkitCancelled then return false end
    local settings = PZSurvivorToolkit.Settings
    local character = continuation.character
    return (not settings or settings.actionQueue())
        and (not character.isDead or not character:isDead())
        and ISTimedActionQueue.queues[character] == continuation.queue
        and (continuation.queue.toolkitOperationGeneration or 0) == continuation.generation
end

function Operations.runContinuation(continuation, callback, ...)
    if continuation and continuation.running then return end
    if not continuationValid(continuation) then Operations.finishContinuation(continuation); return end
    local previous = continuationScope
    continuationScope, continuation.running = continuation, true
    local results = pack(pcall(run, continuation.token, nil, callback, ...))
    continuationScope, continuation.running = previous, nil
    Operations.finishContinuation(continuation)
    if not results[1] then error(results[2], 0) end
    return unpack(results, 2, results.n)
end

local function waitForCompletion(action)
    -- SP starts the next action inside perform(), before complete() consumes the preceding inputs.
    if not action.toolkitCompletionWaited then action.toolkitCompletionWaited = true; return true end
    local record = action.toolkitQueueCommand
    return record and record.ready and not record.ready(action.character, record.snapshot) or false
end

-- One insertion boundary for native, owned and source-reviewed commands.
-- Producers retain their own token, validity and callback/cleanup contracts.
local function expandCommand(action, callback, ...)
    action:beginAddingActions()
    local results = pack(pcall(callback, ...))
    action:endAddingActions()
    -- Native update() clears isAddingActions, but insertion uses _isAddingActions.
    -- Close through the native method before propagating a producer error.
    if not results[1] then error(results[2], 0) end
    -- A successful empty expansion must not discard independent queued work.
    action:forceComplete()
end
Operations.expandCommand = expandCommand

local function startCommand(action)
    return expandCommand(action, Operations.runWith, action.toolkitQueueOperation,
        action.addActionsFunction, action.character, unpack(action.args))
end

function Operations.command(character, callback, snapshot, options)
    local action = ISQueueActionsAction:new(character, callback, snapshot)
    action.start, action.waitToStart = startCommand, waitForCompletion
    for key, value in pairs(options and options.fields or {}) do action[key] = value end
    action.toolkitQueueCommand = {marker = commandMarker, owner = action, callback = callback, args = action.args,
        snapshot = snapshot, ready = options and options.ready}
    return action
end
local commandFactory = Operations.command

function Operations.adoptCommandLifecycle(name, previous, replacement)
    if commandMethods[name] ~= previous then return false end
    commandMethods[name] = replacement
    return true
end

-- Validation can prove the command constructor's resulting lifecycle without
-- allocating a native action. start/waitToStart are installed by command().
function Operations.commandConstructionTrusted()
    if ISQueueActionsAction ~= commandClass or Operations.command ~= commandFactory then return false end
    for _, name in ipairs(commandLifecycle) do
        if name ~= "start" and name ~= "waitToStart" and commandClass[name] ~= commandMethods[name] then return false end
    end
    return true
end

function Operations.isCommand(action)
    local record = action and action.toolkitQueueCommand
    if not record or record.marker ~= commandMarker or record.owner ~= action
        or getmetatable(action) ~= commandClass or action.Type ~= commandClass.Type
        or action.addActionsFunction ~= record.callback or action.args ~= record.args or action.args[1] ~= record.snapshot
        or action.onStartFunc or action.onCompleteFunc or action.onCancelFunc then return false end
    for _, name in ipairs(commandLifecycle) do
        local expected = name == "start" and startCommand or name == "waitToStart" and waitForCompletion or commandMethods[name]
        if action[name] ~= expected then return false end
    end
    return true
end

function Operations.enqueue(character, callback, snapshot, options)
    return Operations.run(function()
        local action = Operations.command(character, callback, snapshot, options)
        if options and options.priority then action.toolkitQueuePriority = options.priority end
        return ISTimedActionQueue.add(action)
    end)
end

-- A native callback may call base.perform before it adds its continuation.
-- Keep its exact queue head alive until that synchronous callback has returned.
local function nativeCompletionValid(pending)
    local action, queue = pending.action, pending.ownerQueue
    return action.character == pending.character and queue.character == pending.character
        and ISTimedActionQueue.queues[pending.character] == queue
        and queue.queue == pending.list and queue.current == action and queue.queue[1] == action
        and action.action == pending.native and action.toolkitQueueOperation == pending.token
        and queue.toolkitOperationGeneration == pending.generation
        and queue.toolkitOperationsInvalid == pending.invalid
        and (type(pending.token) ~= "table" or pending.token.toolkitCancelled == pending.cancelled)
end

local function nativeAdditionAllowed(action)
    local pending = completionScope
    while pending do
        if pending.ownerQueue and pending.character == action.character
            and not nativeCompletionValid(pending) then return false end
        pending = pending.previous
    end
    return true
end

function Operations.performNativeContinuation(action, callback, ...)
    local queue = ISTimedActionQueue.queues[action.character]
    if not queue or queue.current ~= action or queue.queue[1] ~= action or not action.action then
        return callback(action, ...)
    end
    local previous = completionScope
    local token = action.toolkitQueueOperation
    local pending = {action = action, character = action.character, ownerQueue = queue, list = queue.queue, native = action.action,
        token = token, generation = queue.toolkitOperationGeneration, invalid = queue.toolkitOperationsInvalid,
        previous = previous}
    if type(token) == "table" then pending.cancelled = token.toolkitCancelled end
    local adding, count = action._isAddingActions, action._numAddedActions
    completionScope = pending
    -- Do not open a global operation scope: another actor's callback is independent.
    -- The native begin/endAddingActions pair supplies child order and membership.
    local results = pack(pcall(callback, action, ...))
    completionScope = previous
    action._isAddingActions, action._numAddedActions = adding, count
    if not results[1] then error(results[2], 0) end
    if pending.queue == queue and nativeCompletionValid(pending) then queue:onCompleted(action) end
    return unpack(results, 2, results.n)
end

function Operations.deferCompletion(queue, action)
    local pending = completionScope
    while pending do
        if pending.action == action then
            if pending.ownerQueue then
                -- A reset revokes advancement, not the callback's ownership of
                -- this old completion attempt. Never advance a replacement head.
                if pending.ownerQueue == queue and nativeCompletionValid(pending) then pending.queue = queue end
                return true
            elseif queue.queue[1] == action then
                pending.queue = queue
                return true
            end
        end
        pending = pending.previous
    end
end

-- Shared completion is enabled per producer after its native SP/Host child-order gates.
function Operations.registerProducer(id, supports, acceptsChild, sharedLifecycle, independent)
    assert(type(id) == "string" and type(supports) == "function" and type(acceptsChild) == "function")
    assert(not producers[id], "duplicate action producer: " .. id)
    assert(sharedLifecycle == nil or type(sharedLifecycle) == "boolean")
    assert(independent == nil or type(independent) == "function")
    producers[id] = {supports = supports, acceptsChild = acceptsChild,
        sharedLifecycle = sharedLifecycle == true, independent = independent}
end

local function producerFor(action)
    for _, producer in pairs(producers) do
        if producer.supports(action) then return producer end
    end
end

function Operations.perform(action, callback, ...)
    local Craft = PZSurvivorToolkit.ActionQueueCraft
    local Settings = PZSurvivorToolkit.Settings
    local producer = producerFor(action)
    if (Settings and not Settings.actionQueue() and not (producer and producer.independent and producer.independent(action)))
        or (not producer and (not Craft or not Craft.supports(action))) then
        return callback(action, ...)
    end
    local lifecycle = PZSurvivorToolkit.ActionQueueLifecycle
    if (not producer or producer.sharedLifecycle) and lifecycle and lifecycle.current(action.character) == action then
        return callback(action, ...)
    end
    local previous = completionScope
    local pending = {action = action, acceptsChild = producer and producer.acceptsChild, previous = previous}
    completionScope = pending
    local results = pack(pcall(Operations.runWith, action.toolkitQueueOperation, callback, action, ...))
    completionScope = previous
    if not results[1] then error(results[2], 0) end
    -- Native MP handcraft callbacks add returns after base.perform; finish that same task before advancing.
    if pending.queue and pending.queue.current == action and pending.queue.queue[1] == action then
        pending.queue:onCompleted(action)
    end
    return unpack(results, 2, results.n)
end

-- Only synchronous producer dispatch can enqueue future preparation. Native
-- completion, asynchronous continuations and nested expansion already run at
-- their execution boundary and must retain the native boolean result.
function Operations.preparationScope(character)
    if completionScope or continuationScope then return end
    local lifecycle = PZSurvivorToolkit.ActionQueueLifecycle
    if lifecycle and lifecycle.current(character) then return end
    return scope
end

-- A query-local receipt for the existing synchronous UI producer. No copied
-- action flag or callback from a nested continuation can acquire its identity.
function Operations.producer(action)
    local producer = producerScope
    if not producer or not scope or completionScope or continuationScope
        or not action or action.toolkitQueueOperation ~= scope
        or producer.owner[producer.method] ~= producer.wrapper then return end
    local lifecycle = PZSurvivorToolkit.ActionQueueLifecycle
    if lifecycle and lifecycle.current(action.character) then return end
    return producer.callback, producer.owner, producer.method
end

local function stamp(action, token)
    if not action.toolkitQueueOperation then
        local queue = ISTimedActionQueue.queues[action.character]
        local current = queue and queue.queue[1]
        if current and current._isAddingActions then
            token = token or current.toolkitQueueOperation
            action.toolkitBatchIteration = current.toolkitBatchIteration
        end
        local lifecycle = PZSurvivorToolkit.ActionQueueLifecycle
        local completing = lifecycle and lifecycle.current(action.character)
        if completing and not scope then token = token or completing.toolkitQueueOperation end
        action.toolkitQueueOperation = token or scope or {}
    end
    if not action.ignoreAction and PZSurvivorToolkit.ActionQueueBatch then
        PZSurvivorToolkit.ActionQueueBatch.attach(action)
    end
    local settlement = PZSurvivorToolkit.ActionQueueSettlement
    if settlement then settlement.track(action, "body") end
    if groomingScopes and producerScope and groomingScopes[producerScope] then
        observeGrooming(action)
    end
    local restoration = PZSurvivorToolkit.ActionQueueRestoration
    if restoration and restoration.observeNative then restoration.observeNative(action) end
    local execution = PZSurvivorToolkit.ActionQueueExecution
    if execution then execution.enqueued(action) end
    local targets = PZSurvivorToolkit.ActionQueueDeviceTargets
    if targets then targets.enqueued(action) end
    -- Keep original pickup locations after native transfers merge or leave the queue.
    local operation = action.toolkitQueueOperation
    if type(operation) == "table" and action.toolkitQueuePriority == "urgent" then operation.toolkitPriority = "urgent" end
    if type(operation) == "table" and Operations.isTransfer(action)
        and action.item and action.srcContainer and action.destContainer
        and action.destContainer == action.character:getInventory()
        and action.srcContainer ~= action.destContainer
        and action.item:getContainer() == action.srcContainer then
        operation.toolkitPickups = operation.toolkitPickups or {}
        if not operation.toolkitPickups[action.item] then
            operation.toolkitPickups[action.item] = action.srcContainer
        end
    end
end

-- Audited mod callbacks sometimes insert directly into the native queue array.
function Operations.adopt(action, token)
    stamp(action, token)
end

local function rememberTitle(action, queue, index, previousCount)
    local definitions = PZSurvivorToolkit.ActionQueueDefinitions
    if not definitions or action.ignoreAction then return end
    queue = queue or ISTimedActionQueue.queues[action.character]
    if not queue then return end
    -- This presentation summary lives only within one synchronous dispatch. Native
    -- completion, later commands and queue edits cannot reuse its old membership.
    local context = titleScope or {}
    if index and definitions.appendTaskTitle and definitions.appendTaskTitle(queue, action, index, previousCount, context) then return end
    local first, last = Operations.bounds(queue, action)
    if first then definitions.taskTitle(queue, first, last, true, context) end
end

-- Audited source callbacks may bypass enqueue hooks. Invalidate display only;
-- the next heading read rebuilds once, or ordinary enqueue refreshes it first.
function Operations.invalidateTitle(action)
    local definitions = PZSurvivorToolkit.ActionQueueDefinitions
    if definitions and definitions.invalidateTaskTitle then definitions.invalidateTaskTitle(action) end
end

-- Only this native add path sees the producer's private observer. Adopting
-- an existing action or notifying restoration cannot issue a menu receipt.
local WearMenu = require "PZSurvivorToolkit/ActionQueueWearMenu"
local observeWear
if WearMenu and WearMenu.new then Operations.wearMenu, observeWear = WearMenu.new() end
local add = ISTimedActionQueue.add
ISTimedActionQueue.add = function(action)
    if not nativeAdditionAllowed(action) then return end
    if continuationScope and not continuationValid(continuationScope) then return end
    if producerScope and producerScope.owner == ISInventoryPaneContextMenu and producerScope.method == "readItem"
        and producerScope.owner.readItem == producerScope.wrapper then
        local floor = PZSurvivorToolkit.ActionQueueFloorReturn
        if floor then action = floor.menuAction(action, scope, producerScope.callback) or action end
    end
    if observeWear and action.Type == "ISWearClothing" then pcall(observeWear, action) end
    stamp(action)
    if scope and action.Type == "ISInventoryTransferAction" then
        local outputs = PZSurvivorToolkit.ActionQueueRecipeOutputs
        if outputs and outputs.observeFloorPickup then outputs.observeFloorPickup(action) end
    end
    local lifecycle = PZSurvivorToolkit.ActionQueueLifecycle
    local nativeParent = lifecycle and lifecycle.current(action.character)
    local current = completionScope and completionScope.action or nativeParent
    local queue = current and ISTimedActionQueue.queues[current.character]
    local sameOperation = queue and queue.queue[1] == current and action.character == current.character
        and action.toolkitQueueOperation == current.toolkitQueueOperation
        and not current._isAddingActions
    local accepted, placement
    if sameOperation and completionScope and completionScope.acceptsChild then accepted, placement = completionScope.acceptsChild(current, action) end
    -- Craft OnCreate may add unrelated mod actions; only audited returns inherit placement.
    if sameOperation and nativeParent and not completionScope then
        local producer = producerFor(current)
        if producer and producer.sharedLifecycle then
            accepted, placement = producer.acceptsChild(current, action)
        elseif current.Type ~= "ISCraftAction" and current.Type ~= "ISHandcraftAction" then
            accepted, placement = true, "before-returns"
        end
    end
    local returning = sameOperation and nativeReturn(action)
    if sameOperation and (returning or accepted) then
        local last = 1
        while queue.queue[last + 1] and queue.queue[last + 1].toolkitQueueOperation == current.toolkitQueueOperation do
            -- A native retry still needs the tools that the following return would remove.
            if accepted and not returning and placement == "before-returns" and nativeReturn(queue.queue[last + 1]) then break end
            last = last + 1
        end
        local result = add(action)
        local index = queue:indexOf(action)
        if index > last then
            table.remove(queue.queue, index)
            table.insert(queue.queue, last + 1, action)
            if titleScope then titleScope[queue] = nil end
            rememberTitle(action)
        end
        return result
    end
    -- Native deferred commands insert directly, bypassing addToQueue.
    local parentQueue = ISTimedActionQueue.queues[action.character]
    local parent = parentQueue and parentQueue.queue[1]
    local inserting = parent and parentQueue:isCurrentActionAddingOtherActions()
    local previousCount = inserting and #parentQueue.queue
    local index = inserting and 2 + parent._numAddedActions
    local result = add(action)
    if inserting and #parentQueue.queue == previousCount + 1 and parentQueue.queue[index] == action then
        rememberTitle(action, parentQueue, index, previousCount)
    end
    return result
end

local addToQueue = ISTimedActionQueue.addToQueue
ISTimedActionQueue.addToQueue = function(queue, action)
    if not nativeAdditionAllowed(action) then return end
    if continuationScope and not continuationValid(continuationScope) then return end
    stamp(action)
    local previousCount = #queue.queue
    local result = addToQueue(queue, action)
    rememberTitle(action, queue, previousCount + 1, previousCount)
    return result
end

local addAfter = ISTimedActionQueue.addAfter
ISTimedActionQueue.addAfter = function(previous, action)
    if not nativeAdditionAllowed(action) then return end
    if continuationScope and not continuationValid(continuationScope) then return end
    if not previous then return addAfter(previous, action) end
    stamp(previous)
    action.toolkitQueueOperation = previous.toolkitQueueOperation
    local queue, added = addAfter(previous, action)
    if added then
        stamp(added)
        previous.toolkitQueueLinked, added.toolkitQueueLinked = true, true
        if titleScope then titleScope[queue] = nil end
        rememberTitle(added)
        local scrap = PZSurvivorToolkit.ActionQueueWorldScrap
        if scrap and scrap.observeNativeChild then pcall(scrap.observeNativeChild,previous,added,queue) end
    end
    return queue, added
end


-- Own optional returns are ordered behind a proved pending body, not linked
-- user actions. The public addAfter wrapper intentionally links its endpoints;
-- use the captured native insertion only for a fresh private Settlement lease.
local optionalQueueClass = ISTimedActionQueue; local optionalInsertionScope
local optionalInsertionProof, optionalInsertionTrusted
function Operations.insertOptionalReturn(body, action, lease)
    if type(lease) ~= "function" or type(body) ~= "table" or type(action) ~= "table"
        or ISTimedActionQueue ~= optionalQueueClass or action.character ~= body.character
        or action.toolkitQueueOperation ~= body.toolkitQueueOperation or not body.toolkitQueueOperation
        or action.action or action.started or body.action or body.started
        or body.toolkitQueueLinked or action.toolkitQueueLinked then return end
    optionalInsertionProof = optionalInsertionProof or require "PZSurvivorToolkit/SourceProof"
    local proof = optionalInsertionProof
    if not proof.closure(lease, "ActionQueueSettlement.lua", "transient") then return end
    if optionalInsertionTrusted == nil then
        local ok, line = pcall(getFirstLineOfClosure, addAfter)
        optionalInsertionTrusted = proof.closure(addAfter, "ISTimedActionQueue.lua")
            and proof.matches("media/lua/client/TimedActions/ISTimedActionQueue.lua", 2963993548, nil, true)
            and ok and line == 204
    end
    if not optionalInsertionTrusted then return end
    local queue = optionalQueueClass.queues[body.character]
    local current, list = queue and queue.current, queue and queue.queue
    local index = queue and queue:indexOf(body)
    local previousInsertion = optionalInsertionScope
    optionalInsertionScope = action
    local nativeOk, nativeAllowed = pcall(nativeReturn, action)
    optionalInsertionScope = previousInsertion
    if not current or list[1] ~= current or not index or index <= 1
        or queue:indexOf(action) ~= -1 or not nativeOk or nativeAllowed ~= true or not nativeAdditionAllowed(action)
        or lease() ~= true then return end
    local function unchanged()
        return ISTimedActionQueue == optionalQueueClass and optionalQueueClass.queues[body.character] == queue
            and queue.queue == list and queue.current == current and list[1] == current and list[index] == body
            and action.character == body.character and action.toolkitQueueOperation == body.toolkitQueueOperation
            and not body.action and not body.started and not action.action and not action.started
    end
    if not unchanged() then return end
    stamp(action, body.toolkitQueueOperation)
    if not unchanged() or lease() ~= true or not unchanged() then return end
    local count = #list
    local owner, added = addAfter(body, action)
    if owner ~= queue or added ~= action or not unchanged() or #list ~= count + 1
        or list[index + 1] ~= action then return end
    if titleScope then titleScope[queue] = nil end
    rememberTitle(action, queue, index + 1, count)
    return action
end

function Operations.bounds(queue, action)
    local index = queue:indexOf(action)
    if index == -1 then return end
    local token = action.toolkitQueueOperation
    if not token then return index, index end
    local first, last = index, index
    while first > 1 and queue.queue[first - 1].toolkitQueueOperation == token do first = first - 1 end
    while last < #queue.queue and queue.queue[last + 1].toolkitQueueOperation == token do last = last + 1 end
    for i, queued in ipairs(queue.queue) do
        if (i < first or i > last) and queued.toolkitQueueOperation == token then return end
    end
    return first, last
end

local canMerge = ISInventoryTransferAction.canMergeAction
local function operationCanMerge(action, following)
    local token = action.toolkitQueueOperation
    -- An accepted cancellation can still drain its submitted transfer after
    -- the setting changes. Native perform must not absorb new work meanwhile.
    if type(token) == "table" and token.toolkitCancelled then return false end
    if PZSurvivorToolkit.Settings.actionQueue() and following
        and token ~= following.toolkitQueueOperation then return false end
    local merge = canMerge(action, following)
    -- B42 wipes a merged row. Even with the editor off, an independently
    -- owned pickup still needs its own native completion to earn its return.
    if merge and following and token ~= following.toolkitQueueOperation then
        local settlement = PZSurvivorToolkit.ActionQueueSettlement
        if settlement and settlement.restorationActive and settlement.restorationActive(following) then return false end
    end
    return merge
end
ISInventoryTransferAction.canMergeAction = operationCanMerge

-- Read-only provenance for adapters loaded after this boundary was installed.
function Operations.transferMergeDelegate(callback)
    if callback == operationCanMerge and ISInventoryTransferAction.canMergeAction == operationCanMerge then return canMerge end
end

local function wrap(class, method, fresh, eligible)
    local callback = class and class[method]
    if not callback then return end
    local producer = {owner = class, method = method, callback = callback}
    local wrapper = function(...)
        return run(fresh and {} or scope or {}, (not eligible or eligible(...)) and producer or nil, callback, ...)
    end
    producer.wrapper, class[method] = wrapper, wrapper
end

-- Explicit qualification only: normal provider-owned games do not load, hash
-- or wrap the character menu. Keep the source-bound dispatch private to this owner.
local function installRazorProducer()
    if razorInstalled then return razorInstalled() end
    require "XpSystem/ISUI/ISCharacterScreen"
    local source = require "PZSurvivorToolkit/SourceProof"
    local producer = require "PZSurvivorToolkit/ActionQueueRazorProducer"
    local menu = ISCharacterScreen
    if type(menu) ~= "table" or type(producer) ~= "table" or type(producer.bind) ~= "function"
        or type(producer.observe) ~= "function" or type(source) ~= "table" then return false end
    if not source.closure(producer.supports, "ActionQueueRazorProducer.lua")
        or not source.matches("media/lua/client/XpSystem/ISUI/ISCharacterScreen.lua", 4277275709, nil, true) then return false end
    local receipts = {}
    for _, method in ipairs({"onTrimBeard", "onCutHair"}) do
        local callback = source.own(menu, method)
        if producer.supports(method, callback) then
            receipts[#receipts + 1] = {owner = menu, method = method, callback = callback}
        end
    end
    if #receipts == 0 then return false end
    local watch = source.captureBindings({
        {owner = _G, keys = {"PZSurvivorToolkit", "ISCharacterScreen", "getActivatedMods", "getFirstLineOfClosure"}},
        {owner = PZSurvivorToolkit, keys = {"ActionQueueOperations", "ActionQueueRazorProducer"}},
        {owner = Operations, keys = {"installRazorProducer", "producer"}},
        {owner = producer, keys = {"bind", "observe", "owns", "supports"}},
        {owner = source, keys = {"own", "closure", "matches", "captureBindings"}},
    })
    if not watch or not watch() then return false end
    local dispatcher = producer.bind(run)
    if type(dispatcher) ~= "function" or not watch() then return false end
    local scopes = {}
    for _, receipt in ipairs(receipts) do
        if source.own(menu, receipt.method) ~= receipt.callback then return false end
        local callback = receipt.callback
        receipt.wrapper = function(...) return dispatcher(run, {}, receipt, callback, ...) end
        scopes[receipt] = true
    end
    local function installed()
        if not watch() then return false end
        for _, receipt in ipairs(receipts) do
            if source.own(menu, receipt.method) ~= receipt.wrapper then return false end
        end
        return true
    end
    for _, receipt in ipairs(receipts) do menu[receipt.method] = receipt.wrapper end
    if not installed() then
        for _, receipt in ipairs(receipts) do
            if source.own(menu, receipt.method) == receipt.wrapper then menu[receipt.method] = receipt.callback end
        end
        return false
    end
    groomingScopes, observeGrooming, razorInstalled = scopes, producer.observe, installed
    return true
end
function Operations.installRazorProducer()
    local ok, installed = pcall(installRazorProducer)
    return ok and installed == true
end

-- UI callbacks enqueue preparation, the operation and native returns synchronously.
-- shortcut: plain add in async mod callbacks is ungrouped; add an adapter when supporting that callback.
wrap(ISContextMenu, "onMouseUp")
wrap(ISContextMenu, "onJoypadDown")
wrap(ISContextMenu, "onJoypadDirLeft")
wrap(ISContextMenu, "onKeyPress")
wrap(ISButton, "onMouseUp")
wrap(ISButton, "forceClick")
wrap(ISButton, "onJoypadDown")
wrap(ISInventoryPane, "onMouseUp")
wrap(ISInventoryPane, "onMouseDoubleClick")
wrap(ISInventoryPaneContextMenu, "readItem", true)
-- The first own-return slice accepts a literal singleton item selection.
-- Native bulk/virtual-row producers retain their existing behavior and do not
-- partially enroll loans that this slice cannot restore.
local function singletonWring(items)
    if type(items)~="table" or getmetatable(items)~=nil or #items~=1 then return false end
    for key in pairs(items) do if key~=1 then return false end end
    local item=items[1]
    if instanceof(item,"InventoryItem") then return true end
    if type(item)~="table" or getmetatable(item)~=nil then return false end
    local group=item.items
    if type(group)~="table" or getmetatable(group)~=nil or (#group~=1 and #group~=2) then return false end
    for key in pairs(group) do if key~=1 and key~=2 then return false end end
    return instanceof(group[1],"InventoryItem") and (#group==1 or group[1]==group[2])
end

wrap(ISInventoryPaneContextMenu, "onWringClothing", true, singletonWring)
wrap(ISInventoryPaneContextMenu, "dryMyself", true)
-- Pouring fetches an inventory vessel but, unlike eating/drinking, the native
-- producer does not enqueue its return. Keep its exact synchronous provenance.
require "ISUI/ISFluidContainerMenu"
wrap(ISFluidContainerMenu, "emptyFluidContainer", true)

-- The native volume bar commits directly, or later from update() after a
-- joypad/+/- change. Scope the real producer rather than the earlier UI click.
local volumeProducer
function Operations.installVolumeProducer()
    local class, panel = RWMVolume, RWMPanel
    if volumeProducer then
        return class == volumeProducer.class and panel == volumeProducer.panel
            and class.onVolumeChange == volumeProducer.wrapper
    end
    local callback, walk = class and class.onVolumeChange, panel and panel.doWalkTo
    local proof = require "PZSurvivorToolkit/SourceProof"
    if not proof or not proof.closure(callback, "RWMVolume.lua") or not proof.closure(walk, "RWMPanel.lua")
        or not proof.matches("media/lua/client/RadioCom/RadioWindowModules/RWMVolume.lua", 1122481123, nil, true)
        or not proof.matches("media/lua/client/RadioCom/RadioWindowModules/RWMPanel.lua", 4229885986, nil, true) then return false end
    local wrapper
    wrapper = function(self, ...)
        if RWMVolume ~= class or RWMPanel ~= panel or class.onVolumeChange ~= wrapper
            or panel.doWalkTo ~= walk or self.doWalkTo ~= walk then return callback(self, ...) end
        return Operations.run(callback, self, ...)
    end
    volumeProducer = {class = class, panel = panel, wrapper = wrapper}
    class.onVolumeChange = wrapper
    return true
end
Operations.installVolumeProducer()

local transferPanes = {}
local function installTransferPane(class)
    if not class or transferPanes[class] or type(class.transferItemsByWeight) ~= "function" then return end
    transferPanes[class] = true
    local transfer = class.transferItemsByWeight
    class.transferItemsByWeight = function(...)
        local util = ISInventoryTransferUtil
        local create = util.newInventoryTransferAction
        -- CleanUI constructs the selected transfers now, but enqueues them next tick.
        -- Capture this command before its scope ends, without changing deferred execution.
        util.newInventoryTransferAction = function(...)
            local results = pack(create(...))
            if results[1] then Operations.adopt(results[1]) end
            return unpack(results, 1, results.n)
        end
        local results = pack(pcall(Operations.run, transfer, ...))
        -- Keep the current factory's identity outside this command: other adapters
        -- use its native provenance when checking unrelated actions.
        util.newInventoryTransferAction = create
        if not results[1] then error(results[2], 0) end
        return unpack(results, 2, results.n)
    end
end

local function installTransferPanes()
    InventoryClasses.panes(installTransferPane)
end
Events.OnGameStart.Add(function()
    -- In SP and Host the first CleanUI Wear can precede the first work menu.
    if Operations.wearMenu then Operations.wearMenu.install(true) end
    Operations.installVolumeProducer()
    installTransferPanes()
    InventoryClasses.onToggle(installTransferPanes)
end)

local approach = require "PZSurvivorToolkit/ActionQueueApproach"
if approach then
    approach.install()
    Events.OnGameStart.Add(approach.install)
end

-- Shared observation belongs to queue intake, independently of family modules.
require "PZSurvivorToolkit/ActionQueueRestoration"

-- Editor-disabled singleton guards retain their exact Bulk receipt, but only
-- an existing private restoration episode may use it for native execution.
independentGuardedReturn = function(action)
    if optionalInsertionScope ~= action then return false end
    local settlement = returnToolkit.ActionQueueSettlement
    local active = settlement and settlement.restorationActive
    local proof = require "PZSurvivorToolkit/SourceProof"
    if returnType(settlement) ~= "table" or returnMeta(settlement) ~= nil
        or returnType(active) ~= "function" or not proof.closure(active, "ActionQueueSettlement.lua") then return false end
    local watch = proof.captureBindings({{owner=returnToolkit,keys={"ActionQueueSettlement"}},
        {owner=settlement,keys={"restorationActive"}}})
    return watch and watch() and active(action) == true and watch() or false
end
return Operations
