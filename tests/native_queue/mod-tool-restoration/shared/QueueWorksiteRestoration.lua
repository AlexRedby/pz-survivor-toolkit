local Placement=require 'QueueEnergyPlacement'
local Inventory=require 'QueueMedicalMusicRestoration'
local Build=require 'QueueWorksiteBuild'
local F={}
local tools={
    ['worksite-build']='Base.Hammer',
    ['worksite-plumbing']='Base.PipeWrench', ['worksite-barricade']='Base.Hammer', ['worksite-metal']='Base.BlowTorch', ['worksite-metal-control']='Base.BlowTorch',
    ['worksite-grave']='Base.Shovel', ['worksite-ore']='Base.PickAxe',
    ['worksite-demolition']='Base.Sledgehammer',
}

function F.metal(case)
    return case=='worksite-metal' or case=='worksite-metal-control'
end

local function square(ids, second)
    return getCell():getGridSquare(ids.placement.x+(second and 0 or 1),ids.placement.y+1,ids.placement.z)
end

function F.target(ids,second)
    if ids.case=='worksite-build' then return Build.target(ids) end
    local sq=square(ids,second)
    if not sq then return end
    for i=0,sq:getObjects():size()-1 do
        local obj=sq:getObjects():get(i)
        if obj:hasModData() and obj:getModData().pzstWorksite==ids.tailId then return obj end
    end
end

local function broadcast(obj)
    if isServer() then obj:transmitCompleteItemToClients(); obj:transmitModData() end
end

local function seedTarget(ids,p)
    local sq=square(ids)
    assert(sq:getObjects():size()==1 and sq:getWorldObjects():isEmpty(),'occupied worksite')
    if ids.case=='worksite-build' then Build.prepare(p,ids);return end
    local cell=getCell()
    if ids.case=='worksite-grave' then
        for i,sprite in ipairs({'location_community_cemetary_01_33','location_community_cemetary_01_32'}) do
            local at=square(ids,i==2)
            assert(at:getObjects():size()==1,'occupied grave half')
            local grave=IsoThumpable.new(cell,at,sprite,false,nil)
            grave:setName('EmptyGraves')
            local data=grave:getModData()
            data.spriteType='sprite'..i; data.corpses=0; data.filled=false; data.pzstWorksite=ids.tailId
            at:AddSpecialObject(grave)
            broadcast(grave)
        end
        return
    end
    local obj
    if ids.case=='worksite-barricade' or F.metal(ids.case) or ids.case=='worksite-demolition' then
        -- North edge faces the actor's side; the native barricade lives on the door's square.
        obj=IsoDoor.new(cell,sq,assert(getSprite('fixtures_doors_01_0')),true)
        sq:AddSpecialObject(obj)
    else
        local sprite=ids.case=='worksite-plumbing' and 'fixtures_sinks_01_0'
            or ids.case=='worksite-ore' and 'crafting_ore_0' or 'e_newgrass_1_0'
        obj=IsoObject.new(cell,sq,assert(getSprite(sprite)))
        if ids.case=='worksite-plumbing' then obj:setMovedThumpable(true);obj:getModData().canBeWaterPiped=true end
        sq:AddTileObject(obj)
    end
    obj:getModData().pzstWorksite=ids.tailId
    if ids.case=='worksite-barricade' or F.metal(ids.case) then
        local barricade=assert(IsoBarricade.AddBarricadeToObject(obj,p))
        if F.metal(ids.case) then barricade:addMetal(nil,nil) else barricade:addPlank(nil,nil) end
        local ordered={obj,barricade}
        table.sort(ordered,function(a,b)return a:getObjectIndex()<b:getObjectIndex()end)
        for _,value in ipairs(ordered) do broadcast(value) end
    else broadcast(obj) end
end

local function held(item) return item and item:getID() or false end

