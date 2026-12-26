if not NativeActionRoot then
    if TestCoverage then TestCoverage('source-contract','skipped','Vehicle fuel restoration requires --game or --native-action-root.')end
    return
end
local originalContains=string.contains
string.contains=originalContains or function(value,part)return value:find(part,1,true)~=nil end
local create,nativeText,drive=assert(loadfile(ProjectRoot..'/tests/support/world_restoration.lua'))()
-- R10 uses the unchanged stock selector, toPlayerInventory, equipWeapon and
-- fuel body together. equipWeapon's transferIfNeeded runs while the can is
-- still in the worn bag; the owned preparation must not submit that pickup twice.
-- The fixture models Java movement, inventory and Host delivery.
local canScripts=nativeText(NativeActionRoot..'/../scripts/generated/items/normal.txt')
local function chooseCan(f,part,can,take)
    local e=f.env
    local menu=e.ISContextMenu
    local function newMenu()
        local result={options={},optionPool={},numOptions=1,mouseOver=1,player=0}
        for _,name in ipairs({'closeAll','calcHeight','calcWidth','setWidth','getScrollHeight','getScrollAreaHeight'})do
            result[name]=function()return 0 end
        end
        result.getIsVisible=function()return true end
        return setmetatable(result,{__index=menu})
    end
    menu.getNew=newMenu
    menu.addSubMenu=function(_,option,submenu)option.submenu=submenu end
    local root=newMenu()
    local partMenu=e.ISVehiclePartMenu
    local build=take and partMenu.doSiphonFuelMenu or partMenu.doAddFuelMenu
    build(f.player,part,root)
    local branch=assert(root.options[1])
    local submenu=assert(branch.submenu)
    local selected=assert(submenu.options[1])
    local callback=take and partMenu.onTakeFuelNew or partMenu.onAddFuelNew
    assert(not branch.notAvailable and #submenu.options==1 and selected.onSelect==callback
        and selected.param1==part and selected.param2==nil and selected.param3==can and selected.param4==0,
        'stock vehicle menu did not offer this exact single can directly')
    submenu:onMouseUp(1,1)
