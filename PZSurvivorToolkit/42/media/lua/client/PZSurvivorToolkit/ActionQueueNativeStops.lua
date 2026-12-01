-- A native stop retires the normal queue acknowledgment epoch. A source-bound
-- adapter pins its live body before reset; only that body's terminal cancel
-- can later authorize hands-only ForceReequip. No resources or loans replay.
local Toolkit = PZSurvivorToolkit
local NativeStops = {}
Toolkit.ActionQueueNativeStops = NativeStops
local pending = {}
local installed

local function restore(stop)
    local options, actor = stop.options, stop.actor
    local primary = options.restorePrimary ~= false and options.primaryRevision ~= nil
        and options.revision(true) == options.primaryRevision
    local secondary = options.restoreSecondary ~= false and options.secondaryRevision ~= nil
        and options.revision(false) == options.secondaryRevision
    if options.shared and not (primary and secondary) then return end
    if actor:getPrimaryHandItem() ~= options.primary or actor:getSecondaryHandItem() ~= options.secondary then return end
    local function slot(saved, current, isPrimary)
        local previous = options.root(saved)
        if saved and not previous or previous == current then return end
        local action = previous and ISEquipWeaponAction:new(actor, previous, 50, isPrimary, options.shared)
            or current and ISUnequipAction:new(actor, current, 50)
        if action and options.native(action) then
            ISTimedActionQueue.add(action)
            return true
        end
    end
    local operations = Toolkit.ActionQueueOperations
    operations.run(function()
        local primaryQueued = primary and slot(options.before.primary, options.primary, true)
        if not secondary or options.shared then return end
        if not primaryQueued or not options.deferSecondary then
            slot(options.before.secondary, options.secondary, false)
            return
        end
        -- A Host primary equip can clear a secondary slot during replication.
        -- Observe both slots after the native equip and honor any newer choice.
        local follow = operations.command(actor,function()
            if not options.live() or not Toolkit.Settings.forceReequip()
                or options.revision(true) ~= options.primaryRevision
                or options.revision(false) ~= options.secondaryRevision
                or actor:getPrimaryHandItem() ~= options.root(options.before.primary) then return end
            local current=actor:getSecondaryHandItem()
            if current and current~=options.secondary then return end
            slot(options.before.secondary,current,false)
        end,{})
        ISTimedActionQueue.add(follow)
    end)
end

local function poll()
    for actor, stop in pairs(pending) do
        local queue, options = stop.queue, stop.options
        -- Native idle ticks can reset the same list again while the canceled
        -- receipt is in flight. Any actual new action separately revokes it.
        if not options.live() or not Toolkit.Settings.forceReequip() or queue.queue ~= stop.list
            or (queue.toolkitOperationGeneration or 0) < stop.generation or queue.current or stop.list[1]
            or getTimestampMs() >= stop.deadline then
            pending[actor] = nil
        elseif stop.confirmed and not actor:hasTimedActions() and not actor:isPlayerMoving()
            and not actor:pressedMovement(false) then
            pending[actor] = nil
            restore(stop)
        end
    end
end

local function install()
    if installed then return end
    Toolkit.ActionQueueLifecycle.registerObserver('native-stop-restoration', {
        started = function(action) pending[action.character] = nil end,
    })
    Events.OnServerCommand.Add(function(module, name, args)
        if module ~= 'PZSurvivorToolkitActions' or name ~= 'State' or type(args) ~= 'table'
            or args.protocol ~= 1 then return end
        for actor, stop in pairs(pending) do
            if stop.options.live() and stop.transaction and args.player == stop.online
                and args.kind == stop.kind and args.transaction == stop.transaction and args.token == stop.token then
                if args.state == 'canceled' then stop.confirmed = true
                elseif args.state == 'completed' or args.state == 'rejected' then pending[actor] = nil end
                return
            end
        end
    end)
    Events.OnTick.Add(poll)
    Events.OnMainMenuEnter.Add(function() pending = {} end)
    installed = true
end

-- The adapter supplies the proven native endpoint and original exact refs.
-- Its live/native/root/revision predicates remain the authority for identity.
function NativeStops.capture(action, queue, options)
    if not action.action or queue.current ~= action or queue.queue[1] ~= action
        or queue.toolkitCancel or queue.toolkitGroupCancel or queue.toolkitResume
        or not Toolkit.Settings.forceReequip() or not options.live() or not options.native(action)
        or type(options.before) ~= 'table' then return end
    local actor = action.character
    if actor:getPrimaryHandItem() ~= options.primary or actor:getSecondaryHandItem() ~= options.secondary then return end
    local transaction, token, confirmed
    -- A carried pickup uses ItemTransaction, not a network timed action.
    -- Its native stop has already called removeItemTransaction. Only the
    -- independently earned grip survives, regardless of inventory delivery.
    local localPickup=options.stoppedPickup==action and action.Type=='ISInventoryTransferAction'
        and action.started==true and type(action.transactionId)=='number' and action.transactionId~=0
    if isClient() and not localPickup then
        local acknowledgements = Toolkit.ActionQueueAcknowledgements
        local receipt = options.receipt or acknowledgements.capture(action)
        local state = receipt and acknowledgements.observe(action, receipt)
        if state ~= 'started' and state ~= 'canceled' then return end
        transaction, token, confirmed = receipt.transaction, receipt.token, state == 'canceled'
    else
        confirmed = true
    end
    install()
    pending[actor] = {actor=actor, online=actor:getOnlineID(), kind=action.Type, queue=queue, options=options,
        list=queue.queue, generation=(queue.toolkitOperationGeneration or 0)+1,
        transaction=transaction, token=token, confirmed=confirmed, deadline=getTimestampMs()+30000}
    return true
end

return NativeStops
