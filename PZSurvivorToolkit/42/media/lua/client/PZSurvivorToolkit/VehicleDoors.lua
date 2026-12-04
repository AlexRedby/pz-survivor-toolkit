require "PZSurvivorToolkit"
require "PZSurvivorToolkit/VehicleDoorVisual"
require "Vehicles/ISUI/ISVehicleMenu"
require "Vehicles/TimedActions/ISCloseVehicleDoor"
require "Vehicles/TimedActions/ISOpenVehicleDoor"
require "Vehicles/TimedActions/ISEnterVehicle"
require "Vehicles/TimedActions/ISExitVehicle"
require "Vehicles/TimedActions/ISPathFindAction"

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

-- Only the native adjacent Open -> driver Enter pair owns an exterior pull.
-- Contexts are actor-local: a second player cannot cancel or advance this actor.
local pulls = {}
local function visualStage(state, stage)
    local visual = PZSurvivorToolkit.VehicleDoorVisual
    if visual then visual.stage(state.character, state.vehicle, stage) end
end

local function cancelPull(state)
    if not state or pulls[state.character] ~= state then return end
    pulls[state.character] = nil
    visualStage(state, "stop")
    if type(toolkitDoorPullCancel) == "function" then
        pcall(toolkitDoorPullCancel, state.character, state.vehicle)
    end
end

local function pullOwner(state, action)
    if state.open.character ~= state.character or state.open.vehicle ~= state.vehicle
        or state.open.part ~= state.part
        or state.enter.character ~= state.character or state.enter.vehicle ~= state.vehicle or state.enter.seat ~= 0
        or getmetatable(state.open) ~= ISOpenVehicleDoor or getmetatable(state.enter) ~= ISEnterVehicle
        or state.vehicle:getPassengerDoor(0) ~= state.part or not state.part:getInventoryItem()
        or not state.part:getDoor() then return false end
    local queue = ISTimedActionQueue.queues[state.character]
    if not queue or queue.current ~= action or queue.queue[1] ~= action then return false end
    if action == state.open then return queue.queue[2] == state.enter end
    return action == state.enter and (state.phase == "entry" or state.phase == "seated")
end

local function livePull(action)
    local state = pulls[action.character]
    if not state then return end
    if state.character:isDead() or (state.phase == "seated" and state.character:getVehicle() ~= state.vehicle)
        or (state.phase ~= "seated" and state.character:getVehicle() ~= nil)
        or action.vehicle ~= state.vehicle or not pullOwner(state, action) then
        cancelPull(state)
        return
    end
    return state
end

local function managedVehicle(vehicle)
    if not DAMN or type(DAMN.vehicleIsManaged) ~= "function" then return false end
    local ok, managed = pcall(function() return DAMN:vehicleIsManaged(vehicle:getScript():getFullName()) end)
    return not ok or managed
end

local function beginPull(action)
    if action.pzstDoorPullAttempted then return end
    if type(toolkitDoorPullBegin) ~= "function" or type(toolkitDoorPullReachPending) ~= "function"
        or type(toolkitDoorPullOpen) ~= "function" or type(toolkitDoorPullAwaitEntry) ~= "function"
        or type(toolkitDoorPullHandoff) ~= "function"
        or type(toolkitDoorPullCancel) ~= "function" then return end
    action.pzstDoorPullAttempted = true
    local actor, vehicle, part = action.character, action.vehicle, action.part
    local queue = actor and ISTimedActionQueue.queues[actor]
    if not queue or queue.current ~= action or queue.queue[1] ~= action
        or getmetatable(action) ~= ISOpenVehicleDoor or not vehicle or not part
        or actor:isDead() or actor:getVehicle() ~= nil or managedVehicle(vehicle) then return end
    -- A door without a container can report Open.seat=-1. The native Enter
    -- action and the vehicle's passenger door identify the actual driver side.
    local enter = queue.queue[2]
    if not enter or getmetatable(enter) ~= ISEnterVehicle or enter.character ~= actor
        or enter.vehicle ~= vehicle or enter.seat ~= 0 or enter.started
        or vehicle:getPassengerDoor(0) ~= part
        or not part:getInventoryItem() or not part:getDoor() or part:getDoor():isOpen()
        or part:getDoor():isLocked() then return end
    local script = vehicle:getScript():getFullName()
    if script ~= "Base.CarNormal" and script ~= "Base.SportsCar" then return end
    cancelPull(pulls[actor])
    local ok, accepted = pcall(toolkitDoorPullBegin, actor, vehicle, part, enter)
    if ok and accepted == true then
        pulls[actor] = {character = actor, vehicle = vehicle, part = part, open = action, enter = enter, phase = "reach"}
    end
