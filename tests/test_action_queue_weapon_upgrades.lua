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
-- The unchanged native stop clears work and retains the prepared grips
-- paid by this operation; its canceled Host transaction is separate evidence.
local function manualStop(client,queueEnabled,force,stage,terminal,laterIntent,removal)
    local f,gun,screw,part,primary,secondary,tail,toolBag,paid=fixture(client,not removal,queueEnabled)
    local e,p,inventory,queue=f.env,f.player,f.inventory,f.queue
    e.PZSurvivorToolkit.Settings.forceReequip=function()return force end
    local moving=false
    p.isPlayerMoving=function()return moving end
    p.pressedMovement=function()return moving end
    p.isRunning=function()return moving end
    local partContainer,offhand,attached,bodyType=inventory,part,nil,'ISUpgradeWeapon'
    if removal then
        partContainer,offhand,attached,bodyType=nil,secondary,part,'ISRemoveWeaponUpgrade'
        e.ISInventoryPaneContextMenu.onRemoveUpgradeWeapon(gun,part,p)
    else e.ISInventoryPaneContextMenu.onUpgradeWeapon(gun,part,p) end
    e.ISInventoryPaneContextMenu.readItem(tail,0)
    local function atBoundary(row)
        return stage=='preparation'and row.Type=='ISEquipWeaponAction'and row.item==part
            or stage=='tool-preparation'and row.Type=='ISEquipWeaponAction'and row.item==screw
            or stage=='pickup'and row.Type=='ISInventoryTransferAction'and row.item==screw
            or stage=='body'and row.Type==bodyType
    end
    local function start(row)
        f.start(row,terminal=='no-start'and atBoundary(row))
        if row.Type==bodyType then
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
    assert(stopped and gun.container==inventory and gun.attachment==attached and paid()==0 and part.container==partContainer,
        'native stop must retain the exact collected gun and the initial attachment state')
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
        assert(p.primary==screw and p.secondary==offhand and screw.container==inventory,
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
    local restore=false -- Unfinished native work never earns automatic cleanup.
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
        and gun.attachment==attached and paid()==0,'native attachment stop returned pocket gear or replayed native part payment')
    assert(not p.readItem and not p.readCount,'native attachment reset replayed the independent tail')
end
for _,client in ipairs({false,true})do
    for _,enabled in ipairs({false,true})do
        for _,force in ipairs({false,true})do
            for _,stage in ipairs({'preparation','pickup','tool-preparation','body'})do manualStop(client,enabled,force,stage)end
        end
        manualStop(client,enabled,true,'body','canceled',true)
        manualStop(client,enabled,false,'body','canceled',false,true)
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
local function queueReader(f,id,skill)
    local e=f.env
    local book=f.book(id,f.inventory)
    e.SkillBook[skill]={perk=skill,maxMultiplier1=3}
    e.addXpMultiplier=function()end
    f.player.getXp=function()return {getMultiplier=function()return 3 end}end
    book.getSkillTrained=function()return skill end
    book.getLvlSkillTrained=function()return 1 end
    book.getMaxLevelTrained=function()return 2 end
    book.getFullType=function()return 'Base.Book'..skill..'1'end
    local action=e.ISReadABook:new(f.player,book)
    e.ISTimedActionQueue.add(action)
    return action
end

