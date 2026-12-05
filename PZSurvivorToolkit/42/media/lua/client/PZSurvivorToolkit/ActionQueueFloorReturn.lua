-- readItem already schedules pickup, reading and an optional return. The floor
-- container is a moving UI projection; remember the actual source instead.
local Toolkit = PZSurvivorToolkit
local Proof = require 'PZSurvivorToolkit/SourceProof'
local Placement = require 'PZSurvivorToolkit/FloorBookPlacement'
local Floor = {}
Toolkit.ActionQueueFloorReturn = Floor
local ticketKey, pickupKey, commandKey, access = {}, {}, {}, {}
local observerReady, readLine

local function withoutP4()
    return P4TidyUpMeister == nil and not getActivatedMods():contains('P4TidyUpMeister')
end

local function originalRead(callback)
    if not Proof.closure(callback, 'ISInventoryPaneContextMenu.lua') then return false end
    if readLine == nil then
        local path = 'media/lua/client/ISUI/ISInventoryPaneContextMenu.lua'
        if Proof.matches(path, 1708080922) then readLine = 3229
        elseif Proof.matches(path, 3980587789) then readLine = 2799
        else readLine = false end
    end
    return readLine and getFirstLineOfClosure(callback) == readLine
end

local function rootItem(ticket)
    local root = ticket.actor:getInventory()
    local item = root:getItemById(ticket.id)
    if item and item:getContainer() == root and item:getFullType() == ticket.kind
        and (item == ticket.original or isClient()) then return item end
end

local function sealed(owner, key)
    local reader = type(owner) == 'table' and rawget(owner, key)
    if type(reader) == 'function' then return reader(access, owner) end
end

local function bind(owner, key, value)
    owner[key] = function(secret, candidate)
        if secret == access and candidate == owner then return value end
    end
end

local function ticketForPickup(action)
    local ticket = sealed(action, pickupKey)
    if ticket and ticket.token == action.toolkitQueueOperation and ticket.actor == action.character then return ticket end
end

local function installObserver()
    if observerReady then return true end
    local lifecycle = Toolkit.ActionQueueLifecycle
    if not lifecycle then return false end
    observerReady = lifecycle.registerObserver('floor-return-pickup', {
        started = function(action)
            if action.Type ~= 'ISInventoryTransferAction' then return end
            local ticket = ticketForPickup(action)
            if not ticket then return end
            local world, item = ticket.world, ticket.original
            if world:getSquare() == ticket.square and world:getItem() == item and item:getWorldItem() == world
                and ticket.square:getWorldObjects():contains(world) then
                ticket.queue = ISTimedActionQueue.queues[ticket.actor]
                ticket.generation = ticket.queue.toolkitOperationGeneration or 0
                ticket.offX, ticket.offY, ticket.offZ = world:getOffX(), world:getOffY(), world:getOffZ()
                ticket.rx, ticket.ry, ticket.rz = item:getWorldXRotation(), item:getWorldYRotation(), item:getWorldZRotation()
                ticket.extended, ticket.persistent = world:isExtendedPlacement(), world:isIgnoreRemoveSandbox()
            end
        end,
        begin = function(action, phase)
            if phase ~= 'perform' or action.Type ~= 'ISInventoryTransferAction' then return false end
            local t = ticketForPickup(action)
            if not t or not t.queue or t.paid or t.proof then return false end
            local groups = action.queueList
            if not groups or #groups ~= 1 or #groups[1].items ~= 1 then return false end
            local member = groups[1].items[1]
            if not member or member:getID() ~= t.id or member:getFullType() ~= t.kind
                or action.srcContainer ~= t.floor or action.destContainer ~= t.actor:getInventory()
                or not Toolkit.ActionQueuePolicy.matchesCleanupPickupBinding(action) then return false end
            if isClient() and (type(action.transactionId) ~= 'number' or action.transactionId == 0
                or not isItemTransactionDone(action.transactionId) or isItemTransactionRejected(action.transactionId)) then return false end
            t.proof = Toolkit.ActionQueueSettlement.captureEffect(action)
            return t.proof ~= nil
        end,
        finish = function(action, phase, succeeded)
            if phase ~= 'perform' or action.Type ~= 'ISInventoryTransferAction' then return end
            local t = ticketForPickup(action)
            if not t or not t.proof then return end
            if succeeded == true and rootItem(t) and not t.square:getWorldObjects():contains(t.world) then
                local settlement = Toolkit.ActionQueueSettlement
                if t.handle then t.paid = settlement.earn(t.handle, t.proof, true)
                else t.paid = settlement.confirmEffect(t.proof, true) end
            end
            action[pickupKey], t.proof = nil, nil
        end,
    })
    if observerReady then
        Toolkit.ActionQueueDefinitions.registerBehavior('toolkit.floor-book-return', {
            types={'ISQueueActionsAction'}, matches=function(action) return Floor.originalReturn(action) ~= nil end,
            inspect=function(action)
                local native = Floor.originalReturn(action)
                return {knownInputs=false, items={[native.item:getID()]=true}, targets={[native.destContainer]=true},
                    deferred=true, cancelWaiting=true}
            end,
        })
    end
    return observerReady
