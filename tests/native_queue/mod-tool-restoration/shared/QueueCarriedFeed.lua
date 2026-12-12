-- Use the game's pickup so Host registers the embedded animal before feeding.
local Animals=require 'QueueAnimalRestoration'
local F={}

function F.holder(player,ids)
    local holder=player:getPrimaryHandItem()
    if not holder or holder~=player:getSecondaryHandItem() or not instanceof(holder,'AnimalInventoryItem')
        or holder:getContainer()~=player:getInventory() then return end
    local animal=holder:getAnimal()
    if animal and animal:getAnimalID()==ids.targetId and not animal:isDead()
        and not animal:isExistInTheWorld() and not animal:getVehicle() then return holder,animal end
end

function F.snapshot(state)
    local p,ids=state.player,state.ids
    local holder,animal=F.holder(p,ids)
    local food=p:getInventory():getItemById(ids.toolId)
    return {case=ids.case,carrier=holder and holder:getID() or false,
        animal=animal and animal:getAnimalID() or false,
        fed=animal and animal:getStats():get(CharacterStat.HUNGER)<.99 or false,
        tool=food and food:getID() or false,food=food and food:getHungerChange() or false}
end

function F.prepare(p,case,at,proof)
    assert(not p:getPrimaryHandItem() and not p:getSecondaryHandItem())
    local food=assert(p:getInventory():AddItem('Base.Carrots'))
    if isServer() then sendAddItemToContainer(p:getInventory(),food) end
    local ids={case=case,host=isServer(),placement=at,placementProof=proof,toolId=food:getID()}
    Animals.seedTarget(p,ids)
    local state={player=p,ids=ids}
    ids.baseline=F.snapshot(state)
    return state
end

function F.resolve(p,ids)
    local animal=Animals.target(ids)
    if animal and animal:isExistInTheWorld() and animal:getSquare() and animal:getAttachmentWorldPos('head')
        and p:getInventory():getItemById(ids.toolId) then
        return {player=p,ids=ids}
    end
end

function F.verify(state)
    local row=F.snapshot(state)
    row.authority=not isClient()
    return row
end
return F
