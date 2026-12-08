local Geometry = require "PZSurvivorToolkit/VehicleLampGeometry"

local frontParts = {"HeadlightLeft", "HeadlightRight"}
local reverseProfiles = {{8, .2}, {12, .3}}

local function create(options)
    local beams = {}
    local shape = options:addTickBox("VehicleBeamShape", getText("UI_PZST_VehicleBeamShape"), true,
        getText("UI_PZST_VehicleBeamShapeTip"))
    local reverse, reverseMod, originalReverse
    if getActivatedMods():contains("ReverseDriveLights") then
        require "ReverseDriveLights/ReverseDriveLightsShared"
        reverseMod = ReverseDriveLights
        reverse = options:addComboBox("VehicleReverseLight", getText("UI_PZST_VehicleReverseLight"),
            getText("UI_PZST_VehicleReverseLightTip"))
        for i, key in ipairs({"Weak", "Normal", "Original"}) do
            reverse:addItem(getText("UI_PZST_VehicleLight" .. key), i == 2)
        end
        if reverseMod then
            originalReverse = {reverseMod.REVERSE_DISTANCE, reverseMod.REVERSE_INTENSITY}
        end
    end

    local frontMod, reverseHook
    local popupStates = {}

    function beams.configureReverse()
        if not reverseMod then return end
        local profile = reverseProfiles[reverse:getValue()] or originalReverse
        reverseMod.REVERSE_DISTANCE = profile[1]
        reverseMod.REVERSE_INTENSITY = profile[2]
    end

    -- Read current adapter state once for each spill update that has an eligible car.
    function beams.reverseVehicles()
        local client = reverseMod and reverseMod.Client
        local active = {}
        if client and type(client.players) == "table" then
            for _, state in pairs(client.players) do
                if state.vehicle then active[state.vehicle] = true end
            end
        end
        return active
    end

    local function installFront()
        local mod = NepHBO7
        if frontMod or not mod or type(mod.UpdateLights) ~= "function" or type(mod.getModData) ~= "function" then return end
        local original = mod.UpdateLights
        frontMod = mod
        mod.UpdateLights = function(vehicle)
            original(vehicle)
            if not vehicle or not shape:getValue() then return end
            -- Preserve upstream switching, power, range and lamp condition.
            local dot = mod.getModData(vehicle).highBeamsOn == true and .98 or .94
            for _, id in ipairs(frontParts) do
                local part = vehicle:getPartById(id)
                local light = part and part:getLight()
                local _, _, _, x, z = Geometry.origin(vehicle, id)
                if light and x then
                    part:createSpotLight(x, z, light:getDistanization(),
                        light:getIntensity(), dot, light:getFocusing())
                end
            end
        end
    end

    local function installReverse()
        local client = reverseMod and reverseMod.Client
        if reverseHook or not client or type(client.onPlayerUpdate) ~= "function" then return end
        local original = client.onPlayerUpdate
        reverseHook = function(player)
            original(player)
            if not shape:getValue() or not player or not player:isLocalPlayer() then return end
            local state = client.players and client.players[player:getPlayerNum()]
            if not state or not state.parts then return end
            for part in pairs(state.parts) do
                local light = part:getLight()
                if light and part:getInventoryItem() then
                    local _, _, _, x, z = Geometry.origin(state.vehicle, part:getId())
                    if x then
                        part:createSpotLight(x, z, light:getDistanization(),
                            light:getIntensity(), .75, light:getFocusing())
                    end
                end
            end
        end
        Events.OnPlayerUpdate.Remove(original)
        client.onPlayerUpdate = reverseHook
        Events.OnPlayerUpdate.Add(reverseHook)
    end

    function beams.refresh()
        installFront()
        installReverse()
        local cell = getCell()
        if not cell or not frontMod then return end
        local iterator = cell:getVehicles():iterator()
        while iterator:hasNext() do
            local vehicle = iterator:next()
            if not vehicle:isRemovedFromWorld() then frontMod.UpdateLights(vehicle) end
        end
    end

    -- VVA changes its popup door after the headlight toggle. Watch occupied
    -- vehicles for the open/closed endpoints even when spill is disabled.
    function beams.refreshPopups()
        if not frontMod then return end
        local seen = {}
        local shaped = shape:getValue()
        for i = 0, getNumActivePlayers() - 1 do
            local player = getSpecificPlayer(i)
            local vehicle = player and player:getVehicle()
            if vehicle and not seen[vehicle] then
                seen[vehicle] = true
                local profile = Geometry.popupProfile(vehicle)
                local previous = popupStates[vehicle]
                if profile or previous then
                    local left = shaped and profile and Geometry.popupOpen(vehicle, frontParts[1], profile) or false
                    local right = shaped and profile and Geometry.popupOpen(vehicle, frontParts[2], profile) or false
                    if not previous or previous.left ~= left or previous.right ~= right then
                        frontMod.UpdateLights(vehicle)
                        popupStates[vehicle] = {left=left, right=right}
                    end
                end
            end
        end
        for vehicle in pairs(popupStates) do if not seen[vehicle] then popupStates[vehicle] = nil end end
    end

    function beams.clear()
        popupStates = {}
    end

    return beams
end

return {create = create}
