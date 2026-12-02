require 'ISUI/Animal/ISButcherHookUI'
local F=require 'QueueHookRestoration'
local C={}
local profiles={
    ['animal-hook-hide']={'onRemoveLeather','ISRemoveLeatherFromAnimal','removeLeatherBtn'},
    ['animal-hook-head']={'onRemoveHead','ISRemoveHeadFromAnimal','removeHeadBtn'},
    ['animal-hook-meat']={'onRemoveMeat','ISRemoveMeatFromAnimal','removeMeatBtn'},
    ['animal-hook-stop']={'onRemoveLeather','ISRemoveLeatherFromAnimal','removeLeatherBtn'},
    ['animal-hook-bleed']={'onBleedAnimal','ISCutAnimalOnHook','removeBloodBtn'},
    ['animal-hook-bleed-vessel']={'onSelectBucketForBlood','ISGatherBloodFromAnimal','removeBloodBtn'},
}
local function selectOption(option)
    assert(option and option.onSelect and not option.notAvailable,'native blood menu option unavailable')
    option.onSelect(option.target,option.param1,option.param2,option.param3,option.param4,
        option.param5,option.param6,option.param7,option.param8)
end
function C.produce(state,evidence)
    local p,ids=state.player,state.ids
    local profile=assert(profiles[ids.case])
    local hook=assert(F.hook(ids))
    if not state.ui then
        assert(not ISButcherHookUI.ui[p:getPlayerNum()],'foreign butcher hook UI already open')
        local ui=ISButcherHookUI:new(40,40,500,320,hook,p)
        ui:initialise();ui:addToUIManager();ui:setVisible(true)
        state.ui=ui;state.renders=0
        local render=ui.render
        ui.render=function(self)
            render(self)
            if self:isVisible() then state.renders=state.renders+1 end
        end
        return false
    end
    local ui=state.ui
    if state.renders<2 then return false end
    assert(ui:isVisible() and ui.hook==hook and ui.animal3D==F.target(ids),
        'rendered native hook UI lost exact hook animal')
    local button=assert(ui[profile[3]])
    assert(button:isVisible() and button.enable and ui.knife and ui.knife:getID()==ids.toolId,
        'native hook button unavailable or selected a different knife')
    assert(button.onclick and button.target==ui,'native butcher button binding differs')
    local callbackSource=assert(getFilenameOfClosure(button.onclick))
    local native=ISButcherHookUI[profile[1]]
    local restoration=PZSurvivorToolkit.ActionQueueAnimalRestoration
    native=restoration and restoration.original(profile[1],native) or native
    local producerSource=assert(getFilenameOfClosure(native))
    local menuSource=false
    if F.blood(ids.case) then
        local buckets=ui:getBuckets()
        if F.vessel(ids.case) then
            assert(buckets:size()==1 and buckets:get(0):getID()==ids.vesselId,
                'blood UI must offer only the exact empty root vessel')
            -- onRemoveBlood opens the real menu; select its actual vessel option.
            button.onclick(button.target)
            local menu=assert(getPlayerContextMenu(p:getPlayerNum()))
            local found
            for _,option in ipairs(menu.options) do
                if option.target==ui and option.param1 and instanceof(option.param1,'InventoryItem')
                    and option.param1:getID()==ids.vesselId then found=option;break end
            end
            menuSource=assert(found and getFilenameOfClosure(found.onSelect),'native blood vessel menu missing')
            selectOption(found);menu:hideAndChildren()
        else
            assert(buckets:isEmpty(),'no-vessel blood UI unexpectedly found a recipient')
            button.onclick(button.target)
        end
    else
        -- Use the callback bound by the actual rendered native button.
        button.onclick(button.target)
    end
    return {producer=profile[1],bodyType=profile[2],nativeUI=true,uiRenders=state.renders,
        uiSource=assert(getFilenameOfClosure(ISButcherHookUI.render)),buttonSource=callbackSource,
        producerSource=producerSource,
        bloodMenuSource=menuSource,hookTargetId=ids.targetId}
end
function C.tick(state,evidence,queue)
    local action=queue.current
    if not action or not action.action or not action:isStarted() or action:getJobDelta()<=0 then return end
    if action.Type==evidence.bodyType then
        if F.stop(state.ids.case) and isClient()
            and not PZSurvivorToolkit.ActionQueueAcknowledgements.capture(action) then return end
        if not evidence.usedTool then
            local held=state.player:getPrimaryHandItem()
            evidence.usedTool=held and held:getID() or false
            evidence.usedTarget=action.body==F.target(state.ids)
                and action.hook==F.hook(state.ids) and action.luaHook==state.ui
            evidence.usedVessel=action.bucket and action.bucket:getID() or false
            if F.stop(state.ids.case) then
                evidence.stoppedByPlayer=true
                action:forceStop()
            end
        end
    elseif action.Type=='ISCutAnimalOnHook' then
        evidence.cutProgress=true
        evidence.cutTarget=action.body==F.target(state.ids) and action.hook==F.hook(state.ids)
    elseif action.Type=='ISDrinkFluidAction' and action.item:getID()==state.ids.tailId and not evidence.beforeTail then
        evidence.beforeTail=F.snapshot(state)
    end
end
function C.done(state,evidence)
    if F.blood(state.ids.case) and not F.verify(state) then return false end
    evidence.uiRenders=state.renders
    if state.ui then state.ui:close();state.ui=nil end
end
return C
