-- Inspect the installed lens, then capture its beam without auxiliary lighting.
local M = {}

function M.start(vehicle, spec, controls)
    local since = getTimestampMs()
    local stage = 'warm'
    local suffix = spec.face == 'rear' and 'Rear' or ''
    local name = vehicle:getScript():getName() .. '_' .. spec.face
    assert(vehicle:getScript():getFullName() == spec.script, 'unexpected lamp-view vehicle')
    lightsFixtureCamera(0.65)
    lightsFixtureInput(0)

    local function live()
        if not vehicle:getHeadlightsOn() then return false end
        if spec.face == 'rear' and (not ReverseDriveLights.Client.players[0]
                or not ReverseDriveLights.isVehicleInReverse(vehicle)
                or math.abs(vehicle:getCurrentSpeedKmHour()) < 1) then return false end
        for _, side in ipairs({'Left', 'Right'}) do
            local part = vehicle:getPartById('Headlight' .. suffix .. side)
            if not (part and part:getInventoryItem() and part:getLight() and part:getLight():getActive()) then return false end
        end
        return true
    end

    local function capture(view)
        local script = vehicle:getScript()
        for _, side in ipairs({'Left', 'Right'}) do
            local id = 'Headlight' .. suffix .. side
            local x, y, z = PZSurvivorToolkit.VehicleLighting.lampOrigin(vehicle, id)
            local distance = x and lightsFixtureOriginError(id, x, z) or 'unmapped'
            controls.log('LAMP_ORIGIN script=' .. spec.script .. ' model=' .. script:getModel():getFile()
                .. ' face=' .. spec.face .. ' view=' .. view .. ' part=' .. id .. ' active=true error=' .. tostring(distance))
        end
        local shot = 'vehicle-lamps-' .. name .. '_' .. view .. '.png'
        getCore():TakeFullScreenshot(shot)
        controls.log('LAMP_VIEW script=' .. spec.script .. ' face=' .. spec.face .. ' view=' .. view
            .. ' facing=' .. tostring(lightsFixtureLampFaceTowardCamera(spec.face=='front'))
            .. ' popup=' .. lightsFixturePopupPose() .. ' id=' .. vehicle:getId() .. ' shot=' .. shot .. ' elapsedMs=' .. controls.elapsed()
            .. ' probe=' .. lightsFixtureProbe())
    end

    return function()
        local now = getTimestampMs()
        if stage == 'warm' and now-since >= 1700 then
            if vehicle:getHeadlightsOn() then ISVehicleMenu.onToggleHeadlights(getPlayer()) end
            stage = 'off'
            since = now
        elseif stage == 'off' then
            assert(now-since < 15000, 'vehicle headlights did not switch off')
            if vehicle:getHeadlightsOn() or now-since < 300 then return false end
            ISVehicleMenu.onToggleHeadlights(getPlayer())
            controls.inspect(true)
            if spec.face == 'rear' then lightsFixtureInput(1) end
            stage = 'lens'
            since = now
        elseif stage == 'lens' or stage == 'beam' then
            assert(now-since < 15000, 'lamp activation timeout ' .. name .. ' ' .. stage)
            if now-since < 2000 or not live() or not controls.inspectionReady(stage == 'lens') then return false end
            capture(stage)
            if stage == 'lens' then
                stage = 'dim'
            else
                stage = 'brake'
            end
            since = now
        elseif stage == 'dim' and now-since >= 300 then
            controls.inspect(false)
            stage = 'beam'
            since = now
        elseif stage == 'brake' and now-since >= 300 then
            lightsFixtureInput(3)
            stage = 'stop'
            since = now
        elseif stage == 'stop' then
            assert(now-since < 15000, 'vehicle did not stop after lamp capture')
            if math.abs(vehicle:getCurrentSpeedKmHour()) > 0.1 then return false end
            ISVehicleMenu.onToggleHeadlights(getPlayer())
            lightsFixtureInput(0)
            return true
        end
        return false
    end
end

return M
