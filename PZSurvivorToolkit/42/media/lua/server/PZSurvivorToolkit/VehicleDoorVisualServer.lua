-- This bridge relays only a bounded visual episode for the authenticated sender.
-- It never opens a door, moves a player, reserves a seat or accepts a pose/time.
local module = "PZSTVehicleDoorPull"
local players = {}
local function integer(value)
    return type(value) == "number" and value >= 0 and value <= 2147483647 and value == math.floor(value)
end
local function relay(actor, state, stage)
    local args = {actor = actor:getOnlineID(), vehicle = state.vehicle:getId(), episode = state.episode, stage = stage}
    for _, peer in ipairs(state.peers) do
        if getPlayerByOnlineID(peer:getOnlineID()) == peer then sendServerCommand(peer, module, "Stage", args) end
    end
end
local function stop(actor, record)
    if record.active then relay(actor, record.active, "stop"); record.active = nil end
end
local function nearby(actor, vehicle)
    return not actor:isDead() and not actor:getVehicle()
        and actor:DistToSquared(vehicle:getX(), vehicle:getY()) <= 36
        and math.abs(actor:getZ() - vehicle:getZ()) <= 1
end
local function supported(vehicle)
    local script = vehicle:getScript():getFullName()
    if script ~= "Base.CarNormal" and script ~= "Base.SportsCar" then return false end
    local part = vehicle:getPassengerDoor(0)
    return part and part:getId() == "DoorFrontLeft" and part:getInventoryItem() and part:getDoor()
end
Events.OnClientCommand.Add(function(mod, command, actor, args)
    if mod ~= module or command ~= "Stage" or not actor or type(args) ~= "table"
        or not integer(args.vehicle) or not integer(args.episode)
        or getPlayerByOnlineID(actor:getOnlineID()) ~= actor then return end
    local record = players[actor]
    local state = record and record.active
    if args.stage == "stop" then
        if state and state.episode == args.episode and state.vehicle:getId() == args.vehicle then stop(actor, record) end
        return
    end
    local vehicle = getVehicleById(args.vehicle)
    if not vehicle or not nearby(actor, vehicle) or not supported(vehicle) then return end
    local now = getTimestampMs()
    if args.stage == "reach" then
        if record and (args.episode <= record.latest or now - record.lastStart < 250) then return end
        local door = vehicle:getPassengerDoor(0):getDoor()
        if door:isOpen() or door:isLocked() then return end
        if not record then record = {}; players[actor] = record else stop(actor, record) end
        record.latest, record.lastStart = args.episode, now
        state = {vehicle = vehicle, episode = args.episode, stage = "reach", expires = now + 5000, peers = {}}
        record.active = state
        local online = getOnlinePlayers()
        for index = 0, online:size() - 1 do
            local peer = online:get(index)
            if peer ~= actor and not peer:isDead() and peer:DistToSquared(vehicle:getX(), vehicle:getY()) <= 2500 then
                state.peers[#state.peers + 1] = peer
            end
        end
    elseif args.stage == "opening" then
        if not state or state.vehicle ~= vehicle or state.episode ~= args.episode or state.stage ~= "reach" then return end
        state.stage = "opening"
    else return end
    relay(actor, state, args.stage)
end)
Events.OnTick.Add(function()
    local now = getTimestampMs()
    for actor, record in pairs(players) do
        local state = record.active
        local present = getPlayerByOnlineID(actor:getOnlineID()) == actor
        if state and (not present or now > state.expires or not nearby(actor, state.vehicle)
            or getVehicleById(state.vehicle:getId()) ~= state.vehicle) then stop(actor, record) end
        if not present then players[actor] = nil end
    end
end)
