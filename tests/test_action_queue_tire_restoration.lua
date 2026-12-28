-- Execute unchanged B42 tire producers/bodies with the shared Queue and
-- Settlement. Java inventory, wheel state and Host delivery are explicit doubles.
if not NativeActionRoot then
    if TestCoverage then TestCoverage('source-contract','skipped','Tire restoration requires installed game Lua.') end
    return
end
local create=assert(loadfile(ProjectRoot..'/tests/support/borrowing_composition.lua'))()
local checks=assert(loadfile(ProjectRoot..'/tests/native_queue/support/QueueScenarioChecks.lua'))()
local function fixture(options)
    options=options or {}
    local f=create(options.client,{p4=false,carried=true,queue=options.editor~=false,
        cleanUISelectorSource=CleanUIInventoryPaneSource,cleanUIContextSource=CleanUIInventoryContextMenuSource,
        beforeQueueLoad=function(e,native,nativeFunction)
            e.triggerEvent=function()end;e.sendEquip=function()end
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','function predicateNotBroken(')
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','function ISWorldObjectContextMenu.transferIfNeeded(')
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','ISWorldObjectContextMenu.equip = function(')
            if not CleanUIInventoryContextMenuSource then
                nativeFunction('client/ISUI/ISInventoryPaneContextMenu.lua','ISInventoryPaneContextMenu.wearItem = function(')
            end
            native('client/Vehicles/TimedActions/ISPathFindAction.lua')
            native('shared/Vehicles/TimedActions/ISInflateTire.lua')
            native('shared/Vehicles/TimedActions/ISDeflateTire.lua')
            e.ISVehiclePartMenu={}
            nativeFunction('client/Vehicles/ISUI/ISVehiclePartMenu.lua','function ISVehiclePartMenu.onInflateTire(')
            nativeFunction('client/Vehicles/ISUI/ISVehiclePartMenu.lua','function ISVehiclePartMenu.onDeflateTire(')
            e.ISMoveableSpriteProps={}
        end})
    local e,p=f.env,f.player
    e.require('PZSurvivorToolkit/ActionQueueTidyIntent')
    e.require('PZSurvivorToolkit/ActionQueueWorldScrap')
    e.PZSurvivorToolkit.Settings.forceReequip=function()return options.force==true end
    local primary=not options.empty and f.tool(2401,'Base.Pen',f.inventory) or nil
    local secondary=not options.empty and f.tool(2402,'Base.Pencil',f.inventory) or nil
    local pumpSource=(options.held or options.manualPrimary=='root') and f.inventory or f.source
    local pump=f.tool(2403,'Base.TirePump',pumpSource)
    p.primary,p.secondary=options.held and pump or primary,secondary
    p.isEquipped=function(self,item)return self.primary==item or self.secondary==item end
    p.getWornItems=function()return {size=function()return 0 end,contains=function()return false end,getItem=function()end}end
    p.faceThisObject=function()end
    p.getPathFindBehavior2=function()return {pathToVehicleArea=function()end,cancel=function()end}end
    local contains=f.inventory.contains
    f.inventory.contains=function(self,item,recurse)
        if type(item)=='string' then return item=='TirePump' and (pump.container==f.inventory or recurse and pump.container==f.source)end
        return contains(self,item)
    end
    f.inventory.getFirstTypeEvalRecurse=function(_,kind,predicate)
        if kind=='TirePump' and (pump.container==f.inventory or pump.container==f.source) and predicate(pump) then return pump end
    end
    local vehicle={}
    local tire={}
    local part={amount=options.pressure or 20,capacity=30,tire=tire}
    part.getVehicle=function()return vehicle end;part.getArea=function()return 'TireFrontLeft'end
    part.getId=part.getArea;part.getWheelIndex=function()return 0 end
    part.getInventoryItem=function(self)return self.tire end
    part.getContainerContentAmount=function(self)return self.amount end
    part.getContainerCapacity=function(self)return self.capacity end
    part.getContainerContentType=function()return 'Air'end
    part.setContainerContentAmount=function(self,amount,force,sync)
        assert(force==true and sync==true);self.amount=amount;f.pressureWrites=(f.pressureWrites or 0)+1
    end
    vehicle.getPartById=function(_,id)if id==part:getId()then return part end end
    vehicle.setTireInflation=function(_,index,value)
        assert(index==0 and value==part.amount/part.capacity);f.inflation=value
    end
    vehicle.transmitPartModData=function(_,value)assert(value==part)end
    vehicle.getSquare=function()return f.origin end
    local restoration=e.require('PZSurvivorToolkit/ActionQueueTireRestoration')
    local originalInflate=e.ISVehiclePartMenu.onInflateTire
    local originalDeflate=e.ISVehiclePartMenu.onDeflateTire
    assert(restoration.install()==true,'tire restoration did not bind')
    assert(e.ISVehiclePartMenu.onDeflateTire==originalDeflate,'deflation acquired equipment restoration')
    assert(e.ISVehiclePartMenu.onInflateTire~=originalInflate,'stock inflation producer did not bind')
    if options.manualPrimary then
        if options.manualPrimary=='bag' then
            local bag=f.bag
            p.getClothingItem_Back=function()return bag end
            p.getWornItems=function()return {size=function()return 1 end,
                contains=function(_,item)return item==bag end,
                getItem=function(_,slot)if slot==0 then return bag end end}end
            p.isEquippedClothing=function(_,item)return item==bag end
        end
        f.manualPickup,f.manualEquip=f.queueManualEquip(pump)
        assert((f.manualPickup~=nil)==(options.manualPrimary=='bag') and p.primary==primary)
        if options.changeGrip then
            f.priorChoice=f.tool(2404,'Base.Spoon',f.inventory)
            e.ISInventoryPaneContextMenu.OnPrimaryWeapon({f.priorChoice},0)
        end
    end
    local bodyType=options.deflate and 'ISDeflateTire' or 'ISInflateTire'
    e.ISVehiclePartMenu[options.deflate and 'onDeflateTire' or 'onInflateTire'](p,part)
    local body
    for _,action in ipairs(f.queue.queue) do if action.Type==bodyType then body=action end end
    assert(body and body.part==part and body.vehicle==vehicle,'stock tire producer lost exact target')
    assert(body.psiStart==(options.pressure or 20) and body.psiTarget==(options.deflate and 0 or options.pressure==30 and 35 or 30),
        'stock tire pressure target changed')
    assert(body.maxTime==(options.deflate and body.psiStart*50 or math.ceil(body.psiTarget-body.psiStart)*100),
        'stock tire duration changed')
    if options.deflate then
        assert(#f.queue.queue==2 and f.queue.queue[1].Type=='ISPathFindAction' and body.item==nil,
            'deflation queued pickup/equipment/cleanup work')
    else assert(body.item==pump,'inflation substituted the selected pump')end
    f.body,f.pump,f.part,f.primary,f.secondary=body,pump,part,primary,secondary
    f.initialPrimary,f.initialSecondary=p.primary,p.secondary
    f.options=options
    return f
end

local function step(f,afterStart)
    local action=assert(f.queue.current)
    if action.Type=='ISInventoryTransferAction' then f.advance(1000) end
    for attempt=1,3 do
        if not action:waitToStart() then break end
        assert(attempt<3,'native tire command remained blocked: '..action.Type..' client='..tostring(f.options.client)..' empty='..tostring(f.options.empty))
    end
    if action.Type=='ISPathFindAction' then
        action.action.setPathfinding=function()end;action.action.setAllowedWhileDraggingCorpses=function()end
    end
    if action.Type=='ISEquipWeaponAction' then
        assert(not action:isAlreadyEquipped(),'native equip would reject a redundant tire hand request and clear its tail')
    end
    f.start(action)
    if afterStart then afterStart(action) end
    if f.options.client then
        if action.Type=='ISInventoryTransferAction' then
            if action.transactionId~=0 then f.deliver(action) end
        elseif action.Type=='ISEquipWeaponAction' then
            assert(action:complete())
            -- A Host equipment update may clear the other client grip before
            -- its independently owned restoration action arrives.
            if f.options.clearSecondary and action.primary and action.item==f.primary then f.player.secondary=nil end
            f.acknowledge(action,'completed')
        elseif action.Type=='ISUnequipAction' then
            action.toolkitNativeTransaction,action.toolkitNativeKind=62,action.Type
            f.acknowledge(action,'started');assert(action:complete());f.acknowledge(action,'completed')
        elseif action==f.body or action==f.nextBody then
            action.toolkitNativeTransaction,action.toolkitNativeKind=action==f.body and 61 or 63,action.Type
            f.acknowledge(action,'started')
            if f.options.rebind then
                -- Model canonical Host proxy replacement after Started, while
                -- retaining the same paid root ID/type and queued body field.
                local old=f.pump
                old.container=nil
                local canonical=f.tool(old:getID(),'Base.TirePump',f.inventory)
                f.player.primary,action.item,f.pump=canonical,canonical,canonical
            end
            assert(action:complete())
            f.acknowledge(action,'completed')
        end
    end
    f.dispatch(action,'perform')
    f.finishedActions=f.finishedActions or {}
    f.finishedActions[action]=true
end

local function drive(f,stop)
    for _=1,40 do if not f.queue.current or f.queue.current==stop then return end;step(f) end
    error('native tire chain failed to settle')
end

for _,clientMode in ipairs({'off','on'}) do
    local client=clientMode=='on'
for _,editorMode in ipairs({'off','on'}) do
    local editor=editorMode=='on'
for _,emptyMode in ipairs({'off','on'}) do
    local empty=emptyMode=='on'
    local f=fixture({client=client,editor=editor,empty=empty})
    drive(f,f.body)
    assert(f.queue.current==f.body and f.pump.container==f.inventory and f.player.primary==f.pump
        and f.player.secondary==f.secondary and #f.effects==1,
        'inflation preparation must earn the exact bag pump and replace only primary')
    local state=assert(f.env.PZSurvivorToolkit.ActionQueueSettlement.operationState(f.body))
    assert(#state.borrowings==1 and state.borrowings[1].state=='active','pump pickup did not earn one shared loan')
    drive(f)
    assert(f.part.amount==30 and f.pressureWrites==1 and f.pump.container==f.source and #f.effects==2
        and f.player.primary==f.primary and f.player.secondary==f.secondary,
        'inflation must pay exact pressure once, restore hands and return pump once: client='..tostring(client)
            ..' editor='..tostring(editor)..' empty='..tostring(empty)..' psi='..tostring(f.part.amount)
            ..' writes='..tostring(f.pressureWrites)..' effects='..#f.effects
            ..' source='..tostring(f.pump.container==f.source)..' primary='..tostring(f.player.primary==f.primary))
    state=assert(f.env.PZSurvivorToolkit.ActionQueueSettlement.operationState(f.body))
    assert(state.borrowings[1].state=='completed','pump loan remained unpaid')
    f.queue:tick();assert(#f.effects==2,'idle queue replayed a pump return')
end
end
    local f=fixture({client=client,deflate=true,empty=true})
    drive(f)
    assert(f.part.amount==0 and f.pressureWrites==1 and f.player.primary==nil and f.player.secondary==nil
        and f.pump.container==f.source and #f.effects==0,'bare-hand deflation changed hands or inventory')
    local held=fixture({client=client,held=true,pressure=30})
    drive(held)
    assert(held.part.amount==35 and held.pump.container==held.inventory and held.player.primary==held.pump
        and held.player.secondary==held.secondary and #held.effects==0,'held pump/overinflation created a borrowed return')
    local stopped=fixture({client=client})
    drive(stopped,stopped.body)
    stopped.start(stopped.body)
    if client then
        stopped.body.toolkitNativeTransaction,stopped.body.toolkitNativeKind=63,stopped.body.Type
        stopped.acknowledge(stopped.body,'started')
    end
    stopped.body.action.getJobDelta=function()return .5 end
    stopped.body:update()
    assert(stopped.part.amount==25,'native incremental tire pressure was not retained')
    stopped.body:forceStop();stopped.stop(stopped.body)
    drive(stopped)
    assert(stopped.part.amount==25 and stopped.pressureWrites==1 and stopped.pump.container==stopped.inventory
        and stopped.player.primary==stopped.pump and stopped.player.secondary==stopped.secondary
        and #stopped.effects==1,'ordinary interruption replayed inflation or returned an unpaid pump')
    local refused=fixture({client=client})
    local tail=refused.book(2404,refused.inventory)
    refused.env.ISInventoryPaneContextMenu.readItem(tail,0)
    drive(refused,refused.body);step(refused)
    refused.part.amount=22 -- Model a conflicting authoritative pressure result after native Done.
    local cleanup=assert(refused.queue.current)
    assert(cleanup.Type=='ISQueueActionsAction' and cleanup:waitToStart() and cleanup:waitToStart(),
        'unconfirmed tire result released paid cleanup immediately')
    refused.advance(30001);drive(refused)
    assert(refused.part.amount==22 and refused.pressureWrites==1 and refused.pump.container==refused.inventory
        and refused.player.primary==refused.pump and refused.player.secondary==refused.secondary
        and #refused.effects==1,'unconfirmed pressure result earned a return or replayed pressure work')
    if not client then assert(refused.player.readCount==1,'tire refusal discarded its independent tail')end
end
local replicated=fixture({client=true,clearSecondary=true,rebind=true})
drive(replicated)
assert(replicated.part.amount==30 and replicated.pump.container==replicated.source and #replicated.effects==2
    and replicated.player.primary==replicated.primary and replicated.player.secondary==replicated.secondary,
    'Host canonical pump/secondary equipment delivery lost exact restoration')
for _,clientMode in ipairs({'off','on'}) do
    local client=clientMode=='on'
for _,editorMode in ipairs({'off','on'}) do
    local editor=editorMode=='on'
for _,choice in ipairs({'new-primary','same-pump-before-fetch'}) do
    local f=fixture({client=client,editor=editor})
    if choice=='new-primary' then drive(f,f.body) end
    local selected=choice=='new-primary' and f.tool(2405,'Base.Spoon',f.inventory) or f.pump
    if choice=='same-pump-before-fetch' then assert(f.pump.container==f.source,'same-pump choice must precede its fetch')end
    f.env.ISInventoryPaneContextMenu.OnPrimaryWeapon({selected},0)
    local explicit=f.queue.queue[#f.queue.queue]
    assert(explicit.Type=='ISEquipWeaponAction' and explicit.item==selected,'explicit tire hand choice lost its native action')
    local tail=f.book(2406,f.inventory)
    f.env.ISInventoryPaneContextMenu.readItem(tail,0)
    local tailAction=f.queue.queue[#f.queue.queue]
    if choice=='same-pump-before-fetch' then
        drive(f,f.body)
        assert(explicit:isAlreadyEquipped() and explicit:complete()==false,
            'stock redundant-equip rejection changed; requalify the temporary-grip release')
    end
    drive(f)
    assert(f.part.amount==30 and f.pressureWrites==1 and f.player.primary==selected and f.player.secondary==f.secondary,
        'tire cleanup replaced explicit hand intent or replayed pressure work: '..choice)
    local keep=choice=='same-pump-before-fetch'
    assert(f.pump.container==(keep and f.inventory or f.source) and #f.effects==(keep and 1 or 2),
        'explicit tire hand choice lost its exact pump location or duplicated a transfer')
    assert(f.finishedActions[explicit] and f.finishedActions[tailAction],
        'explicit tire hand choice discarded its independent native tail')
    if not client then assert(f.player.readCount==1,'explicit tire hand choice discarded its independent tail')end
end
end
end
-- The manual menu queues first while the pump and hands are still unchanged.
local function manualBeforeInflation(client,editor,pumpSource,changeGrip)
    local f=fixture({client=client,editor=editor,manualPrimary=pumpSource,changeGrip=changeGrip})
    f.env.ISInventoryPaneContextMenu.readItem(f.book(2406,f.inventory),0)
    local tail=assert(f.queue.queue[#f.queue.queue])
    local pickups,equips,bodies=0,0,0
    local context=' (client='..tostring(client)..', editor='..tostring(editor)..', source='..pumpSource..')'
    for _=1,40 do
        if not f.queue.current then break end
        step(f,function(action)
            if action.item==f.pump and action.Type=='ISInventoryTransferAction' then
                assert(action==f.manualPickup,'inflation allocated a redundant pump transfer'..context)
                pickups=pickups+1
            elseif action.item==f.pump and action.Type=='ISEquipWeaponAction' then
                equips=equips+1
                assert(equips>1 or action==f.manualEquip,'manual pump equip was replaced'..context)
            elseif action==f.body then
                bodies=bodies+1
                assert(f.player.primary==f.pump and f.player.secondary==f.secondary)
            elseif action==tail and client then
                assert(action:complete())
            end
        end)
    end
    local expectedMoves=pumpSource=='bag' and 1 or 0
    assert(pickups==expectedMoves and #f.effects==expectedMoves and f.pump.container==f.inventory,
        'inflation duplicated or returned a manual pump transfer'..context)
    assert(equips==(changeGrip and 2 or 1) and f.finishedActions[f.manualEquip]
        and f.player.primary==(f.priorChoice or f.pump) and f.player.secondary==f.secondary,
        'inflation lost the manual grip or its required restoration'..context)
    assert(bodies==1 and f.part.amount==f.body.psiTarget and f.pressureWrites==1,
        'manual pump preparation changed the exact native inflation'..context)
    assert(not f.queue.current and f.finishedActions[tail] and f.player.readCount==1,
        'manual pump preparation lost the independent tail'..context)
end
for _,client in ipairs({false,true})do
    for _,editor in ipairs({false,true})do
        manualBeforeInflation(client,editor,'bag')
        manualBeforeInflation(client,editor,'root')
        manualBeforeInflation(client,editor,'bag',true)
    end
end

-- The second menu sees the pump already in the primary hand. Stock queues
-- only a path and inflation. Early hand restoration then leaves it in the root.
local function adjacent(client,editor,variant)
    local f=fixture({client=client,editor=editor})
    drive(f,f.body)
    local first,vehicle=f.part,f.part:getVehicle()
    local second={amount=23,tire={}}
    for k,v in pairs(first)do if not second[k]then second[k]=v end end
    second.getArea=function()return 'TireFrontRight'end
    second.getId=second.getArea
    second.getWheelIndex=function()return 1 end
    local find=vehicle.getPartById
    vehicle.getPartById=function(self,id)
        if id==second:getId()then return second end
        return find(self,id)
    end
    vehicle.transmitPartModData=function(_,part)assert(part==first or part==second)end
    vehicle.setTireInflation=function(_,index,value)
        local part=index==0 and first or second
        assert(index==part:getWheelIndex() and value==part.amount/part.capacity)
    end
    assert(f.player.primary==f.pump and f.pump.container==f.inventory)
    local rows=f.queue.queue
    local offset=#rows
    f.env.ISVehiclePartMenu.onInflateTire(f.player,second)
    local approach,body=rows[offset+1],rows[offset+2]
    assert(approach and approach.Type=='ISPathFindAction' and body and body.Type=='ISInflateTire'
        and body.part==second and body.item==f.pump and body.psiStart==23 and body.psiTarget==30)
    if variant=='removed' then
        assert(table.remove(rows,offset+2)==body)
    elseif variant=='replaced' then second.tire={}
    elseif variant=='missing' then second.tire=nil
    elseif variant=='pressure' then second.amount=24
    elseif variant=='area' then second.getArea=function()return 'TireRearRight'end
    elseif variant=='path' then approach.goal[3]=first:getArea()
    elseif variant=='pump' then body.item=f.tool(2404,'Base.TirePump',f.inventory) end
    f.nextBody=body
    f.env.ISInventoryPaneContextMenu.readItem(f.book(2405,f.inventory),0)
    local tail=rows[#rows]
    if editor and not variant then
        local toolkit=f.env.PZSurvivorToolkit
        assert(f.queue.current==f.body and not approach.action and not body.action and tail.Type=='ISReadABook')
        checks.deniedMove(f.queue,toolkit.ActionQueue,toolkit.ActionQueuePolicy,body,f.body,false,'edit_unknown')
    end
    local start=second.amount
    local removed=variant=='removed' or variant=='late-removed'
    if variant=='late-removed' then
        step(f) -- Finish the first tire, then expand its return command.
        step(f,function(action)
            assert(action.Type=='ISQueueActionsAction' and not approach.action)
            assert(table.remove(rows,f.queue:indexOf(body))==body)
        end)
    end
    drive(f,approach)
    assert(f.queue.current==approach and first.amount==30 and second.amount==start and f.pressureWrites==1)
    if variant and variant~='stopped' then
        -- A pending reference still protects the pump from transfer. It
        -- cannot retain the grip if the next use no longer matches.
        local referenced=not removed and variant~='pump'
        assert(f.pump.container==(referenced and f.inventory or f.source)
            and f.player.primary==f.primary and #f.effects==(referenced and 1 or 2),
            'an unqualified second tire changed the ordinary cleanup: '..variant)
        if removed then
            drive(f)
            assert(f.finishedActions[tail] and f.pressureWrites==1 and #f.effects==2)
        end
        return
    end
    assert(f.pump.container==f.inventory and f.player.primary==f.pump and #f.effects==1,
        'the pump left the hand before the approach to the second tire')
    if variant=='stopped' then
        local e=f.env
        approach.action.setPathfinding=function()end
        approach.action.setAllowedWhileDraggingCorpses=function()end
        f.start(approach)
        e.BehaviorResult={Failed='failed',Succeeded='succeeded'}
        f.player.pressedCancelAction=function()return false end
        f.player.getPathFindBehavior2=function()
            return {update=function()return e.BehaviorResult.Failed end,cancel=function()end}
        end
        approach:update()
        f.stop(approach,true)
        f.queue:tick()
        assert(not f.queue.current and #rows==0 and not f.finishedActions[body] and not f.finishedActions[tail])
        assert(f.pump.container==f.inventory and f.player.primary==f.pump and #f.effects==1
            and second.amount==start and f.pressureWrites==1,'a full path reset started an unwanted return')
        return
    end
    drive(f,body)
    assert(f.queue.current==body and f.player.primary==body.item and f.pump.container==f.inventory)
    drive(f)
    assert(second.amount==30 and f.pressureWrites==2 and f.pump.container==f.source and #f.effects==2
        and f.player.primary==f.primary and f.player.secondary==f.secondary and f.finishedActions[tail],
        'the pump did not return after the second tire or independent work was lost')
end

for _,client in ipairs({false,true})do
    for _,editor in ipairs({false,true})do
        adjacent(client,editor)
        adjacent(client,editor,'stopped')
        adjacent(client,editor,'removed')
        adjacent(client,editor,'late-removed')
    end
end
for _,variant in ipairs({'replaced','missing','pressure','area','path','pump'})do adjacent(true,true,variant)end

-- Run/walk Stop clears the native tail and retains the prepared pump grip.
-- Host cancellation confirmation is separate from the server's final partial
-- pressure write; neither authorizes automatic bag or grip restoration.
local function interrupted(client,editor,force,scenario)
    local f=fixture({client=client,editor=editor,force=force,empty=scenario=='empty',clearSecondary=client})
    local e,p,body=f.env,f.player,f.body
    local tail=f.book(2410,f.inventory)
    e.ISInventoryPaneContextMenu.readItem(tail,0)
    local tailAction=f.queue.queue[#f.queue.queue]
    drive(f,body)
    f.start(body)
    e.PZSurvivorToolkit.ActionQueueLifecycle.started(body)
    if client then
        body.toolkitNativeTransaction,body.toolkitNativeKind=63,body.Type
        if scenario~='no-start' then f.acknowledge(body,'started')end
    end
    assert(body.stopOnWalk and body.stopOnRun and f.pump.container==f.inventory and p.primary==f.pump,
        'tire interruption must follow exact native pump pickup and equip')
    body.action.getJobDelta=function()return .53 end
    body:update()
    assert(math.abs(f.part.amount-25.3)<.00001 and f.pressureWrites==1,'native partial inflation did not apply exact progress')
    local moving=true
    p.isPlayerMoving=function()return moving end
    p.pressedMovement=function()return moving end
    local tickBoundary=#f.events.OnTick
    body:forceStop();f.stop(body,true)
    assert(not f.queue.current and #f.queue.queue==0,'native tire stop retained the independent tail')
    local function poll()
        f.queue:tick()
        local callbacks={}
        for index=tickBoundary+1,#f.events.OnTick do callbacks[#callbacks+1]=f.events.OnTick[index]end
        for _,callback in ipairs(callbacks)do callback()end
    end
    poll()
    assert(not f.queue.current and p.primary==f.pump,'tire restoration interrupted continuing movement')
    moving=false
    local manual
    if scenario=='manual' or scenario=='same-pump' then
        manual=scenario=='same-pump' and f.pump or f.tool(2411,'Base.Spoon',f.inventory)
        e.ISInventoryPaneContextMenu.OnPrimaryWeapon({manual},0)
    elseif scenario=='missing-baseline' then f.inventory:DoRemoveItem(f.primary)
    elseif scenario=='missing-pump' then f.inventory:DoRemoveItem(f.pump)
    elseif scenario=='late-opt-out' then e.PZSurvivorToolkit.Settings.forceReequip=function()return false end end
    local terminal=scenario=='completed' and 'completed' or scenario=='rejected' and 'rejected' or 'canceled'
    if client then
        poll()
        assert((manual or not f.queue.current) and p.primary==f.pump,'tire hands restored before native cancellation receipt')
        -- The server owns the terminal pressure. Its native serverStop floors
        -- progress, which can differ from the latest client update by a fraction.
        body.netAction={getProgress=function()return .53 end}
        body:serverStop()
        assert(f.part.amount==25 and f.pressureWrites==2,'native Host stop did not retain authoritative partial PSI')
        for _,callback in ipairs(f.events.OnServerCommand)do
            callback('PZSurvivorToolkitActions','State',{protocol=1,player=p:getOnlineID(),transaction=63,
                kind=body.Type,token='00000000-0000-0000-0000-000000000002',state='canceled'})
        end
        poll()
        assert((manual or not f.queue.current) and p.primary==f.pump,'foreign tire cancellation restored hands')
        if scenario~='missing-terminal' then f.acknowledge(body,terminal)end
    end
    poll()
    local restore=false -- Unfinished native work never earns automatic cleanup.
    for _=1,15 do
        local row=f.queue.current
        if not row then break end
        assert(row.Type=='ISEquipWeaponAction' or row.Type=='ISUnequipAction' or row.Type=='ISQueueActionsAction',
            'tire cancellation replayed pressure, pump return or independent tail')
        if scenario=='same-pump' and row.Type=='ISEquipWeaponAction' and row.item==f.pump then
            assert(row:isAlreadyEquipped() and row:complete()==false,'stock redundant manual equip changed')
            f.phase(row,'stop');f.remove(row);f.queue:tick()
        else step(f)end
    end
    assert(not f.queue.current,'tire hands-only continuation failed to settle')
    local expectedPrimary=manual or f.pump
    if restore then expectedPrimary=f.primary end
    assert(p.primary==expectedPrimary
        and p.secondary==f.secondary,'tire cancellation lost paid grip ownership or explicit intent: '..tostring(client)..'/'..tostring(editor)..'/'..scenario)
    local expectedLocation=f.inventory
    if scenario=='missing-pump' then expectedLocation=nil end
    assert(math.abs(f.part.amount-(client and 25 or 25.3))<.00001 and f.pressureWrites==(client and 2 or 1)
        and f.pump.container==expectedLocation and #f.effects==1,
        'tire cancellation replayed paid pressure or returned its borrowed pump')
    assert(not p.readCount and not (f.finishedActions and f.finishedActions[tailAction]),'native tire reset replayed its independent tail')
    poll()
    assert(not f.queue.current,'settled tire stop replayed hands')
end
for _,clientMode in ipairs({'off','on'})do
    local client=clientMode=='on'
for _,editorMode in ipairs({'off','on'})do
    local editor=editorMode=='on'
for _,forceMode in ipairs({'off','on'})do
    local force=forceMode=='on'
    interrupted(client,editor,force,'ordinary')
end
for _,scenario in ipairs({'empty','manual','same-pump','missing-baseline','missing-pump','late-opt-out'})do
    interrupted(client,editor,true,scenario)
end
if client then
    for _,scenario in ipairs({'missing-terminal','no-start','completed','rejected'})do interrupted(client,editor,true,scenario)end
end
end
end
if TestCoverage then TestCoverage('source-contract','passed') end
print('Native tire producers: exact inflation/deflation pressure, borrowed pump and hand restoration, queue-off/on controls passed.')
