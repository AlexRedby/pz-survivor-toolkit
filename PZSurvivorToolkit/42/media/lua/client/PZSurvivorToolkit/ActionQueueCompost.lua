local Toolkit = PZSurvivorToolkit
local Proof = require 'PZSurvivorToolkit/SourceProof'
local Collect = require 'PZSurvivorToolkit/CompostCollection'
local RowLink = require 'PZSurvivorToolkit/ActionQueueRowLink'
local links = RowLink.new()

local function tracked(row)
    local link = links.get(row)
    return link and link.operation
end

local function byId(container, id)
    return container and container:getItemById(id)
end

local function canonical(ticket)
    local result = ticket.output and byId(ticket.root, ticket.output)
    if result and result:getFullType() == 'Base.CompostBag' and result:getContainer() == ticket.root then return result end
end

local function collected(actor, args)
    local queue = actor and ISTimedActionQueue.queues[actor]
    local t = queue and tracked(queue.current)
    if t and t.paid and (queue.current == t.body or queue.current == t.command)
        and t.actor == actor and t.input == args.input and type(args.output) == 'number'
        and args.output ~= t.input and not t.output and (queue.toolkitOperationGeneration or 0) == t.generation then
        t.output = args.output
    end
end

local function sameQueue(t)
    return not t.used and ISTimedActionQueue.queues[t.actor] == t.queue and not t.token.toolkitCancelled
        and (t.queue.toolkitOperationGeneration or 0) == t.generation and not t.actor:isDead()
end

local function ready(t)
    if not sameQueue(t) or not t.paid or not isClient() or canonical(t) then return true end
    -- Delivery of a completed timed action, its new inventory item and the
    -- result message may be interleaved. Never search for a substitute.
    local now = getTimestampMs()
    t.deadline = t.deadline or now + 5000
    return now >= t.deadline
end

local function restore(t)
    local settings=Toolkit.Settings
    if not sameQueue(t) or not settings or type(settings.automaticRestoration)~='function'
        or settings.automaticRestoration(t.actor)~=true then return end
    t.used = true
    local actor, output = t.actor, canonical(t)
    if not output or not t.paid or byId(t.root, t.input) or output:isFavorite() then return end
    local intent = Toolkit.ActionQueueTidyIntent
    if t.revision == nil or intent.handRequestRevision(actor, true) ~= t.revision then return end
    local primary, secondary = actor:getPrimaryHandItem(), actor:getSecondaryHandItem()
    if primary and primary ~= output and primary:getID() ~= t.input then return end
    -- Equipping the empty sack may clear the other hand of a two-handed item.
    if secondary ~= t.secondary and not (t.both and secondary == nil) then return end
    -- If the native conversion displaced an ordinary held item, use its real
    -- equip action. Leave missing or explicitly replaced equipment alone.
    if t.previous and byId(t.root, t.previous:getID()) == t.previous and primary ~= t.previous then
        ISTimedActionQueue.add(ISEquipWeaponAction:new(actor, t.previous, 50, true, t.both))
    end
    local bag, source = t.bag, t.source
    if bag:getInventory() ~= source or not Toolkit.ActionQueuePolicy.isCarriedContainer(source, actor)
        or not source:isItemAllowed(output) or not source:hasRoomFor(actor, output) then
        HaloTextHelper.addText(actor, getText('UI_PZSurvivorToolkit_queue_floor_retained', output:getDisplayName()))
        return
    end
    local transfer = ISInventoryTransferUtil.newInventoryTransferAction(actor, output, t.root, source)
    transfer:setAllowMissingItems(true)
    ISTimedActionQueue.add(transfer)
end