end

local function pollPull(state, probe)
    if type(probe) ~= "function" then cancelPull(state); return false end
    local ok, pending = pcall(probe, state.character, state.vehicle)
    if not ok then cancelPull(state); return false end
    return pending == true
end

local function cancelActionPull(action)
    local state = pulls[action.character]
    if state and (state.open == action or state.enter == action) then cancelPull(state) end
end

local function installPull()
    if not ISOpenVehicleDoor or ISOpenVehicleDoor.PZSTDoorPullInstalled then return end
    ISOpenVehicleDoor.PZSTDoorPullInstalled = true
    local wait, start, update, perform = ISOpenVehicleDoor.waitToStart, ISOpenVehicleDoor.start,
        ISOpenVehicleDoor.update, ISOpenVehicleDoor.perform
    function ISOpenVehicleDoor:waitToStart(...)
        if wait and wait(self, ...) then return true end
        beginPull(self)
        local state = livePull(self)
        if not state then return false end
        local pending = pollPull(state, toolkitDoorPullReachPending)
        if pulls[self.character] == state and not state.visualReach and type(toolkitDoorPullReaching) == "function" then
            local ok, reaching = pcall(toolkitDoorPullReaching, self.character, self.vehicle)
            if ok and reaching then state.visualReach = true; visualStage(state, "reach") end
        end
        return pending
    end
    function ISOpenVehicleDoor:start(...)
        local state = livePull(self)
        local result = start(self, ...)
        -- Native Open owns panel playback, sounds, duration and all paid effects.
        if state then
            state.phase = "opening"
            local ok, opening = pcall(toolkitDoorPullOpen, self.character, self.vehicle, self.part)
            if not ok or not opening then cancelPull(state)
            elseif state.visualReach then visualStage(state, "opening") end
        end
        return result
    end
    function ISOpenVehicleDoor:update(...)
        local result = update(self, ...)
        local state = livePull(self)
        if state then pollPull(state, toolkitDoorPullAwaitEntry) end
        return result
    end
    function ISOpenVehicleDoor:perform(...)
        local state = livePull(self)
        if state then
            local ok, pending = pcall(toolkitDoorPullHandoff, self.character, self.vehicle, self.action)
            if ok and pending then state.phase = "entry" else cancelPull(state) end
        end
        -- onCompleted removes Open and starts the same native Enter action.
        return perform(self, ...)
    end
    local enterStart = ISEnterVehicle.start
    function ISEnterVehicle:start(...)
        local state = livePull(self)
        local result = enterStart(self, ...)
        -- Preserve the endpoint through native bEnteringVehicle: the renderer
        -- and camera still need it until native entry actually finishes.
        if state then state.phase = "seated"; visualStage(state, "stop") end
        return result
    end
    local enterPerform = ISEnterVehicle.perform
    function ISEnterVehicle:perform(...)
        local state = livePull(self)
        local result = enterPerform(self, ...)
        if state then cancelPull(state) end
        return result
    end
    for _, class in ipairs({ISOpenVehicleDoor, ISEnterVehicle}) do
        for _, name in ipairs({"stop", "forceCancel", "interruptWaitToStart"}) do
            local original = class[name]
            class[name] = function(self, ...)
                cancelActionPull(self)
                if original then return original(self, ...) end
            end
        end
    end
    if Events.OnTick then
        Events.OnTick.Add(function()
            for _, state in pairs(pulls) do
                local action = (state.phase == "entry" or state.phase == "seated") and state.enter or state.open
                livePull(action)
            end
        end)
    end
