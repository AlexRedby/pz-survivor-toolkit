require "PZSurvivorToolkit/Settings"
require "TimedActions/ISTimedActionQueue"
require "TimedActions/ISBaseTimedAction"
require "TimedActions/ISReadABook"
require "PZSurvivorToolkit/ActionQueueOperations"
require "PZSurvivorToolkit/ActionQueueSettlement"
require "PZSurvivorToolkit/ActionQueueLifecycle"
require "PZSurvivorToolkit/ActionQueueAcknowledgements"
require "PZSurvivorToolkit/ActionQueueNativeContinuation"
require "PZSurvivorToolkit/ActionQueueLabels"
require "PZSurvivorToolkit/ActionQueueCraft"
require "PZSurvivorToolkit/ActionQueueBatch"
require "TimedActions/ISInventoryTransferUtil"
require "TimedActions/ISEquipWeaponAction"
require "TimedActions/ISEquipHeavyItem"
require "TimedActions/ISUnequipAction"
require "Vehicles/TimedActions/ISPathFindAction"
require "PZSurvivorToolkit/BulkActions"
require "PZSurvivorToolkit/ActionQueueExecution"
require "PZSurvivorToolkit/ActionQueuePickupFailure"
require "RadioCom/ISRadioAction"
require "PZSurvivorToolkit/ActionQueueDeviceTargets"

local Toolkit = PZSurvivorToolkit
local Queue = {}
Toolkit.ActionQueue = Queue

local Operations = Toolkit.ActionQueueOperations
local Batch = Toolkit.ActionQueueBatch
local Settlement = Toolkit.ActionQueueSettlement
local Execution = Toolkit.ActionQueueExecution
local PickupFailure = Toolkit.ActionQueuePickupFailure
local advanceOptionalReturns = Settlement and Settlement.advanceOptionalReturns
local beginOptionalReturn = Settlement and Settlement.beginOptionalReturn
local holdsOptionalReturn = Settlement and Settlement.holdsOptionalReturn
local releaseHeldOptionalReturn = Settlement and Settlement.releaseHeldOptionalReturn
local processPriority
require "PZSurvivorToolkit/ActionQueuePolicy"
local Policy = Toolkit.ActionQueuePolicy
local craft, live, stoppable = Policy.isCraftAction, Policy.live, Policy.stoppable
local resumableWorld = Policy.resumableWorld
Queue.isCraftAction, Queue.isCraftPlanAction = craft, Policy.isCraftPlanAction
Queue.isDeferredWorldAction = Policy.isDeferredWorldAction
Queue.cancelReason, Queue.cancelOperationReason, Queue.moveReason = Policy.cancelReason, Policy.cancelOperationReason, Policy.moveReason
local function appliance(action)
    local world = Toolkit.ActionQueueWorld
    return world and world.isApplianceAction and world.isApplianceAction(action)
end

local function updateOperationState(queue)
    if not queue then return end
    if (not Toolkit.Settings.actionQueue() or not live(queue)) and Operations.invalidateQueue then
        if not queue.toolkitOperationsInvalid then
            if Settlement and Settlement.invalidateEditor and Toolkit.Settings.actionQueue() == false then Settlement.invalidateEditor(queue)
            else Operations.invalidateQueue(queue) end
            queue.toolkitOperationsInvalid = true
        end
    else
        queue.toolkitOperationsInvalid = nil
        if Toolkit.ActionQueueAcknowledgements then Toolkit.ActionQueueAcknowledgements.editorEnabled(queue) end
    end
end
-- Producers that capture receipts before enqueueing must share the same boundary
-- as begin/tick, so the first native begin cannot invalidate their own receipt.
Queue.updateOperationState = updateOperationState

local magazineOwner = Toolkit.ActionQueueMagazine
local completed, missingMagazine = ISTimedActionQueue.onCompleted, magazineOwner and magazineOwner.skipUnavailable
local begin = ISBaseTimedAction.begin
ISBaseTimedAction.begin = function(action)
    if Toolkit.ActionQueueRecovery then Toolkit.ActionQueueRecovery.started(action) end
    -- Initialize disabled-mode bookkeeping before native allocation/receipts.
    -- Its first tick must not revoke a freshly captured media transaction.
    updateOperationState(ISTimedActionQueue.queues[action.character])
    local managed, canBegin, declined
    if Settlement.beginCleanupEffect then managed, canBegin, declined = Settlement.beginCleanupEffect(action) end
    if managed and canBegin ~= true then
        if declined then completed(ISTimedActionQueue.queues[action.character], action) end
        return
    end
    if Settlement.beginCleanupContinuation then managed, canBegin = Settlement.beginCleanupContinuation(action) end
    if managed and canBegin ~= true then return end
    local targets = Toolkit.ActionQueueDeviceTargets
    if targets then targets.admitting(action) end
    local media = Toolkit.ActionQueueMedia
    if media then media.start(action) end
    -- A generated return must not fall through to native execution when its
    -- private plan loses qualification. Existing native returns keep their path.
    local handled, allowed
    if beginOptionalReturn then handled, allowed = beginOptionalReturn(action) end
    if handled and allowed ~= true then return end
    if not handled and Execution and Execution.rejectBeforeStart then
        local queue = ISTimedActionQueue.queues[action.character]
        if Execution.rejectBeforeStart(queue, action) then
            Toolkit.ActionQueueAcknowledgements.retireEditorMember(queue, action)
            completed(queue, action)
            return
        end
    end
    if not handled and Execution then Execution.begin(action) end
    if PickupFailure then PickupFailure.begin(action) end
    Toolkit.ActionQueueLifecycle.started(action)
    local token = action.toolkitQueueOperation
    if type(token) == "table" then token.toolkitStarted = true end
    local result = begin(action)
    if Execution then Execution.bind(action) end
    if Toolkit.ActionQueueApproach then Toolkit.ActionQueueApproach.started(action) end
    if media then media.bind(action) end
    if Toolkit.ActionQueueSettlement then Toolkit.ActionQueueSettlement.bindCancellation(action) end
    Toolkit.ActionQueueAcknowledgements.bindEditorNative(action)
    return result
