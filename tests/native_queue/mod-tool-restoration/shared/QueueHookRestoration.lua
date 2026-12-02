-- Real engine hook, corpse and stock ButcheringUtil; no action doubles.
require 'Definitions/animal/AnimalPartsDefinitions'
require 'Definitions/animal/ButcheringUtil'
local Loadout=require 'QueueRestorationLoadout'
local Inventory=require 'QueueMedicalMusicRestoration'
local F={}
local products={['Base.CowLeather_Holstein_Full']=true,['Base.Cow_Head_Holstein']=true,
    ['Base.Steak']=true,['Base.Beef']=true,['Base.AnimalSinew']=true}

function F.blood(case) return case=='animal-hook-bleed' or case=='animal-hook-bleed-vessel' end
function F.stop(case) return case=='animal-hook-stop' end
function F.vessel(case) return case=='animal-hook-bleed-vessel' end
local function square(ids)
    local pos=ids.placement
    return getSquare(pos.x+1,pos.y,pos.z)
end
function F.hook(ids)
    local sq=square(ids)
    local objects=sq and sq:getObjects()
    if objects then for i=0,objects:size()-1 do
        local object=objects:get(i)
        if instanceof(object,'IsoButcherHook') and object:hasModData()
            and object:getModData().pzstHookFixture==ids.tailId then return object end
    end end
end
function F.target(ids)
    local hook=F.hook(ids)
    local animal=hook and hook:getAnimal()
    if animal and animal:getModData().pzstHookFixture==ids.tailId
        and animal:getAnimalID()==ids.targetId then return animal end
end
local function id(item) return item and item:getID() or false end
local function collected(p)
    local rows={}
    local items=p:getInventory():getItems()
    for i=0,items:size()-1 do
        local item=items:get(i)
        if products[item:getFullType()] then
            rows[#rows+1]={id=item:getID(),type=item:getFullType(),root=true,
                hunger=instanceof(item,'Food') and item:getHungerChange() or false,
                weight=item:getActualWeight()}
        end
    end
    table.sort(rows,function(a,b)return a.id<b.id end)
    return rows
end
function F.snapshot(state)
    local p,ids=state.player,state.ids
    local root=p:getInventory()
    local bag,tail=root:getItemById(ids.bagId),root:getItemById(ids.tailId)
    if not bag or not tail then return end
    local tool=root:getItemById(ids.toolId)
    local vessel=ids.vesselId and root:getItemById(ids.vesselId)
    local hook,animal=F.hook(ids),F.target(ids)
    local data=animal and animal:getModData()
    local fluid=vessel and vessel:getFluidContainer()
    local primaryFluid=fluid and fluid:getPrimaryFluid()
    return {case=ids.case,hook=hook~=nil,present=animal~=nil,
        target=animal and animal:getAnimalID() or false,
        carcass=animal and animal:getTypeAndBreed() or false,
        leather=data and data.leather==true or false,skinned=data and data.skinned==true or false,
        head=data and data.head==true or false,headless=data and data.headless==true or false,
        parts=data and data.parts==true or false,blood=data and data.BloodQty or false,
        removingBlood=hook and hook:isRemovingBlood() or false,
        primary=id(p:getPrimaryHandItem()),secondary=id(p:getSecondaryHandItem()),
        worn=p:getWornItems():contains(bag),tool=id(tool),type=tool and tool:getFullType() or false,
        condition=tool and tool:getCondition() or false,
        source=tool and (tool:getContainer()==root and 'root' or tool:getContainer()==bag:getItemContainer() and 'bag' or 'other') or false,
        vessel=id(vessel),vesselRoot=vessel and vessel:getContainer()==root or false,
        vesselAmount=fluid and fluid:getAmount() or false,
        vesselFluid=primaryFluid and primaryFluid:getFluidTypeString() or false,
        tailAmount=tail:getFluidContainer():getAmount(),products=collected(p)}
end
function F.prepare(p,case,at,proof)
    local ids=Loadout.prepare(p,case,at,proof,'Base.HuntingKnife','Base.Screwdriver')
    local sq=assert(square(ids))
    assert(sq:isFree(false) and p:getSquare():canReachTo(sq),'hook fixture square unavailable')
    local hook=IsoButcherHook.new(sq)
    sq:AddTileObject(hook)
    hook:getModData().pzstHookFixture=ids.tailId
    if isServer() then hook:transmitCompleteItemToClients();hook:transmitModData() end
    local breed=AnimalDefinitions.getDef('cow'):getBreedByName('holstein')
    local source=IsoAnimal.new(getCell(),sq:getX(),sq:getY(),sq:getZ(),'cow',breed)
    source:setCurrentSquare(sq);source:setMaxSizeDebug();source:setHealth(0)
    local corpse=IsoDeadBody.new(source,false)
    assert(corpse:getStaticMovingObjectIndex()>=0 and corpse:getCarcassName()=='cowholstein',
        'engine failed to create native Holstein corpse')
    ButcheringUtil.onAddedCorpseOnHook(hook,corpse,p)
    local animal=assert(hook:getAnimal(),'native hook corpse admission failed')
    local data=animal:getModData()
    data.pzstHookFixture=ids.tailId
    -- Keep all other anatomy intact so each producer is independently testable.
    -- The known blood quantity bounds the real, autonomous bleed/gather probe.
    data.BloodQty=2
    animal:transmitModData()
    ids.targetId=animal:getAnimalID()
    ids.animalSize=animal:getAnimalSize()
    ids.butcheringLevel=p:getPerkLevel(Perks.Butchering)
    ids.meatRatio=data.meatRatio
    if F.vessel(case) then
        local vessel=assert(p:getInventory():AddItem('Base.Bucket'))
        vessel:getFluidContainer():Empty()
        ids.vesselId=vessel:getID()
        if isServer() then sendAddItemToContainer(p:getInventory(),vessel) end
    end
    if isServer() then hook:sync() end
    local state={player=p,ids=ids}
    ids.baseline=assert(F.snapshot(state))
    assert(ids.baseline.present and ids.baseline.leather and ids.baseline.head and ids.baseline.parts
        and ids.baseline.source=='bag','native hook or selected bag knife seed differs')
    if isServer() and F.vessel(case) then
        state.pollBloodDrain=F.pollBloodDrain
        state.bloodObserver={hook=hook,animal=animal,vessel=p:getInventory():getItemById(ids.vesselId),lastRemoving=false}
    end
    return state