end

local function installTransferWait(class, entering)
    if not class or class.PZSTDoorOpeningWaitInstalled then return end
    class.PZSTDoorOpeningWaitInstalled = true
    local waitToStart = class.waitToStart
    function class:waitToStart(...)
        local waiting = waitToStart and waitToStart(self, ...)
        if entering then
            local state = livePull(self)
            if state then
                if pollPull(state, toolkitDoorPullAwaitEntry) then return true end
            end
        end
        if waiting then return true end
        return Doors.waitForOpening(self, entering)
    end
end

-- A native driver Exit -> Close pair first walks clear of the closing leaf.
-- The Java guard owns the checked landing and corridor; the native path action
-- owns locomotion and Close remains the sole owner of panel/sound/door effects.
local exitCloses = {}
local function releaseExitClose(state, started)
    if not state or exitCloses[state.character] ~= state then return end
    exitCloses[state.character] = nil
    if not started then state.close.pzstExitCloseCancelled = state end
    state.close.maxTime = state.duration
    pcall(toolkitDoorExitCloseCancel, state.character, state.vehicle)
end

local function skipExitClose(state)
    if not state then return end
    local close, actor = state.close, state.character
    local queue = ISTimedActionQueue.queues[actor]
    releaseExitClose(state)
    if not queue then return end
    if queue.current == close and queue.queue[1] == close then
        -- An unstarted native action does not call stop(). Retire just this
        -- queue item, with no Close.start/complete and no reset of later work.
        close.action:setTime(-1)
        close:forceStop()
        queue:onCompleted(close)
    else
        for i, action in ipairs(queue.queue) do
            if action == close then
                close:forceCancel()
                table.remove(queue.queue, i)
                break
            end
        end
    end
end

