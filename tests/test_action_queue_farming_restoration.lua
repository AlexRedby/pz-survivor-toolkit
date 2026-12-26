-- Stock farming menus and bodies with the real queue and settlement.
-- Java item storage, plant effects and Host transport are doubles.
if not NativeActionRoot then
    if TestCoverage then TestCoverage('source-contract','skipped','Farming requires installed game Lua.') end
    return
end
local create=assert(loadfile(ProjectRoot..'/tests/support/borrowing_composition.lua'))()
local function setup(client,force,editor)
    local f=create(client,{p4=false,carried=true,queue=editor~=false,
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
            native('shared/Farming/TimedActions/ISFertilizeAction.lua')
            e.ISMoveableSpriteProps={}
            e.JoypadState={players={}}
            e.ComponentType={FluidContainer='FluidContainer'}
            e.ZomboidGlobals={farmingFluidContainerMillilitresPerUse=200}
            e.ISFarmingCursorMouse={new=function(_,actor)return {character=actor}end}
            e.AdjacentFreeTileFinder.isTileOrAdjacent=function(a,b)return a:DistToProper(b)<=1 end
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
    local worn=p:getWornItems()
    worn.contains=function()return false end
    p.getWornItems=function()return worn end
    p.faceLocation=function()end;p.isTurning=function()return false end
    local sq=f.world:getSquare()
    p.square=sq
    p.faceThisObject=function()end;p.shouldBeTurning=function()return false end
    local plants={}
    local function plantAt(square)
        local plant={x=square:getX(),y=square:getY(),z=square:getZ(),waterLvl=40,
            state='seeded',isAlive=function()return true end,updateFromIsoObject=function()end,
            getIsoObject=function(self)return self end,fertilizer=0,
            fertilize=function(self)self.fertilizer=self.fertilizer+1 end}
        plant.getObject=plant.getIsoObject
        plants[plant.x]=plant
        return plant,square
    end
    local crop=plantAt(sq)
    f.neighbor=function(offset)
        return plantAt({getX=function()return crop.x+offset end,getY=sq.getY,getZ=sq.getZ})
    end
    local system={getLuaObjectAt=function(_,x,y,z)
        if y==sq:getY()and z==sq:getZ()then return plants[x] end
    end,getLuaObjectOnSquare=function(self,square)
        return self:getLuaObjectAt(square:getX(),square:getY(),square:getZ())
    end}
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
    local nextId=60
    local function step(afterStart)
        local row=assert(f.queue.current)
        if row.Type=='ISInventoryTransferAction' then f.advance(1000)end
        if row:waitToStart() then
            assert(not row:waitToStart(),'farming cleanup did not observe the completed action')
        end
        f.start(row)
        if row.Type=='ISInventoryTransferAction' then f.deliver(row) end
        local managed=row.Type=='ISFertilizeAction' or row.Type=='ISUnequipAction'
        if client and managed then
            nextId=nextId+1
            row.toolkitNativeTransaction,row.toolkitNativeKind=nextId,row.Type
            f.acknowledge(row,'started')
        end
        if afterStart and afterStart(row) then return end
        if client and (row.Type=='ISEquipWeaponAction' or managed) then
            assert(row:complete())
            if f.clearSecondaryAfterPrimary and row.item==primary and row.primary then p.secondary=nil end
            f.acknowledge(row,'completed')
        end
        f.dispatch(row,'perform')
    end
    f.crop,f.water,f.primary,f.secondary=crop,water,primary,secondary
    f.sq,f.step,f.amount=sq,step,function()return amount end
    return f
end

local function fixture(client,force)
    local f=setup(client,force)
    local e,p,water,crop,sq=f.env,f.player,f.water,f.crop,f.sq
    e.ISFarmingMenu.onWater({},3,water,p,crop,sq)
    local body
    for _,row in ipairs(f.queue.queue)do if row.Type=='ISWaterPlantAction'then body=row end end
    assert(body,'native selected watering menu queued no body')
    for _=1,20 do if f.queue.current==body then break end;f.step()end
    assert(f.queue.current==body and p.primary==water and p.secondary==f.secondary)
    f.start(body)
    e.PZSurvivorToolkit.ActionQueueLifecycle.started(body)
    if client then body.toolkitNativeTransaction,body.toolkitNativeKind=61,body.Type;f.acknowledge(body,'started')end
    -- Cross the native first incremental payment threshold, then Stop without
    -- dispatching perform/complete. No recovery callback may pay the remainder.
    body.action.getJobDelta=function()return body.deltaPerUse end
    body:update()
    assert(body.usesUsed==1 and body.uses==2 and crop.waterLvl==50 and math.abs(f.amount()-.8)<.00001)
    f.body=body
    return f
end

-- Fertilizer is chosen by the stock menu after dispatch. The first transfer
-- must bind that exact package through payment and the reverse transfer.
local function fertilize(client,editor,scenario)
    local f=setup(client,false,editor)
    local e,p,crop=f.env,f.player,f.crop
    local _,other=f.createCarriedBag(9002)
    local decoy=f.tool(2210,'Base.Fertilizer',other)
    local supply=f.tool(2211,'Base.Fertilizer',f.source)
    local initial=scenario=='last-dose' and 2 or (scenario=='series' or scenario=='changed-balance') and 4 or 3
    local uses=initial
    supply.getCurrentUses=function()return f.replicaUses or uses end
    supply.IsDrainable=function()return true end
    supply.UseAndSync=function()
        uses=uses-1
        if uses==0 then f.inventory:DoRemoveItem(supply) end
    end
    supply.getPourType=function()return 'Bucket'end
    f.inventory.containsTypeRecurse=function(_,kind)return kind=='Fertilizer'end
    f.inventory.getFirstTypeEvalRecurse=function(_,kind)if kind=='Fertilizer'then return supply end end
    f.inventory.Find=function()end
    e.Perks={Farming='Farming'}
    local chosen=scenario=='chosen'
    local pickup,equip
    if chosen then pickup,equip=f.queueManualEquip(supply)end
    e.ISFarmingMenu.onFertilize({},p.primary,crop,f.sq,p)
    for _=1,20 do
        local row=assert(f.queue.current)
        if row.Type=='ISFertilizeAction' then break end
        if chosen and row.item==supply then
            assert(row==pickup or row==equip,'fertilizing repeated the manual pickup or grip')
        end
        f.step()
    end
    assert(f.queue.current.Type=='ISFertilizeAction' and f.queue.current.item==supply
        and p.primary==supply and supply.container==f.inventory)
    local rows=f.queue.queue
    local second,nextPlant,square,manual,third,lastPlant
    if not chosen and scenario~='single' then
        local before=#rows
        nextPlant,square=f.neighbor(1)
        if scenario=='cursor' then
            e.ISFarmingMenu.cursor.sq=square
            e.ISFarmingMenu:onFertilizeSquareSelected()
        else
            e.ISFarmingMenu.onFertilize({},p.primary,nextPlant,square,p)
        end
        second=rows[#rows]
        assert(#rows==before+1 and second.Type=='ISFertilizeAction' and second.item==supply,
            'adjacent stock action did not reuse the selected package')
        if scenario=='removed' then table.remove(rows)
        elseif scenario=='changed' then f.neighbor(1) -- different plant at the same coordinates
        elseif scenario=='series' then
            lastPlant,e.ISFarmingMenu.cursor.sq=f.neighbor(-1)
            e.ISFarmingMenu:onFertilizeSquareSelected()
            third=rows[#rows]
            assert(third~=second and third.Type=='ISFertilizeAction' and third.item==supply)
        elseif scenario=='moved' then p.square=f.origin
        elseif scenario=='manual' then
            manual=f.tool(2212,'Base.Screwdriver',f.inventory)
            e.ISInventoryPaneContextMenu.OnPrimaryWeapon({manual},0)
        end
    end
    local function afterStart(row)
        if second and row.Type=='ISQueueActionsAction' and rows[3]==second then
            -- Between expansion and native queue advancement.
            if scenario=='late-removed' then table.remove(rows,3)
            elseif scenario=='changed-balance' then uses=uses-1 end
        elseif row==second and scenario=='stalled' then
            -- Native tick can advance an allocated action without perform.
            row.action.hasStalled=function()return true end
            f.queue:tick()
            f.remove(row)
            assert(f.queue.current~=row,'stalled native row did not advance')
            return true
        elseif row==second and (scenario=='late-payment' or scenario=='late-receipt') then
            f.dispatch(row,'perform')
            local cleanup=assert(f.queue.current)
            assert(cleanup.Type=='ISQueueActionsAction' and cleanup:waitToStart() and cleanup:waitToStart(),
                'first receipt released the second application')
            if scenario=='late-payment' then
                f.acknowledge(row,'completed')
                assert(cleanup:waitToStart(),'Host completion alone released a pending debit')
                f.replicaUses=uses
                assert(row:complete())
                assert(cleanup:waitToStart(),'the plant update released an unreplicated package')
                f.replicaUses=nil
            else
                assert(row:complete())
                assert(cleanup:waitToStart(),'local item and crop state substituted for the Host receipt')
                f.acknowledge(row,'completed')
            end
            return true
        end
    end
    for _=1,24 do
        local row=f.queue.current
        if not row then break end
        if row==second then
            assert(crop.fertilizer==1 and row:isValid() and supply.container==f.inventory)
            if scenario=='changed' or scenario=='moved' or scenario=='changed-balance' then
                assert(p.primary==f.primary,'changed inputs kept the temporary grip: '..scenario)
                return -- the stock action still owns the changed inputs
            end
            assert(uses==initial-1)
            if scenario=='last-dose' then
                assert(p.primary==f.primary,'the final dose acquired shared cleanup')
            else
                assert(p.primary==supply,'first cleanup released the next package')
            end
        elseif row==third then
            assert(nextPlant.fertilizer==1 and uses==2 and p.primary==supply and supply.container==f.inventory,
                'third application lost the remaining package')
        end
        f.step(afterStart)
    end
    for _,effect in ipairs(f.effects)do assert(effect.item~=decoy,'a second package was moved')end
    if scenario=='stalled' then
        assert(not f.queue.current and uses==initial-1 and nextPlant.fertilizer==0
            and p.primary==supply and supply.container==f.inventory,'unconfirmed Host use released the package')
        return
    end
    local extra=second and scenario~='removed' and scenario~='late-removed' and 1 or 0
    assert(not f.queue.current and uses==initial-1-extra-(third and 1 or 0) and crop.fertilizer==1
        and (not nextPlant or nextPlant.fertilizer==extra) and (not lastPlant or lastPlant.fertilizer==1),
        'wrong fertilizer debit or plant effect: '..scenario)
    assert((uses==0 and not supply.container or uses>0 and supply.container==(chosen and f.inventory or f.source))
        and decoy.container==other and p.primary==(chosen and supply or manual or f.primary)
        and p.secondary==f.secondary,'fertilization lost the selected package or prior hands: '..scenario)
end
for _,client in ipairs({false,true})do
    for _,scenario in ipairs({'single','series','manual','late-removed','last-dose','changed','moved'})do
        fertilize(client,true,scenario)
    end
    for _,editor in ipairs({true,false})do
        for _,scenario in ipairs({'chosen','menu','cursor','removed'})do fertilize(client,editor,scenario)end
    end
end

fertilize(true,true,'late-receipt')
fertilize(true,true,'late-payment')
fertilize(true,true,'stalled')
fertilize(true,true,'changed-balance')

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
        assert(kind=='ISEquipWeaponAction' and manual~=nil,
            'stopped watering replayed its body, reading or resource return')
        f.step()
    end
    assert(not f.queue.current and p.primary==(manual or f.water)
        and p.secondary==f.secondary,'stopped watering lost native or explicit hand disposition '..scenario)
    assert(f.crop.waterLvl==50 and math.abs(f.amount()-.8)<.00001 and f.water.container==f.inventory
        and p.readItem~=tail and body.usesUsed==1,'stopped watering repaid water, replayed work or returned its bottle')
end
end
if TestCoverage then TestCoverage('source-contract','passed','Stock menu and cursor fertilizer series, exact payment and return, watering incremental payment and native Stop, SP/Host matching canceled receipt, unchanged grips despite ForceReequip, later explicit intent, missing baseline and late opt-out.')end
print('Farming restoration: consecutive fertilizer uses and Host payment, paid watering cancellation and explicit hand intent passed.')
