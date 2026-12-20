-- Only the original job owns this return. The next native use can delay it
-- without another pickup or equip, even when it needs an approach first.
local Toolkit = PZSurvivorToolkit
local Preparation = require 'PZSurvivorToolkit/ActionQueueToolPreparation'
local Grips = require 'PZSurvivorToolkit/ActionQueueToolGrips'
local hand, revision, inRoot = Preparation.hand, Preparation.handRevision, Preparation.inRoot
local laterGripChoice = Grips.laterChoice
local Reuse = {}

local function nextUse(episode, parent, previous, bodyOf)
    local queue = episode.queue
    local path, body = queue.queue[2], queue.queue[3]
    if not path or not parent._isAddingActions or parent._numAddedActions ~= 0
        or #episode.equipment ~= 1 or #episode.loans ~= 1 then return end
    if bodyOf(path) then body, path = path, nil end
    local use = body and bodyOf(body)
    if not use or use == previous or use.reuses ~= episode.reuses or use.mode ~= episode.mode
        or use.body ~= body or use.queue ~= queue or use.actor ~= episode.actor or use.target.path ~= path
        or #use.handles ~= 0 or use.trailingClose then return end
    return use
end

-- Durable tools keep the first job's proof. Each dose from a surviving
-- package needs its own debit and, on Host, its own terminal receipt.
local function paymentFor(episode, use, previous, successful)
    if not use.target.binding.consumable then return episode end
    local prior = previous and successful(previous) and previous or episode
    use.target.previousPayment = prior.paidSnapshot
    return use
end

local function heldTool(episode, use, path, body, native)
    local grip, loan = episode.equipment[1], episode.loans[1]
    local settlement = Toolkit.ActionQueueSettlement
    if grip.kind ~= 'ISEquipWeaponAction' or grip.twoHands or not settlement.earned(grip.handle)
        or not settlement.earned(loan.handle) or body.Type ~= use.target.binding.body or not native(body, use) then return end
    -- A manual choice queued behind this use still runs in its original
    -- place. Let grip restoration honor it when the tool is finally released.
    local stamp = revision(episode.actor, grip.primary, grip.shared)
    if stamp == nil or stamp ~= grip.revision and not laterGripChoice(episode, grip, native) then return end
    local item = inRoot(episode.root, grip.item)
    return item and Preparation.matches(item, loan.item) and use.reuses(body, use.target, path, item, grip.primary)
        and hand(episode.actor, grip.primary) == item and item:getContainer() == episode.root
end

-- Bind one private marker to the producer and its admission check. Links
-- live on the exact cleanup command, never in a queue-wide registry.
function Reuse.new(checks)
    local sharedReturn = {}

    local function defer(episode, parent, resume, previous)
        local use = nextUse(episode, parent, previous, checks.bodyOf)
        if not use then return end
        local queue = episode.queue
        local payment = paymentFor(episode, use, previous, checks.successful)
        local cleanup
        cleanup = checks.command(payment, function()
            -- A removed waiting use leaves the original return due. A stalled
            -- allocated use can advance without entering perform.
            if payment == use and (use.body.action or use.paidSnapshot or use.receipt or use.performEntered)
                and not checks.successful(use) then return end
            resume(episode, cleanup, use)
        end)
        Toolkit.ActionQueueOperations.adopt(cleanup, parent.toolkitQueueOperation)
        if not Toolkit.ActionQueueSettlement.inheritCleanup(cleanup, parent) then return end
        cleanup[sharedReturn] = {parent=parent, cleanup=cleanup, episode=episode, use=use,
            generation=queue.toolkitOperationGeneration}
        ISTimedActionQueue.add(cleanup)
        return queue.queue[2] == cleanup
    end

    -- The player may edit the queue between scheduling and advancement.
    -- SharedTool moves the cleanup only after checking these exact rows again.
    local function reusesTool(queue, parent, cleanup, first, second)
        if type(cleanup) ~= 'table' then return end
        local link = rawget(cleanup, sharedReturn)
        if not link or link.parent ~= parent or link.cleanup ~= cleanup then return end
        local episode, use = link.episode, link.use
        local path, body = use.target.path, use.body
        if path and (path ~= first or body ~= second) or not path and body ~= first then return end
        local owner, token = episode.token, use.token
        if not owner or not token or token == owner or queue ~= episode.queue
            or use.invalid or use.stopped or not checks.successful(episode)
            or not checks.live(episode) or not checks.live(use) then return end
        return heldTool(episode, use, path, body, checks.native)
            and ISTimedActionQueue.queues[episode.actor] == queue and episode.actor:getInventory() == episode.root
            and queue.toolkitOperationGeneration == link.generation and not token.toolkitCancelled and not owner.toolkitCancelled
            and parent.toolkitQueueOperation == owner and cleanup.toolkitQueueOperation == owner
            and (not path or path.toolkitQueueOperation == token and not path.action and not path.started)
            and body.toolkitQueueOperation == token and not body.action and not body.started
            and not cleanup.action and not cleanup.started and Toolkit.ActionQueueOperations.isCommand(cleanup)
            and body
    end
    return defer, reusesTool
end

return Reuse