local function pendingUpgrade(client,install,outcome)
    local f,gun,screw,part,primary,_,_,toolBag,paid=fixture(client,install,true)
    local e,actor,queue=f.env,f.player,f.queue
    local expectedSlot,partSource=gun.attachment,part.container
    local bodyType=install and 'ISUpgradeWeapon' or 'ISRemoveWeaponUpgrade'
    local kind=install and 'installWeaponUpgrade' or 'removeWeaponUpgrade'
    local producer=install and 'onUpgradeWeapon' or 'onRemoveUpgradeWeapon'
    local outer
    if outcome=='lost-bag' then
        local parent
        outer,parent=f.createCarriedBag(2498)
        toolBag:getContainingItem().container=parent
    end
    local current=queueReader(f,2510,'Carpentry')
    local independent=queueReader(f,2511,'FirstAid')
    e.ISInventoryPaneContextMenu[producer](gun,part,actor)
    local row=queue.queue[3]
    assert(#queue.queue==3 and row and row.Type=='ISQueueActionsAction'
        and row.toolkitWorldOperation==kind,'pending attachment work added native steps early')
    local toolkit=e.PZSurvivorToolkit
    local contract=assert(toolkit.ActionQueuePolicy.inspect(row),'pending attachment work has no source contract')
    assert(contract.items[gun.id] and contract.items[screw.id] and contract.items[part.id],
        'pending attachment footprint omitted a selected item')
    assert(contract.containerOwners[f.source:getContainingItem():getID()]
        and contract.containerOwners[toolBag:getContainingItem():getID()],'missing weapon or tool bag dependency')
    assert(install and not contract.outputTypes or not install and contract.outputTypes[part:getFullType()],
        'pending attachment contract confused installation inputs with removal outputs')
    assert(toolkit.ActionQueue.move(queue,row,independent),'pending attachment work cannot cross independent reading')
    assert(queue.current==current and queue.queue[2]==row and queue.queue[3]==independent,
        'moving pending attachment work interrupted its active neighbor or split its work')
    assert(paid()==0 and screw.container==toolBag and gun.attachment==expectedSlot
        and part.container==partSource and actor.primary==primary,
        'pending edit paid a native effect')
    if outcome=='cancel'then
        assert(toolkit.ActionQueue.cancel(queue,row) and queue.queue[2]==independent and #queue.queue==2,
            'pending attachment work did not cancel as one group')
        return
    end
    if outcome=='dependency'then
        local transfer
        if install then transfer=e.ISInventoryTransferAction:new(actor,part,partSource,toolBag)
        else transfer=e.ISInventoryTransferAction:new(actor,screw,toolBag,f.inventory) end
        transfer.item.getFluidContainer=function()end
        toolBag:getContainingItem().getMaxItemSize=function()return 0 end
        e.ISTimedActionQueue.add(transfer)
        local cancel=toolkit.ActionQueuePolicy.evaluateCancel(queue,row,true)
        assert(not cancel.allowed and cancel.blocker==transfer and cancel.resource==transfer.item:getID(),
            'missing attachment input dependency: '..tostring(cancel.reason)..' / '..tostring(cancel.resource))
        assert(not toolkit.ActionQueue.move(queue,row,transfer,true) and not toolkit.ActionQueue.cancel(queue,row)
            and queue.queue[2]==row and queue.queue[4]==transfer,'pending attachment work ignored a shared item dependency')
        return
    end
    if outcome=='stale-slot' or outcome=='stale-part' or outcome=='stale-weapon'
        or outcome=='tool-id' or outcome=='nested-tool' or outcome=='changed-during-check' or outcome=='lost-bag' then
        if outcome=='lost-bag' then
            assert(contract.containerOwners[outer:getID()],'missing outer tool bag dependency')
            f.inventory:DoRemoveItem(outer)
            outer.getContainer=function()return f.inventory end
            assert(not toolkit.ActionQueuePolicy.inspect(row),'detached tool bag kept a waiting contract')
        elseif outcome=='nested-tool' then
            local inner,storage=f.createCarriedBag(2497)
            inner.container,screw.container=toolBag,storage
            screw.getContainer=function()return toolBag end
            -- getItemById searches sub-bags. getItemWithID only sees direct members.
            toolBag.getItemById=function(_,id)return storage:getItemById(id)end
            assert(toolBag:getItemById(screw.id)==screw and not toolBag:getItemWithID(screw.id))
            assert(not toolkit.ActionQueuePolicy.inspect(row),'recursive lookup hid a changed tool source')
        elseif outcome=='tool-id' then
            -- The container lookup still indexes the old ID.
            screw.getID=function()return 2513 end
            assert(toolBag:getItemById(screw.id)==screw)
            assert(not toolkit.ActionQueuePolicy.inspect(row),'waiting tool ID changed under the same object')
        elseif outcome=='changed-during-check' then
            local method=install and 'canAttach' or 'canDetach'
            part[method]=function()
                row.weapon=screw
                return true
            end
        elseif outcome=='stale-weapon' then
            -- A waiting menu still holds the original object. Even on Host,
            -- its old container pointer cannot authorize a different object.
            f.source:DoRemoveItem(gun)
            gun.getContainer=function()return f.source end
            local replica=f.tool(gun.id,gun:getFullType(),f.source)
            replica.class='HandWeapon'
            assert(f.source:getItemById(gun.id)==replica)
            assert(not toolkit.ActionQueuePolicy.inspect(row),'stale weapon kept the waiting contract')
        elseif outcome=='stale-slot'then
            gun.attachment=f.tool(2512,'Base.x2Scope',nil)
        else
            f.inventory:DoRemoveItem(part)
            toolBag:AddItem(part)
        end
        local slot,originalSource=gun.attachment,screw.container
        f.start(current)
        f.dispatch(current,'perform')
        assert(queue.current==row,'deferred attachment work lost its queue position')
        f.start(row)
        f.dispatch(row,'perform')
        if outcome=='changed-during-check' then assert(row.weapon==screw) end
        assert(queue.current==independent and paid()==0 and screw.container==originalSource and gun.attachment==slot,
            'stale selection queued native payment or lost independent work')
        return
    end
    f.start(current)
    f.dispatch(current,'perform')
    assert(queue.current==row,'move did not change execution order')
    f.start(row)
    assert(#queue.queue>3 and queue.queue[#queue.queue]==independent,'deferred native preparation lost the independent suffix')
    local token=row.toolkitQueueOperation
    local body
    for index=2,#queue.queue-1 do
        local action=queue.queue[index]
        assert(action.toolkitQueueOperation==token,'expanded attachment work lost shared operation ownership')
        if action.Type==bodyType then body=action end
    end
    assert(body and body.weapon==gun and (install and body.part==part or not install and body.partType=='Scope') and paid()==0,
        'deferred attachment work substituted or paid its native body')
end
for _,client in ipairs({false,true})do
    for _,install in ipairs({false,true})do
        for _,outcome in ipairs({'run','cancel','dependency','stale-slot','changed-during-check','tool-id','lost-bag','nested-tool'})do
            pendingUpgrade(client,install,outcome)
        end
    end
    pendingUpgrade(client,true,'stale-part')
end
pendingUpgrade(true,true,'stale-weapon')

if TestCoverage then TestCoverage('source-contract','passed','Stock install and remove with exact parts, carried loans, both hands, pending edits and an independent tail.')end