end
function F.resolve(p,ids)
    local state={player=p,ids=ids}
    if Inventory.same(F.snapshot(state),ids.baseline) then return state end
end
-- Host observation only: the native gather may finish before the hook drains
-- its remaining blood. Never transfer fluid, advance the hook or change yield.
function F.pollBloodDrain(state)
    local observer,flow=state.bloodObserver,state.bloodDrain
    if not observer or flow and flow.settled then return end
    local hook,animal,vessel=observer.hook,observer.animal,observer.vessel
    local removing=hook:isRemovingBlood()
    if not removing and not flow then return end
    assert(hook:getAnimal()==animal and animal:getAnimalID()==state.ids.targetId
        and vessel:getID()==state.ids.vesselId and vessel:getContainer()==state.player:getInventory(),
        'native residual drain lost its exact hook, animal or root vessel')
    local blood=animal:getModData().BloodQty
    local fluid=vessel:getFluidContainer()
    local amount=fluid:getAmount()
    if not flow then
        if blood>0 then
            assert(not observer.lastRemoving and amount>0 and fluid:getPrimaryFluid():getFluidTypeString()=='AnimalBlood'
                and math.abs(blood+amount-state.ids.baseline.blood)<.0001,
                'native residual drain did not start with the exact balanced collection')
            state.bloodDrain={authority=true,targetId=state.ids.targetId,vesselId=state.ids.vesselId,
                fixtureId=state.ids.tailId,startObserved=true,startBlood=blood,startVessel=amount,
                steps={},lastBlood=blood,lastRemoving=true,progressObserved=false}
        end
        observer.lastRemoving=removing
        return
    end
    assert(amount==flow.startVessel,'native residual drain changed collected blood')
    if hook:getRemovingBloodProgress()>0 then flow.progressObserved=true end
    if blood~=flow.lastBlood then
        assert(flow.lastRemoving and blood==math.max(0,flow.lastBlood-.5),
            'residual blood debit differs from its native hook tick')
        flow.steps[#flow.steps+1]={before=flow.lastBlood,after=blood,
            vesselAmount=amount,removingBefore=flow.lastRemoving,removingAfter=removing}
        flow.lastBlood=blood
    end
    flow.lastRemoving=removing
    if blood==0 and not removing then
        flow.finalBlood=blood;flow.finalVessel=amount;flow.settled=true
    end
end
function F.verify(state)
    local row=F.snapshot(state)
    if not row then return end
    if F.blood(state.ids.case) and (type(row.blood)~='number' or row.blood>0 or row.removingBlood) then return end
    if state.bloodObserver then
        F.pollBloodDrain(state)
        if row.vesselAmount<state.ids.baseline.blood then
            if not state.bloodDrain or not state.bloodDrain.settled then return end
            row.bloodDrain=state.bloodDrain
        end
        state.bloodObserver,state.pollBloodDrain=nil,nil
    end
    row.authority=not isClient();state.final=row
    return row
end
function F.dispose(state)
    assert(state.final)
    local p,ids=state.player,state.ids
    local hook=F.hook(ids)
    if hook then
        hook:setLuaHook(nil)
        local animal=hook:getAnimal()
        hook:setAnimal(nil)
        if animal then animal:remove() end
        hook:getSquare():transmitRemoveItemFromSquare(hook)
    end
    if ids.vesselId then
        local item=assert(p:getInventory():getItemById(ids.vesselId))
        p:getInventory():Remove(item)
        if isServer() then sendRemoveItemFromContainer(p:getInventory(),item) end
    end
    local prior={}
    for _,product in ipairs(ids.baseline.products) do prior[product.id]=true end
    for _,product in ipairs(state.final.products) do
        if not prior[product.id] then
            local item=assert(p:getInventory():getItemById(product.id))
            assert(item:getContainer()==p:getInventory(),'owned hook yield moved before fixture disposal')
            p:getInventory():Remove(item)
            if isServer() then sendRemoveItemFromContainer(p:getInventory(),item) end
        end
    end
    Loadout.dispose(p,ids)
end
return F
