-- Stock watering menu/body with the real queue, settlement and canceled-receipt
-- consumer. Java fluid storage and server water transport are explicit bounds.
if not NativeActionRoot then
    if TestCoverage then TestCoverage('source-contract','skipped','Farming requires installed game Lua.') end
    return
end
local create=assert(loadfile(ProjectRoot..'/tests/support/borrowing_composition.lua'))()
local function fixture(client,force)
    local f=create(client,{p4=false,carried=true,queue=true,
        cleanUISelectorSource=CleanUIInventoryPaneSource,cleanUIContextSource=CleanUIInventoryContextMenuSource,
        beforeQueueLoad=function(e,native,nativeFunction)
            e.triggerEvent=function()end;e.sendEquip=function()end
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','function ISWorldObjectContextMenu.transferIfNeeded(')
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','ISWorldObjectContextMenu.equip = function(')
            if not CleanUIInventoryContextMenuSource then
                nativeFunction('client/ISUI/ISInventoryPaneContextMenu.lua','ISInventoryPaneContextMenu.wearItem = function(')
            end
            native('client/Farming/ISUI/ISFarmingMenu.lua')
            native('shared/Farming/TimedActions/ISWaterPlantAction.lua')
            e.ISMoveableSpriteProps={}
            e.JoypadState={players={}}
            e.ComponentType={FluidContainer='FluidContainer'}
            e.ZomboidGlobals={farmingFluidContainerMillilitresPerUse=200}
            e.ISFarmingCursorMouse={new=function(_,actor)return {character=actor}end}
            e.AdjacentFreeTileFinder.isTileOrAdjacent=function()return true end
        end})
    local e,p=f.env,f.player
    e.require('PZSurvivorToolkit/ActionQueueTidyIntent')
    e.require('PZSurvivorToolkit/ActionQueueWorldScrap')
    local primary=f.tool(2201,'Base.Book',f.inventory);primary.class='Literature'
    local secondary=f.tool(2202,'Base.Pencil',f.inventory)
    local water=f.tool(2203,'Base.WaterBottle',f.inventory)
    local amount=1
    local fluid={getAmount=function()return amount end,adjustAmount=function(_,value)amount=value end,
        getPrimaryFluid=function()return {getFluidTypeString=function()return 'Water'end}end}
    water.hasComponent=function(_,kind)return kind==e.ComponentType.FluidContainer end
    water.getFluidContainer=function()return fluid end
    water.getPourType=function()return 'Bottle'end
    water.IsDrainable=function()return false end
    p.primary,p.secondary=primary,secondary
    p.isEquipped=function(self,item)return self.primary==item or self.secondary==item end
    p.faceLocation=function()end;p.isTurning=function()return false end
    local sq=f.world:getSquare()
    local crop={waterLvl=40}
    local system={getLuaObjectAt=function(_,x,y,z)
        if x==sq:getX()and y==sq:getY()and z==sq:getZ()then return crop end
    end,getLuaObjectOnSquare=function(_,square)if square==sq then return crop end end}
    crop.water=function(self,_,uses)self.waterLvl=math.min(100,self.waterLvl+10*uses)end
    system.sendCommand=function(_,actor,name,args)
        assert(actor==p and name=='water'and args.uses==1)
        crop:water(nil,args.uses)
    end
    e.CFarmingSystem={instance=system};e.SFarmingSystem={instance=system}
    local cell=e.getCell();cell.setDrag=function()end;e.getCell=function()return cell end
    e.PZSurvivorToolkit.Settings.forceReequip=function()return force end
    local farm=e.require('PZSurvivorToolkit/ActionQueueFarmingRestoration')
    local original=e.ISFarmingMenu.onWater
    farm.install()
    assert(e.ISFarmingMenu.onWater~=original,'native watering producer did not bind')
    e.ISFarmingMenu.onWater({},3,water,p,crop,sq)
    local body
    for _,row in ipairs(f.queue.queue)do if row.Type=='ISWaterPlantAction'then body=row end end
    assert(body,'native selected watering menu queued no body')
    local function step()
        local row=assert(f.queue.current)
        f.start(row)
        if row.Type=='ISEquipWeaponAction'and client then
            assert(row:complete())
            if f.clearSecondaryAfterPrimary and row.item==primary and row.primary then p.secondary=nil end
            f.acknowledge(row,'completed')
        end
        if row.Type=='ISQueueActionsAction'then row:update()end
        f.dispatch(row,'perform')
    end
    for _=1,20 do if f.queue.current==body then break end;step()end
    assert(f.queue.current==body and p.primary==water and p.secondary==secondary)
    f.start(body)
    e.PZSurvivorToolkit.ActionQueueLifecycle.started(body)
    if client then body.toolkitNativeTransaction,body.toolkitNativeKind=61,body.Type;f.acknowledge(body,'started')end
    -- Cross the native first incremental payment threshold, then Stop without
    -- dispatching perform/complete. No recovery callback may pay the remainder.
    body.action.getJobDelta=function()return body.deltaPerUse end
    body:update()
    assert(body.usesUsed==1 and body.uses==2 and crop.waterLvl==50 and math.abs(amount-.8)<.00001)
    f.body,f.crop,f.water,f.primary,f.secondary=body,crop,water,primary,secondary
    f.step=step;f.amount=function()return amount end
    return f
end

for _,client in ipairs({false,true})do
for _,scenario in ipairs({'ordinary','force','later-manual','missing-baseline','late-opt-out'})do
    local f=fixture(client,scenario~='ordinary')
    local e,p,body=f.env,f.player,f.body
    f.clearSecondaryAfterPrimary=client and scenario=='force'
    local tail=f.book(2204,f.inventory)
    e.ISInventoryPaneContextMenu.readItem(tail,0)
    local tickCount=#f.events.OnTick
    body:forceStop();f.stop(body,true)
    local function poll()
        f.queue:tick()
        -- Native queue tick is driven above at the explicit Java boundary.
        -- The stop adapter lazily installs its own idle receipt poll here.
        for index=tickCount+1,#f.events.OnTick do f.events.OnTick[index]()end
    end
    local manual
    if scenario=='later-manual'then
        manual=f.tool(2205,'Base.Magazine',f.inventory)
        e.ISInventoryPaneContextMenu.OnPrimaryWeapon({manual},0)
    elseif scenario=='missing-baseline'then f.inventory:DoRemoveItem(f.primary)
    elseif scenario=='late-opt-out'then e.PZSurvivorToolkit.Settings.forceReequip=function()return false end end
    if client then
        for _,callback in ipairs(f.events.OnServerCommand)do
            callback('PZSurvivorToolkitActions','State',{protocol=1,player=p:getOnlineID(),transaction=61,
                kind=body.Type,token='00000000-0000-0000-0000-000000000002',state='canceled'})
        end
        poll()
        assert(p.primary==f.water,'foreign canceled receipt restored watering grip')
        f.acknowledge(body,'canceled')
    end
    poll()
    for _=1,20 do
        if not f.queue.current then break end
        local kind=f.queue.current.Type
        assert(kind=='ISEquipWeaponAction' or client and scenario=='force' and kind=='ISQueueActionsAction',
            'stopped watering replayed its body, reading or resource return')
        f.step()
    end
    assert(not f.queue.current and p.primary==(manual or scenario=='force'and f.primary or f.water)
        and p.secondary==f.secondary,'stopped watering lost native or explicit hand disposition '..scenario)
    assert(f.crop.waterLvl==50 and math.abs(f.amount()-.8)<.00001 and f.water.container==f.inventory
        and p.readItem~=tail and body.usesUsed==1,'stopped watering repaid water, replayed work or returned its bottle')
end
end
if TestCoverage then TestCoverage('source-contract','passed','Stock watering incremental payment and native Stop, SP/Host matching canceled receipt, ForceReequip, later explicit intent, missing baseline and late opt-out.')end
print('Farming restoration: native paid watering cancellation and explicit hand intent passed.')
