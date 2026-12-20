-- WorldScrap owns the operation. Settlement owns the physical transfers.
-- A tool can leave the root only after its equipment cleanup has succeeded
-- and other pending actions no longer need it there.
local Toolkit = PZSurvivorToolkit
local Preparation = require 'PZSurvivorToolkit/ActionQueueToolPreparation'
local Grips = require 'PZSurvivorToolkit/ActionQueueToolGrips'
local hand, same, inRoot = Preparation.hand, Preparation.sameSelection, Preparation.inRoot
local laterGripChoice = Grips.laterChoice
local Returns = {}

local function unplannedLoan(episode, member)
    for _, loan in ipairs(episode.loans) do
        if loan.item.id == member.item.id and not loan.returnPlanned then return loan end
    end
end

-- A Host hand can still hold a same-ID proxy after the root inventory has
-- received a replacement object. isEquipped alone can miss that grip.
local function heldProxy(episode, saved)
    if not (episode.clientTool and episode.clientTool.workTool or episode.mode == 'firearm'
        or episode.mode == 'vehiclePart') or not isClient() then return false end
    return same(hand(episode.actor, true), saved) or same(hand(episode.actor, false), saved)
end

-- Use the same input rule at pickup registration and when cleanup runs.
local function checksPendingInput(episode)
    return episode.mode == 'engineRebuild' or episode.clientTool and episode.clientTool.paid
end
Returns.checksPendingInput = checksPendingInput

-- Bind once for this queue producer. Keep the observations private to its
-- callbacks so that pending commands cannot supply their own checks.
function Returns.new(checks)
    local function canReturn(episode, loan)
        if loan.nativeReturn then return false end
        if loan.worldParent and (loan.worldParent:getSquare() ~= loan.worldSquare
            or episode.target.binding.worldSource(loan.source, episode.actor) ~= loan.worldParent) then return false end
        if checksPendingInput(episode) and checks.pendingInput(episode, loan.item, loan.worldParent) then return false end
        if loan.keepFor and same(laterGripChoice(episode, loan.keepFor, checks.native), loan.item) then return false end
        local item = inRoot(episode.root, loan.item)
        if heldProxy(episode, loan.item) then return false end
        local checkRoom = episode.deviceFuelBatch
            or loan.worldParent and episode.clientTool and episode.clientTool.checkStorageRoom
        if item and checkRoom and not loan.source:hasRoomFor(episode.actor, item) then return false end
        return item == nil or not episode.actor:isEquipped(item)
    end

    -- Register the prerequisite before putting either action on the queue.
    -- A terminal but rejected action cannot release a borrowed item.
    local function equipment(episode, member, parent, action, guard, capture, observed)
        local settlement, ops = Toolkit.ActionQueueSettlement, Toolkit.ActionQueueOperations
        local effect = checks.ownedChild(episode, parent, action, guard, capture, observed, true)
        if not effect then return end
        local loan = unplannedLoan(episode, member)
        if not loan then
            ISTimedActionQueue.add(action)
            return effect
        end
        local continuation = checks.command(episode, function()
            if checks.live(episode) and checks.cleanupAllowed(episode) and settlement.earned(effect) then
                loan.returnReady = true
            end
        end)
        ops.adopt(continuation, parent.toolkitQueueOperation)
        if not settlement.inheritCleanup(continuation, parent)
            or not settlement.requireBorrowedReturnSuccess(loan.handle, {effect}, continuation) then return end
        loan.returnPlanned = true
        ISTimedActionQueue.add(action)
        ISTimedActionQueue.add(continuation)
        return effect
    end

    local function placeOnFloor(episode, owner, settlement, ops)
        local loan = episode.floorLoan
        if not loan or not settlement.earned(loan.handle) or not canReturn(episode, loan) then return end
        local placement = episode.target.binding.floorReturn(episode.actor, loan.ticket, loan.action)
        if placement then
            ops.adopt(placement, owner.toolkitQueueOperation)
            ISTimedActionQueue.add(placement)
        end
    end

    -- Place floor items first and settle earned equipment returns before the
    -- remaining inputs. A replacement sack needs its own native output ticket.
    local function enqueue(episode, owner, settlement, ops)
        placeOnFloor(episode, owner, settlement, ops)
        local ready = {}
        for _, loan in ipairs(episode.loans) do
            if loan.returnReady and canReturn(episode, loan) then ready[#ready + 1] = loan.handle end
        end
        if #ready > 1 then
            settlement.enqueueEarnedBorrowedReturns(ready)
        elseif #ready == 1 then
            settlement.enqueueBorrowedReturn(ready[1])
        end
        for _, loan in ipairs(episode.loans) do
            local ticket = episode.mode == 'ground' and checks.groundReturnTicket(episode, loan)
            if ticket then
                settlement.enqueueGroundSackReturn(loan.handle, ticket)
            elseif not loan.returnPlanned and canReturn(episode, loan) then
                settlement.enqueueBorrowedReturn(loan.handle)
            end
        end
    end

    -- A chained firearm action inherits the gun, but the operation that took
    -- extra inputs must return them now with the amounts left by the game.
    local function enqueueExcept(episode, retained, settlement)
        for _, loan in ipairs(episode.loans) do
            if loan ~= retained and canReturn(episode, loan) then
                settlement.enqueueBorrowedReturn(loan.handle)
            end
        end
    end

    return {equipment=equipment, enqueue=enqueue, enqueueExcept=enqueueExcept}
end

return Returns
