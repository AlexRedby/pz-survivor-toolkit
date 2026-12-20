-- Exercise stock insert, reload and their generated rack through the real queue.
-- Host's authoritative ammo mutation and reply arrival are separate inputs.
if not NativeActionRoot then
    if TestCoverage then TestCoverage('source-contract','skipped','Game Lua is required.') end
    return
end
local create=assert(loadfile(ProjectRoot..'/tests/support/borrowing_composition.lua'))()
local methods={'onEjectMagazine','onInsertMagazine','onRackGun','onLoadBulletsIntoFirearm','onUnloadBulletsFromFirearm'}
-- Drive the same two request observations as the Java bridge, independently
-- of the eventual native transaction result delivered by the fixture.
local function submit(e,row,scenario)
    local requests=e.PZSurvivorToolkit.ActionQueueTransferRequests
    local receipt=newproxy(true)
    local phase='before'
    local native=row.action
    local tx=row.transactionId
    local previous=e.instanceof
    e.instanceof=function(value,kind)
        if value==receipt then return kind=='NativeTransferRequestReceipt' end
        return previous(value,kind)
    end
    getmetatable(receipt).__index={
        getActor=function()return row.character end,getAction=function()return row end,
        isCurrent=function(_,action)return action==row and row.action==native end,
        getSource=function()return row.srcContainer end,getDestination=function()return row.destContainer end,
        getItems=function()return row.queueList[1].items end,getBoundary=function()return 'start' end,
        getPhase=function()return phase end,getTransaction=function()return tx end,
        claim=function(_,action)return action==row end,hasNestedRequest=function()return false end,
        matchesTransaction=function(_,action,id)return action==row and row.action==native and id==tx end,
        hasNativeHandle=function()return true end,isWireAmbiguous=function()return scenario=='refused-ambiguous' end,
    }
    requests.observe(receipt)
    phase='submitted'
    requests.observe(receipt)
    e.instanceof=previous
    assert(e.PZSurvivorToolkit.ActionQueueSettlement.nativeRequestState(row),'no submission evidence')
