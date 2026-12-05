local BookPlacement = require 'PZSurvivorToolkit/FloorBookPlacement'

-- Use the same native drop and authority-side pose validation for ordinary
-- repair targets. Items with custom drop effects keep their native behavior.
local Placement = BookPlacement:derive('PZSurvivorToolkitReturnFloorRepair')
PZSurvivorToolkitReturnFloorRepair = Placement

function Placement:accepts(item)
    local class = getClassSimpleName(item)
    return class == 'HandWeapon' or class == 'ComboItem'
end

return Placement
