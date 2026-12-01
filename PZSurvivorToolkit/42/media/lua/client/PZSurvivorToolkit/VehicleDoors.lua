require "PZSurvivorToolkit"
require "Vehicles/ISUI/ISVehicleMenu"
require "Vehicles/TimedActions/ISCloseVehicleDoor"
require "Vehicles/TimedActions/ISEnterVehicle"
require "Vehicles/TimedActions/ISExitVehicle"

local Doors = {}
PZSurvivorToolkit.VehicleDoors = Doors

local function openDoor(character, vehicle)
    if not character or character:isDead() or character:getVehicle() ~= vehicle or not vehicle then return end
    local seat = vehicle:getSeat(character)
    if seat < 0 then return end
    local part = vehicle:getPassengerDoor(seat)
    if part and part:getInventoryItem() and part:getDoor() and part:getDoor():isOpen() then return part end
end

local function pendingClose(character, vehicle, part)
    local queue = ISTimedActionQueue.queues[character]
    for _, action in ipairs(queue and queue.queue or {}) do
        if action.Type == "ISCloseVehicleDoor" and action.vehicle == vehicle and action.part == part then return true end
    end
    return false
end

function Doors.canClose(character, vehicle, part)
    local speeds = UIManager.getSpeedControls()
    if speeds and speeds:getCurrentGameSpeed() == 0 then return false end
    return part ~= nil and openDoor(character, vehicle) == part and not pendingClose(character, vehicle, part)
end

function Doors.close(character, vehicle, part)
    -- Menu callbacks can outlive their seat, vehicle or installed door.
    if not Doors.canClose(character, vehicle, part) then return end
    ISTimedActionQueue.add(ISCloseVehicleDoor:new(character, vehicle, part))
end

local function hasCloseSlice(menu, character, part)
    for _, slice in ipairs(menu.slices) do
        local command = slice.command
        if command and command[2] == character then
            if command[1] == Doors.close and command[4] == part then return true end
            if command[1] == ISVehicleMenu.onCloseDoor and command[3] == part then return true end
        end
    end
    return false
end

-- Opening actions finish before some animated panels reach their open pose. Wait
-- before the native seat transfer, while the actor still owns its original position.
function Doors.waitForOpening(action, entering)
    local probe = toolkitVehicleDoorOpeningProgress
    if type(probe) ~= "function" or type(getTimestampMs) ~= "function" then return false end
    local character = action.character
    if not character then return false end
    local vehicle = entering and action.vehicle or character:getVehicle()
    if not vehicle then return false end
    -- DAMN selects its own transfer choreography in start(), after waitToStart.
    if DAMN and type(DAMN.vehicleIsManaged) == "function" then
        local known, managed = pcall(function() return DAMN:vehicleIsManaged(vehicle:getScript():getFullName()) end)
        if not known or managed then return false end
    end
    local seat = entering and action.seat or vehicle:getSeat(character)
    if type(seat) ~= "number" or seat < 0 then return false end
    local ok, progress = pcall(probe, character, vehicle, seat, entering)
    if not ok or type(progress) ~= "number" or progress ~= progress or progress < 0 or progress >= 1 then
        action.pzstDoorOpening = nil
        return false
    end
    local now = getTimestampMs()
    if type(now) ~= "number" or now ~= now then return false end
    local state = action.pzstDoorOpening
    if not state or state.vehicle ~= vehicle or state.seat ~= seat then
        state = {vehicle = vehicle, seat = seat, progress = progress, lastTick = now, stalled = 0}
        action.pzstDoorOpening = state
    end
    if state.bypassed then return false end
    local elapsed = now - state.lastTick
    state.lastTick = now
    -- A resumed or slow frame contributes at most one ordinary watchdog step.
    -- Repeated slow frames must still escape a permanently stalled foreign track.
    state.stalled = state.stalled + math.max(0, math.min(elapsed, 100))
    if progress > state.progress + .00001 then
        state.progress, state.stalled = progress, 0
    elseif progress < state.progress - .0001 or state.stalled >= 500 then
        -- Do not trap a transfer behind a stalled or repeatedly restarted foreign track.
        state.bypassed = true
        return false
    end
    return true
end

local function installTransferWait(class, entering)
    if not class or class.PZSTDoorOpeningWaitInstalled then return end
    class.PZSTDoorOpeningWaitInstalled = true
    local waitToStart = class.waitToStart
    function class:waitToStart(...)
        if waitToStart and waitToStart(self, ...) then return true end
        return Doors.waitForOpening(self, entering)
    end
end

local function install()
    installTransferWait(ISEnterVehicle, true)
    installTransferWait(ISExitVehicle, false)
    if ISVehicleMenu.PZSTCloseDoorInstalled then return end
    ISVehicleMenu.PZSTCloseDoorInstalled = true
    local showRadialMenu = ISVehicleMenu.showRadialMenu
    function ISVehicleMenu.showRadialMenu(character, ...)
        local menu = getPlayerRadialMenu(character:getPlayerNum())
        local wasVisible = menu:isReallyVisible()
        local result = showRadialMenu(character, ...)
        local speeds = UIManager.getSpeedControls()
        if speeds and speeds:getCurrentGameSpeed() == 0 then return result end
        local vehicle = character:getVehicle()
        local part = openDoor(character, vehicle)
        if not part then return result end
        -- AddUI is deferred; the opened menu is not really visible until the next frame.
        -- Its previous visibility distinguishes native open from toggle-close.
        if not wasVisible and not hasCloseSlice(menu, character, part) then
            menu:addSlice(getText("ContextMenu_Close_door"), getTexture("media/textures/PZSurvivorToolkit/vehicle_close_door_radial.png"),
                Doors.close, character, vehicle, part)
        end
        return result
    end
end

Events.OnGameStart.Add(install)
return Doors
