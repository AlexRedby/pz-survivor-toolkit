-- Adjacent inventory menu actions can share one borrowed firearm. Keep the
-- original return queued until the next action can actually take ownership.
local Toolkit = PZSurvivorToolkit
local Preparation = require 'PZSurvivorToolkit/ActionQueueToolPreparation'
local same, inRoot = Preparation.sameSelection, Preparation.inRoot
local RowLink = require 'PZSurvivorToolkit/ActionQueueRowLink'
local waitingEquips, followups = RowLink.new(), RowLink.new()
local equipRegistered
local Chain = {}

-- Register dependencies before settlement schedules the new cleanup. Moving
-- the actual grip and pickup waits until the previous cleanup runs.
local function prepareCleanup(episode, prior)
    if prior then
        episode.firearmGrip, episode.firearmLoan = prior.firearmGrip, prior.firearmLoan
        local handles = episode.handles
        handles[#handles+1] = prior.firearmGrip.handle
        if prior.firearmLoan then handles[#handles+1] = prior.firearmLoan.handle end
        return
    end
    if #episode.equipment ~= 1 then return end
    local grip = episode.equipment[1]
    if not grip.primary or grip.twoHands or not same(grip.item.item, episode.target.weapon) then return end
    episode.firearmGrip = grip
    for _, loan in ipairs(episode.loans) do
        if same(loan.item.item, episode.target.weapon) then
            episode.firearmLoan = loan
            return
        end
    end
end

-- addAfter can give unrelated rows the same token. Require the exact rows
-- observed during the second callback, followed by its own cleanup.
local function stillAdjacent(episode, parent, use)
    local queue = episode.queue
    local list = queue.queue
    if list[1] ~= parent or queue.current ~= parent then return false end
    for index = 2, #list do
        local row = list[index]
        if row.toolkitQueueOperation ~= episode.token or not use.seen[row] then return false end
        if row == use.body then return list[index+1] == use.cleanup end
    end
    return false
end

-- Only the original waiting command can be cancelled at the end of the
-- queue. This is an editor observation, not a condition for manual equip.
local function watchEquip(command, actor, weapon)
    if not equipRegistered then
        Toolkit.ActionQueueDefinitions.registerBehavior('toolkit.firearm-equip', {
            types={'ISQueueActionsAction'},
            matches=function(action) return waitingEquips.get(action) ~= nil end,
            inspect=function(action)
                local saved = waitingEquips.get(action)
                if not saved or action.action or action.started or action.character ~= saved.actor
                    or action.item ~= saved.weapon.item or not Toolkit.ActionQueueOperations.isCommand(action)
                    or not waitingEquips.attached(action, saved) then return end
                return {knownInputs=false, items={[saved.weapon.id]=true}, targets={},
                    hands=saved.actor, equipment=saved.actor, deferred=true, cancelWaiting=true, cancelTailOnly=true}
            end,
        })
        equipRegistered = true
    end
    waitingEquips.bind(command, {actor=actor, weapon=weapon})
end

-- The menu decides whether to fetch at selection time. During a return
-- that decision is stale by the time the new request reaches the head.
local function defer(actor, weapon, returning, fields, resume)
    local inventory, slot = actor:getInventory(), actor:getPlayerNum()
    local ops = Toolkit.ActionQueueOperations
    local command
    command = ops.command(actor, function()
        local token = command.toolkitQueueOperation
        if not token or token.toolkitCancelled or not ops.isCommand(command)
            or getSpecificPlayer(slot) ~= actor or actor:isDead() or actor:getInventory() ~= inventory then return end
        local gun = inventory:getItemWithIDRecursiv(weapon.id)
        if not Preparation.matches(gun, weapon) or not Preparation.isCarried(actor, gun, inventory) then return end
        -- A rejected transfer leaves the gun in the root. A later move to
        -- the bag is a separate event and cannot authorize another pickup.
        if returning and gun:getContainer() ~= inventory
            and (returning.failed() or gun:getContainer() ~= returning.destination) then return end
        resume(gun)
    end, {}, {fields=fields})
    if fields.toolkitFirearmBody == 'ISEquipWeaponAction' then watchEquip(command, actor, weapon) end
    ISTimedActionQueue.add(command)
    -- Only a separate, adjacent menu choice made during this exact native
    -- transfer can continue from the root after a confirmed refusal.
    if returning and isClient() and (fields.toolkitFirearmBody == 'ISEquipWeaponAction'
        or fields.toolkitFirearmBody == 'ISUnloadBulletsFromFirearm') then
        local queue = ISTimedActionQueue.queues[actor]
        local transfer = returning.action
        if queue and queue.current == transfer and queue.queue[2] == command then
            followups.bind(command, {transfer=transfer, native=transfer.action, transaction=transfer.transactionId,
                gun=weapon.item, bag=returning.destination, body=fields.toolkitFirearmBody, token=command.toolkitQueueOperation,
                callback=command.addActionsFunction, args=command.args})
        end
    end
end

function Chain.waitsForReturn(queue, transfer, command)
    local saved = followups.get(command)
    if not saved or saved.transfer ~= transfer or saved.native ~= transfer.action
        or saved.transaction ~= transfer.transactionId or saved.bag ~= transfer.destContainer
        or saved.gun ~= transfer.item or command.character ~= transfer.character
        or command.action or command.started or command._isAddingActions
        or command.toolkitFirearmBody ~= saved.body or command.addActionsFunction ~= saved.callback
        or command.args ~= saved.args or type(saved.token) ~= 'table' or saved.token.toolkitStarted or saved.token.toolkitCancelled
        or saved.token == transfer.toolkitQueueOperation or saved.token ~= command.toolkitQueueOperation
        or not Toolkit.ActionQueueOperations.isCommand(command) then return false end
    local gun = command.gun
    if saved.body == 'ISEquipWeaponAction' then gun = command.item end
    local first, last = Toolkit.ActionQueueOperations.bounds(queue, command)
    return gun == saved.gun and first == 2 and last == first and queue.current == transfer
        and queue.queue[1] == transfer and queue.queue[2] == command and followups.attached(command, saved)
end

function Chain.deferEquip(actor, items, resume)
    local gun, returning = Toolkit.ActionQueueSettlement.activeBorrowedReturn(actor)
    if not gun or not instanceof(gun, 'HandWeapon') or not gun:getAmmoType() then return end
    local selected = ISInventoryPane.getActualItems(items)
    if #selected ~= 1 or selected[1] ~= gun then return end
    defer(actor, Preparation.reference(gun), returning,
        {toolkitWorldOperation='firearm', toolkitFirearmBody='ISEquipWeaponAction', item=gun}, resume)
    return true
end

function Chain.new(context)
    local live, native, successful = context.live, context.native, context.successful
    local prepare, runEpisode, enqueueExcept = context.prepare, context.runEpisode, context.enqueueExcept
    local cleanupMarker = {}
    local chain = {prepareCleanup=prepareCleanup}

    function chain.cleanupQueued(episode, parent, prior)
        episode.cleanup = parent
        if episode.firearmGrip then parent[cleanupMarker] = episode end
        if prior then prior.successor = episode end
    end

    -- Only a menu selection searches for an owner. An intervening action
    -- makes the new producer resolve the original items again at its turn.
    local function pending(actor, target)
        local queue = ISTimedActionQueue.queues[actor]
        local list = queue and queue.queue
        if not list or not queue.current or queue.current._isAddingActions then return end
        for index = #list, 1, -1 do
            local cleanup = list[index]
            local prior = cleanup[cleanupMarker]
            if prior and prior.cleanup == cleanup and prior.actor == actor and prior.queue == queue
                and (not cleanup.action or queue.current == cleanup) and not prior.stopped and not prior.invalid and not prior.successor
                and prior.token and not prior.token.toolkitCancelled and cleanup.toolkitQueueOperation == prior.token
                and same(target.object, prior.target.weapon) and (isClient() or target.object == prior.target.object)
                and live(prior) and native(prior.body, prior) then
                local preceding = list[index-1]
                local attached = preceding == prior.body or (preceding and preceding == prior.nativeChild
                    and prior.target.binding.acceptsChild(prior.target, preceding))
                    or index == 1 and queue.current == cleanup and prior.completed
                local source = target.object:getContainer()
                return prior, index == #list and attached
                    and (source == prior.root or prior.firearmLoan and source == prior.firearmLoan.source)
            end
        end
    end

    function chain.dispatch(callback, actor, target, binding, ...)
        local prior, adjacent = pending(actor, target)
        local returning, transfer = Toolkit.ActionQueueSettlement.activeBorrowedReturn(actor)
        local inFlight = returning == target.object
        if inFlight or prior and not adjacent then
            local fields = {toolkitWorldOperation='firearm', toolkitFirearmBody=target.body, gun=target.object,
                magazine=target.magazine and target.magazine.item}
            defer(actor, target.weapon, inFlight and transfer, fields, function(gun)
                binding.resume(target, gun)
            end)
            return
        end
        if target.object == actor:getPrimaryHandItem() and not prior then return callback(...) end
        local ok, episode = pcall(prepare, actor, target, callback, 'firearm')
        if not ok or not episode then return callback(...) end
        if prior then
            episode.predecessor = prior
            episode.restorationOwner = prior.restorationOwner or prior
            return Toolkit.ActionQueueOperations.runWith(prior.token, runEpisode, episode, callback, ...)
        end
        return Toolkit.ActionQueueOperations.run(runEpisode, episode, callback, ...)
    end

    -- The second menu also requests pickup and equip. Recheck each request
    -- in its native slot, when the first action has already run.
    function chain.sharedPreparation(episode, action)
        local prior = episode.predecessor
        if not prior or not native(action, episode) or not same(action.item, episode.target.weapon) then return end
        local actor, root = episode.actor, episode.root
        local transfer = action.Type == 'ISInventoryTransferAction'
        if transfer then
            local loan = prior.firearmLoan
            if not loan or action.srcContainer ~= loan.source or action.destContainer ~= root then return end
        elseif action.Type ~= 'ISEquipWeaponAction' then return end
        local gate = Toolkit.ActionQueueOperations.command(actor, function()
            local gun = inRoot(episode.root, episode.target.weapon)
            if live(episode) and native(action, episode) and gun
                and (transfer or actor:getPrimaryHandItem() == gun and actor:getSecondaryHandItem() ~= gun) then return end
            action.ignoreAction = false
            ISTimedActionQueue.add(action)
        end, {})
        episode.seen[gate] = true
        Toolkit.ActionQueueOperations.adopt(gate, action.toolkitQueueOperation)
        ISTimedActionQueue.add(gate)
        action.ignoreAction = true
        return true
    end

    -- Native addAfter inserts a continuation before cleanup. Only that exact child
    -- can contribute its own completion receipt to the parent's outcome.
    function chain.observeChild(episode, previous, action, queue)
        if not previous.action or queue ~= episode.queue or queue.current ~= previous or queue.queue[1] ~= previous
            or queue.queue[2] ~= action or previous.toolkitQueueOperation ~= episode.token
            or action.toolkitQueueOperation ~= episode.token or action.character ~= episode.actor or not live(episode) then return end
        if episode.nativeChild or not episode.target.binding.acceptsChild(episode.target, action) then
            episode.invalid = true
            return
        end
        episode.nativeChild = action
        episode.target.childType = action.Type
        return true
    end

    function chain.handOff(episode, parent)
        local use = episode.successor
        if not use or not successful(episode) or not live(use) or use.invalid or use.stopped
            or not use.cleanup or use.body.toolkitQueueOperation ~= episode.token
            or not native(use.body, use) then return false end
        local grip, loan = episode.firearmGrip, episode.firearmLoan
        local settlement = Toolkit.ActionQueueSettlement
        if not grip or episode.equipment[1] ~= grip or not settlement.earned(grip.handle)
            or loan and not settlement.earned(loan.handle) then return false end
        if not stillAdjacent(episode, parent, use) then return false end
        table.insert(use.equipment, 1, grip)
        if loan then table.insert(use.loans, 1, loan) end
        enqueueExcept(episode, loan, settlement)
        return true
    end

    return chain
end

return Chain
