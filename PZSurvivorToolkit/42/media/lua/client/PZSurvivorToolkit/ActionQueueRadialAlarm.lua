-- Smart Radial Menu opens settings and toggles an alarm directly. Only its
-- silence callback can enqueue a timed use of the clock it just borrowed.
local Toolkit = PZSurvivorToolkit
local Proof = require "PZSurvivorToolkit/SourceProof"
local Preparation = require "PZSurvivorToolkit/ActionQueueToolPreparation"
local Alarm = {}
Toolkit.ActionQueueRadialAlarm = Alarm
local marker, cleanupMarker = {}, {}
local enrolling, installed, verifiedBuilder

local function enabled(actor)
    return Toolkit.Settings and Toolkit.Settings.automaticRestoration
        and Toolkit.Settings.automaticRestoration(actor) == true
end

function Alarm.ownsPickup(episode, action)
    return episode ~= nil and episode == enrolling and action == episode.pickup
end

local function stopCallback(action)
    local callback = action.onCompleteFunc
    if type(getFirstLineOfClosure) ~= "function" or not Proof.closure(callback, "SRMSliceActions.lua") then return false end
    local line = getFirstLineOfClosure(callback)
    if not line or line < 959 or line > 962 then return false end
    local builder = SRMRadialMenu and SRMRadialMenu.alarmAction
    if type(builder) ~= "function" then return false end
    if builder ~= verifiedBuilder then
        if not Proof.closure(builder, "SRMSliceActions.lua")
            or not Proof.matches("media/lua/client/SRMSliceActions.lua", 3668775262, "SmartRadialMenu", true)
            or not Proof.matches("media/lua/shared/TimedActions/ISStopAlarmClockAction.lua", 4177950489, nil, true) then return false end
        verifiedBuilder = builder
    end
    return true
end

local function accessible(actor, source)
    if not source:isExistYet() then return false end
    if Toolkit.ActionQueuePolicy.isCarriedContainer(source, actor) then return true end
    local loot = getPlayerLoot(actor:getPlayerNum())
    for _, entry in ipairs(loot and loot.backpacks or {}) do
        if entry.inventory == source then return true end
    end
    return false
end

local function stillOwned(episode, body)
    local actor = episode.actor
    return enabled(actor) and body == episode.body and body.toolkitQueueOperation == episode.pickup.toolkitQueueOperation
        and body.alarm == episode.item and SRMRadialMenu and SRMRadialMenu.alarmAction == episode.builder
        and body.complete == episode.complete and body.perform == episode.perform
        and actor:getInventory() == episode.root and episode.root:getItemById(episode.id) == episode.item
        and episode.item:getContainer() == episode.root and not actor:isEquipped(episode.item)
end

-- A player can queue a wear/equip or manual transfer after the clock reaches
-- their inventory. Leave the item there for that action when cleanup runs.
local function usesClock(episode, pending)
    local item = pending.item or pending.alarm
    return item == episode.item or isClient() and Preparation.referencesItem(item, episode)
end

-- Resolving the destination can change the pending selection or close a shelf.
-- Keep the earned Stop result and withhold only the automatic transfer.
local function canReturn(episode)
    local actor, queue = episode.actor, episode.queue
    return accessible(actor, episode.source) and episode.source:hasRoomFor(actor, episode.item)
        and stillOwned(episode, episode.body) and not Preparation.pendingInput(episode, usesClock)
        and ISTimedActionQueue.queues[actor] == queue and queue.character == actor
        and queue.current == episode.cleanup and queue.queue[1] == episode.cleanup
end

local function scheduleReturn(episode, body)
    local settlement, operations = Toolkit.ActionQueueSettlement, Toolkit.ActionQueueOperations
    local function outcome()
        if not stillOwned(episode, body) then return end
        if isClient() then
            return episode.receipt and Toolkit.ActionQueueAcknowledgements.observe(body, episode.receipt)
        end
        return episode.completed and "completed"
    end
    local function ready()
        if outcome() ~= "started" then return true end
        episode.deadline = episode.deadline or getTimestampMs() + 30000
        return getTimestampMs() >= episode.deadline
    end
    local function restore()
        if outcome() == "completed" and canReturn(episode) then
            settlement.enqueueBorrowedReturn(episode.handle)
        end
    end
    local cleanup = operations.command(episode.actor, restore, {}, {ready=ready})
    episode.queue, episode.cleanup = ISTimedActionQueue.queues[episode.actor], cleanup
    cleanup[cleanupMarker] = function(row) return row == cleanup and row.addActionsFunction == restore end
    operations.adopt(cleanup, body.toolkitQueueOperation)
    if settlement.cleanupAfter(cleanup, {episode.handle}) then ISTimedActionQueue.addAfter(body, cleanup) end
