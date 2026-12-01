local F=require 'QueueWorksiteRestoration'
local C={}
local toggle=require('QueueFarmingRestorationClient').setRestoration
local profiles={
    ['worksite-grass']={'doRemoveGrass','ISRemoveGrass'},
    ['worksite-plumbing']={'onPlumbItem','ISPlumbItem'},
    ['worksite-barricade']={'onUnbarricade','ISUnbarricadeAction'},
    ['worksite-metal-control']={'onUnbarricadeMetal','ISUnbarricadeAction'},
    ['worksite-metal']={'onUnbarricadeMetal','ISUnbarricadeAction'},
    ['worksite-grave']={'onFillGrave','ISFillGrave'},
    ['worksite-ore']={'onRemoveGroundCoverItemPickAxe','ISPickAxeGroundCoverItem'},
    ['worksite-demolition']={'ISDestroyCursor.tryBuild','ISDestroyStuffAction'},
}

function C.produce(state)
    local p,ids=state.player,state.ids
    if ids.case=='worksite-build' then return require('QueueWorksiteBuildClient').produce(state) end
    local obj=assert(F.target(ids))
    local sq=obj:getSquare()
    local profile=profiles[ids.case]
    local num=p:getPlayerNum()
    local tool=ids.toolId and p:getInventory():getItemById(ids.toolId)
    local menu=ISWorldObjectContextMenu
    local control=ids.case=='worksite-metal-control'
    if control then toggle(p,obj,false) end
    local automatic=PZSurvivorToolkit.Settings.automaticRestoration(p)
    assert(automatic==not control,'unexpected worksite restoration setting')
    if ids.case=='worksite-grass' then menu.doRemoveGrass(p,sq)
    elseif ids.case=='worksite-grave' then menu.onFillGrave(obj,num,tool)
    elseif ids.case=='worksite-barricade' or F.metal(ids.case) then menu[profile[1]]({obj},obj,num)
    elseif ids.case=='worksite-demolition' then
        local cursor=ISDestroyCursor:new(p,false,tool)
        assert(cursor:isValid(sq),'demo cursor refused target')
        local found=false
        for i,value in ipairs(cursor:getObjectList()) do
            if value==obj then cursor.objectIndex=i;found=true;break end
        end
        assert(found,'door missing from demolition cursor')
        cursor:tryBuild(sq:getX(),sq:getY(),sq:getZ())
    else menu[profile[1]]({obj},num,obj) end
    return {producer=profile[1],bodyType=profile[2],automatic=automatic}
end

local function identity(item) return item and item:getID() or false end

function C.tick(state,evidence,queue)
    local action=queue.current
    if not action or not action.action or not action:isStarted() or action:getJobDelta()<=0 then return end
    local p=state.player
    if action.Type==evidence.bodyType and not evidence.bodyHands then
        evidence.bodyHands={primary=identity(p:getPrimaryHandItem()),secondary=identity(p:getSecondaryHandItem())}
    elseif action.Type=='ISDrinkFluidAction' and action.item:getID()==state.ids.tailId and not evidence.beforeTail then
        evidence.beforeTail=F.snapshot(state)
    end
    if state.ids.case=='worksite-build' then require('QueueWorksiteBuildClient').tick(state,evidence,queue) end
end
function C.done(state)
    if state.ids.case=='worksite-build' then require('QueueWorksiteBuildClient').done(state) end
    if state.ids.case=='worksite-metal-control' then
        assert(not PZSurvivorToolkit.Settings.automaticRestoration(state.player))
        toggle(state.player,assert(F.target(state.ids)),true)
    end
end
return C