local function install()
    local menu, policy = ISWorldObjectContextMenu, Toolkit.ActionQueuePolicy
    if not menu or not policy or not Toolkit.ActionQueueLifecycle or not Collect.supported() then return end
    local original, equip = menu.onGetCompost, menu.equip
    if not Proof.closure(original,'ISWorldObjectContextMenu.lua') or not Proof.closure(equip,'ISWorldObjectContextMenu.lua')
        or not Proof.matches('media/lua/client/ISUI/ISWorldObjectContextMenu.lua',249023046,nil,true) then return end
    local function started(action)
        local t = tracked(action)
        if t and action == t.equip then
            t.previous, t.secondary = t.actor:getPrimaryHandItem(), t.actor:getSecondaryHandItem()
            t.both = t.previous ~= nil and t.previous == t.secondary
            t.revision = Toolkit.ActionQueueTidyIntent.handRequestRevision(t.actor, true)
        end
    end
    local function begin(action, phase)
        local t = tracked(action)
        if not t or action ~= t.pickup or phase ~= 'perform' or not sameQueue(t)
            or action.srcContainer ~= t.source or action.destContainer ~= t.root or not policy.matchesNative(action) then return false end
        local group = action.queueList and #action.queueList == 1 and action.queueList[1]
        local item = group and #group.items == 1 and group.items[1]
        if not item or item:getID() ~= t.input or item:getFullType() ~= 'Base.EmptySandbag' then return false end
        if isClient() then
            if not action.transactionId or action.transactionId == 0 or not isItemTransactionDone(action.transactionId)
                or isItemTransactionRejected(action.transactionId) then return false end
        elseif byId(t.source,t.input) ~= item then return false end
        t.payment = Toolkit.ActionQueueSettlement.captureEffect(action)
        return t.payment ~= nil
    end
    local function finish(action, phase, succeeded)
        local t = tracked(action)
        if not t or action ~= t.pickup or phase ~= 'perform' or not t.payment then return end
        t.paid = succeeded and byId(t.root,t.input) ~= nil and not byId(t.source,t.input)
            and Toolkit.ActionQueueSettlement.confirmEffect(t.payment,true)
        t.payment = nil
    end
    if not Toolkit.ActionQueueLifecycle.registerObserver('compost-sack', {started=started,begin=begin,finish=finish}) then return end
    Collect.onCollected = collected
    Events.OnServerCommand.Add(function(module, command, args)
        if module == 'PZSurvivorToolkitCompost' and command == 'Collected' and type(args)=='table' and type(args.actor)=='number' then
            collected(getPlayerByOnlineID(args.actor), args)
        end
    end)
    local ops = Toolkit.ActionQueueOperations
    menu.onGetCompost = function(compost, item, actor)
        local source = item and item:getContainer()
        local bag = source and source:getContainingItem()
        if not bag or not actor or item:getFullType() ~= 'Base.EmptySandbag' or menu.equip ~= equip
            or not policy.isCarriedContainer(source, actor) or byId(source,item:getID()) ~= item
            or actor:isEquipped(item) then return original(compost,item,actor) end
        local token = {}
        return ops.runWith(token, function()
            if not luautils.walkAdj(actor, compost:getSquare()) then return end
            -- Native equip already calls transferIfNeeded. Enrol only that exact
            -- pickup and its native equip, without adding a duplicate transfer.
            equip(actor, actor:getPrimaryHandItem(), item, true, false)
            local q = ISTimedActionQueue.queues[actor]
            local list = q and q.queue
            local e, pickup = list and list[#list], list and list[#list-1]
            if not pickup or getmetatable(pickup) ~= ISInventoryTransferAction or pickup.item ~= item
                or pickup.srcContainer ~= source or pickup.destContainer ~= actor:getInventory() or pickup.toolkitQueueOperation ~= token
                or not e or getmetatable(e) ~= ISEquipWeaponAction or e.item ~= item or not e.primary or e.twoHands
                or e.toolkitQueueOperation ~= token then
                ISTimedActionQueue.add(ISGetCompost:new(actor,compost,item))
                return
            end
            local body = Collect:new(actor,compost,item)
            local t = {actor=actor, root=actor:getInventory(), source=source, bag=bag, input=item:getID(), token=token,
                queue=q, generation=q.toolkitOperationGeneration or 0, pickup=pickup, equip=e, body=body}
            local command = ops.command(actor,function() restore(t) end,{}, {ready=function() return ready(t) end})
            t.command = command
            for _, row in ipairs({pickup, e, body, command}) do links.bind(row, {operation=t}) end
            ISTimedActionQueue.add(body)
            ISTimedActionQueue.add(command)
        end)
    end
end

Events.OnGameStart.Add(install)
