-- Observe native outcomes for borrowed world tools. Host replication can
-- invalidate the current action before Done, while its terminal receipt can
-- arrive after the queue has advanced. Neither event alone proves payment.
local Toolkit = PZSurvivorToolkit
local Proof = require 'PZSurvivorToolkit/SourceProof'
local Ground = require 'PZSurvivorToolkit/ActionQueueShovelGround'
local observeGroundInputs, groundEffectVisible, groundPending = Ground.observeInputs, Ground.effectVisible, Ground.pending
local Cleaning = require 'PZSurvivorToolkit/ActionQueueCleaning'
local cleaning, observeCleaningInputs, lastDoseVisible = Cleaning.applies, Cleaning.observeInputs, Cleaning.lastDoseVisible
local ashesRemoved = require('PZSurvivorToolkit/ActionQueueAshes').completed
local Fuel = require 'PZSurvivorToolkit/ActionQueueVehicleFuel'
local Plants = require 'PZSurvivorToolkit/ActionQueueVegetation'
local usedSelectedAxe, treeFelled, bushRemoved = Plants.usedSelectedAxe, Plants.treeFelled, Plants.bushRemoved
local same = require('PZSurvivorToolkit/ActionQueueToolPreparation').sameSelection
local Outcomes = {}

local function registerReceipts(bodyMarker, childMarker, observePaid)
    -- Acknowledgements receives first. Capture the authenticated Started
    -- receipt while the exact row is still current; observe remains valid after
    -- native Done advances the queue and the terminal packet follows it.
    Events.OnServerCommand.Add(function(module,name,args)
        if module~='PZSurvivorToolkitActions' or name~='State' or not isClient() or type(args)~='table' then return end
        for actor,queue in pairs(ISTimedActionQueue.queues) do
            local action=queue.current
            local episode=action and action[bodyMarker]
            if episode and (not episode.clientTool or episode.clientTool.nativeOutcome) and episode.actor==actor and actor:getOnlineID()==args.player and not episode.receipt then
                local receipt=Toolkit.ActionQueueAcknowledgements.capture(action)
                if receipt then
                    episode.receipt=receipt
                    -- Host may publish the picked-up replica or grip after the
                    -- local allocation boundary. Recheck on native admission.
                    if episode.mode=='deviceFuel' or episode.mode=='extinguisher' then pcall(observePaid,action) end
                end
            end
            local parent=action and action[childMarker]
            if parent and parent.actor==actor and actor:getOnlineID()==args.player and not parent.childReceipt then
                parent.childReceipt=Toolkit.ActionQueueAcknowledgements.capture(action)
            end
        end
    end)
end

function Outcomes.register(lifecycle, bodyMarker, childMarker, live)
    local function observeInputs(action)
        local episode=action[bodyMarker]
        if not episode then return end
        if cleaning(episode) then observeCleaningInputs(action,episode)
        elseif episode.mode=='ground' then observeGroundInputs(action,episode) end
    end
    local function observePaid(action,starting)
        local episode=action[bodyMarker]
        -- A shared dose must start from the preceding paid balance. A late
        -- Host perform can already see the second result.
        if episode and episode.clientTool and episode.clientTool.paid and not episode.paidSnapshot
            and (starting or not episode.target.previousPayment)
            and action==episode.body and live(episode) then
            episode.paidSnapshot=episode.target.binding.observeStarted(action,episode.target)
        end
    end
    lifecycle.registerObserver('world-scrap-restoration',{
        started=function(action) observeInputs(action);observePaid(action,true) end,
        begin=function(action,phase)
            if phase=='perform' then
                local episode=action[bodyMarker]
                if episode and episode.clientTool then episode.performEntered=true end
                observePaid(action)
                if episode and episode.existingGrips then Fuel.beginPerform(episode,action,live) end
            end
            -- Host replication may already contain the paid amount by client
            -- perform. Its start snapshot plus authenticated terminal owns the
            -- result; SP also checks the dose immediately before native payment.
            if not isClient() and phase=='complete' then
                observeInputs(action)
                local episode=action[bodyMarker]
                if episode and episode.clientTool and episode.clientTool.completionWitness
                    and episode.paidSnapshot and not episode.stopped then
                    episode.target.binding.observeCompleting(action,episode.target,episode.paidSnapshot)
                end
            end
            return action[bodyMarker]~=nil or action[childMarker]~=nil
        end,
        finish=function(action,phase,succeeded)
            local episode=action[bodyMarker]
            if phase=='perform' and episode and episode.existingGrips then Fuel.finishPerform(episode,action) end
            local parent=action[childMarker]
            if parent and (isClient() and phase=='perform' or not isClient() and phase=='complete') then
                parent.childCompleted=succeeded==true
            end
            if episode and episode.clientTool then
                local witness=episode.clientTool.completionWitness
                if phase=='complete' and (episode.mode=='vehiclePart' or witness) and episode.paidSnapshot
                    and (succeeded==true or witness) then
                    episode.target.binding.observeCompleted(action,episode.target,episode.paidSnapshot,succeeded)
                end
                if phase=='perform' and action==episode.body and succeeded==true then
                    episode.completed=(not episode.clientTool.paid or episode.paidSnapshot~=nil) and (not episode.clientTool.vehicle or (action.part==episode.target.object
                        and action.vehicle==action.part:getVehicle() and same(action.item,episode.loans[1].item)))
                end
            elseif episode and phase=='complete' and succeeded==true and not isClient() then
                if episode.mode=='tree' then episode.completed=treeFelled(action,episode)
                elseif episode.mode=='ashes' then episode.completed=ashesRemoved(action,episode)
                else episode.completed=true end
            end
        end,
    })
    registerReceipts(bodyMarker, childMarker, observePaid)
