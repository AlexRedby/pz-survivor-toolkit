-- One paid loan can outlive its first consumer. Only a native menu use of the
-- exact tool already in hand can delay the pending return; it earns no new loan.
local Proof = require 'PZSurvivorToolkit/SourceProof'
local Preparation = require 'PZSurvivorToolkit/ActionQueueToolPreparation'
local inRoot = Preparation.inRoot
local Shared = {}
local Toolkit = PZSurvivorToolkit

-- Kahlua keeps weak-table keys and values alive. Put each link on its
-- own row so retiring the queue releases the loan and its native objects.
-- A table field also keeps private functions off native action instances.
local slot, nonce = {}, {}
local filename, raw, equal, call = getFilenameOfClosure, rawget, rawequal, pcall
local function bind(row, link)
    local ticket = {}
    ticket[slot] = function(key, candidate, proof)
        if equal(key, nonce) and equal(candidate, row) and equal(proof, ticket) then return link end
    end
    link.ticket, link.seal = ticket, ticket[slot]
    row[slot] = ticket
end

-- Repeat only identity checks after reentrant source/inventory lookups.
local function attachedLink(row, link)
    local ticket = link.ticket
    return equal(raw(row, slot), ticket) and getmetatable(ticket) == nil and equal(raw(ticket, slot), link.seal)
end

local function linked(row)
    local ticket = type(row) == 'table' and raw(row, slot)
    if type(ticket) ~= 'table' or getmetatable(ticket) ~= nil then return end
    local seal = raw(ticket, slot)
    -- Proof.closure memoizes its argument. A seal captures a live row, so
    -- check its source without adding it to that long-lived cache.
    if type(seal) ~= 'function' or type(filename) ~= 'function' or filename ~= getFilenameOfClosure then return end
    local ok, path = call(filename, seal)
    if not ok or type(path) ~= 'string' or path:match('([^/\\]+)$') ~= 'ActionQueueSharedTool.lua'
        or filename ~= getFilenameOfClosure or not equal(raw(row, slot), ticket)
        or getmetatable(ticket) ~= nil or not equal(raw(ticket, slot), seal) then return end
    local valid, link = call(seal, nonce, row, ticket)
    if valid and type(link) == 'table' then return link end
end

function Shared.trackReturn(episode, cleanup)
    if not Toolkit.ActionQueueRazorProducer.owns(episode) then return end
    bind(episode.body, {cleanup=cleanup})
    if episode.loan then
        episode.cleanup = cleanup
        bind(cleanup, {owner=episode})
    end
end

-- A native stop may retain independent pending work. Remove only the cleanup
-- that the grooming producer linked to this specific unfinished use.
function Shared.interrupted(queue, body)
    local link = linked(body)
    local cleanup = link and link.cleanup
    if not cleanup or queue.current ~= body or queue.queue[1] ~= body
        or cleanup.action or cleanup.started or cleanup.character ~= body.character then return end
    local index = queue:indexOf(cleanup)
    if index and index > 1 and queue.queue[index] == cleanup and attachedLink(body, link) then
        table.remove(queue.queue, index)
        body[slot] = nil
    end
end

-- Registration and group cancellation refer to the original paid operation.
local function originalLoan(owner, current, settlement)
    return current == owner.body and owner.cleanup.toolkitQueueOperation == current.toolkitQueueOperation
        and settlement.earned(owner.loan)
end

-- Normal completion can also advance a later consumer, or a required return
-- that Settlement has retained under a new operation.
local function canAdvance(owner, current, settlement)
    if current ~= owner.body then
        local prior = linked(current)
        if not prior or not prior.use or prior.use.owner ~= owner then return false end
    end
    local cleanup = owner.cleanup
    local token = cleanup.toolkitQueueOperation
    return token and token == owner.body.toolkitQueueOperation and not token.toolkitCancelled
        or settlement.requiredStep(cleanup)
end

