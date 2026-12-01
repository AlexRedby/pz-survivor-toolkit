-- Run both stock attachment menu callbacks and bodies through the actual queue.
-- Java/server equipment, attachment fields and inventory delivery are explicit.
if not NativeActionRoot then
    if TestCoverage then TestCoverage('source-contract','skipped','Weapon attachment tests require game Lua.') end
    return
end
local create=assert(loadfile(ProjectRoot..'/tests/support/borrowing_composition.lua'))()
local function fixture(client,install,queueEnabled,sameBag)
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
                nativeFunction(path,'ISInventoryPaneContextMenu.onUpgradeWeapon = function(')
                nativeFunction(path,'ISInventoryPaneContextMenu.onRemoveUpgradeWeapon = function(')
                e.predicateNotBroken=function(item)return not item:isBroken()end
            end
        end})
    local e,p,inventory=f.env,f.player,f.inventory
    local gun=f.tool(2401,'Base.HuntingRifle',f.source);gun.class='HandWeapon'
    local toolBag=f.source
    if not sameBag then local _, separate=f.createCarriedBag(2499);toolBag=separate end
    local screw=f.tool(2402,'Base.Screwdriver',toolBag)
    local part=f.tool(2403,'Base.x2Scope',install and inventory or nil);part.class='WeaponPart'
    local primary=f.tool(2404,'Base.Book',inventory);primary.class='Literature'
    local secondary=f.tool(2405,'Base.Pencil',inventory)
    local tail=f.book(2406,inventory)
    p.primary,p.secondary=primary,secondary
    p.isEquipped=function(self,item)return self.primary==item or self.secondary==item end
    local worn=p:getWornItems()
    worn.contains=function()return false end
    p.getWornItems=function()return worn end
    p.removeWornItem=function()end
    p.isTimedActionInstant=function()return false end
    screw.hasTag=function(_,tag)return tag==e.ItemTag.SCREWDRIVER end
    inventory.getFirstTagEvalRecurse=function(_,tag,predicate)
        if screw:hasTag(tag) and predicate(screw) then return screw end
    end
    inventory.getItemWithIDRecursiv=function(self,id)return self:getItemById(id) or f.source:getItemById(id) or toolBag:getItemById(id)end
    inventory.Remove=inventory.DoRemoveItem
    part.getPartType=function()return 'Scope'end
    part.canAttach=function(_,actor,weapon)return actor==p and weapon==gun end
    part.canDetach=part.canAttach
    gun.getSwingAnim=function()return 'Rifle'end
    gun.attachment=not install and part or nil
    if not install then part.container=nil end
    gun.getWeaponPart=function(self,slot)if slot=='Scope'then return self.attachment end end
    local paid=0
    gun.attachWeaponPart=function(self,actor,item)
        assert(actor==p and not self.attachment and item==part and item.container==inventory)
        self.attachment=item;paid=paid+1
    end
    gun.detachWeaponPart=function(self,actor,item)
        assert(actor==p and self.attachment==item and item==part)
        self.attachment=nil;paid=paid+1
    end
    e.syncHandWeaponFields=function(actor,item)assert(actor==p and item==gun)end
    e.sendRemoveItemFromContainer=function(box,item)assert(box==inventory and item==part and not part.container)end
    e.sendAddItemToContainer=function(box,item)assert(box==inventory and item==part and part.container==inventory)end

    e.PZSurvivorToolkit.Settings.forceReequip=function()return false end
    e.require('PZSurvivorToolkit/ActionQueueTidyIntent')
    e.require('PZSurvivorToolkit/ActionQueueWorldScrap')
    local adapter=e.require('PZSurvivorToolkit/ActionQueueWeaponUpgrades')
    local name=install and 'onUpgradeWeapon' or 'onRemoveUpgradeWeapon'
    local menu=e.ISInventoryPaneContextMenu
    local original=menu[name]
    adapter.install()
    assert(menu[name]~=original,'stock attachment menu was not bound: '..name)
    return f,gun,screw,part,primary,secondary,tail,toolBag,function()return paid end
