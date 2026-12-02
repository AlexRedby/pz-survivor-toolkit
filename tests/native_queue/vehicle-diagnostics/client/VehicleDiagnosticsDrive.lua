local D = require 'PZSurvivorToolkit/VehicleDiagnosticsClient'
local Window = require 'PZSurvivorToolkit/VehicleDiagnostics'
local M = {}

local function click(control)
    assert(control and control.enable and not control.disabledOptions[control.optionsIndex[1]],
        'Disabled diagnostics checkbox')
    control.mouseOverOption = 1
    control:onMouseDown(4, 4); control:onMouseUp(4, 4)
end

-- The caller owns entry, server-side preparation and the surrounding Host run.
-- Only client1 may invoke this module: the input helper is guarded by its cache.
function M.start(vehicle, log)
    local player = assert(getPlayer())
    assert(isClient() and isCoopHost() and player:getUsername() == 'client1', 'Host driver required')
    assert(player:getVehicle() == vehicle and vehicle:isDriver(player), 'Native driver seat required')
    assert(vehicle:isEngineRunning(), 'Server-prepared running engine required')
    assert(type(lightsFixtureInput) == 'function', 'Owned native input helper required')
    log = log or function(text) print('[VEHICLE_DIAGNOSTICS] ' .. text) end
    local stage, since, began, nextAt = 'initial', getTimestampMs(), getTimestampMs(), 0
    local window, closed, origin, motionSince
    local function marker(event)
        log('DRIVE t=' .. getTimestampMs() .. ' event=' .. event .. ' vehicle=' .. vehicle:getId()
            .. ' driver=' .. player:getOnlineID() .. ' pos=' .. vehicle:getX() .. ',' .. vehicle:getY()
            .. ' speed=' .. vehicle:getCurrentSpeedKmHour() .. ' gear=' .. vehicle:getTransmissionNumberLetter())
    end
    local function advance(name)
        stage, since, motionSince = name, getTimestampMs(), nil
    end
    local function states(localState, serverState)
        window:refresh()
        return D.localStatus() == localState and D.server.status == serverState and not D.server.pending
            and window.record:isSelected(1) == (localState == 'active')
            and window.serverRecord:isSelected(1) == (serverState == 'active')
    end
    local function close()
        closed = window
        window:close(); window = nil
    end
    local function absent()
        assert(closed and not UIManager.getUI():contains(closed.javaObject), 'Diagnostics window still managed')
    end
    local function drive(name, mode, reverse)
        absent()
        assert(D.localStatus() == 'active' and D.server.status == 'active', 'Recording lost during driving')
        local dx, dy = vehicle:getX() - origin.x, vehicle:getY() - origin.y
        local distance = math.sqrt(dx*dx + dy*dy)
        local moving = math.abs(vehicle:getCurrentSpeedKmHour()) >= 1
            and (vehicle:getTransmissionNumberLetter() == 'R') == reverse
        if moving and not motionSince then motionSince = getTimestampMs() end
        assert(getTimestampMs() - since < 18000, 'Native ' .. name .. ' motion timed out')
        if not moving or not motionSince or getTimestampMs() - motionSince < 3000 or distance < 2 then return end
        marker(name)
        getCore():TakeFullScreenshot('vehicle-diagnostics-drive-' .. name .. '.png')
        lightsFixtureInput(mode)
        advance(name .. '-brake')
    end
    local function run()
        assert(getTimestampMs() - began < 100000, 'Bounded diagnostics driving timed out: ' .. stage)
        assert(player:getVehicle() == vehicle and vehicle:isDriver(player), 'Driver occupancy changed')
        D.pollServer()
        if stage == 'initial' then
            lightsFixtureInput(3)
            window = window or Window.show()
            if not states('off', 'off') then return end
            marker('begin')
            click(window.record); click(window.serverRecord)
            assert(D.localStatus() == 'active' and D.server.pending, 'Checkbox start request missing')
            advance('active')
        elseif stage == 'active' then
            if not states('active', 'active') then return end
            log('DRIVE_PATH client=' .. D.localPath())
            log('DRIVE_PATH server=' .. D.server.path)
            marker('active')
            getCore():TakeFullScreenshot('vehicle-diagnostics-drive-active.png')
            close(); advance('closed')
        elseif stage == 'closed' then
            if getTimestampMs() - since < 700 then return end
            absent(); marker('closed')
            origin = {x=vehicle:getX(), y=vehicle:getY()}
            lightsFixtureInput(2); advance('forward')
        elseif stage == 'forward' then
            drive('forward', 3, false)
        elseif stage == 'forward-brake' then
            absent()
            assert(getTimestampMs() - since < 15000, 'Forward braking timed out')
            if math.abs(vehicle:getCurrentSpeedKmHour()) > .1 then return end
            marker('forward-stopped')
            origin = {x=vehicle:getX(), y=vehicle:getY()}
            lightsFixtureInput(1); advance('reverse')
        elseif stage == 'reverse' then
            drive('reverse', 3, true)
        elseif stage == 'reverse-brake' then
            absent()
            assert(getTimestampMs() - since < 15000, 'Reverse braking timed out')
            if math.abs(vehicle:getCurrentSpeedKmHour()) > .1 then return end
            marker('reverse-stopped')
            window = Window.show(); advance('reopen')
        elseif stage == 'reopen' then
            if not states('active', 'active') then return end
            marker('reopen-active')
            click(window.record); click(window.serverRecord)
            assert(D.localStatus() == 'off' and D.server.pending, 'Checkbox stop request missing')
            advance('off')
        elseif stage == 'off' then
            if not states('off', 'off') then return end
            marker('off')
            getCore():TakeFullScreenshot('vehicle-diagnostics-drive-off.png')
            close(); advance('finish')
        elseif stage == 'finish' then
            if getTimestampMs() - since < 700 then return end
            absent()
            assert(D.localStatus() == 'off' and D.server.status == 'off' and not D.server.pending,
                'Diagnostics did not remain stopped')
            assert(math.abs(vehicle:getCurrentSpeedKmHour()) <= .1, 'Vehicle did not remain stopped')
            lightsFixtureInput(-1); marker('complete'); stage = 'done'
            return true
        end
        return stage == 'done'
    end
    return function()
        if stage == 'done' then return true end
        if getTimestampMs() < nextAt then return false end
        nextAt = getTimestampMs() + 100
        local ok, result = pcall(run)
        if not ok then
            lightsFixtureInput(-1)
            D.setLocal(false)
            if not D.server.pending then D.setServer(false) end
            if window then window:close() end
            error(result)
        end
        return result
    end
end
return M
