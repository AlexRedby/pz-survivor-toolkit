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

-- A later action can still need the item when Settlement builds the transfer.
local function checksPendingInput(episode)
    return episode.mode == 'engineRebuild' or episode.clientTool and episode.clientTool.paid
end

-- Use the same veto when planning and after Settlement resolves the destination.
-- The old container can still appear in the loot list after its shelf moved.
local function returnAllowed(episode, loan, pendingInput)
    if loan.worldParent and not sameWorldSource(episode, episode.actor, loan.source,
        loan.worldParent, loan.worldSquare) then return false end
    return not checksPendingInput(episode) or not pendingInput(episode, loan.item, loan.worldParent)
end
Pickups.returnAllowed = returnAllowed

-- The menu chose this particular can and shelf. If the shelf moved before
-- pickup began, the native transfer can still succeed. Keep the original
-- group private so a later matching can, equip or command cannot replace it.
local function displacedFuel(episode, pickup, item, checks)
    local queue, actor, token = episode.queue, episode.actor, episode.token
    local equipment, loan = episode.equipment[1], episode.loans[1]
    local body, cleanup = episode.body, episode.cleanup
    if episode.mode ~= 'deviceFuel' or episode.deviceFuelBatch or episode.trailingReturn
        or not body or body.Type ~= 'ISAddFuel' or not cleanup or not token
        or #episode.loans ~= 1 or loan.action ~= pickup or loan.nativeReturn
        or #episode.equipment ~= 1 or equipment.kind ~= 'ISEquipWeaponAction'
        or not equipment.primary or equipment.twoHands or equipment.item.item ~= item then return end
    local equip, list, generation = equipment.action, queue.queue, queue.toolkitOperationGeneration
    local function unchanged()
        return episode.token == token and pickup.toolkitQueueOperation == token and not token.toolkitCancelled
            and episode.queue == queue and ISTimedActionQueue.queues[actor] == queue and queue.character == actor
            and queue.queue == list and queue.toolkitOperationGeneration == generation
            and not queue.toolkitCancel and not queue.toolkitGroupCancel and not queue.toolkitResume
            and not queue.toolkitOutcomeWait and not queue.toolkitStopIntent
            and queue.current == pickup and list[1] == pickup and list[2] == equip and list[3] == body and list[4] == cleanup
            and pickup.item == item and equip.item == item and equip.primary and not equip.twoHands
            and not equip.fromHotbar and not equip.alwaysTurnOn and body.petrol == item
            and episode.body == body and episode.cleanup == cleanup and not episode.stopped and not episode.invalid
    end
    local groups = pickup.queueList
    if not unchanged() or pickup.action or item:getContainer() ~= pickup.srcContainer
        or not groups or #groups ~= 1 or #groups[1].items ~= 1 or groups[1].items[1] ~= item then return end
    return function()
        if not unchanged() or not checks.live(episode) or not checks.native(equip, episode)
            or not checks.native(body, episode) or not checks.ownsCleanup(episode, equip, body, cleanup)
            or Preparation.inRoot(episode.root, loan.item) ~= item or actor:isEquipped(item) then return false end
        return unchanged()
    end
end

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
        local withdraw
        local function guard(row)
            if not checks.live(episode) or not checks.native(row, episode) then return false end
            if not parent then return policy.isCarriedContainer(source, actor) end
            if sameWorldSource(episode, actor, source, parent, square) then return true end
            -- Only a relocated, still reachable shelf qualifies. Never turn
            -- an unavailable source or a different object into a valid pickup.
            if parent:getSquare() == square or episode.mode ~= 'deviceFuel' then return false end
            withdraw = withdraw or displacedFuel(episode, action, item, checks)
            if withdraw and binding.worldSource(source, actor) == parent then return false, withdraw end
            return false
        end
        local loan = {
            item=ref(item), source=source, action=action,
            worldParent=parent, worldSquare=square, nativeReturn=nativePickup,
        }
        local canReturn
        if parent or checksPendingInput(episode) then
            canReturn = function() return returnAllowed(episode, loan, checks.pendingInput) end
        end
        local handle = settlement.observePickup(action, source, episode.root, guard, canReturn)
        if not handle then return end
        loan.handle = handle
        episode.loans[#episode.loans + 1] = loan
        episode.handles[#episode.handles + 1] = handle
        if episode.clientTool and episode.clientTool.checkQueuedTool then
            Preparation.deferPickup(episode, episode.root, loan, checks.native)
        end
        return handle
    end
end

return Pickups