end

local function retained(actor, item)
    HaloTextHelper.addText(actor, getText('UI_PZSurvivorToolkit_queue_floor_retained', item:getDisplayName()))
end

-- The floor pane is only a projection. The ticket captures one physical item
-- at native pickup start and earns its return only on the matching transfer.
function Floor.trackPickup(action, handle)
    local actor, item, source = action.character, action.item, action.srcContainer
    local token = action.toolkitQueueOperation
    if not token or sealed(action, pickupKey) or action.Type ~= 'ISInventoryTransferAction' or not item or not source
        or source:getType() ~= 'floor' or action.destContainer ~= actor:getInventory() or item:getContainer() ~= source
        or source ~= ISInventoryPage.GetFloorContainer(actor:getPlayerNum())
        or not withoutP4() or not installObserver() then return end
    local world = item:getWorldItem()
    local square = world and world:getSquare()
    if not square or world:getItem() ~= item or not square:getWorldObjects():contains(world) then return end
    local ticket = {actor=actor, token=token, original=item, id=item:getID(), kind=item:getFullType(), floor=source,
        world=world, square=square, x=square:getX(), y=square:getY(), z=square:getZ(), handle=handle}
    bind(action, pickupKey, ticket)
    return ticket
end

function Floor.placement(actor, ticket, class, native)
    if ticket.used or ticket.token.toolkitCancelled then return end
    ticket.used = true
    local item = rootItem(ticket)
    if not item or ticket.actor ~= actor or actor:isDead() or item:isFavorite()
        or actor:isEquipped(item) or not withoutP4() then return end
    if not ticket.paid or ISTimedActionQueue.queues[actor] ~= ticket.queue
        or (ticket.queue.toolkitOperationGeneration or 0) ~= ticket.generation then
        retained(actor, item)
        return
    end
    local square = getCell():getGridSquare(ticket.x, ticket.y, ticket.z)
    local here = actor:getCurrentSquare()
    if not here or not square or square ~= ticket.square or here:getZ() ~= ticket.z
        or math.abs(here:getX()-ticket.x) > 1 or math.abs(here:getY()-ticket.y) > 1
        or not native:canDropOnFloor(square) or not native:floorHasRoomFor(square, item) then
        retained(actor, item)
        return
    end
    local placement = class:new(actor, item, square, ticket.offX, ticket.offY, ticket.offZ,
        ticket.rz, ticket.rx, ticket.ry, ticket.extended, ticket.persistent)
    if placement:isValid() then return placement end
    retained(actor, item)
end

function Floor.originalReturn(command)
    local ticket = sealed(command, commandKey)
    if ticket and ticket.command == command then return ticket.nativeReturn end
end

function Floor.menuAction(action, token, callback)
    if not token then return end
    local ticket = sealed(token, ticketKey)
    local actor, item = action.character, action.item
    if not ticket then
        if not item or not instanceof(item, 'Literature') or not originalRead(callback) then return end
        local pickup = Floor.trackPickup(action)
        if pickup then bind(token, ticketKey, pickup) end
    elseif ticket.actor == actor and item == ticket.original then
        if action.Type == 'ISReadABook' and getmetatable(action) == ISReadABook then
            ticket.reader = action
        elseif ticket.reader and not ticket.command and action.Type == 'ISInventoryTransferAction'
            and getmetatable(action) == ISInventoryTransferAction and action.allowMissingItems == true
            and action.srcContainer == actor:getInventory() and action.destContainer == ticket.floor then
            local command = Toolkit.ActionQueueOperations.command(actor, function(player)
                local placement = Floor.placement(player, ticket, Placement, ticket.nativeReturn)
                if placement then ISTimedActionQueue.add(placement) end
            end, {})
            ticket.nativeReturn, ticket.command = action, command
            bind(command, commandKey, ticket)
            return command
        end
    end
end

return Floor
