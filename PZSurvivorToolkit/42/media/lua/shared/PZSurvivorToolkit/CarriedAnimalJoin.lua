-- On Host entry the owner loads the saved animal before the server allocates
-- its live ID. The owner does not receive a replacement item via Equip.
local module = 'PZSurvivorToolkitCarriedAnimal'

local function held(player)
    if not player or player:isDead() then return end
    local holder = player:getPrimaryHandItem()
    if not holder or holder ~= player:getSecondaryHandItem() or not instanceof(holder, 'AnimalInventoryItem')
        or holder:getContainer() ~= player:getInventory()
        or player:getInventory():getItemWithID(holder:getID()) ~= holder then return end
    local animal = holder:getAnimal()
    if not animal or animal:isDead() or animal:isExistInTheWorld() or animal:getVehicle() then return end
    return holder, animal
end

local function matches(args, player, holder, animal)
    return holder and args.player == player:getOnlineID() and args.holder == holder:getID()
        and args.animal == animal:getAnimalID() and args.kind == animal:getAnimalType()
end

if isServer() then
    Events.OnClientCommand.Add(function(mod, command, player, args)
        if mod ~= module or command ~= 'Resolve' or type(args) ~= 'table'
            or not player or getPlayerByOnlineID(player:getOnlineID()) ~= player then return end
        local holder, animal = held(player)
        if not matches(args, player, holder, animal) then return end
        local online = animal:getOnlineID()
        if online == -1 or getAnimal(online) ~= animal then return end
        print('[PZSurvivorToolkit] Confirmed carried animal ID for joining owner')
        sendServerCommand(player, module, 'Resolved', {
            player = player:getOnlineID(), holder = holder:getID(), animal = animal:getAnimalID(),
            kind = animal:getAnimalType(), online = online,
        })
    end)
    return
end

-- OnGameStart precedes the owner's ConnectedPacket. Even after it arrives,
-- sendClientCommand drops requests until IngameState.UpdateStuff runs.
-- The first ordinary OnTick follows that update. Start the timeout there.
local pending, polling = {}, false
local function waiting()
    for _ in pairs(pending) do return true end
    return false
end
local function poll()
    local now = getTimestampMs()
    for index, saved in pairs(pending) do
        saved.started = saved.started or now
        local player = getSpecificPlayer(index)
        local holder, animal = held(player)
        if player ~= saved.player or holder ~= saved.holder or animal ~= saved.animal
            or animal:getOnlineID() ~= saved.previous or now - saved.started > 15000
            or getAnimal(saved.previous) == animal then
            pending[index] = nil
        elseif not saved.sent and player:isLocalPlayer() and player:getOnlineID() ~= -1
            and getPlayerByOnlineID(player:getOnlineID()) == player then
            saved.sent = true
            print('[PZSurvivorToolkit] Requesting carried animal ID at join')
            sendClientCommand(player, module, 'Resolve', {
                player=player:getOnlineID(), holder=holder:getID(), animal=animal:getAnimalID(), kind=animal:getAnimalType(),
            })
        end
    end
    if not waiting() then
        Events.OnTick.Remove(poll)
        polling = false
    end
end

local function reset()
    if polling then Events.OnTick.Remove(poll) end
    pending, polling = {}, false
end

Events.OnGameStart.Add(function()
    reset()
    if not isClient() or not toolkitRestoreCarriedAnimal then return end
    for index = 0, getMaxActivePlayers() - 1 do
        local player = getSpecificPlayer(index)
        local holder, animal = held(player)
        if holder and getAnimal(animal:getOnlineID()) ~= animal then
            pending[index] = {player=player, holder=holder, animal=animal,
                previous=animal:getOnlineID()}
        end
    end
    if waiting() then
        polling = true
        Events.OnTick.Add(poll)
    end
end)

Events.OnServerCommand.Add(function(mod, command, args)
    if mod ~= module or command ~= 'Resolved' or type(args) ~= 'table' or not isClient() then return end
    if type(args.player) ~= 'number' then return end
    local player = getPlayerByOnlineID(args.player)
    if not player or not player:isLocalPlayer() then return end
    local index = player:getPlayerNum()
    local saved = pending[index]
    if not saved or not saved.sent or getSpecificPlayer(index) ~= player then return end
    pending[index] = nil
    local holder, animal = held(player)
    if player ~= saved.player or holder ~= saved.holder or animal ~= saved.animal
        or not matches(args, player, holder, animal) or type(args.online) ~= 'number'
        or getTimestampMs() - saved.started > 15000 then return end
    if not toolkitRestoreCarriedAnimal(player, holder, animal, saved.previous, args.online) then
        print('[PZSurvivorToolkit] Carried animal registration declined at join')
    end
end)

Events.OnMainMenuEnter.Add(reset)
if Events.OnDisconnect then Events.OnDisconnect.Add(reset) end
