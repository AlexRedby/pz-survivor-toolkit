local Common = require 'QueueRestorationInventory'
local Placement = require 'QueueEnergyPlacement'
local State = require 'WPANC_LoadedArrowState'
local Material = require 'WPANC_ArrowMaterial'
local F = {}

local function held(item)
    return item and item:getID() or false
end

function F.snapshot(s)
    local player, ids = s.player, s.ids
    local root = player:getInventory()
    local bag, quiver = root:getItemWithID(ids.bagId), root:getItemWithID(ids.quiverId)
    local bow = root:getItemById(ids.bowId)
    local spare, water = root:getItemWithID(ids.spareId), root:getItemWithID(ids.tailId)
    if not bag or not quiver or not bow or not spare or not water then return end
    local arrows, quiverInventory = {}, quiver:getItemContainer()
    local items = quiverInventory:getItems()
    for i=0,items:size()-1 do
        local arrow = items:get(i)
        arrows[#arrows+1] = {id=arrow:getID(),kind=arrow:getFullType(),condition=arrow:getCondition()}
    end
    local data = State.data(bow)
    return {case=ids.case,bowId=bow:getID(),bowLocation=bow:getContainer()==root and 'root'
        or bow:getContainer()==bag:getItemContainer() and 'bag' or 'other',
        ammo=bow:getCurrentAmmoCount(),loadedMaterial=data[State.MaterialKey] or '',
        loadedCondition=data[State.ConditionKey] or 0,serial=data[State.SerialKey] or 0,
        originalPresent=root:getItemById(ids.arrowId)~=nil,arrows=arrows,spareId=spare:getID(),
        spareCondition=spare:getCondition(),hands={primary=held(player:getPrimaryHandItem()),
        secondary=held(player:getSecondaryHandItem())},bagWorn=player:getWornItems():contains(bag),
        quiverWorn=player:getWornItem(ItemBodyLocation.AMMO_STRAP)==quiver,
        water=water:getFluidContainer():getAmount()}
end

function F.prepare(player, case, location)
    assert(not isClient() and Placement.atCentered(player,location),'archery placement differs')
    local root = player:getInventory()
    local bag = assert(root:AddItem('Base.Bag_Military'))
    local quiver = assert(root:AddItem('Base.Primitive_Quiver'))
    local bow = assert(bag:getItemContainer():AddItem('Base.Primitive_Bow'))
    local arrow = assert(quiver:getItemContainer():AddItem(Material.IronArrowFullType))
    local spare = assert(root:AddItem(Material.IronArrowFullType))
    local choice = assert(root:AddItem('Base.Torch'))
    local tail = assert(root:AddItem('Base.WaterBottle'))
    bow:setCurrentAmmoCount(0)
    arrow:setCondition(3,false)
    spare:setCondition(5,false)
    tail:getFluidContainer():Empty()
    tail:getFluidContainer():addFluid(Fluid.Water,1)
    player:setWornItem(bag:canBeEquipped(),bag)
    player:setWornItem(ItemBodyLocation.AMMO_STRAP,quiver)
    for _,item in ipairs({bag,quiver}) do item:getItemContainer():setExplored(true) end
    if isServer() then
        for _,item in ipairs({bag,quiver,spare,choice,tail}) do sendAddItemToContainer(root,item) end
        sendClothing(player,bag:canBeEquipped(),bag)
        sendClothing(player,ItemBodyLocation.AMMO_STRAP,quiver)
    end
    local ids = {case=case,host=isServer(),bagId=bag:getID(),quiverId=quiver:getID(),bowId=bow:getID(),
        material=Material.IRON,arrowId=arrow:getID(),spareId=spare:getID(),
        choiceId=choice:getID(),tailId=tail:getID()}
    local state={player=player,ids=ids}
    ids.baseline=assert(F.snapshot(state))
    return state
end

function F.resolve(player,ids)
    assert(ids.host==isClient(),'archery seed authority differs from the client mode')
    local s={player=player,ids=ids}
    if Common.same(F.snapshot(s),ids.baseline) and Common.find(player,ids.choiceId) then return s end
end

function F.verify(s)
    local row=F.snapshot(s)
    if not row or math.abs(row.water)>.0001 then return end
    row.authority=not isClient()
    s.verified=true
    return row
end

function F.dispose(s)
    assert(s.verified,'unverified archery fixture cleanup')
    local player, ids=s.player,s.ids
    local root=player:getInventory()
    player:setPrimaryHandItem(nil)
    player:setSecondaryHandItem(nil)
    for _,id in ipairs({ids.bowId,ids.spareId,ids.choiceId,ids.tailId,ids.bagId,ids.quiverId}) do
        local item=assert(root:getItemById(id))
        if id==ids.bagId or id==ids.quiverId then
            local location=id==ids.quiverId and ItemBodyLocation.AMMO_STRAP or item:canBeEquipped()
            player:removeWornItem(item,false)
            if isServer() then sendClothing(player,location,nil) end
        end
        local container=item:getContainer()
        container:Remove(item)
        if isServer() then sendRemoveItemFromContainer(container,item) end
    end
    if isServer() then sendEquip(player) end
end

return F
