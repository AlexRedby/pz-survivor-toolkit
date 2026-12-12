-- Animal producers select one input before queuing work. WorldScrap owns
-- the loan and each native body still proves its own paid result.
local Preparation={}

function Preparation.reference(item)
    return {item=item,id=item:getID(),kind=item:getFullType()}
end

-- A Host client can receive a new object for the same inventory item.
local function matches(item,saved)
    return item and saved and item:getID()==saved.id and item:getFullType()==saved.kind
        and (isClient() or item==saved.item)
end
Preparation.matches=matches

local function inRoot(inventory,saved)
    local item=saved and inventory:getItemById(saved.id)
    if matches(item,saved) and item:getContainer()==inventory then return item end
end
Preparation.inRoot=inRoot

function Preparation.root(target)
    return inRoot(target.inventory,target.input)
end

local function oneHand(action)
    return not action.twoHands
end

function Preparation.classify(action,target,grip)
    local kind=action.Type
    if kind=='ISWalkToTimedAction' or kind=='ISWalkToTimedActionF'
        or kind=='ISPathFindAction' or kind=='ISQueueActionsAction' then return 'ignore' end
    if kind~='ISInventoryTransferAction' and kind~='ISEquipWeaponAction' then return end
    if not matches(action.item,target.input) then return end
    if kind=='ISInventoryTransferAction' then
        local policy=PZSurvivorToolkit.ActionQueuePolicy
        if action.destContainer~=target.inventory or not policy.isOrdinaryTransfer(action)
            or not policy.isCarriedContainer(action.srcContainer,target.actor) then return end
    else
        local validGrip=grip or oneHand
        if action.primary~=true or not validGrip(action,target)
            or action.fromHotbar or action.alwaysTurnOn then return end
    end
    return 'gear'
end

return Preparation
