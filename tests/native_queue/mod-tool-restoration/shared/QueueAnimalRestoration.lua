local Loadout=require 'QueueRestorationLoadout'
local Inventory=require 'QueueMedicalMusicRestoration'
local F={}
local seededAnimals={}
local tools={
    ['animal-butcher']='Base.HuntingKnife',
    ['animal-shear']='Base.SheepShears',
    ['animal-shear-stress']='Base.SheepShears',
    ['animal-shear-stop']='Base.SheepShears',
    ['animal-feed']='Base.Carrots',
    ['animal-water']='Base.Bucket',
}
local function shearing(case) return tools[case]=='Base.SheepShears' end
function F.checkMovement(case)
    return shearing(case) or case=='animal-feed'
end

-- Build 42.22.2 has no Lua getter. Only the disposable fixture reads the
-- game's own debug line for BaseAnimalBehavior.blockMovement. Calibrate on
-- the seeded hold and its release so a changed format cannot pass as false.
function F.blocked(animal)
    local text=animal:getData():getDebugBehaviorString()
    return string.find(text,'Animal is currently blocked from moving.',1,true)~=nil
end

local meat={'Base.ChickenWhole','Base.ChickenFoot','Base.Chicken_Hen_Brown_Head'}
local function square(ids)
    local pos=ids.placement
    return getSquare(pos.x+1,pos.y,pos.z)
end

function F.target(ids)
    local sq=square(ids)
    if not sq then return end
    if ids.case=='animal-butcher' then
        local list=sq:getStaticMovingObjects()
        for i=0,list:size()-1 do
            local body=list:get(i)
            if instanceof(body,'IsoDeadBody') and body:getObjectIDAsLong()==ids.targetId then return body end
        end
    else
        local seeded=seededAnimals[ids.targetId]
        if seeded and seeded:getSquare() and not seeded:isDead() and seeded:getAnimalID()==ids.targetId then return seeded end
        local animal=isClient() and ids.online and ids.online>=0 and getAnimal(ids.online) or nil
        if animal and animal:getAnimalID()==ids.targetId then return animal end
        -- SP can lack an online ID. The animal is stationary during setup.
        for x=-2,2 do for y=-2,2 do
            local cell=getSquare(sq:getX()+x,sq:getY()+y,sq:getZ())
            local list=cell and cell:getAnimals()
            if list then for i=0,list:size()-1 do
                local a=list:get(i)
                if a:getAnimalID()==ids.targetId then return a end
            end end
        end end
    end
end

function F.seedTarget(p,ids)
    local sq=assert(square(ids))
    assert(sq:isFree(false) and p:getSquare():canReachTo(sq),'animal fixture square unavailable')
    if ids.case=='animal-butcher' then
        local body=require('QueueAnimalFixSetup').corpse(sq)
        if isServer() then sendCorpse(body) end
        ids.targetId=body:getObjectIDAsLong()
        return
    end
    local shear=shearing(ids.case)
    local kind,breed=shear and 'ewe' or 'cow',shear and 'suffolk' or 'holstein'
    if ids.case=='animal-feed-carried' or ids.case=='animal-feed-carried-repeat' then kind,breed='hen','rhodeisland' end
    local def=assert(AnimalDefinitions.getDef(kind):getBreedByName(breed))
    local a=assert(addAnimal(getCell(),sq:getX()+.5,sq:getY()+.5,sq:getZ(),kind,def))
    a:setWild(false); a:addToWorld(); a:stopAllMovementNow()
    a:setDebugAcceptance(p,90); a:getBehavior():setBlockMovement(true)
    if F.checkMovement(ids.case) then
        assert(F.blocked(a),'animal movement observation unavailable')
        a:getBehavior():setBlockMovement(false)
        assert(not F.blocked(a),'fixture hold did not clear')
        -- Keep the test animal still until placement completes. The SP
        -- producer clears this hold immediately before the menu call.
        a:getBehavior():setBlockMovement(true)
    end
    if shear then
        local interrupted=ids.case~='animal-shear'
        -- Native shearing debits wool only once the ewe reaches 200 days.
        a:getData():setAge(365)
        assert(a:getAge()>=200,'animal shearing fixture requires a mature ewe')
        a:getData():setWoolQuantity(interrupted and 5 or 2,true)
        a:changeStress(-100)
        assert(a:getStress()<40,'calm shearing control unavailable')
        if ids.case=='animal-shear-stress' then
            a:setDebugAcceptance(p,0)
            a:changeStress(100)
            assert(p:getPerkLevel(Perks.Husbandry)==0 and a:getAcceptanceLevel(p)==0 and a:getStress()>=100,
                'fixture cannot guarantee native shearing interruption')
        end
    end
    a:getStats():set(CharacterStat.THIRST,1)
    a:getStats():set(CharacterStat.HUNGER,ids.initialHunger or 1)
    ids.targetId=a:getAnimalID();ids.online=a:getOnlineID()
    seededAnimals[ids.targetId]=a
