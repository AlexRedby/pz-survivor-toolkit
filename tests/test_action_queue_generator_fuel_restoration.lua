-- Stock generator and pump fuel producers with shared loan settlement. Java item,
-- generator and Host synchronization are explicit state doubles; no game starts.
if not NativeActionRoot then
    if TestCoverage then TestCoverage('source-contract','skipped','Generator restoration requires installed game Lua.') end
    return
end
local create=assert(loadfile(ProjectRoot..'/tests/support/borrowing_composition.lua'))()
local function fixture(options)
    options=options or {}
    local f=create(options.client,{carried=not options.world,anchored=options.world,queue=options.editor~=false,
        cleanUISelectorSource=CleanUIInventoryPaneSource,cleanUIContextSource=CleanUIInventoryContextMenuSource,
        beforeQueueLoad=function(e,native,nativeFunction)
            e.triggerEvent=function()end;e.sendEquip=function()end
            e.ISMoveableSpriteProps={}
            nativeFunction('shared/luautils.lua','function luautils.walkAdj(')
            nativeFunction('shared/luautils.lua','luautils.getCorrectSquareForWall = function(')
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','function predicateNotBroken(')
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','function ISWorldObjectContextMenu.transferIfNeeded(')
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','ISWorldObjectContextMenu.equip = function(')
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','ISWorldObjectContextMenu.doAddFuelGenerator = function(')
            if not CleanUIInventoryContextMenuSource then
                nativeFunction('client/ISUI/ISInventoryPaneContextMenu.lua','ISInventoryPaneContextMenu.wearItem = function(')
            end
            if options.pump then
                nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','ISWorldObjectContextMenu.onTakeFuelNew = function(')
                native('shared/TimedActions/ISTakeFuel.lua')
                return
            end
            native('client/TimedActions/ISGeneratorInfoAction.lua')
            for _,name in ipairs({'ISPlugGenerator','ISActivateGenerator','ISFixGenerator','ISAddFuel','ISTakeGenerator'})do
                native('shared/TimedActions/'..name..'.lua')
            end
        end})
    local e,p=f.env,f.player
    if options.restoration==false then p:getModData().P4TidyUpMeister.doNotReequip=true end
    e.require('PZSurvivorToolkit/ActionQueueTidyIntent')
    e.require('PZSurvivorToolkit/ActionQueueWorldScrap')
    e.Fluid={Petrol='Petrol'}
    e.IsoFlagType={collideW='collideW',collideN='collideN'}
    f.origin.has=function()return false end
    f.adjacent.has=function()return false end
    p.getX=function(self)return self:getSquare():getX()+.5 end;p.getY=function()return .5 end
    p.getCurrentSquare=p.getSquare
    p.isEquipped=function(self,item)return self.primary==item or self.secondary==item end
    p.isPrimaryHandItem=function(self,item)return self.primary==item end
    p.isSecondaryHandItem=function(self,item)return self.secondary==item end
    p.getWornItems=function()return {size=function()return 0 end,contains=function()return false end,getItem=function()end}end
    p.faceThisObject=function()end;p.shouldBeTurning=function()return false end
    p.stopOrTriggerSound=function()end
    local primary=not options.empty and f.tool(2501,'Base.Pen',f.inventory) or nil
    local secondary=not options.empty and f.tool(2502,'Base.Pencil',f.inventory) or nil
    local can=f.tool(2503,'Base.PetrolCan',options.held and f.inventory or f.source)
    local fluid={amount=options.amount or 10}
    fluid.getAmount=function(self)return self.amount end
    fluid.contains=function(self,kind)return kind==e.Fluid.Petrol and self.amount>0 end
    fluid.adjustAmount=function(self,value)self.amount=value end
    can.getFluidContainer=function()return fluid end
    can.syncItemFields=function()f.canSync=(f.canSync or 0)+1 end
    f.inventory.getFirstEvalRecurse=function(_,predicate)
        if (can.container==f.inventory or can.container==f.source)and predicate(can)then return can end
    end
    f.source.getFirstEvalRecurse=function(_,predicate)if can.container==f.source and predicate(can)then return can end end
    p.primary,p.secondary=options.held and can or primary,secondary
    local object={fuel=options.fuel or 20}
    object.getSquare=function()return options.world and f.adjacent or f.origin end
    object.getObjectIndex=function(self)return self.removed and -1 or 0 end
    object.getFuel=function(self)return self.fuel end
    object.getFuelPercentage=object.getFuel
    object.getMaxFuel=function()return 100 end
    object.setFuel=function(self,value)self.fuel=value;f.fuelWrites=(f.fuelWrites or 0)+1 end
    object.sync=function()f.generatorSync=(f.generatorSync or 0)+1 end
    f.options,f.can,f.fluid,f.object,f.primary,f.secondary=options,can,fluid,object,primary,secondary
    if options.pump then
        e.ZomboidGlobals={EquippedOrWornEncumbranceMultiplier=1}
        e.sendItemStats=function()end
        p.faceLocation=function()end
        p.getFreeInventoryCapacity=function()return 100 end
        p.hasFullInventory=function()return false end
        object.class='IsoObject'
        object.getPipedFuelAmount,object.setPipedFuelAmount=object.getFuel,object.setFuel
        fluid.getFreeCapacity=function(self)return 10-self.amount end
        fluid.getCapacity=function()return 10 end
        fluid.isEmpty=function(self)return self.amount==0 end
        fluid.isInputLocked=function()return false end
        fluid.addFluid=function(self,kind,value)assert(kind==e.Fluid.Petrol);self.amount=self.amount+value end
        assert(e.require('PZSurvivorToolkit/ActionQueuePumpRestoration').install())
        f.bodyType='ISTakeFuel'
        if options.multiple then
            local other=f.tool(2507,'Base.PetrolCan',f.source)
            local otherFluid=setmetatable({amount=3},{__index=fluid})
            other.getFluidContainer=function()return otherFluid end
            other.syncItemFields=function()end
            f.otherCan=other
            e.ISWorldObjectContextMenu.onTakeFuelNew(nil,object,{can,other},nil,0)
        else
            e.ISWorldObjectContextMenu.onTakeFuelNew(nil,object,nil,can,0)
        end
        return f
    end
    local path=ProjectRoot..'/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueGenerators.lua'
    local chunk=assert(loadfile(path));setfenv(chunk,e)
    local generators=chunk();generators.install()
    if options.deferred then
        local lead=f.book(2504,f.inventory)
        e.ISInventoryPaneContextMenu.readItem(lead,0)
    end
    local selection={can}
    if options.multiple then
        local other=f.tool(2507,'Base.PetrolCan',f.source)
        local otherFluid={amount=3,getAmount=function(self)return self.amount end,
            contains=function(self,kind)return kind==e.Fluid.Petrol and self.amount>0 end,
            adjustAmount=function(self,value)self.amount=value end}
        other.getFluidContainer=function()return otherFluid end;other.syncItemFields=function()end
        selection[2]=other;f.otherCan=other
    end
    if options.captureBatch then
        local scrap=e.PZSurvivorToolkit.ActionQueueWorldScrap
        local addAll=scrap.deviceFuelBatch
        scrap.deviceFuelBatch=function(callback,actor,target,binding,...)
            f.batchBinding=binding
            return addAll(callback,actor,target,binding,...)
        end
    end
    e.ISWorldObjectContextMenu.doAddFuelGenerator(nil,object,selection,nil,0)
    f.bodyType='ISAddFuel'
    return f
end
local function replaceCan(f,action)
    local old=f.can
    old.container=nil
    local canonical=f.tool(old:getID(),'Base.PetrolCan',f.inventory)
    local fluid={amount=f.fluid.amount,
        getAmount=function(self)return self.amount end,
        contains=function(self,kind)return kind==f.env.Fluid.Petrol and self.amount>0 end,
        adjustAmount=function(self,value)self.amount=value end}
    canonical.getFluidContainer=function()return fluid end
    canonical.syncItemFields=old.syncItemFields
    f.player.primary,action.petrol,f.can,f.fluid=canonical,canonical,canonical,fluid
    return fluid
end
local function acknowledgeStart(f,action)
    f.fuelTransaction=(f.fuelTransaction or 70)+1
    action.toolkitNativeTransaction,action.toolkitNativeKind=f.fuelTransaction,action.Type
    f.acknowledge(action,'started')
end
local function step(f)
    local action=assert(f.queue.current)
    if action.Type=='ISInventoryTransferAction'then f.advance(1000)end
    for attempt=1,3 do
        if not action:waitToStart()then break end
        if f.options.expire then f.advance(30001)end
        assert(attempt<3,'generator cleanup remained blocked: '..action.Type)
    end
    if action.Type=='ISWalkToTimedAction'then
        action.action.setPathfinding=function()end;action.action.setAllowedWhileDraggingCorpses=function()end
    end
    if f.options.rebindBefore and action.Type=='ISAddFuel' then
        local hand=f.player.primary
        action.fluidCont=replaceCan(f,action)
        f.player.primary=hand
    end
    f.start(action)
    if f.options.client then
        if action.Type=='ISInventoryTransferAction'then
            if action.transactionId~=0 then f.deliver(action)end
        elseif action.Type=='ISEquipWeaponAction'then
            assert(action:complete());f.acknowledge(action,'completed')
        elseif action.Type=='ISReadABook'then
            assert(action:complete()) -- Server effect of the independent reader.
        elseif action.Type=='ISUnequipAction'or action.Type=='ISAddFuel'then
            acknowledgeStart(f,action)
            assert(action:complete())
            if action.Type=='ISAddFuel'and f.options.rebind then replaceCan(f,action)end
            if not f.options.noDone then f.acknowledge(action,'completed')end
        end
    end
    f.dispatch(action,'perform')
end
local function drive(f,body)
    for _=1,50 do
        if not f.queue.current or body and f.queue.current.Type==f.bodyType then return end
        step(f)
    end
    error('fuel chain failed to settle: '..tostring(f.options.client)..'/'..tostring(f.options.editor)..'/'..tostring(f.options.empty)..' current='..tostring(f.queue.current and f.queue.current.Type))
end
-- The next Add All command must use the same verified producer as the click.
do
    local f=fixture({multiple=true,captureBatch=true})
    local binding=assert(f.batchBinding)
    local current,called=binding.current,false
    binding.current=function() called=true;return current() end
    local book=f.book(2508,f.inventory)
    f.env.ISInventoryPaneContextMenu.readItem(book,0)
    drive(f)
    assert(not called,'queued Add All invoked a replaced current hook')
    assert(not f.fuelWrites and #f.effects==0 and f.can.container==f.source and f.otherCan.container==f.source
        and f.player.readItem==book and f.player.readCount==1,'stale fuel producer borrowed a can or lost independent reading')
end
local function moveShelf(f)
    local shelf=f.source:getParent()
    local original,other=shelf:getSquare(),f.adjacent
    local current=other
    shelf.getSquare=function()return current end
    f.source.getSourceGrid=shelf.getSquare
    original.getObjects=function()return f.list(current==original and {shelf} or {})end
    other.getObjects=function()return f.list(current==other and {shelf} or {})end
    assert(original~=other and f.env.PZSurvivorToolkit.ActionQueueItemEditAdapters.worldContainer(f.source,f.player),
        'relocated shelf must still be a reachable container')
    return function()current=original end
end

local function beginMovedSource(client)
    -- Move before the queue begins the pickup. At waitToStart the lifecycle
    -- observer has already checked the shelf against the menu selection.
    local moved=fixture({client=client,world=true})
    local book=moved.book(2511,moved.inventory)
    moved.env.ISInventoryPaneContextMenu.readItem(book,0)
    local reader=moved.queue.queue[#moved.queue.queue]
    assert(reader.Type=='ISReadABook' and reader.item==book)
    local pickup
    for _,action in ipairs(moved.queue.queue)do
        if action.Type=='ISInventoryTransferAction' and action.item==moved.can
            and action.srcContainer==moved.source and action.destContainer==moved.inventory then
            pickup=action
            break
        end
    end
    assert(pickup and not pickup.action,'stock generator selection lost its queued world-container pickup')
    local restoreShelf=moveShelf(moved)
    for _=1,10 do
        if not moved.queue.current or moved.queue.current==pickup then break end
        step(moved)
    end
    assert(moved.queue.current==pickup and pickup:isValid(),'relocated shelf blocked native pickup')
    moved.advance(1000)
    assert(not pickup:waitToStart())
    moved.start(pickup)
    restoreShelf()
    return moved,pickup,reader,book
end

local function checkPickupReset(client)
    local f,pickup,reader=beginMovedSource(client)
    local q=f.queue
    q:resetQueue()
    local book=f.book(2512,f.inventory)
    f.env.ISInventoryPaneContextMenu.readItem(book,0)
    local current=q.current
    assert(current and current.item==book and current~=reader)
    -- The in-flight Host transfer can still arrive. The old completion
    -- must not restart its reader or advance the replacement queue.
    if client then f.deliver(pickup)end
    f.remove(pickup)
    q:onCompleted(pickup)
    q:tick()
    assert(q.current==current and #q.queue==1 and not reader.action and not f.player.readItem)
    drive(f)
    assert(f.player.readItem==book and f.player.readCount==1 and not f.fuelWrites
        and #f.effects==(client and 1 or 0),'late pickup completion disturbed the replacement queue')
end

local function checkChangedFuelGroup(client)
    local f,pickup,reader=beginMovedSource(client)
    local body=f.queue.queue[3]
    assert(body.Type=='ISAddFuel')
    body.onCompleteFunc=function()error('unexpected fuel callback')end
    if client then f.deliver(pickup)end
    f.dispatch(pickup,'perform')
    assert(not reader.action and not f.queue.current and not body.action and not f.fuelWrites,
        'changed fuel group was treated as safe to discard')
end

local function checkMovedSource(client)
    local moved,pickup,reader,book=beginMovedSource(client)
    if client then moved.deliver(pickup)end
    moved.dispatch(pickup,'perform')
    assert(moved.queue.current==reader and reader.action and moved.player.primary==moved.primary,
        'moved source discarded the original reader or equipped the can')
    drive(moved)
    assert(moved.player.readItem==book and moved.player.readCount==1,'lost or replayed independent reading')
    assert(moved.can.container==moved.inventory and #moved.effects==1,'stale pickup earned a return')
    assert(moved.object.fuel==20 and not moved.fuelWrites and moved.fluid.amount==10,
        'stale pickup authorized the dependent fuel action')

    -- A paid pickup can still fuel the generator. Recheck both the original
    -- shelf and later users after the loot list has been resolved.
    for _,change in ipairs({'before','moved','replaced','claimed','other'})do
        local late=fixture({client=client,world=true})
        local menu=late.env.ISInventoryPaneContextMenu
        local explicit,other
        if change=='claimed' or change=='other' then
            other=late.tool(2512,'Base.PetrolCan',late.inventory)
            menu.OnSecondWeapon({other},0)
            explicit=late.queue.queue[#late.queue.queue]
            assert(explicit.Type=='ISEquipWeaponAction' and explicit.item==other)
        end
        local nextBook=late.book(2511,late.inventory)
        menu.readItem(nextBook,0)
        drive(late,true)
        assert(late.queue.current.Type=='ISAddFuel' and late.player.primary==late.can)
        local checked=false
        if change=='before' then
            moveShelf(late)
        else
            local containers=menu.getContainers
            menu.getContainers=function(actor)
                local listed=containers(actor)
                if not checked and actor==late.player and actor.primary==late.primary then
                    checked=true
                    if change=='moved' then moveShelf(late)
                    elseif change=='replaced' then late.world.container={}
                    elseif change=='claimed' then explicit.item=late.can end
                end
                return listed
            end
        end
        drive(late)
        assert(change=='before' or checked,'return did not look up destination: '..change)
        assert(late.object.fuel==30 and late.fuelWrites==1 and late.fluid.amount==0,
            'late change affected fuel payment: '..change)
        local returned=change=='other'
        assert(late.can.container==(returned and late.source or late.inventory) and #late.effects==(returned and 2 or 1),
            'incorrect shelf return: '..change)
        assert(late.player.primary==late.primary and late.player.secondary==(change=='claimed' and late.can or other or late.secondary),
            'lost hand choice: '..change)
        assert(late.player.readItem==nextBook and late.player.readCount==1,'return disrupted independent reading')
    end
end

local function payPumpDose(f,can)
    local body=assert(f.queue.current)
    assert(body.Type=='ISTakeFuel' and body.petrolCan==can and body.unequip and f.player.secondary==can)
    -- PumpFuelSourceChecks covers the separate compiler correction for residual fuel at completion.
    f.start(body)
    if f.options.client then acknowledgeStart(f,body) end
    body:updateUse(1)
    if f.options.client then
        assert(body:complete())
        f.acknowledge(body,'completed')
    end
    f.dispatch(body,'perform')
end
-- Simulate a new inventory proxy arriving between the two native menu calls.
local function replaceSecondCan(replaced,kind)
    local selected=replaced.otherCan
    local selectedFluid=selected:getFluidContainer()
    replaced.source:DoRemoveItem(selected)
    local replacement=replaced.tool(selected:getID(),kind,replaced.source)
    local replacementFluid=setmetatable({amount=4},{__index=selectedFluid})
    replacement.getFluidContainer=function()return replacementFluid end
    replacement.syncItemFields=selected.syncItemFields
    return replacement,selectedFluid,replacementFluid
end
-- The first paid step has finished. The second menu must still own its
-- command and resolve the selected can through the real, carried bag.
local function checkNextCan(client,pump,change)
    local f=fixture({client=client,pump=pump,multiple=true,amount=pump and 0 or 10})
    local tail=f.book(2508,f.inventory)
    f.env.ISInventoryPaneContextMenu.readItem(tail,0)
    drive(f,true)
    if pump then payPumpDose(f,f.can) else step(f) end
    for _=1,20 do
        if not f.queue.current or f.queue.current.toolkitWorldOperation=='device'then break end
        step(f)
    end
    local nextStep=f.queue.current
    local fuel=pump and 10 or 30
    assert(nextStep and nextStep.toolkitWorldOperation=='device' and nextStep.toolkitWorldTarget==f.object
        and f.can.container==f.source and f.object.fuel==fuel,'expected another command after the first return')
    local function loseBag()
        -- A stale owner still points into the inventory after replacement.
        f.inventory:DoRemoveItem(f.bag)
        f.bag.getContainer=function()return f.inventory end
        f.createCarriedBag(f.bag:getID())
    end
    local checked=false
    if change=='removed' then
        f.object.removed=true
    elseif change=='lost-bag' then
        loseBag()
    else
        local getFluid=f.otherCan.getFluidContainer
        f.otherCan.getFluidContainer=function(...)
            f.otherCan.getFluidContainer=getFluid
            checked=true
            if change=='canceled' then
                f.env.PZSurvivorToolkit.ActionQueueOperations.invalidate(nextStep.toolkitQueueOperation)
            else
                loseBag()
            end
            return getFluid(...)
        end
    end
    drive(f,true)
    assert(change=='removed' or change=='lost-bag' or checked,'did not inspect the second can')
    assert(not f.queue.current or f.queue.current.Type~=f.bodyType, 'started '..f.bodyType..' after '..change)
    assert(f.otherCan.container==f.source and f.otherCan:getFluidContainer():getAmount()==3
        and #f.effects==2 and f.object.fuel==fuel and f.player.readItem==tail and f.player.readCount==1,
        f.bodyType..' borrowed a stale can or lost independent reading after '..change)
end
local function checkPump(client,editor)
    local f=fixture({pump=true,client=client,editor=editor,amount=0})
    local nativeReturn
    for _,action in ipairs(f.queue.queue) do
        if action.Type=='ISInventoryTransferAction' and action.item==f.can
            and action.srcContainer==f.inventory and action.destContainer==f.source then
            nativeReturn=action
        end
    end
    assert(nativeReturn,'single pump selection did not queue the stock return during the menu callback')
    local book=f.book(2510,f.inventory)
    f.env.ISInventoryPaneContextMenu.readItem(book,0)
    drive(f,true)
    payPumpDose(f,f.can)
    for _,pending in ipairs(f.queue.queue) do
        assert(pending.Type~='ISUnequipAction' or pending.item~=f.can,'duplicate pump release after grip restoration')
    end
    drive(f)
    assert(f.object.fuel==10 and f.fluid.amount==10 and f.can.container==f.source
        and f.player.primary==f.primary and f.player.secondary==f.secondary
        and f.player.readItem==book and f.player.readCount==1,'pump lost its can, prior grips or independent reader')
    assert(nativeReturn.action and nativeReturn.action:finished() and #f.effects==2,
        'single pump selection replaced or duplicated the stock return')

    local batch=fixture({pump=true,client=client,editor=editor,amount=0,multiple=true})
    local tail=batch.book(2510,batch.inventory)
    batch.env.ISInventoryPaneContextMenu.readItem(tail,0)
    drive(batch,true)
    assert(batch.otherCan.container==batch.source,'Fill All picked up the second can before filling the first')
    local refused=false
    batch.source.hasRoomFor=function(_,actor,item)
        if item==batch.can and batch.fluid.amount==10 then
            refused=true
            return false
        end
        return true
    end
    payPumpDose(batch,batch.can)
    drive(batch,true)
    assert(refused and batch.fluid.amount==10 and batch.object.fuel==10
        and batch.can.container==batch.inventory and not batch.player.readCount,
        'Fill All lost the first paid can or ran the independent tail before the second dose')
    payPumpDose(batch,batch.otherCan)
    drive(batch)
    assert(batch.object.fuel==3 and batch.otherCan:getFluidContainer():getAmount()==10
        and batch.can.container==batch.inventory and batch.otherCan.container==batch.source,
        'Fill All lost fuel or a can after the first return was refused')
    assert(#batch.effects==3 and batch.effects[3].item==batch.otherCan and batch.effects[3].destination==batch.source
        and batch.player.primary==batch.primary and batch.player.secondary==batch.secondary
        and batch.player.readItem==tail and batch.player.readCount==1,
        'Fill All duplicated a transfer, lost prior grips or displaced the independent tail')
end
for _,client in ipairs({false,true})do
for _,editor in ipairs({false,true})do
    checkPump(client,editor)
for _,empty in ipairs({false,true})do
    local f=fixture({client=client,editor=editor,empty=empty})
    drive(f,true)
    assert(f.queue.current.Type=='ISAddFuel'and f.can.container==f.inventory and f.player.primary==f.can,
        'generator preparation lost native can pickup/equip')
    local state=assert(f.env.PZSurvivorToolkit.ActionQueueSettlement.operationState(f.queue.current))
    assert(#state.borrowings==1 and state.borrowings[1].state=='active','generator can did not earn a shared loan')
    drive(f)
    assert(f.object.fuel==30 and f.fluid.amount==0 and f.canSync==1 and f.generatorSync==1
        and f.fuelWrites==1 and f.can.container==f.source and f.player.primary==f.primary
        and f.player.secondary==f.secondary and #f.effects==2,'generator payment or exact can/grip restoration differs')
end
end
end
for _,client in ipairs({false,true})do
    local pump=fixture({pump=true,client=client,amount=0,multiple=true})
    drive(pump,true)
    local replacement,originalFluid,currentFluid=replaceSecondCan(pump,'Base.PetrolCan')
    payPumpDose(pump,pump.can)
    drive(pump,true)
    if client then payPumpDose(pump,replacement) end
    drive(pump)
    assert(originalFluid.amount==3 and currentFluid.amount==(client and 10 or 4)
        and pump.object.fuel==(client and 4 or 10) and replacement.container==pump.source
        and #pump.effects==(client and 4 or 2) and pump.player.secondary==pump.secondary,
        'Fill All used a stale can, accepted a replacement in SP or lost the return')

    local deferred=fixture({client=client,deferred=true})
    drive(deferred)
    assert(deferred.object.fuel==30 and deferred.can.container==deferred.source
        and deferred.player.primary==deferred.primary,'deferred generator producer did not use shared restoration')
    local disabled=fixture({client=client,restoration=false})
    local body
    for _,action in ipairs(disabled.queue.queue)do if action.Type=='ISAddFuel'then body=action end end
    assert(body,'disabled restoration lost the native generator body')
    drive(disabled)
    local state=disabled.env.PZSurvivorToolkit.ActionQueueSettlement.operationState(body)
    assert(disabled.object.fuel==30 and disabled.fluid.amount==0 and disabled.canSync==1
        and disabled.generatorSync==1 and disabled.fuelWrites==1 and #disabled.effects==1
        and disabled.can.container==disabled.inventory and disabled.player.primary==disabled.can
        and disabled.player.secondary==disabled.secondary and (not state or #state.borrowings==0),
        'disabled personal restoration changed native fuel payment or acquired can cleanup')
    local changed=fixture({client=client})
    drive(changed,true);step(changed)
    changed.object.fuel=31
    local cleanup=assert(changed.queue.current)
    assert(cleanup:waitToStart(),'unpaired generator result earned cleanup')
    changed.options.expire=true;changed.advance(30001);drive(changed)
    assert(changed.can.container==changed.inventory and changed.player.primary==changed.can
        and changed.fuelWrites==1,'unpaired result returned the can or replayed native fuel')
    local held=fixture({client=client,held=true})
    drive(held)
    assert(held.object.fuel==30 and held.can.container==held.inventory and held.player.primary==held.can,
        'an already held can acquired a return debt')
    local full=fixture({client=client,fuel=98})
    drive(full)
    assert(full.object.fuel==100 and full.fluid.amount==8 and full.can.container==full.source
        and full.player.primary==full.primary and full.fuelWrites==1,'full generator changed native capped dose or return')
    local world=fixture({client=client,world=true})
    drive(world)
    assert(world.object.fuel==30 and world.can.container==world.source and world.player.primary==world.primary,
        'direct world-container can lost its shared source return')

    checkMovedSource(client)
    checkPickupReset(client)
    checkChangedFuelGroup(client)

    for _,editor in ipairs({false,true})do
        local multiple=fixture({client=client,editor=editor,multiple=true})
        drive(multiple,true)
        assert(multiple.queue.current.petrol==multiple.can and multiple.otherCan.container==multiple.source,
            'Add All borrowed the next can before paying for the first')
        step(multiple);drive(multiple,true)
        assert(multiple.queue.current.petrol==multiple.otherCan and multiple.can.container==multiple.source
            and multiple.fluid.amount==0 and multiple.object.fuel==30,
            'Add All did not finish payment and return before the next body')
        drive(multiple)
        assert(multiple.object.fuel==33 and multiple.can.container==multiple.source
            and multiple.otherCan.container==multiple.source and multiple.player.primary==multiple.primary,
            'Add All lost a can, the original hand or the exact paid fuel')
    end
    local heldBatch=fixture({client=client,multiple=true,held=true})
    drive(heldBatch)
    assert(heldBatch.object.fuel==33 and heldBatch.can.container==heldBatch.inventory
        and heldBatch.otherCan.container==heldBatch.source and heldBatch.player.primary==heldBatch.can,
        'Add All did not continue after an already-held can with no borrowed equipment')
    local fullBatch=fixture({client=client,multiple=true,fuel=90})
    drive(fullBatch)
    assert(fullBatch.object.fuel==100 and fullBatch.can.container==fullBatch.source
        and fullBatch.otherCan.container==fullBatch.source and fullBatch.otherCan:getFluidContainer():getAmount()==3
        and fullBatch.fuelWrites==1,'Add All touched a second can after the generator filled')
    local noRoom=fixture({client=client,multiple=true})
    drive(noRoom,true)
    noRoom.source.room=false
    step(noRoom);drive(noRoom,true)
    assert(noRoom.object.fuel==30 and noRoom.can.container==noRoom.inventory
        and noRoom.queue.current.petrol==noRoom.otherCan,
        'Refused return removed the paid fuel or the remaining batch')
    noRoom.source.room=true
    drive(noRoom)
    assert(noRoom.object.fuel==33 and noRoom.can.container==noRoom.inventory
        and noRoom.otherCan.container==noRoom.source and noRoom.player.primary==noRoom.primary,
        'The next paid can did not return after the prior capacity refusal')
    local moved=fixture({client=client,multiple=true})
    drive(moved,true);moved.otherCan.container=moved.inventory;step(moved);drive(moved)
    assert(moved.object.fuel==30 and moved.otherCan.container==moved.inventory
        and moved.otherCan:getFluidContainer():getAmount()==3,
        'Add All followed a can explicitly moved from the captured source')
    local replacementTypes=client and {'Base.PetrolCan','Base.WaterBottle'} or {'Base.PetrolCan'}
    for _,kind in ipairs(replacementTypes)do
        local replaced=fixture({client=client,multiple=true})
        drive(replaced,true)
        local replacement,selectedFluid,replacementFluid=replaceSecondCan(replaced,kind)
        drive(replaced)
        local acceptsReplica=client and kind==replaced.otherCan:getFullType()
        assert(replaced.object.fuel==(acceptsReplica and 34 or 30)
            and replacementFluid.amount==(acceptsReplica and 0 or 4) and selectedFluid.amount==3
            and #replaced.effects==(acceptsReplica and 4 or 2) and replacement.container==replaced.source,
            'Add All mishandled the replacement in the captured source: client='..tostring(client)..' type='..kind)
    end
    checkNextCan(client,false,'removed')
    checkNextCan(client,true,'canceled')
    checkNextCan(client,false,'lost-bag')
    checkNextCan(client,true,'lost-during-selection')
    local stopped=fixture({client=client,multiple=true})
    stopped.env.PZSurvivorToolkit.Settings.forceReequip=function()return false end
    drive(stopped,true)
    local body=stopped.queue.current
    stopped.start(body)
    if client then
        body.toolkitNativeTransaction,body.toolkitNativeKind=73,body.Type
        stopped.acknowledge(body,'started')
    end
    body:forceStop();stopped.stop(body);drive(stopped)
    assert(stopped.object.fuel==20 and stopped.fluid.amount==10 and stopped.fuelWrites==nil
        and stopped.can.container==stopped.inventory and stopped.player.primary==stopped.can
        and stopped.otherCan.container==stopped.source,
        'interrupted generator action paid fuel or earned ordinary automatic cleanup')
end
local rebound=fixture({client=true,rebind=true})
drive(rebound)
assert(rebound.object.fuel==30 and rebound.fluid.amount==0 and rebound.can.container==rebound.source
    and rebound.player.primary==rebound.primary and rebound.player.secondary==rebound.secondary,
    'canonical Host petrol proxy lost its paid can/grip restoration')
local preStartReplica=fixture({client=true,rebindBefore=true})
drive(preStartReplica)
assert(preStartReplica.object.fuel==30 and preStartReplica.fluid.amount==0
    and preStartReplica.can.container==preStartReplica.source and preStartReplica.player.primary==preStartReplica.primary,
    'Host pickup replaced the can wrapper before native Started and lost restoration')
local noDone=fixture({client=true,noDone=true})
drive(noDone,true);step(noDone)
assert(noDone.queue.current:waitToStart(),'Host client perform/state without native Done released generator cleanup')
noDone.options.expire=true;noDone.advance(30001);drive(noDone)
assert(noDone.object.fuel==30 and noDone.can.container==noDone.inventory and noDone.player.primary==noDone.can,
    'missing native Done earned generator cleanup')
for _,client in ipairs({false,true})do
    for _,sameCan in ipairs({false,true})do
        local f=fixture({client=client})
        if not sameCan then drive(f,true)end
        local choice=sameCan and f.can or f.tool(2505,'Base.Spoon',f.inventory)
        f.env.ISInventoryPaneContextMenu.OnPrimaryWeapon({choice},0)
        local explicit=f.queue.queue[#f.queue.queue]
        local tail=f.book(2506,f.inventory)
        f.env.ISInventoryPaneContextMenu.readItem(tail,0)
        drive(f)
        assert(f.player.primary==choice and f.player.secondary==f.secondary and f.fuelWrites==1
            and f.can.container==(sameCan and f.inventory or f.source),
            'generator cleanup replaced explicit hand choice or returned its selected can')
        if not client then assert(f.player.readCount==1,'generator cleanup lost independent reading tail')end
        assert(explicit.item==choice,'explicit generator hand action retargeted')
    end
end
print('Pump and generator fuel restoration passed: stock SP/Host producer, exact fuel/can payment, shared loan/grips, deferred dispatch and refusal.')
if TestCoverage then TestCoverage('source-contract','passed')end
