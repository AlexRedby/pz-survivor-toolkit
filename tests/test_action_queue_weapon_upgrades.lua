-- Run both stock attachment menu callbacks and bodies through the actual queue.
-- Java/server equipment, attachment fields and inventory delivery are explicit.
if not NativeActionRoot then
    if TestCoverage then TestCoverage('source-contract','skipped','Weapon attachment tests require game Lua.') end
    return
end
local create=assert(loadfile(ProjectRoot..'/tests/support/borrowing_composition.lua'))()
local function check(client,install,queueEnabled,chooseLater,sameBag)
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
    menu[name](gun,part,p)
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
    assert(body and paid==1 and read and not f.queue.current,'native attachment and independent tail did not finish'..': '..tostring(client)..' '..tostring(queueEnabled)..' '..tostring(paid)..' '..tostring(read)..'; '..table.concat(trace,' '))
    assert(gun.container==f.source and screw.container==toolBag,'the exact borrowed gun and tool must return: '..tostring(client)..' '..tostring(queueEnabled)..' '..tostring(gun.container and gun.container.kind)..' '..tostring(screw.container and screw.container.kind)..'; '..table.concat(trace,' '))
    assert(p.primary==(later or primary) and p.secondary==secondary,'original grips must return: '..tostring(client)..' '..tostring(queueEnabled)..' '..tostring(p.primary and p.primary.id)..' '..tostring(p.secondary and p.secondary.id)..'; '..table.concat(trace,' '))
    if install then assert(gun.attachment==part and not part.container)
    else assert(not gun.attachment and part.container==inventory) end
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