end
Policy.adoptBegin(begin, ISBaseTimedAction.begin)

function Queue.cancel(queue, action)
    local decision = Policy.evaluateCancel(queue, action)
    Policy.record("cancel", action, decision)
    if not decision.allowed then return false, decision.reason, decision end
    if decision.mode == "pending-return" then
        if not Policy.editUnchanged(queue, decision.snapshot) then return false, "unavailable" end
        decision = Policy.evaluateCancel(queue, action)
        if not decision.allowed then return false, decision.reason, decision end
        if decision.mode ~= "pending-return" or not Policy.commitReturnCancellation(action, decision.returnWaiver) then
            return false, "unavailable"
        end
        -- The proven empty native callback cannot transfer/replay anything.
        -- Keep the parent token and body live; retire just this exact return.
        if Batch then Batch.discard(action) end
        action:forceCancel()
        queue:removeFromQueue(action)
        return true
    end
    -- Execute the span that Policy actually validated. Re-inspecting a
    -- prepared member outside that decision can otherwise erase only its fetch.
    if decision.first and decision.last then return Queue.cancelOperation(queue, action) end
    local first, last = Operations.bounds(queue, action)
    if not Policy.editUnchanged(queue, decision.snapshot) then return false, "unavailable" end
    decision = Policy.evaluateCancel(queue, action)
    if not decision.allowed then return false, decision.reason, decision end
    if first == last and Operations.invalidate then Operations.invalidate(action.toolkitQueueOperation) end
    if action == queue.current then
        return Toolkit.ActionQueueLifecycle.requestStop(queue, action, "cancel", "action")
    else
        if Batch then Batch.discard(action) end
        action:forceCancel()
        queue:removeFromQueue(action)
    end
    return true
end

local neatStops = {["finish-current-craft"] = "requestStopAfterCraft",
    ["keep-neat-putback"] = "requestKeepPutBack", ["stop-routed-craft"] = "requestRoutedCraftStop"}

