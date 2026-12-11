require "PZSurvivorToolkit"

-- Cosmetic notifications only. Native actions retain all door and seat authority.
local Visual = {}
PZSurvivorToolkit.VehicleDoorVisual = Visual
local module = "PZSTVehicleDoorPull"
local serial, outgoing, incoming, newest = 0, {}, {}, {}
local function integer(value)
    return type(value) == "number" and value >= 0 and value <= 2147483647 and value == math.floor(value)
end
local function observe(actor, vehicle, stage)
    if type(toolkitDoorPullObserve) == "function" then pcall(toolkitDoorPullObserve, actor, vehicle, stage) end
end
function Visual.stage(actor, vehicle, stage)
    if not isClient() or not actor or not actor:isLocalPlayer() then return end
    local state = outgoing[actor]
    if stage == "reach" then
        if state then return end
        serial = serial + 1
        state = {vehicle = vehicle, episode = serial}
        outgoing[actor] = state
    elseif not state or state.vehicle ~= vehicle then return end
    sendClientCommand(actor, module, "Stage", {vehicle = vehicle:getId(), episode = state.episode, stage = stage})
    if stage == "stop" then outgoing[actor] = nil end
end
local function stop(actor, state)
    if incoming[actor] ~= state then return end
    incoming[actor] = nil
    observe(actor, state.vehicle, "stop")
end
-- A world can close without a final stop packet. Forget both directions
-- before calling observers, retaining the local sequence across reconnects.
local function resetSession()
    local previous = incoming
    outgoing, incoming, newest = {}, {}, {}
    for actor, state in pairs(previous) do observe(actor, state.vehicle, "stop") end
end
if Events.OnDisconnect then Events.OnDisconnect.Add(resetSession) end
if Events.OnMainMenuEnter then Events.OnMainMenuEnter.Add(resetSession) end
if Events.OnGameExit then Events.OnGameExit.Add(resetSession) end
if Events.OnGameStart then Events.OnGameStart.Add(resetSession) end
Events.OnServerCommand.Add(function(mod, command, args)
    if mod ~= module or command ~= "Stage" or type(args) ~= "table"
        or not integer(args.actor) or not integer(args.vehicle) or not integer(args.episode) then return end
    local actor, vehicle = getPlayerByOnlineID(args.actor), getVehicleById(args.vehicle)
    if not actor or actor:isLocalPlayer() or not vehicle then return end
    local state = incoming[actor]
    if args.stage == "stop" then
        if state and state.vehicle == vehicle and state.episode == args.episode then stop(actor, state) end
        return
    end
    if actor:isDead() or actor:getVehicle() or actor:DistToSquared(vehicle:getX(), vehicle:getY()) > 36
        or math.abs(actor:getZ() - vehicle:getZ()) > 1 then return end
    local script = vehicle:getScript():getFullName()
    if script ~= "Base.CarNormal" and script ~= "Base.SportsCar" then return end
    local door = vehicle:getPassengerDoor(0)
    if not door or door:getId() ~= "DoorFrontLeft" or not door:getInventoryItem() or not door:getDoor() then return end
    if args.stage == "reach" then
        if args.episode <= (newest[actor] or -1) then return end
        if state then stop(actor, state) end
        newest[actor] = args.episode
        state = {vehicle = vehicle, episode = args.episode, stage = "reach", expires = getTimestampMs() + 5000}
        incoming[actor] = state
    elseif args.stage == "opening" then
        if not state or state.vehicle ~= vehicle or state.episode ~= args.episode or state.stage ~= "reach" then return end
        state.stage = "opening"
    else return end
    observe(actor, vehicle, args.stage)
end)
Events.OnTick.Add(function()
    local now = getTimestampMs()
    for actor, state in pairs(incoming) do
        if now > state.expires or actor:isDead() or actor:getVehicle()
            or actor:DistToSquared(state.vehicle:getX(), state.vehicle:getY()) > 36
            or math.abs(actor:getZ() - state.vehicle:getZ()) > 1
            or getPlayerByOnlineID(actor:getOnlineID()) ~= actor
            or getVehicleById(state.vehicle:getId()) ~= state.vehicle then stop(actor, state) end
    end
    for actor in pairs(newest) do
        if getPlayerByOnlineID(actor:getOnlineID()) ~= actor then newest[actor] = nil end
    end
end)
return Visual
