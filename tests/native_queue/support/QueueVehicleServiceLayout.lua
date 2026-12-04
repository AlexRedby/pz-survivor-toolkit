-- Create one parked car and place each case near its selected service area.
local Layout = {}

local function findSquare(x, y, minRadius, maxRadius, accepts)
    for radius = minRadius, maxRadius do
        for dx = -radius, radius do
            for dy = -radius, radius do
                if math.abs(dx) == radius or math.abs(dy) == radius then
                    local square = getCell():getGridSquare(x + dx, y + dy, 0)
                    if square and accepts(square) then return square end
                end
            end
        end
    end
end

local function hasParkingSpace(center)
    for dx = -3, 3 do
        for dy = -4, 4 do
            local square = getCell():getGridSquare(center:getX() + dx, center:getY() + dy, 0)
            if not square or not square:isOutside() or not square:isFree(false) or square:getVehicleContainer() then
                return false
            end
        end
    end
    return true
end

local function spawn(player, script, wreck)
    local accepts = hasParkingSpace
    if wreck then
        accepts = function(square) return hasParkingSpace(square) and square:getWorldObjects():isEmpty() end
    end
    local square = findSquare(math.floor(player:getX()), math.floor(player:getY()), 4, 22, accepts)
    if not square then return end
    local vehicle = assert(addVehicleDebug(script or 'Base.CarNormal', IsoDirections.N, nil, square))
    assert(vehicle:getSquare(), 'native vehicle spawn rejected')
    vehicle:setAngles(0, 182, 0)
    vehicle:setAngles(0, 180, 0)
    if not wreck then
        vehicle:repair()
        vehicle:setAlarmed(false)
        vehicle:shutOff()
    end
    return vehicle
end

local function canStand(square)
    return square:getFloor() and square:isFree(false) and not square:isVehicleIntersecting()
end

function Layout.forPart(state, player, case, partId)
    if not state.vehicle then
        -- A Host client can request layout before the server has streamed its
        -- parking area. Callers already poll until their setup deadline.
        local now = getTimestampMs()
        if not player:getCurrentSquare() or (state.nextParkingCheck and now < state.nextParkingCheck) then return end
        state.nextParkingCheck = now + 1000
        state.vehicle = spawn(player)
        if not state.vehicle then return end
        state.spawned = now
    end
    local vehicle = state.vehicle
    if getTimestampMs() - state.spawned < 750 or isServer() and vehicle:getId() < 0 then return end
    local part = assert(vehicle:getPartById(partId))
    local area = assert(vehicle:getAreaCenter(part:getArea()))
    local square = findSquare(math.floor(area:getX()), math.floor(area:getY()), 2, 4, canStand)
    assert(square, 'no free approach square for ' .. partId)
    return {
        case = case, vehicleId = vehicle:getId(), script = vehicle:getScriptName(),
        placement = {x=square:getX(), y=square:getY(), z=0},
        inlet = {x=area:getX(), y=area:getY(), z=0},
    }
end

-- Burnt scripts have no service parts. Start in the stock walkAdj's
-- standing range, with a direct route to the selected square.
function Layout.forWreck(state, player, case)
    if not state.vehicle then
        local now = getTimestampMs()
        if not player:getCurrentSquare() or (state.nextParkingCheck and now < state.nextParkingCheck) then return end
        state.nextParkingCheck = now + 1000
        state.vehicle = spawn(player, 'Base.CarNormalBurnt', true)
        if not state.vehicle then return end
        state.spawned = now
    end
    local vehicle = state.vehicle
    if getTimestampMs() - state.spawned < 750 or isServer() and vehicle:getId() < 0 then return end
    local target = assert(vehicle:getSquare())
    local square = assert(AdjacentFreeTileFinder.Find(target, player), 'no native approach for wreck')
    return {
        case=case, vehicleId=vehicle:getId(), script=vehicle:getScriptName(),
        target={x=target:getX(), y=target:getY(), z=target:getZ()},
        placement={x=square:getX(), y=square:getY(), z=square:getZ()},
    }
end

return Layout