end
local function check(client,install,queueEnabled,chooseLater,sameBag)
    local f,gun,screw,part,primary,secondary,tail,toolBag,paid=fixture(client,install,queueEnabled,sameBag)
    local e,p,inventory=f.env,f.player,f.inventory
    local menu=e.ISInventoryPaneContextMenu
    menu[install and 'onUpgradeWeapon' or 'onRemoveUpgradeWeapon'](gun,part,p)
    local later=chooseLater and f.tool(2407,'Base.Magazine',inventory)
    if later then menu.OnPrimaryWeapon({later},0) end
    menu.readItem(tail,0)
    local kind=install and 'ISUpgradeWeapon' or 'ISRemoveWeaponUpgrade'
    local body,read
    local trace={}
    for _,pending in ipairs(f.queue.queue) do
        trace[#trace+1]='pending-'..pending.Type..':'..tostring(pending.item and pending.item.id)
    end

    for _=1,30 do
        local row=f.queue.current
        if not row then break end
        trace[#trace+1]=row.Type..":"..tostring(row.item and row.item.id)..":"..tostring(row.destContainer and row.destContainer.kind)
        if row.Type=='ISQueueActionsAction' and row:waitToStart() then
            assert(not row:waitToStart(),'settlement should be ready after exact native effects')
        end
        f.start(row)
        local equip=row.Type=='ISEquipWeaponAction' or row.Type=='ISUnequipAction'
        if row.Type=='ISInventoryTransferAction' and client then f.deliver(row) end
        if equip and client then
            if row.Type=='ISUnequipAction' then
                row.toolkitNativeTransaction,row.toolkitNativeKind=97,row.Type
                f.acknowledge(row,'started')
            end
            assert(row:complete())
            f.acknowledge(row,'completed')
        end
        if row.Type==kind then
            assert(not body and p.primary==screw and (not install or p.secondary==part))
            body=row
            e.PZSurvivorToolkit.ActionQueueLifecycle.started(row)
            if client then
                row.toolkitNativeTransaction,row.toolkitNativeKind=99,row.Type
                f.acknowledge(row,'started')
                assert(row:complete())
                f.acknowledge(row,'completed')
            end
        end
        if row.Type=='ISQueueActionsAction' then row:update() end
        if row.Type=='ISReadABook' then read=true end
        if row.Type=='ISInventoryTransferAction' and sameBag then
            -- Native transfers with distinct timings may reuse the first row
            -- and allocate another transaction before its final perform.
            f.phase(row,'perform')
            for _=1,5 do
                if #row.queueList==0 then break end
                if client then f.deliver(row) end
                f.phase(row,'perform')
            end
            assert(#row.queueList==0,'native transfer failed to complete all grouped members')
            if not client then f.phase(row,'complete') end
            f.remove(row);f.queue:tick()
        else
            f.dispatch(row,'perform')
        end
    end
    assert(body and paid()==1 and read and not f.queue.current,'native attachment and independent tail did not finish'..': '..tostring(client)..' '..tostring(queueEnabled)..' '..tostring(paid())..' '..tostring(read)..'; '..table.concat(trace,' '))
    assert(gun.container==f.source and screw.container==toolBag,'the exact borrowed gun and tool must return: '..tostring(client)..' '..tostring(queueEnabled)..' '..tostring(gun.container and gun.container.kind)..' '..tostring(screw.container and screw.container.kind)..'; '..table.concat(trace,' '))
    assert(p.primary==(later or primary) and p.secondary==secondary,'original grips must return: '..tostring(client)..' '..tostring(queueEnabled)..' '..tostring(p.primary and p.primary.id)..' '..tostring(p.secondary and p.secondary.id)..'; '..table.concat(trace,' '))
    if install then assert(gun.attachment==part and not part.container)
    else assert(not gun.attachment and part.container==inventory) end
end
-- The unchanged native stop clears work. ForceReequip may retain only grips
-- paid by this operation; its canceled Host transaction is separate evidence.
local function manualStop(client,queueEnabled,force,stage,terminal,laterIntent)
    local f,gun,screw,part,primary,secondary,tail,toolBag,paid=fixture(client,true,queueEnabled)
    local e,p,inventory,queue=f.env,f.player,f.inventory,f.queue
    e.PZSurvivorToolkit.Settings.forceReequip=function()return force end
    local moving=false
    p.isPlayerMoving=function()return moving end
    p.pressedMovement=function()return moving end
    p.isRunning=function()return moving end
    e.ISInventoryPaneContextMenu.onUpgradeWeapon(gun,part,p)
    e.ISInventoryPaneContextMenu.readItem(tail,0)
    local function atBoundary(row)
        return stage=='preparation'and row.Type=='ISEquipWeaponAction'and row.item==part
            or stage=='tool-preparation'and row.Type=='ISEquipWeaponAction'and row.item==screw
            or stage=='pickup'and row.Type=='ISInventoryTransferAction'and row.item==screw
            or stage=='body'and row.Type=='ISUpgradeWeapon'
    end
    local function start(row)
        f.start(row,terminal=='no-start'and atBoundary(row))
        if row.Type=='ISUpgradeWeapon'then
            e.PZSurvivorToolkit.ActionQueueLifecycle.started(row)
            if client then
                row.toolkitNativeTransaction,row.toolkitNativeKind=81,row.Type
                if terminal~='no-start'then f.acknowledge(row,'started')end
            end
        end
    end
    local function finish(row)
        if row.Type=='ISInventoryTransferAction'and client then f.deliver(row)end
        if client and row.Type=='ISEquipWeaponAction'then
            assert(row:complete());f.acknowledge(row,'completed')
        elseif client and row.Type=='ISUnequipAction'then
            row.toolkitNativeTransaction,row.toolkitNativeKind=89,row.Type
            f.acknowledge(row,'started');assert(row:complete());f.acknowledge(row,'completed')
        elseif row.Type=='ISQueueActionsAction'then
            row:waitToStart();row:waitToStart();row:update()
        end
        f.dispatch(row,'perform')
    end
    local stopped,trace=nil,{}
    for _=1,30 do
        local row=assert(queue.current,'attachment stop boundary disappeared: '..stage..' '..table.concat(trace,' '))
        trace[#trace+1]=row.Type..':'..tostring(row.item and row.item.id)
        start(row)
        if atBoundary(row)then stopped=row;break end
        finish(row)
    end
    assert(stopped and gun.container==inventory and not gun.attachment and paid()==0 and part.container==inventory,
        'native stop must retain exact collected gun and unpaid loose attachment')
    if stage=='preparation'then
        assert(p.primary==primary and p.secondary==secondary and screw.container==toolBag,
            'unpaid part preparation acquired a grip or screwdriver pickup')
    elseif stage=='pickup'then
        assert(p.primary==primary and p.secondary==part and screw.container==toolBag,
            'carried pickup must interrupt after the paid part grip and before screwdriver delivery')
        if client then
            local transaction=assert(f.transactions[stopped.transactionId],'native carried pickup has no allocated item transaction')
            assert(transaction.status=='pending'and transaction.source==toolBag and transaction.destination==inventory
                and #transaction.items==1 and transaction.items[1]==screw,
                'interrupted item transaction changed its exact unpaid endpoints or members')
        end
    elseif stage=='tool-preparation'then
        assert(p.primary==primary and p.secondary==part and screw.container==inventory,
            'screwdriver preparation must retain its pickup and the earlier paid secondary grip')
    else
        assert(p.primary==screw and p.secondary==part and screw.container==inventory,
            'native attachment body must follow both paid grips and exact pickups')
    end
    local locations={gun=gun.container,screw=screw.container,part=part.container}
    local stoppedPrimary,stoppedSecondary=p.primary,p.secondary
    moving=true;assert(stopped.stopOnRun,'native attachment action does not support run interruption')
    local tickBoundary=#(f.events.OnTick or{})
    f.phase(stopped,'stop');f.remove(stopped)
    assert(not queue.current and #queue.queue==0 and not p.readItem,'native attachment stop retained independent queued work')
    if client and stage=='pickup'then
        assert(f.transactions[stopped.transactionId].removed=='cancelled',
            'native carried stop did not retire the exact item transaction')
    end
    local function poll()
        queue:tick()
        local callbacks={}
        for index=tickBoundary+1,#(f.events.OnTick or{})do callbacks[#callbacks+1]=f.events.OnTick[index]end
        for _,callback in ipairs(callbacks)do callback()end
    end
    poll()
    assert(not queue.current and p.primary==stoppedPrimary and p.secondary==stoppedSecondary,
        'ForceReequip restored attachment grips during ongoing movement')
    moving=false
    local manual
    if laterIntent then
        manual=f.tool(2498,'Base.Hammer',inventory)
        e.ISInventoryPaneContextMenu.OnPrimaryWeapon({manual},0)
    end
    if client and stage~='pickup'then
        poll()
        assert((manual or not queue.current)and p.primary==stoppedPrimary and p.secondary==stoppedSecondary,
            'missing native terminal restored attachment hands')
        for _,callback in ipairs(f.events.OnServerCommand or{})do
            callback('PZSurvivorToolkitActions','State',{protocol=1,player=p:getOnlineID(),
                transaction=stopped.toolkitNativeTransaction,kind=stopped.Type,
                token='00000000-0000-0000-0000-000000000002',state='canceled'})
        end
        poll()
        assert((manual or not queue.current)and p.primary==stoppedPrimary and p.secondary==stoppedSecondary,
            'foreign native cancellation restored attachment hands')
        if terminal~='missing'and terminal~='foreign'and terminal~='no-start'then f.acknowledge(stopped,terminal or'canceled')end
    end
    poll()
    local restore=stage~='preparation'and force and not laterIntent
        and(not client or stage=='pickup'or(terminal or'canceled')=='canceled')
    for _=1,15 do
        local row=queue.current;if not row then break end
        assert(row.Type=='ISEquipWeaponAction'or row.Type=='ISUnequipAction'or row.Type=='ISQueueActionsAction',
            'manual attachment stop replayed a body, inventory return or independent tail')
        if row.Type=='ISEquipWeaponAction'then
            assert(row.item==manual or restore and(row.item==primary or row.item==secondary),
                'unconfirmed native attachment stop manufactured prior grip restoration')
        end
        start(row);finish(row)
    end
    assert(not queue.current,'attachment hands-only continuation failed to settle')
    assert(p.primary==(manual or(restore and primary or stoppedPrimary))and p.secondary==(restore and secondary or stoppedSecondary),
        'attachment stop lost exact earned grips or newer hand intent: '..tostring(client)..'/'..tostring(queueEnabled)
            ..'/'..tostring(force)..'/'..stage..'/'..tostring(terminal))
    assert(gun.container==locations.gun and screw.container==locations.screw and part.container==locations.part
        and not gun.attachment and paid()==0,'native attachment stop returned pocket gear or replayed native part payment')
    assert(not p.readItem and not p.readCount,'native attachment reset replayed the independent tail')
end
for _,client in ipairs({false,true})do
    for _,enabled in ipairs({false,true})do
        for _,force in ipairs({false,true})do
            for _,stage in ipairs({'preparation','pickup','tool-preparation','body'})do manualStop(client,enabled,force,stage)end
        end
        manualStop(client,enabled,true,'body','canceled',true)
        manualStop(client,enabled,true,'pickup','canceled',true)
        if client then
            for _,stage in ipairs({'tool-preparation','body'})do
                for _,terminal in ipairs({'missing','foreign','no-start','completed','rejected'})do manualStop(true,enabled,true,stage,terminal)end
            end
        end
    end
end

for _,client in ipairs({false,true})do
    for _,queue in ipairs({false,true})do
        check(client,true,queue)
        check(client,false,queue)
        check(client,true,queue,true)
        check(client,false,queue,false,true)
    end
end
if TestCoverage then TestCoverage('source-contract','passed','Stock install and remove with exact parts, carried loans, both hands and an independent tail.')end
