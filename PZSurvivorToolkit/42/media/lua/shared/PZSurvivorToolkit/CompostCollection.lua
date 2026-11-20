require 'TimedActions/ISGetCompost'

-- Native complete creates the replacement as a local variable, then equips it.
-- Only this paid action can identify its result. Equal type/count or timing cannot.
local Collect = ISGetCompost:derive('PZSurvivorToolkitCollectCompost')
PZSurvivorToolkitCollectCompost = Collect
local Proof = require 'PZSurvivorToolkit/SourceProof'
local original = ISGetCompost.complete
local verified
local function native()
    if verified == nil then
        verified = Proof.closure(original, 'ISGetCompost.lua')
            and Proof.matches('media/lua/shared/TimedActions/ISGetCompost.lua', 2807268938, nil, true)
    end
    return verified and ISGetCompost.complete == original
end

function Collect.supported()
    return native()
end

local function canCollect(actor, compost)
    if not actor or actor:isDead() or not instanceof(compost, 'IsoCompost') or compost:getObjectIndex() < 0 then return false end
    local here, target = actor:getCurrentSquare(), compost:getSquare()
    return here and target and here:getZ() == target:getZ()
        and math.abs(here:getX() - target:getX()) <= 1 and math.abs(here:getY() - target:getY()) <= 1
        and (here == target or here:canReachTo(target))
end

function Collect:complete()
    local actor, input = self.character, self.item
    if not canCollect(actor, self.compost) then return false end
    local root = actor:getInventory()
    if not native() or not input or input:getFullType() ~= 'Base.EmptySandbag'
        or root:getItemById(input:getID()) ~= input or not self:isValid() then return false end
    local inputID = input:getID()
    local ok = original(self)
    if ok then
        local output = actor:getPrimaryHandItem()
        if output and output:getFullType() == 'Base.CompostBag' and output:getID() ~= inputID
            and root:getItemById(output:getID()) == output and not root:getItemById(inputID) then
            local result = {input=inputID, output=output:getID()}
            if isServer() then
                result.actor = actor:getOnlineID()
                sendServerCommand(actor, 'PZSurvivorToolkitCompost', 'Collected', result)
            elseif Collect.onCollected then
                Collect.onCollected(actor, result)
            end
        end
    end
    return ok
end

function Collect:new(character, compost, item)
    return ISGetCompost.new(self, character, compost, item)
end

return Collect
