require 'TimedActions/ISDropWorldItemAction'

-- Keep native Drop timing, animation, sounds and network action ownership.
-- The stock commit resets two rotations and makes every dropped item persistent.
local Placement = ISDropWorldItemAction:derive('PZSurvivorToolkitReturnFloorBook')
PZSurvivorToolkitReturnFloorBook = Placement

local function within(value, low, high)
    return type(value) == 'number' and value >= low and value <= high
end

function Placement:accepts(item)
    return instanceof(item, 'Literature')
end

function Placement:isValid()
    local actor, item, square = self.character, self.item, self.sq
    if not actor or actor:isDead() or not square or not item or not self:accepts(item)
        or not within(self.xoffset, 0, 1) or not within(self.yoffset, 0, 1) or not within(self.zoffset, 0, 1)
        or not within(self.rotationX, -360, 360) or not within(self.rotationY, -360, 360)
        or not within(self.rotation, -360, 360) or type(self.extended) ~= 'boolean'
        or type(self.persistent) ~= 'boolean' then return false end
    local root = actor:getInventory()
    local held = root:getItemById(item:getID())
    local here = actor:getCurrentSquare()
    if not held or held:getFullType() ~= item:getFullType() or held:getContainer() ~= root or held:getWorldItem()
        or held:isFavorite() or actor:isEquipped(held) or not here or here:getZ() ~= square:getZ()
        or math.abs(here:getX() - square:getX()) > 1 or math.abs(here:getY() - square:getY()) > 1
        or getCell():getGridSquare(square:getX(), square:getY(), square:getZ()) ~= square
        or not square:TreatAsSolidFloor() or square:isSolid() or square:isSolidTrans() then return false end
    -- The native floor-transfer helper lives on clients. Recheck its geometry
    -- on the authority as well, including windows and disconnected staircases.
    if here ~= square and (here:isBlockedTo(square) or here:isWindowTo(square)
        or here:HasStairs() ~= square:HasStairs()
        or here:HasStairs() and not here:isSameStaircase(square:getX(), square:getY(), square:getZ())) then return false end
    self.item = held
    return ISDropWorldItemAction.isValid(self)
end

function Placement:complete()
    if not self:isValid() then return false end
    local item, root = self.item, self.character:getInventory()
    local placed = self.sq:AddWorldInventoryItem(item, self.xoffset, self.yoffset, self.zoffset, false)
    local world = placed and placed:getWorldItem()
    if not world then return false end
    -- Zero offsets may be randomized by the world-object constructor.
    world:setOffX(self.xoffset)
    world:setOffY(self.yoffset)
    world:setOffZ(self.zoffset)
    placed:setWorldXRotation(self.rotationX)
    placed:setWorldYRotation(self.rotationY)
    placed:setWorldZRotation(self.rotation)
    world:setExtendedPlacement(self.extended)
    world:setIgnoreRemoveSandbox(self.persistent)
    root:Remove(item)
    sendRemoveItemFromContainer(root, item)
    world:transmitCompleteItemToClients()
    return true
end

function Placement:new(character, item, sq, xoffset, yoffset, zoffset, rotation, rotationX, rotationY, extended, persistent)
    local action = ISDropWorldItemAction.new(self, character, item, sq, xoffset, yoffset, zoffset, rotation, false)
    action.isPlaceItem = true
    action.rotationX, action.rotationY = rotationX, rotationY
    action.extended, action.persistent = extended, persistent
    return action
end

return Placement