function Queue.cancelOperation(queue, action, expected)
    local decision = Policy.evaluateCancel(queue, action, true)
    Policy.record("cancel-operation", action, decision)
    if not decision.allowed then return false, decision.reason, decision end
    local first, last = decision.first, decision.last
    if expected then
        if #expected ~= last - first + 1 then return false, "unavailable" end
        for i, member in ipairs(expected) do
            if queue.queue[first + i - 1] ~= member then return false, "unavailable" end
        end
    end
    if not Policy.editUnchanged(queue, decision.snapshot) then return false, "unavailable" end
    decision = Policy.evaluateCancel(queue, action, true)
    if not decision.allowed then return false, decision.reason, decision end
    if decision.first ~= first or decision.last ~= last then return false, "unavailable" end
    local method = neatStops[decision.mode]
    if method then
        local neat = Toolkit.ActionQueueNeatCraft
        local request = neat and neat[method]
        local proof = require "PZSurvivorToolkit/SourceProof"
        if proof.closure(request, "ActionQueueNeatCraft.lua") and request(queue, action, decision) then return true end
        return false, "unavailable"
    end
    local request, stopCurrent
    if first == 1 and queue.current == queue.queue[1] then
        local current = queue.current
        request = {action = current, token = current.toolkitQueueOperation}
        if not Settlement.admitCancellation(queue, request, decision) then return false, "unavailable" end
        -- The accepted decision may consume the producer's permission when its
        -- token is invalidated below. Preserve its reviewed native stop choice;
        -- never reclassify that accepted body as finish-step after revocation.
        stopCurrent = stoppable(current)
        if decision.mode == "finish-neat-pickup-group" then
            local neat = Toolkit.ActionQueueNeatCraft
            local commit = neat and neat.commitPickupGroupCancellation
            local proof = require "PZSurvivorToolkit/SourceProof"
            if stopCurrent or not proof.closure(commit, "ActionQueueNeatCraft.lua") or not commit(queue, current, decision) then
                Settlement.resetCancellation(queue)
                return false, "unavailable"
            end
        elseif not stopCurrent then
            Toolkit.ActionQueueLifecycle.acceptFinishStepCancellation(queue, current, request, decision)
        end
    end
    if Operations.invalidate then Operations.invalidate(action.toolkitQueueOperation) end
    if Batch then Batch.cancel(action) end
    if request then
        local current = queue.current
        queue.toolkitGroupCancel = request
        if stopCurrent then
            Toolkit.ActionQueueLifecycle.requestStop(queue, current, "cancel", "operation")
        end
        -- In-flight pickups/equipment finish natively before dropping the remaining work.
        return true
    end
    local removed = {}
    for i = last, first, -1 do
        removed[#removed + 1] = table.remove(queue.queue, i)
    end
    if type(Settlement.discardUnstartedPickups)=='function' then
        Settlement.discardUnstartedPickups(queue,action.toolkitQueueOperation,removed)
    end
    for _, member in ipairs(removed) do
        member:forceCancel()
        if craft(member) then Toolkit.ActionQueueCraft.cancelWaiting(member) end
    end
    return true
end

local function finishGroup(queue, request)
    return Settlement.finish(queue, request, function(member, completed)
        if not completed then member:forceCancel() end
        if craft(member) then Toolkit.ActionQueueCraft.cancelWaiting(member) end
    end)
end

-- Walking does not stop a native bulk unload. Its ordinary completion
-- still owes the cancellation accepted for this exact native action.
-- A real stop or queue reset revokes that ownership before advancement.
local function completedWalkingUnload(action)
    return (action.Type == "ISUnloadBulletsFromFirearm" or action.Type == "ISUnloadBulletsFromMagazine")
        and action.stopOnWalk == false and action.stopOnRun == true
        and Toolkit.BulkActions.canFinish(action) and Settlement.drainingAction(action)
end

ISTimedActionQueue.onCompleted = function(queue, action)
    if Settlement.deferCleanupCompletion and Settlement.deferCleanupCompletion(queue, action) then return end
    -- Editor callbacks and enrolled restoration belong to their exact episode.
    -- Unrelated disabled controls retain native completion/retrigger behavior.
    local protectCompletion=Toolkit.Settings.actionQueue()
        or Settlement.restorationActive and Settlement.restorationActive(action) == true
    if protectCompletion and (ISTimedActionQueue.queues[queue.character]~=queue
        or queue.current~=action or queue.queue[1]~=action)then return end
    local completionList=queue.queue
    if Toolkit.ActionQueueRecovery then Toolkit.ActionQueueRecovery.completed(action) end
    if Toolkit.ActionQueueLifecycle.deferCompletion(queue, action) then return end
    if Operations.deferCompletion and Operations.deferCompletion(queue, action) then return end
    if queue.toolkitOutcomeWait and queue.toolkitCancel == action and queue.current == action and queue.queue[1] == action then
        queue.toolkitOutcomeWait.localCompleted = true
        return
    end
    local approach=Toolkit.ActionQueueApproach
    if approach and approach.beforeComplete then
        local phase=approach.beforeComplete(queue,action)
        if phase=='waiting'or phase=='stale'then return end
    end
    if approach then approach.completed(action)end
    if Batch and queue.current == action and queue.queue[1] == action and not queue.toolkitCancelStopped
        and not (action.toolkitQueueOperation and action.toolkitQueueOperation.toolkitCancelled)
        and not (action.action and action.action.hasStalled and action.action:hasStalled()) then Batch.completed(action) end
    local request = queue.toolkitGroupCancel
    if request and request.action == action then
        if live(queue) and queue.current == action and queue.queue[1] == action
            and (not queue.character:isPlayerMoving() and not queue.character:pressedMovement(false)
                or completedWalkingUnload(action)) then
            if not finishGroup(queue, request) then queue:resetQueue(); return end
        end
        queue.toolkitGroupCancel = nil
    end
    if processPriority then processPriority(queue, false) end
    if Toolkit.Settings.actionQueue() and Toolkit.BulkFood and queue.current == action and queue.queue[1] == action then
        Toolkit.BulkFood.skipUnavailable(queue)
    end
    if queue.current == action and queue.queue[1] == action then
        if Toolkit.ActionQueueFire and Toolkit.ActionQueueFire.skipUnavailableReturns then
            Toolkit.ActionQueueFire.skipUnavailableReturns(queue, action)
        end
        if Toolkit.Settings.actionQueue() then
            if Toolkit.ActionQueueFitness then Toolkit.ActionQueueFitness.skipUnavailable(queue) end
            Policy.skipUnavailableHygiene(queue)
            if Toolkit.ActionQueueReading then Toolkit.ActionQueueReading.skipUnavailable(queue) end
        end
    end
    local generators = Toolkit.ActionQueueGenerators
    local fire = Toolkit.ActionQueueFire
    local Craft = Toolkit.ActionQueueCraft
    if Toolkit.Settings.actionQueue() and live(queue) and queue.current == action and queue.queue[1] == action
        and not queue.character:isPlayerMoving() and not queue.character:pressedMovement(false) then
        local pending = queue.queue[2]
        -- Skip audited unavailable targets before native validation/start can discard the independent tail.
        while pending and not pending.action and ((generators and generators.canSkip and generators.canSkip(pending))
            or (fire and fire.canSkip and fire.canSkip(pending))
            or (Craft and Craft.canSkip and Craft.canSkip(pending))) do
            local token = pending.toolkitQueueOperation
            if token and token == action.toolkitQueueOperation then
                local reason = Policy.cancelOperationReason(queue, pending)
                if reason and reason ~= "starting" then break end
                Operations.invalidate(token)
                if Batch then Batch.cancel(pending) end
                finishGroup(queue, {action = action, token = token})
            elseif not Queue.cancelOperation(queue, pending) then break end
            if queue.queue[2] == pending then break end
            pending = queue.queue[2]
        end
    end
    if Toolkit.ActionQueueSettlement then Toolkit.ActionQueueSettlement.completeCancellation(queue, action) end
    local targets = Toolkit.ActionQueueDeviceTargets
    if targets then targets.skipUnavailable(queue,action) end
    if protectCompletion and (ISTimedActionQueue.queues[queue.character]~=queue or queue.queue~=completionList
        or queue.current~=action or queue.queue[1]~=action)then return end
    -- Native completion validates the next action before begin(). Suppress only
    -- a privately owned generated return before that callback can run.
    if advanceOptionalReturns and advanceOptionalReturns(queue, action) ~= true then return end
    if Settlement.advanceCleanupReturns and Settlement.advanceCleanupReturns(queue, action) ~= true then return end
    local equipment = Toolkit.FitnessEquipment
    if equipment then equipment.skipDisplacedWear(queue, action) end
    local restoration = Toolkit.ActionQueueRestoration
    if restoration and restoration.skipMissingNativeReturns then restoration.skipMissingNativeReturns(queue, action) end
    if missingMagazine and action.toolkitMagazineUnloadGuard and #queue.queue == 3
        and queue.queue[2].toolkitMagazineUnloadGuard and queue.queue[3].toolkitMagazineUnloadGuard then
        local unavailable = missingMagazine(queue, action)
        if unavailable then
            Operations.invalidate(unavailable.toolkitQueueOperation)
            queue:removeFromQueue(unavailable)
        end
        if protectCompletion and (ISTimedActionQueue.queues[queue.character]~=queue or queue.queue~=completionList
            or queue.current~=action or queue.queue[1]~=action)then return end
    end
    local firearms = Toolkit.BulkFirearms
    if firearms and firearms.skipRedundantEquip
        and (action.toolkitFirearmUnloadGuard or action.toolkitMagazineUnloadGuard) then
        firearms.skipRedundantEquip(queue, action)
    end
    completed(queue, action)
    Toolkit.ActionQueueAcknowledgements.completeEditorNative(queue, action)
    if Execution then Execution.completed(action) end
    if PickupFailure then PickupFailure.completed(action) end
end

function Queue.move(queue, action, target, after)
    local decision = Policy.evaluateMove(queue, action, target, after)
    Policy.record("move", action, decision)
    if not decision.allowed then return false, decision.reason end
    if not Policy.editUnchanged(queue, decision.snapshot) then return false, "unavailable" end
    if decision.mode == "defer-neat-putback" then
        local neat = Toolkit.ActionQueueNeatCraft
        if neat and neat.requestDeferPutBack then return neat.requestDeferPutBack(queue, action, target, after) end
        return false, "unavailable"
    end
    decision = Policy.evaluateMove(queue, action, target, after)
    if not decision.allowed then return false, decision.reason end
    if decision.mode == "defer-neat-putback" then return false, "unavailable" end
    local to, first, last, preempt = decision.to, decision.first, decision.last, decision.preempt
    if to == first then return true end
    if decision.demote or decision.captureReading then
        Toolkit.ActionQueueReading.capture(queue, first, last, decision.captureReading)
    end
    local world = Toolkit.ActionQueueWorld
    local acknowledgement = preempt and world and world.buildAcknowledgement and world.buildAcknowledgement(queue.current)
    if not Policy.editUnchanged(queue, decision.snapshot) then return false, "unavailable" end
    if decision.spatialValidated then
        -- Settings, reading and acknowledgement callbacks above can change
        -- geometry. Recheck this capability after them, then apply only the
        -- exact prepared plan without another callback-bearing freshness pass.
        local fresh = Policy.evaluateMove(queue, action, target, after)
        if not fresh.allowed then return false, fresh.reason end
        if fresh.to ~= to or fresh.first ~= first or fresh.last ~= last
            or fresh.preempt ~= preempt or fresh.demote ~= decision.demote then return false, "unavailable" end
    end
    if decision.movedBatchAnchor then
        local neat = Toolkit.ActionQueueNeatCraft
        if not neat or not neat.keepMovedBatchPosition(queue, decision.movedBatchAnchor) then return false, "unavailable" end
    end
    local moved = {}
    for i = first, last do moved[#moved + 1] = table.remove(queue.queue, first) end
    if preempt then to = 2 end
    for i, member in ipairs(moved) do table.insert(queue.queue, to + i - 1, member) end
    if preempt then
        queue.toolkitResume = moved[#moved]
        Toolkit.ActionQueueLifecycle.requestStop(queue, queue.current, "preempt", "action", acknowledgement)
    end
    return true
end

local function clearStop(queue)
    Toolkit.ActionQueueLifecycle.clearStop(queue)
    queue.toolkitCancel, queue.toolkitCancelStopped, queue.toolkitResume, queue.toolkitOutcomeWait, queue.toolkitStopIntent = nil, nil, nil, nil, nil
end

processPriority = function(queue, preempt)
    if not Toolkit.Settings.actionQueue() or not live(queue) or queue.toolkitCancel or queue.toolkitGroupCancel
        or not queue.current or queue.character:isPlayerMoving() or queue.character:pressedMovement(false) then return end
    local currentToken = queue.current.toolkitQueueOperation
    local activeLast = 1
    while currentToken and queue.queue[activeLast + 1]
        and queue.queue[activeLast + 1].toolkitQueueOperation == currentToken do activeLast = activeLast + 1 end
    for index, action in ipairs(queue.queue) do
        local token = action.toolkitQueueOperation
        if token ~= currentToken and not (token and token.toolkitCancelled)
            and (action.toolkitQueuePriority == "urgent" or (token and token.toolkitPriority == "urgent")) then
            local decision
            if index == activeLast + 1 and (not preempt or activeLast > 1
                or (currentToken and currentToken.toolkitPriority == "urgent")
                or (queue.current.Type ~= "ISReadABook" and not resumableWorld(queue.current))) then
                -- Already at the earliest boundary and the active operation
                -- cannot be interrupted. Resource checks cannot improve its place.
                decision = {after = true}
            else
                decision = Policy.priorityIntent(queue, action, preempt)
            end
            local reason = decision.reason or (decision.after and "move_active" or nil)
            if type(token) == "table" and token.toolkitPriorityReason ~= reason then
                Policy.record("priority", action, decision)
            end
            if type(token) == "table" then token.toolkitPriorityReason = reason end
            if decision.candidate then Queue.move(queue, action, decision.target, decision.after) end
            return
        end
    end
end

local stop = ISBaseTimedAction.stop
ISBaseTimedAction.stop = function(action)
    local approach = Toolkit.ActionQueueApproach
    if approach then approach.onStop(action) end
    if Toolkit.ActionQueueMedia then Toolkit.ActionQueueMedia.stop(action) end
    local queue = ISTimedActionQueue.queues[action.character]
    if queue and Execution and Execution.preserveStop(action) then queue.toolkitCancel = action end
    if queue and PickupFailure and PickupFailure.preserveStop(action) then queue.toolkitCancel = action end
    if queue and Settlement.preserveCleanupStop and Settlement.preserveCleanupStop(queue, action) then queue.toolkitCancel = action end
    local scrap = Toolkit.ActionQueueWorldScrap
    if scrap and scrap.stopped then pcall(scrap.stopped, action, queue) end
    local terminal = queue and Toolkit.ActionQueueLifecycle.deferStop(queue, action)
    if terminal ~= nil then
        if terminal then
            queue.toolkitCancelStopped = true
            action.character:setIsFarming(false)
            return
        end
        clearStop(queue)
        return stop(action)
    end
    local world = Toolkit.ActionQueueWorld
    if queue and not queue.toolkitCancel and queue.current == action and queue.queue[1] == action
        and ((queue.toolkitGroupCancel and queue.toolkitGroupCancel.action == action)
            or Settlement.isCleanup(action)) then
        queue.toolkitCancel = action
    end
    if queue and not queue.toolkitCancel and queue.current == action and queue.queue[1] == action
        and world and world.wreckTargetGone and world.wreckTargetGone(action) then
        queue.toolkitCancel = action
    end
    if queue and not queue.toolkitCancel and queue.current == action and queue.queue[1] == action
        and world and world.targetGone and world.targetGone(action) then
        local reason = Queue.cancelReason(queue, action)
        -- MP object removal can arrive before completion; native stop must not discard unrelated work.
        if not reason or reason == "starting" then queue.toolkitCancel = action end
    end
    if Toolkit.Settings.actionQueue() and queue and not queue.toolkitCancel and queue.current == action and queue.queue[1] == action then
        if Toolkit.BulkFood and Toolkit.BulkFood.missing(action) then queue.toolkitCancel = action end
        if Policy.hygieneUnavailable(action) then queue.toolkitCancel = action end
        if Toolkit.ActionQueueFitness then Toolkit.ActionQueueFitness.canPreserveStop(action) end
        local generators, fire, health = Toolkit.ActionQueueGenerators, Toolkit.ActionQueueFire, Toolkit.ActionQueueHealth
        local fireUnavailable = fire and fire.canSkip and fire.canSkip(action)
        if (generators and generators.canSkip and generators.canSkip(action))
            or fireUnavailable
            or (health and health.canPreserveStop and health.canPreserveStop(action))
            or (Toolkit.ActionQueueMedia and Toolkit.ActionQueueMedia.canSkipUnavailable
                and Toolkit.ActionQueueMedia.canSkipUnavailable(action)) then
            local request = {action = action, token = action.toolkitQueueOperation}
            local receipt = fireUnavailable and Toolkit.ActionQueueAcknowledgements.capture(action)
            if receipt then
                -- Replicated ignition/consumption can invalidate native BBQ before its completed receipt arrives.
                queue.toolkitOutcomeWait = {acknowledgement = receipt, generic = true,
                    deadline = getTimestampMs() + 30000, operation = request}
            else
                Operations.invalidate(request.token)
                queue.toolkitGroupCancel = request
            end
            queue.toolkitCancel = action
        end
    end
    if queue and queue.toolkitCancel == action and live(queue)
        and (not queue.toolkitResume or (Toolkit.Settings.actionQueue()
            and not (action.toolkitQueueOperation and action.toolkitQueueOperation.toolkitCancelled)))
        and not action.character:isPlayerMoving() and not action.character:pressedMovement(false) then
        if Batch and not queue.toolkitGroupCancel and not queue.toolkitResume
            and not (queue.toolkitOutcomeWait and queue.toolkitOutcomeWait.operation) then Batch.discard(action) end
        if queue.toolkitGroupCancel and craft(action) then Toolkit.ActionQueueCraft.nativeStopped(action) end
        queue.toolkitCancelStopped = true
        action.character:setIsFarming(false)
        return
    end
    if queue then
        if craft(action) then
            Toolkit.ActionQueueCraft.nativeStopped(action)
        end
        clearStop(queue); queue.toolkitGroupCancel = nil
    end
    return stop(action)
end
Toolkit.ActionQueueLifecycle.bindStopBridge(stop, ISBaseTimedAction.stop)
if Toolkit.ActionQueueGrooming and Toolkit.ActionQueueGrooming.bindInterruption then
    Toolkit.ActionQueueGrooming.bindInterruption(Queue)
end
Policy.replaceStop(stop, ISBaseTimedAction.stop)
if Toolkit.ActionQueueCompat then Toolkit.ActionQueueCompat.adoptStop(stop, ISBaseTimedAction.stop) end
if Operations.adoptCommandLifecycle then Operations.adoptCommandLifecycle("stop", stop, ISBaseTimedAction.stop) end

-- Native reset/clear delegate here even when another mod retains an earlier reset wrapper.
local cancelQueue = ISTimedActionQueue.cancelQueue
ISTimedActionQueue.cancelQueue = function(queue)
    if Execution then Execution.reset(queue) end
    if PickupFailure then PickupFailure.reset(queue) end
    Settlement.resetCancellation(queue)
    if Toolkit.ActionQueueApproach then Toolkit.ActionQueueApproach.reset(queue) end
    if Toolkit.ActionQueueRecovery then Toolkit.ActionQueueRecovery.capture(queue) end
    Toolkit.ActionQueueLifecycle.reset(queue)
    Toolkit.ActionQueueAcknowledgements.reset(queue)
    if Operations.invalidateQueue then Operations.invalidateQueue(queue) end
    if Toolkit.ActionQueueCraft and Toolkit.ActionQueueCraft.cancelQueue then Toolkit.ActionQueueCraft.cancelQueue(queue) end
    clearStop(queue)
    queue.toolkitGroupCancel = nil
    return cancelQueue(queue)
end

-- Call only after the interruption branch authorizes this exact action and anchor.
local function insertResumed(queue, action, index, receipt)
    -- Native constructors restore saved pages; world work prepares tools and validates again.
    local resumed = action.Type == "ISReadABook" and ISReadABook:new(queue.character, action.item)
        or Toolkit.ActionQueueWorld.resume(action, receipt)
    if resumed then
        resumed.toolkitQueueOperation = action.toolkitQueueOperation
        if Toolkit.ActionQueueReading then Toolkit.ActionQueueReading.resumed(action, resumed, queue.queue[index]) end
        table.insert(queue.queue, index + 1, resumed)
    end
end

local function completeStopped(queue, action, cleanup, interrupted)
    local disposition = Settlement.cleanupFailureState
        and Settlement.cleanupFailureState(queue, action, action.action, "stop")
    if disposition == "waiting" or disposition == "debt_unavailable" then return end
    if disposition == "refused" then return queue:resetQueue() end
    if PickupFailure and PickupFailure.finish(queue, action) == false then return queue:resetQueue() end
    if interrupted and Settlement.interruptOptionalReturn then
        Settlement.interruptOptionalReturn(queue, action)
    end
    if not cleanup then return queue:onCompleted(action) end
    return Operations.performNativeContinuation(action, function(current)
        current:beginAddingActions()
        cleanup(current)
        current:endAddingActions()
        queue:onCompleted(current)
    end)
end

local tick = ISTimedActionQueue.tick
ISTimedActionQueue.tick = function(queue)
    if ISTimedActionQueue.queues[queue.character] ~= queue then
        Settlement.resetCancellation(queue)
        Toolkit.ActionQueueLifecycle.reset(queue)
        clearStop(queue)
        return
    end
    if Toolkit.ActionQueueApproach and Toolkit.ActionQueueApproach.prune then Toolkit.ActionQueueApproach.prune(queue)end
    -- Walking may continue native inventory actions. Keep their completed callback
    -- until Java removes the action; native stop/reset still revokes completion.
    if not live(queue) then
        Toolkit.ActionQueueLifecycle.reset(queue)
    end
    local completion = Toolkit.ActionQueueLifecycle.flush(queue)
    if completion == "waiting" or completion == "completed" then return end
    if completion == "failed" then queue:resetQueue(); return end
    -- A stopped or rejected enrolled cleanup can have no normal perform frame.
    -- Hold its ended native head until exact authority and all notices settle.
    local failure = Settlement.pendingCleanupFailure
        and Settlement.pendingCleanupFailure(queue, queue.current)
    if failure == "waiting" or failure == "debt_unavailable" then return end
    if failure == "ready" then queue:onCompleted(queue.current); return end
    if failure == "refused" then queue:resetQueue(); return end
    updateOperationState(queue)
    if queue.toolkitResume and (not Toolkit.Settings.actionQueue()
        or (queue.toolkitCancel and queue.toolkitCancel.toolkitQueueOperation
            and queue.toolkitCancel.toolkitQueueOperation.toolkitCancelled)) then clearStop(queue) end
    processPriority(queue, true)
    local action = queue.toolkitCancel
    if action then
        if not live(queue) or queue.current ~= action or queue.queue[1] ~= action then
            clearStop(queue)
        elseif not Toolkit.ActionQueueLifecycle.stopValid(queue, action)
            or queue.character:isPlayerMoving() or queue.character:pressedMovement(false) then
            queue:resetQueue()
            queue.character:setIsFarming(false)
            return
        elseif queue.toolkitOutcomeWait then
            local receiptOutcome = Toolkit.ActionQueueLifecycle.pollStopOutcome(queue, action)
            if receiptOutcome == "waiting" then return end
            if receiptOutcome == "invalid" then
                queue:resetQueue()
                queue.character:setIsFarming(false)
                return
            end
            local wait = queue.toolkitOutcomeWait
            if wait.pendingStart then
                local binding = wait.pendingStart
                if action.action ~= binding.native or action.toolkitNativeTransaction ~= binding.transaction
                    or action.toolkitNativeKind ~= binding.kind
                    or (queue.toolkitOperationGeneration or 0) ~= binding.generation then
                    queue:resetQueue()
                    queue.character:setIsFarming(false)
                    return
                end
                wait.acknowledgement = Toolkit.ActionQueueAcknowledgements.capture(action)
                if wait.acknowledgement then wait.pendingStart = nil end
            end
            local state = receiptOutcome or wait.generic and Toolkit.ActionQueueAcknowledgements.state(action, wait.acknowledgement)
                or not wait.generic and Toolkit.ActionQueueWorld.buildState(action, wait.acknowledgement)
            if not receiptOutcome and (queue.character:isPlayerMoving() or queue.character:pressedMovement(false)
                or getTimestampMs() >= wait.deadline or (not state and not wait.pendingStart)
                or (wait.operation and (wait.operation.action ~= action or wait.operation.token ~= action.toolkitQueueOperation
                    or (type(wait.operation.token) == "table" and wait.operation.token.toolkitCancelled)))) then
                if getTimestampMs() >= wait.deadline then
                    print("[PZSurvivorToolkit] Action interruption timed out; cleared queue without replay.")
                end
                queue:resetQueue()
                queue.character:setIsFarming(false)
                return
            end
            if wait.pendingStart or queue.character:getCharacterActions():contains(action.action)
                or state == "started" or not (queue.toolkitCancelStopped or wait.localCompleted) then return end
            if wait.operation and state ~= "completed" then
                Operations.invalidate(wait.operation.token)
                queue.toolkitGroupCancel = wait.operation
            end
            local disposition = Settlement.cleanupFailureState
                and Settlement.cleanupFailureState(queue, action, action.action, "stop")
            if disposition == "waiting" or disposition == "debt_unavailable" then return end
            if disposition == "refused" then queue:resetQueue(); return end
            local permitted, cleanup = Toolkit.ActionQueueLifecycle.takeStopCleanup(queue, action)
            if not permitted then queue:resetQueue(); return end
            local resumeAfter = queue.toolkitResume
            clearStop(queue)
            local index = resumeAfter and queue:indexOf(resumeAfter)
            if state == "canceled" and index and index > 1
                and (action.Type ~= "ISReadABook" or stoppable(action)) then
                insertResumed(queue, action, index, wait.acknowledgement)
            end
            local interrupted = state == "canceled" or not receiptOutcome and state ~= "completed"
            completeStopped(queue, action, cleanup, interrupted and not resumeAfter)
            return
        elseif not queue.character:getCharacterActions():contains(action.action) then
            -- B42 sends the MP stop packet after Lua stop; resume only after Java removes the action.
            local stopped, resumeAfter = queue.toolkitCancelStopped, queue.toolkitResume
            local disposition = Settlement.cleanupFailureState
                and Settlement.cleanupFailureState(queue, action, action.action, "stop")
            if disposition == "waiting" or disposition == "debt_unavailable" then return end
            if disposition == "refused" then queue:resetQueue(); return end
            local permitted, cleanup = Toolkit.ActionQueueLifecycle.takeStopCleanup(queue, action)
            if not permitted then queue:resetQueue(); return end
            clearStop(queue)
            if stopped then
                local index = resumeAfter and queue:indexOf(resumeAfter)
                if index and index > 1 and stoppable(action) then
                    insertResumed(queue, action, index)
                end
                completeStopped(queue, action, cleanup, not resumeAfter)
                return
            end
        else
            return
        end
    end
    -- Native idle clear is housekeeping; explicit clear still revokes late continuations.
    if not queue.queue[1] then return end
    local current, health = queue.queue[1], Toolkit.ActionQueueHealth
    if releaseHeldOptionalReturn and releaseHeldOptionalReturn(queue, current) then
        if advanceOptionalReturns(queue, current) == true and releaseHeldOptionalReturn(queue, current) then
            -- Use native removal/advancement only: this unallocated request has
            -- no completed body/effect for our completion observers to publish.
            completed(queue, current)
        end
        return
    end
    if holdsOptionalReturn and holdsOptionalReturn(queue, current) then return end
    if current and not current.action and Settlement.beginCleanupEffect then
        local managed, allowed, declined = Settlement.beginCleanupEffect(current)
        if managed and allowed ~= true then
            if declined then completed(queue, current) end
            return
        end
    end
    if Settlement.holdsCleanupContinuation and Settlement.holdsCleanupContinuation(queue, current) then return end
    local approach=Toolkit.ActionQueueApproach
    if approach and approach.skipUnavailable and approach.skipUnavailable(queue,current)then return end
    if current and current.action and not current:isStarted()
        and not queue.character:getCharacterActions():contains(current.action) and Settlement.cleanupFailureState then
        local rejected = Settlement.cleanupFailureState(queue, current, current.action, "admission")
        if rejected == "waiting" or rejected == "debt_unavailable" then return end
        if rejected == "ready" then queue:onCompleted(current); return end
        if rejected == "refused" then queue:resetQueue(); return end
    end
    -- An admitted single earned return can fail before its native start. Its
    -- isolated admission result retains the exact item/debt, not a success.
    if (Toolkit.Settings.actionQueue() or Settlement.restorationActive and Settlement.restorationActive(current) == true)
        and live(queue) and queue.current == current and current.action
        and not current:isStarted() and not queue.character:getCharacterActions():contains(current.action)
        and not queue.character:isPlayerMoving() and not queue.character:pressedMovement(false)
        and Execution and Execution.skipUnstarted(queue, current) then
        current:forceCancel()
        queue:onCompleted(current)
        return
    end
    -- Java removes invalid, never-started actions without stop(); native tick would clear unrelated work.
    if Toolkit.Settings.actionQueue() and live(queue) and queue.current == current and current.action
        and not current:isStarted() and not queue.character:getCharacterActions():contains(current.action)
        and not queue.character:isPlayerMoving() and not queue.character:pressedMovement(false)
        and ((health and health.canSkip(current) and health.canPreserveStop(current))
            or (Toolkit.ActionQueueFitness and Toolkit.ActionQueueFitness.canSkip(current)
                and not Toolkit.ActionQueueAcknowledgements.capture(current))
            or (Toolkit.ActionQueueMedia and Toolkit.ActionQueueMedia.canSkipUnavailable
                and Toolkit.ActionQueueMedia.canSkipUnavailable(current)
                and not Toolkit.ActionQueueAcknowledgements.capture(current))) then
        Operations.invalidate(current.toolkitQueueOperation)
        queue.toolkitGroupCancel = {action = current, token = current.toolkitQueueOperation}
        current:forceCancel()
        queue:onCompleted(current)
        return
    end
    return tick(queue)
end

Queue.label = Toolkit.ActionQueueLabels.label

require "PZSurvivorToolkit/ActionQueueCompat"
require "PZSurvivorToolkit/ActionQueueGenerators"
require "PZSurvivorToolkit/ActionQueueFire"
require "PZSurvivorToolkit/ActionQueueWorld"
require "PZSurvivorToolkit/ActionQueueHealth"
require "PZSurvivorToolkit/ActionQueueFitness"
require "PZSurvivorToolkit/ActionQueueAnimalStops"
local wring = require "PZSurvivorToolkit/ActionQueueWring"
if wring then wring.install() end
local magazines = require "PZSurvivorToolkit/ActionQueueMagazine"
if magazines then magazines.install() end
require "PZSurvivorToolkit/ActionQueueReading"
require "PZSurvivorToolkit/ActionQueueMedia"
if Toolkit.ActionQueueMedia then Toolkit.ActionQueueMedia.install() end
if Toolkit.ActionQueueDeviceTargets then Toolkit.ActionQueueDeviceTargets.install() end
require "PZSurvivorToolkit/ActionQueueRecovery"
-- Native removal retires exactly that editor-era member. A later reinsertion
-- cannot bind an old pending row as a fresh native episode.
local removeFromQueue = ISTimedActionQueue.removeFromQueue
ISTimedActionQueue.removeFromQueue = function(queue, action)
    local count = #queue.queue
    local result = removeFromQueue(queue, action)
    if #queue.queue < count then Toolkit.ActionQueueAcknowledgements.retireEditorMember(queue, action) end
    return result
end
return Queue
