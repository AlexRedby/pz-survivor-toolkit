-- Use the stock producer and completion with explicit Java world/inventory doubles.
if not NativeActionRoot then
    if TestCoverage then TestCoverage('source-contract','skipped','Lamp conversion requires installed game Lua.') end
    return
end

local create=assert(loadfile(ProjectRoot..'/tests/support/borrowing_composition.lua'))()
local function check(alreadyConverted, withoutEditorAfterGetUp, foreignHook)
    local f=create(false,{p4=false,carried=true,queue=not withoutEditorAfterGetUp,
        beforeQueueLoad=function(env,native,nativeFunction)
            env.triggerEvent=function()end
            env.sendEquip=function()end
            env.sendRemoveItemFromContainer=function()end
            env.ISMoveableSpriteProps={}
            native('shared/TimedActions/ISLightActions.lua')
            local menu='client/ISUI/ISWorldObjectContextMenu.lua'
            nativeFunction(menu,'function ISWorldObjectContextMenu.transferIfNeeded(')
            nativeFunction(menu,'ISWorldObjectContextMenu.equip = function(')
            nativeFunction(menu,'ISWorldObjectContextMenu.onLightModify = function(')
            nativeFunction('client/ISUI/ISInventoryPaneContextMenu.lua','ISInventoryPaneContextMenu.wearItem = function(')
        end})
    local env,p,root=f.env,f.player,f.inventory
    local primary=f.tool(7801,'Base.Pen',root)
    local secondary=f.tool(7802,'Base.Pencil',root)
    local driver=f.tool(7803,'Base.Screwdriver',f.source)
    local scrap=f.tool(7804,'Base.ElectronicsScrap',f.source)
    p.primary,p.secondary=primary,secondary
    p.getPerkLevel=function()return 5 end
    p.isEquipped=function(self,item)return self.primary==item or self.secondary==item end
    p.removeFromHands=function(self,item)
        if self.primary==item then self.primary=nil end
        if self.secondary==item then self.secondary=nil end
    end
    p.getWornItems=function()return {size=function()return 0 end,contains=function()return false end}end
    root.Remove=root.DoRemoveItem
    root.getItemWithIDRecursiv=function(self,id)return self:getItemById(id) or f.source:getItemById(id)end
    root.getFirstTagEvalRecurse=function(_,tag,predicate)
        if tag==env.ItemTag.SCREWDRIVER and driver.container and predicate(driver) then return driver end
    end
    root.getFirstTypeRecurse=function(_,kind)if kind=='ElectronicsScrap' and scrap.container then return scrap end end
    env.predicateNotBroken=function(item)return not item:isBroken()end
    env.Perks={Electricity='Electricity'}
    env.buildUtil={setHaveConstruction=function()end}
    env.luautils.walkAdj=function(actor)
        if withoutEditorAfterGetUp then env.ISTimedActionQueue.clear(actor) end
        return true
    end
    local lamp={class='IsoLightSwitch',battery=false,writes=0}
    lamp.getSquare=function()return f.origin end
    lamp.getObjectIndex=function()return 0 end
    lamp.getCanBeModified=function()return true end
    lamp.getUseBattery=function(self)return self.battery end
    lamp.setUseBattery=function(self,value)self.battery=value;self.writes=self.writes+1 end
    f.origin.getObjects=function()return f.list({lamp})end

    env.require('PZSurvivorToolkit/ActionQueueTidyIntent')
    local restoration=env.require('PZSurvivorToolkit/ActionQueueWorldScrap')
    assert(env.require('PZSurvivorToolkit/ActionQueueLampRestoration').install(),'native lamp producer did not bind')
    local replaced,called
    if foreignHook then
        -- Swap only the selected hook at the handoff to shared restoration.
        -- Its return value is unchanged, so only the source check can reject it.
        local restoreLamp=restoration.lamp
        restoration.lamp=function(callback,actor,target,binding,...)
            local original=assert(binding[foreignHook])
            binding[foreignHook]=function(...) called=true;return original(...) end
            replaced=true
            return restoreLamp(callback,actor,target,binding,...)
        end
    end
    if withoutEditorAfterGetUp then
        p.isSitting=function()return false end
        p.getTimedActionToRetrigger=function()end
        local getUp=env.ISWaitWhileGettingUp:new(p)
        getUp:setOnComplete(env.ISWorldObjectContextMenu.onLightModify,{},lamp,0,scrap)
        env.ISTimedActionQueue.add(getUp)
        assert(getUp.toolkitQueueOperation.toolkitCancelled,'native get-up did not inherit the retired editor token')
        f.start(getUp)
        f.dispatch(getUp,'perform')
    else
        env.ISWorldObjectContextMenu.onLightModify({},lamp,0,scrap)
    end

    local body
    for _,action in ipairs(f.queue.queue) do
        if action.Type=='ISLightActions' then body=action end
    end
    assert(body and body.item==scrap and body.mode=='ModifyLamp','native conversion body differs')
    local lifecycle=env.PZSurvivorToolkit.ActionQueueLifecycle
    for _=1,30 do
        local action=f.queue.current
        if not action then break end
        if action.Type=='ISInventoryTransferAction' then f.advance(1000) end
        for attempt=1,3 do
            if not action:waitToStart() then break end
            assert(attempt<3,'lamp chain blocked before native work: '..action.Type)
        end
        f.start(action)
        if action==body then lifecycle.started(action) end
        if action==body and alreadyConverted then lamp.battery=true end
        if action.Type=='ISQueueActionsAction' then
            action:update()
            assert(action.action.forced,'settlement did not release')
        end
        f.dispatch(action,'perform')
    end
    assert(not f.queue.current and lamp.battery)
    if foreignHook then
        assert(replaced,'native lamp wrapper did not supply its binding')
        assert(not called,'shared restoration invoked an unverified hook: '..foreignHook)
        assert(lamp.writes==1 and scrap.container==nil,'foreign hook blocked the stock lamp conversion')
        assert(driver.container==root and p.primary==driver and p.secondary==nil,
            'foreign hook earned automatic restoration: '..foreignHook)
    elseif alreadyConverted then
        assert(lamp.writes==0 and scrap.container==root and driver.container==root
            and p.primary==driver and p.secondary==scrap,'unpaid already-converted lamp earned restoration')
    else
        assert(lamp.writes==1 and scrap.container==nil and driver.container==f.source
            and p.primary==primary and p.secondary==secondary,'paid lamp failed to restore exact gear and both grips: writes='..tostring(lamp.writes)
            ..' scrapRemoved='..tostring(scrap.container==nil)..' driverReturned='..tostring(driver.container==f.source)
            ..' hands='..tostring(p.primary and p.primary:getFullType())..'/'..tostring(p.secondary and p.secondary:getFullType()))
    end
end

check(false)
check(true)
check(false,true)
check(false,false,'observeCompleted')
check(false,false,'current')
if TestCoverage then TestCoverage('source-contract','passed','Stock lamp conversion, exact scrap debit, already-converted guard, and rejection of foreign hooks. Java world state emulated.') end