local function installExitClose()
    if not ISCloseVehicleDoor or not ISPathFindAction or ISExitVehicle.PZSTExitCloseInstalled then return end
    ISExitVehicle.PZSTExitCloseInstalled = true
    local exitStart, exitUpdate = ISExitVehicle.start, ISExitVehicle.update
    local function prepare(self)
        if self.pzstExitCloseAttempted then return end
        local actor, vehicle = self.character, self.character:getVehicle()
        local queue = ISTimedActionQueue.queues[actor]
        local close = queue and queue.queue[2]
        if type(toolkitDoorExitCloseBegin) == 'function' and type(toolkitDoorExitCloseWaypoint) == 'function'
            and type(toolkitDoorExitCloseWalk) == 'function' and type(toolkitDoorExitCloseWalking) == 'function'
            and type(toolkitDoorExitClosePending) == 'function' and type(toolkitDoorExitCloseCancel) == 'function'
            and queue and queue.current == self and queue.queue[1] == self and getmetatable(self) == ISExitVehicle
            and vehicle and not managedVehicle(vehicle) and close and getmetatable(close) == ISCloseVehicleDoor
            and close.character == actor and close.vehicle == vehicle and not close.started
            and vehicle:getSeat(actor) == 0 and vehicle:getPassengerDoor(0) == close.part then
            self.pzstExitCloseAttempted = true
            releaseExitClose(exitCloses[actor])
            local ok, result = pcall(toolkitDoorExitCloseBegin, actor, vehicle, close.part, self.action, close)
            if ok and (result == 'move' or result == 'skip') then
                local state = {character=actor, vehicle=vehicle, exit=self, close=close, duration=close.maxTime}
                exitCloses[actor] = state
                if result == 'skip' then skipExitClose(state)
                else
                    -- Close otherwise has zero duration and can finish during its wait.
                    close.maxTime = -1
                    local success, waypoint = pcall(toolkitDoorExitCloseWaypoint, actor, vehicle)
                    local walk = success and waypoint and ISPathFindAction:pathToLocationF(actor,
                        waypoint:x(), waypoint:y(), waypoint:z())
                    local inserted = walk and ISTimedActionQueue.addAfter(self, walk)
                    local bound, accepted = false, false
                    if inserted then bound, accepted = pcall(toolkitDoorExitCloseWalk, actor, vehicle, walk) end
                    if not inserted or not bound or accepted ~= true then
                        if inserted then queue:removeFromQueue(walk) end
                        skipExitClose(state)
                    else
                        state.walk = walk
                        local valid, update = walk.isValid, walk.update
                        function walk:isValid(...)
                            if not valid(self, ...) then return false end
                            local live, walking = pcall(toolkitDoorExitCloseWalking, actor, vehicle, self.action)
                            return live and walking == true
                        end
                        function walk:update(...)
                            local live, walking = pcall(toolkitDoorExitCloseWalking, actor, vehicle, self.action)
                            if not live or walking ~= true then self:forceStop(); return end
                            return update(self, ...)
                        end
                        for _, name in ipairs({'stop', 'forceCancel', 'interruptWaitToStart'}) do
                            local original = walk[name]
                            walk[name] = function(action, ...)
                                releaseExitClose(state)
                                if original then return original(action, ...) end
                            end
                        end
                    end
                end
            end
        end
    end
    function ISExitVehicle:start(...)
        prepare(self)
        return exitStart(self, ...)
    end
    function ISExitVehicle:update(...)
        -- Native onExit may begin an idle Exit synchronously before appending
        -- Close. Admit that exact pair on its first subsequent native update.
        prepare(self)
        return exitUpdate(self, ...)
    end
    local closeWait, closeStart = ISCloseVehicleDoor.waitToStart, ISCloseVehicleDoor.start
    function ISCloseVehicleDoor:waitToStart(...)
        if self.pzstExitCloseCancelled then skipExitClose(self.pzstExitCloseCancelled); return true end
        local state = exitCloses[self.character]
        if not state or state.close ~= self then return closeWait and closeWait(self, ...) or false end
        self.action:setTime(-1)
        local queue = ISTimedActionQueue.queues[self.character]
        if not queue or queue.current ~= self or queue.queue[1] ~= self then
            skipExitClose(state); return true
        end
        local ok, result = pcall(toolkitDoorExitClosePending, self.character, self.vehicle, self.action)
        if not ok or (result ~= 'wait' and result ~= 'ready') then skipExitClose(state); return true end
        if result == 'wait' then return true end
        self.character:faceLocation(self.vehicle:getX(), self.vehicle:getY())
        if self.character:shouldBeTurning() then return true end
        return closeWait and closeWait(self, ...) or false
    end
    function ISCloseVehicleDoor:start(...)
        local state = exitCloses[self.character]
        local result = closeStart(self, ...)
        if state and state.close == self then releaseExitClose(state, true) end
        return result
    end
    for _, class in ipairs({ISExitVehicle, ISCloseVehicleDoor}) do
        for _, name in ipairs({'stop', 'forceCancel', 'interruptWaitToStart'}) do
            local original = class[name]
            class[name] = function(self, ...)
                local state = exitCloses[self.character]
                if state and (state.exit == self or state.close == self) then releaseExitClose(state) end
                if original then return original(self, ...) end
            end
        end
    end
    if Events.OnTick then
        Events.OnTick.Add(function()
            for actor, state in pairs(exitCloses) do
                local q = ISTimedActionQueue.queues[actor]
                local current = q and q.current
                local owned = q and q.queue[1] == current and (
                    current == state.exit and q.queue[2] == state.walk and q.queue[3] == state.close
                    or current == state.walk and q.queue[2] == state.close
                    or current == state.close)
                if actor:isDead() or not owned then skipExitClose(state) end
            end
        end)
    end
end

local function install()
    for _, state in pairs(exitCloses) do releaseExitClose(state) end
    for _, state in pairs(pulls) do cancelPull(state) end
    installPull()
    installTransferWait(ISEnterVehicle, true)
    installTransferWait(ISExitVehicle, false)
    installExitClose()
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
