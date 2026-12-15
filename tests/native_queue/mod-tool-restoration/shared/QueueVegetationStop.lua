local J = require 'QueueHealthEvents'
local Common = require 'QueueMedicalMusicRestoration'
local Placement = require 'QueueEnergyPlacement'
local F = {}
local observed

function F.tree(case)
    return case == 'cut-tree-stop' or case == 'cut-tree-return'
end

function F.square(ids)
    return getCell():getGridSquare(ids.x,ids.y,ids.z)
end

function F.target(ids)
    local sq = F.square(ids)
    if not sq then return end
    local items = sq:getObjects()
    for i=0,items:size()-1 do
        local obj = items:get(i)
        if obj:getModData().QueueCutStopOwner == ids.toolId then return obj end
    end
end

local function held(item)
    return item and item:getID() or false
end

function F.snapshot(s)
    local player,ids=s.player,s.ids
    local root=player:getInventory()
    local bag=root:getItemWithID(ids.bagId)
    local tool=root:getItemById(ids.toolId)
    local tail=root:getItemWithID(ids.tailId)
    local sq=F.square(ids)
    if not bag or not tool or not tail or not sq then return end
    local beforeHarvest=not F.tree(ids.case)
    local floorCount=0
    for x=ids.x-(beforeHarvest and 1 or 0),ids.x+(beforeHarvest and 1 or 0) do
        for y=ids.y-(beforeHarvest and 1 or 0),ids.y+(beforeHarvest and 1 or 0) do
            local at=getCell():getGridSquare(x,y,ids.z)
            if not at then return end
            floorCount=floorCount+at:getWorldObjects():size()
        end
    end
    return {case=ids.case,toolId=tool:getID(),kind=tool:getFullType(),targetPresent=F.target(ids)~=nil,
        grass=beforeHarvest and sq:checkHaveGrass() or false,tufts=root:getItemCountRecurse('Base.GrassTuft'),
        floorCount=floorCount,toolLocation=tool:getContainer()==root and 'root'
            or tool:getContainer()==bag:getItemContainer() and 'bag' or 'other',
        primary=held(player:getPrimaryHandItem()),secondary=held(player:getSecondaryHandItem()),
        bagWorn=player:getWornItems():contains(bag),water=tail:getFluidContainer():getAmount()}
end

-- The native event follows WeaponHit in the same authority invocation.
-- In Host the client only gets the hit presentation, not partial tree health.
Events.OnWeaponHitTree.Add(function(player, axe)
    local s=observed
    if isClient() or not s or player~=s.player or not axe or axe:getID()~=s.ids.toolId then return end
    if s.paid then
        if s.ids.case=='cut-tree-return' and s.tree:getObjectIndex()==-1
                and not F.square(s.ids):getTree() and not F.target(s.ids) then
            s.felled=true
            print('[MOD_TOOL_RESTORATION] CUT_FELLED '..J.encode(s.paid))
        end
        return
    end
    local tree=F.target(s.ids)
    local health=tree and tree:getHealth()
    if not health or health<=0 or health>=s.ids.initialHealth then return end
    s.paid={case=s.ids.case,toolId=s.ids.toolId,health=health}
    print('[MOD_TOOL_RESTORATION] CUT_PAID '..J.encode(s.paid))
    if isServer() then sendServerCommand(player,'VegetationStopTest','Paid',s.paid) end
end)

