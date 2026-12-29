-- Track native effects through completion, interruption and restoration.
local Toolkit = PZSurvivorToolkit
local Settlement = {}
Toolkit.ActionQueueSettlement = Settlement
local providers, byId, providerRevision = {}, {}, 0
local activeEditCleanupBinding
local transferListenerMethods
local executionProof = require "PZSurvivorToolkit/SourceProof"
require "PZSurvivorToolkit/ActionQueueTransfers"
local retainedBindingSource={capture=executionProof and executionProof.captureBindings,call=pcall,origin=executionProof and executionProof.closure,kind=type,meta=getmetatable,raw=rawget,equal=rawequal,sub=string.sub}
-- Keep the new dependency inside the existing source-owned wrapper boundary.
-- Unknown factories must never receive private callbacks or attempt records.
local function transferOutcomes(module)
    if type(module) ~= "table" or getmetatable(module) ~= nil or not executionProof
        or type(executionProof.own) ~= "function" or type(executionProof.closure) ~= "function"
        or type(executionProof.captureBindings) ~= "function" then return end
    local own, origin = executionProof.own, executionProof.closure
    local member = own(module, "sameMember")
    local retained = own(module, "retained")
    local authority = own(module, "authorityReader")
    local observer = own(module, "observer")
    local source = own(module, "atSource")
    local file = "ActionQueueTransferOutcome.lua"
    if origin(member, file) and origin(retained, file) and origin(authority, file) and origin(observer, file)
        and origin(source, file) and executionProof.own == own and executionProof.closure == origin then
        return member, retained, authority, observer, source
    end
end
local outcomeModule = require "PZSurvivorToolkit/ActionQueueTransferOutcome"
local requestModule = require "PZSurvivorToolkit/ActionQueueTransferRequests"
local requestMethods, requestAttempted, requestBinding
local function transferRequests()
    if requestMethods then return requestMethods end
    if requestAttempted or requestBinding or type(getFilenameOfClosure) ~= "function" then return end
    requestBinding = true
    local ok, methods = pcall(function()
        if type(requestModule) ~= "table" or getmetatable(requestModule) ~= nil or not executionProof then return end
        local own, origin = executionProof.own, executionProof.closure
        if type(own) ~= "function" or type(origin) ~= "function" then return end
        local result = {}
        for _, name in ipairs({"prepare", "clear", "reset", "observe"}) do
            local method = own(requestModule, name)
            if not origin(method, "ActionQueueTransferRequests.lua") then return end
            result[name] = method
        end
        if executionProof.own == own and executionProof.closure == origin then
            result.proofOwn, result.proofOrigin = own, origin
            return result
        end
    end)
    requestBinding, requestAttempted = false, true
    if ok then requestMethods = methods end
    return requestMethods
end

local bindTransferOutcomes
local sameMember, retainedTransfer, returnAuthority, observeAttempt, sourceEvidence
-- Some native-source fixtures and delayed loaders expose metadata only later.
-- Bootstrap once when it becomes available; verified hot calls use the direct
-- captured functions and unsupported modules never receive private arguments.
sameMember = function(item, member)
    if bindTransferOutcomes and bindTransferOutcomes() then return sameMember(item, member) end
    return false
end
retainedTransfer = function(action, execution)
    if bindTransferOutcomes and bindTransferOutcomes() then return retainedTransfer(action, execution) end
    return false
end
returnAuthority = function(client, transaction)
    if bindTransferOutcomes and bindTransferOutcomes() then return returnAuthority(client, transaction) end
    return "unavailable"
end
observeAttempt = function(proof, attempt)
    if bindTransferOutcomes and bindTransferOutcomes() then return observeAttempt(proof, attempt) end
    return "unavailable"
end
sourceEvidence = function(action, expected)
    if bindTransferOutcomes and bindTransferOutcomes() then return sourceEvidence(action, expected) end
    return false
end
local returnFailures, failureSerial = {}, 0
local completedReturnDebt
local returnSuccessState, returnSuccessBlocked, keepReturnSuccess
local returnSuccessEnrolling = {}
local cleanupFailureIssued = false
local handStatusMarker = {} -- Presentation only. Scheduling never reads this entry.
local cleanupWatchMarker = {} -- Negative lookup hint only; private step/frame checks grant authority.
local cleanupContinuationMarker, cleanupContinuationsIssued = {}, false
local bindCleanupNative, observeCleanupReceipt
local captureOptionalEquipment
local MAX_RETURN_FAILURES = 32
local MAX_EXECUTION_MEMBERS, MAX_EXECUTION_BORROWING_WORK = 32, 128
local cleanupMarker = {}
local cleanupAdmissionMarker = {}

local operationMarker, stepMarker, restorationMarker = {}, {}, {}
local optionalRestorationActive
-- An accepted cancellation owns only its current native episode and earned
-- cleanup. Editor invalidation still revokes all optional continuations.
local cancellations = {}
local function cancellation(queue)
    local state = cancellations[queue]
    if not state then return end
    local current = queue.current
    local member = state.members[current]
    if ISTimedActionQueue.queues[state.character] ~= queue or queue.character ~= state.character
        or queue.queue ~= state.list or state.character:isDead()
        or getSpecificPlayer(state.character:getPlayerNum()) ~= state.character
        or state.request.action ~= state.action or state.request.token ~= state.token
        or (queue.toolkitOperationGeneration or 0) ~= state.generation
        or queue.queue[1] ~= current
        or not (current == state.action and current.action == state.native
            and current.toolkitQueueOperation == state.token
            and (queue.toolkitGroupCancel == state.request or state.scheduled and queue.toolkitGroupCancel == nil)
            or state.scheduled and member and not queue.toolkitGroupCancel
                and current.toolkitQueueOperation == member.token
                and (not member.native or current.action == member.native)) then
        cancellations[queue] = nil; return
    end
    return state
end
local function cancellationRecord(record)
    local state = record and cancellation(record.queue)
    if not state then return end
    if state.record == record then return state end
    for action, member in pairs(state.members) do
        if action.toolkitQueueOperation == member.token and record.token == member.token then return state end
    end
end
local function generationMatches(character, queue, generation, action)
    if (queue.toolkitOperationGeneration or 0) == generation then return true end
    local state = cancellation(queue)
    if not state or state.character ~= character then return false end
    local member = state.members[action]
    return state.record.actions[action] ~= nil and generation == state.originalGeneration
        or member ~= nil and (member.generation == generation or member.nativeGeneration == generation
            or state.originalGeneration == generation)
            and action.toolkitQueueOperation == member.token
end
function Settlement.cancellationGeneration(action, generation)
    local queue = action and ISTimedActionQueue.queues[action.character]
    local state = queue and cancellation(queue)
    return not not (state and generationMatches(action.character, queue, generation, action))
end
function Settlement.drainingAction(action)
    local queue = action and ISTimedActionQueue.queues[action.character]
    local state = queue and cancellation(queue)
    return not not (state and queue.current == action
        and (action == state.action or state.members[action]))
end
function Settlement.bindCancellation(action)
    -- Queue calls this once after the real native allocation. The independent
    -- failure witness must never be created retrospectively at failure time.
    if cleanupFailureIssued then pcall(bindCleanupNative, action) end
    local queue = action and ISTimedActionQueue.queues[action.character]
    local state = queue and cancellation(queue)
    local member = state and state.members[action]
    if member and not member.native and action.action then
        member.native, member.nativeGeneration = action.action, queue.toolkitOperationGeneration or 0
    end
end
function Settlement.resetCancellation(queue) cancellations[queue] = nil end
function Settlement.completeCancellation(queue, action)
    local state = cancellation(queue)
    if not state then return end
    local member = state.members[action]
    if member then state.members[action] = nil end
    for _ in pairs(state.members) do return end
    cancellations[queue] = nil
end
-- Only this actual editor transition may bridge a generation for admitted debt.
-- Reset/death/replaced queues and arbitrary generation changes never do.
function Settlement.invalidateEditor(queue)
    local state = cancellation(queue)
    local acknowledgements = Toolkit.ActionQueueAcknowledgements
    -- Explicit editor invalidation revokes optional UI debt; admitted native
    -- cancellation receipts retain their separate generation bridge below.
    Settlement.resetReturnFailures(queue, true)
    if not acknowledgements or acknowledgements.invalidateEditor(queue) ~= true then
        Toolkit.ActionQueueOperations.invalidateQueue(queue)
    end
    if state and not Toolkit.Settings.actionQueue()
        and (queue.toolkitOperationGeneration or 0) == state.generation + 1 then
        state.generation = queue.toolkitOperationGeneration
    end
end
local function operationLive(record)
    return record and record.queue == ISTimedActionQueue.queues[record.character]
        and record.queue.character == record.character and not record.character:isDead()
        and ((record.queue.toolkitOperationGeneration or 0) == record.generation
            and (Toolkit.Settings and Toolkit.Settings.actionQueue() or record.restoration and not record.token.toolkitCancelled) or cancellationRecord(record))
end

-- Operation seals capture actors/queues. Check their live native filename
-- without putting the seal into SourceProof's strong filename-metadata cache.
local function settlementSealTrusted(token,marker,seal)
    local api=retainedBindingSource
    if api.checkingSeal or api.kind(token)~="table" or api.meta(token)~=nil
        or api.kind(seal)~="function" or not api.equal(api.raw(token,marker),seal)
        or api.kind(executionProof)~="table" or api.meta(executionProof)~=nil or api.kind(api.origin)~="function"
        or not api.equal(api.raw(executionProof,"closure"),api.origin) then return false end
    local accessor=getFilenameOfClosure
    if api.kind(accessor)~="function" then return false end
    -- Refuse nested operation lookups while metadata runs. No seal/actor is
    -- stored in this transient fence, and captured pcall always releases it.
    api.checkingSeal=true
    local ok,path=api.call(accessor,seal)
    api.checkingSeal=nil
    if not ok or api.kind(path)~="string" or not api.equal(getFilenameOfClosure,accessor)
        or api.meta(token)~=nil or not api.equal(api.raw(token,marker),seal)
        or api.meta(executionProof)~=nil or not api.equal(api.raw(executionProof,"closure"),api.origin) then return false end
    -- Check the final component of this freshly read path. Kahlua's pattern
    -- matcher otherwise retries the capture at each position in a long path.
    local file="ActionQueueSettlement.lua"
    if path==file then return true end
    local boundary=#path-#file
    if boundary<1 or api.sub(path,boundary+1)~=file then return false end
    local separator=api.sub(path,boundary,boundary)
    return separator=="/" or separator=="\\"
end
local function operationSealTrusted(token,seal)
    return settlementSealTrusted(token,operationMarker,seal)
end

local function operation(character, token, create, restoration)
    local api=retainedBindingSource
    if api.checkingSeal or api.kind(token)~="table" or api.meta(token)~=nil or not character then return end
    local seal=api.raw(token,operationMarker)
    if seal~=nil then
        if not operationSealTrusted(token,seal) then return end
        local opened,record=api.call(seal,token)
        if not opened or api.kind(record)~="table" or api.meta(record)~=nil
            or not api.equal(api.raw(record,"token"),token)
            or not api.equal(api.raw(record,"character"),character) then return end
        return operationLive(record) and record or nil
    end
    local queue = ISTimedActionQueue.queues[character]
    if not create or not queue then return end
    local record = {character = character, token = token, queue = queue, restoration = restoration,
        generation = queue.toolkitOperationGeneration or 0, phase = "prepare", steps = {}, actions = {}, borrowings = {}}
    if not operationLive(record) then return end
    token[operationMarker] = function(value) if value == token then return record end end
    return record
end

-- The native producer owns this pickup only while its menu callback runs.
-- Bind restoration to that episode before the first native begin.
function Settlement.beginIndependentRestoration(episode, action)
    local crafts = Toolkit.ActionQueueCraftLoans
    local craftPickup = crafts and crafts.ownsPickup and crafts.ownsPickup(episode, action)
        and executionProof.closure(crafts.ownsPickup, "ActionQueueCraftLoans.lua")
    local wring = Toolkit.ActionQueueRestoration
    local wringPickup = wring and executionProof.closure(wring.ownsWringPreparation, "ActionQueueRestoration.lua")
        and wring.ownsWringPreparation(episode, action) == true
    local fluidPickup = wring and executionProof.closure(wring.ownsFluidPreparation, "ActionQueueRestoration.lua")
        and wring.ownsFluidPreparation(episode, action) == true
    local dryPickup = wring and executionProof.closure(wring.ownsDryPreparation, "ActionQueueRestoration.lua")
        and wring.ownsDryPreparation(episode, action) == true
    local world = Toolkit.ActionQueueWorldScrap
    local worldPickup = world and executionProof.closure(world.ownsPreparation, "ActionQueueWorldScrap.lua")
        and world.ownsPreparation(episode, action) == true
    local fishing = Toolkit.ActionQueueFishingRestoration
    local fishingPickup = fishing and executionProof.closure(fishing.ownsPreparation, "ActionQueueFishingRestoration.lua")
        and fishing.ownsPreparation(episode, action) == true
    local health = Toolkit.ActionQueueHealth
    local healthPickup = health and executionProof.closure(health.ownsSupplyPickup, "ActionQueueHealth.lua")
        and health.ownsSupplyPickup(episode, action) == true
    local alarm = Toolkit.ActionQueueRadialAlarm
    local alarmPickup = alarm and executionProof.closure(alarm.ownsPickup, "ActionQueueRadialAlarm.lua")
        and alarm.ownsPickup(episode, action) == true
    local beltCheck
    if not craftPickup and not wringPickup and not fluidPickup and not dryPickup and not worldPickup and not fishingPickup and not healthPickup and not alarmPickup then
        local producer = Toolkit.ActionQueueRazorProducer
        if not producer or not executionProof.closure(producer.owns, "ActionQueueRazorProducer.lua")
            or not producer.owns(episode) then return false end
        local current = episode.currentAction
        if not current or current ~= episode.pickup and not (episode.belt and current == episode.equip) then return false end
        if action ~= current then
            -- Only the sealed command sitting in this belt Equip's place
            -- can share its editor-off lifecycle. It earns no grip itself.
            if not episode.belt or current ~= episode.equip or action ~= episode.equipCheck
                or action.toolkitQueueOperation ~= current.toolkitQueueOperation
                or not Toolkit.ActionQueueOperations.isCommand(action) then return false end
            beltCheck = true
        end
    end
    if action.character ~= episode.actor then return false end
    local token = action.toolkitQueueOperation
    local queue = ISTimedActionQueue.getTimedActionQueue(episode.actor)
    Toolkit.ActionQueue.updateOperationState(queue)
    if type(token) ~= "table" or token.toolkitCancelled then return false end
    local owner = craftPickup and crafts or worldPickup and episode.restorationOwner or episode
    local record = operation(episode.actor, token, true, owner)
    if not record or record.restoration ~= owner then return false end
    if craftPickup then
        record.craftPickups = record.craftPickups or {}
        record.craftPickups[action] = true
    end
    if worldPickup or healthPickup or fishingPickup or beltCheck then
        record.restorationPreparations = record.restorationPreparations or {}
        record.restorationPreparations[action] = true
    end
    token[restorationMarker] = true
    return true
end

function Settlement.restorationActive(action)
    local token = action and action.toolkitQueueOperation
    if type(token) ~= "table" or not rawget(token, restorationMarker) then return false end
    local record = operation(action.character, token)
    local episode = record and record.restoration
    if not episode then return false end
    if optionalRestorationActive and optionalRestorationActive(action, record) then return true end
    if record.craftPickups then return record.craftPickups[action] == true end
    if record.restorationPreparations and record.restorationPreparations[action] then return true end
    local step = record.actions[action]
    return action == episode.pickup or action == episode.equip or action == episode.body
        or step ~= nil and step.phase == "cleanup" and (episode.belt and action == episode.cleanup or step.returnClaim ~= nil or step.returnClaims ~= nil or step.required == true or step.returning ~= nil)
end

function Settlement.admitCancellation(queue, request, decision)
    local policy = Toolkit.ActionQueuePolicy
    local action = request and request.action
    if not Toolkit.Settings.actionQueue() or not decision or decision.allowed ~= true or decision.first ~= 1
        or not policy or not policy.editUnchanged(queue, decision.snapshot)
        or not action or not action.action
        or action.character ~= queue.character or queue.current ~= action or queue.queue[1] ~= action
        or request.token ~= action.toolkitQueueOperation or type(request.token) ~= "table" or request.token.toolkitCancelled then return false end
    local record = operation(action.character, request.token, true)
    if not record then return false end
    local scopes = {}
    local function capture(scope)
        if scope and scope.phase ~= "retired" and scope.character == action.character
            and scope.queue == queue and scope.generation == record.generation then scopes[scope] = true end
    end
    capture(record.preparationScope)
    for _, binding in ipairs(record.borrowings) do capture(binding.scope) end
    local execution = Toolkit.ActionQueueExecution
    if execution and type(execution.admitEditMember) == "function" then
        for index = decision.first, decision.last do execution.admitEditMember(queue.queue[index]) end
    end
    cancellations[queue] = {character = action.character, action = action, native = action.action,
        token = request.token, request = request, record = record, list = queue.queue, members = {}, scopes = scopes,
        generation = queue.toolkitOperationGeneration or 0, originalGeneration = record.generation}
    return true
end
local function admitCleanup(queue, action)
    local state = cancellation(queue)
    if state then state.members[action] = {token = action.toolkitQueueOperation,
        generation = queue.toolkitOperationGeneration or 0, native = action.action} end
end

local function stepProof(handle)
    local seal = type(handle) == "table" and rawget(handle, stepMarker)
    return type(seal) == "function" and seal(handle) or nil
end

-- Records live with their operation, not the shrinking native queue. Merely
-- accepting or removing a step never earns an effect or permission to replay it.
function Settlement.track(action, phase)
    if phase ~= "prepare" and phase ~= "body" and phase ~= "cleanup" then return end
    local record = action and operation(action.character, action.toolkitQueueOperation, true)
    if not record then return end
    local step = record.actions[action]
    if step then
        -- Generic enqueue tracking must not overwrite a reviewed adapter's role.
        if phase ~= "body" and step.state == "pending" then step.phase = phase end
        return step.handle
    end
    step = {operation = record, action = action, phase = phase, state = "pending"}
    local handle = {}
    handle[stepMarker] = function(value) if value == handle then return step end end
    step.handle = handle
    record.actions[action], record.steps[#record.steps + 1] = step, step
    return handle
end

local optionalBodyStarted,bindPlannedReturn
function Settlement.started(action)
    Settlement.track(action, "body")
    local record = action and operation(action.character, action.toolkitQueueOperation)
    local step = record and record.actions[action]
    if step then step.started, record.phase = true, step.phase end
    if optionalBodyStarted then optionalBodyStarted(action) end
end

-- The native callback's receipt AND the adapter's exact observed effect must
-- refer to this step. A receipt from another action cannot pay its obligation.
function Settlement.bindEffect(handle, receipt)
    local step = stepProof(handle)
    if not step or not operationLive(step.operation) or step.state ~= "pending"
        or step.receipt or not Settlement.effectBelongs(receipt, step.action) then return false end
    step.receipt = receipt
    return true
end

function Settlement.earn(handle, receipt, observed)
    local step = stepProof(handle)
    if not step or not operationLive(step.operation) or step.action.character ~= step.operation.character
        or step.action.toolkitQueueOperation ~= step.operation.token then return false end
    if step.state == "earned" then return false end
    if not Settlement.effectBelongs(receipt, step.action) or not Settlement.confirmEffect(receipt, observed) then return false end
    step.state, step.receipt = "earned", receipt
    return true
end

function Settlement.earned(handle)
    local step = stepProof(handle)
    return step and operationLive(step.operation) and step.state == "earned"
        and step.action.character == step.operation.character
        and step.action.toolkitQueueOperation == step.operation.token or false
end

-- Cleanup belongs to private steps. The action and its Host item proxy
-- can change while an adapter is being inspected.
local Cleanup = {}

function Cleanup.itemIdentity(item)
    if item then return {id = item:getID(), fullType = item:getFullType()} end
end

function Cleanup.bind(step, kind, item, prerequisites)
    step.prerequisites, step.kind = prerequisites, kind
    if item then step.item = item end
end

function Cleanup.dependsOn(owner, step)
    for _, previous in ipairs(owner.prerequisites or {}) do
        if previous == step then return true end
    end
    return false
end

function Settlement.cleanupAfter(action, prerequisites)
    if type(prerequisites) ~= "table" then return false end
    local handle = Settlement.track(action, "cleanup")
    local step, before = stepProof(handle), {}
    if not step or step.prerequisites then return false end
    for _, prerequisite in ipairs(prerequisites) do
        local previous = stepProof(prerequisite)
        if not previous or previous.operation ~= step.operation or previous == step
            or previous.phase == "cleanup" then return false end
        before[#before + 1] = previous
    end
    Cleanup.bind(step, action.Type, Cleanup.itemIdentity(action.item), before)
    return true
end

function Settlement.cleanup(action, prerequisite, retainMask)
    if not Settlement.cleanupAfter(action, {prerequisite}) then return false end
    if retainMask and action.Type == "ISWearClothing" and executionProof
        and executionProof.closure(retainMask, "BulkFood.lua") then
        local record = operation(action.character, action.toolkitQueueOperation)
        record.actions[action].retainMask = retainMask
    end
    return true
end

local function requiredCleanup(action, expanding)
    local record = action and operation(action.character, action.toolkitQueueOperation)
    local step = record and record.actions[action]
    if not step or step.phase ~= "cleanup" then return false end
    local reviewed = Toolkit.ActionQueuePolicy and type(Toolkit.ActionQueuePolicy.inspect) == "function"
        and Toolkit.ActionQueuePolicy.inspect(action)
    if not reviewed and expanding and action._isAddingActions and action.Type == "ISQueueActionsAction"
        and Toolkit.ActionQueueOperations and Toolkit.ActionQueueOperations.isCommand(action)
        and Toolkit.ActionQueueDefinitions then
        reviewed = Toolkit.ActionQueueDefinitions.inspect(action)
    end
    if action.Type ~= step.kind
        or step.item and (not action.item or action.item:getID() ~= step.item.id
            or action.item:getFullType() ~= step.item.fullType)
        or not reviewed then return false end
    if step.required then return step end
    for _, previous in ipairs(step.prerequisites or {}) do
        if previous.state == "earned" then return step end
    end
    return false
end

-- Keep the original owner across inspection. Resolving the parent's token
-- again afterwards could authorize a different operation.
function Cleanup.parent(action, parent)
    local queue = parent and ISTimedActionQueue.queues[parent.character]
    if not action or not queue or queue.current ~= parent or queue.queue[1] ~= parent
        or parent.Type ~= "ISQueueActionsAction" or action.character ~= parent.character
        or action.toolkitQueueOperation ~= parent.toolkitQueueOperation then return end
    return requiredCleanup(parent, true)
end

function Cleanup.parentAttached(owner)
    local record, parent = owner.operation, owner.action
    local queue = record.queue
    return ISTimedActionQueue.queues[record.character] == queue
        and queue.current == parent and queue.queue[1] == parent
        and parent.Type == "ISQueueActionsAction" and owner.phase == "cleanup"
        and parent.character == record.character and parent.toolkitQueueOperation == record.token
end

function Cleanup.attached(owner, action)
    local record = owner.operation
    return Cleanup.parentAttached(owner)
        and action.character == record.character and action.toolkitQueueOperation == record.token
end

function Cleanup.inherit(owner, action)
    if not Cleanup.attached(owner, action) then return end
    local step = stepProof(Settlement.track(action, "cleanup"))
    if not step or step.operation ~= owner.operation then return end
    local kind, item = action.Type, Cleanup.itemIdentity(action.item)
    if not Cleanup.attached(owner, action) then return end
    admitCleanup(owner.operation.queue, action)
    Cleanup.bind(step, kind, item, owner.prerequisites)
    step.required = true
    return step
end

function Settlement.inheritCleanup(action, parent)
    local owner = Cleanup.parent(action, parent)
    if not owner or not Toolkit.ActionQueuePolicy.inspect(action) then return false end
    return Cleanup.inherit(owner, action) ~= nil
end

local pickupApproachBinding
local function pickupApproach(action, container, character)
    local owner = Toolkit.ActionQueueApproach
    local checker = owner and owner.isContainer
    if not executionProof or not executionProof.closure(checker, "ActionQueueApproach.lua") then return false end
    if not pickupApproachBinding then pickupApproachBinding = {owner = owner, checker = checker} end
    return owner == pickupApproachBinding.owner and checker == pickupApproachBinding.checker
        and checker(action, container, character) == true
end

-- Failure isolation asks only about this private operation, never enqueue
-- pickup hints or a copied diagnostics table. Prior mutating work and earned
-- cleanup remain outside the unreceived singleton contract.
function Settlement.rejectedPickupUntouched(action, members)
    local record = action and operation(action.character, action.toolkitQueueOperation)
    local queue = record and record.queue
    local current = record and record.actions[action]
    if not current or not queue or queue.current ~= action or queue.queue[1] ~= action
        or #record.steps > 32 or #record.borrowings > 32 or type(members) ~= "table" or #members > 31 then return false end
    for _, step in ipairs(record.steps) do
        if step.state ~= "pending" or step.required or step.receipt then return false end
        -- Absence without a started receipt is unknown, not proof of no effect.
        if step ~= current and not step.started and queue:indexOf(step.action) <= 1 then return false end
        if step ~= current and step.started then
            local previous = step.action
            local walking = previous.Type == "ISWalkToTimedAction" or previous.Type == "ISWalkToTimedActionF"
                or previous.Type == "ISPathFindAction"
            if queue:indexOf(previous) ~= -1 then return false end
            if walking then
                if not Toolkit.ActionQueuePolicy.matchesNative(previous) then return false end
            elseif previous.Type ~= "ISQueueActionsAction"
                or not pickupApproach(previous, action.srcContainer, action.character) then return false end
        end
        for _, prerequisite in ipairs(step.prerequisites or {}) do
            if prerequisite.state ~= "pending" then return false end
        end
    end
    for _, binding in ipairs(record.borrowings) do
        local candidate = binding.candidate
        if not candidate or candidate.phase ~= "prepare" or candidate.ambiguous
            or candidate.step and candidate.step.state ~= "pending" then return false end
    end
    for _, member in ipairs(members) do
        local step = record.actions[member]
        if not step or member.toolkitQueueOperation ~= record.token or step.started or step.state ~= "pending"
            or requiredCleanup(member) then return false end
    end
    return true
end

-- A pending Grab owner may contain its reviewed approach and one transfer.
function Settlement.pendingRejectedPickupGrab(queue, action, approach)
    local record = operation(action.character, action.toolkitQueueOperation)
    if not record or record.queue ~= queue or record.phase ~= "prepare"
        or record.generation ~= (queue.toolkitOperationGeneration or 0)
        or record.settlement or record.preparationScope or #record.borrowings ~= 0
        or #record.steps ~= (approach and 2 or 1) then return false end
    local function pending(member, index)
        local step = record.actions[member]
        return step ~= nil and record.steps[index] == step and step.action == member
            and step.phase == "body" and step.state == "pending" and not step.started
            and not step.required and not step.receipt and not step.preparation and not step.returning
            and (not step.prerequisites or #step.prerequisites == 0)
    end
    return pending(action, approach and 2 or 1) and (not approach or pending(approach, 1))
end

-- Value-only diagnostics. Callers cannot mutate proof, renew it after reset or
-- turn an enqueue claim into an authoritative result.
function Settlement.operationState(action)
    local record = action and operation(action.character, action.toolkitQueueOperation)
    if not record then return end
    local result = {phase = record.phase, generation = record.generation, steps = {}}
    local optional = record.preparationScope and record.preparationScope.optionalReturnPlan
    if optional then result.optionalReturnState, result.optionalReturnDetail = optional.state, optional.detail end
    for _, step in ipairs(record.steps) do
        result.steps[#result.steps + 1] = {phase = step.phase, state = step.state, started = step.started == true,
            observedPreparation = step.preparation ~= nil and not step.preparation.requireEffect,
            observedCleanup = step.preparation ~= nil and step.preparation.requireEffect == true, kind = step.action.Type,
            plannedTransfer = step.returning ~= nil, transferDirection = step.returning and step.returning.direction,
            itemId = step.item and step.item.id, itemType = step.item and step.item.fullType}
    end
    result.borrowings = {}
    for _, binding in ipairs(record.borrowings) do
        local candidate = binding.candidate
        result.borrowings[#result.borrowings + 1] = {id = candidate.id, fullType = candidate.fullType, state = candidate.phase}
    end
    return result
end

-- A bounded observation of existing obligations, never an execution forecast.
-- Avoid operationLive: its cancellation bridge may retire state and invoke
-- settings/native callbacks. Missing history remains explicitly unknown.
local editLedgerOrigin = executionProof and executionProof.closure
local function editLedger(queue, current, budget)
    local function take()
        if not budget then return true end
        budget.remaining = budget.remaining - 1
        return budget.remaining >= 0
    end
    local function unknown() return {status = "unhandled", reason = "edit_obligation_unknown"} end
    -- Query-local list freshness only: retaining an old array in the private
    -- operation would also retain unrelated tail actions after replacement.
    local list = type(queue) == "table" and rawget(queue, "queue")
    if PZSurvivorToolkit ~= Toolkit or Toolkit.ActionQueueSettlement ~= Settlement
        or type(queue) ~= "table" or type(current) ~= "table" or type(queue.queue) ~= "table"
        or getmetatable(queue.queue) ~= nil or queue.current ~= current or queue.queue[1] ~= current
        or rawget(current, "character") ~= queue.character or not queue.character
        or not ISTimedActionQueue or not ISTimedActionQueue.queues
        or ISTimedActionQueue.queues[queue.character] ~= queue
        or queue.toolkitCancel or queue.toolkitGroupCancel or queue.toolkitResume
        or queue.toolkitOutcomeWait or queue.toolkitStopIntent or cancellations[queue] then return unknown() end
    local token, generation = rawget(current, "toolkitQueueOperation"), queue.toolkitOperationGeneration or 0
    if type(generation) ~= "number" or generation % 1 ~= 0
        or type(token) ~= "table" or getmetatable(token) ~= nil or token.toolkitCancelled
        or not executionProof or executionProof.closure ~= editLedgerOrigin
        or type(editLedgerOrigin) ~= "function" then return unknown() end
    local seal = rawget(token, operationMarker)
    if not operationSealTrusted(token,seal) then return unknown() end
    local ok, record = pcall(seal, token)
    if not ok or type(record) ~= "table" or getmetatable(record) ~= nil
        or record.token ~= token or record.queue ~= queue or list ~= queue.queue
        or record.character ~= queue.character or record.generation ~= generation or record.settlement
        or queue.current ~= current or queue.queue[1] ~= current or rawget(current, "character") ~= record.character
        or rawget(current, "toolkitQueueOperation") ~= token or token.toolkitCancelled
        or ISTimedActionQueue.queues[record.character] ~= queue or (queue.toolkitOperationGeneration or 0) ~= generation
        or queue.toolkitCancel or queue.toolkitGroupCancel or queue.toolkitResume
        or queue.toolkitOutcomeWait or queue.toolkitStopIntent or cancellations[queue] then return unknown() end
    local function boundedArray(values, maximum)
        if type(values) ~= "table" or getmetatable(values) ~= nil then return end
        local count, size = 0, #values
        if size > maximum then return end
        for key in pairs(values) do
            count = count + 1
            if not take() or count > maximum or type(key) ~= "number" or key % 1 ~= 0 or key < 1 or key > size then return end
        end
        if count == size then return size end
    end
    local stepCount, borrowingCount = boundedArray(record.steps, 32), boundedArray(record.borrowings, 32)
    if not stepCount or not borrowingCount or type(record.actions) ~= "table" or not record.actions[current] then return unknown() end
    local hints = rawget(token, "toolkitPickups")
    local hinted = hints ~= nil
    if type(hints) == "table" and getmetatable(hints) == nil then
        hinted = false
        for _ in pairs(hints) do hinted = true; break end
    end
    local result = {status = "observed", generation = generation, steps = {}, borrowings = {},
        legacyHints = hinted, providersPresent = #providers > 0}
    local visits = 0
    for index = 1, stepCount do
        if not take() then return unknown() end
        local step = record.steps[index]
        if type(step) ~= "table" or getmetatable(step) ~= nil or step.operation ~= record
            or type(step.action) ~= "table" or rawget(step.action, "character") ~= record.character
            or rawget(step.action, "toolkitQueueOperation") ~= token or record.actions[step.action] ~= step
            or (step.phase ~= "prepare" and step.phase ~= "body" and step.phase ~= "cleanup")
            or type(step.state) ~= "string" then return unknown() end
        local required = step.required == true
        if step.prerequisites ~= nil then
            local count = boundedArray(step.prerequisites, 128 - visits)
            if not count then return unknown() end
            visits = visits + count
            for position = 1, count do
                if not take() then return unknown() end
                local previous = step.prerequisites[position]
                if type(previous) ~= "table" or getmetatable(previous) ~= nil or previous.operation ~= record
                    or not previous.action or record.actions[previous.action] ~= previous then return unknown() end
                required = required or previous.state == "earned"
            end
        end
        result.steps[index] = {action = step.action, phase = step.phase, state = step.state,
            started = step.started == true, required = required, returning = step.returning ~= nil}
    end
    for index = 1, borrowingCount do
        if not take() then return unknown() end
        local binding = record.borrowings[index]
        local candidate = type(binding) == "table" and getmetatable(binding) == nil and binding.candidate
        if type(candidate) ~= "table" or getmetatable(candidate) ~= nil or candidate.owner ~= token
            or type(candidate.id) ~= "number" or candidate.id % 1 ~= 0
            or type(candidate.fullType) ~= "string" or type(candidate.phase) ~= "string"
            or candidate.source == nil or candidate.destination == nil
            or candidate.plannedReturn ~= nil and type(candidate.plannedReturn) ~= "table" then return unknown() end
        local owner = candidate.sourceOwner
        if owner ~= nil and (type(owner) ~= "table" or getmetatable(owner) ~= nil
            or type(owner.id) ~= "number" or owner.id % 1 ~= 0 or type(owner.fullType) ~= "string") then return unknown() end
        result.borrowings[index] = {id = candidate.id, fullType = candidate.fullType, state = candidate.phase,
            ambiguous = candidate.ambiguous == true, source = candidate.source, destination = candidate.destination,
            sourceOwner = owner and {id = owner.id, fullType = owner.fullType} or nil,
            returning = candidate.returning ~= nil, plannedReturn = candidate.plannedReturn}
    end
    return result, record
end
function Settlement.editLedger(queue, current)
    -- Keep private records out of the public multiple-return boundary.
    return (editLedger(queue, current))
end

-- Prepare only the source-owned listener context for an existing retained
-- transfer. This reads bounded private metadata, never endpoints or native
-- effects; the returned validator still needs fresh native physical facts.
-- The caller supplies its captured factory rather than discovering a replacement.
function Settlement.prepareRetainedTransferBinding(queue,current,action,factory)
    local adapters=Toolkit.ActionQueueItemEditAdapters
    local capture=retainedBindingSource.capture
    if Settlement.prepareRetainedTransferBinding~=retainedBindingSource.prepare
        or Toolkit.ActionQueueSettlement~=Settlement
        or type(adapters)~="table"or getmetatable(adapters)~=nil
        or type(factory)~="function"or adapters.deferredTransferBinding~=factory
        or not executionProof or executionProof.closure~=editLedgerOrigin
        or type(capture)~="function"or executionProof.captureBindings~=capture
        or type(action)~="table"or action==current or activeEditCleanupBinding~=nil then return end
    local watch=capture({
        {owner=_G,keys={"PZSurvivorToolkit","ISTimedActionQueue","pcall"}},
        {owner=Toolkit,keys={"ActionQueueSettlement","ActionQueueItemEditAdapters"}},
        {owner=adapters,keys={"deferredTransferBinding"}},
        {owner=Settlement,keys={"prepareRetainedTransferBinding","transferListenerBinding"}},
        {owner=executionProof,keys={"closure","captureBindings"}},
    })
    if not watch or not editLedgerOrigin(factory,"ActionQueueItemEditAdapters.lua")or not watch()then return end
    local revision=providerRevision
    local ledger,record=editLedger(queue,current,{remaining=128})
    if ledger.status~="observed"or ledger.providersPresent or providerRevision~=revision
        or not watch()or not rawget(current,"action")
        or #queue.queue<2 or #queue.queue>32 or getmetatable(action)~=ISInventoryTransferAction
        or rawget(action,"character")~=record.character
        or rawget(action,"toolkitQueueOperation")~=record.token
        or rawget(action,"action")~=nil or rawget(action,"started")then return end
    local found=false
    for index=2,#queue.queue do
        local member=queue.queue[index]
        if rawget(member,"toolkitQueueOperation")~=record.token then break end
        if member==action then if found then return end;found=true end
    end
    if not found then return end
    local previousContext=activeEditCleanupBinding
    activeEditCleanupBinding={record=record,queue=queue,current=current,action=action}
    local ok,validate,alias,sourceWatch=retainedBindingSource.call(factory,action,current)
    activeEditCleanupBinding=previousContext
    if not ok or not watch()or providerRevision~=revision or #providers>0
        or type(validate)~="function"or type(sourceWatch)~="function"then return end
    -- Keep this API/owner and the private provider revision fresh through the
    -- caller's final raw boundary; the factory's watch covers its own sources.
    return validate,alias,function()
        return watch()and providerRevision==revision and #providers==0 and sourceWatch()
    end
end

retainedBindingSource.prepare=Settlement.prepareRetainedTransferBinding

-- Families retain their own identity/effect proofs. Registration grants no edit rights.
function Settlement.register(id, provider)
    assert(type(id) == "string" and type(provider) == "table" and type(provider.retain) == "function")
    assert(provider.ownsPickup == nil or type(provider.ownsPickup) == "function")
    local entry = byId[id]
    if not entry then
        entry = {id = id}
        providers[#providers + 1], byId[id] = entry, entry
    end
    entry.retain, entry.ownsPickup = provider.retain, provider.ownsPickup
    providerRevision = providerRevision + 1
end

function Settlement.requiredStep(action)
    local record = action and operation(action.character, action.toolkitQueueOperation)
    local step = record and record.actions[action]
    return step and step.required == true or false
end

function Settlement.isCleanup(action)
    return action and action.toolkitQueueReturn == cleanupMarker or false
end

-- A local effect is not an authoritative outcome. Marked client actions need
-- both observations; unmarked native/SP callbacks retain their existing proof.
local effectMarker = {}
local function effectProof(handle)
    if type(handle) ~= "table" then return end
    local seal = rawget(handle, effectMarker)
    if type(seal) == "function" then return seal(handle) end
end
function Settlement.captureEffect(action)
    local character = action.character
    local queue = ISTimedActionQueue.queues[character]
    local required = isClient() and (action.toolkitNativeTransaction ~= nil or action.toolkitNativeKind ~= nil)
    local acknowledgements = Toolkit.ActionQueueAcknowledgements
    local now = type(getTimestampMs) == "function" and getTimestampMs() or nil
    local handle = {}
    local proof = {action = action, native = action.action, character = character, queue = queue,
        generation = queue and (queue.toolkitOperationGeneration or 0), required = required,
        transaction = action.toolkitNativeTransaction, kind = action.toolkitNativeKind,
        acknowledgements = acknowledgements, capture = acknowledgements and acknowledgements.capture,
        observe = acknowledgements and acknowledgements.observe, deadline = now and now + 30000}
    -- Snapshot the earlier private loan now. An absent/ambiguous loan is a
    -- permanent negative for this effect, never permission to select future debt.
    proof.optionalEquipment = captureOptionalEquipment and captureOptionalEquipment(action,queue) or false
    handle[effectMarker] = function(candidate) if candidate == handle then return proof end end
    if required and type(proof.capture) == "function" then proof.receipt = proof.capture(action) end
    return handle
end

local function effectTerminal(proof, status)
    proof.terminal = status
    return status
end

function Settlement.effectState(handle, observed)
    local proof = effectProof(handle)
    if not proof then return "unavailable" end
    if proof.terminal then return proof.terminal end
    local character, action, queue = proof.character, proof.action, proof.queue
    if action.character ~= character or action.action ~= proof.native or not queue
        or ISTimedActionQueue.queues[character] ~= queue or character:isDead()
        or not generationMatches(character, queue, proof.generation, action)
        or action.toolkitNativeTransaction ~= proof.transaction or action.toolkitNativeKind ~= proof.kind then return effectTerminal(proof, "unavailable") end
    if proof.confirmed then return "completed" end
    if not proof.required then
        return observed == true and "completed" or effectTerminal(proof, "unavailable")
    end
    local acknowledgements = proof.acknowledgements
    if not acknowledgements or Toolkit.ActionQueueAcknowledgements ~= acknowledgements
        or type(proof.capture) ~= "function" or type(proof.observe) ~= "function"
        or acknowledgements.capture ~= proof.capture or acknowledgements.observe ~= proof.observe
        or not proof.deadline or type(getTimestampMs) ~= "function" then return effectTerminal(proof, "unavailable") end
    -- An early observer may precede Started, but can only bind that exact
    -- still-current native action. Never replace a receipt after binding it.
    if not proof.receipt then proof.receipt = proof.capture(action) end
    if proof.receipt then
        local state = proof.observe(action, proof.receipt)
        proof.authorityState = state
        if state == "canceled" or state == "rejected" then return effectTerminal(proof, state) end
        if state == nil then return effectTerminal(proof, "unavailable") end
        if state == "completed" and observed == true then return "completed" end
    end
    if getTimestampMs() >= proof.deadline then return effectTerminal(proof, "unavailable") end
    return "waiting"
end

function Settlement.effectBelongs(handle, action)
    local proof = effectProof(handle)
    return proof and proof.action == action or false
end

function Settlement.confirmEffect(handle, observed)
    local proof = effectProof(handle)
    if not proof or proof.confirmed or Settlement.effectState(handle, observed) ~= "completed" then return false end
    proof.confirmed = true
    return true
end

-- A delayed producer may collect several operations before constructing its
-- native cleanup. These are ownership claims, not proof that an effect ran.
local deferredMarker, obligationMarker, obligationScope, returnMarker, borrowingMarker = {}, {}, {}, {}, {}
local pollPickups, bindOwnership, bindPickup, sharedBorrowing
local itemTransactionDone, itemTransactionRejected = isItemTransactionDone, isItemTransactionRejected
local function deferred(scope)
    return type(scope) == "table" and scope.marker == deferredMarker
end

-- Closing a producer remains permanent. Only the scopes enrolled while the
-- cancellation was admitted retain observation of already-earned native debt.
local function cancellationScope(scope)
    local state = deferred(scope) and cancellation(scope.queue)
    return state and state.scopes[scope] == true and scope.character == state.character
        and scope.generation == state.originalGeneration or false
end

function Settlement.deferred(character, token)
    local queue = ISTimedActionQueue.getTimedActionQueue(character)
    local scope = {marker = deferredMarker, character = character, token = token, queue = queue,
        generation = queue.toolkitOperationGeneration or 0, tasks = {}, equipmentItems = {}, seen = {}, mixed = false, phase = "prepare"}
    local ledger = {candidates = {}, actions = {}, handles = {}, executors = {}, merging = {}}
    scope[borrowingMarker] = function(candidate) if candidate == scope then return ledger end end
    return scope
end

function Settlement.remember(scope, action, contract)
    if not deferred(scope) or scope.phase == "retired" or action.character ~= scope.character
        or not action.toolkitQueueOperation then return false end
    local token = action.toolkitQueueOperation
    Settlement.track(action, "body")
    if scope.token ~= token then scope.mixed = true end
    if scope.seen[action] then return false end
    scope.seen[action] = true
    local task = scope.tasks[token]
    if not task then task = {items = {}, pickups = {}, actions = {}}; scope.tasks[token] = task end
    task.actions[action] = true
    if not contract or contract.knownInputs == false or contract.dynamicInputs or contract.dynamicInputsByType then
        task.unknownInputs = true
    end
    for id in pairs(contract and contract.items or {}) do
        task.items[id] = true
        if contract.hands == scope.character then scope.equipmentItems[id] = true end
    end
    if contract and contract.equipment == scope.character then task.readsEquipment = true end
    for id in pairs(contract and contract.containerOwners or {}) do task.items[id] = true end
    -- A reader of an actual borrowed owner must retain its claim. Child
    -- transfers only name containerOwners, so Policy can distinguish read/read.
    local reads = contract and contract.locationReads
    if reads ~= nil then
        if type(reads) ~= "table" or getmetatable(reads) ~= nil then task.unknownInputs = true
        else
            for id, value in pairs(reads) do
                if type(id) ~= "number" or id ~= id or id <= -math.huge or id >= math.huge
                    or id % 1 ~= 0 or value ~= true then task.unknownInputs = true
                else task.items[id] = true end
            end
        end
    end
    for item, container in pairs(token.toolkitPickups or {}) do
        local id, fullType = item:getID(), item:getFullType()
        local previous = task.pickups[id]
        task.pickups[id] = {container = container, fullType = fullType,
            ambiguous = previous and (previous.ambiguous or previous.container ~= container or previous.fullType ~= fullType) or false}
    end
    return true
end

local function claimedInput(scope, task, id)
    return task.unknownInputs or task.items[id] or task.readsEquipment and scope.equipmentItems[id]
end

function Settlement.owner(scope, id, fullType, destination)
    if not deferred(scope) or scope.phase == "retired" then return end
    local owner
    for token, task in pairs(scope.tasks) do
        local pickup = task.pickups[id]
        if pickup and pickup.ambiguous then return end
        if pickup and pickup.fullType == fullType and pickup.container == destination then
            if owner then return end
            owner = token
        end
    end
    if not owner then return end
    for token, task in pairs(scope.tasks) do
        if token ~= owner and claimedInput(scope, task, id) then return end
    end
    return owner
end

function Settlement.context(scope, owner)
    if not deferred(scope) or scope.phase == "retired" or owner ~= nil and not scope.tasks[owner] then return end
    local token = owner or scope.token
    local shared = owner == nil and scope.mixed
    if shared then
        scope.restoreToken = scope.restoreToken or {}
        token = scope.restoreToken
    end
    if scope.phase == "prepare" then scope.phase = "cleanup" end
    return {settlement = scope, character = scope.character, token = token, queue = scope.queue,
        generation = scope.generation, sharedCleanup = shared or nil}
end

function Settlement.isLive(context)
    local scope = context and context.settlement
    if not deferred(scope) or scope.phase == "retired" or context.character ~= scope.character
        or context.queue ~= scope.queue or context.generation ~= scope.generation then return false end
    local character, queue, token = scope.character, scope.queue, context.token
    if not token or token.toolkitCancelled or token ~= scope.token and token ~= scope.restoreToken and not scope.tasks[token]
        or context.sharedCleanup and (not scope.mixed or token ~= scope.restoreToken)
        or not Toolkit.Settings or not Toolkit.Settings.actionQueue() or character:isDead()
        or ISTimedActionQueue.queues[character] ~= queue
        or (queue.toolkitOperationGeneration or 0) ~= scope.generation then return false end
    return true
end

function Settlement.obligation(context)
    if not Settlement.isLive(context) then return end
    context.settlement.phase = "scheduled"
    local scope = context.settlement
    local token = context.token
    local obligation = {marker = obligationMarker, token = token, phase = "cleanup",
        required = scope.mixed and token == scope.restoreToken}
    obligation[obligationScope] = function(candidate) if candidate == obligation then return scope, token end end
    return obligation
end

-- Native item transfers use their own transaction manager, not the generic
-- timed-action ACK. Observe its result before perform removes that transaction.
-- These observations do not grant edit rights or advance/retry native work.
local function returnProof(obligation)
    local seal = type(obligation) == "table" and rawget(obligation, returnMarker)
    return type(seal) == "function" and seal(obligation) or nil
end

local function arraySize(values)
    if type(values) ~= "table" then return end
    local size = #values
    for key in pairs(values) do
        if type(key) ~= "number" or key % 1 ~= 0 or key < 1 or key > size then return end
    end
    for index = 1, size do if values[index] == nil then return end end
    return size
end

local function returnGroups(action, empty)
    local groups, result, ids = action.queueList, {}, {}
    local size = arraySize(groups)
    if not size or size == 0 and not empty then return end
    for index = 1, size do
        local group = groups[index]
        local count = type(group) == "table" and arraySize(group.items)
        if not count or count < 1 or count > 20 then return end
        local members = {}
        for memberIndex = 1, count do
            local item = group.items[memberIndex]
            if not item or type(item.getID) ~= "function" or type(item.getFullType) ~= "function" then return end
            local id, fullType = item:getID(), item:getFullType()
            if type(id) ~= "number" or id % 1 ~= 0 or ids[id] or type(fullType) ~= "string" then return end
            ids[id] = true
            members[#members + 1] = {id = id, fullType = fullType}
        end
        result[#result + 1] = {ref = group, members = members}
    end
    return result
end

local function findMember(members, item)
    for _, member in ipairs(members or {}) do if sameMember(item, member) then return member end end
end

local function groupTail(groups)
    local result = {}
    for index = 2, #groups do result[#result + 1] = groups[index] end
    return result
end

local function groupsMatch(expected, actual, append)
    if not actual or (append and #actual < #expected or not append and #actual ~= #expected) then return false end
    for index, group in ipairs(expected) do
        local other = actual[index]
        if group.ref ~= other.ref or (append and #other.members < #group.members
            or not append and #other.members ~= #group.members) then return false end
        for memberIndex, member in ipairs(group.members) do
            local value = other.members[memberIndex]
            if value.id ~= member.id or value.fullType ~= member.fullType then return false end
        end
    end
    return true
end

-- Membership is an execution fact, never ownership of a wiped child action.
local function bindMembers(proof, groups)
    for _, group in ipairs(groups) do
        for _, member in ipairs(group.members) do
            local previous = proof.byId[member.id]
            if previous and (previous.fullType ~= member.fullType or previous.group ~= group.ref) then return false end
        end
    end
    for _, group in ipairs(groups) do
        for index, member in ipairs(group.members) do
            local previous = proof.byId[member.id]
            if not previous then
                previous = {id = member.id, fullType = member.fullType, group = group.ref}
                proof.byId[member.id] = previous
                proof.members[#proof.members + 1] = previous
                if proof.direction == "pickup" then bindPickup(proof, previous)
                else bindOwnership(proof, previous) end
            end
            group.members[index] = previous
        end
    end
    return true
end

local function baseReturnValid(proof)
    local action, character, scope, queue = proof.action, proof.character, proof.scope, proof.queue
    return not proof.invalid and (scope.phase ~= "retired" or cancellationScope(scope)) and scope.queue == queue and scope.character == character
        and scope.generation == proof.generation and proof.obligation.token == proof.token and action.character == character
        and action.action == proof.native and isClient() == proof.client
        and not character:isDead() and character:getPlayerNum() == proof.player and character:getOnlineID() == proof.online
        and getSpecificPlayer(proof.player) == character and ISTimedActionQueue.queues[character] == queue
        and generationMatches(character, queue, proof.generation, action)
        and action.srcContainer == proof.source and action.destContainer == proof.destination
        and character:getInventory() == (proof.direction == "pickup" and proof.destination or proof.source)
        and (not proof.client or isItemTransactionDone == itemTransactionDone
            and isItemTransactionRejected == itemTransactionRejected
            and (not proof.continuing or createItemTransaction == proof.createTransaction
                and removeItemTransaction == proof.removeTransaction))
end

local function guardedMember(proof, members)
    local member = findMember(members, proof.action.item)
    return member and proof.guard(proof.action, {id = member.id, fullType = member.fullType})
end

local function cursorValid(proof)
    if not baseReturnValid(proof) then return false end
    local action, attempt = proof.action, proof.active
    if attempt and not attempt.finished then
        return guardedMember(proof, attempt.members)
            and (not proof.client or action.transactionId == attempt.transaction or action.transactionId == 0)
    end
    if proof.next then
        return proof.queue.current == action and proof.queue.queue[1] == action
            and sameMember(action.item, proof.next.groups[1].members[1])
            and guardedMember(proof, proof.next.groups[1].members)
            and (not proof.client or action.transactionId == proof.next.transaction)
    end
    return attempt and guardedMember(proof, attempt.members)
        and (not proof.client or action.transactionId == attempt.transaction or action.transactionId == 0)
end

local outcomeAttempted, outcomeBinding
bindTransferOutcomes = function()
    if outcomeAttempted or outcomeBinding or type(getFilenameOfClosure) ~= "function" then return false end
    outcomeBinding = true
    local function prepare()
        local member, retained, authority, observer, source = transferOutcomes(outcomeModule)
        if not member then return end
        local readAuthority = authority(itemTransactionDone, itemTransactionRejected)
        local observe = observer(function(proof, value)
            -- Physical arrival is common evidence; only this owner settles
            -- the corresponding private borrowing/cleanup obligation.
            local candidate = value.borrowed
            if proof.direction ~= "pickup" and candidate and not candidate.ambiguous then
                value.shared = value.shared or sharedBorrowing(proof.scope, candidate)
                local firstArrival = candidate.phase ~= "completed"
                candidate.phase = "completed"
                if completedReturnDebt then completedReturnDebt(proof, value, candidate) end
                if firstArrival and Toolkit.restorationFeedback then
                    pcall(Toolkit.restorationFeedback, proof.character, "UI_PZST_RestorationReturned", candidate.fullType)
                end
            end
        end)
        if type(readAuthority) == "function" and type(observe) == "function" then
            return member, retained, readAuthority, observe, source
        end
    end
    local ok, member, retained, authority, observer, source = pcall(prepare)
    outcomeBinding, outcomeAttempted = false, true
    if not ok or not member then return false end
    sameMember, retainedTransfer, returnAuthority, observeAttempt, sourceEvidence = member, retained, authority, observer, source
    return true
end
bindTransferOutcomes()

-- This capability is only for observation at the already-owned native cursor.
-- Ordinary source matching and policy permissions keep their original item.
function Settlement.returnMatches(action, obligation)
    local proof = returnProof(obligation)
    if not proof or proof.action ~= action or proof.stopped or proof.sequenceError or not cursorValid(proof) then return false end
    local queue = proof.queue
    return queue.current == action and queue.queue[1] == action
end

function Settlement.beginReturn(action, obligation, guard)
    local proof = returnProof(obligation)
    local groups = returnGroups(action)
    if not groups then return false, "group" end
    if proof then
        if not proof.next or proof.active and not proof.active.finished then return false, "duplicate" end
        if not Settlement.returnMatches(action, obligation) or not groupsMatch(proof.next.groups, groups, false) then return false, "continuation" end
    else
        local seal = type(obligation) == "table" and rawget(obligation, obligationScope)
        local scope, token, direction
        if type(seal) == "function" then scope, token, direction = seal(obligation) end
        if not scope or obligation.token ~= token or scope.phase == "retired" and not cancellationScope(scope) then return false, "obligation" end
        if type(guard) ~= "function" or not guard(action) then return false, "source" end
        local character, queue = action.character, scope.queue
        if character ~= scope.character or queue ~= ISTimedActionQueue.queues[character]
            or not generationMatches(character, queue, scope.generation, action)
            or queue.current ~= action or queue.queue[1] ~= action or not action.action
            or character:isDead() or getSpecificPlayer(character:getPlayerNum()) ~= character then return false, "native_scope" end
        local inventory = character:getInventory()
        if not action.srcContainer or not action.destContainer or action.destContainer == action.srcContainer or not action.item
            or direction == "pickup" and action.destContainer ~= inventory
            or direction ~= "pickup" and action.srcContainer ~= inventory then return false, "endpoints" end
        if not sameMember(action.item, groups[1].members[1]) then return false, "item_identity" end
        if direction ~= "pickup" then pollPickups(scope) end
        proof = {scope = scope, token = token, direction = direction, obligation = obligation, queue = queue, generation = scope.generation,
            action = action, native = action.action, character = character, player = character:getPlayerNum(), online = character:getOnlineID(),
            source = action.srcContainer, destination = action.destContainer, guard = guard, client = isClient(),
            createTransaction = createItemTransaction, removeTransaction = removeItemTransaction,
            members = {}, byId = {}, attempts = {}}
        obligation[returnMarker] = function(candidate) if candidate == obligation then return proof end end
    end
    if proof.direction ~= "pickup" then pollPickups(proof.scope) end
    if not bindMembers(proof, groups) then proof.sequenceError = true; return false, "item_identity" end
    for _, member in ipairs(groups[1].members) do
        if member.attempt then proof.sequenceError = true; return false, "duplicate_item" end
    end
    local ordinal = #proof.attempts + 1
    local transaction = action.transactionId
    local attempt = {ordinal = ordinal, phase = "perform", members = groups[1].members, before = groups,
        transaction = transaction, authority = returnAuthority(proof.client, transaction),
        deadline = type(getTimestampMs) == "function" and getTimestampMs() + 30000}
    local owner = operation(action.character, action.toolkitQueueOperation)
    local step = owner and owner.actions[action]
    local planned = step and step.returning
    local request = planned and planned.obligation == obligation and planned.execution and planned.execution.request
    if request and not request.paired and not request.ambiguous and request.phase == "submitted"
        and request.native == action.action and request.transaction == transaction and request.dispatcher == createItemTransaction
        and request.receipt and type(request.receipt.matchesTransaction) == "function"
        and request.receipt:matchesTransaction(action, transaction) then
        -- This is historical source evidence, not a capacity promise or physical
        -- completion. The existing authoritative/effect observer still decides.
        attempt.sourceRequest, request.paired = request, true
    end
    for _, member in ipairs(attempt.members) do member.attempt = ordinal end
    proof.active, proof.next = attempt, nil
    proof.attempts[ordinal] = attempt
    return true
end

function Settlement.refreshReturn(action, obligation)
    local proof = returnProof(obligation)
    local attempt = proof and proof.active
    if not attempt or proof.action ~= action or attempt.finished or attempt.refreshed
        or not Settlement.returnMatches(action, obligation) then return false end
    attempt.refreshed = true
    if proof.direction ~= "pickup" then pollPickups(proof.scope) end
    local groups = returnGroups(action, proof.client)
    local expected = proof.client and groupTail(attempt.before) or attempt.before
    -- Native isValid failure may discard the whole unexecuted suffix.
    local truncated = proof.client and groups and #groups == 0
    if not groups or not truncated and not groupsMatch(expected, groups, true) or not bindMembers(proof, groups) then
        attempt.invalid, proof.sequenceError = true, true; return false
    end
    if proof.client then attempt.after = groups
    else
        attempt.before, attempt.members = groups, groups[1].members
        for _, member in ipairs(attempt.members) do member.attempt = attempt.ordinal end
    end
    return true
end

function Settlement.finishReturn(obligation, succeeded)
    local proof = returnProof(obligation)
    local attempt = proof and proof.active
    if not attempt or attempt.finished then return false end
    attempt.finished, attempt.succeeded = true, succeeded == true
    local groups = returnGroups(proof.action, true)
    local expected = attempt.after or groupTail(attempt.before)
    local member = findMember(attempt.members, proof.action.item)
        or groups and groups[1] and groups[1].members[1]
    if not baseReturnValid(proof) or not member or not sameMember(proof.action.item, member)
        or not proof.guard(proof.action, {id = member.id, fullType = member.fullType}) then
        proof.invalid, attempt.invalid = true, true
    end
    if not groups or #groups > 0 and not groupsMatch(expected, groups, false)
        or groups and groups[1] and groups[1].ref == attempt.before[1].ref then
        proof.sequenceError, attempt.invalid = true, true
    end
    -- Capture earned effects before changing the cursor to a later transaction.
    if not proof.invalid then observeAttempt(proof, attempt) end
    if attempt.succeeded and groups and #groups > 0 and not proof.invalid and not proof.sequenceError then
        proof.continuing = true
        local transaction = proof.action.transactionId
        if proof.client and (type(transaction) ~= "number" or transaction == 0 or transaction % 1 ~= 0
            or type(proof.createTransaction) ~= "function" or type(proof.removeTransaction) ~= "function"
            or createItemTransaction ~= proof.createTransaction or removeItemTransaction ~= proof.removeTransaction) then proof.sequenceError = true end
        proof.next = {groups = groups, transaction = transaction}
    else proof.ended = true end
    Settlement.returnState(obligation)
    return true
end

-- Observe before native stop retires its transaction. An unconfirmed cancel is
-- unavailable, never a fabricated server cancellation. Native stop still owns all effects.
function Settlement.stopReturn(action, obligation, guard)
    if requestMethods then requestMethods.clear(action) end
    local proof = returnProof(obligation)
    if proof and proof.active and not proof.active.finished then return false end
    if proof then Settlement.returnState(obligation) end
    if not Settlement.beginReturn(action, obligation, guard) then return false end
    proof = returnProof(obligation)
    local attempt = proof.active
    attempt.phase, attempt.finished = "stop", true
    if proof.client and attempt.authority == "completed" then
        attempt.succeeded = true
        observeAttempt(proof, attempt)
    end
    attempt.succeeded = false
    attempt.terminal = attempt.authority == "rejected" and "rejected" or "unavailable"
    proof.stopped, proof.ended, proof.next = true, true, nil
    return true
end

function Settlement.returnState(obligation)
    local proof = returnProof(obligation)
    if not proof then return end
    if not cursorValid(proof) then proof.invalid = true end
    if proof.invalid then return "unavailable" end
    local waiting, failed, rejected = false, proof.sequenceError or proof.stopped, false
    for _, attempt in ipairs(proof.attempts) do
        local state = observeAttempt(proof, attempt)
        waiting = waiting or state == "waiting"
        failed = failed or state == "unavailable"
        rejected = rejected or state == "rejected"
    end
    if proof.sequenceError then return "unavailable" end
    if proof.next or not proof.ended then return "waiting" end
    for _, member in ipairs(proof.members) do if not member.attempt then failed = true end end
    if waiting then return "waiting" end
    if rejected then return "rejected" end
    return failed and "unavailable" or "completed"
end

function Settlement.returnItems(obligation)
    local state = Settlement.returnState(obligation)
    local proof = returnProof(obligation)
    if not proof then return end
    local items = {}
    for _, member in ipairs(proof.members) do
        local attempt = member.attempt and proof.attempts[member.attempt]
        items[#items + 1] = {id = member.id, fullType = member.fullType,
            state = proof.invalid and "unavailable" or member.completed and "completed"
                or attempt and (attempt.terminal or "waiting") or ((proof.ended or proof.sequenceError) and "unavailable" or "waiting")}
    end
    return items
end

-- Historical receipts are value copies, not live capabilities. They retain
-- already-earned effects after stop/reset and cannot activate a new obligation.
function Settlement.returnAttempts(obligation)
    Settlement.returnState(obligation)
    local proof = returnProof(obligation)
    if not proof then return end
    local attempts = {}
    for _, attempt in ipairs(proof.attempts) do
        local state = attempt.terminal or (proof.invalid and "unavailable" or "waiting")
        local items = {}
        for _, member in ipairs(attempt.members) do
            items[#items + 1] = {id = member.id, fullType = member.fullType, state = member.completed and "completed" or state}
        end
        attempts[#attempts + 1] = {ordinal = attempt.ordinal, phase = attempt.phase, state = state,
            transaction = proof.client and attempt.transaction or 0, authority = attempt.authority, items = items}
    end
    return attempts
end

-- Pickup candidates and activated obligations are separate from enqueue claims.
-- The sealed ledger survives child-action wipe and source membership pruning.
local function borrowing(scope)
    local seal = type(scope) == "table" and rawget(scope, borrowingMarker)
    return type(seal) == "function" and seal(scope) or nil
end

local function borrowingLive(scope)
    if not deferred(scope) or scope.character:isDead()
        or ISTimedActionQueue.queues[scope.character] ~= scope.queue then return false end
    if cancellationScope(scope) then return true end
    if scope.phase == "retired" or (scope.queue.toolkitOperationGeneration or 0) ~= scope.generation then return false end
    if Toolkit.Settings and Toolkit.Settings.actionQueue() then return true end
    local ledger = borrowing(scope)
    return ledger and ledger.restoration and operationLive(ledger.restoration) or false
end

-- The exact native pickup proves its original owner without relying on the
-- older enqueue-only pickup map. Competing task claims still prevent exclusive
-- cleanup; this classification grants no operation edit permission.
-- Execution probes have a small private-ledger work budget. Legacy explicit
-- waiver/cancellation proofs retain their existing path when no budget is passed.
local function takeExecutionWork(budget)
    if not budget then return true end
    budget.remaining = budget.remaining - 1
    return budget.remaining >= 0
end
local function restoringBorrowing(scope, task, candidate, budget)
    local present = false
    for action in pairs(task.actions or {}) do
        if not takeExecutionWork(budget) then return false end
        present = true
        local record = operation(scope.character, action.toolkitQueueOperation)
        local step = record and record.actions[action]
        if not step or not step.required or step.phase ~= "cleanup" then return false end
        local owned = false
        for _, previous in ipairs(step.prerequisites or {}) do
            if not takeExecutionWork(budget) then return false end
            if previous == candidate.step and previous.state == "earned" then owned = true; break end
        end
        if not owned then return false end
    end
    return present
end

sharedBorrowing = function(scope, candidate, budget)
    if not scope.tasks[candidate.owner] then return true end
    for token, task in pairs(scope.tasks) do
        if not takeExecutionWork(budget) then return true end
        local pickup = task.pickups[candidate.id]
        if pickup and (pickup.ambiguous or pickup.fullType ~= candidate.fullType
            or pickup.container ~= candidate.source or token ~= candidate.owner) then return true end
        if token ~= candidate.owner and claimedInput(scope, task, candidate.id)
            and not restoringBorrowing(scope, task, candidate, budget) then return true end
    end
    return false
end

function Settlement.preparePickup(scope, action)
    local ledger = borrowing(scope)
    if not ledger or scope.phase == "retired" or not borrowingLive(scope) or not action or action.character ~= scope.character
        or not scope.tasks[action.toolkitQueueOperation] or not action.item
        or not action.srcContainer or action.srcContainer == scope.character:getInventory()
        or action.destContainer ~= scope.character:getInventory() or action.item:getContainer() ~= action.srcContainer then return false end
    if ledger.actions[action] then return false end
    local id, fullType = action.item:getID(), action.item:getFullType()
    if type(id) ~= "number" or id % 1 ~= 0 or type(fullType) ~= "string" then return false end
    pollPickups(scope)
    local candidate = {id = id, fullType = fullType, source = action.srcContainer, destination = action.destContainer,
        owner = action.toolkitQueueOperation, phase = "prepare"}
    local holder = type(candidate.source.getContainingItem) == "function" and candidate.source:getContainingItem()
    if holder and type(holder.getInventory) == "function" and holder:getInventory() == candidate.source then
        candidate.sourceOwner = {id = holder:getID(), fullType = holder:getFullType()}
    end
    -- No outbound proof separates two unresolved borrowing episodes. Never let
    -- a late old pickup acquire the new episode merely because its ID matches.
    for _, previous in ipairs(ledger.candidates) do
        if previous.id == id and previous.phase ~= "completed" and previous.phase ~= "waived" then
            previous.ambiguous, candidate.ambiguous = true, true
        end
    end
    local record = operation(scope.character, candidate.owner, true)
    if not record then return false end
    local binding = {scope = scope, candidate = candidate}
    record.borrowings[#record.borrowings + 1] = binding
    candidate.step = stepProof(Settlement.track(action, "prepare"))
    candidate.step.borrowing = binding
    ledger.candidates[#ledger.candidates + 1], ledger.actions[action] = candidate, candidate
    ledger.executors[action] = {[id] = candidate}
    return true
end

bindPickup = function(proof, member)
    local ledger = borrowing(proof.scope)
    local mapped = ledger and ledger.executors[proof.action]
    local candidate = mapped and mapped[member.id]
    if candidate and candidate.fullType == member.fullType and candidate.source == proof.source
        and candidate.destination == proof.destination and candidate.phase == "prepare" and not candidate.ambiguous then
        member.borrowed, candidate.proof, candidate.member = candidate, proof, member
    end
end

local function queued(queue, action)
    for _, value in ipairs(queue.queue) do if value == action then return true end end
    return false
end

function Settlement.beforePickupMerge(scope, action, guard)
    local ledger = borrowing(scope)
    if not ledger or not borrowingLive(scope) or not ledger.actions[action] or not queued(scope.queue, action)
        or type(guard) ~= "function" or not guard(action) then return false end
    local pending, following = {}, false
    for _, child in ipairs(scope.queue.queue) do
        if child == action then following = true
        elseif following then
            local candidate = ledger.actions[child]
            if candidate and child.character == scope.character and child.toolkitQueueOperation == candidate.owner
                and child.srcContainer == candidate.source and child.destContainer == candidate.destination
                and child.srcContainer == action.srcContainer and child.destContainer == action.destContainer
                and sameMember(child.item, candidate) and guard(child) then
                pending[#pending + 1] = {action = child, candidate = candidate}
            end
        end
    end
    ledger.merging[action] = pending
    return true
end

local function wiped(action)
    for _ in pairs(action) do return false end
    return true
end

local function mergedPickups(scope, action, ledger)
    local pending = ledger.merging[action]
    ledger.merging[action] = nil
    if not pending or not borrowingLive(scope) then return end
    local groups, members = returnGroups(action, true), {}
    for _, group in ipairs(groups or {}) do
        for _, member in ipairs(group.members) do members[member.id] = member.fullType end
    end
    local mapped = ledger.executors[action]
    for _, entry in ipairs(pending) do
        local child, candidate = entry.action, entry.candidate
        -- The reviewed native merge removes and wipes the actual child. A
        -- matching item from an unrelated executor is not pickup provenance.
        if mapped and not queued(scope.queue, child) and wiped(child)
            and members[candidate.id] == candidate.fullType then mapped[candidate.id] = candidate end
    end
end

pollPickups = function(scope)
    local ledger = borrowing(scope)
    if not ledger or not borrowingLive(scope) then return end
    for _, handle in pairs(ledger.handles) do
        Settlement.returnState(handle)
        local proof = returnProof(handle)
        if proof and not proof.invalid then
            for _, member in ipairs(proof.members) do
                local candidate = member.borrowed
                if candidate and candidate.phase == "prepare" and not candidate.ambiguous and not candidate.withdrawn and member.completed then
                    local attempt = proof.attempts[member.attempt]
                    candidate.phase, candidate.attempt = "active", attempt.ordinal
                    if candidate.step then candidate.step.state = "earned" end
                    candidate.transaction = proof.client and attempt.transaction or 0
                    candidate.authority = attempt.authority
                end
            end
        end
    end
end

function Settlement.poll(scope) pollPickups(scope) end

-- Deliberately keeping a borrowed item cancels one pending native return, not
-- the body that still uses it. A sealed, revalidated capability retires only the
-- exact earned loan; its historical ID still fences enqueue-only return hints.
local returnWaiverMarker = {}
-- Waiver-only Host replica resolution. These captured private facts are never
-- passed to execution admission or accepted from a caller's item DTO.
local function waiverUnchanged(view, phase, item)
    local action, record, candidate, scope = view.action, view.record, view.candidate, view.scope
    local queue, step = record.queue, view.step
    if ISTimedActionQueue.queues[record.character] ~= queue or queue.character ~= record.character
        or queue.queue ~= view.list or queue.current ~= view.current or queue.queue[1] ~= view.current
        or view.current.character ~= record.character or view.current.action ~= view.native
        or (queue.toolkitOperationGeneration or 0) ~= view.generation or record.generation ~= view.generation
        or queue.toolkitCancel or queue.toolkitGroupCancel or record.settlement or record.token ~= view.token
        or view.token.toolkitCancelled or action.toolkitQueueOperation ~= view.token or action.character ~= record.character
        or record.actions[action] ~= step or action.action or action.started or step.started
        or step.state ~= "pending" or step.phase ~= view.stepPhase or step.required or step.returning or action.toolkitQueueReturn == cleanupMarker
        or action.Type ~= "ISInventoryTransferAction" or action.allowMissingItems ~= view.allowMissing or action.item ~= item
        or action.srcContainer ~= view.source or action.destContainer ~= view.destination
        or action.forceCancel ~= view.forceCancel or action.onCompleteFunc ~= view.onComplete
        or Toolkit.ActionQueuePolicy ~= view.policy or view.policy.matchesNative ~= view.matchesNative
        or not deferred(scope) or scope.phase == "retired" or scope.queue ~= queue or scope.character ~= record.character
        or scope.generation ~= view.generation or candidate.owner ~= view.token or candidate.phase ~= phase
        or candidate.id ~= view.id or candidate.fullType ~= view.fullType or candidate.sourceOwner ~= view.owner
        or view.owner and (view.owner.id ~= view.ownerId or view.owner.fullType ~= view.ownerType) or candidate.ambiguous
        or candidate.step ~= view.pickupStep or candidate.step.state ~= "earned"
        or candidate.returning or candidate.plannedReturn or candidate.source ~= view.destination
        or candidate.destination ~= view.source then return false end
    -- The last native inventory getter may reenter after the source guard.
    -- Compare the original singleton group without executing that guard again.
    if action.queueList ~= view.groups then return false end
    if view.groups ~= nil then
        if type(view.groups) ~= "table" or getmetatable(view.groups) ~= view.groupsMeta
            or rawget(view.groups, 1) ~= view.group then return false end
        for key in pairs(view.groups) do if key ~= 1 then return false end end
    end
    if view.group ~= nil then
        if type(view.group) ~= "table" or getmetatable(view.group) ~= view.groupMeta
            or rawget(view.group, "items") ~= view.items or type(view.items) ~= "table"
            or getmetatable(view.items) ~= view.itemsMeta or rawget(view.items, 1) ~= view.member then return false end
        for key in pairs(view.items) do if key ~= 1 then return false end end
    end
    local visits = 0
    for _, previous in ipairs(step.prerequisites or {}) do
        visits = visits + 1
        if visits > MAX_EXECUTION_BORROWING_WORK or previous.state == "earned" then return false end
    end
    local found = false
    for _, binding in ipairs(record.borrowings) do
        visits = visits + 1
        if visits > MAX_EXECUTION_BORROWING_WORK then return false end
        local other = binding.candidate
        if other.id == view.id and other.fullType == view.fullType
            and other.phase ~= "completed" and other.phase ~= "waived" then
            if phase == "active" and other == candidate and binding.scope == scope and not found then found = true
            else return false end
        elseif other == candidate and binding.scope == scope and phase == "waived" then found = true end
    end
    if not scope.tasks[view.token] then return false end
    for token, task in pairs(scope.tasks) do
        visits = visits + 1
        if visits > MAX_EXECUTION_BORROWING_WORK then return false end
        local pickup = task.pickups[view.id]
        if pickup and (pickup.ambiguous or pickup.fullType ~= view.fullType
            or pickup.container ~= view.destination or token ~= view.token)
            or token ~= view.token and claimedInput(scope, task, view.id) then return false end
    end
    return found and queued(queue, action)
end
local function waiverCarried(view, observed)
    local inventory, requested = view.source, view.requested
    if view.record.character:getInventory() ~= inventory or not sameMember(requested, view) then return end
    local item = observed or inventory:getItemById(view.id)
    if not instanceof(item, "InventoryItem") or not sameMember(item, view)
        or item ~= requested and not view.client or item:getContainer() ~= inventory or item:getIsCraftingConsumed() then return end
    local duplicate = view.destination:getItemById(view.id)
    if duplicate ~= nil or inventory:getItemById(view.id) ~= item then return end
    return item
end
local function returnWaiverCandidate(action, guard, allowCurrent, budget, allowReplica)
    local record = action and operation(action.character, action.toolkitQueueOperation)
    local queue, token = record and record.queue, action and action.toolkitQueueOperation
    local step = record and record.actions[action]
    local policy = Toolkit.ActionQueuePolicy
    if not record or not step or record.settlement or token.toolkitCancelled
        or queue.toolkitCancel or queue.toolkitGroupCancel or not queue.current or queue.queue[1] ~= queue.current
        or queue.current.character ~= record.character
        or (not allowCurrent and (action == queue.current or action == queue.queue[1]))
        or action.action or action.started or step.started or step.state ~= "pending" or step.required
        or Settlement.isCleanup(action) or requiredCleanup(action) or step.returning
        or action.Type ~= "ISInventoryTransferAction" or not action.allowMissingItems
        or not policy or type(policy.matchesNative) ~= "function"
        or type(guard) ~= "function"
        or getSpecificPlayer(record.character:getPlayerNum()) ~= record.character then return nil, "operation" end
    local inventory = record.character:getInventory()
    local item = action.item
    if not instanceof(item, "InventoryItem") or action.srcContainer ~= inventory or action.destContainer == inventory then
        return nil, "item_identity"
    end
    local found, foundScope
    for _, binding in ipairs(record.borrowings) do
        if not takeExecutionWork(budget) then return nil, "work_limit" end
        local candidate, scope = binding.candidate, binding.scope
        if sameMember(item, candidate) then
            -- Even another unresolved episode for this ID prevents choosing by
            -- iteration order. A completed old loan has no outstanding claim.
            if candidate.phase ~= "completed" and candidate.phase ~= "waived" then
                if found or candidate.owner ~= token or not borrowingLive(scope)
                    or candidate.phase ~= "active" or candidate.ambiguous or not candidate.step
                    or candidate.step.state ~= "earned" or candidate.returning or candidate.plannedReturn
                    or sharedBorrowing(scope, candidate, budget) or candidate.source ~= action.destContainer
                    or candidate.destination ~= inventory then return nil, "borrowing_state" end
                found, foundScope = candidate, scope
            end
        end
    end
    if not found then return nil, "borrowing_missing" end
    -- The ordinary exact-reference path keeps its original native proof and
    -- single root lookup. Only an actual Host replacement pays for a view.
    local client = allowReplica and isClient()
    local current, list, native = queue.current, queue.queue, queue.current.action
    local nativeChecker = policy.matchesNative
    if client then
        local ok, valid = pcall(nativeChecker, action)
        if not ok or valid ~= true then return nil, "operation" end
    elseif not nativeChecker(action) then return nil, "operation" end
    local location = item:getContainer()
    if location ~= inventory and not client then return nil, "item_identity" end
    local carried, view = inventory:getItemById(item:getID()), nil
    if carried == item then
        if location ~= inventory or item:getIsCraftingConsumed() then return nil, "item_identity" end
    else
        if not client or not carried then return nil, "item_identity" end
        if #queue.queue > MAX_EXECUTION_MEMBERS then return nil, "unsupported_queue_size" end
        budget = budget or {remaining = MAX_EXECUTION_BORROWING_WORK}
        local groups = action.queueList
        local group = type(groups) == "table" and rawget(groups, 1) or nil
        local items = type(group) == "table" and rawget(group, "items") or nil
        view = {action = action, record = record, step = step, candidate = found, scope = foundScope,
            list = list, current = current, native = native,
            generation = record.generation, token = token, source = inventory, destination = found.source,
            policy = policy, matchesNative = nativeChecker, id = found.id, fullType = found.fullType,
            pickupStep = found.step, stepPhase = step.phase, requested = item, client = true,
            forceCancel = action.forceCancel, onComplete = action.onCompleteFunc, allowMissing = action.allowMissingItems,
            groups = groups, groupsMeta = type(groups) == "table" and getmetatable(groups) or nil,
            group = group, groupMeta = type(group) == "table" and getmetatable(group) or nil,
            items = items, itemsMeta = type(items) == "table" and getmetatable(items) or nil,
            member = type(items) == "table" and rawget(items, 1) or nil,
            owner = found.sourceOwner, ownerId = found.sourceOwner and found.sourceOwner.id,
            ownerType = found.sourceOwner and found.sourceOwner.fullType}
        local ok, present = pcall(waiverCarried, view, carried)
        if not ok or present ~= carried then return nil, "item_identity" end
    end
    if not queued(queue, action) then return nil, "operation" end
    local ok, valid = pcall(guard, action, {id = found.id, fullType = found.fullType})
    if not ok or valid ~= true then return nil, "native_guard" end
    if view then
        -- Native/source guards may reenter. Finish callback-bearing liveness and
        -- ownership checks before the last physical lookup, then check bindings.
        if not operationLive(record) or not borrowingLive(foundScope) or sharedBorrowing(foundScope, found, budget)
            or getSpecificPlayer(record.character:getPlayerNum()) ~= record.character
            or isClient() ~= view.client or not waiverUnchanged(view, "active", item) then return nil, "operation" end
        local present
        ok, present = pcall(waiverCarried, view)
        if not ok or present ~= carried or not waiverUnchanged(view, "active", item) then return nil, "item_identity" end
    end
    return found, foundScope, record, carried or item, view
end

function Settlement.canWaivePendingReturn(action, guard)
    local candidate, detail = returnWaiverCandidate(action, guard, false, nil, true)
    return candidate ~= nil, not candidate and detail or nil
end

function Settlement.pendingReturnWaiver(action, guard)
    local candidate, scope, record, carried, view = returnWaiverCandidate(action, guard, false, nil, true)
    if not candidate then return end
    local handle = {}
    local proof = {action = action, candidate = candidate, scope = scope, record = record, guard = guard,
        item = action.item, carried = carried, view = view, source = action.srcContainer, destination = action.destContainer}
    handle[returnWaiverMarker] = function(value) if value == handle then return proof end end
    return handle
end

-- Only the synchronous commit recipient can consume this private, one-use
-- receipt. A historical waiver cannot re-arm a later P4 restoration session.
function Settlement.returnRetention(handle, action)
    local seal = type(handle) == "table" and rawget(handle, returnWaiverMarker)
    local proof = type(seal) == "function" and seal(handle)
    if not proof or not proof.publishing or proof.retentionRead or not proof.used
        or proof.action ~= action or proof.candidate.phase ~= "waived"
        or not operationLive(proof.record) then return end
    local character, candidate = proof.record.character, proof.candidate
    local inventory, item = character:getInventory(), nil
    if proof.view then
        if not borrowingLive(proof.scope)
            or sharedBorrowing(proof.scope, candidate, {remaining = MAX_EXECUTION_BORROWING_WORK})
            or getSpecificPlayer(character:getPlayerNum()) ~= character or proof.source ~= inventory then return end
        local ok
        ok, item = pcall(waiverCarried, proof.view)
        if not ok or item ~= proof.carried or not waiverUnchanged(proof.view, "waived", proof.item) then return end
    else
        -- Failed-return footer receipts and ordinary exact-reference waivers
        -- retain their original strict proof, including closed producer scopes.
        item = inventory:getItemById(candidate.id)
        if getSpecificPlayer(character:getPlayerNum()) ~= character or item ~= proof.item
            or not sameMember(item, candidate) or item:getContainer() ~= inventory
            or proof.source ~= inventory or action.srcContainer ~= proof.source
            or action.destContainer ~= proof.destination or action.item ~= item then return end
    end
    proof.retentionRead = true
    local owner = candidate.sourceOwner
    return {character = character, queue = proof.record.queue, generation = proof.record.generation,
        item = item, requestedItem = proof.view and proof.item ~= item and proof.item or nil,
        source = inventory, destination = proof.destination,
        owner = owner and {id = owner.id, fullType = owner.fullType} or nil}
end

-- The caller commits immediately before its reviewed empty native forceCancel
-- and removal. Re-querying after reset, start, identity changes or another stop
-- cannot turn the old capability into a cleanup exemption.
function Settlement.waivePendingReturn(handle, action, guard)
    local seal = type(handle) == "table" and rawget(handle, returnWaiverMarker)
    local proof = type(seal) == "function" and seal(handle)
    if not proof or proof.used or proof.action ~= action or proof.guard ~= guard
        or action.item ~= proof.item or action.srcContainer ~= proof.source
        or action.destContainer ~= proof.destination then return false end
    local candidate, scope, record, carried = returnWaiverCandidate(action, guard, false, nil, true)
    if candidate ~= proof.candidate or scope ~= proof.scope or record ~= proof.record or carried ~= proof.carried
        or proof.view and not waiverUnchanged(proof.view, "active", proof.item) then return false end
    -- Keep publication sees the unchanged native item/group. Its private DTO
    -- alone describes the live Host member; no temporary binding is exposed.
    proof.used, candidate.phase = true, "waived"
    local function rollback()
        if candidate.phase == "waived" then candidate.phase = "active" end
        proof.used, proof.retentionRead = false, nil
        return false
    end
    local intent = Toolkit.ActionQueueTidyIntent
    if intent and type(intent.keepReturn) == "function" then
        proof.publishing = true
        local ok, kept = pcall(intent.keepReturn, action, handle)
        proof.publishing = false
        if not ok or kept ~= true then
            return rollback()
        end
    end
    -- Successful publication is the commit boundary. Bind only now, with no
    -- callback/getter afterward that could privately undo already-published Keep.
    if action.item == proof.item then action.item = carried end
    return true
end

-- Any reviewed native departure fences an unconfirmed borrowing episode,
-- even when the departure itself has no P4 cleanup record.
function Settlement.departure(scope, action)
    local ledger = borrowing(scope)
    if not ledger or not borrowingLive(scope) or action.srcContainer ~= scope.character:getInventory()
        or action.destContainer == action.srcContainer then return end
    pollPickups(scope)
    local groups = returnGroups(action)
    for _, group in ipairs(groups or {}) do
        for _, member in ipairs(group.members) do
            for _, candidate in ipairs(ledger.candidates) do
                if candidate.id == member.id and candidate.fullType == member.fullType and candidate.phase == "prepare" then
                    candidate.ambiguous = true
                end
            end
        end
    end
end

function Settlement.beginPickup(scope, action, guard)
    local ledger = borrowing(scope)
    local candidate = ledger and ledger.actions[action]
    if not candidate or not borrowingLive(scope) or type(guard) ~= "function" then return false end
    local handle = ledger.handles[action]
    if not handle then
        local owner, source, destination = candidate.owner, candidate.source, candidate.destination
        if action.toolkitQueueOperation ~= owner or action.srcContainer ~= source or action.destContainer ~= destination
            or not guard(action) then return false end
        handle = {token = owner}
        handle[obligationScope] = function(value) if value == handle then return scope, owner, "pickup" end end
        ledger.handles[action] = handle
    end
    return Settlement.beginReturn(action, handle, function(value)
        return value == action and action.toolkitQueueOperation == candidate.owner
            and action.srcContainer == candidate.source and action.destContainer == candidate.destination and guard(value)
    end)
end

function Settlement.pickupMatches(scope, action)
    local ledger = borrowing(scope)
    local handle = ledger and ledger.handles[action]
    return handle and borrowingLive(scope) and Settlement.returnMatches(action, handle) or false
end

-- The producer registry may close while an accepted native pickup is still
-- executing. Reuse only its already-bound observation handle, never a context
-- that could admit new work or a handle from another native episode.
function Settlement.admittedPickupScope(action)
    local queue = action and ISTimedActionQueue.queues[action.character]
    local state = queue and cancellation(queue)
    if not state or queue.current ~= action or queue.queue[1] ~= action then return end
    local found
    for scope in pairs(state.scopes) do
        local ledger = borrowing(scope)
        local proof = ledger and returnProof(ledger.handles[action])
        if proof and not proof.invalid and not proof.stopped and proof.direction == "pickup"
            and proof.action == action and proof.native == action.action and proof.queue == queue then
            if found then return end -- Ambiguous observers cannot select an owner.
            found = scope
        end
    end
    return found
end

function Settlement.refreshPickup(scope, action)
    local ledger = borrowing(scope)
    if ledger then mergedPickups(scope, action, ledger) end
    local handle = ledger and ledger.handles[action]
    return handle and Settlement.refreshReturn(action, handle) or false
end

function Settlement.finishPickup(scope, action, succeeded)
    local ledger = borrowing(scope)
    local handle = ledger and ledger.handles[action]
    if not handle then return false end
    local result = Settlement.finishReturn(handle, succeeded)
    pollPickups(scope)
    return result
end

bindOwnership = function(proof, member)
    local ledger, found = borrowing(proof.scope)
    for _, candidate in ipairs(ledger and ledger.candidates or {}) do
        if (candidate.returnItem or candidate).id == member.id and (candidate.returnItem or candidate).fullType == member.fullType and not candidate.ambiguous
            and candidate.phase == "active" and (not candidate.returning or candidate.returning == proof)
            and (candidate.source == proof.destination or candidate.returnDestination == proof.destination)
            and candidate.destination == proof.source then
            if found then return end
            found = candidate
        end
    end
    member.borrowed = found
    if found then
        found.returning = proof
        member.shared = sharedBorrowing(proof.scope, found)
    end
end

-- Value copies describe earned ownership, never a capability to edit or execute.
function Settlement.returnOwnership(obligation)
    local proof = returnProof(obligation)
    if not proof or proof.direction == "pickup" then return end
    Settlement.returnState(obligation)
    local result = {}
    for _, member in ipairs(proof.members) do
        local candidate = member.borrowed
        local bound = candidate and not candidate.ambiguous and (member.completed or borrowingLive(proof.scope))
        local value = {id = member.id, fullType = member.fullType, state = "unbound", shared = true}
        if bound then
            value.owner, value.state = candidate.owner, member.completed and "completed" or "active"
            value.shared = member.shared or not member.completed
                and sharedBorrowing(proof.scope, candidate)
            value.pickupAttempt, value.pickupTransaction, value.pickupAuthority = candidate.attempt, candidate.transaction, candidate.authority
        end
        result[#result + 1] = value
    end
    return result
end

function Settlement.required(obligation)
    return type(obligation) == "table" and obligation.marker == obligationMarker and obligation.required == true
end

function Settlement.close(scope)
    if deferred(scope) then scope.phase = "retired" end
end

-- Preparation observation shares the native boundary and transfer merge observer;
-- it does not replace a native callback or grant permission to interrupt it.
local preparationObserver, optionalReturnSettled,optionalCompletionState
local function preparationStep(action)
    local record = action and operation(action.character, action.toolkitQueueOperation)
    local step = record and record.actions[action]
    return step and step.preparation and step or nil
end
local function preparationGuard(action)
    local step = preparationStep(action)
    if not step or step.preparation.failed then return false end
    local ok, valid = pcall(step.preparation.guard, action)
    if not ok or valid ~= true then step.preparation.failed = true; return false end
    return true
end
-- Publish from the existing completion poll. Row draws must not poll receipts,
-- trigger an effect observer, or depend on the lifetime of a Keep notice.
local function showHandStatus(step, status)
    local frame = step.preparation.nativeFailure
    if not frame or not frame.client or (frame.kind ~= "ISEquipWeaponAction" and frame.kind ~= "ISUnequipAction") then return end
    local action = step.action
    if not status then
        action[handStatusMarker] = nil
    else
        local view = frame.handStatus
        if not view then
            view = {action=action, queue=frame.queue, list=frame.list, token=frame.token,
                generation=frame.generation, native=frame.native}
            frame.handStatus = view
        end
        rawset(view, "status", status)
        action[handStatusMarker] = view
    end
end

function Settlement.waitingForHandAuthority(queue, action)
    if type(action) ~= "table" then return false end
    local view = rawget(action, handStatusMarker)
    if not view or type(view) ~= "table" or getmetatable(view) ~= nil or not queue
        or view.action ~= action or view.queue ~= queue or queue.current ~= action or queue.queue ~= view.list
        or view.list[1] ~= action or queue.character ~= action.character or ISTimedActionQueue.queues[action.character] ~= queue
        or action.action ~= view.native or action.toolkitQueueOperation ~= view.token
        or (queue.toolkitOperationGeneration or 0) ~= view.generation then return false end
    return view.status == "waiting" or view.status == "unknown", view.status
end

local function preparationState(step)
    local watch = step.preparation
    if step.state == "earned" or step.failureDisposition then return "ready" end
    if watch.failed then return "failed" end
    if not watch.started or watch.empty then return "ready" end
    if not preparationGuard(step.action) then return "failed" end
    if not watch.finished then return "waiting" end
    if watch.scope then
        pollPickups(watch.scope)
        if step.state == "earned" then return "ready" end
        local candidate = step.borrowing and step.borrowing.candidate
        local member, proof = candidate and candidate.member, candidate and candidate.proof
        if not member or not member.attempt or not proof or proof.invalid then return "failed" end
        local state = observeAttempt(proof, proof.attempts[member.attempt])
        return state == "waiting" and "waiting" or state == "rejected" and "ready" or "failed"
    end
    if not step.receipt then return "failed" end
    local ok, observed = pcall(watch.observed, step.action, watch.before)
    if not ok then watch.failed = true; return "failed" end
    local state = Settlement.effectState(step.receipt, observed == true)
    if watch.nativeFailure and watch.nativeFailure.client then
        local proof = effectProof(step.receipt)
        showHandStatus(step, state == "waiting" and proof and proof.authorityState ~= "completed" and "waiting" or nil)
    end
    if state == "completed" then
        return Settlement.earn(step.handle, step.receipt, observed == true) and "ready" or "failed"
    end
    return state == "waiting" and "waiting" or (state == "rejected" or state == "canceled") and "ready" or "failed"
end

local plannedReturnObserver
function Settlement.observePlannedReturns()
    local transfers = Toolkit.ActionQueueTransfers
    if plannedReturnObserver then
        return transfers == plannedReturnObserver.transfers and transfers.observeTransfers == plannedReturnObserver.observe
            and plannedReturnObserver.valid
    end
    if not transfers or type(transfers.observeTransfers) ~= "function" then return false end
    local function guard(action)
        local policy = Toolkit.ActionQueuePolicy
        return getmetatable(action) == ISInventoryTransferAction and policy and policy.matchesNative(action)
            and (policy.isOrdinaryTransfer(action) or Settlement.isCleanupPickup(action))
    end
    local previous = ISInventoryTransferAction and ISInventoryTransferAction.checkQueueList
    local onMerged=function(action) Settlement.refreshPlannedReturn(action) end
    local canObserve=function(action) return Settlement.plannedReturnMatches(action) end
    local events={
        begin = function(action) return guard(action) and Settlement.beginPlannedReturn(action, guard) end,
        finish = function(action, succeeded) return Settlement.finishPlannedReturn(action, succeeded) end,
    }
    transfers.observeTransfers(onMerged,canObserve,events,Settlement.transferListenerBinding)
    local replacement = ISInventoryTransferAction and ISInventoryTransferAction.checkQueueList
    local valid, policy = previous == replacement, Toolkit.ActionQueuePolicy
    if not valid and policy and type(policy.adoptTransferQueueObserver) == "function" then
        valid = policy.adoptTransferQueueObserver(previous, replacement) == true
    end
    plannedReturnObserver = {transfers = transfers, observe = transfers.observeTransfers, valid = valid,
        callback=onMerged,canObserve=canObserve,events=events}
    return valid
end

function Settlement.preparationAvailable()
    local lifecycle, transfers = Toolkit.ActionQueueLifecycle, Toolkit.ActionQueueTransfers
    if preparationObserver then
        return preparationObserver.valid and lifecycle == preparationObserver.lifecycle and lifecycle.registerObserver == preparationObserver.register
            and transfers == preparationObserver.transfers and transfers.observeTransfers == preparationObserver.observe
    end
    if not lifecycle or type(lifecycle.registerObserver) ~= "function"
        or not transfers or type(transfers.observeTransfers) ~= "function" then return false end
    if not Settlement.observePlannedReturns() then return false end
    local observer = {
        settled = function(action)
            if optionalReturnSettled then optionalReturnSettled(action) end
        end,
        started = function(action)
            local step = preparationStep(action)
            if not step then return end
            local watch = step.preparation
            if watch.started then watch.failed = true; return end
            watch.started = true
            if not preparationGuard(action) then return end
            local ok, before = pcall(watch.capture, action)
            if not ok or before ~= nil and type(before) ~= "table"
                or before == nil and watch.requireEffect then watch.failed = true; return end
            watch.before, watch.empty = before, before == nil
        end,
        begin = function(action, phase)
            local step = preparationStep(action)
            if not step or step.preparation.scope or phase ~= "perform" then return false end
            local watch = step.preparation
            if watch.nativeFailure then observeCleanupReceipt(step) end
            if watch.empty then return false end
            if not watch.started or not preparationGuard(action) or watch.begun
                or isClient() and (action.toolkitNativeTransaction == nil or action.toolkitNativeKind == nil) then
                watch.failed = true; return false
            end
            watch.begun = true
            return Settlement.bindEffect(step.handle, Settlement.captureEffect(action))
        end,
        finish = function(action, phase, succeeded)
            local step = preparationStep(action)
            if not step or step.preparation.scope then return end
            local watch = step.preparation
            if not succeeded then watch.failed = true end
            if phase == (isClient() and "perform" or "complete") then
                watch.finished = true
                preparationState(step)
            end
        end,
    }
    if not lifecycle.registerObserver("settlement-preparation", observer) then return false end
    local previous = ISInventoryTransferAction and ISInventoryTransferAction.checkQueueList
    local onMerged=function(action)
        local step = preparationStep(action)
        if step and step.preparation.scope then Settlement.refreshPickup(step.preparation.scope, action) end
    end
    local canObserve=function(action)
        local step = preparationStep(action)
        return step and step.preparation.scope and preparationGuard(action) or false
    end
    local events={
        merging = function(action)
            local step = preparationStep(action)
            return step and step.preparation.scope and Settlement.beforePickupMerge(step.preparation.scope, action, preparationGuard) or false
        end,
        begin = function(action)
            local step = preparationStep(action)
            if not step or not step.preparation.scope then return false end
            local watch = step.preparation
            if not watch.started or watch.empty or not preparationGuard(action) then watch.failed = true; return false end
            return Settlement.beginPickup(watch.scope, action, preparationGuard)
        end,
        finish = function(action, succeeded)
            local step = preparationStep(action)
            if not step or not step.preparation.scope then return false end
            local watch = step.preparation
            if not succeeded then watch.failed = true end
            watch.finished = true
            local result = Settlement.finishPickup(watch.scope, action, succeeded)
            preparationState(step)
            return result
        end,
    }
    transfers.observeTransfers(onMerged,canObserve,events,Settlement.transferListenerBinding)
    local replacement = ISInventoryTransferAction and ISInventoryTransferAction.checkQueueList
    local valid = previous == replacement
    local policy = Toolkit.ActionQueuePolicy
    if not valid and policy and type(policy.adoptTransferQueueObserver) == "function" then
        valid = policy.adoptTransferQueueObserver(previous, replacement) == true
    end
    preparationObserver = {lifecycle = lifecycle, register = lifecycle.registerObserver,
        transfers = transfers, observe = transfers.observeTransfers, valid = valid,
        callback=onMerged,canObserve=canObserve,events=events}
    return valid
end

function Settlement.observePreparation(action, specification)
    if not Settlement.preparationAvailable() or type(specification) ~= "table"
        or type(specification.guard) ~= "function" or type(specification.capture) ~= "function"
        or type(specification.observed) ~= "function" then return end
    local step = stepProof(Settlement.track(action, "prepare"))
    if not step or step.started or step.preparation then return end
    step.preparation = {guard = specification.guard, capture = specification.capture, observed = specification.observed}
    if action.item then step.item = Cleanup.itemIdentity(action.item) end
    if action.Type == "ISInventoryTransferAction" then
        local record, binding = step.operation, step.borrowing
        local scope = binding and binding.scope
        if binding then
            -- P4 observes synchronous enqueue before the family adapter binds its
            -- preparation. Both observers must use that same native borrowing.
            local candidate, ledger = binding.candidate, borrowing(scope)
            if not borrowingLive(scope) or scope.character ~= record.character or scope.queue ~= record.queue
                or scope.generation ~= record.generation or not scope.tasks[record.token]
                or not candidate or candidate.step ~= step or candidate.owner ~= record.token
                or candidate.phase ~= "prepare" or candidate.ambiguous or not ledger
                or ledger.actions[action] ~= candidate or not ledger.executors[action]
                or ledger.executors[action][candidate.id] ~= candidate
                or candidate.source ~= action.srcContainer or candidate.destination ~= action.destContainer
                or candidate.destination ~= record.character:getInventory()
                or not sameMember(action.item, candidate) or action.item:getContainer() ~= candidate.source then
                step.preparation.failed = true; return
            end
        else
            record.preparationScope = record.preparationScope or Settlement.deferred(action.character, record.token)
            scope = record.preparationScope
            if record.restoration and (record.restoration.pickup == action or record.craftPickups and record.craftPickups[action]
                or record.restorationPreparations and record.restorationPreparations[action]) then
                borrowing(scope).restoration = record
            end
            Settlement.remember(scope, action, {knownInputs = true, items = {[action.item:getID()] = true}})
            if not Settlement.preparePickup(scope, action) then step.preparation.failed = true; return end
        end
        step.preparation.scope = scope
        step.preparation.canReturn = rawget(specification, "canReturn")
    end
    return step.handle
end

-- Ordinary pickups share endpoint checks and the native transfer observer.
-- Producers still verify their own callbacks and any restrictions on reuse.
function Settlement.observePickup(action, source, destination, guard, canReturn, bindingsLive)
    if not action or not source or not destination or type(guard) ~= "function" then return end
    local function bound(row)
        return row == action and row.Type == "ISInventoryTransferAction"
            and row.srcContainer == source and row.destContainer == destination
    end
    if bindingsLive and bindingsLive() ~= true or not bound(action) then return end
    local policy = Toolkit.ActionQueuePolicy
    local ordinary = policy and policy.isOrdinaryTransfer
    if type(ordinary) ~= "function" then return end
    return Settlement.observePreparation(action, {
        guard = function(row)
            -- Container checks can reenter and change a producer binding
            -- even when both endpoints still point at the same containers.
            if not bound(row) then return false end
            -- A failed guard normally rejects observation. Its optional
            -- second result seals a group to withdraw after physical success.
            local valid, withdraw = guard(row)
            if valid ~= true then
                -- Only this producer can request physical observation without
                -- a loan. Do not retain per-action closures in SourceProof.
                if type(withdraw) ~= "function" or type(getFilenameOfClosure) ~= "function" then return false end
                local step = preparationStep(row)
                local watch = step and step.preparation
                if not watch or not watch.started or not step.borrowing then return false end
                if not watch.withdraw then
                    local path = getFilenameOfClosure(guard)
                    if row.action or type(path) ~= "string" or path:match("([^/\\]+)$") ~= "ActionQueueToolPickups.lua"
                        or getFilenameOfClosure(withdraw) ~= path then return false end
                    watch.withdraw = withdraw
                    step.borrowing.candidate.withdrawn = true
                elseif watch.withdraw ~= withdraw then return false end
            end
            return Toolkit.ActionQueuePolicy == policy and policy.isOrdinaryTransfer == ordinary
                and ordinary(row) and (not bindingsLive or bindingsLive() == true) and bound(row)
        end,
        capture = function() return {source=source} end,
        -- Only a verified transfer attempt can earn this pickup.
        observed = function() return false end,
        canReturn = canReturn,
    })
end

-- Only privately enrolled effects may veto native allocation. Dependency
-- enrollment also owns loan failure accounting, which a standalone effect lacks.
function Cleanup.enableAdmission(step)
    local action = step.action
    if rawget(action, cleanupAdmissionMarker) then return end
    local capsule = {}
    capsule[cleanupAdmissionMarker] = function(challenge)
        if challenge == cleanupAdmissionMarker then return step end
    end
    action[cleanupAdmissionMarker] = capsule
    Cleanup.admissionIssued = true
end

-- Only these producers bind independent equipment restorations. Their
-- guards close over the selected item, hands or clothing slot. Do not retain
-- their transient closures in the source cache.
function Cleanup.equipmentGuards(kind, bound, admit)
    local from = executionProof.closure
    local wear = kind == "ISWearClothing"
    if not wear and kind ~= "ISEquipWeaponAction" and kind ~= "ISUnequipAction" then return false end
    if from(bound, "ActionQueueWorldScrap.lua", "transient") then
        if not wear and from(admit, "ActionQueueToolGrips.lua", "transient") then return true end
        return (wear or kind == "ISUnequipAction") and from(admit, "ActionQueueToolWear.lua", "transient")
    end
    if wear then return false end
    if from(bound, "ActionQueueFishingRestoration.lua", "transient") then
        return from(admit, "ActionQueueFishingRestoration.lua", "transient")
    end
    return from(bound, "ActionQueueRazorRestoration.lua", "transient")
        and from(admit, "ActionQueueRazorRestoration.lua", "transient")
end

-- Required cleanup uses the same native observation/ACK gate as preparation,
-- but must retain its existing private cleanup role and earned prerequisites.
-- Calling observePreparation here would retag a pending cleanup as preparation.
-- Bind children after their actual cleanup expansion: cancellation moves
-- retained work to a fresh operation and must not revive an old effect handle.
-- Observation alone grants no admission or stop authority. An expanding
-- producer can enroll an inherited equipment action for a final check.
-- Only return dependencies can opt into native failure isolation.
function Settlement.observeCleanupEffect(action, specification, parent)
    if type(action) ~= "table" or type(specification) ~= "table" or getmetatable(specification) ~= nil
        or type(specification.guard) ~= "function" or type(specification.capture) ~= "function"
        or type(specification.observed) ~= "function"
        or specification.sourceGuard ~= nil and type(specification.sourceGuard) ~= "function"
        or specification.admit ~= nil and type(specification.admit) ~= "function" then return end
    local guard, capture, observed, sourceGuard, admit = specification.guard, specification.capture, specification.observed, specification.sourceGuard, specification.admit
    local record = operation(action.character, action.toolkitQueueOperation)
    local step = record and record.actions[action]
    local function pendingCleanup()
        return record and operation(action.character, action.toolkitQueueOperation) == record
            and record.actions[action] == step and step.phase == "cleanup" and step.kind == action.Type and not step.started
            and not step.preparation and not step.borrowing and not step.returning
            and action.action == nil and not action.started and action.Type ~= "ISInventoryTransferAction"
    end
    local owner
    if parent then
        if type(parent) ~= "table" or not step or not step.required or not pendingCleanup()
            or guard ~= sourceGuard or not admit then return end
        owner = Cleanup.parent(action, parent)
        if not owner or step.operation ~= owner.operation or step.prerequisites ~= owner.prerequisites
            or not Cleanup.equipmentGuards(step.kind, sourceGuard, admit) then return end
    end
    if not step or not pendingCleanup() or not requiredCleanup(action, false)
        or not Settlement.preparationAvailable() or not pendingCleanup()
        or not requiredCleanup(action, false) or not pendingCleanup() or getmetatable(specification) ~= nil
        or specification.guard ~= guard or specification.capture ~= capture or specification.observed ~= observed
        or specification.sourceGuard ~= sourceGuard or specification.admit ~= admit then return end
    if owner and not Cleanup.attached(owner, action) then return end
    step.preparation = {guard = guard, capture = capture, observed = observed, sourceGuard = sourceGuard, admit = admit, requireEffect = true}
    if owner then
        step.preparation.equipmentAdmission = true
        Cleanup.enableAdmission(step)
    end
    return step.handle
end

-- Source-reviewed native producers can keep body claims in the same private
-- preparation scope. Inspect only enrolled operations, not arbitrary enqueues.
function Settlement.rememberPreparation(action, inspector)
    local record = action and operation(action.character, action.toolkitQueueOperation)
    local scope = record and record.preparationScope
    if not scope or not borrowingLive(scope) or type(inspector) ~= "function"
        or not executionProof or not executionProof.closure(inspector, "ActionQueueDefinitions.lua") then return false end
    local contract = inspector(action)
    if record.preparationScope ~= scope or action.character ~= record.character
        or action.toolkitQueueOperation ~= record.token or not operationLive(record) then return false end
    return Settlement.remember(scope, action, contract)
end

-- Do not release an independent tail while a preparation result can still
-- arrive. Pending unstarted work has no receipt; a rejected attempt is isolated.
-- A lost/expired authority is a failure, never an invitation to guess or retry.
function Settlement.cancellationState(queue, action)
    local request = queue and queue.toolkitGroupCancel
    if not request or request.action ~= action then return "ready" end
    local record = operation(action.character, request.token)
    if not record then return "ready" end
    for _, step in ipairs(record.steps) do
        if step.preparation then
            local state = preparationState(step)
            if state ~= "ready" then return state end
        end
        if not step.preparation and step.phase == "prepare" and step.state ~= "earned" and step.receipt then
            local state = Settlement.effectState(step.receipt, false)
            if state == "waiting" then return "waiting" end
            if state ~= "canceled" and state ~= "rejected" then return "failed" end
        end
    end
    for _, binding in ipairs(record.borrowings) do
        local scope, candidate = binding.scope, binding.candidate
        pollPickups(scope)
        local member, proof = candidate.member, candidate.proof
        if candidate.phase == "prepare" and member and member.attempt and proof then
            if not borrowingLive(scope) or proof.invalid then return "failed" end
            local state = observeAttempt(proof, proof.attempts[member.attempt])
            if state == "waiting" then return "waiting" end
            if state ~= "rejected" then return "failed" end
        end
    end
    return "ready"
end

local function plannedReturn(action)
    local record = action and operation(action.character, action.toolkitQueueOperation)
    local step = record and record.actions[action]
    return step and step.returning
end

-- A shelf that moved before pickup invalidates the generator operation.
-- Wait for the same native transfer to finish. A physical acquisition alone
-- never establishes an attempt, a borrowing or permission to replay work.
function Cleanup.withdrawFuel(queue, step)
    local record, watch, binding = step.operation, step.preparation, step.borrowing
    local action, token = step.action, record.token
    local candidate = binding and binding.candidate
    local proof = candidate and candidate.proof
    if watch.failed or not watch.finished or not proof or proof.action ~= action or proof.stopped
        or proof.direction ~= "pickup" or proof.token ~= token or proof.scope ~= binding.scope
        or not candidate.withdrawn or candidate.ambiguous or candidate.phase ~= "prepare"
        or #proof.members ~= 1 or proof.members[1] ~= candidate.member or #proof.attempts ~= 1
        or #record.borrowings ~= 1 or record.settlement or record.queue ~= queue or cancellations[queue]
        or not operationLive(record) or not Toolkit.Settings.actionQueue() then return "failed" end
    local state = Settlement.returnState(proof.obligation)
    if state == "waiting" then return state end
    if state ~= "completed" or not candidate.member.completed
        or action.character:getCharacterActions():contains(proof.native) then return "failed" end
    local policy = Toolkit.ActionQueuePolicy
    local check = policy.displacedFuelCancel
    if not executionProof.closure(check, "ActionQueuePolicy.lua") or watch.withdraw() ~= true then return "failed" end
    local cancel, snapshot = check(queue, action)
    if not cancel or not operationLive(record) or watch.withdraw() ~= true or not policy.editUnchanged(queue, snapshot)
        or policy ~= Toolkit.ActionQueuePolicy or policy.displacedFuelCancel ~= check or cancel ~= ISBaseTimedAction.forceCancel then
        return "failed"
    end
    local list = queue.queue
    if record.settlement or queue.current ~= action or list[1] ~= action or action.action ~= proof.native
        or action.toolkitQueueOperation ~= token or token.toolkitCancelled then return "failed" end
    for i = 2, 4 do
        local row = list[i]
        local pending = record.actions[row]
        if not pending or pending.started or pending.state ~= "pending" or pending.receipt
            or row.action or row.started or row.toolkitQueueOperation ~= token or row.forceCancel ~= cancel then return "failed" end
    end
    -- Drop the verified unstarted group before the normal native advance.
    -- No queue reset, new pickup, or substitute tail actions.
    candidate.phase, record.settlement = "waived", true
    for i = 4, 2, -1 do cancel(table.remove(list, i)) end
    return "ready"
end

function Settlement.completionState(queue, action)
    if optionalCompletionState then
        local state=optionalCompletionState(queue,action)
        if state~="ready" then return state end
    end
    local step = preparationStep(action)
    if step and step.preparation.withdraw then
        if step.preparation.resolving then return "waiting" end
        step.preparation.resolving = true
        local ok, state = pcall(Cleanup.withdrawFuel, queue, step)
        step.preparation.resolving = nil
        return ok and state or "failed"
    end
    if step then
        local state = preparationState(step)
        if state == "failed" then
            local isolated = Settlement.cleanupFailureState(queue, action, action.action, "observation")
            if isolated == "ready" then state = "ready"
            elseif isolated == "waiting" or isolated == "debt_unavailable" then state = "waiting" end
        end
        if state ~= "ready" then return state end
    end
    local planned = plannedReturn(action)
    if planned then
        if planned.failure then return Settlement.cancellationState(queue, action) end
        local state = Settlement.returnState(planned.obligation)
        if state == "waiting" then return "waiting" end
        if state ~= "completed" and state ~= "rejected" then return "failed" end
        if state == "completed" then
            local record = operation(action.character, action.toolkitQueueOperation)
            record.actions[action].state = "earned"
        end
    end
    return Settlement.cancellationState(queue, action)
end

function Settlement.plannedReturnMatches(action)
    local planned = plannedReturn(action)
    return planned and Settlement.returnMatches(action, planned.obligation) or false
end

function Settlement.beginPlannedReturn(action, guard)
    local planned = plannedReturn(action)
    if not planned or type(guard) ~= "function" then return false end
    planned.guard = planned.guard or function(value)
        if value ~= action or plannedReturn(value) ~= planned or not guard(value) then return false end
        if planned.item and (not sameMember(value.item, planned.item) or value.srcContainer ~= planned.source
            or value.destContainer ~= planned.destination) then return false end
        if planned.owner then
            local holder = value.character:getInventory():getItemById(planned.owner.id)
            if not sameMember(holder, planned.owner) or type(holder.getInventory) ~= "function"
                or holder:getInventory() ~= value.destContainer
                or not Toolkit.ActionQueuePolicy.isCarriedContainer(value.destContainer, value.character) then return false end
        end
        return true
    end
    return Settlement.beginReturn(action, planned.obligation, planned.guard)
end

function Settlement.refreshPlannedReturn(action)
    local planned = plannedReturn(action)
    return planned and Settlement.refreshReturn(action, planned.obligation) or false
end

function Settlement.finishPlannedReturn(action, succeeded)
    local planned = plannedReturn(action)
    local result = planned and Settlement.finishReturn(planned.obligation, succeeded) or false
    local proof = planned and returnProof(planned.obligation)
    if requestMethods and proof and proof.ended then requestMethods.clear(action) end
    return result
end

local function resolveReturn(queue, id, expected, containers, observation)
    local inventory, destination = queue.character:getInventory(), expected.destination
    local fullType = expected.fullType
    local borrowed = expected.borrowed
    local replacement = borrowed and borrowed.returnItem
    if replacement then
        if not (id == borrowed.id and fullType == borrowed.fullType
            or id == replacement.id and fullType == replacement.fullType) then return end
        id, fullType = replacement.id, replacement.fullType
    end
    local owner = expected.borrowed and expected.borrowed.sourceOwner
    if owner then
        local holder = inventory:getItemById(owner.id)
        -- Ground placement/Host pickup may replace the Java bag/container replica.
        -- Rebind only its captured exact owner, still carried by this actor.
        if not sameMember(holder, owner) or type(holder.getInventory) ~= "function" then return end
        destination = holder:getInventory()
        if observation then
            if not observation.carried or observation.carried(destination, queue.character) ~= true then return end
        elseif not Toolkit.ActionQueuePolicy.isCarriedContainer(destination, queue.character) then return end
    end
    local item = not expected.ambiguous and inventory:getItemById(id)
    if not destination or not item or item:getID() ~= id or item:getFullType() ~= fullType
        or item:getContainer() ~= inventory or item:getIsCraftingConsumed()
        or not destination:isExistYet() or not (observation and observation.endpoint(destination, queue.character)
            or not observation and (containers:contains(destination)
                or Toolkit.ActionQueuePolicy.isCarriedContainer(destination, queue.character))) then return end
    if observation then
        -- Fresh observation never grants construction or native admission. The
        -- opposite endpoint must not already hold the same physical identity.
        local duplicate = destination:getItemById(id)
        if duplicate ~= nil then return end
        if owner and (inventory:getItemById(owner.id) ~= observation.owner
            or observation.owner:getContainer() ~= inventory
            or observation.owner:getInventory() ~= destination) then return end
        if queue.character:getInventory() ~= inventory or inventory:getItemById(id) ~= item or item:getContainer() ~= inventory
            or item:getID() ~= id or item:getFullType() ~= fullType or item:getIsCraftingConsumed() then return end
        duplicate = destination:getItemById(id)
        if duplicate ~= nil then return end
        if owner and (observation.owner:getContainer() ~= inventory or observation.owner:getInventory() ~= destination) then return end
    end
    return item, inventory, destination
end
local function makeReturn(queue, id, expected, containers)
    local dependency = expected.borrowed and expected.borrowed.returnSuccess
    if dependency and returnSuccessState(dependency) ~= "earned" then return end
    local item, inventory, destination = resolveReturn(queue, id, expected, containers)
    if not item then return end
    -- Resolving a bag can reenter a menu. The pickup's veto can only retain
    -- an item in inventory, never authorize a transfer or a queue edit.
    if expected.canReturn then
        local ok, available = pcall(expected.canReturn)
        if not ok then return end
        if available ~= true then return nil, "pending_input" end
    end
    if dependency and (expected.borrowed.returnSuccess ~= dependency or returnSuccessState(dependency) ~= "earned") then return end
    local action = ISInventoryTransferUtil.newInventoryTransferAction(queue.character, item, inventory, destination)
    if action.Type ~= "ISInventoryTransferAction"
        and (isClient() or not Toolkit.ActionQueueCarts or not Toolkit.ActionQueueCarts.isTransfer(action)) then return end
    if action.Type == "ISInventoryTransferAction" then Toolkit.BulkActions.guardTransfer(action) end
    action:setAllowMissingItems(true)
    return action
end

-- Plans belong to exact live native episodes. The generated action also keeps
-- an opaque tombstone so retiring a map entry cannot make its replay unmanaged.
local optionalPlans, optionalBodies, optionalGenerated = {}, {}, {}
-- A revoked producer can leave a historical notice while admitted required
-- cleanup still owns the same earned loan. Only its exact authoritative return
-- outcome retires that notice; position, queue disappearance or another loan of
-- the same item cannot settle it.
completedReturnDebt = function(proof, member, candidate)
    local bucket = returnFailures[proof.character]
    if not bucket then return end
    for index = #bucket.entries, 1, -1 do
        local failure = bucket.entries[index]
        if failure.candidate == candidate and failure.scope == proof.scope and failure.queue == proof.queue
            and failure.source == proof.source and failure.destination == proof.destination
            and failure.itemId == member.id and failure.itemType == member.fullType then
            table.remove(bucket.entries, index)
            local plan = failure.plan
            if plan and plan.failure == failure then
                plan.failure, plan.state = nil, "retired"
                if optionalGenerated[failure.action] == plan then optionalGenerated[failure.action] = nil end
                if optionalBodies[plan.body] == plan then optionalBodies[plan.body] = nil end
                if optionalPlans[plan.pickup] == plan then optionalPlans[plan.pickup] = nil end
            end
            if failure.state == "blocked" and bucket.activeQueue == failure.queue
                and bucket.activeGeneration == failure.generation then
                bucket.activeCount = math.max(0, bucket.activeCount - 1)
            end
            bucket.count, bucket.revision = bucket.count - 1, bucket.revision + 1
        end
    end
end
local optionalMarker, optionalIssued = {}, false
local function optionalPlan(action)
    local plan = optionalGenerated[action]
    if plan then return plan end
    if not optionalIssued or type(action) ~= "table" then return end
    local seal = executionProof.own(action, optionalMarker)
    if seal == nil then return end
    if not executionProof.closure(seal, "ActionQueueSettlement.lua", "transient") then return false end
    local ok, value = pcall(seal, optionalMarker)
    if not ok or type(value) ~= "table" or value.action ~= action then return false end
    return value
end
local function optionalQueue(plan)
    local queue, record = plan.queue, plan.record
    return ISTimedActionQueue.queues[plan.actor] == queue and queue.character == plan.actor
        and queue.queue == plan.list and getmetatable(plan.list) == nil
        and record.queue == queue and record.character == plan.actor and record.token == plan.token
        and plan.scope == record.preparationScope and plan.scope.queue == queue
        and plan.scope.character == plan.actor and plan.scope.generation == plan.generation
        and (queue.toolkitOperationGeneration or 0) == plan.generation
        and not plan.token.toolkitCancelled and not queue.toolkitCancel and not queue.toolkitGroupCancel
        and record.actions[plan.pickup] == plan.step and plan.step.borrowing == plan.binding
        and plan.binding.scope == plan.scope and plan.binding.candidate == plan.candidate
        and plan.candidate.step == plan.step and plan.candidate.owner == plan.token
end
local function optionalGuard(plan, phase)
    plan.guardDetail=nil
    if not optionalQueue(plan) or not operationLive(plan.record) or not borrowingLive(plan.scope)
        or getSpecificPlayer(plan.actor:getPlayerNum()) ~= plan.actor then return false end
    local ok, valid, reason = pcall(plan.guard, plan.pickup, plan.body, phase)
    -- Never retain an intentional preference reason across revoked ownership,
    -- including actor/queue changes made by the producer callback itself.
    if not optionalQueue(plan) or not operationLive(plan.record) or not borrowingLive(plan.scope)
        or getSpecificPlayer(plan.actor:getPlayerNum()) ~= plan.actor or not optionalQueue(plan) then return false end
    plan.guardDetail = (not ok or valid ~= true) and (type(reason)=="string" and reason or "unknown") or nil
    return ok and valid == true
end
optionalRestorationActive = function(action, record)
    local plan = optionalPlan(action)
    if not plan or plan.record ~= record or plan.action ~= action
        or (plan.state ~= "constructing" and plan.state ~= "queued" and plan.state ~= "executing") then return false end
    local step,native=record.actions[action],action.action
    local executing=plan.state=="executing" and plan.queue.current==action and plan.list[1]==action
        and step and step.started==true and native and type(native.getTable)=='function'
        and type(native.isStarted)=='function' and native:getTable()==action and native:isStarted()
    return optionalGuard(plan,executing and "executing" or "independent")
end
-- Failure-sensitive suffix proof only: a later exact own pickup/body pair
-- consumes a different garment. Native live admission still owns both transfers;
-- a refused preceding return has no effect on this pair's inputs or wetness.
function Settlement.pendingWringReturnSuffix(queue, returned, index)
    if not queue or #queue.queue > MAX_EXECUTION_MEMBERS or type(index) ~= "number"
        or index % 1 ~= 0 or index < 1 then return false end
    local pickup, body = queue.queue[index], queue.queue[index + 1]
    local plan = pickup and optionalPlans[pickup]
    local earlier = optionalPlan(returned)
    if not plan or not earlier or plan == earlier or plan.body ~= body or plan.pickup ~= pickup
        or plan.queue ~= queue or earlier.queue ~= queue or plan.actor ~= earlier.actor or plan.root ~= earlier.root
        or plan.id == earlier.id or plan.fullType == nil or plan.state ~= "planned"
        or plan.candidate.phase ~= "prepare" or plan.step.state ~= "pending" or plan.step.started
        or plan.bodyStep.started or pickup.action or pickup.started or body.action or body.started
        or pickup.Type ~= "ISInventoryTransferAction" or body.Type ~= "ISWringClothing"
        or pickup.character ~= plan.actor or body.character ~= plan.actor
        or pickup.toolkitQueueOperation ~= plan.token or body.toolkitQueueOperation ~= plan.token
        or pickup.srcContainer ~= plan.destination or pickup.destContainer ~= plan.root
        or not sameMember(pickup.item, plan.candidate) or pickup.item ~= body.item
        or pickup.item:getContainer() ~= plan.destination then return false end
    return optionalGuard(earlier, "suffix-owner") and optionalGuard(plan, "pending-suffix")
        and preparationGuard(pickup) and optionalQueue(earlier) and optionalQueue(plan)
        and queue.queue[index] == pickup and queue.queue[index + 1] == body
        and (earlier.state == "queued" or earlier.state == "executing") and plan.state == "planned"
        and plan.candidate.phase == "prepare" and plan.step.state == "pending" and not plan.step.started
        and not plan.bodyStep.started and not pickup.action and not pickup.started and not body.action and not body.started
        and pickup.character == plan.actor and body.character == plan.actor
        and pickup.toolkitQueueOperation == plan.token and body.toolkitQueueOperation == plan.token
        and pickup.srcContainer == plan.destination and pickup.destContainer == plan.root
        and pickup.item == body.item and sameMember(pickup.item, plan.candidate)
        and pickup.item:getContainer() == plan.destination
end
local function optionalEarned(plan)
    local candidate, proof = plan.candidate, plan.candidate.proof
    return candidate.phase == "active" and not candidate.ambiguous and candidate.step.state == "earned"
        and not candidate.returning and (not candidate.plannedReturn or candidate.plannedReturn==plan.action)
        and proof and proof.direction == "pickup" and proof.action == plan.pickup and proof.ended
        and proof.native == plan.pickup.action and not proof.invalid and not proof.sequenceError
        and candidate.member and candidate.member.completed == true
        and not sharedBorrowing(plan.scope, candidate, {remaining = MAX_EXECUTION_BORROWING_WORK})
end
local function optionalItem(plan)
    local root, item = plan.actor:getInventory(), plan.actor:getInventory():getItemById(plan.id)
    return root == plan.root and sameMember(item, {id = plan.id, fullType = plan.fullType})
        and item:getContainer() == root and not item:getIsCraftingConsumed() and item or nil
end
local function optionalBodyItem(plan)
    if not plan.itemResolver then return plan.body.item end
    local restoration = Toolkit.ActionQueueRestoration
    if not restoration or restoration.fluidItem ~= plan.itemResolver
        or not executionProof.closure(plan.itemResolver,"ActionQueueRestoration.lua")
        or getmetatable(plan.body) ~= ISFluidEmptyAction or plan.body.Type ~= "ISFluidEmptyAction" then return end
    return plan.itemResolver(plan.body)
end
local function cancellationItem(plan, fluidProxy)
    local item, bodyItem = optionalItem(plan), optionalBodyItem(plan)
    if fluidProxy then
        -- Host can replace the picked-up item in inventory while the native
        -- wrapper still points at the exact object captured before the pickup.
        if plan.fluidInput ~= fluidProxy or bodyItem ~= fluidProxy then return end
    elseif item ~= bodyItem then return end
    return item
end

-- Inspection can only consume a live own producer's already-earned singleton
-- plan. No public row flag or reconstructed queue history creates this proof.
local optionalCancellationBusy
local function activeOptionalCancellation(plan, body, native, fluidProxy)
    if plan.body ~= body or plan.state ~= "queued"
        or plan.bodySettled or not native or plan.queue.current ~= body or plan.list[1] ~= body
        or plan.list[2] ~= plan.action or plan.action.action or plan.action.started
        or not optionalQueue(plan) or not optionalEarned(plan) then return end
    local item = cancellationItem(plan, fluidProxy)
    if not item then return end
    -- Use the producer lease without recording diagnostic writes or recursing
    -- into another active cancellation query.
    local valid = plan.guard(plan.pickup, body, "cancel")
    if valid == true and optionalBodies[body] == plan and plan.state == "queued"
        and not plan.bodySettled and body.action == native and optionalQueue(plan) and optionalEarned(plan)
        and cancellationItem(plan, fluidProxy) == item and plan.queue.current == body
        and plan.list[1] == body and plan.list[2] == plan.action
        and not plan.action.action and not plan.action.started then return item end
end
local function inspectActiveCancellation(body, fluidProxy)
    local plan = optionalBodies[body]
    if not plan or optionalCancellationBusy then return end
    optionalCancellationBusy = true
    local ok, item = pcall(activeOptionalCancellation, plan, body, body.action, fluidProxy)
    optionalCancellationBusy = nil
    if ok then return item end
end
function Settlement.activeOptionalCancellation(body)
    return inspectActiveCancellation(body) ~= nil
end
function Settlement.activeFluidStopItem(body, proxy)
    if proxy and isClient() then return inspectActiveCancellation(body, proxy) end
end
local function optionalDebt(plan, reason, revoked, editorInvalidated)
    if plan.failure then return true end
    if plan.candidate.phase == "waived" or plan.candidate.phase == "completed" then return true end
    -- A paid pickup alone does not owe a return. An explicit editor transition
    -- keeps its historical notice for an existing loan across generations.
    if not plan.bodySettled and not editorInvalidated then return true end
    if plan.step.state ~= "earned" or plan.candidate.phase ~= "active" then return true end
    local bucket = returnFailures[plan.actor]
    if not bucket then bucket = {count = 0, revision = 0, entries = {}, queue = plan.queue}; returnFailures[plan.actor] = bucket end
    if bucket.count >= MAX_RETURN_FAILURES then return false end
    failureSerial = failureSerial + 1
    local failure = {id = failureSerial, kind = "optional-unallocated", plan = plan,
        action = plan.action, candidate = plan.candidate, scope = plan.scope, record = plan.record,
        queue = plan.queue, generation = plan.generation, item = optionalItem(plan) or plan.item, source = plan.root,
        destination = plan.destination, itemId = plan.id, itemType = plan.fullType,
        title = plan.title, reason = reason, state = revoked and "revoked" or "blocked"}
    plan.failure, plan.state = failure, "blocked"
    bucket.entries[#bucket.entries + 1] = failure
    if bucket.activeQueue ~= plan.queue or bucket.activeGeneration ~= plan.generation then
        bucket.activeQueue, bucket.activeGeneration, bucket.activeCount = plan.queue, plan.generation, 0
    end
    if not revoked then bucket.activeCount = bucket.activeCount + 1 end
    bucket.count, bucket.revision = bucket.count + 1, bucket.revision + 1
    if failure.state == "blocked" and Toolkit.restorationFeedback then
        pcall(Toolkit.restorationFeedback, plan.actor, "UI_PZST_RestorationBlocked", failure.itemType)
    end
    return true
end
local function retireOptedOut(plan)
    local action=plan.action
    if plan.guardDetail~='opted-out' or plan.state~='queued' or plan.failure or not plan.bodySettled
        or not action or action.action or action.started or not optionalQueue(plan)
        or not optionalEarned(plan) or not optionalItem(plan) then return false end
    if optionalGuard(plan,'opt-out') or plan.guardDetail~='opted-out'
        or not optionalQueue(plan) or action.action or action.started or plan.failure then return false end
    plan.candidate.phase,plan.candidate.waiverReason='waived','personal-restoration-opt-out'
    plan.state='retired'
    return true
end
local function optionalExecution(plan)
    local owner = Toolkit.ActionQueueExecution
    if not plan.execution then
        if type(owner) ~= "table" or not executionProof.closure(owner.inspect, "ActionQueueExecution.lua")
            or not executionProof.closure(owner.begin, "ActionQueueExecution.lua") then return end
        plan.execution, plan.inspect, plan.begin = owner, owner.inspect, owner.begin
    end
    if owner ~= plan.execution or owner.inspect ~= plan.inspect or owner.begin ~= plan.begin then return end
    return owner
end
local function optionalReady(plan, phase)
    if plan.state ~= "queued" then plan.detail=phase..":state"; return false end
    if not plan.bodySettled then plan.detail=phase..":body"; return false end
    if not optionalGuard(plan, phase) then plan.detail=phase..":lease"; return false end
    if not optionalEarned(plan) then plan.detail=phase..":loan"; return false end
    if not optionalItem(plan) then plan.detail=phase..":item"; return false end
    local action = plan.action
    if not action or action.character ~= plan.actor or action.toolkitQueueOperation ~= plan.token
        or action.item ~= plan.item or action.srcContainer ~= plan.root or action.destContainer ~= plan.destination
        or action.action or action.started or getmetatable(action) ~= ISInventoryTransferAction then plan.detail=phase..":shape"; return false end
    if not optionalExecution(plan) then plan.detail=phase..":execution-source"; return false end
    local ok, descriptor = pcall(plan.inspect, action)
    if not ok or type(descriptor) ~= "table" then plan.detail=phase..":execution-inspect" end
    return ok and type(descriptor) == "table" and optionalGuard(plan, phase) and optionalEarned(plan)
        and plan.state == "queued" and action.character == plan.actor and action.toolkitQueueOperation == plan.token
        and action.action == nil and not action.started and action.item == plan.item
        and action.srcContainer == plan.root and action.destContainer == plan.destination
end

local optionalRegistrationBusy
local function planOptionalReturn(body, guard, contract, itemResolver)
    if type(body) ~= "table" or type(guard) ~= "function"
        or not executionProof.closure(guard, "ActionQueueRestoration.lua", "transient") then return false end
    local item = body.item
    if itemResolver ~= nil then
        local restoration = Toolkit.ActionQueueRestoration
        if not restoration or itemResolver ~= restoration.fluidItem or type(itemResolver) ~= "function"
            or not executionProof.closure(itemResolver,"ActionQueueRestoration.lua")
            or getmetatable(body) ~= ISFluidEmptyAction or body.Type ~= "ISFluidEmptyAction" then return false end
        item = itemResolver(body)
    end
    local record = operation(body.character, body.toolkitQueueOperation)
    local scope = record and record.preparationScope
    local bodyStep = record and record.actions[body]
    if not scope or not borrowingLive(scope) or not bodyStep or bodyStep.started or bodyStep.required
        or bodyStep.preparation or bodyStep.returning or body.action or body.started
        or scope.optionalReturnPlan or #record.borrowings ~= 1 or not Settlement.preparationAvailable() then return false end
    local binding = record.borrowings[1]
    local candidate, step = binding.candidate, binding.candidate and binding.candidate.step
    if binding.scope ~= scope or not candidate or not step or step.operation ~= record
        or not step.preparation or step.preparation.scope ~= scope or step.preparation.failed
        or candidate.owner ~= record.token or candidate.phase ~= "prepare" or candidate.ambiguous
        or candidate.returning or candidate.plannedReturn or not step.action
        or body == step.action or item == nil or not sameMember(item, candidate)
        or candidate.destination ~= record.character:getInventory() then return false end
    local plan = {record = record, scope = scope, binding = binding, candidate = candidate, step = step,
        actor = record.character, queue = record.queue, list = record.queue.queue, generation = record.generation,
        token = record.token, pickup = step.action, body = body, bodyStep = bodyStep, guard = guard,
        id = candidate.id, fullType = candidate.fullType, destination = candidate.source,
        root = candidate.destination, item = item, itemResolver = itemResolver, fluidInput = itemResolver and item,
        title = candidate.fullType, state = "planned"}
    local restoration=Toolkit.ActionQueueRestoration
    if body.Type=="ISDryMyself" and getmetatable(body)==ISDryMyself and restoration
        and executionProof.closure(restoration.dryProof,"ActionQueueRestoration.lua") then
        local seal=restoration.dryProof(body)
        if executionProof.closure(seal,"ActionQueueRestoration.lua","transient") then
            plan.dryProof={watch=function(value)return seal("watch",value)end,
                output=function(ticket)return seal("output",ticket)end}
        end
    end
    if not optionalGuard(plan, "plan") or scope.optionalReturnPlan then return false end
    if contract == nil then contract = {knownInputs = true, items = {[candidate.id] = true}} end
    if type(contract) ~= "table" or getmetatable(contract) ~= nil or contract.knownInputs == false
        or contract.unknownOutputs or contract.dynamicInputs or contract.dynamicInputsByType
        or not Settlement.remember(scope, body, contract) or not optionalGuard(plan, "plan")
        or scope.optionalReturnPlan then return false end
    scope.optionalReturnPlan = plan
    optionalPlans[plan.pickup], optionalBodies[body] = plan, plan
    return true
end
function Settlement.planOptionalReturn(body, guard, contract, itemResolver)
    if optionalRegistrationBusy then return false end
    optionalRegistrationBusy = true
    local ok, result = pcall(planOptionalReturn, body, guard, contract, itemResolver)
    optionalRegistrationBusy = nil
    return ok and result == true
end

optionalCompletionState = function(queue,body)
    local plan=optionalBodies[body]
    local proof=plan and plan.dryProof
    if not isClient() or not proof or not proof.started or not proof.ticket or type(proof.output)~="function"
        or plan.queue~=queue or not optionalQueue(plan) or not optionalEarned(plan)
        or plan.root:getItemById(plan.id)~=nil or proof.output(proof.ticket)~=nil then return "ready" end
    proof.deadline=proof.deadline or getTimestampMs()+30000
    return getTimestampMs()<proof.deadline and "waiting" or "ready"
end
optionalBodyStarted = function(body)
    local plan=optionalBodies[body]
    local proof=plan and plan.dryProof
    if not proof or proof.started or plan.body~=body or not optionalQueue(plan) or not optionalEarned(plan)
        or plan.queue.current~=body or plan.list[1]~=body or optionalItem(plan)==nil then return end
    proof.started=true
    if type(proof.watch)=="function" then proof.ticket=proof.watch(body) end
end
local function retargetDryReturn(plan)
    local proof=plan.dryProof
    if not proof or not proof.started or not proof.ticket or type(proof.output)~="function" then return false end
    if optionalItem(plan) then return false end
    local item=proof.output(proof.ticket)
    if not instanceof(item,"InventoryItem") or plan.actor:getInventory()~=plan.root
        or item:getContainer()~=plan.root or plan.root:getItemById(item:getID())~=item
        or plan.root:getItemById(plan.id)~=nil or plan.actor:isEquipped(item) then return false end
    local action=plan.action
    if not action or action.action or action.started or plan.list[2]~=action or plan.queue.current~=plan.body
        or plan.list[1]~=plan.body or plan.candidate.returnItem or not optionalEarned(plan) then return false end
    local replacement=makeReturn(plan.queue,item:getID(),{fullType=item:getFullType(),destination=plan.destination,borrowed=plan.candidate},
        ISInventoryPaneContextMenu.getContainers(plan.actor))
    if not replacement or replacement.item~=item or replacement.Type~="ISInventoryTransferAction"
        or proof.output(proof.ticket)~=item or action.action or action.started or plan.list[2]~=action then return false end
    -- Keep the admitted queue member and its private owner, copying only the
    -- native singleton transfer payload produced for this proven successor.
    action.item,action.queueList=item,replacement.queueList
    action.maxTime,action.startTime=replacement.maxTime,replacement.startTime
    action.srcContainer,action.destContainer=replacement.srcContainer,replacement.destContainer
    plan.id,plan.fullType,plan.item=item:getID(),item:getFullType(),item
    plan.candidate.returnItem={id=plan.id,fullType=plan.fullType}
    plan.candidate.executionOptional=true
    bindPlannedReturn(action,plan.scope,plan.candidate)
    return true
end
local sharedTool = require 'PZSurvivorToolkit/ActionQueueSharedTool'

-- A stopped body may advance its queue just like a completed one. Retire
-- only its exact optional transfer before that shared advancement boundary.
function Settlement.interruptOptionalReturn(queue, body)
    if not queue.toolkitGroupCancel and sharedTool then sharedTool.interrupted(queue, body) end
    local plan = optionalBodies[body]
    if not plan or plan.queue ~= queue or plan.list ~= queue.queue or queue.current ~= body
        or plan.list[1] ~= body or plan.bodySettled or plan.state ~= "queued" then return end
    local action = plan.action
    if not action or optionalGenerated[action] ~= plan or action.action or action.started
        or action.character ~= plan.actor or action.toolkitQueueOperation ~= plan.token then return end
    local index = queue:indexOf(action)
    if index < 2 or plan.list[index] ~= action then return end
    plan.candidate.phase, plan.candidate.waiverReason = "waived", "body-interrupted"
    plan.state = "retired"
    optionalGenerated[action], optionalBodies[body] = nil, nil
    table.remove(plan.list, index)
end

optionalReturnSettled = function(action)
    local finished = optionalGenerated[action]
    if finished then
        local step = finished.record.actions[action]
        local failure = step and step.returning and step.returning.failure
        if failure then finished.state, finished.failure = "blocked", failure
        else finished.state = "finished"; optionalGenerated[action] = nil end
        return
    end
    local bodyPlan = optionalBodies[action]
    if bodyPlan then
        retargetDryReturn(bodyPlan)
        bodyPlan.bodySettled = true; optionalBodies[action] = nil
        if not bodyPlan.action then
            optionalDebt(bodyPlan, "producer")
        elseif bodyPlan.queue:indexOf(bodyPlan.action) == -1 then
            if bodyPlan.candidate.phase == "waived" or bodyPlan.candidate.phase == "completed" then
                optionalGenerated[bodyPlan.action] = nil; bodyPlan.state = "retired"
            else optionalDebt(bodyPlan, "producer") end
        end
        return
    end
    local plan = optionalPlans[action]
    if not plan or plan.consumed then return end
    plan.consumed = true; optionalPlans[action] = nil
    plan.detail = "settled-lease"
    local queue = plan.queue
    local function lease()
        if not optionalGuard(plan, "settled") then plan.detail="settled:guard:"..tostring(plan.guardDetail);return false end
        if not optionalEarned(plan) then
            local proof=plan.candidate.proof
            plan.detail="settled:loan:"..(not proof and "missing"or proof.invalid and "invalid"or proof.sequenceError and "sequence"
                or not proof.ended and "open"or proof.native~=plan.pickup.action and "native"or "other")
            return false
        end
        if queue.current ~= plan.pickup or queue.queue[1] ~= plan.pickup then plan.detail="settled:head";return false end
        if plan.pickup.action == nil then plan.detail="settled:no-native";return false end
        if plan.actor:getCharacterActions():contains(plan.pickup.action) then plan.detail="settled:native-live";return false end
        if queue.queue[2] ~= plan.body or plan.body.action or plan.body.started
            or plan.body.toolkitQueueOperation ~= plan.token or plan.body.character ~= plan.actor
            or plan.record.actions[plan.body] ~= plan.bodyStep or plan.bodyStep.started
            or plan.bodyStep.required or plan.bodyStep.returning then plan.detail="settled:body";return false end
        for index = 3, #queue.queue do
            if queue.queue[index].toolkitQueueOperation == plan.token and queue.queue[index] ~= plan.action then plan.detail="settled:extra";return false end
        end
        if not optionalItem(plan) then plan.detail="settled:item";return false end
        return optionalQueue(plan)
    end
    if not lease() then optionalDebt(plan, "producer"); return end
    plan.item = optionalItem(plan)
    local operations = Toolkit.ActionQueueOperations
    local insert = operations and operations.insertOptionalReturn
    if type(insert) ~= "function" or not executionProof.closure(insert, "ActionQueueOperations.lua") then
        optionalDebt(plan, "producer"); return
    end
    -- Consume before constructors/metadata/queue callbacks can reenter settled.
    plan.state = "constructing"
    plan.detail = "constructor"
    local ok, returned = pcall(function()
        return makeReturn(queue, plan.id, {fullType = plan.fullType, destination = plan.destination, borrowed = plan.candidate},
            ISInventoryPaneContextMenu.getContainers(plan.actor))
    end)
    if not ok or not returned then optionalDebt(plan, "producer"); return end
    plan.action = returned
    optionalGenerated[returned], optionalIssued = plan, true
    returned[optionalMarker] = function(challenge) if challenge == optionalMarker then return plan end end
    returned.toolkitQueueOperation = plan.token
    plan.detail = "constructed-lease"
    if not lease() or returned.item ~= plan.item or returned.Type ~= "ISInventoryTransferAction"
        or returned.srcContainer ~= plan.root or returned.destContainer ~= plan.destination then optionalDebt(plan, "producer"); return end
    plan.detail = "insertion"
    local inserted, value = pcall(insert, plan.body, returned, lease)
    if not inserted or value ~= returned or queue.queue[3] ~= returned or queue.queue[2] ~= plan.body
        or returned.action or returned.started or not optionalQueue(plan) then optionalDebt(plan, "producer"); return end
    plan.state, plan.detail = "queued", "inserted"
end

function Settlement.advanceOptionalReturns(queue, current)
    -- Unmanaged native completions, including disabled-mode retriggers, must
    -- not acquire our stricter private episode requirements.
    if not optionalIssued then return true end
    if queue and queue.queue and optionalPlan(queue.queue[2]) == nil then return true end
    if not queue or queue.current ~= current or queue.queue[1] ~= current then return false end
    for _ = 1, MAX_EXECUTION_MEMBERS do
        local action = queue.queue[2]
        local plan = action and optionalPlan(action)
        if plan == nil then return true end
        if not plan or plan.queue ~= queue or plan.list ~= queue.queue or action.action or action.started then return false end
        if optionalReady(plan, "advance") then
            return queue.current == current and queue.queue[1] == current and queue.queue == plan.list and queue.queue[2] == action
        end
        if queue.current ~= current or queue.queue ~= plan.list or queue.queue[1] ~= current
            or queue.queue[2] ~= action or action.action or action.started then return false end
        retireOptedOut(plan)
        local terminal = plan.candidate.phase == "waived" or plan.candidate.phase == "completed"
        if not terminal and not optionalDebt(plan, "producer") then return false end
        -- No native forceCancel or user callback is needed for our unallocated row.
        table.remove(queue.queue, 2)
        Toolkit.ActionQueueAcknowledgements.retireEditorMember(queue, action)
        plan.state = terminal and "retired" or "blocked"
        if terminal then optionalGenerated[action] = nil end
    end
    return false
end
function Settlement.beginOptionalReturn(action)
    local plan = optionalPlan(action)
    if plan == nil then return false end
    if not plan then return true, false end
    local queue = plan.queue
    if queue.current ~= action or queue.queue[1] ~= action or not optionalReady(plan, "begin") then
        retireOptedOut(plan)
        optionalDebt(plan, "producer"); plan.held = true; return true, false
    end
    local ok, accepted = pcall(plan.begin, action)
    if not ok or accepted ~= true or queue.current ~= action or queue.queue[1] ~= action
        or queue.queue ~= plan.list or action.action or not optionalGuard(plan, "begin") then
        retireOptedOut(plan)
        optionalDebt(plan, "producer"); plan.held = true; return true, false
    end
    plan.state = "executing"
    return true, true
end
-- A held request never allocated a native action. Explicit Keep can retire
-- that exact request, but cannot revive its old execution authority.
function Settlement.releaseHeldOptionalReturn(queue, current)
    local plan = current and optionalPlan(current)
    if not plan or not plan.held or current.action ~= nil or not optionalQueue(plan)
        or queue ~= plan.queue or queue.current ~= current or queue.queue[1] ~= current then return false end
    return plan.candidate.phase == "waived" or plan.candidate.phase == "completed"
end
function Settlement.holdsOptionalReturn(queue, current)
    local plan = current and optionalPlan(current)
    return plan ~= nil and queue and queue.current == current and queue.queue[1] == current
        and current.action == nil and (plan == false or plan.queue == queue and plan.held == true) or false
end
local function resetOptionalReturns(queue, editorInvalidated)
    -- A consumed staging attempt can fail before it has a generated action.
    -- Its pending body must not root an obsolete queue after reset/removal.
    for body, plan in pairs(optionalBodies) do
        if plan.queue == queue then
            optionalBodies[body], optionalPlans[plan.pickup] = nil, nil
            plan.consumed, plan.state = true, "revoked"
            optionalDebt(plan, "producer", true, editorInvalidated)
        end
    end
    for pickup, plan in pairs(optionalPlans) do
        if plan.queue == queue then
            plan.consumed, plan.state = true, "revoked"; optionalPlans[pickup] = nil
            optionalBodies[plan.body] = nil
            optionalDebt(plan, "producer", true, editorInvalidated)
        end
    end
    for action, plan in pairs(optionalGenerated) do
        if plan.queue == queue then
            optionalDebt(plan, "producer", true, editorInvalidated); plan.state = "revoked"
            if not plan.failure then optionalGenerated[action] = nil end
            optionalBodies[plan.body] = nil
        end
    end
end
local function keepOptionalFailure(failure, character)
    local plan = failure.plan
    if not plan or plan.failure ~= failure or plan.actor ~= character or not optionalQueue(plan)
        or not operationLive(plan.record) or optionalItem(plan) ~= failure.item
        or sharedBorrowing(plan.scope, plan.candidate, {remaining = MAX_EXECUTION_BORROWING_WORK}) then return false end
    if not optionalQueue(plan) or plan.candidate.phase ~= "active" then return false end
    plan.candidate.phase, plan.state = "waived", "retired"
    return true
end

-- Fresh bounded facts for an opt-in edit projection. The metadata ledger above
-- remains callback-free; this layer reads exact endpoints, never native outcome
-- state, providers, constructors, validation, or capacity. Nothing here earns debt.
function Settlement.observeEditCleanup(queue, current)
    local function unknown() return {status = "unhandled", reason = "edit_obligation_unknown"} end
    local budget = {remaining = 128}
    local result, record = editLedger(queue, current, budget)
    if result.status ~= "observed" or not rawget(current, "action") then return unknown() end
    local watches, maps = {}, {}
    local meta, equal, raw, pairsOf, each, kind = getmetatable, rawequal, rawget, pairs, ipairs, type
    -- Own reads never dispatch __index on a removed field. The global/module
    -- records are tiny fixed selections, not snapshots of their whole tables.
    local function own(owner, key)
        if meta(owner) == nil then return raw(owner, key) end
        local count = 0
        for name, value in pairsOf(owner) do
            count = count + 1
            if count > 128 then return end
            if equal(name, key) then return value end
        end
    end
    local revision = providerRevision
    local function take()
        budget.remaining = budget.remaining - 1
        return budget.remaining >= 0
    end
    local function plain(value) return type(value) == "table" and getmetatable(value) == nil end
    local function watch(owner, key)
        local value = own(owner, key)
        watches[#watches + 1] = {owner = owner, key = key, value = value, meta = meta(owner)}
        return value
    end
    local function fields(owner, names)
        if not plain(owner) then return false end
        for _, key in ipairs(names) do watch(owner, key) end
        return true
    end
    local function array(values, maximum)
        if not plain(values) then return end
        local count, size = 0, #values
        if size > maximum then return end
        for key in pairs(values) do
            if not take() or type(key) ~= "number" or key % 1 ~= 0 or key < 1 or key > size then return end
            count = count + 1
            watch(values, key)
        end
        if count ~= size then return end
        maps[#maps + 1] = {value = values, count = count}
        return size
    end
    local function map(values, visit)
        if not plain(values) then return false end
        local count = 0
        for key, value in pairs(values) do
            if not take() then return false end
            count = count + 1
            watch(values, key)
            if visit and not visit(key, value) then return false end
        end
        maps[#maps + 1] = {value = values, count = count}
        return true
    end
    local list, actor, token, generation = queue.queue, record.character, record.token, record.generation
    local native = rawget(current, "action")
    if not array(list, 32) or not fields(record, {"character", "token", "queue", "generation", "phase", "settlement", "steps", "actions", "borrowings"}) then return unknown() end
    for _, key in ipairs({"character", "current", "queue", "toolkitOperationGeneration", "toolkitCancel", "toolkitGroupCancel",
        "toolkitResume", "toolkitOutcomeWait", "toolkitStopIntent"}) do watch(queue, key) end
    watch(token, "toolkitCancelled"); watch(token, "toolkitPickups")
    for _, key in ipairs({"character", "toolkitQueueOperation", "action", "started", "Type", "item"}) do watch(current, key) end
    local stepCount = array(record.steps, 32)
    local borrowingCount = array(record.borrowings, 32)
    if not stepCount or not borrowingCount then return unknown() end
    for index = 1, stepCount do
        local step = record.steps[index]
        if not fields(step, {"operation", "action", "phase", "state", "started", "required", "returning", "prerequisites", "borrowing"}) then return unknown() end
        watch(record.actions, step.action)
        watch(step.action, "character"); watch(step.action, "toolkitQueueOperation"); watch(step.action, "Type")
        if step.prerequisites and not array(step.prerequisites, 128) then return unknown() end
        for _, previous in ipairs(step.prerequisites or {}) do
            if not fields(previous, {"operation", "action", "state"}) then return unknown() end
        end
    end
    local activeIds, covered, scopes, entries, outstanding = {}, {}, {}, {}, 0
    for index = 1, borrowingCount do
        local binding, value = record.borrowings[index], result.borrowings[index]
        local candidate = binding.candidate
        if not fields(binding, {"scope", "candidate"})
            or not fields(candidate, {"owner", "id", "fullType", "phase", "ambiguous", "source", "destination", "sourceOwner",
                "step", "returning", "plannedReturn"}) then return unknown() end
        if candidate.sourceOwner and not fields(candidate.sourceOwner, {"id", "fullType"}) then return unknown() end
        covered[candidate.id] = true
        if candidate.phase ~= "completed" and candidate.phase ~= "waived" then
            activeIds[candidate.id] = (activeIds[candidate.id] or 0) + 1
            outstanding = outstanding + 1
        end
        entries[index] = {binding = binding, candidate = candidate, scope = binding.scope, value = value}
        value.disposition = "unresolved"
        if candidate.phase == "completed" or candidate.phase == "waived" then value.disposition = "settled" end
    end
    local hints = rawget(token, "toolkitPickups")
    result.legacyHints = false
    if hints ~= nil then
        if not map(hints, function(item)
            if not instanceof(item, "InventoryItem") then return false end
            local ok, id = pcall(function() return item:getID() end)
            if not ok or type(id) ~= "number" or id % 1 ~= 0 then return false end
            if not covered[id] then result.legacyHints = true end
            return true
        end) then return unknown() end
    end
    local policy, adapters = Toolkit.ActionQueuePolicy, Toolkit.ActionQueueItemEditAdapters
    local nativeFacts, nativeAliasFacts = toolkitLeafTransferFacts, toolkitLeafTransferAliasFacts
    local binding = type(adapters) == "table" and rawget(adapters, "deferredTransferBinding")
    local carried = type(policy) == "table" and rawget(policy, "isCarriedContainer")
    local world = type(adapters) == "table" and rawget(adapters, "worldContainer")
    local origin = editLedgerOrigin
    local carriedTrusted = type(carried) == "function" and origin(carried, "ActionQueuePolicy.lua")
    local worldTrusted = type(world) == "function" and origin(world, "ActionQueueItemEditAdapters.lua")
    local bindingTrusted = type(binding) == "function" and origin(binding, "ActionQueueItemEditAdapters.lua")
    local globals, queueClass, queueMap = _G, ISTimedActionQueue, ISTimedActionQueue.queues
    for _, key in ipairs({"PZSurvivorToolkit", "ISTimedActionQueue", "toolkitLeafTransferFacts", "toolkitLeafTransferAliasFacts"}) do watch(globals, key) end
    for _, key in ipairs({"ActionQueueSettlement", "ActionQueuePolicy", "ActionQueueItemEditAdapters"}) do watch(Toolkit, key) end
    watch(executionProof, "closure"); watch(queueClass, "queues"); watch(queueMap, actor)
    if kind(policy) == "table" then watch(policy, "isCarriedContainer") end
    if kind(adapters) == "table" then watch(adapters, "worldContainer"); watch(adapters, "deferredTransferBinding") end
    local function unchanged()
        for _, entry in each(watches) do
            if not equal(meta(entry.owner), entry.meta) or not equal(own(entry.owner, entry.key), entry.value) then return false end
        end
        for _, entry in each(maps) do
            local count = 0
            for _ in pairsOf(entry.value) do
                count = count + 1
                if count > entry.count then return false end
            end
            if count ~= entry.count then return false end
        end
        return equal(own(globals, "PZSurvivorToolkit"), Toolkit)
            and equal(own(Toolkit, "ActionQueueSettlement"), Settlement)
            and equal(own(executionProof, "closure"), origin)
            and equal(own(Toolkit, "ActionQueuePolicy"), policy)
            and equal(own(Toolkit, "ActionQueueItemEditAdapters"), adapters)
            and (kind(policy) ~= "table" or equal(own(policy, "isCarriedContainer"), carried))
            and (kind(adapters) ~= "table" or equal(own(adapters, "worldContainer"), world)
                and equal(own(adapters, "deferredTransferBinding"), binding))
            and equal(own(globals, "toolkitLeafTransferFacts"), nativeFacts)
            and equal(own(globals, "toolkitLeafTransferAliasFacts"), nativeAliasFacts)
            and equal(own(globals, "ISTimedActionQueue"), queueClass)
            and equal(own(queueClass, "queues"), queueMap) and equal(own(queueMap, actor), queue)
            and equal(own(queue, "current"), current) and equal(own(queue, "queue"), list)
            and equal(list[1], current) and equal(own(current, "action"), native)
            and not cancellations[queue] and providerRevision == revision
    end

    local root, alive, localActor
    local ok = pcall(function()
        root, alive = actor:getInventory(), not actor:isDead()
        localActor = getSpecificPlayer(actor:getPlayerNum()) == actor
    end)
    if not ok or not root or not alive or not localActor or not unchanged() then return unknown() end
    for _, entry in ipairs(entries) do
        local candidate, scope, binding, value = entry.candidate, entry.scope, entry.binding, entry.value
        local step = candidate.step
        if step ~= nil and not plain(step) then return unknown() end
        if outstanding == 1 and candidate.phase == "active" and activeIds[candidate.id] == 1 and not candidate.ambiguous
            and not candidate.returning and not candidate.plannedReturn and candidate.owner == token
            and candidate.destination == root and plain(scope) and step and step.operation == record and step.phase == "prepare" and step.state == "earned"
            and step.borrowing == binding and record.actions[step.action] == step then
            local scopeState = scopes[scope]
            if scopeState == nil then
                scopeState = {valid = deferred(scope) and scope.phase ~= "retired" and scope.character == actor
                    and scope.queue == queue and scope.generation == generation}
                scopes[scope] = scopeState
                if not fields(scope, {"marker", "character", "queue", "generation", "phase", "tasks", "equipmentItems"})
                    or not plain(scope.tasks) or not plain(scope.equipmentItems) then return unknown() end
                if not map(scope.tasks, function(taskToken, task)
                    return type(taskToken) == "table" and fields(task, {"items", "pickups", "unknownInputs", "readsEquipment"})
                        and plain(task.items) and plain(task.pickups)
                end) then return unknown() end
            end
            local exclusive = scopeState.valid and scope.tasks[token] ~= nil
            for taskToken, task in pairs(scope.tasks) do
                if not take() then return unknown() end
                local pickup = watch(task.pickups, candidate.id)
                local claimed = watch(task.items, candidate.id)
                local equipment = watch(scope.equipmentItems, candidate.id)
                if pickup ~= nil then
                    if not fields(pickup, {"ambiguous", "fullType", "container"}) then return unknown() end
                    if pickup.ambiguous or pickup.fullType ~= candidate.fullType or pickup.container ~= candidate.source
                        or taskToken ~= token then exclusive = false end
                end
                if taskToken ~= token and (task.unknownInputs or claimed or task.readsEquipment and equipment) then exclusive = false end
            end
            if exclusive and (carriedTrusted or worldTrusted) then
                local observation = {carried = carriedTrusted and carried or nil, endpoint = function(destination)
                    if carriedTrusted and carried(destination, actor) == true then return true end
                    return worldTrusted and world(destination, actor) ~= nil
                end}
                local owner = candidate.sourceOwner
                if owner then
                    ok, observation.owner = pcall(function() return root:getItemById(owner.id) end)
                    if not ok then observation.owner = nil end
                end
                local present, item, source, destination = pcall(resolveReturn, queue, candidate.id,
                    {fullType = candidate.fullType, destination = candidate.source, borrowed = candidate}, nil, observation)
                if not unchanged() then return unknown() end
                if present and item and source == root then
                    value.disposition, value.item, value.source, value.destination = "synthesize-return", item, source, destination
                end
            end
        end
    end
    local stillLive, valid = pcall(function()
        return not actor:isDead() and getSpecificPlayer(actor:getPlayerNum()) == actor and actor:getInventory() == root
    end)
    if not stillLive or not valid or not unchanged() then return unknown() end
    -- A source lease precedes the final callback-free JVM read. No metadata,
    -- native getter, provider or helper guard may run after that read. A missing
    -- contract retains the typed debt, with its physical effect still unknown.
    if outstanding == 1 and bindingTrusted and type(nativeFacts) == "function" and not result.providersPresent then
        for _, entry in ipairs(entries) do
            local value, prototype = entry.value, nil
            if value.disposition == "synthesize-return" then
                for index = 2, #list do
                    local member = list[index]
                    if rawget(member, "toolkitQueueOperation") ~= token then break end
                    if rawequal(rawget(member, "item"), value.item)
                        and rawequal(rawget(member, "srcContainer"), value.source)
                        and rawequal(rawget(member, "destContainer"), value.destination) then
                        if prototype then prototype = nil; break end
                        prototype = member
                    end
                end
                local bound, lease, aliasMember
                if prototype then
                    -- Private synchronous context lets our own listener attester
                    -- reuse this exact earned record without reopening a token
                    -- seal, invoking liveness callbacks or exporting handles.
                    local previousContext=activeEditCleanupBinding
                    activeEditCleanupBinding={record=record,queue=queue,current=current,action=prototype}
                    bound,lease,aliasMember=pcall(binding,prototype,current)
                    activeEditCleanupBinding=previousContext
                end
                if not unchanged() then return unknown() end
                if bound and type(lease) == "function" then
                    local read, facts
                    -- Native ID resolution proves only the prospective target;
                    -- old-member admission/weight and completion remain native.
                    if aliasMember~=nil then
                        if type(nativeAliasFacts)=="function" then
                            read,facts=pcall(nativeAliasFacts,actor,value.item,value.source,value.destination,value.id,value.fullType,aliasMember)
                        end
                    else
                        read,facts=pcall(nativeFacts,actor,value.item,value.source,value.destination,value.id,value.fullType)
                    end
                    -- Only plain DTO fields and private/source identities below.
                    local leased = lease(facts)
                    if not unchanged() then return unknown() end
                    if leased and read and kind(facts) == "table" and meta(facts) == nil and facts.schema == 2
                        and equal(facts.item, value.item) and equal(facts.source, value.source)
                        and equal(facts.destination, value.destination) and equal(facts.location, value.source)
                        and facts.id == value.id and facts.fullType == value.fullType then
                        value.effect = "native-leaf-location"
                        value.returnAction = prototype
                    end
                end
            end
        end
    end
    if not unchanged() then return unknown() end
    result.fresh = true
    return result
end

bindPlannedReturn = function(action, scope, candidate, entry, preparedStep)
    -- A freshly checked entry commits only captured facts and private fields;
    -- tracking/settings and item getters must not run again after that read.
    local step = preparedStep or stepProof(Settlement.track(action, "cleanup"))
    if preparedStep and step.state == "pending" then step.phase = "cleanup" end
    local owner, obligation = action.toolkitQueueOperation, {token = action.toolkitQueueOperation}
    obligation[obligationScope] = function(value) if value == obligation then return scope, owner end end
    step.returning = {obligation = obligation,
        item = entry and {id = entry.id, fullType = entry.fullType} or {id = action.item:getID(), fullType = action.item:getFullType()},
        source = entry and entry.source or action.srcContainer, destination = entry and entry.destination or action.destContainer,
        owner = candidate.sourceOwner, scope = scope, candidate = candidate, waivable = candidate.executionOptional == true}
    candidate.plannedReturn, candidate.returnDestination = action, entry and entry.destination or action.destContainer
    return step.returning
end

-- A descriptor never executes validation or reserves capacity. Only exact earned
-- optional loans can acquire this narrowly audited isolated-failure capability.
local function approvedExecutionGuard(guard)
    local execution = Toolkit.ActionQueueExecution
    return execution and guard == execution.matches and executionProof
        and type(executionProof.closure) == "function"
        and executionProof.closure(guard, "ActionQueueExecution.lua")
end
local failureTailChecker
local function supportedReturnTail(queue, action, rejected)
    local policy = Toolkit.ActionQueuePolicy
    local checker = policy and policy.returnFailureIndependent
    if type(checker) ~= "function" or not executionProof
        or not executionProof.closure(checker, "ActionQueuePolicy.lua") then return false end
    if failureTailChecker and checker ~= failureTailChecker then return false end
    failureTailChecker = checker
    if checker(queue, action) == true then return true end
    -- The dependent menu choice only survives a current, unambiguous
    -- submission. A byte ID alone can also name an older transaction.
    local request = rejected and rejected.request
    local resume = policy.afterRejectedFirearmReturn
    if not request or not request.sourceExact or request.ambiguous or request.phase ~= "submitted"
        or request.native ~= action.action or request.transaction ~= action.transactionId
        or request.dispatcher ~= createItemTransaction or not request.receipt
        or type(resume) ~= "function" or not executionProof.closure(resume, "ActionQueuePolicy.lua")
        or not resume(queue, action) or rejected.request ~= request or policy.afterRejectedFirearmReturn ~= resume
        or not retainedTransfer(action, rejected) then return false end
    local receipt = request.receipt
    return receipt:hasNativeHandle() and receipt:isWireAmbiguous() == false
        and receipt:matchesTransaction(action, action.transactionId) == true
end
local function executionCandidate(action, guard)
    if not approvedExecutionGuard(guard) or not action then return end
    local record = operation(action.character, action.toolkitQueueOperation)
    local queue = record and record.queue
    local step = record and record.actions[action]
    -- This first slice is explicitly unsupported above 32 queue members. Deny
    -- before membership scans, user contracts or private-ledger traversal.
    if not step or not queue then return end
    if #queue.queue > MAX_EXECUTION_MEMBERS then return nil, "unsupported_queue_size" end
    if not queue.current
        or queue.queue[1] ~= queue.current or queue.toolkitCancel or queue.toolkitGroupCancel
        or getSpecificPlayer(action.character:getPlayerNum()) ~= action.character then return end
    local bucket = returnFailures[action.character]
    if bucket and bucket.count >= MAX_RETURN_FAILURES and not (step.returning and step.returning.failure) then return end
    local candidate, scope, owner
    local planned, budget = step.returning, {remaining = MAX_EXECUTION_BORROWING_WORK}
    if planned then
        candidate, scope = planned.candidate, planned.scope
        if planned.direction == "pickup" or not candidate or not scope or not planned.waivable
            or candidate.phase ~= "active" or candidate.plannedReturn ~= action or candidate.ambiguous
            or not candidate.step or candidate.step.state ~= "earned" or not borrowingLive(scope)
            or not sameMember(action.item, planned.item)
            or action.srcContainer ~= planned.source or action.destContainer ~= planned.destination then return end
        if sharedBorrowing(scope, candidate, budget) then
            return nil, budget.remaining < 0 and "unsupported_borrowing_work" or nil
        end
        if not queued(queue, action) then return end
        owner = record
    else
        if #record.borrowings == 0 then return end
        candidate, scope, owner = returnWaiverCandidate(action, guard, true, budget, false)
        if not candidate then return nil, budget.remaining < 0 and "unsupported_borrowing_work" or nil end
    end
    -- Only a private earned candidate may pay for suffix contract inspection.
    if not guard(action) or not supportedReturnTail(queue, action) then return end
    return candidate, scope, owner, step
end
function Settlement.returnExecutionSupported(action, guard)
    local candidate, detail = executionCandidate(action, guard)
    return candidate ~= nil, not candidate and detail or nil
end
function Settlement.authorizeReturnRetention(action, guard)
    local candidate = executionCandidate(action, guard)
    if not candidate then return false end
    candidate.executionOptional = true
    return true
end
-- The bridge proves the actual stock caller; this guard only selects our
-- private owner. Facts do not grant permissions, so do not repeat the full
-- planner/native-capability inspector here. Existing outcome guards retain it.
local function requestGuard(action)
    local planned = plannedReturn(action)
    local execution = planned and planned.execution
    -- A new observed call invalidates the previous unpaired observation even
    -- when its shape/source is now unsupported. Never recycle it by byte ID.
    if execution then execution.request = nil end
    return execution and execution.queue.current == action and execution.queue.queue[1] == action
        and action.srcContainer == execution.source and action.destContainer == execution.destination
        and action.character == execution.actor
        and (execution.queue.toolkitOperationGeneration or 0) == execution.generation or false
end
local requestMemberBinding
local function requestMember(action, member)
    if member == action.item then return true end
    local methods, owner = requestMethods, Toolkit.ActionQueueItemEditAdapters
    local own, origin = methods and methods.proofOwn, methods and methods.proofOrigin
    if not own or not origin or executionProof.own ~= own or executionProof.closure ~= origin
        or type(owner) ~= "table" or getmetatable(owner) ~= nil then return false end
    local binding = requestMemberBinding
    if not binding then
        local checker = own(owner, "matchesTransferMember")
        if not origin(checker, "ActionQueueItemEditAdapters.lua") then return false end
        binding = {owner = owner, checker = checker}
        requestMemberBinding = binding
    end
    if binding.owner ~= owner or own(owner, "matchesTransferMember") ~= binding.checker then return false end
    -- Native Host may rebind action.item while retaining an older same-ID group
    -- member. Reuse the source-owned alias proof; native arguments stay intact.
    local accepted = binding.checker(action, member) == true
    return accepted and Toolkit.ActionQueueItemEditAdapters == owner
        and own(owner, "matchesTransferMember") == binding.checker
        and executionProof.own == own and executionProof.closure == origin
end
local function requestBefore(action, receipt)
    local planned = plannedReturn(action)
    local execution = planned and planned.execution
    local group = action.queueList and action.queueList[1]
    if not execution or receipt:getSource() ~= execution.source or receipt:getDestination() ~= execution.destination
        or not group or receipt:getItems() ~= group.items or #group.items ~= 1 or not requestMember(action, group.items[1]) then return end
    local request = {native = action.action, boundary = receipt:getBoundary(), phase = "before", dispatcher = createItemTransaction,
        id = execution.id, fullType = execution.fullType}
    request.sourceExact = sourceEvidence(action, execution) == true
    execution.request = request
    return request
end
local function requestAfter(action, request, receipt, ambiguous)
    local planned = plannedReturn(action)
    local execution = planned and planned.execution
    if not request or not execution or execution.request ~= request or request.native ~= action.action then return end
    request.phase, request.transaction, request.ambiguous = receipt:getPhase(), receipt:getTransaction(), ambiguous == true
    request.receipt = receipt
end
-- Last observed supported call, not current transaction/admission authority.
-- Explicit diagnostics for native verification; no UI polling or permissions.
function Settlement.nativeRequestState(action)
    local planned = plannedReturn(action)
    local request = planned and planned.execution and planned.execution.request
    if not request then return end
    return {phase = request.phase, boundary = request.boundary, sourceExact = request.sourceExact, ambiguous = request.ambiguous,
        paired = request.paired == true,
        -- Explicit diagnostics only: resolve the captured native object while it
        -- still exists, rather than treating a historical byte as a live request.
        currentHandle = request.receipt and type(request.receipt.matchesTransaction) == "function"
            and type(action.transactionId) == "number" and request.receipt:matchesTransaction(action, action.transactionId) == true or false,
        nativeHandle = request.receipt and type(request.receipt.hasNativeHandle) == "function"
            and request.receipt:hasNativeHandle() == true or false,
        wireAmbiguous = not (request.receipt and type(request.receipt.isWireAmbiguous) == "function")
            or request.receipt:isWireAmbiguous() ~= false,
        transaction = request.transaction, id = request.id, fullType = request.fullType}
end
function Settlement.prepareReturnExecution(action, guard)
    local candidate, scope, record, step = executionCandidate(action, guard)
    if not candidate or record.queue.current ~= action or record.queue.queue[1] ~= action
        or action.action or action.started then return false end
    -- Owner liveness may call settings/adapter code too; finish it before the
    -- final source read rather than invalidating that evidence afterward.
    if not operationLive(record) or not borrowingLive(scope) then return false end
    local planned, plannedAction = step.returning, candidate.plannedReturn
    if planned and planned.execution then return false end
    local methods = transferRequests()
    local commitRequest = methods and methods.prepare(action, requestGuard, requestBefore, requestAfter)
    -- Source/tail callbacks above can invalidate facts. Bind to the private
    -- adapter's identity/endpoints, preserving an already reviewed bag rebind.
    local execution = {guard = guard, actor = record.character, queue = record.queue,
        generation = record.queue.toolkitOperationGeneration or 0,
        source = planned and planned.source or candidate.destination,
        destination = planned and planned.destination or candidate.source,
        id = (candidate.returnItem or candidate).id, fullType = (candidate.returnItem or candidate).fullType}
    local ok, present = pcall(sourceEvidence, action, execution)
    if not ok or present ~= true or ISTimedActionQueue.queues[record.character] ~= record.queue
        or record.queue.character ~= record.character or not generationMatches(record.character, record.queue, record.generation, action)
        or record.queue.toolkitCancel or record.queue.toolkitGroupCancel
        or step.returning ~= planned or planned and planned.execution or candidate.plannedReturn ~= plannedAction
        or action.toolkitQueueOperation ~= record.token or record.queue.current ~= action or record.queue.queue[1] ~= action
        or action.action or action.started or (record.queue.toolkitOperationGeneration or 0) ~= execution.generation then return false end
    candidate.executionOptional = true
    if not planned then bindPlannedReturn(action, scope, candidate, execution, step); planned = step.returning end
    planned.execution = execution
    if commitRequest then commitRequest() end
    return true
end
local function unmovedReturn(action, planned)
    return retainedTransfer(action, planned.execution)
end
function Settlement.rejectReturnExecution(action, reason, guard)
    if not approvedExecutionGuard(guard) then return false end
    local record = action and operation(action.character, action.toolkitQueueOperation)
    local step = record and record.actions[action]
    local planned = step and step.returning
    local execution = planned and planned.execution
    local queue = execution and execution.queue
    if not execution or execution.guard ~= guard or planned.failure or not operationLive(record)
        or queue ~= ISTimedActionQueue.queues[action.character] or queue.current ~= action or queue.queue[1] ~= action
        or (queue.toolkitOperationGeneration or 0) ~= execution.generation
        or queue.toolkitCancel or queue.toolkitGroupCancel or action.character:isPlayerMoving()
        or action.character:pressedMovement(false) or not guard(action)
        or action.srcContainer ~= execution.source or action.destContainer ~= execution.destination
        or not sameMember(action.item, execution) or not unmovedReturn(action, planned)
        or not supportedReturnTail(queue, action, reason == "server" and execution) then return false end
    local native = action.action
    if reason ~= "pre-admission" and not native then return false end
    if reason == "pre-admission" then
        local owner=Toolkit.ActionQueueExecution
        local missing=owner and owner.returnDestinationUnavailable
        if native or action.started or action.transactionId ~= 0 or returnProof(planned.obligation)
            or not executionProof.closure(missing, "ActionQueueExecution.lua") or missing(action)~=true
            or not unmovedReturn(action, planned) then return false end
        -- Endpoint getters may reenter. Refuse stale ownership after the final
        -- physical observation, before publishing this unallocated disposition.
        if queue ~= ISTimedActionQueue.queues[action.character] or queue.current ~= action or queue.queue[1] ~= action
            or (queue.toolkitOperationGeneration or 0) ~= execution.generation or queue.toolkitCancel or queue.toolkitGroupCancel
            or action.toolkitQueueOperation ~= record.token or record.token.toolkitCancelled
            or record.actions[action] ~= step or step.returning ~= planned or planned.execution ~= execution
            or Toolkit.ActionQueueExecution~=owner or owner.returnDestinationUnavailable~=missing
            or action.action or action.started or action.transactionId ~= 0
            or action.srcContainer ~= execution.source or action.destContainer ~= execution.destination then return false end
    elseif reason == "server" then
        if not isClient() or returnAuthority(true, action.transactionId) ~= "rejected"
            or not Settlement.stopReturn(action, planned.obligation, guard)
            or Settlement.returnState(planned.obligation) ~= "rejected" then return false end
    elseif reason == "admission" then
        if action.started or action.transactionId ~= 0 or native:isStarted()
            or action.character:getCharacterActions():contains(native) or returnProof(planned.obligation) then return false end
    elseif reason == "unmoved" then
        local proof = returnProof(planned.obligation)
        local attempt = proof and proof.active
        if isClient() or not proof or proof.invalid or proof.sequenceError or not proof.ended or proof.next
            or #proof.members ~= 1 or not attempt or not attempt.finished or not attempt.succeeded
            or not sameMember(action.item, proof.members[1]) or #action.queueList ~= 0
            or action.character:getCharacterActions():contains(native) then return false end
        -- Native SP consumed the only group without moving its exact item. This
        -- is a no-effect disposition, never a fabricated multiplayer receipt.
        attempt.terminal, attempt.disposition = "rejected", "native-no-effect"
    else return false end
    local bucket = returnFailures[action.character]
    if not bucket then bucket = {count = 0, revision = 0, entries = {}, queue = queue}; returnFailures[action.character] = bucket end
    if bucket.count >= MAX_RETURN_FAILURES then return false end
    failureSerial = failureSerial + 1
    local failure = {id = failureSerial, action = action, record = record, planned = planned,
        candidate = planned.candidate, scope = planned.scope, queue = queue, generation = execution.generation,
        native = action.action, execution = execution, stop = action.stop, complete = action.onCompleteFunc,
        transferGuard = action.toolkitTransferGuard, item = action.item, source = execution.source, destination = execution.destination,
        itemId = execution.id, itemType = execution.fullType,
        title = action.item:getDisplayName(), reason = reason, state = "blocked"}
    planned.failure, step.state = failure, "blocked"
    -- Admission can reject before the native settled callback. The optional
    -- producer and its exact transfer then share this one failure notice.
    local optional = optionalGenerated[action]
    if optional and optional.candidate == planned.candidate and optional.record == record then
        failure.plan, optional.failure, optional.state = optional, failure, "blocked"
    end
    bucket.entries[#bucket.entries + 1] = failure
    if bucket.activeQueue ~= queue or bucket.activeGeneration ~= execution.generation then
        bucket.activeQueue, bucket.activeGeneration, bucket.activeCount = queue, execution.generation, 0
    end
    bucket.activeCount = bucket.activeCount + 1
    bucket.count, bucket.revision = bucket.count + 1, bucket.revision + 1
    if requestMethods then requestMethods.clear(action) end
    if failure.state == "blocked" and Toolkit.restorationFeedback then
        pcall(Toolkit.restorationFeedback, action.character, "UI_PZST_RestorationBlocked", failure.itemType)
    end
    return true
end
-- A source-reviewed restoration producer may ask whether its exact return
-- would duplicate a still-undecided failed episode. This is only a suppression
-- fence: it never waives the loan, publishes Keep intent or executes an item.
local function singletonRestoration(action)
    local groups = action.queueList
    if type(groups) ~= "table" or getmetatable(groups) or type(groups[1]) ~= "table"
        or getmetatable(groups[1]) or type(groups[1].items) ~= "table" or getmetatable(groups[1].items) then return false end
    for key in pairs(groups) do if key ~= 1 then return false end end
    for key in pairs(groups[1].items) do if key ~= 1 then return false end end
    return groups[1].items[1] == action.item
end
local function exactReturnOwner(failure, root)
    local owner = failure.candidate.sourceOwner
    local destination = failure.destination
    if not owner then return type(destination.getContainingItem) == "function" and destination:getContainingItem() == nil end
    local holder = root:getItemById(owner.id)
    if not sameMember(holder, owner) or type(holder.getInventory) ~= "function"
        or holder:getInventory() ~= destination then return false end
    local seen = {}
    for _ = 1, 64 do
        if destination == root then return true end
        if not instanceof(destination, "ItemContainer") or seen[destination]
            or type(destination.getContainingItem) ~= "function" then return false end
        seen[destination] = true
        holder = destination:getContainingItem()
        if not instanceof(holder, "InventoryContainer") or type(holder.getInventory) ~= "function"
            or holder:getInventory() ~= destination or type(holder.getContainer) ~= "function" then return false end
        destination = holder:getContainer()
    end
    return false
end
-- A menu may need to resolve its selection again after an active return.
-- The transfer receipt only starts at perform, so use the queued loan here.
-- This query neither cancels the transfer nor grants credit for its outcome.
function Settlement.activeBorrowedReturn(actor)
    local queue = actor and ISTimedActionQueue.queues[actor]
    local action = queue and queue.current
    if not action or action.Type ~= "ISInventoryTransferAction" or action.character ~= actor
        or action._isAddingActions or queue.queue[1] ~= action or not action.action then return end
    local planned = plannedReturn(action)
    local loan = planned and planned.candidate
    if not loan or loan.plannedReturn ~= action or loan.ambiguous or planned.failure
        or action.toolkitQueueOperation.toolkitCancelled or not borrowingLive(planned.scope)
        or not singletonRestoration(action) or not action:isStarted() then return end
    local root, destination = actor:getInventory(), planned.destination
    local policy = Toolkit.ActionQueuePolicy
    if planned.source ~= root or action.srcContainer ~= root or action.destContainer ~= destination
        or loan.source ~= destination or not policy.isCarriedContainer(destination, actor)
        or not policy.matchesNative(action) or not policy.isOrdinaryTransfer(action) then return end
    local item = root:getItemById(planned.item.id)
    if sameMember(item, planned.item) and item:getContainer() == root
        and (action.item == item or isClient() and sameMember(action.item, planned.item))
        and queue.current == action and queue.queue[1] == action then
        -- A deferred selection may outlive the queue row. Keep its exact
        -- disposition private even if the player dismisses the notice.
        return item, {action = action, destination = destination, failed = function() return planned.failure ~= nil end}
    end
end

function Settlement.returnRestorationBlocked(action)
    local character = action and action.character
    local bucket = character and returnFailures[character]
    local queue = bucket and ISTimedActionQueue.queues[character]
    if not bucket or not queue or queue.character ~= character or not Toolkit.Settings.actionQueue()
        or character:isDead() or getSpecificPlayer(character:getPlayerNum()) ~= character
        or #queue.queue ~= 0 or character:hasTimedActions() or action.action or action.started
        or action.Type ~= "ISInventoryTransferAction" or getmetatable(action) ~= ISInventoryTransferAction
        or not singletonRestoration(action) then return false end
    local root = character:getInventory()
    if action.srcContainer ~= root or action.destContainer == root or not instanceof(action.item, "InventoryItem") then return false end
    for _, failure in ipairs(bucket.entries) do
        if failure.kind == "cleanup-unallocated" then
            local plan = failure.plan
            if plan and plan.failure == failure and failure.state == "blocked" and plan.state == "blocked"
                and plan.queue == queue and plan.generation == (queue.toolkitOperationGeneration or 0)
                and sameMember(action.item, plan.candidate) and root:getItemById(plan.candidate.id) == action.item
                and action.item:getContainer() == root and failure.destination == action.destContainer
                and plan.candidate.phase == "active" and borrowingLive(plan.scope)
                and operationLive(plan.record) and exactReturnOwner(failure, root) then return true end
        elseif failure.kind == "optional-unallocated" then
            local plan = failure.plan
            if plan and plan.failure == failure and failure.state == "blocked" and optionalQueue(plan)
                and optionalItem(plan) == action.item and action.destContainer == plan.destination
                and plan.candidate.phase == "active" and plan.step.state == "earned"
                and not sharedBorrowing(plan.scope, plan.candidate, {remaining = MAX_EXECUTION_BORROWING_WORK})
                and optionalQueue(plan) then return true end
        else
        local planned, candidate, previous = failure.planned, failure.candidate, failure.action
        local step = failure.record.actions[previous]
        local unallocated = failure.reason == "pre-admission" and failure.native == nil
            and previous.action == nil and not previous.started and previous.transactionId == 0
        if action.item == failure.item and action.destContainer == failure.destination
            and failure.state == "blocked" and failure.queue == queue and operationLive(failure.record)
            and (queue.toolkitOperationGeneration or 0) == failure.generation
            and planned.failure == failure and planned.execution == failure.execution
            and step and step.returning == planned and step.state == "blocked"
            and candidate and candidate.phase == "active" and not candidate.ambiguous
            and candidate.step and candidate.step.state == "earned" and candidate.plannedReturn == previous
            and approvedExecutionGuard(failure.execution.guard)
            and (unallocated or failure.native and previous.action == failure.native) and previous.stop == failure.stop
            and previous.onCompleteFunc == failure.complete and previous.toolkitTransferGuard == failure.transferGuard
            and (unallocated or not character:getCharacterActions():contains(failure.native))
            and failure.execution.queue == queue and failure.execution.generation == failure.generation
            and failure.source == root and previous.srcContainer == root
            and previous.destContainer == failure.destination and action.destContainer == failure.destination
            and action.item == failure.item and previous.item == failure.item
            and sameMember(action.item, {id = failure.itemId, fullType = failure.itemType})
            and action.item:getContainer() == root and root:getItemById(failure.itemId) == action.item
            and not action.item:getIsCraftingConsumed() and exactReturnOwner(failure, root)
            and not sharedBorrowing(failure.scope, candidate, {remaining = MAX_EXECUTION_BORROWING_WORK}) then return true end
        end
    end
    return false
end
-- O(1) observation hint, separate from historical UI notices. It performs no
-- item lookup or debt traversal and grants no exact restoration/Keep authority.
function Settlement.hasActiveBlockedReturn(character)
    if not Toolkit.Settings.actionQueue() then return false end
    local bucket = returnFailures[character]
    if not bucket or not bucket.activeCount or bucket.activeCount == 0 then return false end
    local queue = ISTimedActionQueue.queues[character]
    return queue ~= nil and queue == bucket.activeQueue and queue.character == character
        and (queue.toolkitOperationGeneration or 0) == bucket.activeGeneration
        and getSpecificPlayer(character:getPlayerNum()) == character and not character:isDead()
end
function Settlement.blockedReturnInfo(character)
    local bucket = returnFailures[character]
    if not bucket then return end
    return {count = bucket.count, revision = bucket.revision}
end
function Settlement.blockedReturns(character)
    local bucket, result = returnFailures[character], {}
    for _, failure in ipairs(bucket and bucket.entries or {}) do
        result[#result + 1] = {id = failure.id, itemId = failure.itemId, itemType = failure.itemType,
            title = failure.title, reason = failure.reason, state = failure.state}
    end
    return result
end
function Settlement.resetReturnFailures(queue, editorInvalidated)
    if queue then resetOptionalReturns(queue, editorInvalidated) end
    if requestMethods and queue then requestMethods.reset(queue.character) end
    local bucket = queue and returnFailures[queue.character]
    if not bucket then return end
    for _, failure in ipairs(bucket.entries) do
        if failure.queue == queue then failure.state = "revoked" end
    end
    if bucket.activeQueue == queue then bucket.activeCount = 0 end
    bucket.revision = bucket.revision + 1
end
function Settlement.keepReturn(character, id)
    local bucket = returnFailures[character]
    if not bucket or character:isDead() or getSpecificPlayer(character:getPlayerNum()) ~= character then return false, "unavailable" end
    for index, failure in ipairs(bucket.entries) do
        if failure.id == id then
            if failure.keeping then return false, "unavailable" end
            if failure.state == "revoked" then
                -- Explicitly forget historical UI information. No old receipt,
                -- item lookup, retention intent or execution right is revived.
                table.remove(bucket.entries, index)
                local optional = failure.action and optionalGenerated[failure.action]
                if optional then optional.state = "retired"; optionalGenerated[failure.action] = nil end
                bucket.count, bucket.revision = bucket.count - 1, bucket.revision + 1
                return true
            end
            local candidate = failure.candidate
            if not candidate or candidate.phase ~= "active" then return false, "unavailable" end
            if failure.kind == "cleanup-unallocated" then
                if not keepReturnSuccess(character, bucket, index, failure) then return false, "unavailable" end
            elseif failure.kind == "optional-unallocated" then
                if not keepOptionalFailure(failure, character) then return false, "unavailable" end
            else
            local root = character:getInventory()
            local item = root:getItemById(failure.itemId)
            if item ~= failure.item or not sameMember(item, {id=failure.itemId, fullType=failure.itemType})
                or item:getContainer() ~= root then return false, "unavailable" end
            do
                if not operationLive(failure.record) or sharedBorrowing(failure.scope, candidate) then return false, "dependent" end
                -- Publish the same private exact-item retention intent as the
                -- pending-return cross. This never reconstructs or retries work.
                local proof = {action = failure.action, candidate = candidate, scope = failure.scope,
                    record = failure.record, item = item, source = failure.source,
                    destination = failure.destination, used = true, publishing = true}
                local handle = {}; handle[returnWaiverMarker] = function(value)if value == handle then return proof end end
                candidate.phase = "waived"
                local intent = Toolkit.ActionQueueTidyIntent
                if intent and type(intent.keepReturn) == "function" then
                    local ok, kept = pcall(intent.keepReturn, failure.action, handle)
                    proof.publishing = false
                    if not ok or kept ~= true then candidate.phase = "active"; return false, "unavailable" end
                end
            end
            end
            table.remove(bucket.entries, index)
            local optional = failure.action and optionalGenerated[failure.action]
            if optional then optional.state = "retired"; optionalGenerated[failure.action] = nil end
            if bucket.activeQueue == failure.queue and bucket.activeGeneration == failure.generation then
                bucket.activeCount = math.max(0, bucket.activeCount - 1)
            end
            bucket.count, bucket.revision = bucket.count - 1, bucket.revision + 1
            return true
        end
    end
    return false, "unavailable"
end
if Events and Events.OnGameStart then Events.OnGameStart.Add(function()
    returnFailures = {}; optionalPlans, optionalBodies, optionalGenerated = {}, {}, {}
end) end
if Events and Events.OnPlayerDeath then Events.OnPlayerDeath.Add(function(character)
    for pickup, plan in pairs(optionalPlans) do if plan.actor == character then plan.state = "revoked"; optionalPlans[pickup] = nil end end
    for body, plan in pairs(optionalBodies) do if plan.actor == character then plan.state = "revoked"; optionalBodies[body] = nil end end
    for action, plan in pairs(optionalGenerated) do if plan.actor == character then plan.state = "revoked"; optionalGenerated[action] = nil end end
    returnFailures[character] = nil
end) end

-- An earned ground placement may require a native floor pickup before equipment
-- restoration. Observe that cleanup transaction without creating a new borrowing
-- obligation that would put the recovered bag back on the floor.
function Settlement.isCleanupPickup(action)
    local record = action and operation(action.character, action.toolkitQueueOperation)
    local step = record and record.actions[action]
    local planned = step and step.returning
    return step and step.required == true and step.phase == "cleanup" and planned and planned.direction == "pickup"
        and planned.preparation and planned.preparation.state == "earned"
        and action.Type == "ISInventoryTransferAction" and sameMember(action.item, planned.item)
        and action.srcContainer == planned.source and action.destContainer == planned.destination
        and planned.source:getType() == "floor" and planned.destination == record.character:getInventory() or false
end

function Settlement.observeCleanupTransfer(action, parent, displacedBy)
    if not action or action.Type ~= "ISInventoryTransferAction" or not action.item then return false end
    local owner = Cleanup.parent(action, parent)
    local policy = Toolkit.ActionQueuePolicy
    if not owner or not action.srcContainer or action.srcContainer:getType() ~= "floor"
        or action.destContainer ~= action.character:getInventory() or action.item:getContainer() ~= action.srcContainer
        or not policy or not policy.matchesCleanupPickupBinding(action) then return false end
    local preparation
    for _, previous in ipairs(owner.prerequisites or {}) do
        if previous.state == "earned" and previous.phase == "prepare" and previous.preparation
            and previous.action.Type == "ISDropWorldItemAction" and sameMember(action.item, previous.item) then
            preparation = previous; break
        end
    end
    local square = preparation and preparation.preparation.before and preparation.preparation.before.square
    if displacedBy then
        local reservation = owner.reservation
        local equip = stepProof(displacedBy)
        if not reservation or not equip or equip.operation ~= reservation.loan.operation
            or equip.operation.character ~= parent.character or not Settlement.earned(displacedBy)
            or equip.phase ~= 'prepare' or equip.action.Type ~= 'ISEquipWeaponAction' then return false end
        local before = equip.preparation and equip.preparation.before
        local drop = before and before.drop
        if not drop or drop.actor ~= parent.character then return false end
        local item, floor = Toolkit.ActionQueueHeavyPickup.resolveFloor(drop)
        if item ~= action.item or floor ~= action.srcContainer then return false end
        preparation, square = equip, drop.square
    end
    local world = action.item:getWorldItem()
    if not preparation or not square or not world or world:getItem() ~= action.item or world:getSquare() ~= square
        or not square:getWorldObjects():contains(world) then return false end
    local existing = owner.operation.actions[action]
    if (existing and existing.returning) or not Cleanup.attached(owner, action) then return false end
    Toolkit.BulkActions.guardTransfer(action)
    local scope = Settlement.deferred(action.character, action.toolkitQueueOperation)
    local step = Cleanup.inherit(owner, action)
    if not step then return false end
    local token = owner.operation.token
    local obligation = {token = token}
    obligation[obligationScope] = function(value) if value == obligation then return scope, token, "pickup" end end
    step.returning = {obligation = obligation, item = step.item, direction = "pickup", preparation = preparation,
        source = action.srcContainer, destination = action.destContainer}
    return true, step.handle
end

local function returnProvider()
    local getter = getActivatedMods
    return function()
        if type(getter) ~= "function" or P4TidyUpMeister ~= nil or getActivatedMods ~= getter then return false end
        local ok, mods = pcall(getter)
        if not ok or not mods or type(mods.contains) ~= "function" then return false end
        local checked, selected = pcall(mods.contains, mods, "P4TidyUpMeister")
        return checked and selected == false and getActivatedMods == getter and P4TidyUpMeister == nil
    end
end

local returnBatch = {}
function returnBatch.borrowedSteps(handles, minimum)
    if type(handles) ~= "table" or getmetatable(handles) ~= nil then return end
    local size, steps, seen = #handles, {}, {}
    if size < minimum or size > MAX_EXECUTION_MEMBERS then return end
    for key in pairs(handles) do
        if type(key) ~= "number" or key % 1 ~= 0 or key < 1 or key > size then return end
    end
    for index = 1, size do
        local step = stepProof(handles[index])
        if not step or seen[step] or index > 1 and step.operation ~= steps[1].operation then return end
        steps[index], seen[step] = step, true
    end
    return steps
end
function returnBatch.ownedReservation(owner, reservation)
    if owner.reservation == reservation then return true end
    for _, current in ipairs(owner.reservations or {}) do if current == reservation then return true end end
    return false
end
function returnBatch.releaseReservation(owner, reservation)
    if owner.reservation == reservation then owner.reservation = nil; return end
    for index, current in ipairs(owner.reservations or {}) do
        if current == reservation then table.remove(owner.reservations, index); break end
    end
    if owner.reservations and #owner.reservations == 0 then owner.reservations = nil end
end

-- A pending claim changes no queue or item. Cancellation can hand off this
-- exact paid pickup only if its original command actually survives the edit.
function returnBatch.claimBorrowedReturns(action, loans, batch)
    local record = loans[1].operation
    local owner = record.actions[action]
    if not owner or owner.phase ~= "cleanup" or owner.kind ~= "ISQueueActionsAction"
        or not owner.prerequisites or #owner.prerequisites ~= #loans or owner.returnClaim or owner.returnClaims then return false end
    local bindings = {}
    for index, loan in ipairs(loans) do
        local binding = loan.borrowing
        if not binding or binding.candidate.step ~= loan or record.actions[loan.action] ~= loan
            or owner.prerequisites[index] ~= loan or binding.candidate.returnClaim then return false end
        bindings[index] = binding
    end
    local ops, provider = Toolkit.ActionQueueOperations, returnProvider()
    local matches = ops and ops.isCommand
    if not executionProof.closure(matches, "ActionQueueOperations.lua") or not provider()
        or not operationLive(record) or not matches(action) then return false end
    local watch = executionProof.captureBindings({
        {owner=action, keys={"character","Type","toolkitQueueCommand","addActionsFunction","args","start","waitToStart",
            "stop","perform","complete","onStartFunc","onCompleteFunc","onCancelFunc"}},
        {owner=action.toolkitQueueCommand, exact=true}, {owner=action.args, exact=true},
        {owner=Toolkit, keys={"ActionQueueOperations"}}, {owner=ops, keys={"isCommand"}},
    })
    if not watch or Toolkit.ActionQueueOperations ~= ops or ops.isCommand ~= matches or not matches(action)
        or not watch() or action.character ~= record.character or action.toolkitQueueOperation ~= record.token
        or owner.started or action.started or action.action or record.settlement
        or owner.returnClaim or owner.returnClaims then return false end
    local claims = {}
    for index, loan in ipairs(loans) do
        local binding = bindings[index]
        if loan.borrowing ~= binding or binding.candidate.step ~= loan or binding.candidate.returnClaim
            or owner.prerequisites[index] ~= loan or record.actions[loan.action] ~= loan then return false end
        claims[index] = {loan=loan, provider=provider, source=function() return matches(action) and watch() end}
    end
    if batch then owner.returnClaims = claims else owner.returnClaim = claims[1] end
    for index, binding in ipairs(bindings) do binding.candidate.returnClaim = claims[index] end
    return true
end
function Settlement.claimBorrowedReturn(action, handle)
    local loan = stepProof(handle)
    return loan and returnBatch.claimBorrowedReturns(action, {loan}, false) or false
end
-- Multi-loan ownership is explicit and atomic; repeated singleton calls still
-- cannot turn one command into an ambiguous owner of several loans.
function Settlement.claimBorrowedReturns(action, handles)
    local loans = returnBatch.borrowedSteps(handles, 2)
    return loans and returnBatch.claimBorrowedReturns(action, loans, true) or false
end

local function reserveReturn(owner, claim, scope, candidate, expansion, batch)
    local record, queue = owner.operation, owner.operation.queue
    local reservation = {candidate=candidate, scope=scope, loan=claim.loan, record=record,
        actor=record.character, queue=queue, list=queue.queue, generation=queue.toolkitOperationGeneration or 0,
        provider=claim.provider, expansion=expansion, claim=claim, state="reserved"}
    if batch then
        owner.reservations = owner.reservations or {}
        owner.reservations[#owner.reservations + 1] = reservation
    else owner.reservation = reservation end
    candidate.returnSuccess = reservation
    expansion[cleanupWatchMarker], cleanupContinuationsIssued = true, true
    return reservation
end

-- A prior command claim becomes fallback debt ownership only inside its actual
-- earned cleanup expansion. Enrollment replaces this reservation; an empty or
-- unavailable expansion leaves it for the existing completion/debt gate.
function returnBatch.reserveClaimedReturn(expansion, loan, index)
    local binding = loan and loan.borrowing
    local candidate, scope = binding and binding.candidate, binding and binding.scope
    local record = expansion and operation(expansion.character, expansion.toolkitQueueOperation)
    local owner = record and record.actions[expansion]
    if not candidate or not owner then return false end
    local queue, reservation = record.queue, candidate.returnSuccess
    if reservation and not returnBatch.ownedReservation(owner, reservation) then return false end
    local claim
    if index then
        claim = owner.returnClaims and owner.returnClaims[index]
    elseif not owner.returnClaims then
        claim = reservation and reservation.claim or owner.returnClaim
    end
    if not claim or claim.loan ~= loan or candidate.returnClaim ~= claim
        or reservation and reservation.claim ~= claim then return false end
    local function current()
        return record.actions[expansion] == owner and expansion.character == record.character
            and expansion.toolkitQueueOperation == record.token and owner.phase == "cleanup"
            and owner.kind == "ISQueueActionsAction" and owner.started and expansion._isAddingActions == true
            and expansion.action ~= nil and expansion.action:getTable() == expansion
            and ISTimedActionQueue.queues[record.character] == queue and queue.character == record.character
            and queue.current == expansion and queue.queue[1] == expansion
            and loan.state == "earned" and candidate.step == loan and loan.borrowing == binding
            and candidate.returnClaim == claim and candidate.phase == "active" and not candidate.ambiguous
            and not candidate.returning and not candidate.plannedReturn
    end
    if not current() then return false end
    if reservation then
        if candidate.returnSuccess ~= reservation or reservation.state ~= "reserved" or reservation.failure
            or reservation.loan ~= loan or reservation.scope ~= scope or reservation.candidate ~= candidate
            or reservation.record ~= record or reservation.expansion ~= expansion
            or reservation.queue ~= queue or reservation.list ~= queue.queue
            or reservation.generation ~= (queue.toolkitOperationGeneration or 0) then return false end
    elseif candidate.returnSuccess ~= nil
        or loan.operation ~= record or record.actions[loan.action] ~= loan then return false end
    local list, generation = queue.queue, queue.toolkitOperationGeneration or 0
    local unchanged = executionProof.captureBindings({{owner=expansion, exact=true}})
    if not unchanged or not operationLive(record) or not operationLive(loan.operation) or not borrowingLive(scope)
        or not requiredCleanup(expansion, true) or not claim.provider() or not claim.source()
        or not current() or queue.queue ~= list or (queue.toolkitOperationGeneration or 0) ~= generation
        or reservation and not returnBatch.ownedReservation(owner, reservation)
        or candidate.returnSuccess ~= reservation or not unchanged() then return false end
    if index then
        return {owner=owner, claim=claim, scope=scope, candidate=candidate, reservation=reservation, unchanged=unchanged}
    end
    if not reservation then reserveReturn(owner, claim, scope, candidate, expansion, false) end
    return true
end
function Settlement.reserveClaimedReturn(expansion, handle)
    return returnBatch.reserveClaimedReturn(expansion, stepProof(handle))
end

-- The complete ordered claim is required even if only some pickups earned
-- a return. Reject a different list before invoking any member's provider.
function returnBatch.orderedClaims(expansion, handles)
    local loans = returnBatch.borrowedSteps(handles, 2)
    local record = loans and expansion and operation(expansion.character, expansion.toolkitQueueOperation)
    local owner = record and record.actions[expansion]
    local claims = owner and owner.returnClaims
    if not claims or #claims ~= #loans then return end
    for index, loan in ipairs(loans) do
        if claims[index].loan ~= loan then return end
    end
    return owner, loans
end

-- Inspection and source checks can reenter the queue. Check the original
-- expansion again after those callbacks, before publishing any batch state.
function returnBatch.current(owner, list, generation, native)
    local record, parent = owner.operation, owner.action
    local queue = record.queue
    return queue.queue == list and (queue.toolkitOperationGeneration or 0) == generation
        and queue.character == record.character and record.actions[parent] == owner
        and Cleanup.parentAttached(owner) and parent._isAddingActions == true
        and native ~= nil and parent.action == native
end

function Settlement.reserveClaimedReturns(expansion, handles)
    local owner, loans = returnBatch.orderedClaims(expansion, handles)
    if not owner then return false end
    local queue, staged = owner.operation.queue, {}
    local list, generation, native = queue.queue, queue.toolkitOperationGeneration or 0, expansion.action
    for index, loan in ipairs(loans) do
        local proof = returnBatch.reserveClaimedReturn(expansion, loan, index)
        if not proof or proof.owner ~= owner then return false end
        staged[index] = proof
    end
    for index, proof in ipairs(staged) do
        if owner.returnClaims[index] ~= proof.claim or proof.candidate.returnSuccess ~= proof.reservation
            or not proof.unchanged() then return false end
    end
    if not returnBatch.current(owner, list, generation, native) then return false end
    for _, proof in ipairs(staged) do
        if not proof.reservation then reserveReturn(owner, proof.claim, proof.scope, proof.candidate, expansion, true) end
    end
    return true
end

-- Enroll only inside the actual, already-owned cleanup expansion. A retained
-- cancellation command gets a fresh operation; old sibling effect handles must
-- never be migrated into this one. This association grants no hand admission,
-- queue editing, native retry or independent editor-disabled ownership. The
-- optional third argument binds one exact never-issued return command as well;
-- two-argument callers retain the return-construction gate alone.
function returnBatch.stageBorrowedReturnSuccess(handle, prerequisites, continuation)
    if type(prerequisites) ~= "table" or getmetatable(prerequisites) ~= nil then return false end
    local size, previous, seen = #prerequisites, {}, {}
    if size == 0 or size > MAX_EXECUTION_MEMBERS then return false end
    for key in pairs(prerequisites) do
        if type(key) ~= "number" or key % 1 ~= 0 or key < 1 or key > size then return false end
    end
    for index = 1, size do
        local prerequisite = stepProof(prerequisites[index])
        if not prerequisite or seen[prerequisite] then return false end
        seen[prerequisite], previous[index] = true, prerequisite
    end
    local step = stepProof(handle)
    local binding = step and step.borrowing
    local candidate, scope = binding and binding.candidate, binding and binding.scope
    if not candidate then return false end
    local reservation = candidate.returnSuccess
    if reservation and (not reservation.expansion or reservation.state ~= "reserved"
        or reservation.expansion ~= scope.queue.current or reservation.failure
        or not reservation.claim.source()) then return false end
    candidate.returnSuccess = returnSuccessEnrolling
    local ok, accepted = pcall(function()
        if not operationLive(step.operation) or not borrowingLive(scope) or candidate.phase ~= "active" or candidate.ambiguous
            or candidate.returning or candidate.plannedReturn then return false end
        local queue, actor = scope.queue, scope.character
        local parent = queue and queue.current
        local record = parent and operation(actor, parent.toolkitQueueOperation)
        local owner = record and record.actions[parent]
        if reservation and (reservation.record ~= record or reservation.expansion ~= parent
            or not owner or not returnBatch.ownedReservation(owner, reservation) or not reservation.claim.source()) then return false end
        if not owner or queue.queue[1] ~= parent or parent.character ~= actor
            or parent.Type ~= "ISQueueActionsAction" or not requiredCleanup(parent, true) then return false end
        if not Cleanup.dependsOn(owner, step) then return false end
        local provider = reservation and reservation.provider or returnProvider()
        for _, prerequisite in ipairs(previous) do
            if prerequisite == owner or prerequisite.operation ~= record or prerequisite.phase ~= "cleanup"
                or not prerequisite.preparation or not prerequisite.preparation.requireEffect
                or prerequisite.borrowing or prerequisite.returning or prerequisite.started
                or prerequisite.action.action or prerequisite.action.started
                or prerequisite.action.toolkitQueueOperation ~= record.token then return false end
        end
        local continuationStep, commandOwner, commandMatches
        if continuation ~= nil then
            continuationStep = record.actions[continuation]
            commandOwner = Toolkit.ActionQueueOperations
            commandMatches = commandOwner and commandOwner.isCommand
            if not continuationStep or continuationStep == owner or seen[continuationStep]
                or continuationStep.operation ~= record or continuationStep.phase ~= "cleanup"
                or continuationStep.kind ~= "ISQueueActionsAction" or continuationStep.started
                or continuation.action or continuation.started or continuation.toolkitQueueOperation ~= record.token
                or type(commandMatches) ~= "function" or not commandMatches(continuation)
                or not executionProof.closure(commandMatches, "ActionQueueOperations.lua")
                or not requiredCleanup(continuation, true) then return false end
        end
        local specifications = {{owner=candidate, exact=true}}
        if continuation then specifications[#specifications+1] = {owner=continuation, exact=true} end
        for _, prerequisite in ipairs(previous) do
            specifications[#specifications+1] = {owner=prerequisite.action, exact=true}
        end
        local watch = executionProof.captureBindings(specifications)
        if not watch then return false end
        if not provider() or queue.current ~= parent or queue.queue[1] ~= parent
            or operation(actor, parent.toolkitQueueOperation) ~= record or not requiredCleanup(parent, true)
            or candidate.returnSuccess ~= returnSuccessEnrolling or candidate.phase ~= "active" or candidate.returning or candidate.plannedReturn then return false end
        -- Metadata callbacks may mutate public action fields or the caller array;
        -- only the frozen private steps above can become this exact loan's gate.
        for _, prerequisite in ipairs(previous) do
            if record.actions[prerequisite.action] ~= prerequisite or prerequisite.operation ~= record
                or prerequisite.phase ~= "cleanup" or prerequisite.started or prerequisite.action.action
                or prerequisite.action.started or prerequisite.action.toolkitQueueOperation ~= record.token
                or not prerequisite.preparation or not prerequisite.preparation.requireEffect
                or not preparationGuard(prerequisite.action) then return false end
        end
        if not provider() or queue.current ~= parent or queue.queue[1] ~= parent
            or operation(actor, parent.toolkitQueueOperation) ~= record or not operationLive(step.operation)
            or not borrowingLive(scope) or candidate.returnSuccess ~= returnSuccessEnrolling then return false end
        if reservation and (not reservation.claim.source() or not returnBatch.ownedReservation(owner, reservation)) then return false end
        if not watch() or queue.current ~= parent or queue.queue[1] ~= parent
            or candidate.returnSuccess ~= returnSuccessEnrolling or candidate.phase ~= "active"
            or candidate.ambiguous or candidate.returning or candidate.plannedReturn then return false end
        for _, prerequisite in ipairs(previous) do
            if prerequisite.returnSuccessPlans and #prerequisite.returnSuccessPlans >= MAX_RETURN_FAILURES then return false end
        end
        local plan = {candidate = candidate, scope = scope, loan = step, record = record,
            actor = actor, queue = queue, list = queue.queue, generation = queue.toolkitOperationGeneration or 0,
            previous = previous, provider = provider, state = "pending"}
        local entry
        if continuation then
            if continuationStep.returnContinuation then return false end
            entry = {action=continuation, step=continuationStep, record=record, plan=plan,
                queue=queue, list=queue.queue, actor=actor, token=record.token,
                generation=queue.toolkitOperationGeneration or 0, commands=commandOwner, matches=commandMatches,
                callback=continuation.addActionsFunction, args=continuation.args}
            entry.sourceWatch = executionProof.captureBindings({
                {owner=continuation, keys={"character","toolkitQueueOperation","addActionsFunction","args","toolkitQueueCommand",
                    "start","waitToStart","stop","perform","complete","onStartFunc","onCancelFunc","onCompleteFunc"}},
                {owner=continuation.toolkitQueueCommand, exact=true},
                {owner=commandOwner, keys={"isCommand"}}, {owner=Toolkit, keys={"ActionQueueOperations"}},
            })
            if not entry.sourceWatch then return false end
        end
        local parentWatch = executionProof.captureBindings({{owner=parent, exact=true}})
        if not parentWatch then return false end
        return {plan=plan, entry=entry, owner=owner, parent=parent, reservation=reservation,
            watch=watch, parentWatch=parentWatch, binding=binding}
    end)
    if not ok or type(accepted) ~= "table" then
        if candidate.returnSuccess == returnSuccessEnrolling then candidate.returnSuccess = reservation end
        return false
    end
    return accepted
end
function returnBatch.publishReturnContinuation(entry, plans)
    if not entry then return end
    entry.plans = plans
    entry.step.returnContinuation = entry
    local capsule = {}
    capsule[cleanupContinuationMarker] = function(challenge)
        if challenge == cleanupContinuationMarker then return entry end
    end
    entry.action[cleanupContinuationMarker] = capsule
    cleanupContinuationsIssued = true
end
function returnBatch.publishBorrowedReturnSuccess(staged)
    local plan, reservation, owner = staged.plan, staged.reservation, staged.owner
    local candidate, previous = plan.candidate, plan.previous
    candidate.returnSuccess = plan
    if reservation then returnBatch.releaseReservation(owner, reservation) end
    for _, prerequisite in ipairs(previous) do
        prerequisite.returnSuccessPlans = prerequisite.returnSuccessPlans or {}
        prerequisite.returnSuccessPlans[#prerequisite.returnSuccessPlans + 1] = plan
        if prerequisite.preparation.sourceGuard then
            prerequisite.action[cleanupWatchMarker] = true
            if prerequisite.preparation.admit then Cleanup.enableAdmission(prerequisite) end
            cleanupFailureIssued = true
        end
    end
end
function returnBatch.stagedReturnCurrent(staged)
    local plan, owner = staged.plan, staged.owner
    return staged.watch() and staged.parentWatch()
        and (not staged.entry or staged.entry.sourceWatch())
        and plan.candidate.returnSuccess == returnSuccessEnrolling
        and plan.loan.borrowing == staged.binding and staged.binding.candidate == plan.candidate
        and plan.candidate.phase == "active" and not plan.candidate.ambiguous
        and not plan.candidate.returning and not plan.candidate.plannedReturn
        and plan.queue.current == staged.parent and plan.list[1] == staged.parent
        and plan.queue.queue == plan.list and ISTimedActionQueue.queues[plan.actor] == plan.queue
        and (plan.queue.toolkitOperationGeneration or 0) == plan.generation
        and plan.record.actions[staged.parent] == owner
        and (not staged.reservation or returnBatch.ownedReservation(owner, staged.reservation))
        and (not staged.entry or not staged.entry.step.returnContinuation)
end
function returnBatch.restoreStagedReturns(staged)
    for _, proof in ipairs(staged) do
        if proof.plan.candidate.returnSuccess == returnSuccessEnrolling then
            proof.plan.candidate.returnSuccess = proof.reservation
        end
    end
end
function Settlement.requireBorrowedReturnSuccess(...)
    if select('#', ...) ~= 2 and select('#', ...) ~= 3 then return false end
    local staged = returnBatch.stageBorrowedReturnSuccess(...)
    if not staged then return false end
    if not returnBatch.stagedReturnCurrent(staged) then returnBatch.restoreStagedReturns({staged}); return false end
    returnBatch.publishReturnContinuation(staged.entry)
    returnBatch.publishBorrowedReturnSuccess(staged)
    return true
end
-- One source-owned command may depend on an explicitly complete set of loans.
-- Every candidate and effect is validated before any capability is published.
function Settlement.requireBorrowedReturnsSuccess(handles, prerequisites, continuation)
    local loans = returnBatch.borrowedSteps(handles, 2)
    if not loans or continuation == nil then return false end
    local effects = returnBatch.borrowedSteps(prerequisites, 1)
    if not effects then return false end
    local frozen = {}
    for index, effect in ipairs(effects) do frozen[index] = effect.handle end
    local staged, plans = {}, {}
    for index, loan in ipairs(loans) do
        local proof = returnBatch.stageBorrowedReturnSuccess(loan.handle, frozen, continuation)
        if not proof then returnBatch.restoreStagedReturns(staged); return false end
        staged[index], plans[index] = proof, proof.plan
    end
    local owner, record = staged[1].owner, staged[1].plan.record
    local accepted = #owner.prerequisites == #loans
    for index, proof in ipairs(staged) do
        local continuationStep = proof.entry and proof.entry.step
        accepted = accepted and proof.owner == owner and proof.plan.record == record
            and proof.plan.loan.operation == loans[1].operation
            and owner.prerequisites[index] == loans[index]
            and continuationStep and continuationStep.prerequisites
            and #continuationStep.prerequisites == #loans
            and continuationStep.prerequisites[index] == loans[index]
            and returnBatch.stagedReturnCurrent(proof)
    end
    for _, effect in ipairs(effects) do
        accepted = accepted and #(effect.returnSuccessPlans or {}) + #staged <= MAX_RETURN_FAILURES
    end
    if not accepted then returnBatch.restoreStagedReturns(staged); return false end
    returnBatch.publishReturnContinuation(staged[1].entry, plans)
    for _, proof in ipairs(staged) do returnBatch.publishBorrowedReturnSuccess(proof) end
    return true
end

returnSuccessBlocked = function(plan, reason, terminal)
    if plan.state == "retired" then return false end
    if plan.failure then
        -- A stop may publish debt while its exact Host terminal is still in
        -- flight. Refine that same visible notice only at the authenticated
        -- terminal boundary; this neither republishes nor retires an outcome.
        if terminal == true and reason == "cleanup-outcome" and plan.failure.reason == "cleanup-unresolved" then
            local failure = plan.failure
            local live = operationLive(plan.record) and operationLive(plan.loan.operation) and borrowingLive(plan.scope)
            if plan.state == "retired" then return false end
            local bucket = returnFailures[plan.actor]
            if live and bucket and plan.failure == failure and failure.state == "blocked" and plan.state == "blocked"
                and failure.plan == plan and failure.candidate == plan.candidate and plan.candidate.returnSuccess == plan
                and plan.candidate.phase == "active" and not plan.candidate.ambiguous
                and ISTimedActionQueue.queues[plan.actor] == plan.queue and plan.queue.character == plan.actor
                and plan.queue.queue == plan.list and (plan.queue.toolkitOperationGeneration or 0) == plan.generation then
                for _, entry in ipairs(bucket.entries) do
                    if entry == failure then
                        failure.reason = reason
                        bucket.revision = bucket.revision + 1
                        break
                    end
                end
            end
        end
        plan.state = "blocked"
        return true
    end
    plan.state = "blocked"
    local liveOwner = ISTimedActionQueue.queues[plan.actor] == plan.queue
        and plan.queue.queue == plan.list and (plan.queue.toolkitOperationGeneration or 0) == plan.generation
        and operationLive(plan.record) and operationLive(plan.loan.operation) and borrowingLive(plan.scope)
    liveOwner = liveOwner and ISTimedActionQueue.queues[plan.actor] == plan.queue
        and plan.queue.queue == plan.list and (plan.queue.toolkitOperationGeneration or 0) == plan.generation
    -- Fetch the current bucket AFTER callback-bearing owner checks. A reset
    -- during validation must not publish into a detached historical bucket.
    local bucket = returnFailures[plan.actor]
    if not bucket then bucket = {count = 0, revision = 0, entries = {}, queue = plan.queue}; returnFailures[plan.actor] = bucket end
    if bucket.count >= MAX_RETURN_FAILURES then return false end
    -- Historical unpaid identity survives missing/moved replicas. This notice
    -- grants no effect or Keep authority; Keep resolves the current exact item.
    failureSerial = failureSerial + 1
    local failure = {kind = "cleanup-unallocated", id = failureSerial, plan = plan,
        candidate = plan.candidate, scope = plan.scope, record = plan.record,
        queue = plan.queue, generation = plan.generation, itemId = plan.candidate.id,
        itemType = plan.candidate.fullType, source = plan.candidate.destination,
        destination = plan.candidate.source, title = plan.candidate.fullType, reason = reason, state = liveOwner and "blocked" or "revoked"}
    plan.state, plan.failure = "blocked", failure
    bucket.entries[#bucket.entries + 1] = failure
    if liveOwner then
        if bucket.activeQueue ~= plan.queue or bucket.activeGeneration ~= plan.generation then
            bucket.activeQueue, bucket.activeGeneration, bucket.activeCount = plan.queue, plan.generation, 0
        end
        bucket.activeCount = bucket.activeCount + 1
    end
    bucket.count, bucket.revision = bucket.count + 1, bucket.revision + 1
    if failure.state == "blocked" and Toolkit.restorationFeedback then
        pcall(Toolkit.restorationFeedback, plan.actor, "UI_PZST_RestorationBlocked", failure.itemType)
    end
    return true
end
local function inspectReturnSuccess(plan)
    if plan.expansion or plan.state == "blocked" or plan.state == "retired" then return "blocked" end
    local function current()
        return plan.candidate.returnSuccess == plan and ISTimedActionQueue.queues[plan.actor] == plan.queue
            and plan.queue.character == plan.actor and plan.queue.queue == plan.list
            and (plan.queue.toolkitOperationGeneration or 0) == plan.generation
            and operationLive(plan.record) and operationLive(plan.loan.operation) and borrowingLive(plan.scope)
            and plan.candidate.phase == "active" and not plan.candidate.ambiguous and plan.provider()
    end
    if not current() then returnSuccessBlocked(plan, "cleanup-owner"); return "blocked" end
    local waiting = false
    for _, prerequisite in ipairs(plan.previous) do
        if prerequisite.operation ~= plan.record or plan.record.actions[prerequisite.action] ~= prerequisite
            or prerequisite.action.toolkitQueueOperation ~= plan.record.token or prerequisite.phase ~= "cleanup"
            or not prerequisite.preparation or not prerequisite.preparation.requireEffect
            or not preparationGuard(prerequisite.action) then
            returnSuccessBlocked(plan, "cleanup-source"); return "blocked"
        end
        local state = preparationState(prerequisite)
        if prerequisite.state ~= "earned" then
            local native = prerequisite.action.action
            local stopped = prerequisite.started and native and not plan.actor:getCharacterActions():contains(native)
                and not prerequisite.preparation.finished
            if state == "failed" or state == "ready" and prerequisite.started or stopped then
                returnSuccessBlocked(plan, "cleanup-outcome"); return "blocked"
            end
            waiting = true
        end
    end
    if not current() then returnSuccessBlocked(plan, "cleanup-owner"); return "blocked" end
    return waiting and "waiting" or "earned"
end

keepReturnSuccess = function(character, bucket, index, failure)
    if failure.keeping then return false end
    failure.keeping = true
    local ok, accepted = pcall(function()
        local plan, candidate = failure.plan, failure.candidate
        local function current()
            return plan and plan.failure == failure and plan.state == "blocked" and failure.state == "blocked"
                and candidate == plan.candidate and candidate.returnSuccess == plan and candidate.phase == "active"
                and not candidate.returning and not candidate.plannedReturn and not candidate.ambiguous
                and returnFailures[character] == bucket and bucket.entries[index] == failure
                and ISTimedActionQueue.queues[character] == plan.queue and plan.queue.character == character
                and plan.queue.queue == plan.list and (plan.queue.toolkitOperationGeneration or 0) == plan.generation
        end
        if not current() or not plan.provider() or not operationLive(plan.record) or not borrowingLive(plan.scope) then return false end
        local root = character:getInventory()
        local item = root:getItemById(failure.itemId)
        if not sameMember(item, candidate) or item:getContainer() ~= root
            or root ~= candidate.destination or sharedBorrowing(plan.scope, candidate, {remaining=MAX_EXECUTION_BORROWING_WORK}) then return false end
        if not operationLive(plan.record) or not borrowingLive(plan.scope) or not plan.provider() then return false end
        -- No callback or item getter follows this final private identity check.
        if not current() then return false end
        candidate.phase, plan.state = "waived", "retired"
        return true
    end)
    failure.keeping = nil
    return ok and accepted == true
end

returnSuccessState = function(plan)
    if plan == returnSuccessEnrolling or plan.evaluating then return "busy" end
    plan.evaluating = true
    local ok, state = pcall(inspectReturnSuccess, plan)
    plan.evaluating = nil
    if not ok then returnSuccessBlocked(plan, "cleanup-source"); return "blocked" end
    return state
end

local function cleanupContinuation(action)
    if not cleanupContinuationsIssued or type(action) ~= "table"
        or retainedBindingSource.raw(action, cleanupContinuationMarker) == nil then return end
    local capsule = executionProof.own(action, cleanupContinuationMarker)
    if capsule == nil then return end
    if type(capsule) ~= "table" or getmetatable(capsule) ~= nil then return false end
    local seal = rawget(capsule, cleanupContinuationMarker)
    -- Uncached filename proof: SourceProof's bounded static callback cache
    -- must not retain per-command capsules and their actor/queue references.
    if not settlementSealTrusted(capsule, cleanupContinuationMarker, seal)
        or executionProof.own(action, cleanupContinuationMarker) ~= capsule then return false end
    local ok, entry = pcall(seal, cleanupContinuationMarker)
    if not ok or type(entry) ~= "table" or entry.action ~= action then return false end
    return entry
end
local function continuationSource(entry)
    local action, record, queue = entry.action, entry.record, entry.queue
    local function current()
        return entry.sourceWatch() and ISTimedActionQueue.queues[entry.actor] == queue and queue.character == entry.actor
            and queue.queue == entry.list and (queue.toolkitOperationGeneration or 0) == entry.generation
            and action.character == entry.actor and action.toolkitQueueOperation == entry.token
            and record.actions[action] == entry.step and entry.step.returnContinuation == entry
            and Toolkit.ActionQueueOperations == entry.commands and entry.commands.isCommand == entry.matches
            and action.addActionsFunction == entry.callback and action.args == entry.args
    end
    if not current() then return false end
    local ok, accepted = pcall(function() return operationLive(record) and entry.matches(action) end)
    -- The native callback and its public command record can be changed together
    -- during a getter. Finish with the original callback-free owned bindings.
    return ok and accepted == true and current()
end
function returnBatch.continuationPlans(entry)
    return entry.plans or {entry.plan}
end
function returnBatch.continuationEarned(entry)
    local earned = true
    for _, plan in ipairs(returnBatch.continuationPlans(entry)) do
        if returnSuccessState(plan) ~= "earned" then earned = false end
    end
    return earned
end
function returnBatch.blockContinuation(entry)
    local published = true
    for _, plan in ipairs(returnBatch.continuationPlans(entry)) do
        local waived = plan.state == "retired" and plan.candidate.phase == "waived"
            and plan.failure and plan.failure.plan == plan and plan.failure.candidate == plan.candidate
        if not waived and not returnSuccessBlocked(plan, "cleanup-unresolved") then published = false end
    end
    return published
end
local advanceSharedTool = sharedTool and sharedTool.beforeAdvance
function Settlement.advanceCleanupReturns(queue, current)
    local fishing=Toolkit.ActionQueueFishingRestoration
    if fishing and executionProof.closure(fishing.beforeAdvance,"ActionQueueFishingRestoration.lua")then
        fishing.beforeAdvance(queue,current)
    end
    if advanceSharedTool and queue and queue.queue[3] and queue.queue[2].Type == 'ISQueueActionsAction' then
        advanceSharedTool(queue, current)
    end
    if not cleanupContinuationsIssued then return true end
    if not queue or queue.current ~= current or queue.queue[1] ~= current then return false end
    if current and retainedBindingSource.raw(current, cleanupWatchMarker) == true then
        local record = operation(current.character, current.toolkitQueueOperation)
        local owner = record and record.actions[current]
        local reservations = owner and (owner.reservations or owner.reservation and {owner.reservation})
        if reservations then
            for _, reservation in ipairs(reservations) do
                if reservation.candidate.returnSuccess ~= reservation then return false end
                if reservation.state ~= "retired" and not returnSuccessBlocked(reservation, "cleanup-unresolved") then
                    owner.heldCleanupAdvance = true
                    return false
                end
            end
            owner.reservation, owner.reservations = nil, nil
            Settlement.completeCancellation(queue, current)
        end
    end
    for _ = 1, MAX_EXECUTION_MEMBERS do
        local action = queue.queue[2]
        local entry = cleanupContinuation(action)
        if entry == nil then return true end
        if not entry or entry.queue ~= queue or entry.list ~= queue.queue or action.action or action.started then return false end
        if not continuationSource(entry) then return false end
        if returnBatch.continuationEarned(entry) then
            if not continuationSource(entry) then return false end
            return queue.current == current and queue.queue[1] == current and queue.queue[2] == action
                and queue.queue == entry.list and not action.action and not action.started
        end
        if not returnBatch.blockContinuation(entry) then
            local record = operation(current.character, current.toolkitQueueOperation)
            local step = record and record.actions[current]
            if step then step.heldCleanupAdvance = true; current[cleanupWatchMarker] = true end
            return false
        end
        if not continuationSource(entry) then return false end
        if queue.current ~= current or queue.queue[1] ~= current or queue.queue ~= entry.list
            or queue.queue[2] ~= action or action.action or action.started then return false end
        -- This exact never-issued command owns only the dependent continuation.
        -- Retire it without a constructor, native allocation or user callback.
        table.remove(queue.queue, 2)
        Toolkit.ActionQueueAcknowledgements.retireEditorMember(queue, action)
        entry.retired = true
    end
    if cleanupContinuation(queue.queue[2]) == nil then return true end
    local record = operation(current.character, current.toolkitQueueOperation)
    local step = record and record.actions[current]
    if step then step.heldCleanupAdvance = true; current[cleanupWatchMarker] = true end
    return false
end
function Settlement.beginCleanupContinuation(action)
    local entry = cleanupContinuation(action)
    if entry == nil then return false end
    if not entry or entry.retired or action.action or action.started or not continuationSource(entry)
        or entry.queue.current ~= action or entry.list[1] ~= action then return true, false end
    if not returnBatch.continuationEarned(entry) then
        returnBatch.blockContinuation(entry)
        return true, false
    end
    return true, continuationSource(entry) and entry.queue.current == action and entry.list[1] == action
end
-- A stale capsule must suppress begin even after its cleanup has retired.
function Settlement.beginCleanupEffect(action)
    if not Cleanup.admissionIssued then return false end
    local capsule = type(action) == "table" and retainedBindingSource.raw(action, cleanupAdmissionMarker)
    if capsule == nil then return false end
    if type(capsule) ~= "table" or getmetatable(capsule) ~= nil then return true, false end
    local seal = rawget(capsule, cleanupAdmissionMarker)
    if not settlementSealTrusted(capsule, cleanupAdmissionMarker, seal) then return true, false end
    local opened, step = pcall(seal, cleanupAdmissionMarker)
    if not opened or type(step) ~= "table" or step.action ~= action then return true, false end
    local record, watch = step.operation, step.preparation
    local queue, actor = record.queue, record.character
    local list, generation = queue.queue, queue.toolkitOperationGeneration or 0
    local function current()
        return rawget(action, cleanupAdmissionMarker) == capsule and record.actions[action] == step
            and step.preparation == watch and step.phase == "cleanup" and (step.returnSuccessPlans or watch.equipmentAdmission)
            and watch.sourceGuard and watch.admit and not step.started and not watch.started
            and not action.started and not action.action and action.character == actor
            and action.toolkitQueueOperation == record.token and not record.token.toolkitCancelled and action.Type == step.kind
            and ISTimedActionQueue.queues[actor] == queue and queue.character == actor
            and queue.current == action and queue.queue == list and list[1] == action
            and (queue.toolkitOperationGeneration or 0) == generation and generation == record.generation
    end
    if not watch or watch.admitting or not current() then return true, false end
    local declined = watch.declined
    watch.admitting, watch.declined, watch.failed = true, true, true
    local ok, allowed = pcall(function()
        local unchanged = executionProof.captureBindings({{owner=action, exact=true}})
        if not unchanged or not operationLive(record) or watch.sourceGuard(action) ~= true
            or not current() or not unchanged() then return false end
        if not declined then
            local admitted, result = pcall(watch.admit, action)
            if not operationLive(record) or getSpecificPlayer(actor:getPlayerNum()) ~= actor
                or watch.sourceGuard(action) ~= true or not current() or not unchanged() then return false end
            if admitted and result == true then return true end
        end
        if not step.returnSuccessPlans then return false end
        -- This unissued action has no native success or terminal receipt. Keep
        -- the exact unpaid loan visible before retiring its continuation.
        for _, plan in ipairs(step.returnSuccessPlans) do
            if plan.record ~= record or plan.actor ~= actor or plan.queue ~= queue
                or plan.list ~= list or plan.generation ~= generation
                or plan.candidate.returnSuccess ~= plan then return false end
            if not returnSuccessBlocked(plan, "cleanup-unresolved") or not current() or not unchanged() then return false end
        end
        return false
    end)
    watch.admitting = nil
    if not ok or not current() then return true, false end
    if allowed == true then
        watch.declined, watch.failed = nil, nil
        return true, true
    end
    -- Retire only this never-issued action. No return continuation depends on it.
    if not step.returnSuccessPlans then return true, false, true end
    for _, plan in ipairs(step.returnSuccessPlans) do if not plan.failure then return true, false end end
    if Settlement.advanceCleanupReturns(queue, action) ~= true or not current() then return true, false end
    return true, false, true
end
function Settlement.holdsCleanupContinuation(queue, action)
    local entry = cleanupContinuation(action)
    return entry ~= nil and queue and queue.current == action and queue.queue[1] == action and action.action == nil
end

-- The common post-allocation seam pins only an opted-in cleanup's actual
-- native episode. No queue flags, copied loan hints or first failure can bind it.
bindCleanupNative = function(action)
    if type(action) ~= "table" or retainedBindingSource.raw(action, cleanupWatchMarker) ~= true then return end
    local step = preparationStep(action)
    local watch = step and step.preparation
    if not step or not step.returnSuccessPlans or not watch.sourceGuard or watch.nativeFailure
        or watch.bindingRefused or not step.started or not watch.started then return end
    watch.bindingRefused, watch.binding = true, true
    local ok, frame = pcall(function()
        local record, actor = step.operation, action.character
        local queue = record.queue
        if step.phase ~= "cleanup" or action.toolkitQueueOperation ~= record.token or not operationLive(record)
            or ISTimedActionQueue.queues[actor] ~= queue or queue.character ~= actor
            or queue.current ~= action or queue.queue[1] ~= action or not action.action then return end
        local native = action.action
        if type(native.getTable) ~= "function" or native:getTable() ~= action then return end
        local allowed = watch.sourceGuard(action)
        if allowed ~= true or action.action ~= native or queue.current ~= action or queue.queue[1] ~= action
            or ISTimedActionQueue.queues[actor] ~= queue or record.actions[action] ~= step
            or action.toolkitQueueOperation ~= record.token or not operationLive(record) then return end
        local acknowledgements, lifecycle = Toolkit.ActionQueueAcknowledgements, Toolkit.ActionQueueLifecycle
        local clock = getTimestampMs
        if type(clock) ~= "function" or type(lifecycle) ~= "table" or type(lifecycle.current) ~= "function"
            or isClient() and (type(acknowledgements) ~= "table" or type(acknowledgements.capture) ~= "function"
                or type(acknowledgements.observe) ~= "function") then return end
        local now = clock()
        if type(now) ~= "number" or now ~= now or now <= -math.huge or now >= math.huge then return end
        return {step=step, watch=watch, actor=actor, queue=queue, list=queue.queue,
            token=record.token, generation=queue.toolkitOperationGeneration or 0, native=native,
            kind=action.Type, stop=action.stop, baseStop=ISBaseTimedAction.stop, source=watch.sourceGuard,
            client=isClient(), acknowledgements=acknowledgements,
            capture=acknowledgements and acknowledgements.capture, observe=acknowledgements and acknowledgements.observe,
            lifecycle=lifecycle, current=lifecycle.current, clock=clock, deadline=now+30000}
    end)
    watch.binding = nil
    if ok and frame then watch.nativeFailure = frame end
end
local function cleanupEpisode(queue, action, native)
    if type(action) ~= "table" or retainedBindingSource.raw(action, cleanupWatchMarker) ~= true then return end
    local step = preparationStep(action)
    local frame = step and step.preparation.nativeFailure
    if not frame or frame.step ~= step or frame.watch ~= step.preparation or step.phase ~= "cleanup"
        or not step.returnSuccessPlans or action.action ~= native or native ~= frame.native
        or action.character ~= frame.actor or action.toolkitQueueOperation ~= frame.token
        or action.Type ~= frame.kind or queue ~= frame.queue or queue.queue ~= frame.list
        or queue.current ~= action or queue.queue[1] ~= action or queue.character ~= frame.actor
        or ISTimedActionQueue.queues[frame.actor] ~= queue or (queue.toolkitOperationGeneration or 0) ~= frame.generation
        or Toolkit.ActionQueueLifecycle ~= frame.lifecycle or frame.lifecycle.current ~= frame.current
        or getTimestampMs ~= frame.clock or isClient() ~= frame.client then return end
    return step, frame
end
observeCleanupReceipt = function(step)
    local frame = step.preparation.nativeFailure
    if not frame or not frame.client or frame.receipt or frame.expired then return end
    if Toolkit.ActionQueueAcknowledgements ~= frame.acknowledgements
        or frame.acknowledgements.capture ~= frame.capture or frame.acknowledgements.observe ~= frame.observe then return end
    local receipt = frame.capture(step.action)
    if receipt then
        frame.receipt, frame.transaction, frame.nativeKind = receipt, step.action.toolkitNativeTransaction, step.action.toolkitNativeKind
    end
end
-- Called only at Base.stop. This is local stop preservation, not terminal
-- permission: actual removal and the exact Host terminal are still mandatory.
function Settlement.preserveCleanupStop(queue, action)
    if not cleanupFailureIssued then return false end
    local step, frame = cleanupEpisode(queue, action, action.action)
    if not frame or frame.stopping or frame.finished or action.stop ~= frame.stop or ISBaseTimedAction.stop ~= frame.baseStop then return false end
    frame.stopping = true
    local ok, allowed = pcall(frame.source, action)
    if ok and allowed == true then
        observeCleanupReceipt(step)
        local again, current = cleanupEpisode(queue, action, frame.native)
        if again == step and current == frame then frame.stopped = true end
    end
    frame.stopping = nil
    return frame.stopped == true
end

function Settlement.deferCleanupCompletion(queue, action)
    if not cleanupFailureIssued or type(action) ~= "table"
        or retainedBindingSource.raw(action, cleanupWatchMarker) ~= true then return false end
    local step = preparationStep(action)
    local watch = step and step.preparation
    local frame = watch and watch.nativeFailure
    return not not (step and step.returnSuccessPlans and watch.sourceGuard
        and step.operation.queue == queue and queue.current == action and queue.queue[1] == action
        and (watch.binding or frame and (frame.reading or frame.stopping)))
end
function Settlement.stoppedCleanup(queue, action, native)
    if not cleanupFailureIssued then return false end
    local _, frame = cleanupEpisode(queue, action, native)
    return not not (frame and frame.stopped and queue.toolkitCancel == action
        and queue.toolkitCancelStopped and not frame.reading)
end
function Settlement.pendingCleanupFailure(queue, action)
    if not cleanupFailureIssued and not cleanupContinuationsIssued then return end
    if type(action) ~= "table" or retainedBindingSource.raw(action, cleanupWatchMarker) ~= true then return end
    local record = action and operation(action.character, action.toolkitQueueOperation)
    local held = record and record.actions[action]
    if held and held.heldCleanupAdvance then
        if Settlement.advanceCleanupReturns(queue, action) then held.heldCleanupAdvance = nil; return "ready" end
        return "debt_unavailable"
    end
    local step, frame = cleanupEpisode(queue, action, action and action.action)
    if frame and frame.pending and queue.toolkitCancel ~= action then
        return Settlement.cleanupFailureState(queue, action, frame.native, frame.reason)
    end
end

-- A ready disposition is explicitly UNEARNED. It only permits native removal
-- after all dependent debts are visible; it never executes/retries a callback.
function Settlement.cleanupFailureState(queue, action, native, reason)
    if not cleanupFailureIssued then return end
    if reason ~= "callback" and reason ~= "observation" and reason ~= "stop" and reason ~= "admission" then return end
    local step, frame = cleanupEpisode(queue, action, native)
    if not frame then return end
    if frame.reading then return "waiting" end
    if reason == "stop" and not frame.stopped and not step.failureDisposition then return "refused" end
    if reason == "admission" and native:isStarted() then return "refused" end
    frame.reading, frame.pending, frame.reason = true, true, reason
    local ok, status = pcall(function()
        if frame.actor:isDead() or getSpecificPlayer(frame.actor:getPlayerNum()) ~= frame.actor
            or not operationLive(step.operation) or not frame.source(action)
            or frame.current(frame.actor) ~= nil then return "refused" end
        local again, current = cleanupEpisode(queue, action, native)
        if again ~= step or current ~= frame then return "refused" end
        if frame.actor:getCharacterActions():contains(native) then return "waiting" end
        if step.failureDisposition then return "ready" end
        -- The caller's reason selects a boundary, never the failure evidence.
        if step.state == "earned" then return end
        if reason == "callback" and not frame.watch.failed then return end
        if reason == "observation" and preparationState(step) ~= "failed" then return end
        local terminal = not frame.client
        if frame.client then
            if Toolkit.ActionQueueAcknowledgements ~= frame.acknowledgements
                or frame.acknowledgements.capture ~= frame.capture or frame.acknowledgements.observe ~= frame.observe then return "refused" end
            observeCleanupReceipt(step)
            if frame.receipt and (action.toolkitNativeTransaction ~= frame.transaction or action.toolkitNativeKind ~= frame.nativeKind) then return "refused" end
            local state = not frame.expired and frame.receipt and frame.observe(action, frame.receipt)
            terminal = state == "completed" or state == "canceled" or state == "rejected"
            if not terminal and frame.clock() >= frame.deadline then frame.expired = true end
            showHandStatus(step, not terminal and (frame.expired and "unknown" or "waiting") or nil)
        end
        local published = true
        for _, plan in ipairs(step.returnSuccessPlans) do
            if plan.record ~= step.operation or plan.actor ~= frame.actor or plan.queue ~= queue
                or plan.list ~= frame.list or plan.generation ~= frame.generation
                or plan.candidate.returnSuccess ~= plan then return "refused" end
            local waived = plan.state == "retired" and plan.candidate.phase == "waived"
                and plan.failure and plan.failure.plan == plan and plan.failure.candidate == plan.candidate
            if not waived and not returnSuccessBlocked(plan, terminal and "cleanup-outcome" or "cleanup-unresolved", terminal) then published = false end
        end
        if not published then return "debt_unavailable" end
        if not terminal then return "waiting" end
        again, current = cleanupEpisode(queue, action, native)
        if again ~= step or current ~= frame or not operationLive(step.operation) then return "refused" end
        -- No getter/foreign callback follows the final owner check.
        if queue.current ~= action or queue.queue[1] ~= action or queue.queue ~= frame.list
            or action.action ~= native or action.toolkitQueueOperation ~= frame.token
            or (queue.toolkitOperationGeneration or 0) ~= frame.generation then return "refused" end
        step.failureDisposition, frame.finished, frame.pending = true, true, nil
        return "ready"
    end)
    frame.reading = nil
    if not ok then return "refused" end
    if status == nil then frame.pending = nil end
    return status
end

local function enqueueBorrowedReturn(step, groundTicket)
    local binding = step and step.borrowing
    if not binding or not operationLive(step.operation) then return end
    local scope, candidate = binding.scope, binding.candidate
    pollPickups(scope)
    local queue = scope.queue
    local parent = queue and queue.current
    if not borrowingLive(scope) or candidate.phase ~= "active" or candidate.ambiguous
        or candidate.returning or candidate.plannedReturn or sharedBorrowing(scope, candidate)
        or not parent or queue.queue[1] ~= parent or parent.Type ~= "ISQueueActionsAction"
        or parent.character ~= scope.character then return end
    local owner = requiredCleanup(parent, true)
    if not owner or not Cleanup.dependsOn(owner, step) then return end
    local dependency = candidate.returnSuccess
    if dependency and returnSuccessState(dependency) ~= "earned" then
        -- This is the actual one-shot cleanup expansion, not a waiting query.
        -- No scheduler will revisit a command that completes without children.
        if not returnSuccessBlocked(dependency, "cleanup-unresolved") then return nil, "debt_unavailable" end
        return nil, "cleanup_dependency"
    end
    local id, fullType = candidate.id, candidate.fullType
    local results = Toolkit.GroundSackResults
    if groundTicket then
        if dependency or not results or not results.inputMatches(groundTicket, queue.character, id, parent.toolkitQueueOperation) then return end
        local output = results.output(groundTicket)
        if not output or queue.character:getPrimaryHandItem() == output or queue.character:getSecondaryHandItem() == output
            or queue.character:isEquippedClothing(output) or output:getAttachedSlot() ~= -1 then return end
        id, fullType = output:getID(), output:getFullType()
    end
    local action, reason = makeReturn(queue, id, {
        fullType = fullType, destination = candidate.source, borrowed = candidate,
        canReturn = step.preparation and step.preparation.canReturn,
    }, ISInventoryPaneContextMenu.getContainers(queue.character))
    if reason == "pending_input" then return nil, reason end
    if not action or action.Type ~= "ISInventoryTransferAction" then
        if dependency and not returnSuccessBlocked(dependency, "cleanup-return") then return nil, "debt_unavailable" end
        return
    end
    if dependency and (candidate.returnSuccess ~= dependency or returnSuccessState(dependency) ~= "earned"
        or queue.current ~= parent or queue.queue[1] ~= parent) then return end
    if groundTicket and (results.output(groundTicket) ~= action.item
        or not action.destContainer:hasRoomFor(queue.character, action.item)) then return end
    action.toolkitQueueOperation = parent.toolkitQueueOperation
    -- Bind before enqueue: even an immediate native start must see its owner.
    if not Settlement.inheritCleanup(action, parent) then return end
    if dependency and (candidate.returnSuccess ~= dependency or returnSuccessState(dependency) ~= "earned"
        or queue.current ~= parent or queue.queue[1] ~= parent) then return end
    if groundTicket then
        -- The original pickup has been consumed. A native transfer can return
        -- its paid replacement once, without assigning the old ID to it.
        if queue.current ~= parent or queue.queue[1] ~= parent or not results.claim(groundTicket) then return end
        ISTimedActionQueue.add(action)
        return action
    end
    local planned = bindPlannedReturn(action, scope, candidate)
    -- A paid hand restore leaves only the location obligation. Let the
    -- ordinary execution guard isolate a native refusal for this exact return.
    if dependency then
        planned.waivable = true
        if dependency.returnBatch then
            local batch = dependency.returnBatch
            planned.returnBatch, planned.returnPlan = batch, dependency
            batch.members[action], batch.order[action] = planned, #batch.actions + 1
            batch.actions[#batch.actions + 1] = action
        end
    end
    ISTimedActionQueue.add(action)
    return action
end

function Settlement.enqueueGroundSackReturn(handle, ticket)
    if ticket then return enqueueBorrowedReturn(stepProof(handle), ticket) end
end

function Settlement.enqueueBorrowedReturn(handle)
    local step = stepProof(handle)
    local candidate = step and step.borrowing and step.borrowing.candidate
    local plan = candidate and candidate.returnSuccess
    if not plan then return enqueueBorrowedReturn(step) end
    if plan == returnSuccessEnrolling or plan.issuing or plan.evaluating then return nil, "cleanup_busy" end
    plan.issuing = true
    local ok, action, reason = pcall(enqueueBorrowedReturn, step)
    plan.issuing = nil
    if not ok then
        if not returnSuccessBlocked(plan, "cleanup-source") then return nil, "debt_unavailable" end
        return nil, "cleanup_dependency"
    end
    return action, reason
end

-- Publish sibling membership for every plan before the first native enqueue.
-- A failed member gets its own debt without hiding later independent returns.
function returnBatch.issue(record, list, generation, plans)
    local batch = {record=record, queue=record.queue, list=list, generation=generation, members={}, order={}, actions={}}
    for _, plan in ipairs(plans) do plan.returnBatch = batch end
    local actions = {}
    for _, plan in ipairs(plans) do
        local action, reason = Settlement.enqueueBorrowedReturn(plan.loan.handle)
        if action then actions[#actions+1] = action
        elseif reason ~= "pending_input" and not returnSuccessBlocked(plan, "cleanup-return") then return false end
    end
    return true, actions
end

-- Location-only cleanup selects the earned subset of the full claim.
function returnBatch.enqueueClaimedReturns(expansion, handles)
    local owner, loans = returnBatch.orderedClaims(expansion, handles)
    if not owner or owner.claimedReturnsIssued or owner.returnClaim then return false end
    local record, proofs = owner.operation, {}
    local queue = record.queue
    local list, generation, native = queue.queue, queue.toolkitOperationGeneration or 0, expansion.action
    for index, loan in ipairs(loans) do
        local claim = owner.returnClaims[index]
        local binding = loan.borrowing
        if not binding or binding.candidate.returnClaim ~= claim
            or not claim.provider() or not claim.source() then return false end
        if loan.state == "earned" and binding.candidate.phase == "active"
            and not binding.candidate.returning and not binding.candidate.plannedReturn then
            local proof = returnBatch.reserveClaimedReturn(expansion, loan, index)
            if not proof or proof.owner ~= owner then return false end
            proofs[#proofs+1] = proof
        elseif binding.candidate.phase ~= "waived" and binding.candidate.phase ~= "completed"
            and not binding.candidate.returning and not binding.candidate.plannedReturn
            and binding.candidate.returnSuccess then return false end
    end
    if not owner.started or not returnBatch.current(owner, list, generation, native)
        or native:getTable() ~= expansion or not requiredCleanup(expansion, true) then return false end
    for _, proof in ipairs(proofs) do
        if not proof.unchanged() or proof.candidate.returnSuccess ~= proof.reservation
            or proof.candidate.phase ~= "active" or proof.claim.loan.borrowing.candidate ~= proof.candidate then return false end
    end
    if generation ~= record.generation or not returnBatch.current(owner, list, generation, native) then return false end
    owner.claimedReturnsIssued = true
    local plans = {}
    for _, proof in ipairs(proofs) do
        local plan = {candidate=proof.candidate, scope=proof.scope, loan=proof.claim.loan, record=record,
            actor=record.character, queue=queue, list=queue.queue, generation=queue.toolkitOperationGeneration or 0,
            previous={}, provider=proof.claim.provider, state="pending"}
        proof.candidate.returnSuccess = plan
        if proof.reservation then returnBatch.releaseReservation(owner, proof.reservation) end
        plans[#plans+1] = plan
    end
    owner.claimedReturnPlans = plans
    return returnBatch.issue(record, list, generation, plans)
end

-- Equipment producers may finish independent per-loan cleanup effects before
-- issuing their location returns together. Reuse the exact native sibling
-- no-effect fence; grouping never makes one loan depend on another's effect.
function Settlement.enqueueEarnedBorrowedReturns(handles)
    local loans = returnBatch.borrowedSteps(handles, 2)
    local record = loans and loans[1].operation
    local queue = record and record.queue
    local parent = queue and queue.current
    local owner = parent and record.actions[parent]
    if not owner then return false end
    local list, generation, native = queue.queue, queue.toolkitOperationGeneration or 0, parent.action
    if not returnBatch.current(owner, list, generation, native) or native:getTable() ~= parent
        or not requiredCleanup(parent, true) or not operationLive(record) then return false end
    local plans, watches = {}, {}
    for index, loan in ipairs(loans) do
        local binding = loan.borrowing
        local candidate = binding and binding.candidate
        local plan = candidate and candidate.returnSuccess
        if not plan or plan.returnBatch or plan.loan ~= loan or plan.record ~= record
            or plan.scope ~= binding.scope or plan.candidate ~= candidate or loan.state ~= "earned"
            or candidate.phase ~= "active" or candidate.ambiguous or candidate.returning or candidate.plannedReturn
            or returnSuccessState(plan) ~= "earned" or not Cleanup.dependsOn(owner, loan) then return false end
        watches[index] = executionProof.captureBindings({{owner=candidate, exact=true}})
        if not watches[index] then return false end
        plans[index] = plan
    end
    if not returnBatch.current(owner, list, generation, native)
        or not requiredCleanup(parent, true) or not operationLive(record) then return false end
    for index, plan in ipairs(plans) do
        if not watches[index]() or plan.candidate.returnSuccess ~= plan or plan.returnBatch
            or plan.loan.borrowing.candidate ~= plan.candidate then return false end
    end
    if not returnBatch.current(owner, list, generation, native) then return false end
    return returnBatch.issue(record, list, generation, plans)
end

-- Only exact, individually admitted native returns from one issued location-only
-- batch can cross a sibling's no-effect failure. This grants no capacity credit
-- and does not admit, complete or retry either transfer.
function Settlement.returnFailureBatchSibling(queue, action, other)
    if not queue or action == other or not action or not other or action.character ~= queue.character
        or other.character ~= queue.character or other.action or other.started then return false end
    local record = operation(action.character, action.toolkitQueueOperation)
    local step, sibling = record and record.actions[action], record and record.actions[other]
    local planned, following = step and step.returning, sibling and sibling.returning
    local batch = planned and planned.returnBatch
    if not batch or not following or following.returnBatch ~= batch or batch.record ~= record
        or batch.queue ~= queue or batch.list ~= queue.queue or batch.generation ~= (queue.toolkitOperationGeneration or 0)
        or batch.members[action] ~= planned or batch.members[other] ~= following
        or not batch.order[action] or not batch.order[other] or batch.order[action] >= batch.order[other]
        or action.toolkitQueueOperation ~= record.token or other.toolkitQueueOperation ~= record.token
        or ISTimedActionQueue.queues[record.character] ~= queue or queue.character ~= record.character then return false end
    local seen, last, ownCount, nextCount = {}, 0, 0, 0
    for _, member in ipairs(queue.queue) do
        local order = batch.order[member]
        if order then
            if seen[member] or order <= last then return false end
            seen[member], last = true, order
        end
        if member == action then ownCount = ownCount + 1 end
        if member == other then nextCount = nextCount + 1 end
    end
    if ownCount ~= 1 or nextCount ~= 1 then return false end
    for _, entry in ipairs({{action,step,planned},{other,sibling,following}}) do
        local member, owner, debt = entry[1], entry[2], entry[3]
        local plan, candidate = debt.returnPlan, debt.candidate
        if not plan or plan.returnBatch ~= batch or candidate.returnSuccess ~= plan or plan.candidate ~= candidate
            or plan.record ~= record or plan.loan ~= candidate.step or not debt.waivable
            or debt.direction == "pickup" or candidate.phase ~= "active" or candidate.ambiguous
            or candidate.plannedReturn ~= member or candidate.step.state ~= "earned"
            or debt.scope ~= plan.scope or not borrowingLive(plan.scope) or not operationLive(plan.loan.operation)
            or owner.operation ~= record or record.actions[member] ~= owner or owner.phase ~= "cleanup"
            or not sameMember(member.item, debt.item) or member.srcContainer ~= debt.source or member.destContainer ~= debt.destination
            or debt.source ~= candidate.destination or debt.destination ~= candidate.source
            or member.item:getContainer() ~= debt.source or debt.source:getItemById(candidate.id) ~= member.item then return false end
    end
    -- Metadata and physical lookups above may reenter; end with private/public
    -- identity checks that execute no inventory or source callback.
    return batch.list == queue.queue and batch.generation == (queue.toolkitOperationGeneration or 0)
        and ISTimedActionQueue.queues[record.character] == queue and record.actions[action] == step
        and record.actions[other] == sibling and step.returning == planned and sibling.returning == following
        and planned.returnPlan.candidate.returnSuccess == planned.returnPlan
        and following.returnPlan.candidate.returnSuccess == following.returnPlan
        and planned.candidate.phase == "active" and following.candidate.phase == "active"
        and planned.candidate.plannedReturn == action and following.candidate.plannedReturn == other
        and not other.action and not other.started and not sibling.started
end

function Settlement.enqueueClaimedReturns(expansion, handles)
    local record = expansion and operation(expansion.character, expansion.toolkitQueueOperation)
    local owner = record and record.actions[expansion]
    if not owner or owner.claimedReturnsIssuing then return false end
    owner.claimedReturnsIssuing = true
    local ok, accepted, actions = pcall(returnBatch.enqueueClaimedReturns, expansion, handles)
    owner.claimedReturnsIssuing = nil
    if not ok then
        for _, plan in ipairs(owner.claimedReturnPlans or {}) do
            if plan.candidate.phase == "active" and not plan.candidate.plannedReturn and not plan.candidate.returning then
                returnSuccessBlocked(plan, "cleanup-source")
            end
        end
    end
    return ok and accepted == true, ok and actions or nil
end

function Settlement.finish(queue, request, discard)
    local current, token = request.action, request.token
    if request.settlement or not queue or Settlement.cancellationState(queue, current) ~= "ready" or queue.current ~= current or queue.queue[1] ~= current
        or current.character ~= queue.character or current.toolkitQueueOperation ~= token then return false end
    local record = operation(current.character, token, true)
    if not record or record.settlement then return false end
    for _, binding in ipairs(record.borrowings) do
        local plan = binding.candidate.returnSuccess
        if plan and (plan == returnSuccessEnrolling or plan.evaluating or plan.issuing) then return false end
    end
    record.settlement, record.phase = true, "body"
    request.settlement = true
    local last = 1
    while token and queue.queue[last + 1] and queue.queue[last + 1].toolkitQueueOperation == token do last = last + 1 end
    -- The current native step or its Host transaction has already settled.
    -- An explicit group cancellation retires only this group's waiting rows.
    -- Leave the paid pickups, equipment and outputs at their actual endpoints.
    -- Only the meal's original mask may survive an admitted cancellation.
    local drain, retained = cancellation(queue)
    if drain and drain.request == request then
        for i = 2, last do
            local member = queue.queue[i]
            local step = record.actions[member]
            if step and step.retainMask then
                local ok, keep = pcall(function()
                    return step.retainMask(member, current, queue) and requiredCleanup(member)
                end)
                if ok and keep then retained = member end
                break
            end
        end
    end
    for i = last, 2, -1 do
        if queue.queue[i] ~= retained then
            local member = table.remove(queue.queue, i)
            discard(member, false)
        end
    end
    discard(current, true)
    record.phase = "cleanup"
    if retained then
        retained.toolkitQueueReturn = cleanupMarker
        admitCleanup(queue, retained)
    end
    if drain then drain.scheduled = true end
    return true
end

-- Replaced queues are no longer ticked by the native registry. Retire bounded
-- capabilities there as well as at explicit reset; do not retain old worlds.
if Events and Events.OnTick then
    Events.OnTick.Add(function()
        for queue in pairs(cancellations) do cancellation(queue) end
    end)
end
if Events and Events.OnMainMenuEnter then
    Events.OnMainMenuEnter.Add(function() cancellations = {} end)
end
-- Only our private in-progress observation can attest dormant listener state.
-- No public flags, token callbacks, outcome readers or liveness getters run here.
function Settlement.transferListenerBinding(action,onMerged,canObserve,events)
    local context=activeEditCleanupBinding
    if not context or not rawequal(context.action,action) or not transferListenerMethods
        or not executionProof or type(executionProof.captureBindings)~="function" then return end
    local observer
    for _,value in ipairs({plannedReturnObserver,preparationObserver}) do
        if value and rawequal(value.callback,onMerged) and rawequal(value.canObserve,canObserve)
            and rawequal(value.events,events) then observer=value;break end
    end
    if not observer or not observer.valid then return end
    local record=context.record
    local step=record.actions[action]
    if step and (step.returning or step.preparation) then return end
    local keys={}
    for key,value in pairs(transferListenerMethods) do
        if not rawequal(Settlement[key],value) then return end
        keys[#keys+1]=key
    end
    local specifications={
        {owner=record.actions,keys={action}}, {owner=observer,exact=true}, {owner=events,exact=true},
        {owner=record,keys={"actions","token","queue","character","generation","settlement"}},
        {owner=action,keys={"toolkitQueueOperation","character"}},
        {owner=Toolkit,keys={"ActionQueueSettlement","ActionQueueTransfers"}},
        {owner=Settlement,keys=keys},
    }
    if step then specifications[#specifications+1]={owner=step,keys={"returning","preparation"}} end
    local watch=executionProof.captureBindings(specifications)
    if not watch then return end
    return function()return watch()end
end
transferListenerMethods={}
for _,key in ipairs({"transferListenerBinding","refreshPlannedReturn","plannedReturnMatches","beginPlannedReturn",
    "finishPlannedReturn","refreshPickup","beforePickupMerge","beginPickup","finishPickup"}) do
    transferListenerMethods[key]=Settlement[key]
end
local sourceAdapters=Toolkit.ActionQueueItemEditAdapters
if sourceAdapters and sourceAdapters.registerSourceFactory then
    sourceAdapters.registerSourceFactory(Settlement,"transferListenerBinding",Settlement.transferListenerBinding)
end

-- Source-owned device admission uses the existing private operation steps.
local deviceBinding
local deviceCall = pcall
local deviceRaw, deviceSet, deviceKind, deviceMeta, deviceEach, devicePairs, deviceEqual = rawget, rawset, type, getmetatable, ipairs, pairs, rawequal
local function deviceOwner()
    local owner = Toolkit.ActionQueueDeviceTargets
    if type(owner) ~= "table" or getmetatable(owner) ~= nil or not executionProof
        or type(executionProof.own) ~= "function" or type(executionProof.closure) ~= "function" then return end
    if not deviceBinding then
        local methods = {}
        for _, name in ipairs({"owns", "validateNativeRole", "worldLost", "watchSources"}) do
            local method = executionProof.own(owner, name)
            if not executionProof.closure(method, "ActionQueueDeviceTargets.lua") then return end
            methods[name] = method
        end
        deviceBinding = {owner = owner, methods = methods, proof = executionProof,
            own = executionProof.own, origin = executionProof.closure, capture = executionProof.captureBindings}
    end
    local saved = deviceBinding
    if PZSurvivorToolkit ~= Toolkit or Toolkit.ActionQueueSettlement ~= Settlement
        or owner ~= saved.owner or executionProof ~= saved.proof
        or executionProof.own ~= saved.own or executionProof.closure ~= saved.origin
        or executionProof.captureBindings ~= saved.capture then return end
    for name, method in pairs(saved.methods) do if saved.own(owner, name) ~= method then return end end
    return saved
end
local function acceptedDevice(callback, ...)
    local ok, result = deviceCall(callback, ...)
    return ok and result == true
end
function Settlement.bindDeviceStep(action, descriptor)
    local owner = deviceOwner()
    if not owner or type(action) ~= "table"
        or not acceptedDevice(owner.methods.owns, action, descriptor) then return false end
    local record = operation(action.character, action.toolkitQueueOperation)
    local step = record and record.actions[action]
    if not step or step.device ~= nil or step.started or step.state ~= "pending"
        or action.action or action.started then return false end
    step.device = descriptor
    return true
end
function Settlement.deviceStep(action)
    local owner = deviceOwner()
    local record = owner and action and operation(action.character, action.toolkitQueueOperation)
    local step = record and record.actions[action]
    if step and step.device and acceptedDevice(owner.methods.owns, action, step.device) then return step.device end
end

-- Queue order, not ledger insertion order, selects the exact pending suffix.
-- A retained paid position head is never removed, canceled or invalidated.
function Settlement.prepareDeviceRefusal(queue, current, members)
    -- Unknown cleanup providers may retain obligations outside these steps.
    -- Refusal never calls their retain/ownsPickup callbacks to guess otherwise.
    if #providers > 0 then return end
    local deviceProviderRevision = providerRevision
    local raw, set, kind, meta, each, pairsOf, equal = deviceRaw, deviceSet, deviceKind, deviceMeta, deviceEach, devicePairs, deviceEqual
    local owner = deviceOwner()
    if not owner or kind(queue) ~= "table" or kind(current) ~= "table" or kind(members) ~= "table"
        or meta(members) ~= nil or #members < 1 or #members > 32
        or kind(members[1]) ~= "table" then return end
    local memberToken = raw(members[1], "toolkitQueueOperation")
    if kind(memberToken) ~= "table" or meta(memberToken) ~= nil then return end
    local record = operation(queue.character, memberToken)
    if not record then return end
    local function own(value, key)
        for name, entry in pairsOf(value) do if equal(name, key) then return entry end end
    end
    local token, actor, list, generation = record.token, record.character, queue.queue, record.generation
    if kind(list) ~= "table" or meta(list) ~= nil or #list < 1 or #list > 128 then return end
    local function array(values, maximum)
        if kind(values) ~= "table" or meta(values) ~= nil or #values > maximum then return false end
        local count = 0
        for key in pairsOf(values) do
            count = count + 1
            if count > maximum or kind(key) ~= "number" or key % 1 ~= 0 or key < 1 or key > #values then return false end
        end
        return count == #values
    end
    local methods, targets = owner.methods, {}
    local memberCount = 0
    for key, action in pairsOf(members) do
        if kind(key) ~= "number" or key % 1 ~= 0 or key < 1 or key > #members
            or kind(action) ~= "table" or targets[action] then return end
        memberCount = memberCount + 1; targets[action] = true
    end
    if memberCount ~= #members then return end
    local failed, descriptor, removedCurrent
    local function role(action, step, stage)
        if step.device == nil or not acceptedDevice(methods.owns, action, step.device) then return end
        local ok, result = pcall(methods.validateNativeRole, action, step.device, stage)
        if ok and (result == "device" or result == "position") then return result end
    end
    local function pending(action, step)
        return step.started ~= true and not own(action, "action") and not own(action, "started")
            and own(action, "toolkitNativeTransaction") == nil and own(action, "toolkitNativeKind") == nil
            and (own(action, "transactionId") == nil or own(action, "transactionId") == 0)
    end
    local function eligible()
        if #providers > 0 or providerRevision ~= deviceProviderRevision then return false end
        local fresh = deviceOwner()
        local liveRecord = operation(actor, token)
        if fresh ~= owner or liveRecord ~= record or record.token ~= token or record.queue ~= queue
            or record.character ~= actor or record.generation ~= generation
            or kind(generation) ~= "number" or generation % 1 ~= 0
            or rawget ~= raw or rawset ~= set or type ~= kind or getmetatable ~= meta
            or ipairs ~= each or pairs ~= pairsOf or rawequal ~= equal or pcall ~= deviceCall
            or not operationLive(record) or not actor:isLocalPlayer() or actor:isAsleep()
            or getSpecificPlayer(actor:getPlayerNum()) ~= actor
            or ISTimedActionQueue.queues[actor] ~= queue or queue.character ~= actor
            or queue.queue ~= list or queue.current ~= current or list[1] ~= current
            or own(current, "character") ~= actor or meta(record) ~= nil
            or not array(list, 128) or not array(record.steps, 32) or not array(record.borrowings, 32)
            or kind(record.actions) ~= "table" or meta(record.actions) ~= nil
            or queue.toolkitCancel or queue.toolkitGroupCancel or queue.toolkitResume
            or queue.toolkitOutcomeWait or queue.toolkitStopIntent
            or (record.phase ~= "prepare" and record.phase ~= "body")
            or (raw(token, "toolkitContinuations") ~= nil and raw(token, "toolkitContinuations") ~= 0)
            or raw(token, "toolkitCancelled")
            or record.preparationScope ~= nil
            or record.settlement ~= nil or #record.borrowings ~= 0 or raw(token, "toolkitPickups") ~= nil
            or cancellations[queue] or queue.toolkitOperationsInvalid
            or record.phase == "cleanup" then return false end
        local positions, queued = {}, {}
        for index, action in each(list) do
            if kind(action) ~= "table" then return false end
            if own(action, "toolkitQueueOperation") == token then
                if not record.actions[action] or queued[action] then return false end
                queued[action], positions[action] = true, index
            end
        end
        local deviceAction, deviceDescriptor, count, steps = nil, nil, 0, {}
        for _, step in each(record.steps) do
            if kind(step) ~= "table" or meta(step) ~= nil then return false end
            local action = step.action
            if steps[action] then return false end
            steps[action] = step
            if kind(step) ~= "table" or meta(step) ~= nil or step.operation ~= record
                or kind(action) ~= "table" or record.actions[action] ~= step
                or own(action, "character") ~= actor or own(action, "toolkitQueueOperation") ~= token
                or step.state ~= "pending" or (step.phase ~= "prepare" and step.phase ~= "body") or step.required or step.receipt
                or step.prerequisites ~= nil or step.returning or step.preparation or step.borrowing
                or own(action, "onCompleteFunc") or own(action, "onCancelFunc") or own(action, "onStartFunc")
                or own(action, "toolkitQueueContinuation") then return false end
            local index, nativeRole = positions[action]
            if targets[action] then
                if not index or not pending(action, step) then return false end
                nativeRole = role(action, step, "pending")
                if not nativeRole then return false end
                if nativeRole == "device" then
                    count = count + 1; deviceAction, deviceDescriptor = action, step.device
                end
            elseif action == current then
                if index ~= 1 or not step.started or not own(action, "action")
                    or role(action, step, "current-position") ~= "position" then return false end
            else
                if index or not step.started or role(action, step, "completed-position") ~= "position" then return false end
            end
        end
        local stepCount = 0
        for action, step in pairsOf(record.actions) do
            stepCount = stepCount + 1
            if stepCount > 32 or steps[action] ~= step then return false end
        end
        if stepCount ~= #record.steps then return false end
        -- One source-owned device body and its position steps only. Broader
        -- producers must supply an explicit common-target contract first.
        if count ~= 1 then return false end
        local last = 0
        for _, action in each(members) do
            if not targets[action] or not positions[action] or positions[action] <= last then return false end
            last = positions[action]
        end
        if failed and (deviceAction ~= failed or deviceDescriptor ~= descriptor) then return false end
        failed, descriptor, removedCurrent = deviceAction, deviceDescriptor, targets[current] == true
        return true
    end
    if not eligible() or #providers > 0 or providerRevision ~= deviceProviderRevision then return end

    -- Only primitive table/identity reads occur through this mirror. It is
    -- query-local, not a second operation ledger or an authorization cache.
    local watches = {}
    local function watch(value, keys, exact)
        if kind(value) ~= "table" then return false end
        local entries = {}
        if exact then
            local count = 0
            for key, entry in pairsOf(value) do
                count = count + 1; if count > 128 then return false end
                entries[#entries + 1] = {key = key, value = entry}
            end
        else
            for _, key in each(keys) do entries[#entries + 1] = {key = key, value = own(value, key)} end
        end
        watches[#watches + 1] = {owner = value, meta = meta(value), entries = entries, exact = exact}
        return true
    end
    watch(_G, {"PZSurvivorToolkit", "ISTimedActionQueue", "rawget", "rawset", "type", "getmetatable", "ipairs", "pairs", "rawequal", "pcall", "getSpecificPlayer"})
    watch(Toolkit, {"ActionQueueSettlement", "ActionQueueDeviceTargets", "Settings"})
    watch(Toolkit.Settings, {"actionQueue"})
    watch(owner.owner, {"owns", "validateNativeRole", "worldLost", "watchSources"})
    watch(executionProof, {"own", "closure", "captureBindings"})
    watch(ISTimedActionQueue, {"queues"}); watch(ISTimedActionQueue.queues, {actor})
    watch(cancellations, {queue})
    if not watch(queue, nil, true) or not watch(list, nil, true) or not watch(members, nil, true)
        or not watch(providers, nil, true)
        or not watch(token, nil, true) or not watch(record, nil, true)
        or not watch(record.steps, nil, true) or not watch(record.actions, nil, true)
        or not watch(record.borrowings, nil, true) then return end
    for _, step in each(record.steps) do
        if not watch(step, nil, true) or not watch(step.action, nil, true) then return end
    end
    if not record.actions[current] and not watch(current,nil,true)then return end
    local seen={}
    for _,entry in each(watches)do seen[entry.owner]=true end
    local function ancestry(value,depth)
        if value==nil then return true end
        if kind(value)~='table'or depth>8 then return false end
        if seen[value]then return true end
        seen[value]=true
        if not watch(value,nil,true)then return false end
        local index=own(value,'__index')
        if index~=nil and kind(index)~='table'then return false end
        return ancestry(meta(value),depth+1)and(index==nil or equal(index,value)or ancestry(index,depth+1))
    end
    if not ancestry(meta(current),1)then return end
    for _,step in each(record.steps)do if not ancestry(meta(step.action),1)then return end end
    local specifications,certificates={},{}
    for _,entry in each(watches)do
        local spec={owner=entry.owner,exact=entry.exact}
        if not entry.exact then
            spec.keys={}
            for _,field in each(entry.entries)do spec.keys[#spec.keys+1]=field.key end
        end
        specifications[#specifications+1]=spec
        if #specifications==32 then
            local certificate=owner.capture(specifications)
            if kind(certificate)~='function'or not certificate()then return end
            certificates[#certificates+1]=certificate;specifications={}
        end
    end
    if #specifications>0 then
        local certificate=owner.capture(specifications)
        if kind(certificate)~='function'or not certificate()then return end
        certificates[#certificates+1]=certificate
    end
    -- This retained primitive checks the real table metatable, including a
    -- protected replacement reporting the old public __metatable value. It
    -- never executes Lua getters, metadata readers or world callbacks.
    local function actualTables()
        for _,certificate in each(certificates)do if not certificate()then return false end end
        return true
    end
    if not actualTables()then return end
    local function unchanged()
        if providerRevision ~= deviceProviderRevision then return false end
        for _, entry in each(watches) do
            if not equal(meta(entry.owner), entry.meta) then return false end
            for _, field in each(entry.entries) do
                if not equal(own(entry.owner, field.key), field.value) then return false end
            end
            if entry.exact then
                local count = 0
                for _ in pairsOf(entry.owner) do count = count + 1; if count > #entry.entries then return false end end
                if count ~= #entry.entries then return false end
            end
        end
        return true
    end
    local used = false
    return function(checkWorld, watchSources)
        if used then return false end
        used = true
        if checkWorld ~= methods.worldLost or watchSources ~= methods.watchSources
            or not unchanged() or not eligible() or not unchanged() then return false end
        if not acceptedDevice(watchSources, failed, descriptor) or not unchanged() then return false end
        if not acceptedDevice(checkWorld, failed, descriptor) then return false end
        -- No Settings/isDead/operationLive/owner/native callback beyond here.
        if not unchanged() or not actualTables() then return false end
        local size = #list
        for index = size, 1, -1 do
            if targets[raw(list, index)] then
                for offset = index, size - 1 do set(list, offset, raw(list, offset + 1)) end
                set(list, size, nil); size = size - 1
            end
        end
        if removedCurrent then set(queue, "current", raw(list, 1)) end
        return true, removedCurrent
    end
end

-- Structural private-ledger fact only. Native admission, effects, capacity and
-- edit permission belong to the caller; missing history never means no debt.
local nativePlanReads = {kind=type, meta=getmetatable, raw=rawget, pairs=pairs, call=pcall,
    equal=rawequal, count=select, globals=_G,
    queueFields={'toolkitCancel','toolkitGroupCancel','toolkitResume','toolkitOutcomeWait','toolkitStopIntent','toolkitOperationsInvalid'},
    actionFields={'toolkitQueueReturn','toolkitQueueLinked','toolkitQueueContinuation','_isAddingActions',
        'onStartFunc','onCompleteFunc','onCancelFunc','onFailFunc','retriggerLastAction'},
    stepFields={'required','receipt','returning','preparation','prerequisites','borrowing','item','kind','device'}}
-- Own-slot reads remain safe for inherited native classes: Kahlua rawget
-- follows metatables, so only a plain owner takes the direct path.
local function nativePlanOwn(owner,key)
    local api=nativePlanReads
    if api.kind(owner)~='table'then return end
    if api.meta(owner)==nil then return api.raw(owner,key)end
    for name,value in api.pairs(owner)do if api.equal(name,key)then return value end end
end
local function nativePlanPlain(value)
    return nativePlanReads.kind(value)=='table'and nativePlanReads.meta(value)==nil
end
local function nativePlanPublic()
    local api=nativePlanReads
    return nativePlanPlain(api.globals)and nativePlanPlain(Toolkit)and nativePlanPlain(Settlement)and nativePlanPlain(executionProof)
        and api.equal(api.raw(api.globals,'PZSurvivorToolkit'),Toolkit)
        and api.equal(api.raw(Toolkit,'ActionQueueSettlement'),Settlement)
        and api.equal(api.raw(executionProof,'closure'),editLedgerOrigin)and api.kind(editLedgerOrigin)=='function'
end
-- Decision-local own-data mirrors. Checking a mirror never opens a seal or
-- invokes source metadata, actor/settings getters, providers or native actions.
local function nativePlanMirror()
    local api,records,byOwner=nativePlanReads,{},{}
    local function capture(owner,keys)
        if api.kind(owner)~='table'then return false end
        local previous=byOwner[owner]
        if previous then
            if not api.equal(api.meta(owner),previous.meta)then return false end
            if not previous.keys then return true end
            -- Never renew an earlier selected observation when another role
            -- needs more fields of the same table.
            for _,key in api.pairs(previous.keys)do
                if not api.equal(nativePlanOwn(owner,key),api.raw(previous.values,key))then return false end
            end
            if keys then
                for _,key in api.pairs(keys)do
                    if not previous.selected[key]then
                        previous.selected[key]=true;previous.keys[#previous.keys+1]=key
                        previous.values[key]=nativePlanOwn(owner,key)
                    end
                end
            else
                for key,value in api.pairs(owner)do
                    if not previous.selected[key]then previous.values[key]=value end
                    previous.count=previous.count+1
                end
                previous.keys=nil
            end
            return true
        end
        local values,count={},0
        local selected,fields
        if keys then
            selected,fields={},{}
            for _,key in api.pairs(keys)do
                selected[key]=true;fields[#fields+1]=key;values[key]=nativePlanOwn(owner,key)
            end
        else
            for key,value in api.pairs(owner)do values[key]=value;count=count+1 end
        end
        local record={owner=owner,meta=api.meta(owner),values=values,count=count,keys=fields,selected=selected}
        records[#records+1]=record;byOwner[owner]=record
        return true
    end
    local function unchanged()
        for _,record in api.pairs(records)do
            local owner=record.owner
            if not api.equal(api.meta(owner),record.meta)then return false end
            if record.keys then
                for _,key in api.pairs(record.keys)do
                    if not api.equal(nativePlanOwn(owner,key),api.raw(record.values,key))then return false end
                end
            else
                local count=0
                for key,value in api.pairs(owner)do
                    count=count+1
                    if not api.equal(value,api.raw(record.values,key))then return false end
                end
                if count~=record.count then return false end
            end
        end
        return true
    end
    return capture,unchanged
end
local function nativePlanContext(queue,action)
    local api=nativePlanReads
    if not nativePlanPublic()or api.kind(queue)~='table'then return end
    local state={queue=queue,actor=nativePlanOwn(queue,'character'),list=nativePlanOwn(queue,'queue'),
        front=nativePlanOwn(queue,'current'),generation=nativePlanOwn(queue,'toolkitOperationGeneration')or 0}
    if state.actor==nil or not nativePlanPlain(state.list)or api.kind(state.generation)~='number'
        or state.generation~=state.generation or state.generation%1~=0 then return end
    if action~=nil then
        if api.kind(action)~='table'or not api.equal(nativePlanOwn(action,'character'),state.actor)then return end
        state.action,state.token=action,nativePlanOwn(action,'toolkitQueueOperation')
        if not nativePlanPlain(state.token)then return end
    end
    return state
end
-- A descriptor only selects a private-ledger shape. Native item/container and
-- source-owned approach/equip contracts remain the caller's responsibility.
local function nativePlanGroups(groups)
    if groups==nil then return {}end
    local api=nativePlanReads
    if not nativePlanPlain(groups)then return end
    local selected,members,count={},{},0
    for token,group in api.pairs(groups)do
        count=count+1
        if count>32 or not nativePlanPlain(token)or not nativePlanPlain(group)then return end
        local allowed={approach=true,fetch=true,body=true,source=true,destination=true,item=true}
        local fields=0
        for key in api.pairs(group)do if not allowed[key]then return end;fields=fields+1 end
        if fields~=6 or group.source==nil or group.destination==nil or group.item==nil
            or api.equal(group.source,group.destination)then return end
        for _,name in api.pairs({'approach','fetch','body'})do
            local action=api.raw(group,name)
            if api.kind(action)~='table'or members[action]then return end
            members[action]=true
        end
        selected[token]=group
    end
    return selected
end
-- One shared dense-list/alias parser. Opted-in tokens must be exact contiguous
-- triplets; all other cohort tokens retain the singleton rule.
local function nativePlanRows(state,cohort,groups)
    local api,list=nativePlanReads,state.list
    local count,found,length=0,0,#list
    if cohort and(length<1 or length>32)then return end
    local rows,actions,tokens,selected
    if cohort then rows,actions,tokens={},{},{}end
    if cohort then selected=nativePlanGroups(groups);if not selected then return end end
    for index,member in api.pairs(list)do
        count=count+1
        if api.kind(index)~='number'or index%1~=0 or index<1 or index>length
            or api.kind(member)~='table'then return end
        if cohort then
            local token=nativePlanOwn(member,'toolkitQueueOperation')
            if actions[member]or not nativePlanPlain(token)
                or not api.equal(nativePlanOwn(member,'character'),state.actor)then return end
            actions[member]=token
            tokens[token]=tokens[token]or{}
            tokens[token][#tokens[token]+1]=index
            rows[index]={action=member,token=token,allowActive=index==1}
        elseif api.equal(member,state.action)then found=found+1
        elseif api.equal(nativePlanOwn(member,'toolkitQueueOperation'),state.token)then return end
    end
    if count~=length or not cohort and found~=1 then return end
    if cohort then
        for token,positions in api.pairs(tokens)do
            local group=selected[token]
            if group then
                if #positions~=3 then return end
                -- pairs(list) has no order guarantee.
                local first
                for _,index in api.pairs(positions)do if not first or index<first then first=index end end
                if not rows[first+2]or not api.equal(rows[first].action,group.approach)
                    or not api.equal(rows[first+1].action,group.fetch)or not api.equal(rows[first+2].action,group.body)
                    or not api.equal(rows[first+1].token,token)or not api.equal(rows[first+2].token,token)then return end
                rows[first].group=group;rows[first+1].groupChild=true;rows[first+2].groupChild=true
            elseif #positions~=1 then return end
        end
        for token in api.pairs(selected)do if not tokens[token]then return end end
        state.groups,state.owners=selected,actions
    end
    return rows or true
end
local function nativePlanCommon(state,removed,observedEquipment)
    local api,queue=nativePlanReads,state.queue
    local registry=api.raw(api.globals,'ISTimedActionQueue')
    local queues=nativePlanOwn(registry,'queues')
    if not nativePlanPublic()or not nativePlanPlain(queues)or not api.equal(api.raw(queues,state.actor),queue)
        or not api.equal(nativePlanOwn(queue,'character'),state.actor)
        or not api.equal(nativePlanOwn(queue,'queue'),state.list)or not api.equal(nativePlanOwn(queue,'current'),state.front)
        or not api.equal(api.raw(state.list,1),state.front)and not(removed and(state.front==nil or removed[state.front]))
        or(nativePlanOwn(queue,'toolkitOperationGeneration')or 0)~=state.generation or cancellations[queue]then return false end
    for _,name in api.pairs(api.queueFields)do
        local value=nativePlanOwn(queue,name)
        if value and not(observedEquipment and name=='toolkitOperationsInvalid'and value==true)then return false end
    end
    return true
end
local function nativePlanCapture(state,rows,groups)
    local api=nativePlanReads
    local capture,unchanged=nativePlanMirror()
    -- All external observations precede the first source metadata callback.
    capture(state.queue);capture(state.list)
    capture(api.globals,{'PZSurvivorToolkit','ISTimedActionQueue'})
    capture(Toolkit,{'ActionQueueSettlement'})
    capture(Settlement,{'nativePlanSingleton','nativePlanLease','nativePlanCohort'})
    capture(executionProof,{'closure'});capture(cancellations,{state.queue})
    local registry=api.raw(api.globals,'ISTimedActionQueue')
    local queues=nativePlanOwn(registry,'queues')
    if not nativePlanPlain(queues)then return end
    capture(registry,{'queues'});capture(queues,{state.actor})
    if rows then
        if groups~=nil and not capture(groups)then return end
        for _,group in api.pairs(state.groups)do if not capture(group)then return end end
        for index=1,#rows do capture(rows[index].action);capture(rows[index].token)end
    else
        capture(state.action);capture(state.token)
        for _,member in api.pairs(state.list)do
            if api.kind(member)~='table'then return end
            if not api.equal(member,state.action)then capture(member,{'toolkitQueueOperation','character'})end
        end
    end
    return capture,unchanged
end
local function nativePlanData(value,capture,maximum)
    if not nativePlanPlain(value)then return false end
    local count=0
    for _ in nativePlanReads.pairs(value)do count=count+1;if count>(maximum or 128)then return false end end
    return not capture or capture(value)
end
local function nativePlanOnly(value,allowed)
    for key in nativePlanReads.pairs(value)do if not allowed[key]then return false end end
    return true
end
local function nativePlanRecordCapture(record,capture)
    if not capture then return true end
    if not nativePlanData(record,capture)then return false end
    local api=nativePlanReads
    for _,name in api.pairs({'steps','actions','borrowings'})do
        if not nativePlanData(api.raw(record,name),capture,32)then return false end
    end
    for _,step in api.pairs(api.raw(record,'steps'))do
        if not nativePlanData(step,capture)or not nativePlanData(api.raw(step,'handle'),capture)then return false end
    end
    return true
end
local function nativePlanPending(state,record,token,action,allowActive,step)
    local api=nativePlanReads
    if api.raw(step,'started')then
        return allowActive==true and api.raw(step,'started')==true
            and api.raw(record,'phase')=='body'and api.raw(token,'toolkitStarted')==true
            and api.equal(state.front,action)and api.equal(api.raw(state.list,1),action)and nativePlanOwn(action,'action')~=nil
    end
    local transaction=nativePlanOwn(action,'transactionId')
    return api.raw(record,'phase')=='prepare'and not api.raw(token,'toolkitStarted')
        and not nativePlanOwn(action,'action')and not nativePlanOwn(action,'started')
        and nativePlanOwn(action,'toolkitNativeTransaction')==nil and nativePlanOwn(action,'toolkitNativeKind')==nil
        and(transaction==nil or transaction==0)
end
-- Inspect only sealed private data. In particular no item/container lookup is
-- used here: the caller separately proves the native descriptor after capture.
local function nativePlanCandidate(record,token,group,candidate,capture,observed)
    local api=nativePlanReads
    if not nativePlanData(candidate,capture)
        or not nativePlanOnly(candidate,{id=true,fullType=true,source=true,destination=true,owner=true,
            phase=true,sourceOwner=true,step=true,ambiguous=true})
        or api.raw(candidate,'phase')~='prepare'or api.raw(candidate,'ambiguous')
        or not api.equal(api.raw(candidate,'owner'),token)or not api.equal(api.raw(candidate,'source'),group.source)
        or not api.equal(api.raw(candidate,'destination'),group.destination)
        or not api.equal(api.raw(candidate,'step'),api.raw(record.actions,group.fetch))then return end
    local id,fullType=api.raw(candidate,'id'),api.raw(candidate,'fullType')
    local owner=api.raw(candidate,'sourceOwner')
    if api.kind(id)~='number'or id%1~=0 or api.kind(fullType)~='string'or fullType==''
        or not nativePlanData(owner,capture)or not nativePlanOnly(owner,{id=true,fullType=true})
        or api.kind(api.raw(owner,'id'))~='number'or api.raw(owner,'id')%1~=0
        or api.kind(api.raw(owner,'fullType'))~='string'or api.raw(owner,'fullType')==''then return end
    if observed then
        if observed.id==id and observed.fullType==fullType and observed.sourceOwner.id==api.raw(owner,'id')
            and observed.sourceOwner.fullType==api.raw(owner,'fullType')then return observed end
        return
    end
    return {hasBorrowing=true,id=id,fullType=fullType,
        sourceOwner={id=api.raw(owner,'id'),fullType=api.raw(owner,'fullType')}}
end
-- Admission and cancellation must agree on exactly which actions a task owns.
-- Compare with the private action-to-token map from the queue or removal.
-- task.items may include ancestor containers, which are not action claims.
local function nativePlanOwnsMembers(task,seen,owners,token,size)
    local api=nativePlanReads
    if api.raw(task,'unknownInputs')then return false end
    local count=0
    for member,value in api.pairs(task.actions)do
        if value~=true or not api.equal(owners[member],token)or api.raw(seen,member)~=true then return false end
        count=count+1
    end
    return count==size
end
local function nativePlanOverlaps(actions,selected)
    for member in nativePlanReads.pairs(selected)do
        if nativePlanReads.raw(actions,member)~=nil then return true end
    end
    return false
end
local function nativePlanClaim(tasks,equipment,token,group,facts)
    local api=nativePlanReads
    local owner=api.raw(tasks,token)
    -- remember records both the input and the hand write. A missing write
    -- must not silently erase the dependencies of all implicit readers.
    if not owner or api.raw(owner.items,facts.id)~=true or api.raw(equipment,facts.id)~=true then return false end
    local selected={[group.approach]=true,[group.fetch]=true,[group.body]=true}
    -- A prepared Equip triplet has one fetch and therefore one pickup claim.
    local pickup=api.raw(owner.pickups,facts.id)
    if not pickup or not nativePlanData(owner.pickups,nil,1)or api.raw(pickup,'ambiguous')
        or api.raw(pickup,'fullType')~=facts.fullType or not api.equal(api.raw(pickup,'container'),group.source)then return false end
    local equipmentReaders={}
    for taskToken,task in api.pairs(tasks)do
        if not api.equal(taskToken,token)then
            if api.raw(task,'unknownInputs')or api.raw(task.items,facts.id)or api.raw(task.pickups,facts.id)
                or nativePlanOverlaps(task.actions,selected)then return false end
            if api.raw(task,'readsEquipment')then equipmentReaders[taskToken]=true end
        end
    end
    -- Pending implicit hand use is reported, not exclusive cleanup ownership.
    -- The caller must qualify every reported token as an untouched Equip write
    -- in this same cohort. Direct item/unknown claims above remain a denial.
    facts.equipmentReaders=equipmentReaders
    return true
end
local function nativePlanBorrowing(state,record,token,group,binding,capture)
    local api=nativePlanReads
    if not nativePlanData(binding,capture)or not nativePlanOnly(binding,{scope=true,candidate=true})then return end
    local scope,candidate=api.raw(binding,'scope'),api.raw(binding,'candidate')
    local parsed=state.scopes[scope]
    if parsed and not parsed[candidate]then return end
    local facts=nativePlanCandidate(record,token,group,candidate,capture,parsed and parsed[candidate])
    if not facts then return end
    -- Each real operation still opens its own seal. A shared producer scope
    -- only needs one source/ledger parse in this decision; reuse the original
    -- copied facts, never a fresh observation of already captured owners.
    if parsed then return parsed[candidate]end
    if not nativePlanData(scope,capture)
        or not nativePlanOnly(scope,{marker=true,character=true,token=true,queue=true,generation=true,tasks=true,
            equipmentItems=true,seen=true,mixed=true,phase=true,idleTicks=true,restoreToken=true,restored=true,[borrowingMarker]=true})
        or not api.equal(api.raw(scope,'marker'),deferredMarker)
        or(api.raw(scope,'phase')~='prepare'and api.raw(scope,'phase')~='cleanup')
        or not api.equal(api.raw(scope,'character'),state.actor)or not api.equal(api.raw(scope,'queue'),state.queue)
        or api.raw(scope,'generation')~=state.generation or not nativePlanPlain(api.raw(scope,'token'))
        or(api.raw(scope,'restored')~=nil and api.raw(scope,'restored')~=false)then return end
    local idle,restore=api.raw(scope,'idleTicks'),api.raw(scope,'restoreToken')
    if idle~=nil and(api.kind(idle)~='number'or idle<0 or idle%1~=0)
        or restore~=nil and not nativePlanData(restore,capture,0)then return end
    local tasks,seen,equipment=api.raw(scope,'tasks'),api.raw(scope,'seen'),api.raw(scope,'equipmentItems')
    if not nativePlanData(tasks,capture,32)or not nativePlanData(seen,capture)or not nativePlanData(equipment,capture)then return end
    for taskToken,task in api.pairs(tasks)do
        if not nativePlanPlain(taskToken)or not nativePlanData(task,capture)
            or not nativePlanOnly(task,{items=true,pickups=true,actions=true,unknownInputs=true,readsEquipment=true})then return end
        local items,pickups,actions=api.raw(task,'items'),api.raw(task,'pickups'),api.raw(task,'actions')
        if not nativePlanData(items,capture)or not nativePlanData(pickups,capture)or not nativePlanData(actions,capture)then return end
        -- Validate each prepared group and implicit reader once per shared
        -- scope. Only the exact queued singleton or full triplet can read.
        local group=state.groups[taskToken]
        if (group or api.raw(task,'readsEquipment'))
            and not nativePlanOwnsMembers(task,seen,state.owners,taskToken,group and 3 or 1)then return end
        for _,pickup in api.pairs(pickups)do
            if not nativePlanData(pickup,capture)or not nativePlanOnly(pickup,{container=true,fullType=true,ambiguous=true})then return end
        end
    end
    -- The mutable scope/task snapshot precedes its native filename callback.
    local seal=api.raw(scope,borrowingMarker)
    if not settlementSealTrusted(scope,borrowingMarker,seal)or not nativePlanPublic()or not state.unchanged()then return end
    local opened,ledger=api.call(seal,scope)
    if not opened or not nativePlanData(ledger,capture)
        or not nativePlanOnly(ledger,{candidates=true,actions=true,handles=true,executors=true,merging=true})then return end
    for _,name in api.pairs({'candidates','actions','handles','executors','merging'})do
        if not nativePlanData(api.raw(ledger,name),capture,32)then return end
    end
    for _ in api.pairs(ledger.handles)do return end
    for _ in api.pairs(ledger.merging)do return end
    local count,found,mapped,candidateFacts=0,false,{},{}
    for index,entry in api.pairs(ledger.candidates)do
        count=count+1
        if api.kind(index)~='number'or index%1~=0 or index<1 or index>#ledger.candidates
            or not nativePlanData(entry,capture)or api.raw(entry,'phase')~='prepare'or api.raw(entry,'ambiguous')then return end
        local step=api.raw(entry,'step')
        if not nativePlanData(step,capture)or not nativePlanRecordCapture(api.raw(step,'operation'),capture)then return end
        local action=api.raw(step,'action')
        local selected=state.groups[api.raw(entry,'owner')]
        local entryBinding=api.raw(step,'borrowing')
        if not selected or not api.equal(selected.fetch,action)or mapped[action]
            or not nativePlanData(entryBinding,capture)or not api.equal(api.raw(entryBinding,'scope'),scope)
            or not api.equal(api.raw(entryBinding,'candidate'),entry)
            or not api.equal(api.raw(ledger.actions,action),entry)then return end
        local entryFacts=nativePlanCandidate(api.raw(step,'operation'),api.raw(entry,'owner'),selected,entry,capture,
            api.equal(entry,candidate)and facts or nil)
        if not entryFacts or not nativePlanClaim(tasks,equipment,api.raw(entry,'owner'),selected,entryFacts)then return end
        local executors=api.raw(ledger.executors,action)
        if not nativePlanData(executors,capture,1)or not api.equal(api.raw(executors,api.raw(entry,'id')),entry)then return end
        mapped[action]=true
        candidateFacts[entry]=api.equal(entry,candidate)and facts or entryFacts
        if api.equal(entry,candidate)then found=true end
    end
    if count~=#ledger.candidates or not found then return end
    local actions,executors=0,0
    for action in api.pairs(ledger.actions)do if not mapped[action]then return end;actions=actions+1 end
    for action in api.pairs(ledger.executors)do if not mapped[action]then return end;executors=executors+1 end
    if actions~=count or executors~=count then return end
    state.scopes[scope]=candidateFacts
    return candidateFacts[candidate]
end
-- The same private-record parser serves standalone and cohort observations.
-- Capture each real record before metadata for another token can mutate it.
local function nativePlanRecord(state,action,token,allowActive,capture,group)
    local api=nativePlanReads
    if not nativePlanPlain(token)or api.kind(action)~='table'then return false end
    local seal=api.raw(token,operationMarker)
    if not operationSealTrusted(token,seal)or not nativePlanPublic()then return false end
    local opened,record=api.call(seal,token)
    if not opened or not nativePlanPlain(record)or not nativePlanPublic()
        or not api.equal(nativePlanOwn(action,'character'),state.actor)
        or not api.equal(nativePlanOwn(action,'toolkitQueueOperation'),token)
        or not api.equal(api.raw(record,'character'),state.actor)or not api.equal(api.raw(record,'queue'),state.queue)
        or not api.equal(api.raw(record,'token'),token)or api.raw(record,'generation')~=state.generation
        or api.raw(record,'preparationScope')~=nil or api.raw(record,'settlement')~=nil then return false end
    if api.raw(token,'toolkitCancelled')or not group and api.raw(token,'toolkitPickups')~=nil
        or api.raw(token,'toolkitContinuations')~=nil and api.raw(token,'toolkitContinuations')~=0 then return false end
    for _,name in api.pairs(api.actionFields)do if nativePlanOwn(action,name)then return false end end
    local steps,actions,borrowings=api.raw(record,'steps'),api.raw(record,'actions'),api.raw(record,'borrowings')
    if not nativePlanPlain(steps)or not nativePlanPlain(actions)or not nativePlanPlain(borrowings)then return false end
    if group then
        if api.raw(record,'phase')~='prepare'or api.raw(token,'toolkitStarted')then return false end
        local hints=api.raw(token,'toolkitPickups')
        if not nativePlanData(hints,capture,1)or not api.equal(api.raw(hints,group.item),group.source)
            or not api.equal(nativePlanOwn(group.fetch,'item'),group.item)
            or not api.equal(nativePlanOwn(group.body,'item'),group.item)
            or not api.equal(nativePlanOwn(group.fetch,'srcContainer'),group.source)
            or not api.equal(nativePlanOwn(group.fetch,'destContainer'),group.destination)then return false end
        local members={group.approach,group.fetch,group.body}
        local count=0
        for key in api.pairs(steps)do count=count+1;if key~=1 and key~=2 and key~=3 then return false end end
        if count~=3 then return false end
        count=0
        for member in api.pairs(actions)do
            count=count+1
            if not api.equal(member,group.approach)and not api.equal(member,group.fetch)and not api.equal(member,group.body)then return false end
        end
        if count~=3 or not nativePlanRecordCapture(record,capture)then return false end
        local binding=api.raw(borrowings,1)
        for key in api.pairs(borrowings)do if key~=1 then return false end end
        for index,member in api.pairs(members)do
            local step=api.raw(steps,index)
            if not nativePlanPlain(step)or not api.equal(api.raw(actions,member),step)
                or not api.equal(api.raw(step,'operation'),record)or not api.equal(api.raw(step,'action'),member)
                or api.raw(step,'state')~='pending'or api.raw(step,'started')
                or not nativePlanPending(state,record,token,member,false,step)then return false end
            for _,name in api.pairs(api.actionFields)do if nativePlanOwn(member,name)then return false end end
            for _,name in api.pairs(api.stepFields)do
                if name~='borrowing'and api.raw(step,name)~=nil then return false end
            end
            if index==2 then
                if api.raw(step,'phase')~=(binding and 'prepare'or 'body')
                    or not api.equal(api.raw(step,'borrowing'),binding)then return false end
            elseif api.raw(step,'phase')~='body'or api.raw(step,'borrowing')~=nil then return false end
        end
        local facts
        if binding then facts=nativePlanBorrowing(state,record,token,group,binding,capture)
        else facts={hasBorrowing=false}end
        return facts~=nil and facts~=false,facts
    end
    for _ in api.pairs(borrowings)do return false end
    local step=api.raw(steps,1)
    if not nativePlanPlain(step)or not api.equal(api.raw(actions,action),step)then return false end
    for key in api.pairs(steps)do if key~=1 then return false end end
    for key in api.pairs(actions)do if not api.equal(key,action)then return false end end
    if not api.equal(api.raw(step,'operation'),record)or not api.equal(api.raw(step,'action'),action)
        or api.raw(step,'phase')~='body'or api.raw(step,'state')~='pending'then return false end
    for _,name in api.pairs(api.stepFields)do if api.raw(step,name)~=nil then return false end end
    return nativePlanPending(state,record,token,action,allowActive,step)and nativePlanRecordCapture(record,capture)
end
local function nativePlanValidate(lease,...)
    local api=nativePlanReads
    local arity=api.count('#',...)
    if arity<2 or arity>3 then return false end
    local queue,action,allowActive=...
    if allowActive~=nil and allowActive~=false and allowActive~=true then return false end
    local state=nativePlanContext(queue,action)
    if not state or api.kind(action)~='table'then return false end
    local capture,unchanged
    if lease then
        capture,unchanged=nativePlanCapture(state)
        if not capture then return false end
    end
    if not nativePlanRecord(state,action,state.token,allowActive,capture)
        or not nativePlanCommon(state)or not nativePlanRows(state,false)then return false end
    if not lease then return true end
    if unchanged()then return unchanged end
    return false
end
function Settlement.nativePlanSingleton(...)
    return nativePlanValidate(false,...)==true
end
function Settlement.nativePlanLease(...)
    local check=nativePlanValidate(true,...)
    if nativePlanReads.kind(check)=='function'then return check end
end
function Settlement.nativePlanCohort(...)
    local arity=nativePlanReads.count('#',...)
    if arity~=1 and arity~=2 then return end
    local queue,groups=...
    local state=nativePlanContext(queue)
    if not state then return end
    local rows=nativePlanRows(state,true,groups)
    if not rows then return end
    local capture,unchanged=nativePlanCapture(state,rows,groups)
    if not capture then return end
    state.scopes,state.unchanged={},unchanged
    local inputFacts={}
    for index=1,#rows do
        local row=rows[index]
        if not row.groupChild then
            local valid,facts=nativePlanRecord(state,row.action,row.token,row.allowActive,capture,row.group)
            if not valid then return end
            if row.group then
                inputFacts[row.token]=facts
                capture(facts)
                if facts.sourceOwner then capture(facts.sourceOwner)end
                if facts.equipmentReaders then capture(facts.equipmentReaders)end
            end
        end
    end
    capture(inputFacts)
    if nativePlanCommon(state)and unchanged()then return unchanged,inputFacts end
end

-- Queue calls this only after removing its validated whole operation and
-- invalidating the token. No native effect was admitted, so there is nothing
-- to complete or return; retain the historical claim as an explicit waiver.
function Settlement.discardUnstartedPickups(queue,token,members)
    -- Removed source-enrolled groups do not reach settled or queue reset.
    -- Retire only exact absent, never-started private preparation/body pairs.
    if type(members)=="table" and getmetatable(members)==nil then
        for _, member in ipairs(members) do
            local plan=optionalPlans[member] or optionalBodies[member]
            if plan and plan.queue==queue and plan.token==token and queue.queue==plan.list
                and ISTimedActionQueue.queues[plan.actor]==queue and queue.character==plan.actor
                and queue:indexOf(plan.pickup)==-1 and queue:indexOf(plan.body)==-1
                and not plan.pickup.action and not plan.pickup.started and not plan.body.action and not plan.body.started
                and not plan.step.started and plan.candidate.phase=="prepare" and not plan.action then
                optionalPlans[plan.pickup],optionalBodies[plan.body]=nil,nil
                plan.consumed,plan.state=true,"revoked"
            end
        end
    end
    local api=nativePlanReads
    local state=nativePlanContext(queue)
    if not state or not nativePlanPlain(token)or api.raw(token,'toolkitCancelled')~=true
        or api.raw(token,'toolkitStarted')or api.raw(token,'toolkitContinuations')~=nil
            and api.raw(token,'toolkitContinuations')~=0
        or not nativePlanPlain(members)or #members<1 or #members>32 then return false end
    local selected,count={},0
    for index,action in api.pairs(members)do
        count=count+1
        if api.kind(index)~='number'or index%1~=0 or index<1 or index>#members
            or api.kind(action)~='table'or selected[action]
            or not api.equal(nativePlanOwn(action,'character'),state.actor)
            or not api.equal(nativePlanOwn(action,'toolkitQueueOperation'),token)then return false end
        selected[action]=token
    end
    if count~=#members then return false end
    for _,action in api.pairs(state.list)do
        if selected[action]or api.equal(nativePlanOwn(action,'toolkitQueueOperation'),token)then return false end
    end
    state.action,state.token=api.raw(members,1),token
    local capture,unchanged=nativePlanCapture(state)
    if not capture or not capture(members)or not capture(Settlement,{'discardUnstartedPickups'})then return false end
    for action in api.pairs(selected)do capture(action)end
    local seal=api.raw(token,operationMarker)
    if not operationSealTrusted(token,seal)or not nativePlanPublic()then return false end
    local opened,record=api.call(seal,token)
    if not opened or not nativePlanPlain(record)or not api.equal(api.raw(record,'character'),state.actor)
        or not api.equal(api.raw(record,'queue'),queue)or not api.equal(api.raw(record,'token'),token)
        or api.raw(record,'generation')~=state.generation or api.raw(record,'phase')~='prepare'
        or api.raw(record,'preparationScope')~=nil or api.raw(record,'settlement')~=nil
        or not nativePlanRecordCapture(record,capture)then return false end
    local steps,actions,borrowings=record.steps,record.actions,record.borrowings
    local seen,bindings={},{}
    count=0
    for index,step in api.pairs(steps)do
        count=count+1
        if api.kind(index)~='number'or index%1~=0 or index<1 or index>#members
            or not nativePlanPlain(step)then return false end
        local action=api.raw(step,'action')
        if not selected[action]or seen[action]or not api.equal(api.raw(actions,action),step)
            or not api.equal(api.raw(step,'operation'),record)or api.raw(step,'state')~='pending'
            or(api.raw(step,'phase')~='body'and api.raw(step,'phase')~='prepare')or api.raw(step,'started')then return false end
        seen[action]=true
        local transaction=nativePlanOwn(action,'transactionId')
        if nativePlanOwn(action,'action')or nativePlanOwn(action,'started')
            or nativePlanOwn(action,'toolkitNativeTransaction')~=nil or nativePlanOwn(action,'toolkitNativeKind')~=nil
            or transaction~=nil and transaction~=0 then return false end
        for _,name in api.pairs(api.actionFields)do if nativePlanOwn(action,name)then return false end end
        for _,name in api.pairs(api.stepFields)do if name~='borrowing'and api.raw(step,name)~=nil then return false end end
        local binding=api.raw(step,'borrowing')
        if binding~=nil then if bindings[binding]then return false end;bindings[binding]=step end
    end
    if count~=#members then return false end
    count=0
    for action in api.pairs(actions)do if not seen[action]then return false end;count=count+1 end
    if count~=#members then return false end
    local candidates,covered,releases={},{},{}
    count=0
    for index,binding in api.pairs(borrowings)do
        count=count+1
        if api.kind(index)~='number'or index%1~=0 or index<1 or index>#borrowings
            or not nativePlanData(binding,capture)or not nativePlanOnly(binding,{scope=true,candidate=true})then return false end
        local step=bindings[binding]
        local scope,candidate=api.raw(binding,'scope'),api.raw(binding,'candidate')
        if not step or step.phase~='prepare'or not nativePlanData(scope,capture)
            or not nativePlanData(candidate,capture)or candidates[candidate]
            or not nativePlanOnly(candidate,{id=true,fullType=true,source=true,destination=true,owner=true,
                phase=true,sourceOwner=true,step=true,ambiguous=true})
            or candidate.phase~='prepare'or candidate.ambiguous or not api.equal(candidate.owner,token)
            or not api.equal(candidate.step,step)or candidate.source==nil or candidate.destination==nil
            or api.equal(candidate.source,candidate.destination)or api.kind(candidate.id)~='number'or candidate.id%1~=0
            or api.kind(candidate.fullType)~='string'or candidate.fullType==''
            or not api.equal(api.raw(scope,'marker'),deferredMarker)or not api.equal(scope.character,state.actor)
            or not api.equal(scope.queue,queue)or scope.generation~=state.generation
            or(scope.phase~='prepare'and scope.phase~='cleanup')then return false end
        if candidate.sourceOwner~=nil and(not nativePlanData(candidate.sourceOwner,capture)
            or not nativePlanOnly(candidate.sourceOwner,{id=true,fullType=true})
            or api.kind(candidate.sourceOwner.id)~='number'or candidate.sourceOwner.id%1~=0
            or api.kind(candidate.sourceOwner.fullType)~='string'or candidate.sourceOwner.fullType=='')then return false end
        local fetch=step.action
        if not api.equal(nativePlanOwn(fetch,'srcContainer'),candidate.source)
            or not api.equal(nativePlanOwn(fetch,'destContainer'),candidate.destination)then return false end
        local hint=nativePlanOwn(fetch,'item')
        if hint==nil or covered[hint]then return false end
        covered[hint]=candidate.source
        local release=releases[scope]
        if not release then
            local tasks,scopeSeen=api.raw(scope,'tasks'),api.raw(scope,'seen')
            if not nativePlanData(tasks,capture,32)or not nativePlanData(scopeSeen,capture)then return false end
            local task=api.raw(tasks,token)
            if not nativePlanData(task,capture)
                or not nativePlanOnly(task,{items=true,pickups=true,actions=true,unknownInputs=true,readsEquipment=true})
                or not nativePlanData(task.items,capture)or not nativePlanData(task.pickups,capture)
                or not nativePlanData(task.actions,capture,32)then return false end
            if not nativePlanOwnsMembers(task,scopeSeen,selected,token,#members)then return false end
            for otherToken,other in api.pairs(tasks)do
                if not api.equal(otherToken,token)then
                    if api.equal(other,task)or not nativePlanData(other,capture)
                        or not nativePlanData(other.actions,capture)
                        or nativePlanOverlaps(other.actions,selected)then return false end
                end
            end
            local sourceSeal=api.raw(scope,borrowingMarker)
            if not settlementSealTrusted(scope,borrowingMarker,sourceSeal)then return false end
            local valid,ledger=api.call(sourceSeal,scope)
            if not valid or not nativePlanData(ledger,capture)then return false end
            for _,name in api.pairs({'candidates','actions','handles','executors','merging'})do
                if not nativePlanData(api.raw(ledger,name),capture,32)then return false end
            end
            release={scope=scope,tasks=tasks,seen=scopeSeen,task=task,ledger=ledger,ids={}}
            releases[scope]=release
        end
        local ledger=release.ledger
        if not api.equal(api.raw(ledger.actions,fetch),candidate)or api.raw(ledger.handles,fetch)~=nil
            or api.raw(ledger.merging,fetch)~=nil then return false end
        local executors=api.raw(ledger.executors,fetch)
        if not nativePlanData(executors,capture,1)or not api.equal(api.raw(executors,candidate.id),candidate)then return false end
        local occurrences,size=0,0
        for key,entry in api.pairs(ledger.candidates)do
            size=size+1
            if api.kind(key)~='number'or key%1~=0 or key<1 or key>#ledger.candidates or not nativePlanPlain(entry)then return false end
            if api.equal(entry,candidate)then occurrences=occurrences+1 end
        end
        if size~=#ledger.candidates or occurrences~=1 then return false end
        if release.ids[candidate.id]then return false end
        release.ids[candidate.id]=candidate
        candidates[candidate]={scope=scope,fetch=fetch};bindings[binding]=nil
    end
    if count~=#borrowings then return false end
    for _ in api.pairs(bindings)do return false end
    local hints=api.raw(token,'toolkitPickups')
    if hints~=nil then
        if not nativePlanData(hints,capture,32)then return false end
        for item,source in api.pairs(hints)do
            if not api.equal(covered[item],source)and #borrowings>0 then return false end
        end
        for item,source in api.pairs(covered)do if not api.equal(api.raw(hints,item),source)then return false end end
    elseif #borrowings>0 then return false end
    for scope,release in api.pairs(releases)do
        for id,pickup in api.pairs(release.task.pickups)do
            local candidate=release.ids[id]
            if not candidate or not nativePlanData(pickup,capture)
                or not nativePlanOnly(pickup,{container=true,fullType=true,ambiguous=true})or pickup.ambiguous
                or pickup.fullType~=candidate.fullType or not api.equal(pickup.container,candidate.source)then return false end
        end
        for id in api.pairs(release.ids)do if api.raw(release.task.pickups,id)==nil then return false end end
        local ledger=release.ledger
        for _,candidate in api.pairs(ledger.candidates)do
            local owner=candidates[candidate]
            if owner and not api.equal(owner.scope,scope)then return false end
        end
        for fetch,candidate in api.pairs(ledger.actions)do
            local owner=candidates[candidate]
            if owner and(not api.equal(owner.scope,scope)or not api.equal(owner.fetch,fetch))then return false end
        end
        for fetch,executors in api.pairs(ledger.executors)do
            if not nativePlanData(executors,capture,32)then return false end
            for id,candidate in api.pairs(executors)do
                local owner=candidates[candidate]
                if owner and(id~=candidate.id or not api.equal(owner.scope,scope)or not api.equal(owner.fetch,fetch))then return false end
            end
        end
    end
    if not nativePlanCommon(state,selected)or not unchanged()then return false end
    for candidate in api.pairs(candidates)do candidate.phase='waived';candidate.waiverReason='cancelled-before-start'end
    -- Retain the waived candidate in record.borrowings as history, but release
    -- only this never-admitted operation's live producer claims. All writes
    -- below are to the exact plain tables checked above, with no callbacks.
    for scope,release in api.pairs(releases)do
        release.tasks[token]=nil
        for member in api.pairs(selected)do release.seen[member]=nil end
        local ledger=release.ledger
        for candidate,owner in api.pairs(candidates)do
            if api.equal(owner.scope,scope)then ledger.actions[owner.fetch]=nil;ledger.executors[owner.fetch]=nil end
        end
        local write,size=1,#ledger.candidates
        for read=1,size do
            local candidate=api.raw(ledger.candidates,read)
            if not candidates[candidate]then ledger.candidates[write]=candidate;write=write+1 end
        end
        for index=write,size do ledger.candidates[index]=nil end
    end
    return true
end

local explicitEquipmentRole={adler=1522744840,line=98}
local explicitEquipmentMatches=executionProof and executionProof.matches
local retainingExplicitEquipment=false
local function explicitPickupCapture(candidate,capture)
    local api=nativePlanReads
    if not nativePlanData(candidate,capture)then return false end
    for _,name in api.pairs({'sourceOwner','step','proof','member'})do
        local value=api.raw(candidate,name)
        if value~=nil and not nativePlanData(value,capture)then return false end
    end
    local proof=api.raw(candidate,'proof')
    if proof then
        for _,name in api.pairs({'members','byId','attempts','obligation'})do
            if not nativePlanData(api.raw(proof,name),capture,32)then return false end
        end
        for _,member in api.pairs(proof.members)do if not nativePlanData(member,capture)then return false end end
        for _,attempt in api.pairs(proof.attempts)do
            if not nativePlanData(attempt,capture)or not nativePlanData(attempt.members,capture,32)then return false end
        end
    end
    return true
end
-- A later explicit command has its own operation. Only the private failed,
-- never-allocated optional plan may relinquish the earlier earned loan. The
-- caller has already authenticated the real native equipment effect receipt.
captureOptionalEquipment=function(action,queue)
    if getmetatable(action)~=ISEquipWeaponAction then return false end
    local actor,item=action.character,action.item
    local bucket=returnFailures[actor]
    if not item or not bucket or bucket.queue~=queue or bucket.activeQueue~=queue
        or bucket.activeGeneration~=(queue.toolkitOperationGeneration or 0)or bucket.activeCount==0 then return false end
    local selected,plan
    for _,failure in ipairs(bucket.entries)do
        if failure.kind=='optional-unallocated'and failure.state=='blocked'and failure.item==item then
            if selected then return false end
            selected,plan=failure,failure.plan
        end
    end
    if not selected or not plan or plan.failure~=selected or plan.item~=item or plan.actor~=actor
        or plan.queue~=queue or plan.generation~=(queue.toolkitOperationGeneration or 0)
        or plan.state~='blocked'or not plan.bodySettled or not plan.action or plan.action.action or plan.action.started
        or optionalGenerated[plan.action]~=plan then return false end
    return {failure=selected,plan=plan,item=item,queue=queue,generation=plan.generation,
        candidate=plan.candidate,record=plan.record,scope=plan.scope,action=plan.action}
end
local function retainEarlierOptionalEquipment(action,facts,state,capture,unchanged,effect)
    local api=nativePlanReads
    local actor,item=state.actor,nativePlanOwn(action,'item')
    local prior=effect.optionalEquipment
    if not nativePlanData(prior,capture)or prior.item~=item or prior.queue~=state.queue
        or prior.generation~=state.generation then return false end
    local root=actor:getInventory()
    local primary,twoHands=nativePlanOwn(action,'primary'),nativePlanOwn(action,'twoHands')
    if item==nil or(primary~=true and primary~=false)or(twoHands~=true and twoHands~=false)
        or actor:isDead()or getSpecificPlayer(actor:getPlayerNum())~=actor
        or root:getItemById(facts.id)~=item or item:getContainer()~=root or item:getIsCraftingConsumed()
        or (primary and actor:getPrimaryHandItem()or not primary and actor:getSecondaryHandItem())~=item
        or twoHands and(actor:getPrimaryHandItem()~=item or actor:getSecondaryHandItem()~=item)
        or not unchanged()then return false end
    capture(returnFailures,{actor})
    local bucket=api.raw(returnFailures,actor)
    if not bucket then return unchanged()end
    if not nativePlanData(bucket,capture)or bucket.queue~=state.queue
        or not nativePlanData(bucket.entries,capture,MAX_RETURN_FAILURES)then return false end
    local selected,plan,index
    for position,failure in api.pairs(bucket.entries)do
        if not nativePlanData(failure,capture)then return false end
        if failure.kind=='optional-unallocated'and failure.state=='blocked'and failure.item==item then
            if selected then return false end
            selected,plan,index=failure,failure.plan,position
        end
    end
    if not selected or selected~=prior.failure or plan~=prior.plan or plan.candidate~=prior.candidate
        or plan.record~=prior.record or plan.scope~=prior.scope or plan.action~=prior.action then return false end
    if not nativePlanData(plan,capture)or plan.failure~=selected or plan.state~='blocked'
        or not plan.bodySettled or plan.actor~=actor or plan.queue~=state.queue or plan.generation~=state.generation
        or selected.queue~=state.queue or selected.generation~=state.generation
        or selected.record~=plan.record or selected.scope~=plan.scope or selected.candidate~=plan.candidate
        or selected.action~=plan.action or selected.source~=root or selected.destination~=plan.destination
        or plan.item~=item or plan.root~=root or plan.id~=facts.id or plan.fullType~=facts.fullType
        or selected.itemId~=facts.id or selected.itemType~=facts.fullType
        or not plan.action or not capture(plan.action)or not capture(optionalGenerated,{plan.action})
        or api.raw(optionalGenerated,plan.action)~=plan
        or plan.action.action~=nil or plan.action.started or state.queue:indexOf(plan.action)~=-1
        or plan.action.item~=item or plan.action.srcContainer~=root or plan.action.destContainer~=plan.destination
        or plan.action.toolkitQueueOperation~=plan.token or plan.token==action.toolkitQueueOperation
        or not nativePlanRecordCapture(plan.record,capture)or not nativePlanData(plan.scope,capture)
        or not explicitPickupCapture(plan.candidate,capture)
        or not optionalQueue(plan)or not operationLive(plan.record)or not borrowingLive(plan.scope)
        or not optionalEarned(plan)or optionalItem(plan)~=item or plan.candidate.owner~=plan.token
        or plan.candidate.destination~=root or plan.candidate.source~=plan.destination
        or plan.candidate.id~=facts.id or plan.candidate.fullType~=facts.fullType
        or plan.destination:getItemById(facts.id)~=nil or isClient()~=plan.candidate.proof.client
        or root:getItemById(facts.id)~=item or item:getContainer()~=root or not unchanged()then return false end
    plan.candidate.phase,plan.candidate.waiverReason='waived','explicit-equipment-intent'
    plan.state='retired';optionalGenerated[plan.action]=nil
    table.remove(bucket.entries,index)
    bucket.count,bucket.revision=bucket.count-1,bucket.revision+1
    if bucket.activeQueue==state.queue and bucket.activeGeneration==state.generation then
        bucket.activeCount=math.max(0,bucket.activeCount-1)
    end
    return true
end
local function retainExplicitEquipment(action,receipt)
    local api=nativePlanReads
    if not nativePlanPublic()or api.kind(action)~='table'then return false end
    local actor,token=nativePlanOwn(action,'character'),nativePlanOwn(action,'toolkitQueueOperation')
    if actor==nil or not nativePlanPlain(token)or api.raw(token,'toolkitCancelled')then return false end
    local capture,unchanged=nativePlanMirror()
    capture(action);capture(token)
    capture(api.globals,{'PZSurvivorToolkit','ISTimedActionQueue','getFilenameOfClosure','getFirstLineOfClosure',
        'getModFileReader','getGameFilesInput','getSpecificPlayer','getTimestampMs','isClient'})
    capture(Toolkit,{'ActionQueueSettlement','ActionQueueTidyIntent'})
    capture(Settlement,{'retainExplicitEquipment'})
    capture(executionProof,{'closure','matches'})
    local seal=api.raw(token,operationMarker)
    local record,step,state
    local borrowed=false
    if seal~=nil then
        if not operationSealTrusted(token,seal)or not unchanged()then return false end
        local opened
        opened,record=api.call(seal,token)
        if not opened or not nativePlanPlain(record)or not api.equal(record.token,token)or not api.equal(record.character,actor)
            or not nativePlanPlain(record.actions)or not nativePlanPlain(record.borrowings)then return false end
        step=api.raw(record.actions,action)
        if not nativePlanPlain(step)or not api.equal(step.operation,record)or not api.equal(step.action,action)then return false end
        for _ in api.pairs(record.borrowings)do borrowed=true;break end
        if not borrowed then
            local bucket=api.raw(returnFailures,actor)
            if not bucket or bucket.activeQueue~=record.queue or bucket.activeGeneration~=record.generation
                or bucket.activeCount==0 then return unchanged()end
        end
        state=nativePlanContext(record.queue,action)
        if not state or not api.equal(record.queue,state.queue)or record.generation~=state.generation
            or record.settlement~=nil or record.preparationScope~=nil or not nativePlanCommon(state)
            or step.phase~='body'or step.required or step.returning or step.preparation or step.prerequisites~=nil
            or not nativePlanRecordCapture(record,capture)then return false end
    else
        -- The editor may never have tracked this later hand command. Do not
        -- create an operation: only its existing confirmed native intent receipt
        -- may retire the exact earlier optional plan captured before the effect.
        local registry=api.raw(api.globals,'ISTimedActionQueue')
        local queues=nativePlanOwn(registry,'queues')
        state=nativePlanContext(nativePlanPlain(queues)and api.raw(queues,actor),action)
        if not state or getmetatable(action)~=ISEquipWeaponAction or not nativePlanCommon(state,nil,true)then return false end
    end
    if not capture(state.queue)or not capture(state.list)then return false end
    local registry=api.raw(api.globals,'ISTimedActionQueue');local queues=nativePlanOwn(registry,'queues')
    capture(registry,{'queues'});capture(queues,{actor})
    for _,binding in api.pairs(record and record.borrowings or {})do
        if not nativePlanData(binding,capture)or not nativePlanData(binding.scope,capture)
            or not explicitPickupCapture(binding.candidate,capture)then return false end
    end
    if not nativePlanData(receipt,capture)then return false end
    local effectSeal=api.raw(receipt,effectMarker)
    if not settlementSealTrusted(receipt,effectMarker,effectSeal)or not unchanged()then return false end
    local accepted,effect=api.call(effectSeal,receipt)
    if not accepted or not nativePlanData(effect,capture)or effect.confirmed~=true
        or not api.equal(effect.action,action)or not api.equal(effect.native,nativePlanOwn(action,'action'))or effect.native==nil
        or not api.equal(effect.character,actor)or not api.equal(effect.queue,state.queue)or effect.generation~=state.generation
        or effect.transaction~=nativePlanOwn(action,'toolkitNativeTransaction')or effect.kind~=nativePlanOwn(action,'toolkitNativeKind')
        or effect.terminal~=nil and effect.terminal~='completed'then return false end
    local intent=api.raw(Toolkit,'ActionQueueTidyIntent')
    local getter=nativePlanPlain(intent)and api.raw(intent,'confirmedEquipmentIntent')
    local firstLine=api.raw(api.globals,'getFirstLineOfClosure')
    if api.kind(getter)~='function'or api.kind(firstLine)~='function'or api.kind(explicitEquipmentMatches)~='function'
        or not api.equal(api.raw(executionProof,'matches'),explicitEquipmentMatches)then return false end
    capture(intent,{'confirmedEquipmentIntent'})
    if not editLedgerOrigin(getter,'ActionQueueTidyIntent.lua')or not unchanged()then return false end
    local lineOK,line=api.call(firstLine,getter)
    if not lineOK or line~=explicitEquipmentRole.line or not unchanged()then return false end
    local sourceOK,source=api.call(explicitEquipmentMatches,'media/lua/client/PZSurvivorToolkit/ActionQueueTidyIntent.lua',
        explicitEquipmentRole.adler,'PZSurvivorToolkit',true)
    if not sourceOK or source~=true or not unchanged()then return false end
    local intentOK,facts=api.call(getter,action,receipt)
    if not intentOK or not nativePlanData(facts,capture,2)or not nativePlanOnly(facts,{id=true,fullType=true})
        or api.kind(facts.id)~='number'or facts.id%1~=0 or api.kind(facts.fullType)~='string'or facts.fullType==''
        or not unchanged()then return false end
    local requested=nativePlanOwn(action,'item')
    if requested==nil or requested:getID()~=facts.id or requested:getFullType()~=facts.fullType
        or not unchanged()then return false end
    if not borrowed then
        if isClient() and effect.required~=true then return false end
        return retainEarlierOptionalEquipment(action,facts,state,capture,unchanged,effect)
    end
    local found,binding
    for _,entry in api.pairs(record.borrowings)do
        local candidate=entry.candidate
        if candidate.id==facts.id and candidate.fullType==facts.fullType then
            if found then return false end
            found,binding=candidate,entry
        end
    end
    if not found then return true end
    if found.phase=='waived'or found.phase=='completed'then return true end
    if found.phase~='prepare'and found.phase~='active'or found.ambiguous or found.returning or found.plannedReturn
        or not api.equal(found.owner,token)or found.proof==nil or found.member==nil then return false end
    local scope,fetch=binding.scope,found.step and found.step.action
    if not nativePlanPlain(found.step)or not api.equal(found.step.operation,record)
        or not api.equal(api.raw(record.actions,fetch),found.step)or not api.equal(found.step.borrowing,binding)
        or not api.equal(scope.marker,deferredMarker)or scope.phase=='retired'or not api.equal(scope.character,actor)
        or not api.equal(scope.queue,state.queue)or scope.generation~=state.generation then return false end
    local scopeSeal=api.raw(scope,borrowingMarker)
    if not settlementSealTrusted(scope,borrowingMarker,scopeSeal)or not unchanged()then return false end
    local scopeOK,ledger=api.call(scopeSeal,scope)
    if not scopeOK or not nativePlanData(ledger,capture)then return false end
    for _,name in api.pairs({'actions','handles','executors','merging','candidates'})do
        if not nativePlanData(api.raw(ledger,name),capture,32)then return false end
    end
    local occurrences=0
    for _,entry in api.pairs(ledger.candidates)do
        if not nativePlanData(entry,capture)then return false end
        if api.equal(entry,found)then occurrences=occurrences+1
        elseif entry.id==facts.id and entry.fullType==facts.fullType and entry.phase~='waived'and entry.phase~='completed'then return false end
    end
    if occurrences~=1 then return false end
    local handle=api.raw(ledger.handles,fetch)
    if not api.equal(api.raw(ledger.actions,fetch),found)or api.raw(ledger.merging,fetch)~=nil
        or not nativePlanData(handle,capture)then return false end
    local pickupSeal=api.raw(handle,returnMarker)
    if not settlementSealTrusted(handle,returnMarker,pickupSeal)or not unchanged()then return false end
    local pickupOK,pickup=api.call(pickupSeal,handle)
    local member,attempt=found.member,found.proof.attempts[1]
    local executors=api.raw(ledger.executors,fetch)
    if not pickupOK or not api.equal(pickup,found.proof)or not nativePlanData(executors,capture,1)
        or not api.equal(api.raw(executors,facts.id),found)or not api.equal(pickup.scope,scope)
        or not api.equal(pickup.token,token)or pickup.direction~='pickup'or not api.equal(pickup.obligation,handle)
        or not api.equal(handle.token,token)or pickup.native==nil
        or not api.equal(pickup.action,fetch)or not api.equal(pickup.native,nativePlanOwn(fetch,'action'))
        or not api.equal(pickup.character,actor)or not api.equal(pickup.queue,state.queue)or pickup.generation~=state.generation
        or not api.equal(pickup.source,found.source)or not api.equal(pickup.destination,found.destination)
        or pickup.invalid or pickup.stopped or pickup.sequenceError or pickup.continuing or pickup.next
        or #pickup.members~=1 or #pickup.attempts~=1 or not nativePlanPlain(attempt)
        or not api.equal(pickup.members[1],member)or not api.equal(pickup.byId[facts.id],member)
        or member.id~=facts.id or member.fullType~=facts.fullType or not api.equal(member.borrowed,found)
        or member.attempt~=1 or #attempt.members~=1 or not api.equal(attempt.members[1],member)
        or not api.equal(pickup.active,attempt)or attempt.ordinal~=1 or attempt.phase~='perform'
        or attempt.invalid
        or attempt.terminal~=nil and attempt.terminal~='waiting'and attempt.terminal~='completed'then return false end
    local authority=pickup.client and'completed'or'native'
    if found.phase=='prepare'or member.completed~=true or attempt.terminal~='completed'or attempt.authority~=authority then
        if attempt.finished and not attempt.succeeded or attempt.authority~=nil and attempt.authority~='unavailable'
            and attempt.authority~=authority or not attempt.deadline or api.kind(getTimestampMs)~='function'
            or getTimestampMs()>=attempt.deadline or not unchanged()then return false end
        return nil -- Existing Compat.poll before Intent.update owns observation/retry.
    end
    if found.step.state~='earned'or not attempt.finished or not attempt.succeeded or not pickup.ended
        or found.attempt~=1 or found.authority~=attempt.authority
        or found.transaction~=(pickup.client and attempt.transaction or 0)then return false end
    local item=nativePlanOwn(action,'item')
    local primary,twoHands=nativePlanOwn(action,'primary'),nativePlanOwn(action,'twoHands')
    if item==nil or(primary~=true and primary~=false)or(twoHands~=true and twoHands~=false)then return false end
    local root=actor:getInventory()
    local held
    if primary then held=actor:getPrimaryHandItem()else held=actor:getSecondaryHandItem()end
    if actor:isDead()or getSpecificPlayer(actor:getPlayerNum())~=actor or isClient()~=pickup.client
        or not api.equal(root,found.destination)or not api.equal(root:getItemById(facts.id),item)
        or item:getID()~=facts.id or item:getFullType()~=facts.fullType or not api.equal(item:getContainer(),root)
        or item:getIsCraftingConsumed()or found.source:getItemById(facts.id)~=nil
        or not api.equal(held,item)
        or twoHands and(not api.equal(actor:getPrimaryHandItem(),item)or not api.equal(actor:getSecondaryHandItem(),item))
        or not api.equal(root:getItemById(facts.id),item)or not unchanged()then return false end
    found.phase='waived';found.waiverReason='explicit-equipment-intent'
    return true
end
function Settlement.retainExplicitEquipment(action,receipt)
    if retainingExplicitEquipment then return false end
    retainingExplicitEquipment=true
    local ok,result=nativePlanReads.call(retainExplicitEquipment,action,receipt)
    retainingExplicitEquipment=false
    if ok then return result end
    return false
end

return Settlement
