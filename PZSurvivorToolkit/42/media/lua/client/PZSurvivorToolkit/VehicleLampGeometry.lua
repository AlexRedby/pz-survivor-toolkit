local lampOrigins = require "PZSurvivorToolkit/VehicleLampOrigins"
local Geometry = {}

-- Separate VVA lens meshes are qualified by their actual part model, not just
-- the chassis name. Changed/tuned parts keep their upstream origin.
local function matchingPart(vehicle, id, expected)
    local part = vehicle:getPartById(id)
    local scriptPart = part and part:getScriptPart()
    local model = scriptPart and scriptPart:getModelById("Default")
    if not model or model:getFile() ~= expected or model:getScale() ~= 1 then return end
    local parentAttachment, selfAttachment = model:getAttachmentNameParent(), model:getAttachmentNameSelf()
    if parentAttachment and parentAttachment ~= "" or selfAttachment and selfAttachment ~= "" then return end
    local rotate, offset = model:getRotate(), model:getOffset()
    if rotate:x() ~= 0 or rotate:y() ~= 0 or rotate:z() ~= 0
            or offset:x() ~= 0 or offset:y() ~= 0 or offset:z() ~= 0 then return end
    return part
end

function Geometry.popupProfile(vehicle)
    local model = vehicle:getScript():getModel()
    local origins = model and lampOrigins[model:getFile()]
    return origins and origins.popup and origins or nil
end

function Geometry.popupOpen(vehicle, id, origins)
    if not vehicle:getHeadlightsOn() then return false end
    local part = matchingPart(vehicle, id, origins.partModels[id])
    local host = matchingPart(vehicle, "LightsHost", origins.popup)
    local door = host and host:getDoor()
    return part and part:getInventoryItem() and part:getParent() == host
        and host:getInventoryItem() and door and door:isOpen() or false
end

-- Numeric centres of the actual lamp faces, extracted from the current FBX
-- and shader's separate left/right lamp mask zones. Loaded() already scales
-- the script extents and model offset; getWorldPos does not scale them again.
function Geometry.origin(vehicle, id, script)
    script = script or vehicle:getScript()
    local model = script:getModel()
    local origins = model and lampOrigins[model:getFile()]
    local anchor = origins and origins[id]
    if not anchor then return end -- unknown models retain their upstream light
    if origins.partModels and not matchingPart(vehicle, id, origins.partModels[id]) then return end
    if origins.popup and (id == "HeadlightLeft" or id == "HeadlightRight")
            and not Geometry.popupOpen(vehicle, id, origins) then return end
    local rotate = model:getRotate()
    if rotate:x() ~= 0 or rotate:y() ~= 0 or rotate:z() ~= 0 then return end
    local offset, scale, extents = script:getModelOffset(), script:getModelScale(), script:getExtents()
    if extents:x() <= 0 or extents:z() <= 0 then return end
    local x, y, z = offset:x()+anchor[1]*scale, offset:y()+anchor[2]*scale, offset:z()+anchor[3]*scale
    -- createSpotLight takes fractions of HALF the loaded chassis dimensions.
    return x, y, z, x*2/extents:x(), z*2/extents:z()
end

return Geometry
