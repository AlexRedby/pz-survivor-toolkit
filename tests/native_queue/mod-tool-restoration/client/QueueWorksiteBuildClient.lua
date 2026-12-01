require 'Entity/ISEntityUI'
require 'ISUI/Building/ISBuildWindow'
require 'Entity/ISUI/BuildRecipe/ISBuildPanel'
require 'Entity/ISUI/BuildRecipe/ISWidgetBuildControl'
require 'BuildingObjects/ISBuildIsoEntity'
local B=require 'QueueWorksiteBuild'
local C={}
local pending={}
local function openPanel(p,ids,recipe)
    assert(not ISEntityUI.IsWindowOpen(p:getPlayerNum(),'BuildWindow'),'foreign Build window already open')
    ISEntityUI.OpenBuildWindow(p,nil,'*',false,recipe)
    local window=assert(ISEntityUI.GetWindowInstance(p:getPlayerNum(),'BuildWindow'),'Build window did not open')
    local neat=NB_BuildingPanel and getmetatable(window)==NB_BuildingPanel
    local panel=neat and window or window.BuildPanel
    assert(neat or panel and getmetatable(panel)==ISBuildPanel,'unexpected Build panel')
    panel.logic:setManualSelectInputs(false)
    panel:updateContainers(true)
    panel.logic:updateFloorContainer()
    panel.logic:autoPopulateInputs()
    pending[ids.tailId]={player=p,ids=ids,window=window,panel=panel,neat=neat}
end
function C.produce(state)
    local p,ids=state.player,state.ids
    assert(ids.case=='worksite-build' and not ISBuildMenu.cheat,'real stock Build panel required')
    local info,recipe=B.info()
    assert(recipe:getName()==ids.build.recipe,'authoritative build recipe differs')
    assert(p:getPerkLevel(Perks.Woodwork)==3 and recipe:characterHasRequiredSkills(p)
        and recipe:hasPlayerLearned(p),'native recipe availability missing on client')
    local selection=pending[ids.tailId]
    if not selection then
        openPanel(p,ids,recipe)
        -- Native prerender computes the ordinary button's enabled state.
        -- The caller retries from its prepared phase on the next game tick.
        return false
    end
    local window,panel=selection.window,selection.panel
    assert(selection.player==p and selection.ids==ids and not window.hasClosedWindowInstance
        and ISEntityUI.GetWindowInstance(p:getPlayerNum(),'BuildWindow')==window,
        'Build UI preparation changed before the click')
    assert(panel.logic:getRecipe()==recipe and panel.logic:getSelectedBuildObject()==info,
        'stock panel selected another build recipe/entity')
    assert(panel.logic:areAllInputItemsSatisfied() and panel.logic:canPerformCurrentRecipe(),
        'stock panel cannot perform the fully funded crate recipe')
    local producer
    if selection.neat then
        assert(panel:startBuild(),'Neat Building rejected the selected recipe')
        producer='NB_BuildingPanel.startBuild/ISBuildIsoEntity.tryBuild'
    else
        local control=assert(panel.craftRecipePanel.craftControl,'Build button control unavailable')
        assert(getmetatable(control)==ISWidgetBuildControl,'foreign Build button control')
        if not control.buttonCraft.enable then return false end
        control:onButtonClick(control.buttonCraft)
        producer='ISWidgetBuildControl.onButtonClick/ISBuildIsoEntity.tryBuild'
    end
    local cursor=assert(getCell():getDrag(p:getPlayerNum()),'stock Build button did not install its cursor')
    assert(getmetatable(cursor)==ISBuildIsoEntity and cursor==panel.buildEntity
        and cursor.objectInfo==info and cursor.buildPanelLogic==panel.logic,
        'Build button did not produce the native selected entity cursor')
    assert(cursor.noNeedHammer and not cursor.firstItem and not cursor.secondItem and not cursor.equipBothHandItem,
        'stock Prop1 recipe unexpectedly requested real hand equipment')
    local at=ids.build.target
    local square=assert(getCell():getGridSquare(at.x,at.y,at.z))
    assert(not B.target(ids) and square:getObjects():size()==1,'fresh build target changed before use')
    cursor:getSprite()
    assert(cursor:isValid(square),'stock crate cursor rejected the fresh target')
    state.worksiteBuildWindow=window
    pending[ids.tailId]=nil
    cursor:tryBuild(at.x,at.y,at.z)
    return {producer=producer,bodyType='ISBuildAction',
        buildUI={recipe=recipe:getName(),entity=info:getScript():getParent():getName(),
            target={x=at.x,y=at.y,z=at.z},skill=p:getPerkLevel(Perks.Woodwork),
            learned=recipe:hasPlayerLearned(p),funded=true,valid=true,enabled=true,propOnly=true,
            cheat=p:isBuildCheat()or ISBuildMenu.cheat==true}}
end
function C.tick(state,evidence,queue)
    local action=queue.current
    if action and action.Type=='ISBuildAction'and action.action and action:isStarted()
        and action:getJobDelta()>0 and not evidence.buildProp then
        local p,ids=state.player,state.ids
        local bag=assert(p:getInventory():getItemById(ids.bagId))
        local logic=action.item.buildPanelLogic
        local prop=assert(logic:getRecipeData():getFirstInputItemWithFlag('Prop1'),'progressed build has no selected Prop1')
        assert(prop:getID()==ids.toolId and prop:getContainer()==bag:getItemContainer(),
            'native Prop1 changed its exact hammer or original source bag')
        local model=logic:getModelHandOne()
        assert(model and model==prop:getStaticModel(),'native animation model differs from its selected hammer')
        evidence.buildProp={id=prop:getID(),source='bag',model=model}
    end
    if state.worksiteBuildWindow and action and action.Type=='ISDrinkFluidAction'
        and action.item:getID()==state.ids.tailId and action:isStarted()and action:getJobDelta()>0 then
        -- Close only after building and restoration, so normal panel callbacks
        -- and the real BuildLogic remain live throughout the paid operation.
        state.worksiteBuildWindow:close()
        state.worksiteBuildWindow=nil
    end
end
function C.done(state)
    B.restore(state.player)
end
return C
