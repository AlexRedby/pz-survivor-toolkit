local Placement=require 'QueueEnergyPlacement'
local Loadout={}
function Loadout.prepare(p,case,at,proof,toolType,primaryType,prepareTool)
    assert(not isClient() and Placement.atCentered(p,at),'restoration fixture placement differs')
    local root=p:getInventory()
    local bag=assert(root:AddItem('Base.Bag_Military'))
    assert(not p:getWornItem(bag:canBeEquipped()) and not p:getPrimaryHandItem() and not p:getSecondaryHandItem(),'restoration fixture needs free slots')
    bag:getItemContainer():setExplored(true)
    local tool=toolType and assert(bag:getItemContainer():AddItem(toolType))
    if prepareTool then prepareTool(tool) end
    local primary=assert(root:AddItem(primaryType))
    local secondary=assert(root:AddItem('Base.Pencil'))
    local tail=assert(root:AddItem('Base.WaterBottle'))
    local fluid=tail:getFluidContainer(); fluid:Empty(); fluid:addFluid(Fluid.Water,1)
    p:setWornItem(bag:canBeEquipped(),bag); p:setPrimaryHandItem(primary); p:setSecondaryHandItem(secondary)
    if isServer() then
        for _,item in ipairs({bag,primary,secondary,tail}) do sendAddItemToContainer(root,item) end
        sendClothing(p,bag:canBeEquipped(),bag); sendEquip(p)
    end
    local ids={case=case,host=isServer(),placement=at,placementProof=proof,bagId=bag:getID(),primaryId=primary:getID(),
        secondaryId=secondary:getID(),toolId=tool and tool:getID() or false,tailId=tail:getID()}
    return ids
end
function Loadout.dispose(p,ids)
    local root=p:getInventory()
    p:setPrimaryHandItem(nil); p:setSecondaryHandItem(nil)
    local bag=assert(root:getItemById(ids.bagId))
    p:removeWornItem(bag,false)
    if isServer() then sendClothing(p,bag:canBeEquipped(),nil); sendEquip(p) end
    local owned={ids.primaryId,ids.secondaryId,ids.tailId,ids.bagId}
    local tool=ids.toolId and root:getItemById(ids.toolId)
    if tool and tool:getContainer()==root then owned[#owned+1]=ids.toolId end
    for _,id in ipairs(owned) do
        local item=assert(root:getItemById(id))
        root:Remove(item)
        if isServer() then sendRemoveItemFromContainer(root,item) end
    end
end
return Loadout