end
local function refuel(editor,context,options)
    options=options or {}
    local partial,held,queued=options.partial,options.held,options.queued
    local siphon,batch,manual=options.siphon,options.batch,options.manual
    local take=siphon~=nil
    local bodyType=take and 'ISTakeGasolineFromVehicle' or 'ISAddGasolineToVehicle'
    local kind=options.kind or 'PetrolCan'
    local script=assert(canScripts:match('item '..kind..'%s*(%b{})'))
    local capacity=assert(tonumber(script:match('Capacity%s*=%s*([%d%.]+)')))
    local client=options.client==true or batch and batch.hostRebind==true
    local f=create(client,{p4=false,carried=true,queue=editor,
        cleanUISelectorSource=CleanUIInventoryPaneSource,cleanUIContextSource=CleanUIInventoryContextMenuSource,
        beforeQueueLoad=function(e,native,nativeFunction)
            e.triggerEvent=function()end;e.sendEquip=function()end
            e.PZSurvivorToolkit.Settings.automaticRestoration=function()return true end
            e.PZSurvivorToolkit.Settings.forceReequip=function()return false end
            e.Fluid={Petrol='Petrol'}
            native('client/Vehicles/TimedActions/ISPathFindAction.lua')
            native('shared/Vehicles/TimedActions/ISAddGasolineToVehicle.lua')
            native('shared/Vehicles/TimedActions/ISTakeGasolineFromVehicle.lua')
            e.ZomboidGlobals={EquippedOrWornEncumbranceMultiplier=1}
            native('client/Vehicles/ISUI/ISVehiclePartMenu.lua')
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','function ISWorldObjectContextMenu.transferIfNeeded(')
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','ISWorldObjectContextMenu.equip = function(')
            if not CleanUIInventoryContextMenuSource then
                nativeFunction('client/ISUI/ISInventoryPaneContextMenu.lua','ISInventoryPaneContextMenu.wearItem = function(')
            end
            e.ISMoveableSpriteProps={}
            nativeFunction('shared/Moveables/ISMoveableSpriteProps.lua','function ISMoveableSpriteProps:walkToAndEquip(')
            if manual then
                if not CleanUIInventoryContextMenuSource then
                    nativeFunction('client/ISUI/ISInventoryPaneContextMenu.lua','ISInventoryPaneContextMenu.unequipItem = function(')
                end
                local getCore=e.getCore
                e.getCore=function()
                    local core=getCore()
                    core.isTutorial=function()return false end
                    return core
                end
                e.ISWorldObjectContextMenu.addToolTip=function()return {}end
                for _,method in ipairs({'allocOption','addOption','addGetUpOption','onGetUpAndThen','onMouseUp'})do
                    nativeFunction('client/ISUI/ISContextMenu.lua','function ISContextMenu:'..method..'(')
                end
            end
            if queued or batch or manual then
                e.ISMoveableCursor={}
                e.ISBuildingObject={tryBuild=function()end}
                e.ISDisassembleMenu={}
                e.ISBBQMenu={}
                native('shared/Moveables/ISMoveablesAction.lua')
                nativeFunction('client/ISUI/ISDisassembleMenu.lua','function ISDisassembleMenu.disassemble(')
            end
        end})
    local e,p,q=f.env,f.player,f.queue
    f.client=client
    e.require('PZSurvivorToolkit/ActionQueueTidyIntent')
    local scrap=e.require('PZSurvivorToolkit/ActionQueueWorldScrap')
    local canInRoot=held or take and (siphon.canHand or siphon.canRoot)
    local canOrigin=canInRoot and f.inventory or f.source
    local can=f.tool(981,'Base.'..kind,canOrigin)
    local initial=take and 0 or capacity
    local fluid={amount=initial,getAmount=function(self)return self.amount end,getCapacity=function()return capacity end,
        getFreeCapacity=function(self)return capacity-self.amount end,isEmpty=function(self)return self.amount==0 end,
        contains=function(self,kind)return kind==e.Fluid.Petrol and self.amount>0 end,
        adjustAmount=function(self,amount)self.amount=amount end,
        addFluid=function(self,kind,amount)assert(kind==e.Fluid.Petrol);self.amount=self.amount+amount end}
    can.getFluidContainer=function()return fluid end
    can.hasTag=function(_,tag)return tag==e.ItemTag.PETROL end
    can.syncItemFields=function(self)self.synced=true end
    local hoseOrigin=take and (siphon.hoseHand or siphon.hoseRoot)and f.inventory or f.source
    local hose=take and f.tool(986,'Base.RubberHose',hoseOrigin)
    if hose then
        local hoseScript=assert(canScripts:match('item RubberHose%s*(%b{})'))
        assert(hoseScript:find('base:siphongas',1,true),'native hose lost its siphoning tag')
        hose.hasTag=function(_,tag)return tag==e.ItemTag.SIPHON_GAS end
        hose.getFluidContainer=function()end
    end
    local primary=held=='primary' and can or f.tool(982,'Base.Pen',f.inventory)
    local secondary=held=='secondary' and can or f.tool(983,'Base.Pencil',f.inventory)
    if take then
        if siphon.emptyHands then primary,secondary=nil,nil end
        if siphon.canHand=='primary'then primary=can elseif siphon.canHand=='secondary'then secondary=can end
        if siphon.hoseHand=='primary'then primary=hose elseif siphon.hoseHand=='secondary'then secondary=hose end
    end
    if primary then primary.getFluidContainer=primary.getFluidContainer or function()end end
    p.primary,p.secondary=primary,secondary
    p.isEquipped=function(self,item)return item==self.primary or item==self.secondary or item==f.bag end
    p.isEquippedClothing=function(_,item)return item==f.bag end
    p.getClothingItem_Back=function()return f.bag end
    f.bag.isEquipped=function()return true end
    f.bag.hasTag=function()return false end
    p.getWornItems=function()
        local values=f.list({{getLocation=function()return 'Back'end,getItem=function()return f.bag end}})
        values.contains=function(_,item)return item==f.bag end
        values.getItem=function(_,slot)if slot=='Back'then return f.bag end end
        return values
    end
    p.hasFullInventory=function()return false end
    p.getFreeInventoryCapacity=function()return 100 end
    p.stopOrTriggerSound=function()end
    p.getPathFindBehavior2=function()return {pathToVehicleArea=function()end,cancel=function()end,reset=function()end}end
    f.inventory.getAllEvalRecurse=function(_,predicate)return f.list(predicate(can)and{can}or{})end
    f.inventory.containsEvalRecurse=function(_,predicate)return predicate(can)end
    f.inventory.getFirstEvalRecurse=function(_,predicate)if predicate(can)then return can end end
    f.inventory.getFirstTagRecurse=function(_,tag)if hose and hose:hasTag(tag)then return hose end end
    e.VehicleUtils={getItems=function()return {},{[e.ItemTag.SIPHON_GAS]=hose and {hose}or nil}end}
    local second,secondFluid,third,thirdFluid,unavailable,unavailableFluid,alternateSource,foreignSource
    local function replaceQueuedItem(old)
        local content={}
        for key,value in pairs(old:getFluidContainer())do content[key]=value end
        local canonical=f.tool(old:getID(),old:getFullType(),old:getContainer())
        canonical.getFluidContainer=function()return content end
        canonical.hasTag=old.hasTag;canonical.syncItemFields=old.syncItemFields;canonical.synced=old.synced
        old.container=nil
        if p.primary==old then p.primary=canonical end
        if p.secondary==old then p.secondary=canonical end
        -- ActionManager.replaceObjectInQueuedActions recursively rewrites
        -- table VALUES. Native Java userdata, functions and table keys are
        -- opaque; a cached FluidContainer is not an InventoryItem match.
        local seen={}
        local function visit(owner)
            if seen[owner]then return end
            seen[owner]=true
            for key,value in pairs(owner)do
                if value==old then owner[key]=canonical
                elseif type(value)=='table'and type(rawget(value,'class'))~='string' then visit(value)end
            end
        end
        for _,action in ipairs(q.queue)do visit(action)end
        local probe={current=old,[old]=true}
        visit(probe)
        assert(probe.current==canonical and probe[old]and not probe[canonical],
            'modeled native value replacement unexpectedly rewrote userdata keys')
        return canonical,content
    end
    if queued or batch then
        local secondOrigin=batch and batch.secondHeld and f.inventory or f.source
        second=f.tool(985,'Base.PetrolCan',secondOrigin)
        secondFluid={amount=initial}
        for key,value in pairs(fluid)do if key~='amount'then secondFluid[key]=value end end
        second.getFluidContainer=function()return secondFluid end
        second.hasTag=can.hasTag;second.syncItemFields=can.syncItemFields
        f.inventory.getAllEvalRecurse=function(_,predicate)
            local values={}
            for _,item in ipairs({can,second})do if predicate(item)then values[#values+1]=item end end
            return f.list(values)
        end
        f.inventory.containsEvalRecurse=function(_,predicate)return predicate(can)or predicate(second)end
        if batch then
            f.inventory.contains=function(_,item,recursive)
                return item.container==f.inventory or recursive==true and item.container
                    and item.container:getOutermostContainer()==f.inventory
            end
            if batch.secondHeld then
                if take then secondary=second;p.secondary=second else primary=second;p.primary=second end
            end
        end
    end
    if batch and batch.skipUnavailable then
        alternateSource={}
        for key,value in pairs(f.source)do alternateSource[key]=value end
        local otherBag=f.tool(988,'Base.Bag_Schoolbag',f.inventory)
        otherBag.class='InventoryContainer'
        otherBag.IsInventoryContainer=function()return true end
        otherBag.getInventory=function()return alternateSource end
        otherBag.getItemContainer=otherBag.getInventory
        otherBag.getWeightReduction=function()return 0 end
        alternateSource.owner=otherBag
        foreignSource={}
        for key,value in pairs(f.source)do foreignSource[key]=value end
        foreignSource.owner=nil;foreignSource.parent=f.world;foreignSource.kind='shelves'
        local function extra(id,origin)
            local item=f.tool(id,'Base.PetrolCan',origin)
            local content={amount=initial}
            for key,value in pairs(fluid)do if key~='amount'then content[key]=value end end
            item.getFluidContainer=function()return content end
            item.hasTag=can.hasTag;item.syncItemFields=can.syncItemFields
            return item,content
        end
        third,thirdFluid=extra(987,alternateSource)
        unavailable,unavailableFluid=extra(989,f.source)
        f.inventory.getAllEvalRecurse=function(_,predicate)
            local values={}
            for _,item in ipairs({can,unavailable,second,third})do
                if f.inventory:contains(item,true)and predicate(item)then values[#values+1]=item end
            end
            return f.list(values)
        end
        assert(f.inventory:contains(third,true)and not f.source:contains(third)
            and alternateSource~=f.source and alternateSource:getContainingItem()==otherBag,
            'alternate carried bag was collapsed into the first source')
    end
    local vehicle={getSquare=function()return f.origin end,isEngineStarted=function()return false end,
        transmitPartModData=function(self)self.transmits=(self.transmits or 0)+1 end}
    local start=take and (partial and 3 or 20)or (partial and 97 or 20)
    if batch and partial then start=take and capacity+3 or 100-capacity-3 end
    local part={amount=start,getVehicle=function()return vehicle end,getId=function()return 'GasTank'end,
        getArea=function()return 'GasTank'end,getContainerCapacity=function()return 100 end,
        getContainerContentAmount=function(self)return self.amount end,
        setContainerContentAmount=function(self,amount)self.amount=amount end}
    vehicle.getPartById=function(_,id)if id=='GasTank'then return part end end
    if queued or batch or manual then
        -- The shared boundary deliberately omits World by default. Load its
        -- unchanged production module here, then run its actual startup hook.
        local worldPath=ProjectRoot..'/PZSurvivorToolkit/42/media/lua/client/PZSurvivorToolkit/ActionQueueWorld.lua'
        local chunk=assert(loadfile(worldPath));setfenv(chunk,e);chunk()
        for _,callback in ipairs(f.events.OnGameStart or {})do callback()end
        assert(e.ISMoveableCursor.toolkitQueueInstalled,'actual World startup was not installed')
    end
    if batch then
        local selected=unavailable and {can,unavailable,second,third}or {can,second}
        local callback=take and e.ISVehiclePartMenu.onTakeFuelNew or e.ISVehiclePartMenu.onAddFuelNew
        callback(nil,part,selected,nil,0)
        local book=f.book(984,f.inventory)
        e.ISInventoryPaneContextMenu.readItem(book,0)
        local tail=q.queue[#q.queue]
        local starts,originalStart,nativeRemaining={},f.start
        if batch.hostRebind then
            local originalDispatch=f.dispatch
            f.dispatch=function(action,phase)
                local result=originalDispatch(action,phase)
                if action.Type==bodyType and phase=='perform'then f.acknowledge(action,'completed')end
                return result
            end
        end
        p.faceThisObject=function()end
        f.start=function(action)
            if action.Type==bodyType then
                starts[#starts+1]={item=action.item,tankStart=action.tankStart,itemStart=action.itemStart}
                assert(action.item.container==f.inventory and (take and p.secondary==action.item or not take and p.primary==action.item),
                    'native All body began before its exact pickup and equip')
                if take then
                    assert(p.primary==hose and hose.container==f.inventory,
                        'native Take All body began without the exact hose in primary')
                end
                originalStart(action)
                if batch.hostRebind then
                    action.toolkitNativeTransaction=30+#starts
                    action.toolkitNativeKind=bodyType
                    f.acknowledge(action,'started')
                    assert(e.PZSurvivorToolkit.ActionQueueAcknowledgements.capture(action),'native Host fuel Started receipt was not admitted')
                    -- Authoritative server mutation only; no client complete
                    -- lifecycle is manufactured. The client then sees new
                    -- canonical items before its native perform continuation.
                    assert(action:complete())
                    if #starts==1 then
                        local oldCan,oldSecond=can,second
                        local cached=action.fluidCont
                        can,fluid=replaceQueuedItem(oldCan)
                        second,secondFluid=replaceQueuedItem(oldSecond)
                        assert(action.item==can and action.fluidCont==cached and cached~=can:getFluidContainer(),
                            'native item rebind incorrectly refreshed the cached FluidContainer')
                        assert(action.otherItems[1]==second and second~=oldSecond and second:getID()==oldSecond:getID(),
                            'native queued value rebind lost the selected canonical item')
                    end
                end
                if unavailable and #starts==1 then
                    nativeRemaining=assert(action.otherItems)
                    assert(nativeRemaining[1]==unavailable,'unavailable can was filtered before the native continuation')
                    -- The player loses this later selected can only after the
                    -- click-time IDs and native remaining list were captured.
                    unavailable.container=foreignSource
                end
                -- Installed IsoGameCharacter updates a finishing SP action,
                -- calls perform, then complete. Preserve that order: the real
                -- final fuel update pays before runAgain creates its next body.
                action.action.getJobDelta=function()return 1 end
                action:update()
            else
                originalStart(action)
                if batch.hostRebind and action.Type=='ISReadABook'then
                    assert(action:complete()) -- Authoritative reader effect, no client complete lifecycle.
                end
            end
        end
        drive(f,tail)
        local secondPaid=partial and 3 or capacity
        local total=capacity+secondPaid+(third and capacity or 0)
        local expected=third and {can,second,third}or {can,second}
        assert(#starts==#expected,'native All did not skip exactly the unavailable selected can')
        for index,item in ipairs(expected)do
            -- Only the first body started before the Host item replacement.
            local exactItem=starts[index].item==item or batch.hostRebind and index==1 and starts[index].item:getID()==item:getID()
            assert(exactItem and starts[index].itemStart==initial
                and starts[index].tankStart==start+(take and -capacity or capacity)*(index-1),
                'native All continuation lost exact IDs or the paid live baseline')
        end
        assert(part.amount==start+(take and -total or total)
            and fluid.amount==initial+(take and capacity or -capacity)
            and secondFluid.amount==initial+(take and secondPaid or -secondPaid),
            'native All lost, duplicated or repaid fuel')
        assert(can.container==canOrigin and second.container==(batch.secondHeld and f.inventory or f.source),
            'native All failed to return a borrowed can or moved an unborrowed can: firstRoot='..tostring(can.container==f.inventory)
                ..' secondRoot='..tostring(second.container==f.inventory)..' heldSecond='..tostring(p.primary==second or p.secondary==second)
                ..' tailCurrent='..tostring(q.current==tail))
        local canMoves,secondMoves,hoseDestinations=0,0,{}
        for _,effect in ipairs(f.effects)do
            if effect.item==can or batch.hostRebind and effect.item:getID()==can:getID()then canMoves=canMoves+1
            elseif effect.item==second or batch.hostRebind and effect.item:getID()==second:getID()then secondMoves=secondMoves+1
            elseif effect.item==hose then hoseDestinations[#hoseDestinations+1]=effect.destination end
        end
        assert(canMoves==2 and secondMoves==(batch.secondHeld and 0 or 2),'native All replayed a pickup or return')
        if third then
            assert(third.container==alternateSource and thirdFluid.amount==0 and third.synced,
                'recursive native continuation lost the third can or its distinct bag origin')
            assert(#nativeRemaining==0,'native continuation left selected candidates unvisited')
            assert(unavailable.container==foreignSource and unavailableFluid.amount==initial and not unavailable.synced,
                'skipped unavailable can was consumed, returned or rebound')
            local thirdMoves,unavailableMoves=0,0
            for _,effect in ipairs(f.effects)do
                if effect.item==third then thirdMoves=thirdMoves+1 elseif effect.item==unavailable then unavailableMoves=unavailableMoves+1 end
            end
            assert(thirdMoves==2 and unavailableMoves==0,'unearned skipped-can return or repeated third-can transfer')
            assert(#e.PZSurvivorToolkit.ActionQueueSettlement.blockedReturns(p)==0,'skipped unavailable can minted a return debt')
        end
        assert(vehicle.transmits==((f.client or take)and #expected or #expected*2),'native All repeated its paid body or suppressed native fuel synchronization')
        assert(p.primary==primary and p.secondary==secondary,'native All changed the exact original grips')
        if take then
            assert(hose.container==hoseOrigin,'context Take All failed to return the exact hose to its origin')
            if hoseOrigin==f.source then
                assert(#hoseDestinations==2 and hoseDestinations[1]==f.inventory and hoseDestinations[2]==hoseOrigin,
                    'native Take All replayed or misplaced the exact hose pickup or return')
            else
                assert(#hoseDestinations==0,'native Take All transferred a hose already in the root inventory')
            end
        end
        assert(q.current==tail and p:getWornItems():contains(f.bag),'native All lost the independent reader or worn bag')
        assert((editor and #selected==(third and 4 or 2))or(not editor and #selected==0),'All selector changed its established list ownership')
        drive(f)
        assert(p.readItem==book and p.readCount==1,'native All skipped or replayed independent reading')
        return
    end
    if queued then
        e.ISVehiclePartMenu.onAddGasoline(p,part)
        e.ISVehiclePartMenu.onAddGasoline(p,part)
        assert(#q.queue==2 and q.current.Type=='ISQueueActionsAction','fuel clicks expanded before deferred selection')
        local book=f.book(984,f.inventory)
        e.ISInventoryPaneContextMenu.readItem(book,0)
        local tail=q.queue[#q.queue]
        local starts,originalStart={},f.start
        f.start=function(action)
            if action.Type=='ISAddGasolineToVehicle'then
                starts[#starts+1]={item=action.item,tankStart=action.tankStart,itemStart=action.itemStart}
                assert(p.primary==action.item and action.item.container==f.inventory,'queued fuel body lost its paid preparation')
            end
            originalStart(action)
        end
        drive(f,tail)
        assert(#starts==2 and starts[1].item==can and starts[2].item==second
            and starts[1].tankStart==start and starts[2].tankStart==start+capacity
            and starts[1].itemStart==capacity and starts[2].itemStart==capacity,
            'actual deferred selector did not observe the first paid fuel completion')
        assert(part.amount==start+capacity*2 and fluid.amount==0 and secondFluid.amount==0
            and can.synced and second.synced and vehicle.transmits==2,'queued native bodies lost or replayed fuel')
        assert(can.container==f.source and second.container==f.source and p.primary==primary and p.secondary==secondary,
            'queued single-can restoration lost an origin or prior grip')
        assert(q.current==tail and p:getWornItems():contains(f.bag),'queued fuel restoration lost the independent reader or worn bag')
        drive(f)
        assert(p.readItem==book and p.readCount==1,'queued fuel skipped or replayed independent reading')
        return
    end
    local manualItem,manualPickup,manualEquip
    if manual then
        manualItem=manual.hose and hose or can
        manualPickup,manualEquip=f.queueManualEquip(manualItem,manual.grip)
        chooseCan(f,part,can,take)
        assert(q.current==manualPickup and q:indexOf(manualEquip)>0,
            'single-can vehicle menu displaced the manual preparation')
        if editor then
            -- With the editor enabled the outer command selects its inputs
            -- after the manual grip. Only the direct menu sees a pending grip.
            local command=q.queue[#q.queue]
            assert(command.Type=='ISQueueActionsAction')
            drive(f,command)
            assert(q.current==command and command:waitToStart() and not command:waitToStart())
            f.start(command);command:update()
            if command.action.forced then f.dispatch(command,'perform')end
        end
    else
        local callback
        if take then callback=context and e.ISVehiclePartMenu.onTakeFuelNew or e.ISVehiclePartMenu.onTakeGasoline
        else callback=context and e.ISVehiclePartMenu.onAddFuelNew or e.ISVehiclePartMenu.onAddGasoline end
        local wrapped=scrap.bindRefuel(callback,context,take)
        assert(wrapped~=callback,'single-can native fuel binding was not qualified')
        if context then wrapped(nil,part,nil,can,0)else wrapped(p,part)end
    end
    local body,pickups
    pickups=0
    for _,action in ipairs(q.queue)do
        if action.Type==bodyType then body=action end
        if action.Type=='ISInventoryTransferAction'and action.item==can and action.destContainer==f.inventory then pickups=pickups+1 end
    end
    assert(body and body.item==can and body.part==part and body.tankStart==start,'native fuel body lost the selected can or paid baseline')
    local pickedCan=manualItem==can and editor
    assert(pickups==((canInRoot or pickedCan)and 0 or 1),
        manual and 'stock vehicle menu queued a second transfer after manual can selection'
            or 'stock pickup/equip composition duplicated the same can transfer')
    if take then
        local hosePickups=0
        for _,action in ipairs(q.queue)do
            if action.Type=='ISInventoryTransferAction'and action.item==hose and action.destContainer==f.inventory then hosePickups=hosePickups+1 end
        end
        local pickedHose=manualItem==hose and editor
        assert(hosePickups==((hoseOrigin==f.source and not pickedHose)and 1 or 0),
            'siphon borrowed an unneeded hose or duplicated its pickup')
    end
    local book=f.book(984,f.inventory)
    e.ISInventoryPaneContextMenu.readItem(book,0)
    local tail=q.queue[#q.queue]
    local initialSelection=manualItem
    local oldFluid
    if options.rebind then
        local deliver=f.deliver
        f.deliver=function(action)
            deliver(action)
            if action.item==can and action.destContainer==f.inventory then
                -- Host delivers a fresh item after the menu has queued the fuel body.
                local selected=manualItem==can
                oldFluid=fluid
                can,fluid=replaceQueuedItem(can)
                if selected then manualItem=can end
                assert(body.item==can and body.fluidCont==oldFluid and fluid~=oldFluid
                    and f.inventory:getItemById(can:getID())==can,'Host pickup lost the cached fluid or live can')
            end
        end
    end
    if manual then
        local startAction=f.start
        f.start=function(action,...)
            if action.item==manualItem then
                if action.Type=='ISInventoryTransferAction' then
                    assert(action==manualPickup,'fuel repeated the manual pickup')
                elseif action.Type=='ISEquipWeaponAction' and action~=manualEquip then
                    assert(not action:isAlreadyEquipped(),'fuel repeated a satisfied grip')
                end
            end
            return startAction(action,...)
        end
    end
    drive(f,body)
    assert(q.current==body and can.container==f.inventory,'fuel began before the exact native pickup')
    if take then
        assert(p.secondary==can and p.primary==hose,
            'native siphon preparation used the wrong exact hands')
        assert(hose.container==f.inventory,'siphon lost its hose before the native action')
    else assert(p.primary==can,'fuel began before the exact native equip')end
    assert(part.amount==start and fluid.amount==initial,'preparation spent fuel before the native body')
    local rejectedFullCan=0
    if take and siphon.refuseFullCan then
        -- Java's current capacity check accepts the empty can but refuses it
        -- after filling; the unchanged native transfer validates the return.
        f.source.hasRoomFor=function(_,actor,item)
            item=item or actor
            if item==can and fluid.amount>initial then rejectedFullCan=rejectedFullCan+1;return false end
            return true
        end
        assert(f.source:hasRoomFor(p,can),'empty can did not fit before native filling')
    end
    f.start(body)
    if client then
        body.toolkitNativeTransaction,body.toolkitNativeKind=61,bodyType
        f.acknowledge(body,'started')
        -- The server completes with the live can. The client's queued body
        -- retains the component that was captured before the pickup.
        local server=setmetatable({fluidCont=can:getFluidContainer()},{__index=body})
        assert(server:complete())
        if options.rebind then
            assert(oldFluid and oldFluid.amount==initial and body.fluidCont==oldFluid,
                'Host completion charged the stale client component')
        end
    end
    if take and siphon.disableRestoration then
        e.PZSurvivorToolkit.Settings.automaticRestoration=function()return false end
    end
    local remove
    local primaryFlag,secondaryFlag=body.unequipPrimary,body.unequipSecondary
    if manual and manual.remove then
        -- A separate manual Unequip can even be added by a callback during
        -- perform. Its fields match the stock automatic release.
        local stopSound=p.stopOrTriggerSound
        p.stopOrTriggerSound=function(...)
            p.stopOrTriggerSound=stopSound
            e.ISInventoryPaneContextMenu.unequipItem(manualItem,0)
            for _,row in ipairs(q.queue)do
                if row.Type=='ISUnequipAction' and row.item==manualItem then
                    assert(not remove,'siphoning duplicated the requested Unequip')
                    remove=row
                end
            end
            assert(remove,'siphoning suppressed the requested Unequip')
            return stopSound(...)
        end
    elseif manual and manual.interrupt then
        local amount,tank=fluid.amount,part.amount
        if manual.substitute then p.secondary=f.tool(987,can:getFullType(),f.inventory)end
        if manual.foreignFluid then body.fluidCont={}end
        if manual.missingCan then can.container=f.source end
        p.stopOrTriggerSound=function()
            if manual.hose then
                -- An otherwise valid hose grip cannot authorize a different
                -- component or a can no longer present in the inventory.
                assert(body.unequipPrimary==true,'unverified Host body retained the hose')
            else
                assert(body.unequipSecondary==manual.substitute,'wrong secondary release at the native boundary')
            end
            error('interrupted fuel perform')
        end
        local ok,err=pcall(f.dispatch,body,'perform')
        assert(not ok and tostring(err):find('interrupted fuel perform',1,true)
            and body.unequipPrimary==primaryFlag and body.unequipSecondary==secondaryFlag
            and fluid.amount==amount and part.amount==tank,'failed finish changed release flags or paid fuel')
        return
    end
    f.dispatch(body,'perform')
    assert(body.unequipPrimary==primaryFlag and body.unequipSecondary==secondaryFlag,
        'the stock release decision leaked out of perform')
    if client then
        local cleanup=q.current
        assert(cleanup and cleanup.Type=='ISQueueActionsAction' and cleanup:waitToStart() and cleanup:waitToStart()
            and can.container==f.inventory and (not take or p.primary==hose and p.secondary==can),
            'the selected fuel items were released without a Host receipt')
        if manual.expire then
            f.advance(31000)
            assert(not cleanup:waitToStart(),'Host terminal wait did not expire')
        else
            f.acknowledge(body,'completed')
        end
    end
    if take and siphon.disableRestoration then
        local releases={}
        for _,action in ipairs(q.queue) do
            if action.Type=='ISUnequipAction' then releases[#releases+1]=action.item end
        end
        assert(#releases==2 and releases[1]==can and releases[2]==hose,
            'disabled restoration intercepted native siphon releases')
        drive(f)
        assert(not p.primary and not p.secondary and can.container==f.inventory and hose.container==f.inventory
            and p.readItem==book and p.readCount==1,'disabled restoration changed the native outcome')
        return
    end
    if take then
        for _,queuedAction in ipairs(q.queue) do
            assert(queuedAction==remove or queuedAction.Type~='ISUnequipAction' or queuedAction.item~=can and queuedAction.item~=hose,
                'native release would run after automatic siphon restoration')
        end
    end
    drive(f,tail,take and siphon.refuseFullCan)
    local paid=partial and 3 or capacity
    assert(part.amount==start+(take and -paid or paid) and fluid.amount==initial+(take and paid or -paid) and can.synced and vehicle.transmits==1,
        'native single-can completion did not conserve the actual paid fuel')
    local expectedPrimary,expectedSecondary=primary,secondary
    if manual then
        if manual.expire then expectedPrimary,expectedSecondary=hose,can
        elseif manual.remove then expectedSecondary=nil
        elseif manual.grip=='secondary' then expectedSecondary=manualItem
        else expectedPrimary=manualItem end
    end
    assert(p.primary==expectedPrimary and p.secondary==expectedSecondary,
        'fuel cleanup changed independent prior grips: '..tostring(siphon and siphon.name)..'/'..tostring(editor)..'/'..tostring(context))
    if take and siphon.refuseFullCan then
        local notices=e.PZSurvivorToolkit.ActionQueueSettlement.blockedReturns(p)
        assert(rejectedFullCan>0 and can.container==f.inventory,'refused full can was lost or bypassed native admission')
        assert(#notices==1 and notices[1].itemId==can:getID()and notices[1].state=='blocked',
            'full-can native refusal lost its exact visible return notice')
        local canMoves,hoseMoves=0,0
        for _,effect in ipairs(f.effects)do
            if effect.item==can then canMoves=canMoves+1 elseif effect.item==hose then hoseMoves=hoseMoves+1 end
        end
        assert(canMoves==1 and hoseMoves==2,'refused can replayed a transfer or blocked the independent hose return')
    elseif manual then
        local moves=0
        for _,effect in ipairs(f.effects)do
            if effect.item==manualItem or effect.item==initialSelection then
                moves=moves+1
                assert(effect.destination==f.inventory,'fuel returned a manual pickup to its bag')
            end
        end
        assert(moves==1 and manualItem.container==f.inventory,'fuel lost or repeated the manual pickup')
        assert(can.container==((manualItem==can or manual.expire)and f.inventory or canOrigin),'wrong can return')
    else assert(can.container==canOrigin,'earned fuel can did not return to its exact origin')end
    if take then
        local keepHose=manualItem==hose or manual and manual.expire
        assert(hose.container==(keepHose and f.inventory or hoseOrigin),'siphon returned an unborrowed hose or lost its exact origin')
    end
    assert(p:getWornItems():contains(f.bag)and q.current==tail,'fuel cleanup displaced the bag or lost independent reading')
    if client then assert(tail:complete())end
    drive(f)
    assert(p.readItem==book and p.readCount==1,'independent reading was skipped or replayed')
    if manual and manual.remove then
        assert(remove and remove.action and not p:isEquipped(manualItem) and manualItem.container==f.inventory,
            'the explicit release never reached the manually equipped item')
    end
    if take and siphon.refuseFullCan then
        assert(part.amount==start-paid and fluid.amount==initial+paid and vehicle.transmits==1,
            'failed full-can return repaid or replayed fuel while independent reading completed')
    end
end
-- Single-can context requests. The can must change hands for siphoning
-- when it was equipped as primary. A manually chosen hose stays primary.
for _,client in ipairs({false,true})do
    for _,editor in ipairs({false,true})do
        refuel(editor,true,{client=client,partial=true,manual={}})
        refuel(editor,true,{client=client,partial=true,siphon={name='manual-primary'},manual={}})
        refuel(editor,true,{client=client,partial=true,siphon={name='manual-secondary'},manual={grip='secondary'}})
        refuel(editor,true,{client=client,partial=true,siphon={name='manual-hose'},manual={hose=true}})
    end
end
for _,choice in ipairs({{}, {grip='secondary'}, {hose=true}, {grip='secondary',remove=true},
        {hose=true,interrupt=true,foreignFluid=true}, {hose=true,interrupt=true,missingCan=true}})do
    refuel(false,true,{client=true,partial=true,rebind=true,siphon={name='Host pickup'},manual=choice})
end
refuel(false,true,{client=true,partial=true,siphon={name='no-terminal'},manual={expire=true}})
refuel(false,true,{siphon={name='late-opt-out',disableRestoration=true},manual={grip='secondary'}})
refuel(false,true,{siphon={name='explicit-release'},manual={grip='secondary',remove=true}})
for _,substitute in ipairs({false,true})do
    refuel(false,true,{siphon={name='interrupted'},manual={grip='secondary',interrupt=true,substitute=substitute}})
end
for _,editor in ipairs({true,false})do
    for _,context in ipairs({true,false})do
        refuel(editor,context)
        refuel(editor,context,{partial=true,kind='JerryCan'})
        refuel(editor,context,{held='primary'})
        refuel(editor,context,{held='secondary'})
    end
end
refuel(true,false,{queued=true})
-- Both B42.23 menus equip the can in secondary and a hose in primary.
for _,editor in ipairs({true,false})do
    for _,context in ipairs({true,false})do
        for _,scenario in ipairs({
            {name='bag-can-and-hose'},
            {name='empty-hands',emptyHands=true},
            {name='root-hose',hoseRoot=true},
            {name='root-can',canRoot=true},
            {name='hose-already-primary',hoseHand='primary'},
            {name='can-already-secondary',canHand='secondary'},
            {name='can-from-primary',canHand='primary'},
            {name='hose-from-secondary',hoseHand='secondary'},
            {name='crossed-hands',canHand='primary',hoseHand='secondary'},
        })do refuel(editor,context,{siphon=scenario})end
        refuel(editor,context,{partial=true,kind='JerryCan',siphon={name='partial'}})
        refuel(editor,context,{siphon={name='full-can-origin-refused',refuseFullCan=true}})
    end
end
refuel(true,true,{siphon={name='native-cleanup',disableRestoration=true}})
-- All menus hand their ordered private list to unchanged native nextItem /
-- runAgain. Include an originally held later can and a partial second payment.
for _,editor in ipairs({true,false})do
    for _,take in ipairs({false,true})do
        local siphon=take and {name='all'}or nil
        refuel(editor,true,{siphon=siphon,batch={}})
        refuel(editor,true,{partial=true,siphon=siphon,batch={secondHeld=true}})
    end
end
-- Lose a selected later item after dispatch; the native recursive chain skips
-- it and returns only paid cans, including one from another carried bag.
refuel(true,true,{batch={skipUnavailable=true}})
-- Host packets replace current/selected item values but leave cached fluid
-- references and userdata map keys intact before the native continuation.
refuel(true,true,{batch={hostRebind=true}})
refuel(true,true,{partial=true,siphon={name='host-all'},batch={hostRebind=true}})
string.contains=originalContains
if TestCoverage then TestCoverage('source-contract','passed')end
print('PASS vehicle fuel add/take chains, paid outcomes, exact returns and independent grips')