function F.prepare(player,case,location)
    assert(not isClient() and Placement.atCentered(player,location),'vegetation placement differs')
    local root=player:getInventory()
    local bag=assert(root:AddItem('Base.Bag_Military'))
    bag:getItemContainer():setExplored(true)
    player:setWornItem(bag:canBeEquipped(),bag)
    local treeCase=F.tree(case)
    local tool=assert(bag:getItemContainer():AddItem(treeCase and 'Base.HandAxe' or 'Base.Scythe'))
    local main=assert(root:AddItem('Base.Pen'))
    local other=assert(root:AddItem('Base.Pencil'))
    player:setPrimaryHandItem(main)
    player:setSecondaryHandItem(other)
    local tail=assert(root:AddItem('Base.WaterBottle'))
    tail:getFluidContainer():Empty()
    tail:getFluidContainer():addFluid(Fluid.Water,1)
    local sq=assert(getCell():getGridSquare(location.x+(treeCase and 1 or 0),location.y,location.z))
    assert(sq:getObjects():size()==1 and sq:getWorldObjects():isEmpty(),'occupied vegetation fixture')
    local obj=treeCase and IsoTree.new(sq,'e_americanholly_1_3')
        or IsoObject.new(getCell(),sq,assert(getSprite('e_newgrass_1_0')))
    assert(obj)
    local health
    if treeCase then
        health=obj:getMaxHealth()
        assert(health>tool:getTreeDamage()*2,'tree can fall before the partial-hit observation')
        obj:setHealth(health)
    end
    obj:getModData().QueueCutStopOwner=tool:getID()
    sq:AddTileObject(obj)
    sq:RecalcProperties()
    sq:RecalcAllWithNeighbours(true)
    if not treeCase then assert(sq:checkHaveGrass(),'stock grass fixture did not seed') end
    local ids={case=case,bagId=bag:getID(),toolId=tool:getID(),tailId=tail:getID(),oldPrimaryId=main:getID(),
        oldSecondaryId=other:getID(),x=sq:getX(),y=sq:getY(),z=sq:getZ(),initialHealth=health or false}
    if isServer() then
        for _,item in ipairs({bag,tail,main,other}) do sendAddItemToContainer(root,item) end
        sendClothing(player,bag:canBeEquipped(),bag)
        sendEquip(player)
        obj:transmitCompleteItemToClients()
        obj:transmitModData()
    end
    local s={player=player,ids=ids}
    ids.baseline=assert(F.snapshot(s))
    if treeCase then s.tree=obj; observed=s end
    return s
end

function F.resolve(player,ids)
    local s={player=player,ids=ids}
    if Common.same(F.snapshot(s),ids.baseline) then
        if not isClient() and observed and observed.ids==ids then return observed end
        return s
    end
end

function F.paid(s)
    return s.paid
end

function F.verify(s)
    local row=F.snapshot(s)
    if not row or math.abs(row.water)>.0001 then return end
    if s.ids.case=='cut-tree-return' then
        if row.targetPresent or F.square(s.ids):getTree() then return end
        if not isClient() then
            assert(s.felled,'tree vanished without a terminal hit from the borrowed axe')
            observed=nil
        end
    elseif F.tree(s.ids.case) and not isClient() then
        local tree=assert(F.target(s.ids),'paid tree was removed after stop')
        assert(s.paid and tree:getHealth()==s.paid.health,'tree damage rolled back or advanced after stop')
        if not s.verified then print('[MOD_TOOL_RESTORATION] CUT_RETAINED '..J.encode(s.paid)) end
        observed=nil
    end
    row.authority=not isClient()
    s.verified=true
    return row
end

function F.dispose(s)
    assert(s.verified,'unverified vegetation fixture cleanup')
    local player,ids=s.player,s.ids
    local obj=F.target(ids)
    if obj then obj:getSquare():transmitRemoveItemFromSquare(obj) end
    player:setPrimaryHandItem(nil); player:setSecondaryHandItem(nil)
    local root=player:getInventory()
    for _,id in ipairs({ids.toolId,ids.tailId,ids.oldPrimaryId,ids.oldSecondaryId,ids.bagId}) do
        local item=assert(root:getItemById(id))
        if id==ids.bagId then
            player:removeWornItem(item,false)
            if isServer() then sendClothing(player,item:canBeEquipped(),nil) end
        end
        local source=item:getContainer()
        source:Remove(item)
        if isServer() then sendRemoveItemFromContainer(source,item) end
    end
    if isServer() then sendEquip(player) end
end

return F
