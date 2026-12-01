-- Native fixture support for the stock Build panel's shoddy wooden crate.
-- This module seeds real items/skills; the build itself must pay its recipe.
local B={entity='Wood_Crate_Lvl1',sprite='carpentry_01_19'}
local originals={}
local function sq(ids)
    return getCell():getGridSquare(ids.placement.x+1,ids.placement.y+1,ids.placement.z)
end
function B.info()
    local info=assert(SpriteConfigManager.getObjectInfoFromSprite(B.sprite),'stock crate ObjectInfo missing')
    assert(info:getScript():getParent():getName()==B.entity,'stock crate entity changed')
    local recipe=assert(info:getRecipe():getCraftRecipe(),'stock crate recipe missing')
    local prop=recipe:getProp1()
    assert(recipe:getTime()>1 and prop and prop:isKeep() and prop:canUseItem('Base.Hammer')
        and not recipe:getToolRight() and not recipe:getToolLeft() and not recipe:getToolBoth(),
        'stock crate must keep its hammer as Prop1 without a real hand equip')
    return info,recipe
end
function B.skills(p,epoch)
    assert(not p:isBuildCheat() and not p:isTimedActionInstant(),'ordinary paid building required')
    local original=originals[p]
    if not original then
        local xp=p:getXp()
        originals[p]={epoch=epoch,level=p:getPerkLevel(Perks.Woodwork),xp=xp:getXP(Perks.Woodwork),total=xp:getTotalXp()}
    else assert(original.epoch==epoch,'earlier build setup was not restored')end
    p:setPerkLevelDebug(Perks.Woodwork,3)
    p:getXp():setXPToLevel(Perks.Woodwork,3)
    local _,recipe=B.info()
    assert(recipe:characterHasRequiredSkills(p) and recipe:hasPlayerLearned(p),
        'crate recipe skill/learning availability missing')
    return recipe
end
function B.restore(p)
    local original=originals[p]
    if not original then return end
    local xp=p:getXp()
    xp:setXPToLevel(Perks.Woodwork,original.level)
    xp:AddXP(Perks.Woodwork,original.xp-xp:getXP(Perks.Woodwork),false,false,false,false)
    p:setPerkLevelDebug(Perks.Woodwork,original.level)
    xp:setTotalXP(original.total)
    assert(p:getPerkLevel(Perks.Woodwork)==original.level and math.abs(xp:getXP(Perks.Woodwork)-original.xp)<.001
        and math.abs(xp:getTotalXp()-original.total)<.001,'build skill/XP fixture restoration failed')
    originals[p]=nil
end
function B.prepare(p,ids)
    local recipe=B.skills(p,ids.tailId)
    local target=assert(sq(ids),'fresh crate square missing')
    assert(target:getObjects():size()==1 and target:getWorldObjects():isEmpty() and target:isFree(false),
        'crate target must contain only its original floor')
    local data={entity=B.entity,sprite=B.sprite,recipe=recipe:getName(),materials={},
        target={x=target:getX(),y=target:getY(),z=target:getZ()},floor=target:getFloor():getSprite():getName()}
    local root=p:getInventory()
    assert(root:getAllTypeRecurse('Base.Plank'):isEmpty() and root:getAllTypeRecurse('Base.Nails'):isEmpty(),
        'worksite-build requires fresh inventory without earlier plank/nail outputs')
    -- Root materials isolate the borrowed hammer from consumption and keep
    -- the endpoint witness independent of material preparation transfers.
    for _,kind in ipairs({'Base.Plank','Base.Nails'})do
        for i=1,4 do
            local item=assert(root:AddItem(kind))
            data.materials[#data.materials+1]={id=item:getID(),type=kind}
            if isServer()then sendAddItemToContainer(root,item)end
        end
    end
    ids.build=data
end
function B.target(ids)
    local target=sq(ids)
    if not target then return end
    local found
    local objects=target:getObjects()
    for index=0,objects:size()-1 do
        local obj=objects:get(index)
        if obj:getSprite() and obj:getSprite():getName()==B.sprite then
            assert(not found,'duplicate stock crate on the selected square')
            assert(instanceof(obj,'IsoThumpable') and obj:getEntityScript()
                and obj:getEntityScript():getName()==B.entity,'crate sprite without its native entity')
            found=obj
        end
    end
    return found
end
local function remaining(root,ids,kind)
    local rows={}
    local items=root:getAllTypeRecurse(kind)
    for index=0,items:size()-1 do
        local item=items:get(index)
        rows[#rows+1]={id=item:getID(),type=item:getFullType(),source=item:getContainer()==root and 'root' or 'other'}
    end
    table.sort(rows,function(a,b)return a.id<b.id end)
    return rows
end
local function worldMaterials(ids)
    local rows={}
    local function record(item,source)
        local kind=item:getFullType()
        if kind=='Base.Plank'or kind=='Base.Nails'then
            rows[#rows+1]={id=item:getID(),type=kind,source=source}
        end
    end
    for dx=-1,1 do for dy=-1,1 do
        local target=getCell():getGridSquare(ids.placement.x+dx,ids.placement.y+dy,ids.placement.z)
        if target then
            local ground=target:getWorldObjects()
            for index=0,ground:size()-1 do record(ground:get(index):getItem(),'floor')end
            local objects=target:getObjects()
            for index=0,objects:size()-1 do
                local container=objects:get(index):getContainer()
                if container then
                    for _,kind in ipairs({'Base.Plank','Base.Nails'})do
                        local items=container:getAllTypeRecurse(kind)
                        for k=0,items:size()-1 do record(items:get(k),'world-container')end
                    end
                end
            end
        end
    end end
    table.sort(rows,function(a,b)return a.id<b.id end)
    return rows
end
function B.snapshot(state)
    local p,ids=state.player,state.ids
    local target=sq(ids)
    if not target or not ids.build then return end
    local obj=B.target(ids)
    local world={present=obj~=nil,objects=target:getObjects():size(),
        floor=target:getFloor() and target:getFloor():getSprite():getName()or false,
        x=target:getX(),y=target:getY(),z=target:getZ(),sprite=false,entity=false,netId=false,index=false}
    if obj then
        world.sprite=obj:getSprite():getName();world.entity=obj:getEntityScript():getName()
        world.netId=tostring(obj:getEntityNetID());world.index=obj:getObjectIndex()
    end
    return world,{planks=remaining(p:getInventory(),ids,'Base.Plank'),nails=remaining(p:getInventory(),ids,'Base.Nails'),
        world=worldMaterials(ids)}
end
function B.assertSeed(ids,row)
    assert(not row.world.present and row.world.objects==1,'crate already existed before the producer')
    assert(#row.materials.planks==4 and #row.materials.nails==4 and #row.materials.world==0,'crate materials unavailable or ambiguous')
end
function B.dispose(state)
    -- A successful paid crate consumes every seed material. Never remove an
    -- unexplained survivor here and thereby conceal a failed recipe debit.
    local _,materials=B.snapshot(state)
    assert(materials and #materials.planks==0 and #materials.nails==0 and #materials.world==0,'unpaid crate materials survived')
    B.restore(state.player)
end
return B