end
local function fixture(client,reviewed,queueEnabled)
    local f=create(client,{p4=false,carried=true,queue=queueEnabled,
        cleanUISelectorSource=CleanUIInventoryPaneSource,cleanUIContextSource=CleanUIInventoryContextMenuSource,
        beforeQueueLoad=function(e,native,nativeFunction)
            e.triggerEvent=function()end;e.sendEquip=function()end
            e.ISMoveableSpriteProps={}
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','function ISWorldObjectContextMenu.transferIfNeeded(')
            nativeFunction('client/ISUI/ISWorldObjectContextMenu.lua','ISWorldObjectContextMenu.equip = function(')
            if not CleanUIInventoryContextMenuSource then
                local path='client/ISUI/ISInventoryPaneContextMenu.lua'
                nativeFunction(path,'ISInventoryPaneContextMenu.wearItem = function(')
                nativeFunction(path,'ISInventoryPaneContextMenu.transferBullets = function(')
                for _,method in ipairs(methods) do nativeFunction(path,'ISInventoryPaneContextMenu.'..method..' = function(') end
            end
        end})
    local e,p,inventory=f.env,f.player,f.inventory
    local gun=f.tool(3701,'Base.Pistol',f.source);gun.class='HandWeapon'
    local _,bag=f.createCarriedBag(3799)
    local clip=f.tool(3702,'Base.9mmClip',bag)
    local primary=f.tool(3703,'Base.Book',inventory);primary.class='Literature'
    local secondary=f.tool(3704,'Base.Pencil',inventory)
    local tail=f.book(3705,inventory)
    p.primary,p.secondary=primary,secondary
    p.isEquipped=function(self,item)return self.primary==item or self.secondary==item end
    p.removeFromHands=function(self,item)
        if self.primary==item then self.primary=nil end
        if self.secondary==item then self.secondary=nil end
    end
    p.hasEquippedTag=function()return false end
    p.hasWornTag=p.hasEquippedTag
    p.getWornItem=function()end
    local worn=p:getWornItems();worn.contains=function()return false end
    p.getWornItems=function()return worn end
    p.setVariable=function()end
    p.getMoodles=function()return {getMoodleLevel=function()return 0 end}end
    inventory.Remove=inventory.DoRemoveItem
    inventory.getItemWithIDRecursiv=function(self,id)return self:getItemById(id) or f.source:getItemById(id) or bag:getItemById(id)end
    gun.getAmmoType=function()return {getItemKey=function()return 'Base.Bullets9mm'end}end
    gun.getSwingAnim=function()return 'Handgun'end
    gun.getMagazineType=function()return 'Base.9mmClip'end
    gun.getCurrentAmmoCount=function(self)return self.ammo or 0 end
    gun.setCurrentAmmoCount=function(self,count)self.ammo=count end
    gun.isContainsClip=function(self)return self.clip==true end
    gun.setContainsClip=function(self,value)self.clip=value end
    gun.isRoundChambered=function(self)return self.chamber==true end
    gun.setRoundChambered=function(self,value)self.chamber=value end
    gun.haveChamber=function()return true end
    gun.getWeaponReloadType=function()return 'handgun'end
    gun.isJammed=function()return false end
    gun.isSpentRoundChambered=function()return false end
    gun.getSpentRoundCount=function()return 0 end
    gun.setJammed=function()end
    gun.getAmmoPerShoot=function()return 1 end
    gun.getJamGunChance=function()return 0 end
    gun.getInsertAmmoStopSound=function()end
    clip.getCurrentAmmoCount=function()return 4 end
    e.Perks={Reloading='Reloading'}
    e.CharacterActionAnims.Reload='Reload'
    e.ZombRand=function()return 0 end
    e.addXp=function()end
    e.sendRemoveItemFromContainer=function(box,item)assert(box==inventory and item==clip)end
    e.syncHandWeaponFields=function(actor,item)assert(actor==p and item==gun)end
    e.PZSurvivorToolkit.Settings.forceReequip=function()return false end
    e.require('PZSurvivorToolkit/ActionQueueTidyIntent')
    e.require('PZSurvivorToolkit/ActionQueueWorldScrap')
    local adapter=e.require('PZSurvivorToolkit/ActionQueueFirearmRestoration')
    local menu=e.ISInventoryPaneContextMenu
    local original={}
    for _,method in ipairs(methods) do original[method]=menu[method] end
    if not reviewed then e.ISInsertMagazine.animEvent=function()error('unknown animation should not be bound')end end
    adapter.install()
    for _,method in ipairs(methods) do
        assert((menu[method]~=original[method])==(reviewed or method~='onInsertMagazine'),
            'context firearm binding mismatch: '..method)
    end
    return f,gun,clip,primary,secondary,tail
end

local function check(client,queueEnabled,integral,hostGrip)
    local f,gun,clip,primary,secondary,tail=fixture(client,true,queueEnabled)
    local e,p,queue=f.env,f.player,f.queue
    local body,rack,read,late
    local bodyType=integral and 'ISReloadWeaponAction' or 'ISInsertMagazine'
    local input=clip
    if integral then
        local _,ammoBag=f.createCarriedBag(3797)
        input=f.tool(3706,'Base.Bullets9mm',ammoBag)
        gun.getMagazineType=function()end
        gun.getMaxAmmo=function()return 6 end
        gun.needToBeClosedOnceReload=function()return false end
        local function ammunition(where)
            local items=f.list(input.container and (not where or input.container==where) and {input} or {})
            items.remove=function(self,one)
                assert(one==input and self.values[1]==input)
                table.remove(self.values,1)
            end
            return items
        end
        f.inventory.getItemCountRecurse=function()return ammunition():size() end
        f.inventory.getSomeTypeRecurse=function()return ammunition() end
        f.inventory.getSomeType=function(self)return ammunition(self) end
        e.sendRemoveItemFromContainer=function(box,item)assert(box==f.inventory and item==input)end
        e.ISInventoryPaneContextMenu.onLoadBulletsIntoFirearm(p,gun)
    else
        e.ISInventoryPaneContextMenu.onInsertMagazine(p,gun,clip)
    end
    e.ISInventoryPaneContextMenu.readItem(tail,0)
    for _=1,30 do
        local row=queue.current
        if not row then break end
        if row.Type=='ISQueueActionsAction' and row:waitToStart() then
            if late then
                assert(row:waitToStart() and gun.container==f.inventory,
                    'cleanup ran before the exact rack terminal acknowledgement')
                f.acknowledge(late,'completed');late=nil
            end
            assert(not row:waitToStart(),'expected cleanup to be ready')
        end
        f.start(row)
        if client and row.Type=='ISInventoryTransferAction' then f.deliver(row) end
        if client and row.Type=='ISEquipWeaponAction' then
            assert(row:complete())
            f.acknowledge(row,'completed')
        end
        if row.Type==bodyType or row.Type=='ISRackFirearm' then
            assert(p.primary==gun and gun.container==f.inventory,'gun returned before native chain')
            e.PZSurvivorToolkit.ActionQueueLifecycle.started(row)
            if client then
                row.toolkitNativeTransaction= row.Type==bodyType and 71 or 72
                row.toolkitNativeKind=row.Type
                f.acknowledge(row,'started')
            end
            if row.Type==bodyType then
                assert(not body and input.container==f.inventory)
                body=row
                if client then
                    f.inventory:Remove(input)
                    gun:setContainsClip(not integral);gun:setCurrentAmmoCount(integral and 1 or clip:getCurrentAmmoCount())
                    f.acknowledge(row,'completed')
                else
                    row:animEvent('loadFinished',nil)
                end
            else
                assert(body and not rack and row.gun==gun and gun:isContainsClip()==not integral,'exact native rack missing')
                rack=row
                if client then
                    gun:setCurrentAmmoCount(integral and 0 or 3);gun:setRoundChambered(true)
                    if hostGrip=='proxy' then
                        local proxy={}
                        for key,value in pairs(gun) do proxy[key]=value end
                        p.primary=proxy
                    elseif hostGrip=='clear' then p.primary,p.secondary=nil,nil end
                    late=row
                else
                    row:animEvent('rackBullet',nil)
                    row:animEvent('rackingFinished',nil)
                end
            end
        end
        if row.Type=='ISQueueActionsAction' then row:update() end
        if row.Type=='ISReadABook' then read=true end
        f.dispatch(row,'perform')
    end
    assert(body and rack and read and not late and not queue.current,'native chain or independent tail did not finish')
    assert(gun.container==f.source and p.primary==primary and p.secondary==secondary,
        'the borrowed gun or original hands did not return')
    assert(not input.container and gun:isContainsClip()==not integral and gun:isRoundChambered()
        and gun:getCurrentAmmoCount()==(integral and 0 or 3),'ammunition must be paid exactly once')
end

-- Build 42.23 inserts a separate chambering action for a skilled reload
-- with one loose round left. Exercise the stock producer and both children.
local function chamberReload(client, editor, level, scenario)
    local f,gun,_,primary,secondary,tail=fixture(client,true,editor)
    local e,p,inventory,q=f.env,f.player,f.inventory,f.queue
    e.require('TimedActions/ISChamberRound')
    p.getPerkLevel=function(_,perk) return perk==e.Perks.Reloading and level or 0 end
    p.GetVariable=function(_,key) assert(key=='ReloadSpeed');return 1 end
    p.ClearVariable=function()end
    gun.getMagazineType=function()end
    local shotgun=scenario~='one-hand'
    if shotgun then
        gun.getFullType=function()return 'Base.Shotgun'end
        gun.getAmmoType=function()return {getItemKey=function()return 'Base.ShotgunShells'end} end
        gun.isTwoHandWeapon=function()return true end
        gun.isRequiresEquippedBothHands=gun.isTwoHandWeapon
        gun.getSwingAnim=function()return 'Rifle'end
        gun.getWeaponReloadType=function()return 'shotgun'end
    end
    local capacity=shotgun and 5 or 1
    gun.getMaxAmmo=function()return capacity end
    gun:setCurrentAmmoCount(capacity-1)
    gun.isRackAfterShoot=function()return true end
    gun.needToBeClosedOnceReload=function()return false end
    gun.getChamberRoundType=function()return 'Shotgun'end
    gun.checkJam=function()end

    local ammo=gun:getAmmoType():getItemKey()
    local first,spare=f.tool(3871,ammo,inventory),f.tool(3872,ammo,inventory)
    local debits,delayed=0,false
    inventory.getItemCountRecurse=function(_,kind)
        assert(kind==ammo)
        return (first.container and 1 or 0)+((spare.container or delayed) and 1 or 0)
    end
    inventory.getSomeType=function(_,kind,n)
        assert(kind==ammo and n==1 and first.container==inventory)
        local items=f.list({first})
        items.remove=function(self,item) assert(item==first and table.remove(self.values,1)==item) end
        return items
    end
    inventory.getSomeTypeRecurse=inventory.getSomeType
    inventory.containsWithModule=function(_,kind)return kind==ammo and spare.container==inventory end
    inventory.RemoveOneOf=function(box,kind,recursive)
        assert(box:containsWithModule(kind) and recursive and not first.container)
        if scenario=='no-debit' then return end
        delayed=scenario=='late-debit'
        box:Remove(spare)
        debits=debits+1
        return spare
    end
    e.sendRemoveItemFromContainer=function(box,item)
        assert(box==inventory and (item==first or item==spare) and not item.container)
    end

    if scenario=='foreign' then
        local native=e.ISChamberRound.chamberRound
        e.ISChamberRound.chamberRound=function(self) return native(self) end
    end
    local menu=e.ISInventoryPaneContextMenu
    menu.onLoadBulletsIntoFirearm(p,gun)
    local refused=scenario and scenario:match('^refused%-')
    local equip=scenario=='return-equip' or refused and scenario~='refused-control' and scenario~='refused-unload'
    local unload=scenario=='return-unload' or scenario=='refused-unload'
    local stale=scenario=='return-stale'
    local canceled=scenario=='return-cancel'
    local reselect=equip or unload or stale or canceled
    local returns,outputs,stopped=0,0,nil
    if not reselect and scenario~='manual-rack' then menu.readItem(tail,0) end
    if unload then
        gun.getEjectAmmoStopSound=function()end
        gun.getEjectAmmoSound=function()end
        gun.isInsertAllBulletsReload=function()return false end
        e.instanceItem=function(kind)
            assert(kind==ammo)
            outputs=outputs+1
            local shell=f.tool(3900+outputs,ammo)
            shell.container=nil
            return shell
        end
        e.sendAddItemToContainer=function(box,shell)assert(box==inventory and shell.container==box)end
    end
    local body,child,waiting,manual
    for _=1,30 do
        local row=q.current
        if not row then break end
        if row==manual then
            assert(child and not waiting and gun:isRoundChambered() and debits==1 and q.queue[2].item==tail)
            assert(gun.container==inventory and p.primary==gun and p.secondary==gun,
                'automatic return took the shotgun away before the separate rack key action')
            return
        end
        if row.Type=='ISQueueActionsAction' then
            row:waitToStart()
            if waiting then
                assert(row:waitToStart() and p.primary==gun and gun.container==inventory,
                    'parent completion released the firearm before its child receipt')
                f.acknowledge(child,'completed')
                if delayed then
                    assert(row:waitToStart() and p.primary==gun and gun:isRoundChambered(),
                        'the child receipt released the firearm before the loose round debit')
                    delayed=false
                end
                waiting=false
            end
            assert(not row:waitToStart(),'settled reload blocked the independent reader')
        end
        if row.Type=='ISEquipWeaponAction' and row.item==gun then
            assert(gun.container==inventory,'equip lost the selected shotgun during its return')
        end
        f.start(row)
        local returning=row.Type=='ISInventoryTransferAction' and row.item==gun and row.destContainer==f.source
        if refused and returning then submit(e,row,scenario) end
        if reselect and returning then
            returns=returns+1
            if returns==1 then
                assert(gun.container==inventory and row:isStarted() and q.current==row)
                if unload then menu.onUnloadBulletsFromFirearm(p,gun) else menu.OnTwoHandsEquip({gun},0) end
                local request=q.queue[#q.queue]
                if canceled then
                    assert(request.toolkitQueueOperation~=row.toolkitQueueOperation)
                    if editor then
                        local ok,reason=e.PZSurvivorToolkit.ActionQueue.cancelOperation(q,request)
                        assert(ok,'waiting re-equip could not be canceled: '..tostring(reason))
                        assert(#q.queue==1,'canceling re-equip left extra work')
                    else
                        e.PZSurvivorToolkit.ActionQueueOperations.invalidate(request.toolkitQueueOperation)
                    end
                end
                menu.readItem(tail,0)
                assert(q.current==row and q.queue[1]==row,'new selection interrupted the active return')
                if not canceled then
                    assert(not e.PZSurvivorToolkit.ActionQueuePolicy.returnFailureIndependent(q,row),
                        'a waiting request for the same gun is dependent')
                end
            end
        end
        if refused and returning then
            local tx=assert(f.transactions[row.transactionId])
            assert(not stopped and tx.status=='pending' and tx.source==inventory and tx.destination==f.source)
            stopped=row
            if scenario=='refused-foreign-tail' then
                q.queue[3].onStartFunc=function()error('unknown reader ran')end
            elseif scenario=='refused-replaced' then
                local command=q.queue[2]
                command.addActionsFunction=function()error('replacement command ran')end
                command.toolkitQueueCommand.callback=command.addActionsFunction
            end
            if scenario~='refused-unknown' then tx.status='rejected' end
            row:forceStop()
            f.stop(row,true)
            local failures=e.PZSurvivorToolkit.ActionQueueSettlement.blockedReturns(p)
            if scenario=='refused-unknown' or scenario=='refused-ambiguous' or scenario=='refused-replaced'
                or scenario=='refused-foreign-tail' then
                assert(not q.current and #failures==0 and gun.container==inventory and not p.readItem)
                return
            end
            assert(#failures==1 and failures[1].reason=='server' and failures[1].itemId==gun:getID()
                and failures[1].state=='blocked','the failed return must remain visible: '..scenario)
            assert(q.current and q.current~=row and gun.container==inventory and p.primary==primary and p.secondary==secondary)
            if scenario=='refused-moved' then
                -- A later inventory update can arrive while the command is still waiting.
                inventory:DoRemoveItem(gun)
                f.source:AddItem(gun)
            end
        elseif client and row.Type=='ISInventoryTransferAction' then f.deliver(row) end
        if client and row.Type=='ISEquipWeaponAction' then assert(row:complete());f.acknowledge(row,'completed') end
        if row.Type=='ISUnloadBulletsFromFirearm' then
            assert(unload and row.gun==gun and p.primary==gun and p.secondary==gun and gun.container==inventory)
            e.PZSurvivorToolkit.ActionQueueLifecycle.started(row)
            if client then
                row.toolkitNativeTransaction,row.toolkitNativeKind=74,row.Type
                f.acknowledge(row,'started');gun:setCurrentAmmoCount(0);f.acknowledge(row,'completed')
            else
                for i=1,capacity do row:animEvent('playReloadSound',nil) end
                row:animEvent('unloadFinished',nil)
            end
        elseif row.Type=='ISReloadWeaponAction' then
            assert(not body and row.gun==gun and p.primary==gun and (p.secondary==gun)==shotgun)
            body=row
            e.PZSurvivorToolkit.ActionQueueLifecycle.started(row)
            if client then
                row.toolkitNativeTransaction,row.toolkitNativeKind=71,row.Type
                f.acknowledge(row,'started')
                inventory:Remove(first);gun:setCurrentAmmoCount(capacity)
                f.acknowledge(row,'completed')
            else
                row:animEvent('loadFinished',nil)
            end
        elseif row.Type=='ISChamberRound' or row.Type=='ISRackFirearm' then
            assert(body and not child and row.gun==gun and row.toolkitQueueOperation==body.toolkitQueueOperation
                and row.Type==(level>=5 and 'ISChamberRound' or 'ISRackFirearm')
                and gun:getCurrentAmmoCount()==capacity and not gun:isRoundChambered() and not first.container)
            child=row
            if client then
                row.toolkitNativeTransaction,row.toolkitNativeKind=72,row.Type
                f.acknowledge(row,'started')
            end
            if scenario=='manual-rack' then
                e.log=function()end
                p.getVariableBoolean=function(_,key)assert(key=='isLoading');return false end
                e.ISReloadWeaponAction.OnPressRackButton(p,gun,false)
                manual=q.queue[#q.queue]
                assert(manual.Type=='ISRackFirearm' and manual.gun==gun and manual.toolkitQueueOperation~=body.toolkitQueueOperation)
                menu.readItem(tail,0)
            end
            if level<5 then
                if client then row:rackBullet()
                else row:animEvent('rackBullet',nil);row:animEvent('rackingFinished',nil) end
            elseif scenario~='stop-before' then
                -- SP can pay during update and reach complete later. Host
                -- delivers the same effect separately from the terminal.
                if client then assert(row:complete()) else row:chamberRound() end
            end
            if scenario=='stop-before' or scenario=='stop-after' then
                p.isRunning=function()return true end
                f.phase(row,'stop');f.remove(row)
                if client then f.acknowledge(row,'canceled') end
                q:tick()
                local paid=scenario=='stop-after'
                assert(not q.current and #q.queue==0 and not p.readItem and gun.container==inventory and p.primary==gun
                    and gun:getCurrentAmmoCount()==capacity and gun:isRoundChambered()==paid and not first.container
                    and (spare.container==nil)==paid and debits==(paid and 1 or 0),
                    'stopping the chamber child replayed work, changed a debit or restored the firearm')
                return
            end
            waiting=client
        elseif row.Type=='ISQueueActionsAction' then row:update() end
        if client and row.Type=='ISReadABook' then assert(row:complete()) end
        if row~=stopped then f.dispatch(row,'perform') end
        if stale and row.Type=='ISInventoryTransferAction' and row.destContainer==f.source then
            f.source:DoRemoveItem(gun)
            local decoy=f.tool(3991,'Base.Shotgun',f.source)
            assert(decoy~=gun)
        end
    end
    assert(not manual,'the separate rack command disappeared from the queue')
    assert(body and child and not waiting and not q.current and p.readItem==tail and p.readCount==1)
    if refused then
        local moved=scenario=='refused-moved'
        assert(stopped and #f.transactions==2 and gun.container==(moved and f.source or inventory),
            'failure lost the shotgun or replayed a transfer')
        assert(gun:isRoundChambered() and debits==1 and not first.container and not spare.container)
        assert(gun:getCurrentAmmoCount()==(unload and 0 or capacity))
        local held=equip and not moved
        assert(p.primary==(held and gun or primary) and p.secondary==(held and gun or secondary))
        return
    end
    if reselect then
        assert(returns==(unload and 2 or 1) and gun:isRoundChambered() and debits==1 and not first.container and not spare.container,
            'second selection lost an exact return or changed the native chamber debit')
        assert(gun:getCurrentAmmoCount()==(unload and 0 or capacity) and (client or outputs==(unload and capacity or 0)))
        if equip then
            assert(gun.container==inventory and p.primary==gun and p.secondary==gun)
        else
            assert((stale and not gun.container or not stale and gun.container==f.source) and p.primary==primary and p.secondary==secondary)
        end
        return
    end
    if scenario=='no-debit' then
        assert(gun.container==inventory and p.primary==gun and not gun:isRoundChambered()
            and gun:getCurrentAmmoCount()==capacity and spare.container==inventory and debits==0,
            'an ineffective native completion earned a return')
        return
    end
    assert(not first.container and gun:isRoundChambered() and gun:getCurrentAmmoCount()==(level>=5 and capacity or capacity-1)
        and debits==(level>=5 and 1 or 0) and (spare.container==nil)==(level>=5),
        'the stock chamber and rack paths must keep their distinct ammo costs')
    if scenario=='foreign' then
        assert(gun.container==inventory and p.primary==gun,'foreign chamber helper earned a return')
        return
    end
    assert(gun.container==f.source and p.primary==primary and p.secondary==secondary,
        'the verified reload child did not return the firearm and restore the original hands')
end

for _,kind in ipairs({'control','equip','unload','moved','unknown','ambiguous','replaced','foreign-tail'}) do
    chamberReload(true,true,5,'refused-'..kind)
end
chamberReload(false,true,5,'foreign')
chamberReload(false,true,5,'no-debit')
chamberReload(true,true,5,'late-debit')
for _,client in ipairs({false,true})do
    chamberReload(client,true,4)
    chamberReload(client,true,5)
    chamberReload(client,true,5,'one-hand')
    chamberReload(client,true,5,'manual-rack')
    for _,editor in ipairs({true,false})do
        chamberReload(client,editor,5,'return-equip')
        chamberReload(client,editor,5,'return-unload')
        chamberReload(client,editor,5,'return-stale')
        chamberReload(client,editor,5,'return-cancel')
    end
    chamberReload(client,false,5)
    chamberReload(client,true,5,'stop-before')
    chamberReload(client,false,5,'stop-after')
end

local function rackResultIdentity(client)
    local f,gun=fixture(client,true,true)
    local e,p,inventory,queue=f.env,f.player,f.inventory,f.queue
    f.source:DoRemoveItem(gun);inventory:AddItem(gun)
    gun:setCurrentAmmoCount(1)
    e.ISInventoryPaneContextMenu.onRackGun(p,gun)

    local equip=assert(queue.current)
    assert(equip.Type=='ISEquipWeaponAction' and equip.item==gun)
    f.start(equip)
    if client then assert(equip:complete());f.acknowledge(equip,'completed') end
    f.dispatch(equip,'perform')

    local rack=assert(queue.current)
    assert(rack.Type=='ISRackFirearm' and rack.gun==gun and p.primary==gun)
    f.start(rack)
    e.PZSurvivorToolkit.ActionQueueLifecycle.started(rack)
    if client then
        rack.toolkitNativeTransaction,rack.toolkitNativeKind=73,rack.Type
        f.acknowledge(rack,'started')
        rack:rackBullet()
    else
        rack:animEvent('rackBullet',nil)
        rack:animEvent('rackingFinished',nil)
    end
    assert(gun:isRoundChambered() and gun:getCurrentAmmoCount()==0)
    f.dispatch(rack,'perform')

    local cleanup=assert(queue.current)
    assert(cleanup.Type=='ISQueueActionsAction')
    inventory:DoRemoveItem(gun)
    if client then f.acknowledge(rack,'completed') end
    -- The first poll only yields to native completion. The next one must
    -- still wait for the missing weapon, even with a terminal receipt.
    assert(cleanup:waitToStart() and cleanup:waitToStart(),'rack cleanup accepted a missing gun')

    local wrongType=f.tool(gun:getID(),'Base.Pistol2',inventory)
    wrongType.class,wrongType.getCurrentAmmoCount=gun.class,gun.getCurrentAmmoCount
    assert(cleanup:waitToStart(),'rack cleanup accepted the same ID with a different type')
    inventory:DoRemoveItem(wrongType)

    local replacement=f.tool(gun:getID(),gun:getFullType(),f.source)
    replacement.class,replacement.getCurrentAmmoCount=gun.class,gun.getCurrentAmmoCount
    assert(cleanup:waitToStart(),'rack cleanup accepted a gun outside the original root inventory')
    f.source:DoRemoveItem(replacement);inventory:AddItem(replacement)
    if client then
        assert(not cleanup:waitToStart(),'Host rack cleanup rejected the current gun with the same ID and type')
    else
        assert(cleanup:waitToStart(),'SP rack cleanup accepted a different gun with the same ID and type')
        inventory:DoRemoveItem(replacement);inventory:AddItem(gun)
        assert(not cleanup:waitToStart(),'SP rack cleanup rejected the original gun')
    end
end

local function deferredHeldReload(queueEnabled)
    local f,gun=fixture(false,true,queueEnabled)
    local e,p,inventory,queue=f.env,f.player,f.inventory,f.queue
    f.source:DoRemoveItem(gun);inventory:AddItem(gun)
    p:setPrimaryHandItem(gun)
    gun:setContainsClip(true);gun:setCurrentAmmoCount(2)
    gun.getMaxAmmo=function()return 15 end
    gun.getEjectAmmoStopSound=function()end
    inventory.getItemCountRecurse=function()return 0 end
    local ejected,choices
    gun.getBestMagazine=function()
        choices=(choices or 0)+1
        return ejected
    end
    e.instanceItem=function(kind)
        assert(kind=='Base.9mmClip')
        ejected=f.tool(3798,kind);ejected.container=nil
        ejected.setCurrentAmmoCount=function(self,count)self.count=count end
        ejected.getCurrentAmmoCount=function(self)return self.count end
        ejected.getMaxAmmo=gun.getMaxAmmo
        ejected.getAmmoType=gun.getAmmoType
        return ejected
    end
    e.sendAddItemToContainer=function(box,item)
        assert(box==inventory and item==ejected and item.container==inventory)
    end
    e.require('TimedActions/ISLoadBulletsInMagazine')
    e.ISReloadWeaponAction.BeginAutomaticReload(p,gun)
    local eject,deferred=queue.queue[1],queue.queue[2]
    assert(eject.Type=='ISEjectMagazine' and deferred.Type=='ISQueueActionsAction'
        and deferred.addActionsFunction==e.ISReloadWeaponAction.ReloadBestMagazine and choices==1 and not ejected)
    f.start(eject);eject:animEvent('unloadFinished',nil);f.dispatch(eject,'perform')
    assert(queue.current==deferred and ejected and choices==1 and not gun:isContainsClip())
    f.start(deferred)
    local load,insert=queue.queue[2],queue.queue[3]
    assert(choices==2 and #queue.queue==3 and load.Type=='ISLoadBulletsInMagazine'
        and insert.Type=='ISInsertMagazine' and insert.magazine==ejected and insert.gun==gun,
        'deferred native reload must use the exact magazine issued by eject')
    assert(p:getPrimaryHandItem()==gun and gun.container==inventory,'held auto reload acquired a gun loan')
end

-- Separate context selections must retain one physical loan and the first hand
-- baseline, including a selection made after the borrowed gun is already held.
local function consecutiveSelections(client,queueEnabled,duringEject,interruption)
    local explicitBetween=interruption=='equip'
    local f,gun,clip,primary,secondary,tail=fixture(client,true,queueEnabled)
    local e,p,inventory,queue=f.env,f.player,f.inventory,f.queue
    gun:setContainsClip(true);gun:setCurrentAmmoCount(2);gun:setRoundChambered(true)
    gun.getEjectAmmoStopSound=function()end
    local ejected,issued
    e.instanceItem=function(kind)
        assert(kind=='Base.9mmClip' and not ejected,'eject must issue exactly one real magazine')
        ejected=f.tool(3798,kind);ejected.container=nil
        ejected.setCurrentAmmoCount=function(self,count)self.count=count end
        ejected.getCurrentAmmoCount=function(self)return self.count end
        return ejected
    end
    e.sendAddItemToContainer=function(box,item)
        assert(box==inventory and item==ejected and item.container==inventory)
        issued=true
    end
    local menu=e.ISInventoryPaneContextMenu
    local later=explicitBetween and f.tool(3796,'Base.Magazine',inventory)
    local selected,tailRow
    local function selectInsert()
        assert(not selected);selected=true
        if later then menu.OnPrimaryWeapon({later},0) end
        menu.onInsertMagazine(p,gun,clip)
        menu.readItem(tail,0)
        for _,row in ipairs(queue.queue)do
            if row.Type=='ISReadABook' and row.item==tail then tailRow=row end
        end
        assert(tailRow,'independent tail was not queued')
    end
    menu.onEjectMagazine(p,gun)
    local firstCleanup=queue.queue[#queue.queue]
    if not duringEject then selectInsert() end
    local reader
    if interruption=='late-read' then
        -- The addAfter wrapper copies the operation token even to a row the
        -- second menu never queued. Recheck the chain when cleanup runs.
        local nextBody
        for _,action in ipairs(queue.queue)do
            if action.Type=='ISInsertMagazine' then nextBody=action end
        end
        assert(firstCleanup.Type=='ISQueueActionsAction' and nextBody and nextBody.toolkitQueueOperation
            and nextBody.toolkitQueueOperation==firstCleanup.toolkitQueueOperation,'expected an admitted chain')
        reader=e.ISReadABook:new(p,f.book(3795,inventory))
        local _,added=e.ISTimedActionQueue.addAfter(firstCleanup,reader)
        assert(added==reader and reader.toolkitQueueOperation==nextBody.toolkitQueueOperation,'the inserted row must share the token')
    end
    local eject,insert,read,explicitEquip
    local pickups,returns,preparations=0,0,0
    local pending,trace={},{}
    for _=1,50 do
        local row=queue.current
        if not row then break end
        trace[#trace+1]=row.Type..':'..tostring(row.item and row.item.id)
        if row==reader then
            assert(eject and not insert and returns==1 and gun.container==f.source
                and p.primary==primary and p.secondary==secondary,
                'a late unrelated row inherited the borrowed gun through the shared token')
            return
        end
        -- Owned commands deliberately yield on their first wait probe.
        if row.Type=='ISQueueActionsAction' then row:waitToStart() end
        if row.Type=='ISQueueActionsAction' and row:waitToStart() then
            assert(client and #pending>0 and gun.container==inventory,
                'settlement must retain the gun while exact firearm receipts are delayed: '
                    ..tostring(client)..'/'..tostring(queueEnabled)..'/'..tostring(duringEject)..'/'..tostring(explicitBetween)
                    ..' pending='..#pending..' eject='..tostring(eject~=nil)..' insert='..tostring(insert~=nil))
            assert(row:waitToStart(),'settlement consumed a missing terminal receipt')
            for _,body in ipairs(pending)do f.acknowledge(body,'completed')end
            pending={}
            assert(not row:waitToStart(),'exact terminal receipts did not release settlement: '..tostring(queueEnabled)
                ..'/'..tostring(duringEject)..'/'..tostring(explicitBetween)
                ..' eject='..tostring(eject~=nil)..' insert='..tostring(insert~=nil))
        end
        f.start(row)
        if row.Type=='ISInventoryTransferAction' then
            if row.item==gun and row.item.container==row.srcContainer then
                if row.destContainer==inventory then pickups=pickups+1
                elseif row.destContainer==f.source then
                    returns=returns+1
                    assert(explicitBetween or reader or insert,'gun made a round trip between adjacent commands')
                end
            end
            if client then
                if f.transactions[row.transactionId] then f.deliver(row)
                else assert(row.item.container==row.destContainer,'native transfer skipped an unpaid item') end
            end
        elseif row.Type=='ISEquipWeaponAction' or row.Type=='ISUnequipAction' then
            if row.Type=='ISEquipWeaponAction' and row.item==gun then preparations=preparations+1 end
            if client then
                if row.Type=='ISUnequipAction' then
                    row.toolkitNativeTransaction,row.toolkitNativeKind=97,row.Type
                    f.acknowledge(row,'started')
                end
                assert(row:complete());f.acknowledge(row,'completed')
            end
            if later and row.item==later and not insert then
                assert(eject,'explicit selection moved before the eject body')
                explicitEquip=true
            end
        elseif row.Type=='ISEjectMagazine' or row.Type=='ISInsertMagazine' then
            assert(row.gun==gun and p.primary==gun and gun.container==inventory,
                'context body lost its exact borrowed gun')
            e.PZSurvivorToolkit.ActionQueueLifecycle.started(row)
            if client then
                row.toolkitNativeTransaction=row.Type=='ISEjectMagazine' and 71 or 72
                row.toolkitNativeKind=row.Type
                f.acknowledge(row,'started')
            end
            if row.Type=='ISEjectMagazine' then
                assert(not eject);eject=row
                if duringEject then selectInsert() end
                -- Host's server storage effect uses the unchanged stock body;
                -- its terminal packet remains a separate delayed input.
                if client then row:unloadAmmo() else row:animEvent('unloadFinished',nil) end
                assert(issued and ejected.container==inventory and ejected:getCurrentAmmoCount()==2
                    and not gun:isContainsClip() and gun:getCurrentAmmoCount()==0,
                    'the stock eject output was lost or manufactured')
            else
                assert(eject and not insert and row.magazine==clip and clip.container==inventory)
                assert(not later or explicitEquip,'intervening explicit selection was fused away')
                insert=row
                if client then row:loadAmmo() else row:animEvent('loadFinished',nil) end
            end
            if client then
                if explicitBetween then f.acknowledge(row,'completed')
                else pending[#pending+1]=row end
            end
        end
        if row.Type=='ISQueueActionsAction' then row:update() end
        if row.Type=='ISReadABook' then
            assert(row==tailRow and row.item==tail and insert and not read,
                'context chaining replaced or reordered the independent tail')
            assert(gun.container==f.source and p.primary==(later or primary) and p.secondary==secondary,
                'context chaining did not settle before the independent tail: '
                    ..tostring(client)..'/'..tostring(queueEnabled)..'/'..tostring(duringEject)..'/'..tostring(explicitBetween)
                    ..' gun='..tostring(gun.container and gun.container.kind)
                    ..' source='..tostring(gun.container==f.source)
                    ..' primary='..tostring(p.primary and p.primary.id)
                    ..' expected='..tostring((later or primary).id)
                    ..' secondary='..tostring(p.secondary and p.secondary.id)
                    ..' trace='..table.concat(trace,' '))
            if client then assert(row:complete()) end
            read=true
        end
        f.dispatch(row,'perform')
    end
    assert(not reader,'the late independent row never reached the front of the queue')
    assert(eject and insert and read and #pending==0 and not queue.current,
        'consecutive context selections or their exact terminal receipts did not finish: '
            ..tostring(client)..'/'..tostring(queueEnabled)..'/'..tostring(duringEject)..'/'..tostring(explicitBetween)
            ..' eject='..tostring(eject~=nil)..' insert='..tostring(insert~=nil)..' read='..tostring(read)
            ..' pending='..#pending..' current='..tostring(queue.current and queue.current.Type)
            ..' trace='..table.concat(trace,' '))
    assert(gun.container==f.source and p.primary==(later or primary) and p.secondary==secondary,
        'the borrowed gun or original hand endpoints did not return')
    assert(issued and ejected.container==inventory and ejected:getCurrentAmmoCount()==2
        and not clip.container and gun:isContainsClip() and gun:getCurrentAmmoCount()==4 and gun:isRoundChambered(),
        'eject output and consumed insert input must remain the stock paid result')
    if not explicitBetween then
        assert(pickups==1 and returns==1 and preparations==1,
            'adjacent context selections must share one paid gun pickup and preparation: '
                ..tostring(pickups)..'/'..tostring(returns)..'/'..tostring(preparations))
    end
    assert(p.readItem==tail and p.readCount==1,'independent tail changed its native effect')
end

-- Different context commands may share only their exact temporary gun and
-- earned grip. An independent hand choice splits that ownership at its slot.
local function sameGunSequence(client,queueEnabled,rootOnly,duringBody,barrier,integral,explicitAfter)
    local f,gun,clip,primary,secondary,tail=fixture(client,true,queueEnabled)
    local e,p,inventory,queue=f.env,f.player,f.inventory,f.queue
    local destination=rootOnly and inventory or f.source
    if rootOnly then f.source:DoRemoveItem(gun);inventory:AddItem(gun) end
    gun.getCondition=function()return 10 end
    gun.getEjectAmmoStopSound=function()end
    gun.isInsertAllBulletsReload=function()return false end
    gun.getEjectAmmoSound=function()end
    local outputs,inputs,removed={},{},{}
    e.instanceItem=function(kind)
        assert(kind=='Base.Bullets9mm' or kind=='Base.9mmClip','unexpected native firearm output')
        local item=f.tool(3800+#outputs,kind)
        item.container=nil
        item.getCurrentAmmoCount=function(self)return self.ammo or 0 end
        item.setCurrentAmmoCount=function(self,count)self.ammo=count end
        outputs[#outputs+1]=item
        return item
    end
    e.sendAddItemToContainer=function(box,item)
        assert(box==inventory and outputs[#outputs]==item and item.container==inventory,
            'native output did not enter the real actor root')
    end
    if integral then
        local _,ammoBag=f.createCarriedBag(3797)
        inputs={f.tool(3780,'Base.Bullets9mm',ammoBag),f.tool(3781,'Base.Bullets9mm',ammoBag)}
        gun.getMagazineType=function()end
        gun.getMaxAmmo=function()return 6 end
        gun.needToBeClosedOnceReload=function()return false end
        local function ammunition(where)
            local values={}
            for _,item in ipairs(inputs)do
                if item.container and (not where or item.container==where)then values[#values+1]=item end
            end
            local items=f.list(values)
            items.remove=function(self,item)
                for index,value in ipairs(self.values)do
                    if value==item then table.remove(self.values,index);return end
                end
                error('native reload removed an unrelated bullet')
            end
            return items
        end
        inventory.getItemCountRecurse=function()return ammunition():size()end
        inventory.getSomeTypeRecurse=function()return ammunition()end
        inventory.getSomeType=function(self)return ammunition(self)end
        e.sendRemoveItemFromContainer=function(box,item)
            assert(box==inventory and (item==inputs[1] or item==inputs[2]) and not removed[item])
            removed[item]=true
        end
    else
        gun:setContainsClip(true);gun:setCurrentAmmoCount(2);gun:setRoundChambered(true)
    end
    local menu=e.ISInventoryPaneContextMenu
    local later=barrier and f.tool(3796,'Base.Hammer',inventory)
    local selected,bodyCount,rackCount,pickups,returns,preparations=false,0,0,0,0,0
    local pending,firstToken,child,childTerminal=false,nil,nil,false
    local function selectRest()
        assert(not selected);selected=true
        if later then menu.OnPrimaryWeapon({later},0) end
        if integral then menu.onUnloadBulletsFromFirearm(p,gun)
        else menu.onEjectMagazine(p,gun);menu.onRackGun(p,gun) end
        if explicitAfter then menu.OnPrimaryWeapon({gun},0) end
        menu.readItem(tail,0)
    end
    if integral then menu.onLoadBulletsIntoFirearm(p,gun) else menu.onRackGun(p,gun) end
    if not duringBody then selectRest() end
    local trace={}
    for _=1,90 do
        local row=queue.current
        if not row then break end
        trace[#trace+1]=row.Type
        if row.Type=='ISQueueActionsAction' then
            row:waitToStart()
            if row:waitToStart() then
                assert(client and pending and gun.container==inventory and p.primary==gun,
                    'same-gun cleanup waited without an exact pending body: '..table.concat(trace,' '))
                assert(row:waitToStart(),'cleanup consumed the missing exact terminal')
                if duringBody=='cleanup' and not selected then selectRest() end
                if pending==child then
                    assert(bodyCount==1,'successor started before generated child terminal')
                    childTerminal=true
                end
                f.acknowledge(pending,'completed');pending=false
                assert(not row:waitToStart(),'exact terminal failed to release shared preparation')
            end
        end
        f.start(row)
        if row.Type=='ISInventoryTransferAction' then
            if row.item==gun and gun.container==row.srcContainer then
                if row.destContainer==inventory then pickups=pickups+1
                else
                    returns=returns+1
                    assert(barrier or bodyCount==(integral and 2 or 3),
                        'same gun returned between dependent commands: '..table.concat(trace,' '))
                end
            end
            if client then
                if f.transactions[row.transactionId] then f.deliver(row)
                else assert(row.item.container==row.destContainer) end
            end
        elseif row.Type=='ISEquipWeaponAction' or row.Type=='ISUnequipAction' then
            if row.Type=='ISEquipWeaponAction' and row.item==gun then preparations=preparations+1 end
            if client then
                if row.Type=='ISUnequipAction' then
                    row.toolkitNativeTransaction,row.toolkitNativeKind=97+bodyCount,row.Type
                    f.acknowledge(row,'started')
                end
                assert(row:complete(),'redundant native equip rejected the same-gun sequence')
                f.acknowledge(row,'completed')
            end
        elseif row.Type=='ISRackFirearm' or row.Type=='ISEjectMagazine'
            or row.Type=='ISReloadWeaponAction' or row.Type=='ISUnloadBulletsFromFirearm' then
            assert(row.gun==gun and p.primary==gun and gun.container==inventory,
                'same-gun body lost its exact paid preparation: '..tostring(client)..'/'..tostring(queueEnabled)
                    ..'/'..tostring(rootOnly)..'/'..tostring(duringBody)..'/'..tostring(barrier)..'/'..tostring(integral)
                    ..' '..table.concat(trace,' '))
            local generated=integral and row.Type=='ISRackFirearm'
            if generated then
                assert(bodyCount==1 and not child,'native reload generated the wrong rack child');child=row
            else
                bodyCount=bodyCount+1
                if not firstToken then firstToken=row.toolkitQueueOperation
                elseif not barrier then
                    assert(row.toolkitQueueOperation==firstToken,'adjacent same-gun command lost preparation ancestry')
                end
                if integral and bodyCount==2 then
                    assert(child and (not client or childTerminal),'handoff preceded the exact native chamber child')
                end
            end
            if duringBody==true and not selected then selectRest() end
            e.PZSurvivorToolkit.ActionQueueLifecycle.started(row)
            if client then
                row.toolkitNativeTransaction,row.toolkitNativeKind=100+bodyCount+(generated and 4 or 0),row.Type
                f.acknowledge(row,'started')
            end
            if row.Type=='ISRackFirearm' then
                rackCount=rackCount+1
                if client then row:rackBullet()
                else row:animEvent('rackBullet',nil);row:animEvent('rackingFinished',nil) end
            elseif row.Type=='ISEjectMagazine' then
                if client then row:unloadAmmo() else row:animEvent('unloadFinished',nil) end
            elseif row.Type=='ISReloadWeaponAction' then
                if client then
                    -- Model only authoritative server payment; the unchanged
                    -- native client perform below inserts its real rack child.
                    for _,item in ipairs(inputs)do
                        assert(item.container==inventory);inventory:Remove(item)
                        e.sendRemoveItemFromContainer(inventory,item)
                    end
                    gun:setCurrentAmmoCount(#inputs)
                else
                    for _=1,#inputs do row:animEvent('loadFinished',nil) end
                end
            elseif row.Type=='ISUnloadBulletsFromFirearm' then
                if client then
                    -- Server anim delivery uses the stock mutation in SP;
                    -- this Host model keeps transport separate from effects.
                    gun:setCurrentAmmoCount(0)
                else
                    row:animEvent('playReloadSound',nil);row:animEvent('unloadFinished',nil)
                end
            else error('unexpected same-gun body '..row.Type) end
            if client then
                assert(not pending,'a second body ran before the previous exact terminal')
                if integral and row.Type=='ISReloadWeaponAction' then f.acknowledge(row,'completed')
                else pending=row end
            end
        elseif row.Type=='ISReadABook' then
            assert(row.item==tail and bodyCount==(integral and 2 or 3) and not pending,
                'independent tail ran before dependent native bodies settled')
            assert(gun.container==(explicitAfter and inventory or destination)
                and p.primary==(explicitAfter and gun or later or primary) and p.secondary==secondary,
                'same-gun chain lost its first hand baseline or explicit hand choice')
            if client then assert(row:complete()) end
        end
        if row.Type=='ISQueueActionsAction' then row:update() end
        f.dispatch(row,'perform')
    end
    assert(selected and not queue.current and p.readCount==1 and not pending,
        'same-gun sequence or independent tail did not finish: '..table.concat(trace,' '))
    if not barrier then
        assert(pickups==(rootOnly and 0 or 1) and returns==((rootOnly or explicitAfter) and 0 or 1)
            and preparations==(explicitAfter and 2 or 1),
            'adjacent commands repeated the physical loan or temporary grip: '..tostring(client)..'/'..tostring(rootOnly)
                ..' explicit='..tostring(explicitAfter)..' pickups='..pickups..' returns='..returns..' equips='..preparations)
    end
    if integral then
        assert(removed[inputs[1]] and removed[inputs[2]] and not inputs[1].container and not inputs[2].container
            and gun:getCurrentAmmoCount()==0 and gun:isRoundChambered() and rackCount==1,
            'integral sequence refunded exact inputs or replayed its native chamber child')
        if not client then
            assert(#outputs==1 and outputs[1]:getFullType()=='Base.Bullets9mm' and outputs[1].container==inventory,
                'stock integral unload lost or manufactured the exact paid loose round')
        end
    else
        assert(rackCount==2 and #outputs==3 and outputs[1]:getFullType()=='Base.Bullets9mm'
            and outputs[2]:getFullType()=='Base.9mmClip' and outputs[2]:getCurrentAmmoCount()==1
            and outputs[3]:getFullType()=='Base.Bullets9mm' and not gun:isContainsClip()
            and gun:getCurrentAmmoCount()==0 and not gun:isRoundChambered(),
            'rack/eject/rack changed stock round or magazine payment')
        for _,item in ipairs(outputs)do assert(item.container==inventory,'native output borrowed an unrelated return') end
    end
end

for _,enabled in ipairs({false,true})do
    sameGunSequence(false,enabled,false,false,false,false)
    sameGunSequence(true,enabled,true,true,false,false)
    sameGunSequence(true,enabled,false,false,true,false)
    sameGunSequence(false,enabled,false,false,false,true)
end
sameGunSequence(true,true,true,false,false,true)
sameGunSequence(true,true,false,'cleanup',false,false)
sameGunSequence(false,true,false,false,false,false,true)
sameGunSequence(true,true,false,false,false,false,true)

-- Run input is the stock firearm interruption: insert/rack allow walking.
-- Java's input decision/removal is modeled; all Lua stop/reset paths are real.
local function manualStop(client,queueEnabled,force,stage,terminal,laterIntent)
    local f,gun,clip,primary,secondary,tail=fixture(client,true,queueEnabled)
    local e,p,inventory,queue=f.env,f.player,f.inventory,f.queue
    e.PZSurvivorToolkit.Settings.forceReequip=function()return force end
    local moving=false
    p.isPlayerMoving=function()return moving end
    p.pressedMovement=function()return moving end
    p.isRunning=function()return moving end
    e.ISInventoryPaneContextMenu.onInsertMagazine(p,gun,clip)
    e.ISInventoryPaneContextMenu.readItem(tail,0)
    local insert,equip
    local function start(row)
        f.start(row)
        if row.Type=='ISInsertMagazine' or row.Type=='ISRackFirearm' then
            e.PZSurvivorToolkit.ActionQueueLifecycle.started(row)
        end
        if client and (row.Type=='ISInsertMagazine' or row.Type=='ISRackFirearm') then
            row.toolkitNativeTransaction=row.Type=='ISInsertMagazine' and 81 or 82
            row.toolkitNativeKind=row.Type
            if terminal~='no-start' or row.Type~='ISRackFirearm' then f.acknowledge(row,'started') end
        end
    end
    local function finish(row)
        if row.Type=='ISInventoryTransferAction' and client then f.deliver(row) end
        if row.Type=='ISEquipWeaponAction' then
            if row.item==gun then equip=row end
            if client then assert(row:complete());f.acknowledge(row,'completed') end
        elseif row.Type=='ISInsertMagazine' then
            insert=row
            if client then row:loadAmmo();f.acknowledge(row,'completed')
            else row:animEvent('loadFinished',nil) end
        elseif row.Type=='ISQueueActionsAction' then
            row:waitToStart();row:waitToStart();row:update()
        end
        f.dispatch(row,'perform')
    end
    local stopped,trace
    trace={}
    for _=1,30 do
        local row=assert(queue.current,'firearm stop boundary disappeared: '..tostring(client)..'/'..tostring(queueEnabled)..'/'..stage..' '..table.concat(trace,' '))
        trace[#trace+1]=row.Type
        start(row)
        if (stage=='preparation' or stage=='preparation-unverified') and row.Type=='ISEquipWeaponAction' and row.item==gun
            or stage=='body' and row.Type=='ISInsertMagazine'
            or (stage=='rack' or stage=='rack-paid') and row.Type=='ISRackFirearm' then
            stopped=row
            if row.Type=='ISRackFirearm' then
                assert(insert and equip and row.gun==gun and gun:isContainsClip()
                    and not clip.container and not gun:isRoundChambered() and gun:getCurrentAmmoCount()==4,
                    'generated chamber child lost the exact paid magazine state')
                assert(not row.stopOnWalk and row.stopOnRun,'stock firearm run interruption flags changed')
                if stage=='rack-paid' then
                    -- Authoritative Host payment remains separate from its ACK.
                    if client then row:rackBullet() else row:animEvent('rackBullet',nil) end
                    assert(gun:isRoundChambered() and gun:getCurrentAmmoCount()==3)
                end
            elseif row.Type=='ISInsertMagazine' then
                assert(equip and p.primary==gun and clip.container==inventory
                    and not gun:isContainsClip() and not gun:isRoundChambered(),
                    'body stop must follow verified paid gun preparation')
            else
                assert(p.primary==primary and p.secondary==secondary,'unpaid preparation changed hands')
                if stage=='preparation-unverified' then
                    -- A replicated grip is physical state, not evidence that
                    -- this exact native equip completed successfully.
                    p.primary=gun
                end
            end
            break
        end
        finish(row)
    end
    assert(stopped and gun.container==inventory,'stop did not reach paid gun pickup')
    local gunLocation,clipLocation=gun.container,clip.container
    local rounds,chamber,contains=gun:getCurrentAmmoCount(),gun:isRoundChambered(),gun:isContainsClip()
    local stoppedPrimary,stoppedSecondary=p.primary,p.secondary
    moving=true;assert(stopped.stopOnRun,'stock action does not support run interruption')
    local tickBoundary=#(f.events.OnTick or {})
    f.phase(stopped,'stop');f.remove(stopped) -- Java retires without perform/complete.
    assert(not queue.current and #queue.queue==0 and not p.readItem,'native stop retained the independent tail')
    local function poll()
        queue:tick()
        local callbacks={}
        for index=tickBoundary+1,#(f.events.OnTick or {})do callbacks[#callbacks+1]=f.events.OnTick[index] end
        for _,callback in ipairs(callbacks)do callback() end
    end
    poll()
    assert(not queue.current and p.primary==stoppedPrimary and p.secondary==stoppedSecondary,
        'ForceReequip interrupted ongoing movement')
    moving=false
    local manual
    if laterIntent then
        manual=f.tool(3795,'Base.Hammer',inventory)
        e.ISInventoryPaneContextMenu.OnPrimaryWeapon({manual},0)
    end
    if client and stage~='preparation' and stage~='preparation-unverified' then
        poll()
        assert((manual or not queue.current) and p.primary==stoppedPrimary and p.secondary==stoppedSecondary,
            'missing native cancellation receipt restored firearm hands')
        for _,callback in ipairs(f.events.OnServerCommand or {})do
            callback('PZSurvivorToolkitActions','State',{protocol=1,player=p:getOnlineID(),
                transaction=stopped.toolkitNativeTransaction,kind=stopped.Type,
                token='00000000-0000-0000-0000-000000000002',state='canceled'})
        end
        poll()
        assert((manual or not queue.current) and p.primary==stoppedPrimary and p.secondary==stoppedSecondary,
            'foreign native cancellation receipt restored firearm hands')
    end
    if client and terminal~='missing' and terminal~='no-start' then f.acknowledge(stopped,terminal or 'canceled') end
    poll()
    local restore=false -- Unfinished native work never earns automatic cleanup.
    for _=1,15 do
        local row=queue.current
        if not row then break end
        assert(row.Type=='ISEquipWeaponAction' or row.Type=='ISUnequipAction'
            or row.Type=='ISQueueActionsAction','stop replayed firearm work or an inventory return')
        if row.Type=='ISEquipWeaponAction' then
            assert(row.item==manual or restore and (row.item==primary or row.item==secondary),
                'unconfirmed stop manufactured prior-hand restoration')
        end
        start(row)
        if client and row.Type=='ISUnequipAction' then
            row.toolkitNativeTransaction,row.toolkitNativeKind=89,row.Type
            f.acknowledge(row,'started');assert(row:complete());f.acknowledge(row,'completed')
        end
        finish(row)
    end
    assert(not queue.current,'hands-only continuation did not settle')
    assert(p.primary==(manual or (restore and primary or stoppedPrimary))
        and p.secondary==(restore and secondary or stoppedSecondary),
        'firearm stop lost paid grip ownership or newer intent: '..tostring(client)..'/'..tostring(queueEnabled)
            ..'/'..tostring(force)..'/'..stage..'/'..tostring(terminal))
    assert(gun.container==gunLocation and clip.container==clipLocation
        and gun:getCurrentAmmoCount()==rounds and gun:isRoundChambered()==chamber and gun:isContainsClip()==contains,
        'stop returned pocket gear, refunded consumed input or replayed partial chamber state')
    assert(not p.readItem and not p.readCount,'native reset replayed the independent tail')
end
for _,client in ipairs({false,true})do
    for _,enabled in ipairs({false,true})do
        for _,force in ipairs({false,true})do
            for _,stage in ipairs({'preparation','preparation-unverified','body','rack','rack-paid'})do manualStop(client,enabled,force,stage) end
        end
        manualStop(client,enabled,true,'rack','canceled',true)
        if client then
            for _,terminal in ipairs({'missing','no-start','completed','rejected'})do manualStop(true,enabled,true,'rack',terminal) end
        end
    end
end

consecutiveSelections(false,true,false,'late-read')
fixture(false,false,true)
rackResultIdentity(false)
rackResultIdentity(true)
for _,enabled in ipairs({false,true}) do
    check(false,enabled)
    check(true,enabled)
    check(false,enabled,true)
    check(true,enabled,true)
    check(true,enabled,false,'proxy')
    check(true,enabled,false,'clear')
    deferredHeldReload(enabled)
    for _,client in ipairs({false,true})do
        consecutiveSelections(client,enabled,false)
        consecutiveSelections(client,enabled,true)
        consecutiveSelections(client,enabled,false,'equip')
    end
end
if TestCoverage then TestCoverage('source-contract','passed','Stock insert/reload, context chains, native run stops before/after paid preparation and chamber debit, exact cancellation receipts, pocket state and newer hand intent.') end