local function attached(queue, current, action, index, use)
    local owner, list = use.owner, queue.queue
    local cleanup = owner.cleanup
    return attachedLink(cleanup, use.claim) and ISTimedActionQueue.queues[owner.actor] == queue
        and queue.current == current and list[1] == current
        and list[2] == cleanup and not cleanup.action and not cleanup.started
        and cleanup.character == owner.actor and list[index] == action and not action.action and not action.started
        and action.toolkitQueueOperation == use.token and not use.token.toolkitCancelled
        and action.character == owner.actor and action.Type == use.kind and action[use.field] == use.style
        and action.maxTime == 300 and not action._isAddingActions
end

local function pendingUse(queue, current, action, index, eligible, registration)
    local link = not registration and linked(action)
    local use = registration or link and link.use
    if not use or not attached(queue, current, action, index, use) then return false end
    local owner, list, tool = use.owner, queue.queue, action.item
    local actor, settlement = owner.actor, Toolkit.ActionQueueSettlement
    local token = owner.cleanup.toolkitQueueOperation
    if not tool or not eligible(owner, current, settlement) or not settlement.earned(owner.equipHandle)
        or tool ~= actor:getPrimaryHandItem() or not use.source() or not owner.source() then return false end
    -- Source checks and inventory lookup can reenter. Only the current
    -- primary tool and the unchanged queue may postpone the return.
    local root = actor:getInventory()
    return inRoot(root, owner.selection) == tool and Toolkit.ActionQueuePolicy.matchesNative(action)
        and actor:getInventory() == root and actor:getPrimaryHandItem() == tool
        and (registration or attachedLink(action, link)) and attached(queue, current, action, index, use)
        and queue.queue == list and action.item == tool and owner.cleanup.toolkitQueueOperation == token
end

function Shared.trackUse(episode)
    if not Toolkit.ActionQueueRazorProducer.owns(episode) then return end
    local actor, action = episode.actor, episode.body
    local queue = ISTimedActionQueue.queues[actor]
    local list = queue and queue.queue
    if not list or list[#list] ~= action or not action.toolkitQueueOperation then return end
    local index = #list
    local previous = list[index-1]
    local link = linked(previous)
    local claim = link and (link.use and link.use.claim or link)
    local owner = claim and claim.owner
    if not owner or owner.actor ~= actor or owner.body.toolkitQueueOperation == action.toolkitQueueOperation then return end
    local use = {owner=owner, claim=claim, token=action.toolkitQueueOperation, kind=episode.profile.body,
        field=episode.profile.styleField, style=episode.style, source=episode.source}
    if pendingUse(queue, owner.body, action, index, originalLoan, use)
        and attachedLink(previous, link) and #list == index and list[index-1] == previous then
        bind(action, {cleanup=owner.cleanup, use=use})
    end
end

-- Policy walks the contiguous run after the cleanup, one position at a time.
function Shared.survivesCancel(queue, body, cleanup, nextUse, index)
    return queue.queue[2] == cleanup
        and pendingUse(queue, body, nextUse, index or 3, originalLoan)
end

-- The player can still remove a use after the return command expands.
-- Move only the earned cleanup past the exact body and its optional approach.
local function afterSharedUse(queue, current, list, cleanup, first, second)
    local world = Toolkit.ActionQueueWorldScrap
    local check = world and world.reusesTool
    if not check or not Proof.closure(check, 'ActionQueueWorldScrap.lua') then return end
    local ok, body = pcall(check, queue, current, cleanup, first, second)
    if not ok or not body or queue.queue ~= list or queue.current ~= current or list[1] ~= current
        or list[2] ~= cleanup or list[3] ~= first then return end
    if body == first then
        list[2], list[3] = first, cleanup
    elseif body == second and list[4] == second then
        list[2], list[3], list[4] = first, second, cleanup
    end
end

function Shared.beforeAdvance(queue, current)
    local list = queue.queue
    local cleanup, nextUse = list[2], list[3]
    if current and current.Type == 'ISQueueActionsAction' then
        afterSharedUse(queue, current, list, cleanup, nextUse, list[4])
    elseif pendingUse(queue, current, nextUse, 3, canAdvance) then
        list[2], list[3] = nextUse, cleanup
    end
end

return Shared