function F.snapshot(state)
    local p,ids=state.player,state.ids
    local root=p:getInventory()
    local bag=root:getItemById(ids.bagId)
    local tail=root:getItemById(ids.tailId)
    if not bag or not tail then return end
    local tool=ids.toolId and root:getItemById(ids.toolId)
    local obj=F.target(ids)
    local second=ids.case=='worksite-grave' and F.target(ids,true)
    local world={present=obj~=nil}
    local materials=false
    if ids.case=='worksite-build' then world,materials=Build.snapshot(state)
    elseif ids.case=='worksite-grave' then
        world.other=second~=nil and second~=false
        world.filled=obj and obj:getModData().filled==true or false
        world.otherFilled=second and second:getModData().filled==true or false
        world.sprite=obj and obj:getSprite():getName() or false
        world.otherSprite=second and second:getSprite():getName() or false
    elseif ids.case=='worksite-plumbing' then
        world.connected=obj and obj:getModData().canBeWaterPiped==false or false
        world.externalWater=obj and obj:getUsesExternalWaterSource() or false
        world.pipeable=obj and obj:getModData().canBeWaterPiped==true or false
    elseif ids.case=='worksite-barricade' or F.metal(ids.case) then
        local bar=obj and obj:getBarricadeForCharacter(p)
        world.planks=bar and bar:getNumPlanks() or 0
        world.metal=bar and bar:isMetal() or false
    end
    local products={}
    local output=ids.case=='worksite-barricade' and 'Base.Plank' or F.metal(ids.case) and 'Base.SheetMetal' or ids.case=='worksite-grass' and 'Base.GrassTuft'
    if output then
        local items=root:getItems()
        for i=0,items:size()-1 do
            local item=items:get(i)
            if item:getFullType()==output then products[#products+1]=item:getID() end
        end
        table.sort(products)
    end
    return {case=ids.case,world=world,materials=materials,products=products,worn=p:getWornItems():contains(bag),
        primary=held(p:getPrimaryHandItem()),secondary=held(p:getSecondaryHandItem()),
        tool=held(tool),source=tool and (tool:getContainer()==bag:getItemContainer() and 'bag' or tool:getContainer()==root and 'root' or 'other') or false,
        condition=tool and tool:getCondition() or false, uses=F.metal(ids.case) and tool and tool:getCurrentUses() or false, tailAmount=tail:getFluidContainer():getAmount()}
end

function F.prepare(p,case,at,proof)
    assert(not isClient() and Placement.atCentered(p,at),'worksite authority placement differs')
    local root=p:getInventory()
    local bag=assert(root:AddItem('Base.Bag_Military'))
    assert(not p:getWornItem(bag:canBeEquipped()) and not p:getPrimaryHandItem() and not p:getSecondaryHandItem(),'worksite needs free slots')
    bag:getItemContainer():setExplored(true)
    local tool=tools[case] and assert(bag:getItemContainer():AddItem(tools[case]))
    if F.metal(case) then tool:setUsedDelta(1) end
    local primary=assert(root:AddItem('Base.HuntingKnife'))
    local secondary=assert(root:AddItem('Base.Pencil'))
    local tail=assert(root:AddItem('Base.WaterBottle'))
    local fluid=tail:getFluidContainer(); fluid:Empty(); fluid:addFluid(Fluid.Water,1)
    p:setWornItem(bag:canBeEquipped(),bag); p:setPrimaryHandItem(primary); p:setSecondaryHandItem(secondary)
    if isServer() then
        for _,item in ipairs({bag,primary,secondary,tail}) do sendAddItemToContainer(root,item) end
        sendClothing(p,bag:canBeEquipped(),bag); sendEquip(p)
    end
    local ids={case=case,host=isServer(),placement=at,placementProof=proof,bagId=bag:getID(),primaryId=primary:getID(),
        secondaryId=secondary:getID(),toolId=held(tool),tailId=tail:getID()}
    seedTarget(ids,p)
    local state={player=p,ids=ids}
    ids.baseline=assert(F.snapshot(state))
    if case=='worksite-build' then Build.assertSeed(ids,ids.baseline) end
    return state
end

function F.resolve(p,ids)
    if ids.case=='worksite-build' then Build.skills(p,ids.tailId) end
    local state={player=p,ids=ids}
    if Inventory.same(F.snapshot(state),ids.baseline) then return state end
end

function F.verify(state)
    if state.ids.case=='worksite-build' then Build.restore(state.player) end
    local row=F.snapshot(state)
    if not row or row.tailAmount>.0001 then return end
    state.final=row
    row.authority=not isClient()
    return row
end

function F.dispose(state)
    local ids,p=state.ids,state.player
    assert(state.final)
    if ids.case=='worksite-build' then Build.dispose(state) end
    for _,second in ipairs({false,true}) do
        local obj=F.target(ids,second)
        if obj then obj:getSquare():transmitRemoveItemFromSquare(obj) end
    end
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
return F