end

local function products(p,ids)
    local result={}
    if ids.case=='animal-butcher' then
        for _,kind in ipairs(meat) do
            local list=p:getInventory():getAllTypeRecurse(kind)
            for i=0,list:size()-1 do
                local item=list:get(i)
                result[#result+1]={id=item:getID(),type=kind,root=item:getContainer()==p:getInventory()}
            end
        end
    elseif shearing(ids.case) then
        local pos=ids.placement
        for dx=-3,3 do for dy=-3,3 do
            local sq=getSquare(pos.x+dx,pos.y+dy,pos.z)
            local items=sq and sq:getWorldObjects()
            if items then for i=0,items:size()-1 do
                local item=items:get(i):getItem()
                if item:getFullType()=='Base.WoolRaw' then result[#result+1]={id=item:getID(),type='Base.WoolRaw',root=false} end
            end end
        end end
    end
    table.sort(result,function(a,b)return a.id<b.id end)
    return result
end
local function id(item)return item and item:getID() or false end

function F.snapshot(state)
    local p,ids=state.player,state.ids
    local root=p:getInventory()
    local bag,tail=root:getItemById(ids.bagId),root:getItemById(ids.tailId)
    if not bag or not tail then return end
    local tool=root:getItemById(ids.toolId)
    local a=F.target(ids)
    return {case=ids.case,present=a~=nil,wool=a and shearing(ids.case) and a:getData():getWoolQuantity() or false,parts=a and ids.case=='animal-butcher' and a:hasAnimalParts() or false,
        primary=id(p:getPrimaryHandItem()),secondary=id(p:getSecondaryHandItem()),worn=p:getWornItems():contains(bag),
        tool=id(tool),type=tool and tool:getFullType() or false,condition=tool and tool:getCondition() or false,
        food=tool and ids.case=='animal-feed' and tool:getHungerChange() or false,
        amount=tool and ids.case=='animal-water' and tool:getFluidContainer():getAmount() or false,
        source=tool and (tool:getContainer()==root and 'root' or tool:getContainer()==bag:getItemContainer() and 'bag' or 'other') or false,
        tailAmount=tail:getFluidContainer():getAmount(),products=products(p,ids)}
end

function F.prepare(p,case,at,proof)
    local function fill(item)
        local fluid=item:getFluidContainer();fluid:Empty();fluid:addFluid(Fluid.Water,.2)
    end
    local ids=Loadout.prepare(p,case,at,proof,assert(tools[case]),'Base.Screwdriver',case=='animal-water' and fill or nil)
    F.seedTarget(p,ids)
    local state={player=p,ids=ids}
    ids.baseline=assert(F.snapshot(state))
    assert(ids.baseline.present and ids.baseline.source=='bag','authority failed to seed animal and exact tool')
    return state
end
function F.resolve(p,ids)
    local state={player=p,ids=ids}
    if ids.case~='animal-butcher' then
        local a=F.target(ids)
        -- Host can deliver inventory and animal state before the client model
        -- has the attachment positions used by the stock context menu.
        if not a or not a:isExistInTheWorld() then return end
        if shearing(ids.case) then
            if not a:getAttachmentWorldPos('leftshear') or not a:getAttachmentWorldPos('rightshear') then return end
        elseif not a:getAttachmentWorldPos('head') then return end
    end
    if Inventory.same(F.snapshot(state),ids.baseline) then return state end
end
function F.verify(state)
    local row=F.snapshot(state)
    if not row then return end
    if not isClient() and F.checkMovement(state.ids.case) then
        local a=F.target(state.ids)
        assert(a and not F.blocked(a),'authority still holds animal after care')
    end
    row.authority=not isClient(); state.final=row
    return row
end
function F.dispose(state)
    assert(state.final)
    local a=F.target(state.ids)
    if state.ids.case~='animal-butcher' then
        seededAnimals[state.ids.targetId]=nil
        if a then a:getBehavior():setBlockMovement(false); a:remove() end
    end
    Loadout.dispose(state.player,state.ids)
end
return F