end

local function install()
    if installed then return true end
    local lifecycle, definitions = Toolkit.ActionQueueLifecycle, Toolkit.ActionQueueDefinitions
    if not lifecycle or not definitions then return false end
    installed = lifecycle.registerObserver("radial-alarm-return", {
        begin = function(body, phase)
            local episode = body[marker]
            if not episode or episode.body ~= body then return false end
            if phase == "perform" and not episode.scheduled and stillOwned(episode, body) then
                episode.scheduled = true
                if isClient() then episode.receipt = Toolkit.ActionQueueAcknowledgements.capture(body) end
                scheduleReturn(episode, body)
            end
            return true
        end,
        finish = function(body, phase, succeeded)
            local episode = body[marker]
            if episode and episode.body == body and phase == "complete" and not isClient() then
                episode.completed = succeeded == true
            end
        end,
    })
    if installed then
        definitions.registerBehavior("toolkit.radial-alarm-return", {
            types={"ISQueueActionsAction"},
            matches=function(action)
                local owns = rawget(action, cleanupMarker)
                return type(owns) == "function" and owns(action) and Toolkit.ActionQueueOperations.isCommand(action)
            end,
            inspect=function(action)
                return {knownInputs=false, items={}, targets={[action.character]=true}, deferred=true, cancelWaiting=true}
            end,
        })
    end
    return installed
end

function Alarm.observe(action)
    if action[marker] then return end
    local actor, policy = action.character, Toolkit.ActionQueuePolicy
    if action.Type == "ISStopAlarmClockAction" then
        local lifecycle = Toolkit.ActionQueueLifecycle
        local parent = lifecycle and lifecycle.current(actor)
        local episode = parent and parent[marker]
        if episode and parent == episode.pickup and not episode.body and action.toolkitQueueOperation == parent.toolkitQueueOperation
            and getmetatable(action) == ISStopAlarmClockAction and action.alarm == episode.item
            and parent.onCompleteFunc == episode.callback and action.alarm:getContainer() == episode.root
            and Proof.closure(action.complete, "ISStopAlarmClockAction.lua")
            and Proof.closure(action.perform, "ISStopAlarmClockAction.lua") then
            episode.body, episode.complete, episode.perform = action, action.complete, action.perform
            action[marker] = episode
        end
        return
    end
    if not action.onCompleteFunc or not enabled(actor) or not stopCallback(action)
        or not policy or not policy.matchesTransferCompletionBinding(action, action.onCompleteFunc) or not policy.isOrdinaryTransfer(action)
        or not action.item or not action.srcContainer or action.destContainer ~= actor:getInventory()
        or action.srcContainer == action.destContainer or action.item:getContainer() ~= action.srcContainer
        or actor:isEquipped(action.item) or not accessible(actor, action.srcContainer) or not install() then return end
    local settlement = Toolkit.ActionQueueSettlement
    local episode = {pickup=action, actor=actor, item=action.item, id=action.item:getID(), kind=action.item:getFullType(),
        source=action.srcContainer, root=action.destContainer, callback=action.onCompleteFunc, builder=verifiedBuilder}
    if not Toolkit.Settings.actionQueue() then
        enrolling = episode
        local ok, accepted = pcall(settlement.beginIndependentRestoration, episode, action)
        enrolling = nil
        if not ok or not accepted then return end
    end
    episode.handle = settlement.observePickup(action, episode.source, episode.root, function(row)
        return row.item == episode.item and row.onCompleteFunc == episode.callback
            and policy.matchesTransferCompletionBinding(row, episode.callback) and enabled(actor)
    end, function() return canReturn(episode) end)
    if episode.handle then action[marker] = episode end
end

return Alarm
