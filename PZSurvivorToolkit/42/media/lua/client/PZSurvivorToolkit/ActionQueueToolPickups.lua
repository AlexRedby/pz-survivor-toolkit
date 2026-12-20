-- Observe native transfers while WorldScrap still owns the synchronous
-- enqueue. Settlement alone decides whether the pickup actually succeeded.
local Preparation = require 'PZSurvivorToolkit/ActionQueueToolPreparation'
local ref = Preparation.optionalReference
local Pickups = {}

-- Floor repairs need placement data. A rejected ticket must never fall
-- through to ordinary container handling.
local function observeFloor(episode, action, item, binding, settlement)
    if episode.floorLoan then
        episode.invalid = true
        return
    end
    local handle = settlement.track(action, 'prepare')
    local ticket = handle and binding.floorPickup(action, handle)
    if not ticket then return end
    episode.floorLoan = {item=ref(item), action=action, handle=handle, ticket=ticket}
    episode.handles[#episode.handles + 1] = handle
end

-- Recheck both the object and its original square at pickup and return.
-- A different reachable container is not the source selected by the menu.
local function sameWorldSource(episode, actor, source, parent, square)
    return parent:getSquare() == square and episode.target.binding.worldSource(source, actor) == parent
end
Pickups.sameWorldSource = sameWorldSource

-- A later action can still need the item when Settlement builds the transfer.
local function checksPendingInput(episode)
    return episode.mode == 'engineRebuild' or episode.clientTool and episode.clientTool.paid
end
Pickups.checksPendingInput = checksPendingInput

-- Keep the actor and services captured at the start of observation. Menu
-- callbacks can reenter the queue before the transfer is registered.
function Pickups.bind(checks)
    return function(episode, action, nativePickup, actor, policy, settlement)
        local item, source = action.item, action.srcContainer
        if action.destContainer ~= episode.root or source == episode.root or not item
            or item:getContainer() ~= source or actor:isEquipped(item) then return end
        local binding = episode.target.binding
        if episode.mode == 'inventoryRepair' and binding.floorTarget(action) then
            observeFloor(episode, action, item, binding, settlement)
            return
        end
        if not policy.isOrdinaryTransfer(action) then return end

        local parent, square
        if not policy.isCarriedContainer(source, actor) then
            if not binding or not binding.worldSource then return end
            parent = binding.worldSource(source, actor)
            if not parent then return end
            square = parent:getSquare()
        end
        -- Keep the original endpoints in the guard, independent of changes
        -- to the queued action or to the return plan after registration.
        local function guard(row)
            if not checks.live(episode) or not checks.native(row, episode) then return false end
            if parent then return sameWorldSource(episode, actor, source, parent, square) end
            return policy.isCarriedContainer(source, actor)
        end
        local saved = ref(item)
        local canReturn
        if checksPendingInput(episode) then
            canReturn = function() return not checks.pendingInput(episode, saved, parent) end
        end
        local handle = settlement.observePickup(action, source, episode.root, guard, canReturn)
        if not handle then return end
        episode.loans[#episode.loans + 1] = {
            handle=handle, item=saved, source=source, action=action,
            worldParent=parent, worldSquare=square, nativeReturn=nativePickup,
        }
        episode.handles[#episode.handles + 1] = handle
        return handle
    end
end

return Pickups
