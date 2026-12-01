-- One paid loan can outlive its first consumer. Only a native menu use of the
-- exact tool already in hand can delay the pending return; it earns no new loan.
local Shared = {}
local Toolkit = PZSurvivorToolkit
local owners = setmetatable({}, {__mode='kv'})
local consumers = setmetatable({}, {__mode='k'})

local returnMarker = {}

function Shared.trackReturn(episode, cleanup)
    if not Toolkit.ActionQueueRazorProducer.owns(episode) then return end
    episode.body[returnMarker] = cleanup
    if episode.loan then
        episode.cleanup = cleanup
        owners[cleanup] = episode
    end
end

-- A native stop may retain independent pending work. Remove only the cleanup
-- that the grooming producer linked to this specific unfinished use.
function Shared.interrupted(queue, body)
    local cleanup = body[returnMarker]
    if not cleanup or queue.current ~= body or queue.queue[1] ~= body
        or cleanup.action or cleanup.started or cleanup.character ~= body.character then return end
    local index = queue:indexOf(cleanup)
    if index and index > 1 and queue.queue[index] == cleanup then
        table.remove(queue.queue, index)
        body[returnMarker] = nil
    end
end

local function pendingUse(owner, use, action)
    local actor, tool = owner.actor, action.item
    return use and use.owner == owner and not action.action and not action.started
        and action.toolkitQueueOperation == use.token and not use.token.toolkitCancelled
        and action.character == actor and action.Type == use.kind and action[use.field] == use.style
        and action.maxTime == 300 and not action._isAddingActions
        and tool and tool == actor:getPrimaryHandItem() and tool:getID() == owner.itemId
        and (tool == owner.tool or isClient()) and tool:getFullType() == owner.itemType and tool:getContainer() == actor:getInventory()
        and actor:getInventory():getItemById(owner.itemId) == tool
        and use.source() and owner.source() and Toolkit.ActionQueuePolicy.matchesNative(action)
end

function Shared.trackUse(episode)
    if not Toolkit.ActionQueueRazorProducer.owns(episode) then return end
    local actor, action = episode.actor, episode.body
    local queue = ISTimedActionQueue.queues[actor]
    local list = queue and queue.queue
    if not list or list[#list] ~= action or not action.toolkitQueueOperation then return end
    local previous = list[#list-1]
    local prior = consumers[previous]
    local owner = owners[previous] or prior and prior.owner
    if not owner or list[1] ~= queue.current or owner.body ~= queue.current
        or owner.cleanup.action or owner.cleanup.started or owner.actor ~= actor
        or owner.body.toolkitQueueOperation == action.toolkitQueueOperation
        or not Toolkit.ActionQueueSettlement.earned(owner.loan)
        or not Toolkit.ActionQueueSettlement.earned(owner.equipHandle) then return end
    local use = {owner=owner, token=action.toolkitQueueOperation, kind=episode.profile.body,
        field=episode.profile.styleField, style=episode.style, source=episode.source}
    if pendingUse(owner, use, action) then
        consumers[action] = use
        action[returnMarker] = owner.cleanup
    end
end

-- The independent native use can still consume the exact tool already in hand.
function Shared.survivesCancel(queue, body, cleanup, nextUse)
    local owner = owners[cleanup]
    return owner and owner.body == body and queue.current == body and queue.queue[1] == body
        and queue.queue[2] == cleanup and cleanup.toolkitQueueOperation == body.toolkitQueueOperation
        and not cleanup.action and not cleanup.started and Toolkit.ActionQueueSettlement.earned(owner.loan)
        and Toolkit.ActionQueueSettlement.earned(owner.equipHandle) and pendingUse(owner, consumers[nextUse], nextUse)
end

function Shared.beforeAdvance(queue, current)
    local list = queue.queue
    local cleanup, nextUse = list[2], list[3]
    local owner = owners[cleanup]
    if not owner or not nextUse or list[1] ~= current or queue.current ~= current
        or ISTimedActionQueue.queues[owner.actor] ~= queue or cleanup.action or cleanup.started then return end
    local prior = consumers[current]
    if current ~= owner.body and not (prior and prior.owner == owner) then return end
    local settlement = Toolkit.ActionQueueSettlement
    if not settlement.earned(owner.equipHandle)
        or not (cleanup.toolkitQueueOperation == owner.body.toolkitQueueOperation and not cleanup.toolkitQueueOperation.toolkitCancelled
            or settlement.requiredStep(cleanup)) then return end
    if pendingUse(owner, consumers[nextUse], nextUse) then
        list[2], list[3] = nextUse, cleanup
    end
end

return Shared