end

local function completedChild(episode)
    local action=episode.nativeChild
    if not action then return true end
    if not episode.childCompleted or not episode.target.binding.acceptsChild(episode.target,action) then return false end
    if not isClient() then return true end
    local receipt=episode.childReceipt
    return receipt and Toolkit.ActionQueueAcknowledgements.observe(action,receipt)=='completed'
end

-- Readiness only releases the cleanup command. Even a rejected operation
-- must let the queue advance. WorldScrap decides which returns were earned.
function Outcomes.cleanupCheck(episode, live)
    return function()
        if episode.clientTool and episode.clientTool.paid then
            if episode.stopped or episode.invalid or not live(episode) or not episode.completed then return true end
            if episode.paid then return true end
            local outcome
            if episode.clientTool.nativeOutcome and isClient() and episode.receipt then
                outcome=Toolkit.ActionQueueAcknowledgements.observe(episode.body,episode.receipt)
                if outcome=='canceled' or outcome=='rejected' then return true end
            end
            if (not episode.clientTool.nativeOutcome or not isClient() or outcome=='completed')
                and completedChild(episode) and episode.paidSnapshot then
                local paid,terminal=episode.target.binding.paid(episode.body,episode.target,episode.paidSnapshot,outcome,episode.receipt)
                if paid then episode.paid=true;return true end
                if terminal then return true end
            end
        else
            if not isClient() or episode.stopped or not episode.receipt then return true end
            local state=Toolkit.ActionQueueAcknowledgements.observe(episode.body,episode.receipt)
            if state and state~='started' then
                return state~='completed' or episode.mode~='ground' or not groundPending(episode)
            end
        end
        episode.deadline=episode.deadline or getTimestampMs()+30000
        return getTimestampMs()>=episode.deadline
    end
end

function Outcomes.successful(episode)
    if episode.stopped or episode.invalid or cleaning(episode) and episode.cleanerFunded~=true
        or episode.mode=='ground' and episode.groundFunded~=true then return false end
    if episode.clientTool and episode.clientTool.paid then return episode.completed==true and episode.paid==true end
    if not isClient() or episode.clientTool then return episode.completed==true end
    if episode.mode=='tree' and not usedSelectedAxe(episode,episode.body) then return false end
    local ack=Toolkit.ActionQueueAcknowledgements
    return ack~=nil and episode.receipt~=nil and ack.observe(episode.body,episode.receipt)=='completed'
end

-- These providers can see a replicated resource change before the native
-- perform callback. They still verify the exact debit after confirmation.
local replicatedTools = {petrol=true, deviceFuel=true, extinguisher=true, wreck=true}

local function resultVisible(episode, action, native)
    if action~=episode.body then return false end
    if replicatedTools[episode.mode] then
        local binding=episode.target.binding
        if not episode.paidSnapshot or not binding.resultVisible then return false end
        local visible,replacement=binding.resultVisible(action,episode.target,episode.paidSnapshot)
        return visible and native(action,episode,nil,replacement)
    end
    if episode.mode=='ground' then return native(action,episode) and groundEffectVisible(action,episode) end
    if cleaning(episode) then return native(action,episode) and lastDoseVisible(action,episode) end
    if episode.mode=='tree' then return native(action,episode) and treeFelled(action,episode) end
    if episode.mode=='bush' then return native(action,episode) and bushRemoved(action,episode) end
    return action.Type=='ISMoveablesAction' and action.mode=='scrap'
        and action.object==episode.target.object and action.square==episode.target.square
        and action.moveProps==episode.bodyProps and native(action,episode) and not action:isValidObject()
end

-- Called inside Base.stop for the current owned row. Only a wait tied to
-- the original Started receipt can preserve the queue across native removal.
function Outcomes.preserveStop(episode, action, queue, native)
    local actor=episode.actor
    if not isClient() or not resultVisible(episode,action,native) or not action.action
        or action.action:getTable()~=action or actor:pressedCancelAction()
        or actor:isPlayerMoving() or actor:pressedMovement(false)
        or action.stopOnRun and (actor:isRunning() or actor:isSprinting())
        or action.stopOnAim and actor:isAiming() or queue.toolkitGroupCancel or queue.toolkitResume then return false end
    local ack,lifecycle=Toolkit.ActionQueueAcknowledgements,Toolkit.ActionQueueLifecycle
    local receipt=episode.receipt
    if not receipt or ack.capture(action)~=receipt then return false end
    local state=ack.state(action,receipt)
    if state~='started' and state~='completed' then return false end
    if episode.removalWait then
        return queue.toolkitCancel==action and queue.toolkitOutcomeWait==episode.removalWait
            and queue.toolkitStopIntent==episode.removalIntent and episode.removalWait.acknowledgement==receipt
    end
    if queue.toolkitCancel or queue.toolkitStopIntent or queue.toolkitOutcomeWait
        or not Proof.closure(lifecycle.prepareStop,'ActionQueueLifecycle.lua') then return false end
    if not lifecycle.prepareStop(queue,action,'scrap-target-completion','action') then return false end
    episode.removalWait,episode.removalIntent=queue.toolkitOutcomeWait,queue.toolkitStopIntent
    local waiting=episode.removalWait~=nil and episode.removalWait.acknowledgement==receipt
    if waiting and replicatedTools[episode.mode] then episode.completed=true end
    return waiting
end

return Outcomes
